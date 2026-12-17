pub mod audio;
pub mod oauth;
pub mod storage;
pub mod window;

use audio::AudioCaptureManager;
use oauth::OAuthLoopbackState;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_opener::init())
        .manage(AudioCaptureManager::new())
        .manage(OAuthLoopbackState::default())
        .invoke_handler(tauri::generate_handler![
            audio::list_audio_sources,
            audio::start_audio_capture,
            audio::stop_audio_capture,
            audio::set_silence_gate,
            oauth::oauth_prepare_loopback,
            oauth::oauth_wait_callback,
            oauth::oauth_cancel_loopback,
            storage::get_default_sessions_dir,
            storage::save_text_file,
            storage::write_binary_file,
            storage::read_text_file,
            storage::list_session_files,
            storage::inspect_session_file,
            storage::open_directory,
            storage::reveal_in_file_manager,
            storage::save_gdrive_tokens,
            storage::load_gdrive_tokens,
            storage::delete_gdrive_tokens,
            window::get_platform_os,
            window::set_window_mode,
            window::set_mini_window_size,
            window::set_always_on_top,
            window::set_hide_from_screen_share,
        ])
        .run(tauri::generate_context!())
        .expect("error while running Meeting Live Translator Desktop");
}
