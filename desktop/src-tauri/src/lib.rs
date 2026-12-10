pub mod audio;
pub mod storage;
pub mod window;

use audio::AudioCaptureManager;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .manage(AudioCaptureManager::new())
        .invoke_handler(tauri::generate_handler![
            audio::list_audio_sources,
            audio::start_audio_capture,
            audio::stop_audio_capture,
            audio::set_silence_gate,
            storage::get_default_sessions_dir,
            storage::save_text_file,
            storage::write_binary_file,
            storage::read_text_file,
            storage::list_session_files,
            storage::inspect_session_file,
            storage::open_directory,
            storage::reveal_in_file_manager,
            window::get_platform_os,
            window::set_window_mode,
            window::set_always_on_top,
            window::set_hide_from_screen_share,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Meeting Live Translator Desktop");
}
