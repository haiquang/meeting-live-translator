import { AudioSourceOption, PlatformOS, SavedMeetingSession } from '../models/types';
import { MeetingHistoryParser } from './formatters';

export interface AudioChunkPayload {
  pcm16Base64: string;
}

export interface AudioLevelPayload {
  level: number;
}

export interface AudioErrorPayload {
  message: string;
}

export interface RawSessionFileEntry {
  filePath: string;
  fileName: string;
  content: string;
  fileSizeBytes: number;
  modifiedAtMs: number;
  existingMinutesPath?: string;
}

export interface OAuthCallbackPayload {
  code?: string;
  state?: string;
  error?: string;
  errorDescription?: string;
}

const GDRIVE_FALLBACK_STORAGE_KEY = 'mlt.desktop.gdrive.tokens.fallback';

function hasTauri(): boolean {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
}

async function tauriInvoke<T>(cmd: string, args?: Record<string, unknown>): Promise<T> {
  const { invoke } = await import('@tauri-apps/api/core');
  return await invoke<T>(cmd, args);
}

export const PlatformBridge = {
  isTauriAvailable(): boolean {
    return hasTauri();
  },

  async getPlatformOS(): Promise<PlatformOS> {
    if (!hasTauri()) return 'browser';
    try {
      return await tauriInvoke<PlatformOS>('get_platform_os');
    } catch {
      return 'browser';
    }
  },

  async getDefaultSessionsDir(): Promise<string> {
    if (!hasTauri()) return '~/Documents/MeetingLiveTranslator/Sessions';
    try {
      return await tauriInvoke<string>('get_default_sessions_dir');
    } catch {
      return '~/Documents/MeetingLiveTranslator/Sessions';
    }
  },

  async listAudioSources(): Promise<AudioSourceOption[]> {
    if (!hasTauri()) {
      return [{ id: 'system-all', name: 'All System Audio (All Apps)', isDefaultAll: true }];
    }
    return await tauriInvoke<AudioSourceOption[]>('list_audio_sources');
  },

  async startAudioCapture(params: {
    sourceId: string;
    captureMicrophone: boolean;
    enableSilenceGate: boolean;
  }): Promise<void> {
    if (!hasTauri()) {
      throw new Error('Desktop native backend (Tauri) is required to capture system audio.');
    }
    await tauriInvoke<void>('start_audio_capture', params);
  },

  async stopAudioCapture(): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('stop_audio_capture');
  },

  async setSilenceGate(enabled: boolean): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('set_silence_gate', { enabled });
  },

  async onAudioChunk(cb: (payload: AudioChunkPayload) => void): Promise<() => void> {
    if (!hasTauri()) return () => {};
    const { listen } = await import('@tauri-apps/api/event');
    return await listen<AudioChunkPayload>('audio://chunk', (ev) => cb(ev.payload));
  },

  async onAudioLevel(cb: (payload: AudioLevelPayload) => void): Promise<() => void> {
    if (!hasTauri()) return () => {};
    const { listen } = await import('@tauri-apps/api/event');
    return await listen<AudioLevelPayload>('audio://level', (ev) => cb(ev.payload));
  },

  async onAudioError(cb: (payload: AudioErrorPayload) => void): Promise<() => void> {
    if (!hasTauri()) return () => {};
    const { listen } = await import('@tauri-apps/api/event');
    return await listen<AudioErrorPayload>('audio://error', (ev) => cb(ev.payload));
  },

  async onAudioStopped(cb: (payload: AudioErrorPayload) => void): Promise<() => void> {
    if (!hasTauri()) return () => {};
    const { listen } = await import('@tauri-apps/api/event');
    return await listen<AudioErrorPayload>('audio://stopped', (ev) => cb(ev.payload));
  },

  async saveTextFile(filePath: string, content: string): Promise<string> {
    if (!hasTauri()) return filePath;
    return await tauriInvoke<string>('save_text_file', { filePath, content });
  },

  async saveBinaryFile(filePath: string, bytes: Uint8Array): Promise<string> {
    if (!hasTauri()) {
      const blob = new Blob([bytes.buffer as ArrayBuffer]);
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = filePath.split(/[/\\]/).pop() ?? 'export';
      a.click();
      URL.revokeObjectURL(url);
      return filePath;
    }
    return await tauriInvoke<string>('write_binary_file', {
      filePath,
      bytes: Array.from(bytes),
    });
  },

  async readTextFile(filePath: string): Promise<string> {
    if (!hasTauri()) return '';
    return await tauriInvoke<string>('read_text_file', { filePath });
  },

  async listSavedSessions(directoryPath: string): Promise<SavedMeetingSession[]> {
    if (!hasTauri()) return [];
    const raw = await tauriInvoke<RawSessionFileEntry[]>('list_session_files', { directoryPath });
    return raw
      .map((item) => MeetingHistoryParser.inspectSession(item))
      .sort((a, b) =>
        b.startedAtMs !== a.startedAtMs ? b.startedAtMs - a.startedAtMs : b.modifiedAtMs - a.modifiedAtMs
      );
  },

  async inspectSessionFile(filePath: string): Promise<SavedMeetingSession | null> {
    if (!hasTauri()) return null;
    const raw = await tauriInvoke<RawSessionFileEntry | null>('inspect_session_file', { filePath });
    return raw ? MeetingHistoryParser.inspectSession(raw) : null;
  },

  async openDirectory(directoryPath: string): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('open_directory', { directoryPath });
  },

  async revealInFileManager(filePath: string): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('reveal_in_file_manager', { filePath });
  },

  async chooseDirectoryDialog(defaultPath?: string): Promise<string | null> {
    if (!hasTauri()) return null;
    const { open } = await import('@tauri-apps/plugin-dialog');
    const selected = await open({ directory: true, multiple: false, defaultPath });
    return typeof selected === 'string' ? selected : null;
  },

  async openMarkdownFileDialog(defaultPath?: string): Promise<string | null> {
    if (!hasTauri()) return null;
    const { open } = await import('@tauri-apps/plugin-dialog');
    const selected = await open({
      multiple: false,
      defaultPath,
      filters: [{ name: 'Markdown', extensions: ['md', 'txt'] }],
    });
    return typeof selected === 'string' ? selected : null;
  },

  async pickAndReadScriptFile(): Promise<{ name: string; content: string; size?: number } | null> {
    if (hasTauri()) {
      const { open } = await import('@tauri-apps/plugin-dialog');
      const selected = await open({
        multiple: false,
        filters: [{ name: 'Script (Markdown / Text)', extensions: ['md', 'markdown', 'txt'] }],
      });
      if (typeof selected !== 'string' || !selected) return null;
      const content = await tauriInvoke<string>('read_text_file', { filePath: selected });
      const name = selected.split(/[/\\]/).pop() ?? selected;
      return { name, content };
    }

    if (typeof document === 'undefined') return null;
    return await new Promise<{ name: string; content: string; size?: number } | null>((resolve) => {
      const input = document.createElement('input');
      input.type = 'file';
      input.accept = '.md,.markdown,.txt,text/markdown,text/plain';
      let settled = false;
      const finish = (value: { name: string; content: string; size?: number } | null) => {
        if (settled) return;
        settled = true;
        resolve(value);
      };
      input.onchange = async () => {
        const file = input.files?.[0];
        if (!file) {
          finish(null);
          return;
        }
        try {
          if (file.size > 2 * 1024 * 1024) {
            finish({ name: file.name, content: '', size: file.size });
            return;
          }
          const content = await file.text();
          finish({ name: file.name, content, size: file.size });
        } catch {
          finish(null);
        }
      };
      input.oncancel = () => finish(null);
      input.click();
    });
  },

  async saveFileDialog(defaultName: string, extensions: string[]): Promise<string | null> {
    if (!hasTauri()) return defaultName;
    const { save } = await import('@tauri-apps/plugin-dialog');
    const selected = await save({
      defaultPath: defaultName,
      filters: [{ name: extensions[0]?.toUpperCase() ?? 'File', extensions }],
    });
    return selected ?? null;
  },

  async setWindowMode(isMini: boolean): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('set_window_mode', { isMini });
  },

  async setMiniWindowSize(expanded: boolean, width?: number, height?: number): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('set_mini_window_size', { expanded, width, height });
  },

  async setAlwaysOnTop(enabled: boolean): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('set_always_on_top', { enabled });
  },

  async setHideFromScreenShare(enabled: boolean): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('set_hide_from_screen_share', { enabled });
  },

  async startWindowDrag(): Promise<void> {
    if (!hasTauri()) return;
    const { getCurrentWindow } = await import('@tauri-apps/api/window');
    await getCurrentWindow().startDragging();
  },

  async openExternalURL(url: string): Promise<void> {
    if (hasTauri()) {
      const { openUrl } = await import('@tauri-apps/plugin-opener');
      await openUrl(url);
      return;
    }
    window.open(url, '_blank', 'noopener,noreferrer');
  },

  async sendNotification(title: string, body: string): Promise<void> {
    if (!hasTauri()) return;
    try {
      const notif = await import('@tauri-apps/plugin-notification');
      let granted = await notif.isPermissionGranted();
      if (!granted) {
        const perm = await notif.requestPermission();
        granted = perm === 'granted';
      }
      if (granted) {
        notif.sendNotification({ title, body });
      }
    } catch {
      // ignore notification failure
    }
  },

  joinPath(dir: string, fileName: string): string {
    const sep = dir.includes('\\') ? '\\' : '/';
    const trimmed = dir.replace(/[/\\]+$/, '');
    return `${trimmed}${sep}${fileName}`;
  },

  async oauthPrepareLoopback(): Promise<number> {
    if (!hasTauri()) {
      throw new Error('Desktop native backend (Tauri) is required for OAuth loopback.');
    }
    return await tauriInvoke<number>('oauth_prepare_loopback');
  },

  async oauthWaitCallback(timeoutSecs = 180): Promise<OAuthCallbackPayload> {
    if (!hasTauri()) {
      throw new Error('Desktop native backend (Tauri) is required for OAuth loopback.');
    }
    return await tauriInvoke<OAuthCallbackPayload>('oauth_wait_callback', { timeoutSecs });
  },

  async oauthCancelLoopback(): Promise<void> {
    if (!hasTauri()) return;
    await tauriInvoke<void>('oauth_cancel_loopback');
  },

  async saveGoogleDriveTokens(json: string): Promise<void> {
    if (!hasTauri()) {
      if (typeof localStorage !== 'undefined') {
        localStorage.setItem(GDRIVE_FALLBACK_STORAGE_KEY, json);
      }
      return;
    }
    await tauriInvoke<void>('save_gdrive_tokens', { json });
  },

  async loadGoogleDriveTokens(): Promise<string | null> {
    if (!hasTauri()) {
      if (typeof localStorage !== 'undefined') {
        return localStorage.getItem(GDRIVE_FALLBACK_STORAGE_KEY);
      }
      return null;
    }
    return await tauriInvoke<string | null>('load_gdrive_tokens');
  },

  async deleteGoogleDriveTokens(): Promise<void> {
    if (!hasTauri()) {
      if (typeof localStorage !== 'undefined') {
        localStorage.removeItem(GDRIVE_FALLBACK_STORAGE_KEY);
      }
      return;
    }
    await tauriInvoke<void>('delete_gdrive_tokens');
  },
};
