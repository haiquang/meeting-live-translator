use serde::Serialize;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::UNIX_EPOCH;

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RawSessionFileEntry {
    pub file_path: String,
    pub file_name: String,
    pub content: String,
    pub file_size_bytes: u64,
    pub modified_at_ms: u64,
    pub existing_minutes_path: Option<String>,
}

#[tauri::command]
pub fn get_default_sessions_dir() -> String {
    let base = dirs::document_dir()
        .or_else(dirs::home_dir)
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("MeetingLiveTranslator")
        .join("Sessions")
        .to_string_lossy()
        .into_owned()
}

#[tauri::command]
pub fn save_text_file(file_path: String, content: String) -> Result<String, String> {
    let target = PathBuf::from(&file_path);
    if let Some(parent) = target.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("Failed to create parent dir: {e}"))?;
    }
    fs::write(&target, content.as_bytes()).map_err(|e| format!("Failed to write file: {e}"))?;
    Ok(target.to_string_lossy().into_owned())
}

#[tauri::command]
pub fn write_binary_file(file_path: String, bytes: Vec<u8>) -> Result<String, String> {
    let target = PathBuf::from(&file_path);
    if let Some(parent) = target.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("Failed to create parent dir: {e}"))?;
    }
    fs::write(&target, &bytes).map_err(|e| format!("Failed to write binary file: {e}"))?;
    Ok(target.to_string_lossy().into_owned())
}

#[tauri::command]
pub fn read_text_file(file_path: String) -> Result<String, String> {
    fs::read_to_string(&file_path).map_err(|e| format!("Failed to read file {file_path}: {e}"))
}

fn find_matching_minutes(session_path: &Path) -> Option<String> {
    let file_name = session_path.file_name()?.to_str()?;
    let parent = session_path.parent()?;
    if let Some(rest) = file_name
        .strip_prefix("meeting-")
        .and_then(|s| s.strip_suffix(".md"))
    {
        let candidate = parent.join(format!("bien-ban-cuoc-hop-{rest}.md"));
        if candidate.is_file() {
            return Some(candidate.to_string_lossy().into_owned());
        }
    }
    None
}

fn inspect_path(path: &Path) -> Option<RawSessionFileEntry> {
    if !path.is_file() {
        return None;
    }
    let meta = fs::metadata(path).ok()?;
    let modified_at_ms = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let content = fs::read_to_string(path).ok()?;
    let file_name = path.file_name()?.to_string_lossy().into_owned();
    Some(RawSessionFileEntry {
        file_path: path.to_string_lossy().into_owned(),
        file_name,
        content,
        file_size_bytes: meta.len(),
        modified_at_ms,
        existing_minutes_path: find_matching_minutes(path),
    })
}

#[tauri::command]
pub fn list_session_files(directory_path: String) -> Result<Vec<RawSessionFileEntry>, String> {
    let dir = Path::new(&directory_path);
    if !dir.exists() {
        return Ok(Vec::new());
    }
    let mut items = Vec::new();
    let entries = fs::read_dir(dir).map_err(|e| format!("Failed to list sessions dir: {e}"))?;
    for entry in entries.flatten() {
        let p = entry.path();
        if let Some(name) = p.file_name().and_then(|n| n.to_str()) {
            let lower = name.to_lowercase();
            if lower.ends_with(".md") && !lower.starts_with("bien-ban-") {
                if let Some(item) = inspect_path(&p) {
                    items.push(item);
                }
            }
        }
    }
    items.sort_by(|a, b| b.modified_at_ms.cmp(&a.modified_at_ms));
    Ok(items)
}

#[tauri::command]
pub fn inspect_session_file(file_path: String) -> Result<Option<RawSessionFileEntry>, String> {
    Ok(inspect_path(Path::new(&file_path)))
}

#[tauri::command]
pub fn open_directory(directory_path: String) -> Result<(), String> {
    let dir = Path::new(&directory_path);
    if !dir.exists() {
        fs::create_dir_all(dir).map_err(|e| format!("Failed to create dir: {e}"))?;
    }
    #[cfg(target_os = "windows")]
    {
        Command::new("explorer")
            .arg(&directory_path)
            .spawn()
            .map_err(|e| format!("Failed to open Explorer: {e}"))?;
    }
    #[cfg(target_os = "linux")]
    {
        Command::new("xdg-open")
            .arg(&directory_path)
            .spawn()
            .map_err(|e| format!("Failed to launch xdg-open: {e}"))?;
    }
    #[cfg(target_os = "macos")]
    {
        Command::new("open")
            .arg(&directory_path)
            .spawn()
            .map_err(|e| format!("Failed to launch open: {e}"))?;
    }
    Ok(())
}

#[tauri::command]
pub fn reveal_in_file_manager(file_path: String) -> Result<(), String> {
    let p = Path::new(&file_path);
    #[cfg(target_os = "windows")]
    {
        Command::new("explorer")
            .args(["/select,", &file_path])
            .spawn()
            .map_err(|e| format!("Failed to reveal file in Explorer: {e}"))?;
    }
    #[cfg(target_os = "linux")]
    {
        let parent = p
            .parent()
            .map(|d| d.to_string_lossy().into_owned())
            .unwrap_or_else(|| file_path.clone());
        Command::new("xdg-open")
            .arg(&parent)
            .spawn()
            .map_err(|e| format!("Failed to reveal directory: {e}"))?;
    }
    #[cfg(target_os = "macos")]
    {
        Command::new("open")
            .args(["-R", &file_path])
            .spawn()
            .map_err(|e| format!("Failed to reveal file in Finder: {e}"))?;
    }
    let _ = p;
    Ok(())
}

fn gdrive_tokens_path() -> Result<PathBuf, String> {
    let base = dirs::config_dir()
        .or_else(|| dirs::home_dir().map(|h| h.join(".config")))
        .ok_or_else(|| "Cannot resolve user config directory".to_string())?;
    Ok(base.join("MeetingLiveTranslator").join("gdrive-tokens.json"))
}

#[tauri::command]
pub fn save_gdrive_tokens(json: String) -> Result<(), String> {
    let path = gdrive_tokens_path()?;
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|e| format!("Failed to create config dir: {e}"))?;
    }
    fs::write(&path, json.as_bytes()).map_err(|e| format!("Failed to store Google Drive tokens: {e}"))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = fs::set_permissions(&path, fs::Permissions::from_mode(0o600));
    }
    Ok(())
}

#[tauri::command]
pub fn load_gdrive_tokens() -> Result<Option<String>, String> {
    let path = gdrive_tokens_path()?;
    if !path.is_file() {
        return Ok(None);
    }
    let content =
        fs::read_to_string(&path).map_err(|e| format!("Failed to read Google Drive tokens: {e}"))?;
    Ok(Some(content))
}

#[tauri::command]
pub fn delete_gdrive_tokens() -> Result<(), String> {
    let path = gdrive_tokens_path()?;
    if path.exists() {
        fs::remove_file(&path).map_err(|e| format!("Failed to remove Google Drive tokens: {e}"))?;
    }
    Ok(())
}
