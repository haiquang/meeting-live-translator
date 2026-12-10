use tauri::{LogicalSize, Size, WebviewWindow};

#[tauri::command]
pub fn get_platform_os() -> String {
    if cfg!(target_os = "windows") {
        "windows".to_string()
    } else if cfg!(target_os = "linux") {
        "linux".to_string()
    } else {
        "macos".to_string()
    }
}

#[tauri::command]
pub fn set_window_mode(window: WebviewWindow, is_mini: bool) -> Result<(), String> {
    if is_mini {
        window
            .set_decorations(false)
            .map_err(|e| format!("Failed to hide decorations: {e}"))?;
        window
            .set_always_on_top(true)
            .map_err(|e| format!("Failed to pin Mini bar: {e}"))?;
        window
            .set_min_size(Some(Size::Logical(LogicalSize::new(380.0, 96.0))))
            .map_err(|e| format!("Failed to set mini min size: {e}"))?;
        window
            .set_size(Size::Logical(LogicalSize::new(520.0, 120.0)))
            .map_err(|e| format!("Failed to resize to Mini bar: {e}"))?;
    } else {
        window
            .set_decorations(true)
            .map_err(|e| format!("Failed to restore decorations: {e}"))?;
        window
            .set_min_size(Some(Size::Logical(LogicalSize::new(880.0, 560.0))))
            .map_err(|e| format!("Failed to restore min size: {e}"))?;
        window
            .set_size(Size::Logical(LogicalSize::new(1180.0, 760.0)))
            .map_err(|e| format!("Failed to restore Full window size: {e}"))?;
        window
            .set_always_on_top(false)
            .map_err(|e| format!("Failed to clear always-on-top: {e}"))?;
    }
    Ok(())
}

#[tauri::command]
pub fn set_always_on_top(window: WebviewWindow, enabled: bool) -> Result<(), String> {
    window
        .set_always_on_top(enabled)
        .map_err(|e| format!("Failed to toggle always-on-top: {e}"))
}

#[tauri::command]
pub fn set_hide_from_screen_share(window: WebviewWindow, enabled: bool) -> Result<(), String> {
    window
        .set_content_protected(enabled)
        .map_err(|e| format!("Failed to update content protection: {e}"))
}
