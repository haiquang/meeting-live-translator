import React, { useEffect, useRef, useState } from 'react';
import {
  CheckCircle2,
  Copy,
  FileDown,
  Languages,
  MessageSquarePlus,
  Send,
  Sparkles,
} from 'lucide-react';
import {
  AppLanguageCode,
  connectionStateLabel,
} from '../models/appLanguage';
import { domainLocalizedDisplayName, resolveTranslationDomain } from '../models/domains';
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

interface Props {
  uiLanguage: AppLanguageCode;
  t: (vi: string, en: string) => string;
  targetLanguageCode: string;
  translationDomainID: string;
  enableLiveTranslation: boolean;
  summaryIntervalSeconds: number;
  enTranscripts: TranscriptEntry[];
  viTranscripts: TranscriptEntry[];
  summaryNotes: SummaryNote[];
  stageSummaries: StageSummary[];
  questionMessages: QuestionChatMessage[];
  isGeneratingQuestion: boolean;
  translateState: ConnectionState;
  summaryState: ConnectionState;
  refinerState: ConnectionState;
  onChangeTargetLanguage: (code: string) => void;
  onChangeDomain: (domainID: string) => void;
  onToggleLiveTranslation: (enabled: boolean) => void;
  onSendQuestion: (idea: string) => void;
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

export const MainWorkspace: React.FC<Props> = ({
  uiLanguage,
  t,
  targetLanguageCode,
  translationDomainID,
  enableLiveTranslation,
  summaryIntervalSeconds,
  enTranscripts,
  viTranscripts,
  summaryNotes,
  stageSummaries,
  questionMessages,
  isGeneratingQuestion,
  translateState,
  summaryState,
  refinerState,
  onChangeTargetLanguage,
  onChangeDomain,
  onToggleLiveTranslation,
  onSendQuestion,
  onExportSessionMarkdown,
}) => {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const [topHeightPct, setTopHeightPct] = useState(44);
  const [topLeftPct, setTopLeftPct] = useState(34);
  const [bottomLeftPct, setBottomLeftPct] = useState(50);

  const [questionInput, setQuestionInput] = useState('');
  const [copiedKey, setCopiedKey] = useState<string | null>(null);

  const enEndRef = useRef<HTMLDivElement | null>(null);
  const viEndRef = useRef<HTMLDivElement | null>(null);
  const sumEndRef = useRef<HTMLDivElement | null>(null);
  const qEndRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    enEndRef.current?.scrollIntoView({ block: 'end' });
  }, [enTranscripts.length, enTranscripts[enTranscripts.length - 1]?.text]);

  useEffect(() => {
    viEndRef.current?.scrollIntoView({ block: 'end' });
  }, [viTranscripts.length, viTranscripts[viTranscripts.length - 1]?.text]);

  useEffect(() => {
    sumEndRef.current?.scrollIntoView({ block: 'end' });
  }, [summaryNotes.length, summaryNotes[summaryNotes.length - 1]?.rawText]);

  useEffect(() => {
    qEndRef.current?.scrollIntoView({ block: 'end' });
  }, [questionMessages.length, questionMessages[questionMessages.length - 1]?.text]);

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
          {/* Pane 1: Question Coach */}
          <section className="pane-card pane-card-alt" style={{ width: `${topLeftPct}%` }}>
            <div className="pane-header">
              <div className="pane-title">
                <MessageSquarePlus size={14} color="#818cf8" />
                <span>{t('Gợi ý câu hỏi', 'Question Coach')}</span>
              </div>
              <div className="pane-tools">
                <span className="pill-badge">Original Lang</span>
              </div>
            </div>

            <div className="pane-body">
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
                      {msg.text || (msg.isStreaming ? '...' : '')}
                    </div>
                  </div>
                ))
              )}
              <div ref={qEndRef} />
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

            <div className="pane-body">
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
                      <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11, color: 'var(--text-muted)' }}>
                        <span>[{formatTimeRange(note.elapsedStart, note.elapsedEnd)}]</span>
                        {!note.isFinal && (
                          <span style={{ color: '#f59e0b' }}>
                            {t('Đang tóm tắt ngữ cảnh...', 'Summarizing context...')}
                          </span>
                        )}
                      </div>
                      {note.bullets.length > 0 ? (
                        <ul className="summary-list">
                          {note.bullets.map((b, idx) => (
                            <li key={idx}>{b}</li>
                          ))}
                        </ul>
                      ) : note.rawText ? (
                        <div style={{ marginTop: 4 }}>{note.rawText}</div>
                      ) : null}
                    </div>
                  ))}
                </>
              )}
              <div ref={sumEndRef} />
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

            <div className="pane-body">
              {enTranscripts.length === 0 ? (
                <div className="empty-state">
                  {t(
                    'Chưa có transcript. Nhấn "Bắt đầu" khi cuộc họp đang phát âm thanh.',
                    'No transcript yet. Click Start while meeting audio is playing.'
                  )}
                </div>
              ) : (
                enTranscripts.map((entry) => (
                  <div
                    key={entry.id}
                    className={`transcript-row ${!entry.isFinal ? 'transcript-row-draft' : ''}`}
                  >
                    <div className="transcript-meta">
                      <span>{formatClockHMS(entry.timestampMs)}</span>
                      {!entry.isFinal && (
                        <span className="pill-badge pill-badge-accent">LIVE</span>
                      )}
                    </div>
                    <div>{entry.text}</div>
                  </div>
                ))
              )}
              <div ref={enEndRef} />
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

            <div className="pane-body">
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
                  <div
                    key={entry.id}
                    className={`transcript-row ${!entry.isFinal ? 'transcript-row-draft' : ''}`}
                  >
                    <div className="transcript-meta">
                      <span>{formatClockHMS(entry.timestampMs)}</span>
                      {entry.isRefined && (
                        <span className="pill-badge pill-badge-emerald">✓ Refined</span>
                      )}
                      {!entry.isFinal && (
                        <span className="pill-badge pill-badge-accent">{targetLangDisplay}</span>
                      )}
                    </div>
                    <div>{entry.text}</div>
                  </div>
                ))
              )}
              <div ref={viEndRef} />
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
};
