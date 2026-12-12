import React, { useMemo, useState } from 'react';
import {
  CheckCircle2,
  CloudUpload,
  Copy,
  ExternalLink,
  FileDown,
  FileText,
  FolderOpen,
  History,
  RefreshCw,
  Sparkles,
  X,
} from 'lucide-react';
import { SavedMeetingSession } from '../models/types';
import { PlatformBridge } from '../services/platformBridge';

interface Props {
  open: boolean;
  onClose: () => void;
  savedSessions: SavedMeetingSession[];
  isRefreshingHistory: boolean;
  selectedHistoryFilePath: string | null;
  selectedHistorySummary: SavedMeetingSession | null;
  externalHistorySession: SavedMeetingSession | null;
  hasCurrentContent: boolean;
  titleInput: string;
  attendeesInput: string;
  markdown: string;
  isGenerating: boolean;
  statusMessage: string;
  errorMessage: string | null;
  usedModel: string | null;
  isSyncingDrive: boolean;
  driveSyncNotice: string | null;
  driveSyncError: string | null;
  driveFolderURL: string | null;
  onRefreshHistory: () => void;
  onSelectHistory: (filePath: string | null) => void;
  onChooseExternalFile: () => void;
  onTitleChange: (val: string) => void;
  onAttendeesChange: (val: string) => void;
  onMarkdownChange: (val: string) => void;
  onGenerate: () => void;
  onCancel: () => void;
  onExport: (format: 'docx' | 'pdf' | 'md') => void;
  onForceSyncDrive: () => void;
  t: (vi: string, en: string) => string;
}

/** Lightweight safe Markdown -> HTML renderer for the official preview tab */
function renderSafeMarkdownHTML(md: string): string {
  const esc = (s: string) =>
    s
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;');

  const inline = (s: string) => {
    let out = esc(s);
    out = out.replace(/`([^`]+)`/g, '<code>$1</code>');
    out = out.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
    out = out.replace(/_([^_]+)_/g, '<em>$1</em>');
    return out;
  };

  const lines = md.split(/\r?\n/);
  const html: string[] = [];
  let inList = false;
  let i = 0;

  const closeList = () => {
    if (inList) {
      html.push('</ul>');
      inList = false;
    }
  };

  while (i < lines.length) {
    const line = lines[i].trim();
    if (!line) {
      closeList();
      i += 1;
      continue;
    }

    if (line.startsWith('|') && i + 1 < lines.length && lines[i + 1].includes('---')) {
      closeList();
      const splitRow = (r: string) =>
        r
          .replace(/^\|/, '')
          .replace(/\|$/, '')
          .split('|')
          .map((c) => c.trim());
      const headers = splitRow(line);
      i += 2;
      const bodyRows: string[][] = [];
      while (i < lines.length && lines[i].trim().startsWith('|')) {
        bodyRows.push(splitRow(lines[i].trim()));
        i += 1;
      }
      html.push('<table><thead><tr>');
      for (const h of headers) html.push(`<th>${inline(h)}</th>`);
      html.push('</tr></thead><tbody>');
      for (const r of bodyRows) {
        html.push('<tr>');
        for (let c = 0; c < headers.length; c += 1) {
          html.push(`<td>${inline(r[c] ?? '')}</td>`);
        }
        html.push('</tr>');
      }
      html.push('</tbody></table>');
      continue;
    }

    if (line.startsWith('# ')) {
      closeList();
      html.push(`<h1>${inline(line.slice(2))}</h1>`);
    } else if (line.startsWith('## ')) {
      closeList();
      html.push(`<h2>${inline(line.slice(3))}</h2>`);
    } else if (line.startsWith('### ')) {
      closeList();
      html.push(`<h3>${inline(line.slice(4))}</h3>`);
    } else if (line.startsWith('> ')) {
      closeList();
      html.push(`<blockquote>${inline(line.slice(2))}</blockquote>`);
    } else if (/^([-*•]|\d+\.)\s+/.test(line)) {
      if (!inList) {
        html.push('<ul>');
        inList = true;
      }
      html.push(`<li>${inline(line.replace(/^([-*•]|\d+\.)\s+/, ''))}</li>`);
    } else {
      closeList();
      html.push(`<p>${inline(line)}</p>`);
    }
    i += 1;
  }
  closeList();
  return html.join('');
}

export const MeetingMinutesModal: React.FC<Props> = ({
  open,
  onClose,
  savedSessions,
  isRefreshingHistory,
  selectedHistoryFilePath,
  selectedHistorySummary,
  externalHistorySession,
  hasCurrentContent,
  titleInput,
  attendeesInput,
  markdown,
  isGenerating,
  statusMessage,
  errorMessage,
  usedModel,
  isSyncingDrive,
  driveSyncNotice,
  driveSyncError,
  driveFolderURL,
  onRefreshHistory,
  onSelectHistory,
  onChooseExternalFile,
  onTitleChange,
  onAttendeesChange,
  onMarkdownChange,
  onGenerate,
  onCancel,
  onExport,
  onForceSyncDrive,
  t,
}) => {
  const [viewTab, setViewTab] = useState<'preview' | 'raw'>('preview');
  const [copied, setCopied] = useState(false);

  const previewHTML = useMemo(() => renderSafeMarkdownHTML(markdown), [markdown]);

  if (!open) return null;

  const canGenerate =
    !isGenerating && (selectedHistoryFilePath !== null || hasCurrentContent);

  const handleCopy = async () => {
    if (!markdown.trim()) return;
    await navigator.clipboard.writeText(markdown);
    setCopied(true);
    setTimeout(() => setCopied(false), 1600);
  };

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal-card modal-card-wide" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <FileText size={16} color="#818cf8" />
            <strong style={{ fontSize: 14 }}>
              {t('Biên bản nội dung cuộc họp', 'Meeting Minutes (MoM)')}
            </strong>
            {usedModel && (
              <span className="pill-badge pill-badge-emerald">{usedModel}</span>
            )}
          </div>
          <button
            type="button"
            className="ctrl-btn"
            style={{ padding: '0 7px' }}
            onClick={onClose}
          >
            <X size={14} />
          </button>
        </div>

        <div className="modal-body" style={{ gap: 12 }}>
          {/* Source Selector (Current session vs Saved history) */}
          <div className="settings-section" style={{ padding: 10, gap: 8 }}>
            <div className="field-row">
              <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontWeight: 600 }}>
                <History size={14} color="#818cf8" />
                <span>{t('Nguồn dữ liệu tạo biên bản:', 'Minutes Source:')}</span>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 6, flex: 1, justifyContent: 'flex-end' }}>
                <select
                  className="ctrl-select"
                  style={{ maxWidth: 360, flex: 1 }}
                  value={selectedHistoryFilePath ?? ''}
                  onChange={(e) => onSelectHistory(e.target.value || null)}
                >
                  <option value="">
                    {t('Phiên họp hiện tại (Live / RAM)', 'Current Session (Live / RAM)')}
                  </option>
                  {externalHistorySession &&
                    !savedSessions.some((s) => s.filePath === externalHistorySession.filePath) && (
                      <option value={externalHistorySession.filePath}>
                        {externalHistorySession.formattedDateLabel} · {externalHistorySession.fileName}
                      </option>
                    )}
                  {savedSessions.map((s) => (
                    <option key={s.filePath} value={s.filePath}>
                      {s.formattedDateLabel} · {s.fileName} ({s.formattedSizeLabel})
                    </option>
                  ))}
                </select>

                <button
                  type="button"
                  className="ctrl-btn"
                  disabled={isRefreshingHistory}
                  onClick={onRefreshHistory}
                  title={t('Tải lại danh sách file lịch sử', 'Refresh saved history files')}
                >
                  <RefreshCw size={12} />
                </button>

                <button type="button" className="ctrl-btn" onClick={onChooseExternalFile}>
                  <FolderOpen size={12} />
                  <span>{t('Chọn file .md...', 'Choose .md...')}</span>
                </button>
              </div>
            </div>

            {selectedHistorySummary && (
              <div style={{ fontSize: 11.5, color: 'var(--text-secondary)' }}>
                <span>{selectedHistorySummary.domainDisplayName}</span> ·{' '}
                <span>{selectedHistorySummary.previewText}</span>
              </div>
            )}
          </div>

          {/* Title & Attendees */}
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
            <input
              type="text"
              className="field-input"
              value={titleInput}
              onChange={(e) => onTitleChange(e.target.value)}
              placeholder={t(
                'Tiêu đề cuộc họp (VD: Họp chốt tiến độ Q3)',
                'Meeting title (e.g. Q3 Architecture Sync)'
              )}
            />
            <input
              type="text"
              className="field-input"
              value={attendeesInput}
              onChange={(e) => onAttendeesChange(e.target.value)}
              placeholder={t(
                'Thành phần tham dự (VD: Anh Minh, Chị Lan, Đội Tech)',
                'Attendees (e.g. Alex, Sarah, Engineering Team)'
              )}
            />
          </div>

          {/* Actions Row */}
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
              <button
                type="button"
                className="ctrl-btn ctrl-btn-primary"
                disabled={!canGenerate}
                onClick={onGenerate}
              >
                <Sparkles size={13} />
                <span>
                  {isGenerating
                    ? t('Đang tạo...', 'Generating...')
                    : markdown.trim()
                    ? t('Tạo lại biên bản', 'Regenerate Minutes')
                    : t('Tạo Biên bản cuộc họp', 'Generate Meeting Minutes')}
                </span>
              </button>

              {isGenerating && (
                <button type="button" className="ctrl-btn ctrl-btn-danger" onClick={onCancel}>
                  {t('Hủy', 'Cancel')}
                </button>
              )}

              {statusMessage && (
                <span style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                  {statusMessage}
                </span>
              )}
            </div>

            <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
              <button
                type="button"
                className={`ctrl-btn ${viewTab === 'preview' ? 'ctrl-btn-active' : ''}`}
                onClick={() => setViewTab('preview')}
              >
                {t('Xem bản đẹp', 'Formatted Preview')}
              </button>
              <button
                type="button"
                className={`ctrl-btn ${viewTab === 'raw' ? 'ctrl-btn-active' : ''}`}
                onClick={() => setViewTab('raw')}
              >
                {t('Sửa Markdown', 'Edit Markdown')}
              </button>
            </div>
          </div>

          {errorMessage && (
            <div className="banner-strip banner-error" style={{ borderRadius: 6 }}>
              <span>{errorMessage}</span>
            </div>
          )}

          {/* Document Body */}
          <div
            style={{
              flex: 1,
              minHeight: 0,
              overflowY: 'auto',
              padding: 14,
              borderRadius: 8,
              border: '1px solid var(--border-subtle)',
              background: '#0f1218',
            }}
          >
            {!markdown.trim() ? (
              <div className="empty-state" style={{ minHeight: 220 }}>
                <div style={{ fontWeight: 600, color: 'var(--text-secondary)' }}>
                  {t('Chưa có biên bản', 'No meeting minutes yet')}
                </div>
                <div style={{ fontSize: 12 }}>
                  {t(
                    'Chọn phiên hiện tại hoặc một file .md từ lịch sử rồi nhấn "Tạo Biên bản cuộc họp".',
                    'Select the current session or a saved .md history file, then click Generate Meeting Minutes.'
                  )}
                </div>
              </div>
            ) : viewTab === 'preview' ? (
              <div
                className="md-preview"
                dangerouslySetInnerHTML={{ __html: previewHTML }}
              />
            ) : (
              <textarea
                className="field-textarea"
                style={{ minHeight: '100%', height: '100%', border: 'none', padding: 0 }}
                value={markdown}
                onChange={(e) => onMarkdownChange(e.target.value)}
              />
            )}
          </div>
          {(isSyncingDrive || driveSyncError || driveSyncNotice) && (
            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 8,
                padding: '6px 10px',
                borderRadius: 6,
                fontSize: 12,
                background: driveSyncError ? 'rgba(239,68,68,0.12)' : 'rgba(16,185,129,0.10)',
                border: driveSyncError ? '1px solid rgba(239,68,68,0.35)' : '1px solid rgba(16,185,129,0.28)',
                color: driveSyncError ? '#fca5a5' : '#a7f3d0',
              }}
            >
              <span>{driveSyncError ?? driveSyncNotice}</span>
              {driveFolderURL && !driveSyncError && (
                <button
                  type="button"
                  className="ctrl-btn"
                  onClick={() => void PlatformBridge.openExternalURL(driveFolderURL)}
                >
                  <ExternalLink size={12} />
                  <span>{t('Mở trên Drive', 'Open in Drive')}</span>
                </button>
              )}
            </div>
          )}
        </div>

        <div className="modal-footer">
          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <button
              type="button"
              className="ctrl-btn"
              disabled={!markdown.trim()}
              onClick={() => void handleCopy()}
            >
              {copied ? <CheckCircle2 size={13} color="#10b981" /> : <Copy size={13} />}
              <span>{copied ? t('Đã copy', 'Copied') : t('Copy Markdown', 'Copy Markdown')}</span>
            </button>
            <button
              type="button"
              className="ctrl-btn"
              disabled={!markdown.trim() || isGenerating || isSyncingDrive}
              onClick={onForceSyncDrive}
            >
              <CloudUpload size={13} />
              <span>
                {isSyncingDrive
                  ? t('Đang đẩy...', 'Syncing...')
                  : t('Đẩy lên Drive', 'Force Sync Drive')}
              </span>
            </button>
          </div>

          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
            <button
              type="button"
              className="ctrl-btn"
              disabled={!markdown.trim()}
              onClick={() => onExport('docx')}
            >
              <FileDown size={13} />
              <span>{t('Xuất Word (.docx)', 'Export Word (.docx)')}</span>
            </button>
            <button
              type="button"
              className="ctrl-btn"
              disabled={!markdown.trim()}
              onClick={() => onExport('pdf')}
            >
              <FileDown size={13} />
              <span>{t('Xuất PDF (.pdf)', 'Export PDF (.pdf)')}</span>
            </button>
            <button
              type="button"
              className="ctrl-btn"
              disabled={!markdown.trim()}
              onClick={() => onExport('md')}
            >
              <FileDown size={13} />
              <span>{t('Lưu .md', 'Save .md')}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
