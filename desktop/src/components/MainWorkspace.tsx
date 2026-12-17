import React, { useCallback, useEffect, useRef, useState } from 'react';
import {
  ArrowDown,
  BookOpen,
  BookText,
  CheckCircle2,
  Copy,
  FileDown,
  FileText,
  Filter,
  FolderOpen,
  Languages,
  Loader2,
  MessageSquarePlus,
  Pencil,
  Send,
  Sparkles,
  X,
} from 'lucide-react';
import {
  AppLanguageCode,
  connectionStateLabel,
} from '../models/appLanguage';
import { domainLocalizedDisplayName, resolveTranslationDomain } from '../models/domains';
import { TeleprompterSessionController } from '../hooks/useTeleprompterSession';
import {
  ConnectionState,
  QuestionChatMessage,
  StageSummary,
  SummaryNote,
  TARGET_LANGUAGES,
  TranscriptEntry,
  targetDisplayName,
} from '../models/types';
import { formatClockHMS, formatTimeRange } from '../services/formatters';
import { DomainPickerPopover } from './DomainPickerPopover';
import { SmoothStreamingText } from './SmoothStreamingText';
import { TeleprompterTab } from './TeleprompterTab';

interface Props {
  uiLanguage: AppLanguageCode;
  t: (vi: string, en: string) => string;
  targetLanguageCode: string;
  translationDomainID: string;
  glossaryContext: string;
  enableLiveTranslation: boolean;
  filterOffTopicChatter: boolean;
  enableSmoothStreaming: boolean;
  summaryIntervalSeconds: number;
  teleprompter: TeleprompterSessionController;
  teleprompterScript: string;
  teleprompterWPM: number;
  teleprompterFontSize: number;
  enTranscripts: TranscriptEntry[];
  viTranscripts: TranscriptEntry[];
  summaryNotes: SummaryNote[];
  stageSummaries: StageSummary[];
  questionMessages: QuestionChatMessage[];
  isGeneratingQuestion: boolean;
  refiningVIEntryIDs: string[];
  translateState: ConnectionState;
  summaryState: ConnectionState;
  refinerState: ConnectionState;
  onChangeTargetLanguage: (code: string) => void;
  onChangeDomain: (domainID: string) => void;
  onApplyGlossaryContext: (glossary: string) => void;
  onRefineTranslationRow: (viEntryID: string) => void;
  onToggleLiveTranslation: (enabled: boolean) => void;
  onToggleFilterOffTopic: (enabled: boolean) => void;
  onToggleSmoothStreaming: (enabled: boolean) => void;
  onUpdateTeleprompterWPM: (wpm: number) => void;
  onUpdateTeleprompterFontSize: (fontSize: number) => void;
  onSendQuestion: (idea: string) => void;
  onDeleteSummaryNote: (noteID: string) => void;
  onExportSessionMarkdown: () => void;
}

function statusDotColor(state: ConnectionState): string {
  switch (state.kind) {
    case 'connected':
      return '#10b981';
    case 'connecting':
    case 'reconnecting':
      return '#f59e0b';
    case 'error':
      return '#ef4444';
    default:
      return '#667085';
  }
}

function useSmoothAutoScroll(depsKey: string) {
  const scrollRef = useRef<HTMLDivElement | null>(null);
  const pinnedRef = useRef(true);
  const [isPinned, setIsPinned] = useState(true);
  const rafRef = useRef<number | null>(null);
  const animActiveRef = useRef(false);

  const stepScroll = useCallback(() => {
    const el = scrollRef.current;
    if (!el || !pinnedRef.current) {
      rafRef.current = null;
      animActiveRef.current = false;
      return;
    }
    const target = Math.max(0, el.scrollHeight - el.clientHeight);
    const diff = target - el.scrollTop;
    if (diff <= 1) {
      el.scrollTop = target;
      rafRef.current = null;
      animActiveRef.current = false;
      return;
    }
    el.scrollTop += Math.max(1, diff * 0.28);
    rafRef.current = requestAnimationFrame(stepScroll);
  }, []);

  const nudgeToBottom = useCallback(() => {
    if (!pinnedRef.current || animActiveRef.current) return;
    animActiveRef.current = true;
    rafRef.current = requestAnimationFrame(stepScroll);
  }, [stepScroll]);

  const jumpToBottom = useCallback(() => {
    pinnedRef.current = true;
    setIsPinned(true);
    nudgeToBottom();
  }, [nudgeToBottom]);

  const onScroll = useCallback(() => {
    const el = scrollRef.current;
    if (!el) return;
    const distanceFromBottom = el.scrollHeight - el.clientHeight - el.scrollTop;
    const nearBottom = distanceFromBottom <= 48;
    if (nearBottom !== pinnedRef.current) {
      pinnedRef.current = nearBottom;
      setIsPinned(nearBottom);
    }
  }, []);

  useEffect(() => {
    nudgeToBottom();
  }, [depsKey, nudgeToBottom]);

  useEffect(() => {
    return () => {
      if (rafRef.current !== null) {
        cancelAnimationFrame(rafRef.current);
      }
    };
  }, []);

  return { scrollRef, isPinned, onScroll, nudgeToBottom, jumpToBottom };
}

interface TranscriptRowItemProps {
  entry: TranscriptEntry;
  badgeLabel?: string;
  showRefinedBadge: boolean;
  enableSmoothStreaming: boolean;
  canRefine?: boolean;
  isRefining?: boolean;
  refineTooltip?: string;
  onRefine?: (id: string) => void;
  onRevealProgress?: () => void;
}

const TranscriptRowItem: React.FC<TranscriptRowItemProps> = React.memo(
  ({
    entry,
    badgeLabel,
    showRefinedBadge,
    enableSmoothStreaming,
    canRefine = false,
    isRefining = false,
    refineTooltip,
    onRefine,
    onRevealProgress,
  }) => (
    <div className={`transcript-row ${!entry.isFinal ? 'transcript-row-draft' : ''}`}>
      <div className="transcript-meta">
        <span>{formatClockHMS(entry.timestampMs)}</span>
        {showRefinedBadge && entry.isRefined && (
          <span className="pill-badge pill-badge-emerald">✓ Refined</span>
        )}
        {!entry.isFinal && badgeLabel && (
          <span className="pill-badge pill-badge-accent">{badgeLabel}</span>
        )}
        {canRefine && entry.isFinal && onRefine && (
          <button
            type="button"
            className={`row-refine-btn ${isRefining ? 'refining' : ''}`}
            disabled={isRefining}
            onClick={() => onRefine(entry.id)}
            title={refineTooltip}
            aria-label={refineTooltip}
          >
            {isRefining ? <Loader2 size={11} className="spin" /> : <Sparkles size={11} />}
          </button>
        )}
      </div>
      <div>
        <SmoothStreamingText
          entryId={entry.id}
          text={entry.text}
          isFinal={entry.isFinal}
          isRefined={entry.isRefined}
          enabled={enableSmoothStreaming}
          onRevealProgress={onRevealProgress}
        />
      </div>
    </div>
  )
);
TranscriptRowItem.displayName = 'TranscriptRowItem';

interface QuickContextPopoverProps {
  glossaryContext: string;
  t: (vi: string, en: string) => string;
  onApply: (glossary: string) => void;
}

const QuickContextPopover: React.FC<QuickContextPopoverProps> = ({
  glossaryContext,
  t,
  onApply,
}) => {
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState(glossaryContext);
  const hasContext = glossaryContext.trim().length > 0;

  return (
    <div className="popover-anchor">
      <button
        type="button"
        className={`ctrl-btn ${hasContext ? 'ctrl-btn-active' : ''}`}
        style={{ height: 26, padding: '0 8px', fontSize: 11.5 }}
        onClick={() => {
          setDraft(glossaryContext);
          setOpen((v) => !v);
        }}
        title={t(
          'Nhập nhanh từ khóa, tên người, hệ thống để dịch live chuẩn ngay từ lượt đầu',
          'Quickly add names, projects, or terms for accurate first-pass live translation'
        )}
      >
        <BookText size={12} />
        <span>{t('Ngữ cảnh', 'Context')}</span>
        {hasContext && <span className="quick-context-dot" />}
      </button>

      {open && (
        <>
          <div style={{ position: 'fixed', inset: 0, zIndex: 55 }} onClick={() => setOpen(false)} />
          <div className="quick-context-popover">
            <div style={{ fontWeight: 600, fontSize: 12.5 }}>
              {t('Ngữ cảnh & Từ khóa cuộc họp', 'Meeting Context & Keywords')}
            </div>
            <div style={{ fontSize: 11.5, color: 'var(--text-secondary)', lineHeight: 1.4 }}>
              {t(
                'Nhập tên người, dự án, thuật ngữ để dịch live chuẩn ngay từ lượt đầu.',
                'Add names, projects, or terms so live translation gets them right on the first pass.'
              )}
            </div>
            <textarea
              autoFocus
              className="field-textarea"
              value={draft}
              onChange={(e) => setDraft(e.target.value)}
              placeholder={t(
                'VD: Họp EUDR với Fabien, Isabelle; hệ thống Upchain, pre-prod 2, test tenant',
                'e.g. EUDR meeting with Fabien, Isabelle; Upchain, pre-prod 2, test tenant'
              )}
            />
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
              <button
                type="button"
                className="ctrl-btn"
                disabled={!draft.trim() && !glossaryContext.trim()}
                onClick={() => {
                  setDraft('');
                  onApply('');
                  setOpen(false);
                }}
              >
                {t('Xóa', 'Clear')}
              </button>
              <button
                type="button"
                className="ctrl-btn ctrl-btn-primary"
                onClick={() => {
                  onApply(draft);
                  setOpen(false);
                }}
              >
                {t('Áp dụng ngay', 'Apply now')}
              </button>
            </div>
          </div>
        </>
      )}
    </div>
  );
};

export const MainWorkspace: React.FC<Props> = React.memo(({
  uiLanguage,
  t,
  targetLanguageCode,
  translationDomainID,
  glossaryContext,
  enableLiveTranslation,
  filterOffTopicChatter,
  enableSmoothStreaming,
  summaryIntervalSeconds,
  teleprompter,
  teleprompterScript,
  teleprompterWPM,
  teleprompterFontSize,
  enTranscripts,
  viTranscripts,
  summaryNotes,
  stageSummaries,
  questionMessages,
  isGeneratingQuestion,
  refiningVIEntryIDs,
  translateState,
  summaryState,
  refinerState,
  onChangeTargetLanguage,
  onChangeDomain,
  onApplyGlossaryContext,
  onRefineTranslationRow,
  onToggleLiveTranslation,
  onToggleFilterOffTopic,
  onToggleSmoothStreaming,
  onUpdateTeleprompterWPM,
  onUpdateTeleprompterFontSize,
  onSendQuestion,
  onDeleteSummaryNote,
  onExportSessionMarkdown,
}) => {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [topHeightPct, setTopHeightPct] = useState(44);
  const [topLeftPct, setTopLeftPct] = useState(34);
  const [bottomLeftPct, setBottomLeftPct] = useState(50);

  const [assistantTab, setAssistantTab] = useState<'questions' | 'teleprompter'>('questions');
  const [questionInput, setQuestionInput] = useState('');
  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  const lastEN = enTranscripts[enTranscripts.length - 1];
  const lastVI = viTranscripts[viTranscripts.length - 1];
  const lastNote = summaryNotes[summaryNotes.length - 1];
  const lastQ = questionMessages[questionMessages.length - 1];

  const enScroll = useSmoothAutoScroll(`${enTranscripts.length}:${lastEN?.text ?? ''}`);
  const viScroll = useSmoothAutoScroll(`${viTranscripts.length}:${lastVI?.text ?? ''}`);
  const sumScroll = useSmoothAutoScroll(`${summaryNotes.length}:${lastNote?.rawText ?? ''}`);
  const qScroll = useSmoothAutoScroll(`${questionMessages.length}:${lastQ?.text ?? ''}`);

  const startDragHorizontal = (e: React.PointerEvent) => {
    e.preventDefault();
    const box = containerRef.current?.getBoundingClientRect();
    if (!box) return;
    const onMove = (ev: PointerEvent) => {
      const pct = ((ev.clientY - box.top) / box.height) * 100;
      setTopHeightPct(Math.max(24, Math.min(72, pct)));
    };
    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  const startDragVertical = (which: 'top' | 'bottom') => (e: React.PointerEvent) => {
    e.preventDefault();
    const box = containerRef.current?.getBoundingClientRect();
    if (!box) return;
    const onMove = (ev: PointerEvent) => {
      const pct = ((ev.clientX - box.left) / box.width) * 100;
      if (which === 'top') {
        setTopLeftPct(Math.max(20, Math.min(60, pct)));
      } else {
        setBottomLeftPct(Math.max(24, Math.min(76, pct)));
      }
    };
    const onUp = () => {
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerup', onUp);
    };
    window.addEventListener('pointermove', onMove);
    window.addEventListener('pointerup', onUp);
  };

  const copyText = async (text: string, key: string) => {
    try {
      await navigator.clipboard.writeText(text);
      setCopiedKey(key);
      setTimeout(() => setCopiedKey(null), 1600);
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

  const domain = resolveTranslationDomain(translationDomainID);
  const targetLangDisplay = targetDisplayName(targetLanguageCode, uiLanguage === 'vi');

  return (
    <>
      <div className="workspace-grid" ref={containerRef}>
        {/* TOP ROW: Question Coach + Summary */}
        <div className="workspace-row" style={{ height: `${topHeightPct}%` }}>
          {/* Pane 1: Question Coach + Presentation Teleprompter */}
          <section className="pane-card pane-card-alt" style={{ width: `${topLeftPct}%` }}>
            <div className="pane-header">
              <div className="pane-tab-group">
                <button
                  type="button"
                  className={`pane-tab-btn ${assistantTab === 'questions' ? 'active' : ''}`}
                  onClick={() => setAssistantTab('questions')}
                >
                  <MessageSquarePlus size={12.5} color={assistantTab === 'questions' ? '#2dd4bf' : undefined} />
                  <span>{t('Câu hỏi', 'Questions')}</span>
                </button>
                <button
                  type="button"
                  className={`pane-tab-btn ${assistantTab === 'teleprompter' ? 'active' : ''}`}
                  onClick={() => {
                    setAssistantTab('teleprompter');
                    if (!teleprompterScript.trim()) {
                      teleprompter.setIsEditing(true);
                    }
                  }}
                >
                  <FileText size={12.5} color={assistantTab === 'teleprompter' ? '#2dd4bf' : undefined} />
                  <span>{t('Thuyết trình', 'Script')}</span>
                </button>
              </div>
              <div className="pane-tools">
                {assistantTab === 'questions' ? (
                  <span className="pill-badge">Original Lang</span>
                ) : (
                  <>
                    <button
                      type="button"
                      className="tp-header-btn"
                      title={t('Nhập kịch bản từ file (.md, .txt)', 'Import script from file (.md, .txt)')}
                      onClick={() => void teleprompter.importFromFile()}
                    >
                      <FolderOpen size={11} />
                    </button>
                    <button
                      type="button"
                      className="tp-header-btn"
                      title={t('Giảm cỡ chữ', 'Decrease font size')}
                      onClick={() => onUpdateTeleprompterFontSize(teleprompterFontSize - 1.5)}
                    >
                      A-
                    </button>
                    <button
                      type="button"
                      className="tp-header-btn"
                      title={t('Tăng cỡ chữ', 'Increase font size')}
                      onClick={() => onUpdateTeleprompterFontSize(teleprompterFontSize + 1.5)}
                    >
                      A+
                    </button>
                    <button
                      type="button"
                      className={`tp-header-btn ${teleprompter.isEditing ? 'active' : ''}`}
                      onClick={() => teleprompter.setIsEditing(!teleprompter.isEditing)}
                    >
                      {teleprompter.isEditing ? <BookOpen size={11} /> : <Pencil size={11} />}
                      <span>{teleprompter.isEditing ? t('Đọc', 'Read') : t('Sửa', 'Edit')}</span>
                    </button>
                  </>
                )}
              </div>
            </div>

            {assistantTab === 'teleprompter' ? (
              <TeleprompterTab
                t={t}
                teleprompter={teleprompter}
                wpm={teleprompterWPM}
                fontSize={teleprompterFontSize}
                onUpdateWPM={onUpdateTeleprompterWPM}
              />
            ) : (
              <>
                <div className="pane-body-wrap">
                  <div className="pane-body" ref={qScroll.scrollRef} onScroll={qScroll.onScroll}>
                    {questionMessages.length === 0 ? (
                      <div className="empty-state">
                        <div style={{ fontWeight: 600, color: 'var(--text-secondary)' }}>
                          {t('Chưa có câu hỏi nào.', 'No questions yet.')}
                        </div>
                        <div style={{ fontSize: 12 }}>
                          {t(
                            'Nhập ý bạn muốn hỏi bên dưới; AI sẽ đọc Tóm tắt & Transcript để viết thành câu hỏi tự nhiên bằng ngôn ngữ của cuộc họp.',
                            'Type your question idea below; AI uses the Summary & Transcript to phrase it naturally in the meeting language.'
                          )}
                        </div>
                      </div>
                    ) : (
                      questionMessages.map((msg) => (
                        <div
                          key={msg.id}
                          className={`question-bubble ${
                            msg.role === 'user' ? 'question-user' : 'question-ai'
                          }`}
                        >
                          <div
                            style={{
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'space-between',
                              gap: 8,
                              marginBottom: 3,
                              fontSize: 10.5,
                              color: 'var(--text-muted)',
                            }}
                          >
                            <span>{msg.role === 'user' ? t('Ý muốn hỏi', 'Your Idea') : t('Câu hỏi gợi ý', 'Suggested Question')}</span>
                            <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                              <span>{formatClockHMS(msg.timestampMs)}</span>
                              {msg.role === 'assistant' && msg.text && !msg.isStreaming && (
                                <button
                                  type="button"
                                  className="ctrl-btn"
                                  style={{ height: 20, padding: '0 5px', fontSize: 10.5 }}
                                  onClick={() => void copyText(msg.text, msg.id)}
                                >
                                  {copiedKey === msg.id ? <CheckCircle2 size={11} color="#10b981" /> : <Copy size={11} />}
                                </button>
                              )}
                            </div>
                          </div>
                          <div style={{ whiteSpace: 'pre-wrap' }}>
                            {msg.role === 'assistant' && msg.text ? (
                              <SmoothStreamingText
                                entryId={msg.id}
                                text={msg.text}
                                isFinal={!msg.isStreaming}
                                enabled={enableSmoothStreaming}
                                onRevealProgress={qScroll.nudgeToBottom}
                              />
                            ) : (
                              msg.text || (msg.isStreaming ? '...' : '')
                            )}
                          </div>
                        </div>
                      ))
                    )}
                  </div>
                  {!qScroll.isPinned && questionMessages.length > 0 && (
                    <button type="button" className="jump-latest-btn" onClick={qScroll.jumpToBottom}>
                      <ArrowDown size={11} />
                      <span>{t('Mới nhất', 'Latest')}</span>
                    </button>
                  )}
                </div>

                <form className="question-composer" onSubmit={handleSubmitQuestion}>
                  <input
                    type="text"
                    className="question-input"
                    value={questionInput}
                    onChange={(e) => setQuestionInput(e.target.value)}
                    placeholder={t(
                      'Nhập ý muốn hỏi (VD: hỏi về site & business partner)...',
                      'Type what you want to ask (e.g. ask about rollout risks)...'
                    )}
                  />
                  <button
                    type="submit"
                    className="ctrl-btn ctrl-btn-primary"
                    disabled={isGeneratingQuestion || !questionInput.trim()}
                    title={t('Tạo câu hỏi', 'Generate question')}
                  >
                    <Send size={13} />
                  </button>
                </form>
              </>
            )}
          </section>

          <div
            className="divider-vertical"
            onPointerDown={startDragVertical('top')}
            onDoubleClick={() => setTopLeftPct(34)}
            title="Drag to resize · Double-click to reset"
          />

          {/* Pane 2: Summary Notes & Stages */}
          <section className="pane-card" style={{ flex: 1 }}>
            <div className="pane-header">
              <div className="pane-title">
                <Sparkles size={14} color="#10b981" />
                <span>{t('Tóm tắt diễn biến cuộc họp', 'Meeting Progress Summary')}</span>
              </div>
              <div className="pane-tools">
                <button
                  type="button"
                  className={`ctrl-btn ${filterOffTopicChatter ? 'ctrl-btn-active' : ''}`}
                  style={{ height: 24, padding: '0 8px', fontSize: 11.5 }}
                  aria-pressed={filterOffTopicChatter}
                  onClick={() => onToggleFilterOffTopic(!filterOffTopicChatter)}
                  title={t(
                    'Bật/tắt lọc chuyện cá nhân & ngoài lề cho Tóm tắt và Biên bản (tắt mặc định)',
                    'Toggle off-topic & small-talk filter for summaries and meeting minutes (off by default)'
                  )}
                >
                  <Filter size={11} />
                  <span>{t('Lọc ngoài lề', 'Filter off-topic')}</span>
                </button>
                <span className="pill-badge">
                  {enableLiveTranslation
                    ? `${summaryIntervalSeconds}s`
                    : t('Tóm tắt từ Transcript gốc', 'Summary from Original Transcript')}
                </span>
                <button
                  type="button"
                  className="ctrl-btn"
                  style={{ height: 24, padding: '0 8px', fontSize: 11.5 }}
                  onClick={onExportSessionMarkdown}
                  disabled={enTranscripts.length === 0 && summaryNotes.length === 0}
                >
                  <FileDown size={12} />
                  <span>{t('Lưu .md', 'Save .md')}</span>
                </button>
              </div>
            </div>

            <div className="pane-body-wrap">
              <div className="pane-body" ref={sumScroll.scrollRef} onScroll={sumScroll.onScroll}>
                {stageSummaries.length === 0 && summaryNotes.length === 0 ? (
                  <div className="empty-state">
                    <div style={{ fontWeight: 600, color: 'var(--text-secondary)' }}>
                      {t('Chưa có tóm tắt', 'No summary yet')}
                    </div>
                    <div style={{ fontSize: 12 }}>
                      {t(
                        'Mỗi khoảng thời gian (30s) hệ thống sẽ chốt các ý chính (±8s ngữ cảnh liên tục).',
                        'Key bullet points are captured per interval with ±8s rolling context.'
                      )}
                    </div>
                  </div>
                ) : (
                  <>
                    {stageSummaries.map((st) => (
                      <div key={st.id} className="summary-card summary-card-stage">
                        <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11.5, fontWeight: 700, color: '#a5b4fc' }}>
                          <span>STAGE {st.stageIndex}</span>
                          <span>{formatTimeRange(st.elapsedStart, st.elapsedEnd)}</span>
                        </div>
                        <ul className="summary-list">
                          {st.bullets.map((b, idx) => (
                            <li key={idx}>{b}</li>
                          ))}
                        </ul>
                      </div>
                    ))}

                    {summaryNotes.map((note) => (
                      <div key={note.id} className="summary-card">
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 11, color: 'var(--text-muted)' }}>
                          <span>[{formatTimeRange(note.elapsedStart, note.elapsedEnd)}]</span>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                            {!note.isFinal ? (
                              <span style={{ color: '#f59e0b' }}>
                                {t('Đang tóm tắt ngữ cảnh...', 'Summarizing context...')}
                              </span>
                            ) : (
                              <button
                                type="button"
                                className="summary-delete-btn"
                                onClick={() => onDeleteSummaryNote(note.id)}
                                title={t(
                                  'Xóa ghi chú này (không lưu và không đưa vào biên bản)',
                                  'Delete this note (exclude from auto-save & meeting minutes)'
                                )}
                                aria-label={t(
                                  'Xóa ghi chú này (không lưu và không đưa vào biên bản)',
                                  'Delete this note (exclude from auto-save & meeting minutes)'
                                )}
                              >
                                <X size={11} />
                              </button>
                            )}
                          </div>
                        </div>
                        {note.bullets.length > 0 ? (
                          <ul className="summary-list">
                            {note.bullets.map((b, idx) => (
                              <li key={idx}>
                                <SmoothStreamingText
                                  entryId={`${note.id}-b${idx}`}
                                  text={b}
                                  isFinal={note.isFinal}
                                  enabled={enableSmoothStreaming}
                                  onRevealProgress={!note.isFinal ? sumScroll.nudgeToBottom : undefined}
                                />
                              </li>
                            ))}
                          </ul>
                        ) : note.rawText ? (
                          <div style={{ marginTop: 4, whiteSpace: 'pre-wrap', lineHeight: 1.45 }}>
                            <SmoothStreamingText
                              entryId={note.id}
                              text={note.rawText}
                              isFinal={note.isFinal}
                              enabled={enableSmoothStreaming}
                              onRevealProgress={!note.isFinal ? sumScroll.nudgeToBottom : undefined}
                            />
                          </div>
                        ) : null}
                      </div>
                    ))}
                  </>
                )}
              </div>
              {!sumScroll.isPinned && (stageSummaries.length > 0 || summaryNotes.length > 0) && (
                <button type="button" className="jump-latest-btn" onClick={sumScroll.jumpToBottom}>
                  <ArrowDown size={11} />
                  <span>{t('Mới nhất', 'Latest')}</span>
                </button>
              )}
            </div>
          </section>
        </div>

        <div
          className="divider-horizontal"
          onPointerDown={startDragHorizontal}
          onDoubleClick={() => setTopHeightPct(44)}
          title="Drag to resize · Double-click to reset"
        />

        {/* BOTTOM ROW: Original Transcript + Live Translation */}
        <div className="workspace-row" style={{ flex: 1 }}>
          {/* Pane 3: Original Transcript */}
          <section className="pane-card" style={{ width: `${bottomLeftPct}%` }}>
            <div className="pane-header">
              <div className="pane-title">
                <span>{t('Transcript gốc', 'Original Transcript')}</span>
              </div>
              <div className="pane-tools">
                <span className="pill-badge">AUTO → ORIG</span>
                <span className="pill-badge">{enTranscripts.length}</span>
              </div>
            </div>

            <div className="pane-body-wrap">
              <div className="pane-body" ref={enScroll.scrollRef} onScroll={enScroll.onScroll}>
                {enTranscripts.length === 0 ? (
                  <div className="empty-state">
                    {t(
                      'Chưa có transcript. Nhấn "Bắt đầu" khi cuộc họp đang phát âm thanh.',
                      'No transcript yet. Click Start while meeting audio is playing.'
                    )}
                  </div>
                ) : (
                  enTranscripts.map((entry) => (
                    <TranscriptRowItem
                      key={entry.id}
                      entry={entry}
                      badgeLabel="LIVE"
                      showRefinedBadge={false}
                      enableSmoothStreaming={enableSmoothStreaming}
                      onRevealProgress={!entry.isFinal ? enScroll.nudgeToBottom : undefined}
                    />
                  ))
                )}
              </div>
              {!enScroll.isPinned && enTranscripts.length > 0 && (
                <button type="button" className="jump-latest-btn" onClick={enScroll.jumpToBottom}>
                  <ArrowDown size={11} />
                  <span>{t('Mới nhất', 'Latest')}</span>
                </button>
              )}
            </div>
          </section>

          <div
            className="divider-vertical"
            onPointerDown={startDragVertical('bottom')}
            onDoubleClick={() => setBottomLeftPct(50)}
            title="Drag to resize · Double-click to reset"
          />

          {/* Pane 4: Live Translation */}
          <section className="pane-card pane-card-alt" style={{ flex: 1 }}>
            <div className="pane-header">
              <div className="pane-title">
                <Languages size={14} color="#5e7cff" />
                <span>{t('Dịch trực tiếp', 'Live Translation')}</span>
              </div>

              <div className="pane-tools">
                <DomainPickerPopover
                  selectedDomainID={translationDomainID}
                  uiLanguage={uiLanguage}
                  t={t}
                  onSelect={onChangeDomain}
                />

                <QuickContextPopover
                  glossaryContext={glossaryContext}
                  t={t}
                  onApply={onApplyGlossaryContext}
                />

                <select
                  className="ctrl-select"
                  style={{ height: 26, maxWidth: 140 }}
                  value={targetLanguageCode}
                  disabled={!enableLiveTranslation}
                  onChange={(e) => onChangeTargetLanguage(e.target.value)}
                  title={t('Chọn ngôn ngữ đích cho phần Dịch trực tiếp và Tóm tắt', 'Select target language')}
                >
                  {TARGET_LANGUAGES.map((lang) => (
                    <option key={lang.code} value={lang.code}>
                      {uiLanguage === 'vi' ? lang.displayNameVI : lang.displayNameNative}
                    </option>
                  ))}
                </select>

                <button
                  type="button"
                  className={`ctrl-btn ${enableLiveTranslation ? 'ctrl-btn-active' : ''}`}
                  style={{ height: 26, padding: '0 8px', fontSize: 11.5 }}
                  onClick={() => onToggleLiveTranslation(!enableLiveTranslation)}
                  title={t(
                    'Bật/tắt dịch trực tiếp; khi tắt, phần Tóm tắt vẫn hoạt động từ transcript gốc',
                    'Toggle live translation; when off, Summary continues from original transcript'
                  )}
                >
                  {enableLiveTranslation ? 'ON' : 'OFF'}
                </button>
              </div>
            </div>

            <div className="pane-body-wrap">
              <div className="pane-body" ref={viScroll.scrollRef} onScroll={viScroll.onScroll}>
                {!enableLiveTranslation ? (
                  <div className="empty-state">
                    <div style={{ fontWeight: 600, color: 'var(--text-secondary)' }}>
                      {t('Dịch trực tiếp đang tắt', 'Live Translation is Off')}
                    </div>
                    <div style={{ fontSize: 12 }}>
                      {t(
                        'App chỉ nhận transcript gốc để tiết kiệm chi phí. Phần Tóm tắt phía trên vẫn chạy bình thường từ transcript gốc.',
                        'Only capturing original transcript to reduce cost. The Summary panel above continues from the original transcript.'
                      )}
                    </div>
                  </div>
                ) : viTranscripts.length === 0 ? (
                  <div className="empty-state">
                    {t(
                      'Bản dịch sẽ hiển thị ngay khi có câu nói bằng lời.',
                      'Live translation appears as soon as spoken audio arrives.'
                    )}
                  </div>
                ) : (
                  viTranscripts.map((entry) => (
                    <TranscriptRowItem
                      key={entry.id}
                      entry={entry}
                      badgeLabel={targetLangDisplay}
                      showRefinedBadge={true}
                      enableSmoothStreaming={enableSmoothStreaming}
                      canRefine={true}
                      isRefining={refiningVIEntryIDs.includes(entry.id)}
                      refineTooltip={t(
                        'Dịch chuẩn lại câu này theo ngữ cảnh cuộc họp',
                        'Re-translate this line with full meeting context'
                      )}
                      onRefine={onRefineTranslationRow}
                      onRevealProgress={!entry.isFinal ? viScroll.nudgeToBottom : undefined}
                    />
                  ))
                )}
              </div>
              {!viScroll.isPinned && enableLiveTranslation && viTranscripts.length > 0 && (
                <button type="button" className="jump-latest-btn" onClick={viScroll.jumpToBottom}>
                  <ArrowDown size={11} />
                  <span>{t('Mới nhất', 'Latest')}</span>
                </button>
              )}
            </div>
          </section>
        </div>
      </div>

      {/* Bottom Status Bar */}
      <footer className="status-footer">
        <div className="status-dots">
          <span className="status-dot-item">
            <span className="status-dot" style={{ background: statusDotColor(translateState) }} />
            <span>Translate: {connectionStateLabel(translateState, uiLanguage)}</span>
          </span>
          <span className="status-dot-item">
            <span className="status-dot" style={{ background: statusDotColor(summaryState) }} />
            <span>Summary: {connectionStateLabel(summaryState, uiLanguage)}</span>
          </span>
          <span className="status-dot-item">
            <span className="status-dot" style={{ background: statusDotColor(refinerState) }} />
            <span>Refiner: {connectionStateLabel(refinerState, uiLanguage)}</span>
          </span>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <button
            type="button"
            className={`status-toggle-pill ${enableSmoothStreaming ? 'active' : ''}`}
            aria-pressed={enableSmoothStreaming}
            onClick={() => onToggleSmoothStreaming(!enableSmoothStreaming)}
            title={t(
              'Bật: hiển thị chữ mượt từng cụm từ · Tắt: hiển thị theo từng batch như cũ',
              'On: smooth adaptive text reveal · Off: classic batch display'
            )}
          >
            <span className="status-toggle-dot" />
            <span>
              {enableSmoothStreaming
                ? t('Hiển thị: Mượt', 'Display: Smooth')
                : t('Hiển thị: Batch', 'Display: Batch')}
            </span>
          </button>
          <span style={{ color: 'var(--text-muted)' }}>
            {domainLocalizedDisplayName(domain, uiLanguage)}
          </span>
          <span style={{ color: 'var(--text-muted)' }}>
            Shortcut: Ctrl+Shift+M
          </span>
        </div>
      </footer>
    </>
  );
});
MainWorkspace.displayName = 'MainWorkspace';
