pub mod resampler;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
use windows as platform;

#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "linux")]
use linux as platform;

#[cfg(not(any(target_os = "windows", target_os = "linux")))]
mod stub;
#[cfg(not(any(target_os = "windows", target_os = "linux")))]
use stub as platform;

use resampler::AudioSourceOption;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc, Mutex,
};
use tauri::{AppHandle, State};

pub struct AudioCaptureManager {
    active_handle: Mutex<Option<platform::PlatformStreamHandle>>,
    silence_gate: Arc<AtomicBool>,
}

impl AudioCaptureManager {
    pub fn new() -> Self {
        Self {
            active_handle: Mutex::new(None),
            silence_gate: Arc::new(AtomicBool::new(true)),
        }
    }
}

#[tauri::command]
pub fn list_audio_sources() -> Vec<AudioSourceOption> {
    platform::list_sources()
}

#[tauri::command]
pub fn start_audio_capture(
    app: AppHandle,
    state: State<'_, AudioCaptureManager>,
    source_id: String,
    capture_microphone: bool,
    enable_silence_gate: bool,
) -> Result<(), String> {
    state
        .silence_gate
        .store(enable_silence_gate, Ordering::Relaxed);

    if let Ok(mut guard) = state.active_handle.lock() {
        if let Some(prev) = guard.take() {
            prev.stop();
        }
        let handle = platform::start_capture(
            app,
            source_id,
            capture_microphone,
            Arc::clone(&state.silence_gate),
        )?;
        *guard = Some(handle);
        Ok(())
    } else {
        Err("Audio capture manager lock poisoned".to_string())
    }
}

#[tauri::command]
pub fn stop_audio_capture(state: State<'_, AudioCaptureManager>) -> Result<(), String> {
    if let Ok(mut guard) = state.active_handle.lock() {
        if let Some(prev) = guard.take() {
            prev.stop();
        }
    }
    Ok(())
}

#[tauri::command]
pub fn set_silence_gate(
    state: State<'_, AudioCaptureManager>,
    enabled: bool,
) -> Result<(), String> {
    state.silence_gate.store(enabled, Ordering::Relaxed);
    Ok(())
}
