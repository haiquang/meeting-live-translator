use serde::Serialize;
use std::io::{ErrorKind, Read, Write};
use std::net::{TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

#[derive(Clone, Serialize, Debug, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct OAuthCallbackPayload {
    pub code: Option<String>,
    pub state: Option<String>,
    pub error: Option<String>,
    pub error_description: Option<String>,
}

pub struct OAuthLoopbackState {
    listener: Mutex<Option<TcpListener>>,
    cancelled: Arc<AtomicBool>,
}

impl Default for OAuthLoopbackState {
    fn default() -> Self {
        Self {
            listener: Mutex::new(None),
            cancelled: Arc::new(AtomicBool::new(false)),
        }
    }
}

#[tauri::command]
pub fn oauth_prepare_loopback(state: tauri::State<'_, OAuthLoopbackState>) -> Result<u16, String> {
    state.cancelled.store(false, Ordering::SeqCst);
    let listener = TcpListener::bind("127.0.0.1:0")
        .map_err(|e| format!("Failed to bind local OAuth callback port: {e}"))?;
    listener
        .set_nonblocking(true)
        .map_err(|e| format!("Failed to configure non-blocking OAuth listener: {e}"))?;
    let port = listener
        .local_addr()
        .map_err(|e| format!("Failed to inspect local OAuth port: {e}"))?
        .port();

    let mut guard = state
        .listener
        .lock()
        .map_err(|_| "OAuth state lock poisoned".to_string())?;
    *guard = Some(listener);
    Ok(port)
}

#[tauri::command]
pub fn oauth_cancel_loopback(state: tauri::State<'_, OAuthLoopbackState>) -> Result<(), String> {
    state.cancelled.store(true, Ordering::SeqCst);
    if let Ok(mut guard) = state.listener.lock() {
        *guard = None;
    }
    Ok(())
}

#[tauri::command]
pub async fn oauth_wait_callback(
    state: tauri::State<'_, OAuthLoopbackState>,
    timeout_secs: Option<u64>,
) -> Result<OAuthCallbackPayload, String> {
    let listener = {
        let mut guard = state
            .listener
            .lock()
            .map_err(|_| "OAuth state lock poisoned".to_string())?;
        guard
            .take()
            .ok_or_else(|| "OAuth loopback listener was not prepared".to_string())?
    };
    let cancelled = Arc::clone(&state.cancelled);
    let timeout = Duration::from_secs(timeout_secs.unwrap_or(180).clamp(15, 600));

    tauri::async_runtime::spawn_blocking(move || wait_for_oauth_request(listener, cancelled, timeout))
        .await
        .map_err(|e| format!("OAuth callback task failed: {e}"))?
}

fn wait_for_oauth_request(
    listener: TcpListener,
    cancelled: Arc<AtomicBool>,
    timeout: Duration,
) -> Result<OAuthCallbackPayload, String> {
    let deadline = Instant::now() + timeout;
    loop {
        if cancelled.load(Ordering::SeqCst) {
            return Err("OAuth sign-in cancelled".to_string());
        }
        if Instant::now() >= deadline {
            return Err("Timed out waiting for Google sign-in callback (180s)".to_string());
        }

        match listener.accept() {
            Ok((mut stream, _addr)) => {
                if let Some(payload) = handle_http_connection(&mut stream) {
                    return Ok(payload);
                }
            }
            Err(ref e) if e.kind() == ErrorKind::WouldBlock => {
                std::thread::sleep(Duration::from_millis(50));
            }
            Err(e) => return Err(format!("OAuth loopback accept error: {e}")),
        }
    }
}

fn handle_http_connection(stream: &mut TcpStream) -> Option<OAuthCallbackPayload> {
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));

    let mut buffer = [0u8; 16384];
    let bytes_read = match stream.read(&mut buffer) {
        Ok(n) if n > 0 => n,
        _ => return None,
    };

    let request = String::from_utf8_lossy(&buffer[..bytes_read]);
    let request_line = request.lines().next().unwrap_or("");
    let raw_target = request_line.split_whitespace().nth(1).unwrap_or("/");

    if raw_target.starts_with("/favicon.ico") {
        let _ = stream.write_all(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n");
        let _ = stream.flush();
        return None;
    }

    let payload = parse_callback_target(raw_target);
    let success = payload.code.is_some() && payload.error.is_none();
    let html = make_result_html(
        success,
        payload.error_description.as_deref().or(payload.error.as_deref()),
    );
    let response = format!(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
        html.len(),
        html
    );
    let _ = stream.write_all(response.as_bytes());
    let _ = stream.flush();

    Some(payload)
}

pub fn parse_callback_target(raw_target: &str) -> OAuthCallbackPayload {
    let mut code = None;
    let mut state = None;
    let mut error = None;
    let mut error_description = None;

    if let Some((_, query)) = raw_target.split_once('?') {
        let clean_query = query.split('#').next().unwrap_or(query);
        for pair in clean_query.split('&') {
            if pair.is_empty() {
                continue;
            }
            let (raw_key, raw_val) = pair.split_once('=').unwrap_or((pair, ""));
            let key = percent_decode(raw_key);
            let val = percent_decode(raw_val);
            if val.is_empty() {
                continue;
            }
            match key.as_str() {
                "code" => code = Some(val),
                "state" => state = Some(val),
                "error" => error = Some(val),
                "error_description" => error_description = Some(val),
                _ => {}
            }
        }
    }

    OAuthCallbackPayload {
        code,
        state,
        error,
        error_description,
    }
}

pub fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        match bytes[i] {
            b'+' => {
                out.push(b' ');
                i += 1;
            }
            b'%' if i + 2 < bytes.len() => {
                if let (Some(hi), Some(lo)) = (hex_val(bytes[i + 1]), hex_val(bytes[i + 2])) {
                    out.push((hi << 4) | lo);
                    i += 3;
                } else {
                    out.push(bytes[i]);
                    i += 1;
                }
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn make_result_html(success: bool, error_text: Option<&str>) -> String {
    let title = if success {
        "Google Drive Connected"
    } else {
        "Google Drive Authorization Failed"
    };
    let heading = if success {
        "Đã kết nối Google Drive thành công"
    } else {
        "Xác thực Google Drive không thành công"
    };
    let escaped_err = error_text.unwrap_or("Cancelled").replace('<', "&lt;");
    let detail = if success {
        "Bạn có thể đóng tab trình duyệt này và quay lại Meeting Live Translator.".to_string()
    } else {
        format!("Lỗi: {escaped_err}")
    };
    let accent = if success { "#10b981" } else { "#ef4444" };
    format!(
        r#"<!DOCTYPE html>
<html lang="vi">
<head><meta charset="utf-8"><title>{title}</title></head>
<body style="font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;background:#0f1218;color:#e5e7eb;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;">
  <div style="background:#161b24;border:1px solid {accent};border-radius:12px;padding:28px 34px;max-width:460px;text-align:center;">
    <h2 style="margin:0 0 10px 0;color:{accent};">{heading}</h2>
    <p style="margin:0;color:#cbd5e1;line-height:1.5;">{detail}</p>
  </div>
</body>
</html>"#
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_success_callback_query() {
        let parsed = parse_callback_target("/callback?state=abc_123&code=4%2F0AQlEd8&scope=email%20drive.file");
        assert_eq!(parsed.state.as_deref(), Some("abc_123"));
        assert_eq!(parsed.code.as_deref(), Some("4/0AQlEd8"));
        assert_eq!(parsed.error, None);
    }

    #[test]
    fn parses_error_callback_query_and_decodes_spaces() {
        let parsed = parse_callback_target("/callback?error=access_denied&error_description=User+denied+access&state=xyz");
        assert_eq!(parsed.code, None);
        assert_eq!(parsed.state.as_deref(), Some("xyz"));
        assert_eq!(parsed.error.as_deref(), Some("access_denied"));
        assert_eq!(parsed.error_description.as_deref(), Some("User denied access"));
    }
}
