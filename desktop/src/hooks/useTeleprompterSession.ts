import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { PlatformBridge } from '../services/platformBridge';
import {
  MAX_TELEPROMPTER_IMPORT_BYTES,
  TeleprompterAligner,
  TeleprompterScript,
  parseTeleprompterScript,
  sanitizeImportedScriptText,
} from '../services/teleprompter';
import { DesktopTeleprompterVoiceTracker } from '../services/teleprompterVoice';

export type TeleprompterMode = 'auto' | 'voice';

export interface UseTeleprompterSessionParams {
  t: (vi: string, en: string) => string;
  scriptText: string;
  wpm: number;
  apiKey: string;
  translateModel: string;
  targetLanguageCode: string;
  isMeetingCapturing: boolean;
  isMeetingPaused: boolean;
  isMeetingMicEnabled: boolean;
  onUpdateScript: (nextScript: string) => void;
  registerLiveInputTranscriptListener: (listener: ((chunk: string) => void) | null) => void;
}

export interface TeleprompterSessionController {
  script: TeleprompterScript;
  scriptText: string;
  cursorIndex: number;
  mode: TeleprompterMode;
  isPlaying: boolean;
  isEditing: boolean;
  setIsEditing: (editing: boolean) => void;
  audioLevel: number;
  errorMsg: string | null;
  isSharedMeetingMicActive: boolean;
  scrollToTopNonce: number;
  togglePlay: () => void;
  stop: () => void;
  reset: () => void;
  seek: (tokenIndex: number) => void;
  switchMode: (nextMode: TeleprompterMode) => void;
  clearError: () => void;
  updateScript: (nextScript: string) => void;
  importFromFile: () => Promise<void>;
  importDroppedFile: (file: File) => Promise<void>;
}

export function useTeleprompterSession({
  t,
  scriptText,
  wpm,
  apiKey,
  translateModel,
  targetLanguageCode,
  isMeetingCapturing,
  isMeetingPaused,
  isMeetingMicEnabled,
  onUpdateScript,
  registerLiveInputTranscriptListener,
}: UseTeleprompterSessionParams): TeleprompterSessionController {
  const script = useMemo(() => parseTeleprompterScript(scriptText), [scriptText]);
  const alignerRef = useRef<TeleprompterAligner>(new TeleprompterAligner(script));

  const [cursorIndex, setCursorIndex] = useState<number>(() => alignerRef.current.cursorIndex);
  const [mode, setMode] = useState<TeleprompterMode>('auto');
  const [isPlaying, setIsPlaying] = useState(false);
  const [isEditing, setIsEditing] = useState(false);
  const [audioLevel, setAudioLevel] = useState(0);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [scrollToTopNonce, setScrollToTopNonce] = useState(0);

  const isSharedMeetingMicActive =
    isMeetingCapturing && !isMeetingPaused && isMeetingMicEnabled;

  // Keep aligner synchronized when script text changes
  useEffect(() => {
    alignerRef.current.updateScript(script, true);
    setCursorIndex(alignerRef.current.cursorIndex);
    if (script.speakableCount === 0) {
      setIsPlaying(false);
    }
  }, [script]);

  // Stop playback when entering Edit mode
  useEffect(() => {
    if (isEditing && isPlaying) {
      setIsPlaying(false);
    }
  }, [isEditing, isPlaying]);

  // Auto WPM progression loop
  useEffect(() => {
    if (isEditing || !isPlaying || mode !== 'auto' || script.speakableCount === 0) {
      return;
    }

    const idx = alignerRef.current.cursorIndex;
    if (idx >= script.tokens.length) {
      setIsPlaying(false);
      return;
    }

    const token = script.tokens[idx];
    const baseMs = 60_000 / Math.max(40, wpm);
    const delayMs = Math.max(80, Math.round(baseMs * token.pauseWeight));

    const timer = window.setTimeout(() => {
      const hasMore = alignerRef.current.advanceOneWord();
      setCursorIndex(alignerRef.current.cursorIndex);
      if (!hasMore) {
        setIsPlaying(false);
      }
    }, delayMs);

    return () => window.clearTimeout(timer);
  }, [isEditing, isPlaying, mode, wpm, script, cursorIndex]);

  // Voice follow tracking (reuses shared meeting mic if active, else standalone passive mic + Gemini Live)
  useEffect(() => {
    if (isEditing || !isPlaying || mode !== 'voice') {
      setAudioLevel(0);
      return;
    }

    if (isSharedMeetingMicActive) {
      registerLiveInputTranscriptListener((chunk: string) => {
        const nextIdx = alignerRef.current.applySpokenText(chunk, false);
        setCursorIndex(nextIdx);
        if (nextIdx >= script.tokens.length && script.tokens.length > 0) {
          setIsPlaying(false);
        }
      });
      return () => {
        registerLiveInputTranscriptListener(null);
      };
    }

    const tracker = new DesktopTeleprompterVoiceTracker();
    let cancelled = false;

    tracker.onTranscript = (chunk) => {
      if (cancelled) return;
      const nextIdx = alignerRef.current.applySpokenText(chunk, false);
      setCursorIndex(nextIdx);
      if (nextIdx >= script.tokens.length && script.tokens.length > 0) {
        setIsPlaying(false);
      }
    };

    tracker.onAudioActivity = (rms) => {
      if (!cancelled) {
        setAudioLevel(rms);
      }
    };

    tracker.onError = (code) => {
      if (cancelled) return;
      if (!code) {
        setErrorMsg(null);
        return;
      }
      if (code === 'MISSING_API_KEY') {
        setErrorMsg(
          t(
            'Theo dõi giọng trên desktop dùng Gemini Live — hãy nhập Gemini API Key trong Cài đặt.',
            'Gemini Live voice tracking requires a Gemini API Key in Settings.'
          )
        );
      } else if (code === 'MIC_PERMISSION_DENIED' || code === 'MIC_UNAVAILABLE') {
        setErrorMsg(
          t(
            'Cần quyền Micro để theo dõi giọng nói.',
            'Voice track requires microphone permission.'
          )
        );
      } else {
        setErrorMsg(
          t(
            'Không thể kết nối nhận diện giọng nói. Hãy chuyển sang chế độ Tự động (WPM).',
            'Unable to connect voice tracking. Switch to Auto (WPM) mode.'
          )
        );
      }
      setIsPlaying(false);
    };

    tracker.onRunningChange = (running) => {
      if (!cancelled && !running) {
        setAudioLevel(0);
      }
    };

    void tracker
      .start({
        apiKey,
        translateModel,
        targetLanguageCode,
      })
      .then((ok) => {
        if (!cancelled && !ok) {
          setIsPlaying(false);
        }
      });

    return () => {
      cancelled = true;
      tracker.stop();
      setAudioLevel(0);
    };
  }, [
    isEditing,
    isPlaying,
    mode,
    isSharedMeetingMicActive,
    apiKey,
    translateModel,
    targetLanguageCode,
    script.tokens.length,
    registerLiveInputTranscriptListener,
    t,
  ]);

  const togglePlay = useCallback(() => {
    if (script.speakableCount === 0) return;
    setErrorMsg(null);
    if (!isPlaying && cursorIndex >= script.tokens.length) {
      alignerRef.current.reset();
      setCursorIndex(alignerRef.current.cursorIndex);
    }
    setIsPlaying((prev) => !prev);
  }, [script.speakableCount, script.tokens.length, isPlaying, cursorIndex]);

  const stop = useCallback(() => {
    setIsPlaying(false);
  }, []);

  const reset = useCallback(() => {
    setIsPlaying(false);
    setErrorMsg(null);
    alignerRef.current.reset();
    setCursorIndex(alignerRef.current.cursorIndex);
    setScrollToTopNonce((n) => n + 1);
  }, []);

  const seek = useCallback((tokenIndex: number) => {
    alignerRef.current.seek(tokenIndex);
    setCursorIndex(alignerRef.current.cursorIndex);
  }, []);

  const switchMode = useCallback((nextMode: TeleprompterMode) => {
    setMode((prev) => {
      if (prev === nextMode) return prev;
      setIsPlaying(false);
      setErrorMsg(null);
      return nextMode;
    });
  }, []);

  const clearError = useCallback(() => {
    setErrorMsg(null);
  }, []);

  const applyImportedScript = useCallback(
    (cleaned: string) => {
      setErrorMsg(null);
      setIsPlaying(false);
      onUpdateScript(cleaned);
      const parsed = parseTeleprompterScript(cleaned);
      alignerRef.current = new TeleprompterAligner(parsed);
      setCursorIndex(alignerRef.current.cursorIndex);
      setScrollToTopNonce((n) => n + 1);
      if (parsed.speakableCount > 0) {
        setIsEditing(false);
      }
    },
    [onUpdateScript]
  );

  const importFromFile = useCallback(async () => {
    try {
      const picked = await PlatformBridge.pickAndReadScriptFile();
      if (!picked) return;
      const byteSize =
        picked.size ?? new TextEncoder().encode(picked.content).byteLength;
      if (byteSize > MAX_TELEPROMPTER_IMPORT_BYTES) {
        setErrorMsg(
          t('File quá lớn (tối đa 2 MB).', 'File is too large (max 2 MB).')
        );
        return;
      }
      const cleaned = sanitizeImportedScriptText(picked.content);
      if (!cleaned.trim()) {
        setErrorMsg(
          t('File đã chọn đang trống.', 'The selected file is empty.')
        );
        return;
      }
      applyImportedScript(cleaned);
    } catch {
      setErrorMsg(
        t('Không thể đọc nội dung file đã chọn.', 'Unable to read the selected file.')
      );
    }
  }, [applyImportedScript, t]);

  const importDroppedFile = useCallback(
    async (file: File) => {
      const lower = file.name.toLowerCase();
      if (!lower.endsWith('.md') && !lower.endsWith('.markdown') && !lower.endsWith('.txt')) {
        return;
      }
      if (file.size > MAX_TELEPROMPTER_IMPORT_BYTES) {
        setErrorMsg(
          t('File quá lớn (tối đa 2 MB).', 'File is too large (max 2 MB).')
        );
        return;
      }
      try {
        const raw = await file.text();
        const cleaned = sanitizeImportedScriptText(raw);
        if (!cleaned.trim()) {
          setErrorMsg(
            t('File đã chọn đang trống.', 'The selected file is empty.')
          );
          return;
        }
        applyImportedScript(cleaned);
      } catch {
        setErrorMsg(
          t('Không thể đọc nội dung file đã chọn.', 'Unable to read the selected file.')
        );
      }
    },
    [applyImportedScript, t]
  );

  return {
    script,
    scriptText,
    cursorIndex,
    mode,
    isPlaying,
    isEditing,
    setIsEditing,
    audioLevel,
    errorMsg,
    isSharedMeetingMicActive,
    scrollToTopNonce,
    togglePlay,
    stop,
    reset,
    seek,
    switchMode,
    clearError,
    updateScript: onUpdateScript,
    importFromFile,
    importDroppedFile,
  };
}
