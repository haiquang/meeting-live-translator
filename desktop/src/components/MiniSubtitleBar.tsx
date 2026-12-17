import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  AlertTriangle,
  CheckCircle2,
  Contrast,
  Copy,
  Eye,
  EyeOff,
  Loader2,
  Maximize2,
  Pause,
  Play,
  Send,
  Square,
  Trash2,
  X,
} from 'lucide-react';
import { TeleprompterSessionController } from '../hooks/useTeleprompterSession';
import {
  QuestionChatMessage,
  StageSummary,
  SummaryNote,
  TranscriptEntry,
  targetShortBadge,
} from '../models/types';
import { formatElapsedSeconds } from '../services/formatters';
import { MiniTab, isExpandedMiniTab } from '../services/miniLayout';
import { PlatformBridge } from '../services/platformBridge';
import { useElapsedSeconds } from '../services/telemetryStore';
import { SmoothStreamingText } from './SmoothStreamingText';
import { TeleprompterTab } from './TeleprompterTab';

const MiniElapsedLabel: React.FC<{ isPaused: boolean }> = React.memo(({ isPaused }) => {
  const elapsedSeconds = useElapsedSeconds();
  return (
    <span
      className="elapsed-mono"
      style={{ fontSize: 11, color: isPaused ? '#f59e0b' : undefined }}
    >
      {formatElapsedSeconds(elapsedSeconds)}
    </span>
  );
});
MiniElapsedLabel.displayName = 'MiniElapsedLabel';

interface Props {
  isCapturing: boolean;
  isPaused: boolean;
  targetLanguageCode: string;
  enableLiveTranslation: boolean;
  enableSmoothStreaming: boolean;
  hideFromScreenShare: boolean;
  miniOpacity: number;
  selectedTab: MiniTab;
  onSelectTab: (tab: MiniTab) => void;
  enTranscripts: TranscriptEntry[];
  viTranscripts: TranscriptEntry[];
  summaryNotes: SummaryNote[];
  stageSummaries: StageSummary[];
  questionMessages: QuestionChatMessage[];
  isGeneratingQuestion: boolean;
  errorBanner: string | null;
  onDismissError: () => void;
  onOpenSettings: () => void;
  onSendQuestion: (idea: string) => void;
  onClearQuestions: () => void;
  teleprompter: TeleprompterSessionController;
  teleprompterWPM: number;
  teleprompterFontSize: number;
  onUpdateTeleprompterWPM: (wpm: number) => void;
  onUpdateTeleprompterFontSize: (fontSize: number) => void;
  onToggleHideFromScreenShare: () => void;
  onCycleOpacity: () => void;
  onStart: () => void;
  onStop: () => void;
  onTogglePause: () => void;
  onExpandFull: () => void;
  t: (vi: string, en: string) => string;
}

export const MiniSubtitleBar: React.FC<Props> = React.memo(({
  isCapturing,
  isPaused,
  targetLanguageCode,
  enableLiveTranslation,
  enableSmoothStreaming,
  hideFromScreenShare,
  miniOpacity,
  selectedTab,
  onSelectTab,
  enTranscripts,
  viTranscripts,
  summaryNotes,
  stageSummaries,
  questionMessages,
  isGeneratingQuestion,
  errorBanner,
  onDismissError,
  onOpenSettings,
  onSendQuestion,
  onClearQuestions,
  teleprompter,
  teleprompterWPM,
  teleprompterFontSize,
  onUpdateTeleprompterWPM,
  onUpdateTeleprompterFontSize,
  onToggleHideFromScreenShare,
  onCycleOpacity,
  onStart,
  onStop,
  onTogglePause,
  onExpandFull,
  t,
}) => {
  const [questionInput, setQuestionInput] = useState('');
  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  const viewportRef = useRef<HTMLDivElement | null>(null);
  const trackRafRef = useRef<number | null>(null);
  const questionsListRef = useRef<HTMLDivElement | null>(null);

  const activeTab: MiniTab =
    !enableLiveTranslation && selectedTab === 'translation' ? 'original' : selectedTab;
  const isExpanded = isExpandedMiniTab(activeTab);

  const latestEN = enTranscripts[enTranscripts.length - 1];
  const latestVI = viTranscripts[viTranscripts.length - 1];
  const latestNote = [...summaryNotes]
    .reverse()
    .find((n) => n.bullets.length > 0 || n.rawText.trim().length > 0);
  const latestStage = [...stageSummaries].reverse().find((s) => s.bullets.length > 0);
  const latestQuestion = questionMessages[questionMessages.length - 1];

  const badge = targetShortBadge(targetLanguageCode);
  const opacityPct = Math.round(miniOpacity * 100);

  const scrollCaptionToTail = useCallback(() => {
    const el = viewportRef.current;
    if (!el || trackRafRef.current !== null) return;
    trackRafRef.current = requestAnimationFrame(() => {
      trackRafRef.current = null;
      const node = viewportRef.current;
      if (!node) return;
      const target = Math.max(0, node.scrollHeight - node.clientHeight);
      if (target - node.scrollTop > 1) {
        node.scrollTop = target;
      }
    });
  }, []);

  useEffect(() => {
    scrollCaptionToTail();
  }, [activeTab, latestVI?.id, latestVI?.text, latestEN?.id, latestEN?.text, latestNote?.id, latestNote?.rawText, latestNote?.bullets.length, scrollCaptionToTail]);

  useEffect(() => {
    return () => {
      if (trackRafRef.current !== null) {
        cancelAnimationFrame(trackRafRef.current);
      }
    };
  }, []);

  const scrollQuestionsToBottom = useCallback(() => {
    const el = questionsListRef.current;
    if (!el) return;
    el.scrollTop = Math.max(0, el.scrollHeight - el.clientHeight);
  }, []);

  useEffect(() => {
    if (activeTab === 'questions') {
      scrollQuestionsToBottom();
    }
  }, [activeTab, questionMessages.length, latestQuestion?.text, scrollQuestionsToBottom]);

  const handleCopyQuestion = async (text: string, id: string) => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedKey(id);
      setTimeout(() => setCopiedKey(null), 1500);
    } catch {
      // ignore clipboard errors
    }
  };

  const handleSubmitQuestion = (e: React.FormEvent) => {
    e.preventDefault();
    const clean = questionInput.trim();
    if (!clean || isGeneratingQuestion) return;
    setQuestionInput('');
    onSendQuestion(clean);
  };

  const renderReadingContent = () => {
    if (activeTab === 'translation') {
      return (
        <>
          <span className="mini-tag mini-tag-accent">{badge}</span>
          {latestVI?.text ? (
            <div ref={viewportRef} className="mini-caption-viewport">
              <div key={latestVI.id} className={enableSmoothStreaming ? 'mini-caption-flow mini-caption-turn' : 'mini-caption-flow'}>
                <SmoothStreamingText
                  entryId={latestVI.id}
                  text={latestVI.text}
                  isFinal={latestVI.isFinal}
                  isRefined={latestVI.isRefined}
                  enabled={enableSmoothStreaming}
                  onRevealProgress={scrollCaptionToTail}
                />
              </div>
            </div>
          ) : (
            <span className="mini-caption-muted">
              {isCapturing && isPaused
                ? t('Đang tạm dừng...', 'Paused...')
                : t('Đang lắng nghe...', 'Listening...')}
            </span>
          )}
        </>
      );
    }

    if (activeTab === 'original') {
      return (
        <>
          <span className="mini-tag mini-tag-neutral">ORIG</span>
          {latestEN?.text ? (
            <div ref={viewportRef} className="mini-caption-viewport">
              <div key={latestEN.id} className={enableSmoothStreaming ? 'mini-caption-flow mini-caption-turn' : 'mini-caption-flow'}>
                <SmoothStreamingText
                  entryId={latestEN.id}
                  text={latestEN.text}
                  isFinal={latestEN.isFinal}
                  enabled={enableSmoothStreaming}
                  onRevealProgress={scrollCaptionToTail}
                />
              </div>
            </div>
          ) : (
            <span className="mini-caption-muted">
              {isCapturing && isPaused
                ? t('Đang tạm dừng...', 'Paused...')
                : t('Đang lắng nghe...', 'Listening...')}
            </span>
          )}
        </>
      );
    }

    if (latestNote) {
      const range = `${formatElapsedSeconds(latestNote.elapsedStart)}–${formatElapsedSeconds(latestNote.elapsedEnd)}`;
      const joined =
        latestNote.bullets.length > 0 ? latestNote.bullets.join(' · ') : latestNote.rawText;
      return (
        <>
          <span className="mini-tag mini-tag-accent">{range}</span>
          <div ref={viewportRef} className="mini-caption-viewport">
            <div key={latestNote.id} className={enableSmoothStreaming ? 'mini-caption-flow mini-caption-turn' : 'mini-caption-flow'}>
              <SmoothStreamingText
                entryId={latestNote.id}
                text={joined}
                isFinal={latestNote.isFinal}
                enabled={enableSmoothStreaming}
                onRevealProgress={scrollCaptionToTail}
              />
            </div>
          </div>
        </>
      );
    }

    if (latestStage) {
      return (
        <>
          <span className="mini-tag mini-tag-accent">{`S${latestStage.stageIndex}`}</span>
          <span className="mini-caption">{latestStage.bullets.join(' · ')}</span>
        </>
      );
    }

    return (
      <>
        <span className="mini-tag mini-tag-neutral">NOTE</span>
        <span className="mini-caption-muted">
          {t('Chưa có ghi chú tóm tắt.', 'No summary notes yet.')}
        </span>
      </>
    );
  };

  const renderQuestionsPanel = () => (
    <div className="mini-questions-panel">
      <div className="mini-questions-list" ref={questionsListRef}>
        {questionMessages.length === 0 ? (
          <div className="mini-questions-empty">
            {t(
              'Gõ ý muốn hỏi (VD: "thắc mắc về site và business partner") để AI tạo câu hỏi văn nói bằng ngôn ngữ cuộc họp.',
              'Type what you want to ask (e.g., "clarify site vs business partner") and AI will draft natural spoken questions in the meeting\'s language.'
            )}
          </div>
        ) : (
          questionMessages.map((msg) =>
            msg.role === 'user' ? (
              <div key={msg.id} className="mini-question-bubble mini-question-user">
                {msg.text}
              </div>
            ) : (
              <div
                key={msg.id}
                className={`mini-question-bubble mini-question-ai ${msg.isStreaming ? 'streaming' : ''}`}
              >
                <div className="mini-question-ai-body">
                  {msg.text ? (
                    <SmoothStreamingText
                      entryId={msg.id}
                      text={msg.text}
                      isFinal={!msg.isStreaming}
                      enabled={enableSmoothStreaming}
                      onRevealProgress={scrollQuestionsToBottom}
                    />
                  ) : (
                    <span className="mini-caption-muted">
                      {t('Đang tạo câu hỏi theo ngữ cảnh...', 'Drafting question from context...')}
                    </span>
                  )}
                </div>
                {msg.text && !msg.isStreaming && (
                  <button
                    type="button"
                    className="mini-copy-btn"
                    title={t('Copy câu hỏi', 'Copy question')}
                    onClick={() => void handleCopyQuestion(msg.text, msg.id)}
                  >
                    {copiedKey === msg.id ? <CheckCircle2 size={11} color="#10b981" /> : <Copy size={11} />}
                  </button>
                )}
              </div>
            )
          )
        )}
      </div>

      {errorBanner && (
        <div className="mini-error-strip">
          <AlertTriangle size={11.5} color="#f59e0b" style={{ flexShrink: 0 }} />
          <span className="mini-error-text">{errorBanner}</span>
          {errorBanner.toLowerCase().includes('api key') && (
            <button
              type="button"
              className="mini-action-btn"
              style={{ height: 20, fontSize: 10.5 }}
              onClick={onOpenSettings}
            >
              {t('Mở Cài đặt', 'Open Settings')}
            </button>
          )}
          <button
            type="button"
            className="tp-error-close"
            onClick={onDismissError}
            aria-label="Dismiss"
          >
            <X size={11} />
          </button>
        </div>
      )}

      <form className="mini-question-composer" onSubmit={handleSubmitQuestion}>
        <span className="mini-tag mini-tag-neutral" style={{ marginTop: 0 }}>
          {t('GỐC', 'ORIG')}
        </span>
        <input
          type="text"
          className="mini-question-input"
          value={questionInput}
          onChange={(e) => setQuestionInput(e.target.value)}
          disabled={isGeneratingQuestion}
          placeholder={t('Nhập ý muốn hỏi...', 'Type question idea...')}
        />
        <button
          type="submit"
          className="mini-send-btn"
          disabled={isGeneratingQuestion || !questionInput.trim()}
          title={t('Tạo câu hỏi văn nói dựa trên Summary', 'Draft spoken question from meeting summary')}
        >
          {isGeneratingQuestion ? <Loader2 size={11.5} className="spin" /> : <Send size={11.5} />}
        </button>
        {questionMessages.length > 0 && (
          <button
            type="button"
            className="mini-action-btn"
            style={{ height: 24, padding: '0 6px' }}
            onClick={onClearQuestions}
            title={t('Xóa lịch sử gợi ý câu hỏi', 'Clear question chat history')}
          >
            <Trash2 size={11} />
          </button>
        )}
      </form>
    </div>
  );

  return (
    <div
      className={`mini-bar ${isExpanded ? 'mini-bar-expanded' : ''}`}
      style={
        { '--mini-opacity': String(Math.max(0.25, Math.min(1, miniOpacity))) } as React.CSSProperties
      }
    >
      <div
        className="mini-header"
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('button, input, textarea, select')) return;
          void PlatformBridge.startWindowDrag();
        }}
      >
        <div className="mini-group-left">
          <span
            className="status-dot"
            style={{ background: isCapturing ? (isPaused ? '#f59e0b' : '#10b981') : '#667085' }}
          />
          {!isCapturing ? (
            <button
              type="button"
              className="mini-play-btn mini-play-start"
              onClick={onStart}
              title={t('Bắt đầu', 'Start')}
            >
              <Play size={10} />
            </button>
          ) : (
            <>
              <button
                type="button"
                className="mini-play-btn mini-play-stop"
                onClick={onStop}
                title={t('Dừng', 'Stop')}
              >
                <Square size={9} />
              </button>
              <button
                type="button"
                className={`mini-play-btn ${isPaused ? 'mini-play-start' : 'mini-play-pause'}`}
                onClick={onTogglePause}
                title={isPaused ? t('Tiếp tục', 'Resume') : t('Tạm dừng', 'Pause')}
              >
                {isPaused ? <Play size={10} /> : <Pause size={10} />}
              </button>
            </>
          )}
          <MiniElapsedLabel isPaused={isCapturing && isPaused} />

          <div className="mini-tabs" role="tablist">
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'translation'}
              disabled={!enableLiveTranslation}
              className={`mini-tab ${activeTab === 'translation' ? 'mini-tab-active' : ''}`}
              onClick={() => onSelectTab('translation')}
            >
              {t('Dịch', 'Translation')} · {badge}
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'original'}
              className={`mini-tab ${activeTab === 'original' ? 'mini-tab-active' : ''}`}
              onClick={() => onSelectTab('original')}
            >
              {t('Gốc', 'Original')}
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'summary'}
              className={`mini-tab ${activeTab === 'summary' ? 'mini-tab-active' : ''}`}
              onClick={() => onSelectTab('summary')}
            >
              {t('Tóm tắt', 'Summary')}
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'questions'}
              className={`mini-tab ${activeTab === 'questions' ? 'mini-tab-active' : ''}`}
              onClick={() => onSelectTab('questions')}
            >
              <span>{t('Câu hỏi', 'Questions')}</span>
              {isGeneratingQuestion && <span className="mini-tab-dot" />}
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'teleprompter'}
              className={`mini-tab ${activeTab === 'teleprompter' ? 'mini-tab-active' : ''}`}
              onClick={() => onSelectTab('teleprompter')}
            >
              <span>{t('Thuyết trình', 'Script')}</span>
              {teleprompter.isPlaying && <span className="mini-tab-dot" />}
            </button>
          </div>
        </div>

        <div className="mini-group-right">
          <button
            type="button"
            className={`mini-action-btn ${miniOpacity < 0.99 ? 'mini-action-active' : ''}`}
            onClick={onCycleOpacity}
            title={t('Chuyển nhanh độ trong suốt nền Mini', 'Cycle mini background opacity')}
          >
            <Contrast size={11} />
            <span className="elapsed-mono" style={{ fontSize: 10.5 }}>
              {opacityPct}%
            </span>
          </button>

          <button
            type="button"
            className={`mini-action-btn ${hideFromScreenShare ? 'mini-action-active' : ''}`}
            onClick={onToggleHideFromScreenShare}
            title={t('Ẩn app khi chia sẻ màn hình (Hide from Screen Share)', 'Hide window during screen sharing')}
          >
            {hideFromScreenShare ? <EyeOff size={11} /> : <Eye size={11} />}
          </button>

          <button
            type="button"
            className="mini-action-btn"
            onClick={onExpandFull}
            title={t('Mở rộng giao diện đầy đủ', 'Expand full interface')}
          >
            <Maximize2 size={11} />
            <span>{t('Mở rộng', 'Full')}</span>
          </button>
        </div>
      </div>

      {activeTab === 'questions' ? (
        renderQuestionsPanel()
      ) : activeTab === 'teleprompter' ? (
        <div className="mini-tp-wrap">
          <TeleprompterTab
            compact
            t={t}
            teleprompter={teleprompter}
            wpm={teleprompterWPM}
            fontSize={teleprompterFontSize}
            onUpdateWPM={onUpdateTeleprompterWPM}
            onUpdateFontSize={onUpdateTeleprompterFontSize}
          />
        </div>
      ) : (
        <div className="mini-reading-band">{renderReadingContent()}</div>
      )}
    </div>
  );
});
MiniSubtitleBar.displayName = 'MiniSubtitleBar';
