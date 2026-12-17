import React, { useEffect, useRef, useState } from 'react';
import {
  AlertTriangle,
  BookOpen,
  CornerDownRight,
  FolderOpen,
  Layers,
  Minus,
  Pause,
  Pencil,
  Play,
  Plus,
  RotateCcw,
  X,
} from 'lucide-react';
import { TeleprompterSessionController } from '../hooks/useTeleprompterSession';
import {
  TeleprompterBlock,
  TeleprompterToken,
  activeHeadingBlockID,
  activeSentenceRange,
  estimatedRemainingSeconds,
  teleprompterProgress,
} from '../services/teleprompter';

interface Props {
  t: (vi: string, en: string) => string;
  teleprompter: TeleprompterSessionController;
  wpm: number;
  fontSize: number;
  onUpdateWPM: (nextWPM: number) => void;
  onUpdateFontSize?: (nextFontSize: number) => void;
  compact?: boolean;
}

function formatDuration(seconds: number): string {
  const clamped = Math.max(0, Math.round(seconds));
  const mins = Math.floor(clamped / 60);
  const secs = clamped % 60;
  return `${mins}:${secs.toString().padStart(2, '0')}`;
}

export const TeleprompterTab: React.FC<Props> = ({
  t,
  teleprompter,
  wpm,
  fontSize,
  onUpdateWPM,
  onUpdateFontSize,
  compact = false,
}) => {
  const {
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
    reset,
    seek,
    switchMode,
    clearError,
    updateScript,
    importFromFile,
    importDroppedFile,
  } = teleprompter;

  const [isDropActive, setIsDropActive] = useState(false);

  const viewportRef = useRef<HTMLDivElement | null>(null);
  const activeWordElRef = useRef<HTMLSpanElement | null>(null);

  // Scroll to top when a new script file is imported or reset
  useEffect(() => {
    if (scrollToTopNonce === 0) return;
    viewportRef.current?.scrollTo({ top: 0, behavior: 'smooth' });
  }, [scrollToTopNonce]);

  // Smoothly keep the current word anchored near the upper ~28% eye-line
  useEffect(() => {
    if (isEditing) return;
    const viewport = viewportRef.current;
    const wordEl = activeWordElRef.current;
    if (!viewport || !wordEl) return;

    const vpRect = viewport.getBoundingClientRect();
    const wordRect = wordEl.getBoundingClientRect();
    const offsetInViewport = wordRect.top - vpRect.top + viewport.scrollTop;
    const targetTop = Math.max(0, offsetInViewport - viewport.clientHeight * 0.28);

    if (Math.abs(targetTop - viewport.scrollTop) > 10) {
      viewport.scrollTo({ top: targetTop, behavior: 'smooth' });
    }
  }, [cursorIndex, isEditing, fontSize]);

  // Spacebar toggles play/pause while in Read mode (and not typing into any field)
  useEffect(() => {
    if (isEditing) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.code !== 'Space') return;
      const target = e.target as HTMLElement | null;
      const tag = target?.tagName;
      if (
        tag === 'INPUT' ||
        tag === 'TEXTAREA' ||
        tag === 'SELECT' ||
        tag === 'BUTTON' ||
        target?.isContentEditable
      ) {
        return;
      }
      e.preventDefault();
      togglePlay();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [isEditing, togglePlay]);

  const handleDragOver = (e: React.DragEvent<HTMLDivElement>) => {
    if (!e.dataTransfer?.types?.includes('Files')) return;
    e.preventDefault();
    e.dataTransfer.dropEffect = 'copy';
    if (!isDropActive) setIsDropActive(true);
  };

  const handleDragLeave = (e: React.DragEvent<HTMLDivElement>) => {
    if (e.currentTarget.contains(e.relatedTarget as Node | null)) return;
    setIsDropActive(false);
  };

  const handleDropFile = async (e: React.DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    setIsDropActive(false);
    const file = e.dataTransfer?.files?.[0];
    if (!file) return;
    await importDroppedFile(file);
    viewportRef.current?.scrollTo({ top: 0, behavior: 'smooth' });
  };

  const handleAdjustWPM = (delta: number) => {
    const next = Math.min(280, Math.max(60, wpm + delta));
    onUpdateWPM(next);
  };

  const progress = teleprompterProgress(script, cursorIndex);
  const estSeconds = estimatedRemainingSeconds(
    script,
    isEditing ? 0 : cursorIndex,
    wpm
  );
  const pct = Math.round(progress * 100);
  const activeRange = activeSentenceRange(script, cursorIndex);
  const activeHeadingID = activeHeadingBlockID(script, cursorIndex);

  const sampleMarkdownScript = t(
    '# Slide 1: Mở đầu & Mục tiêu\n> Nhìn camera, nói chậm và rõ\nXin chào mọi người, hôm nay chúng ta tổng kết **tiến độ Q4** và chốt kế hoạch phát hành.\n[Chuyển Slide 2]\n- Điểm 1: Hiệu năng API `p99` đã giảm 18%\n- Điểm 2: Kiểm thử hoàn tất, *sẵn sàng deploy*',
    '# Slide 1: Opening & Goals\n> Eye contact, steady pace\nHello everyone, today we are reviewing **Q4 progress** and finalizing the release plan.\n[Next: Slide 2]\n- Point 1: API `p99` latency improved by 18%\n- Point 2: QA sign-off complete, *ready to deploy*'
  );

  const renderToken = (tok: TeleprompterToken) => {
    const isPast = tok.id < cursorIndex;
    if (tok.kind === 'cue') {
      return (
        <React.Fragment key={tok.id}>
          <span
            className={`tp-cue-badge ${isPast ? 'past' : ''}`}
            onClick={() => seek(tok.id)}
          >
            ▸ {tok.displayText}
          </span>{' '}
        </React.Fragment>
      );
    }

    const isCurrent = tok.id === cursorIndex;
    const isInActiveSentence =
      activeRange !== null &&
      tok.id >= activeRange[0] &&
      tok.id <= activeRange[1];

    let stateClass = 'tp-word-upcoming';
    if (isCurrent) {
      stateClass = 'tp-word-current';
    } else if (isPast) {
      stateClass = 'tp-word-past';
    } else if (isInActiveSentence) {
      stateClass = 'tp-word-active-sentence';
    }

    const styleClasses = [
      'tp-word',
      stateClass,
      tok.isBold ? 'tp-word-bold' : '',
      tok.isItalic ? 'tp-word-italic' : '',
      tok.isCode ? 'tp-word-code' : '',
    ]
      .filter(Boolean)
      .join(' ');

    return (
      <React.Fragment key={tok.id}>
        <span
          ref={isCurrent ? activeWordElRef : undefined}
          className={styleClasses}
          onClick={() => seek(tok.id)}
        >
          {tok.displayText}
        </span>{' '}
      </React.Fragment>
    );
  };

  const renderBlock = (block: TeleprompterBlock) => {
    if (block.kind.type === 'divider') {
      return <div key={block.id} className="tp-divider" />;
    }

    if (block.kind.type === 'heading') {
      const isActive = block.id === activeHeadingID;
      const isPast = block.anchorTokenIndex < cursorIndex && !isActive;
      const headingSize =
        block.kind.level <= 1
          ? Math.max(12, fontSize * 0.88)
          : Math.max(11.5, fontSize * 0.8);
      return (
        <div
          key={block.id}
          className={`tp-heading ${isActive ? 'active' : isPast ? 'past' : ''}`}
          style={{
            fontSize: `${headingSize}px`,
            marginTop: block.id > 0 ? '8px' : undefined,
          }}
          title={t('Nhấn để nhảy tới phần này', 'Click to jump to this section')}
          onClick={() => seek(block.anchorTokenIndex)}
        >
          <span className="tp-heading-bar" />
          <Layers size={11} style={{ flexShrink: 0 }} />
          <span className="tp-heading-text">{block.kind.text}</span>
        </div>
      );
    }

    if (block.kind.type === 'note') {
      const isPastNote = cursorIndex > block.anchorTokenIndex;
      return (
        <div
          key={block.id}
          className={`tp-note ${isPastNote ? 'past' : ''}`}
          style={{ fontSize: `${Math.max(11, fontSize * 0.78)}px` }}
          onClick={() => seek(block.anchorTokenIndex)}
        >
          <span className="tp-note-bar" />
          <CornerDownRight size={11} style={{ flexShrink: 0, marginTop: 2 }} />
          <span>{block.kind.text}</span>
        </div>
      );
    }

    if (block.kind.type === 'bullet') {
      const blockAllPast = block.tokens.every((tok) => tok.id < cursorIndex);
      return (
        <div
          key={block.id}
          className="tp-bullet-row"
          style={{ marginTop: block.isNewParagraph && block.id > 0 ? '3px' : undefined }}
        >
          <span className={`tp-bullet-marker ${blockAllPast ? 'past' : ''}`}>
            {block.kind.marker}
          </span>
          <div className="tp-bullet-body">
            {block.tokens.map(renderToken)}
          </div>
        </div>
      );
    }

    return (
      <div
        key={block.id}
        className={
          block.isNewParagraph && block.id > 0
            ? 'tp-block tp-block-paragraph'
            : 'tp-block'
        }
      >
        {block.tokens.map(renderToken)}
      </div>
    );
  };

  const rootClass = `tp-root ${compact ? 'tp-compact' : ''} ${isDropActive ? 'tp-drop-active' : ''}`;

  if (isEditing) {
    const wordSummary = t('{0} từ · ~{1}', '{0} words · ~{1}')
      .replace('{0}', String(script.speakableCount))
      .replace('{1}', formatDuration(estSeconds));
    const isScriptBlank = !scriptText.trim();

    return (
      <div
        className={rootClass}
        onDragOver={handleDragOver}
        onDragLeave={handleDragLeave}
        onDrop={(e) => void handleDropFile(e)}
      >
        <div className="tp-editor-wrap">
          {!compact && (
            <div className="tp-editor-hint">
              {t(
                'Markdown: # Tiêu đề slide, > Ghi chú, [nhắc nhịp] sẽ tự bỏ qua khi đọc; **in đậm** để nhấn mạnh.',
                'Markdown cues: # Slide headers, > Notes, and [inline cues] are skipped while reading; **bold** adds emphasis.'
              )}
            </div>
          )}
          <textarea
            className="tp-textarea"
            value={scriptText}
            onChange={(e) => updateScript(e.target.value)}
            placeholder={t(
              '# Slide 1: Tiêu đề\n> Ghi chú riêng (không đọc)\nNội dung **nhấn mạnh** [Chuyển slide]...',
              '# Slide 1: Title\n> Presenter note (skipped)\nSpoken script with **emphasis** [Next slide]...'
            )}
          />
        </div>

        {errorMsg && (
          <div className="tp-error-strip">
            <AlertTriangle size={12} color="#f59e0b" style={{ flexShrink: 0 }} />
            <span className="tp-error-text">{errorMsg}</span>
            <button
              type="button"
              className="tp-error-close"
              onClick={clearError}
              aria-label="Dismiss"
            >
              <X size={11} />
            </button>
          </div>
        )}

        <div className="tp-footer">
          <span className="tp-meta-mono">{wordSummary}</span>
          <div className="tp-footer-actions">
            <button
              type="button"
              className="ctrl-btn"
              title={t('Nhập kịch bản từ file (.md, .txt)', 'Import script from file (.md, .txt)')}
              onClick={() => void importFromFile()}
            >
              <FolderOpen size={11} />
              <span>{t('Nhập file', 'Import')}</span>
            </button>
            {isScriptBlank ? (
              <button
                type="button"
                className="ctrl-btn"
                style={{ color: '#2dd4bf', borderColor: 'rgba(20, 184, 166, 0.4)' }}
                onClick={() => updateScript(sampleMarkdownScript)}
              >
                {t('Chèn mẫu', 'Insert Sample')}
              </button>
            ) : (
              <button
                type="button"
                className="ctrl-btn"
                onClick={() => {
                  updateScript('');
                  reset();
                }}
              >
                {t('Xóa', 'Clear')}
              </button>
            )}
            <button
              type="button"
              className="ctrl-btn ctrl-btn-primary"
              disabled={script.speakableCount === 0}
              onClick={() => setIsEditing(false)}
            >
              <BookOpen size={12} />
              <span>{t('Bắt đầu đọc', 'Start Reading')}</span>
            </button>
          </div>
        </div>
      </div>
    );
  }

  const pulseScale =
    isPlaying && mode === 'voice'
      ? 1 + Math.min(1, audioLevel * 8) * 0.4
      : 1;

  return (
    <div
      className={rootClass}
      onDragOver={handleDragOver}
      onDragLeave={handleDragLeave}
      onDrop={(e) => void handleDropFile(e)}
    >
      <div className="tp-progress-track">
        <div className="tp-progress-fill" style={{ width: `${pct}%` }} />
      </div>

      {script.speakableCount === 0 ? (
        <div className="empty-state" style={{ flex: 1 }}>
          <span>{t('Chưa có nội dung thuyết trình.', 'No presentation script yet.')}</span>
          {compact ? (
            <div style={{ display: 'flex', alignItems: 'center', gap: 8, marginTop: 10 }}>
              <button
                type="button"
                className="ctrl-btn"
                onClick={() => void importFromFile()}
              >
                <FolderOpen size={11} />
                <span>{t('Nhập file', 'Import')}</span>
              </button>
              <button
                type="button"
                className="ctrl-btn"
                style={{ color: '#2dd4bf', borderColor: 'rgba(20, 184, 166, 0.4)' }}
                onClick={() => updateScript(sampleMarkdownScript)}
              >
                <span>{t('Chèn mẫu', 'Insert Sample')}</span>
              </button>
              <button
                type="button"
                className="ctrl-btn ctrl-btn-primary"
                onClick={() => setIsEditing(true)}
              >
                <Pencil size={11} />
                <span>{t('Sửa', 'Edit')}</span>
              </button>
            </div>
          ) : (
            <button
              type="button"
              className="ctrl-btn ctrl-btn-primary"
              style={{ marginTop: 10 }}
              onClick={() => setIsEditing(true)}
            >
              <Pencil size={12} />
              <span>{t('Sửa', 'Edit')}</span>
            </button>
          )}
        </div>
      ) : (
        <div
          ref={viewportRef}
          className="tp-reader-scroll"
          title={t('Nhấn vào bất kỳ từ nào để nhảy tới vị trí đó', 'Click any word to jump')}
        >
          <div className="tp-reader-content" style={{ fontSize: `${fontSize}px` }}>
            {script.blocks.map(renderBlock)}
          </div>
        </div>
      )}

      {errorMsg && (
        <div className="tp-error-strip">
          <AlertTriangle size={12} color="#f59e0b" style={{ flexShrink: 0 }} />
          <span className="tp-error-text">{errorMsg}</span>
          <button
            type="button"
            className="tp-error-close"
            onClick={clearError}
            aria-label="Dismiss"
          >
            <X size={11} />
          </button>
        </div>
      )}

      <div className="tp-footer">
        <div className="tp-footer-left">
          <button
            type="button"
            className={`tp-play-btn ${isPlaying ? 'tp-play-btn-active' : ''}`}
            disabled={script.speakableCount === 0}
            onClick={togglePlay}
            title={isPlaying ? t('Tạm dừng', 'Pause') : t('Bắt đầu đọc', 'Start Reading')}
          >
            {isPlaying ? <Pause size={12} /> : <Play size={12} />}
          </button>

          <button
            type="button"
            className="tp-icon-btn"
            onClick={reset}
            title={t('Đặt lại', 'Reset')}
          >
            <RotateCcw size={11} />
          </button>

          <div className="tp-mode-switch">
            <button
              type="button"
              className={`tp-mode-btn ${mode === 'auto' ? 'active' : ''}`}
              onClick={() => switchMode('auto')}
            >
              {t('Tự động', 'Auto')}
            </button>
            <button
              type="button"
              className={`tp-mode-btn ${mode === 'voice' ? 'active' : ''}`}
              onClick={() => switchMode('voice')}
            >
              {t('Giọng', 'Voice')}
            </button>
          </div>

          {mode === 'auto' ? (
            <div className="tp-wpm-stepper" title={t('Từ mỗi phút', 'Words per minute')}>
              <button
                type="button"
                className="tp-step-btn"
                onClick={() => handleAdjustWPM(-10)}
              >
                <Minus size={10} />
              </button>
              <span className="tp-wpm-val">{wpm}</span>
              <button
                type="button"
                className="tp-step-btn"
                onClick={() => handleAdjustWPM(10)}
              >
                <Plus size={10} />
              </button>
            </div>
          ) : (
            <div
              className="tp-voice-pill"
              title={
                isSharedMeetingMicActive
                  ? t('Đang dùng chung mic cuộc họp', 'Using meeting mic')
                  : t(
                      'Mic được chia sẻ chỉ-đọc, không ảnh hưởng cuộc họp online',
                      'Microphone is shared read-only cleanly with online meetings'
                    )
              }
            >
              <span
                className={`tp-mic-dot ${
                  isPlaying && mode === 'voice'
                    ? 'live'
                    : isSharedMeetingMicActive
                    ? 'shared'
                    : ''
                }`}
                style={{ transform: `scale(${pulseScale})` }}
              />
              <span>
                {isSharedMeetingMicActive
                  ? t('Mic họp', 'Meeting Mic')
                  : 'Gemini Live'}
              </span>
            </div>
          )}
        </div>

        <div className="tp-footer-actions">
          {compact && (
            <>
              <button
                type="button"
                className="tp-header-btn"
                title={t('Nhập kịch bản từ file (.md, .txt)', 'Import script from file (.md, .txt)')}
                onClick={() => void importFromFile()}
              >
                <FolderOpen size={11} />
              </button>
              {onUpdateFontSize && (
                <>
                  <button
                    type="button"
                    className="tp-header-btn"
                    title={t('Giảm cỡ chữ', 'Decrease font size')}
                    onClick={() => onUpdateFontSize(fontSize - 1.5)}
                  >
                    A-
                  </button>
                  <button
                    type="button"
                    className="tp-header-btn"
                    title={t('Tăng cỡ chữ', 'Increase font size')}
                    onClick={() => onUpdateFontSize(fontSize + 1.5)}
                  >
                    A+
                  </button>
                </>
              )}
              <button
                type="button"
                className="tp-header-btn"
                onClick={() => setIsEditing(true)}
              >
                <Pencil size={10.5} />
                <span>{t('Sửa', 'Edit')}</span>
              </button>
            </>
          )}
          <span className="tp-meta-mono">
            {pct}% · {formatDuration(estSeconds)}
          </span>
        </div>
      </div>
    </div>
  );
};
