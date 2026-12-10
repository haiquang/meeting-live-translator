import React from 'react';
import { Maximize2, Play, Square } from 'lucide-react';
import { TranscriptEntry } from '../models/types';
import { targetShortBadge } from '../models/types';
import { formatElapsedSeconds } from '../services/formatters';
import { PlatformBridge } from '../services/platformBridge';

interface Props {
  isCapturing: boolean;
  elapsedSeconds: number;
  targetLanguageCode: string;
  enableLiveTranslation: boolean;
  miniShowEnglish: boolean;
  miniOpacity: number;
  enTranscripts: TranscriptEntry[];
  viTranscripts: TranscriptEntry[];
  onToggleShowEnglish: () => void;
  onStart: () => void;
  onStop: () => void;
  onExpandFull: () => void;
  t: (vi: string, en: string) => string;
}

export const MiniSubtitleBar: React.FC<Props> = ({
  isCapturing,
  elapsedSeconds,
  targetLanguageCode,
  enableLiveTranslation,
  miniShowEnglish,
  miniOpacity,
  enTranscripts,
  viTranscripts,
  onToggleShowEnglish,
  onStart,
  onStop,
  onExpandFull,
  t,
}) => {
  const latestEN = enTranscripts[enTranscripts.length - 1]?.text ?? '';
  const latestVI = viTranscripts[viTranscripts.length - 1]?.text ?? '';

  return (
    <div
      className="mini-bar"
      style={{ '--mini-opacity': String(Math.max(0.45, Math.min(1, miniOpacity))) } as React.CSSProperties}
    >
      <div
        className="mini-header"
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('button')) return;
          void PlatformBridge.startWindowDrag();
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          {isCapturing && <span className="rec-dot" />}
          <span className="elapsed-mono">{formatElapsedSeconds(elapsedSeconds)}</span>
          <span className="pill-badge pill-badge-accent">
            {enableLiveTranslation ? `LIVE · ${targetShortBadge(targetLanguageCode)}` : 'ORIG ONLY'}
          </span>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
          <button
            type="button"
            className={`ctrl-btn ${miniShowEnglish ? 'ctrl-btn-active' : ''}`}
            style={{ height: 24, padding: '0 7px', fontSize: 11 }}
            onClick={onToggleShowEnglish}
            title={t(
              'Hiện/ẩn dòng transcript gốc phía trên bản dịch',
              'Show/hide original transcript line above translation'
            )}
          >
            {miniShowEnglish ? 'EN+TR' : 'TR'}
          </button>

          {!isCapturing ? (
            <button
              type="button"
              className="ctrl-btn ctrl-btn-primary"
              style={{ height: 24, padding: '0 8px', fontSize: 11 }}
              onClick={onStart}
            >
              <Play size={11} />
            </button>
          ) : (
            <button
              type="button"
              className="ctrl-btn ctrl-btn-danger"
              style={{ height: 24, padding: '0 8px', fontSize: 11 }}
              onClick={onStop}
            >
              <Square size={10} />
            </button>
          )}

          <button
            type="button"
            className="ctrl-btn"
            style={{ height: 24, padding: '0 8px', fontSize: 11 }}
            onClick={onExpandFull}
            title={t('Mở rộng giao diện đầy đủ (Ctrl+Shift+M)', 'Expand full interface')}
          >
            <Maximize2 size={11} />
            <span>{t('Mở rộng', 'Full')}</span>
          </button>
        </div>
      </div>

      <div className="mini-subtitle-grid">
        {miniShowEnglish && (
          <div className="mini-line-orig">
            {latestEN || t('Đang lắng nghe...', 'Listening...')}
          </div>
        )}
        <div className="mini-line-vi">
          {enableLiveTranslation
            ? latestVI || (latestEN ? '...' : t('Chờ câu nói tiếp theo...', 'Waiting for next utterance...'))
            : latestEN || t('Đang lắng nghe...', 'Listening...')}
        </div>
      </div>
    </div>
  );
};
