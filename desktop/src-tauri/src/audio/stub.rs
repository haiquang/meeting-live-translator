use super::resampler::AudioSourceOption;
use std::sync::{atomic::AtomicBool, Arc};
use tauri::AppHandle;

pub struct PlatformStreamHandle;

impl PlatformStreamHandle {
    pub fn stop(self) {}
}

pub fn list_sources() -> Vec<AudioSourceOption> {
    vec![AudioSourceOption {
        id: "system-all".to_string(),
        name: "All System Audio (All Apps)".to_string(),
        is_default_all: true,
    }]
}

pub fn start_capture(
    _app: AppHandle,
    _source_id: String,
    _capture_microphone: bool,
    _silence_gate: Arc<AtomicBool>,
) -> Result<PlatformStreamHandle, String> {
    Err(
        "Cross-platform desktop capture runs on Windows (WASAPI) and Ubuntu/Linux (PipeWire/PulseAudio). On macOS, please use the native Swift app."
            .to_string(),
    )
}
