import React, { useState } from 'react';
import { Contrast, Eye, EyeOff, Maximize2, Play, Square } from 'lucide-react';
import {
  StageSummary,
  SummaryNote,
  TranscriptEntry,
  targetShortBadge,
} from '../models/types';
import { formatElapsedSeconds } from '../services/formatters';
import { PlatformBridge } from '../services/platformBridge';

type MiniTab = 'translation' | 'original' | 'summary';

interface Props {
  isCapturing: boolean;
  elapsedSeconds: number;
  targetLanguageCode: string;
  enableLiveTranslation: boolean;
  hideFromScreenShare: boolean;
  miniOpacity: number;
  enTranscripts: TranscriptEntry[];
  viTranscripts: TranscriptEntry[];
  summaryNotes: SummaryNote[];
  stageSummaries: StageSummary[];
  onToggleHideFromScreenShare: () => void;
  onCycleOpacity: () => void;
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
  hideFromScreenShare,
  miniOpacity,
  enTranscripts,
  viTranscripts,
  summaryNotes,
  stageSummaries,
  onToggleHideFromScreenShare,
  onCycleOpacity,
  onStart,
  onStop,
  onExpandFull,
  t,
}) => {
  const [selectedTab, setSelectedTab] = useState<MiniTab>('translation');

  const activeTab: MiniTab =
    !enableLiveTranslation && selectedTab === 'translation' ? 'original' : selectedTab;

  const latestEN = enTranscripts[enTranscripts.length - 1];
  const latestVI = viTranscripts[viTranscripts.length - 1];
  const latestNote = [...summaryNotes]
    .reverse()
    .find((n) => n.bullets.length > 0 || n.rawText.trim().length > 0);
  const latestStage = [...stageSummaries].reverse().find((s) => s.bullets.length > 0);

  const badge = targetShortBadge(targetLanguageCode);
  const opacityPct = Math.round(miniOpacity * 100);

  const renderReadingContent = () => {
    if (activeTab === 'translation') {
      return (
        <>
          <span className="mini-tag mini-tag-accent">{badge}</span>
          <span className={latestVI?.text ? 'mini-caption' : 'mini-caption-muted'}>
            {latestVI?.text || t('Đang lắng nghe...', 'Listening...')}
          </span>
        </>
      );
    }

    if (activeTab === 'original') {
      return (
        <>
          <span className="mini-tag mini-tag-neutral">ORIG</span>
          <span className={latestEN?.text ? 'mini-caption' : 'mini-caption-muted'}>
            {latestEN?.text || t('Đang lắng nghe...', 'Listening...')}
          </span>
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
          <span className="mini-caption">{joined}</span>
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

  return (
    <div
      className="mini-bar"
      style={
        { '--mini-opacity': String(Math.max(0.25, Math.min(1, miniOpacity))) } as React.CSSProperties
      }
    >
      <div
        className="mini-header"
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('button')) return;
          void PlatformBridge.startWindowDrag();
        }}
      >
        <div className="mini-group-left">
          <span
            className="status-dot"
            style={{ background: isCapturing ? '#10b981' : '#667085' }}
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
            <button
              type="button"
              className="mini-play-btn mini-play-stop"
              onClick={onStop}
              title={t('Dừng', 'Stop')}
            >
              <Square size={9} />
            </button>
          )}
          <span className="elapsed-mono" style={{ fontSize: 11 }}>
            {formatElapsedSeconds(elapsedSeconds)}
          </span>

          <div className="mini-tabs" role="tablist">
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'translation'}
              disabled={!enableLiveTranslation}
              className={`mini-tab ${activeTab === 'translation' ? 'mini-tab-active' : ''}`}
              onClick={() => setSelectedTab('translation')}
            >
              {t('Dịch', 'Translation')} · {badge}
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'original'}
              className={`mini-tab ${activeTab === 'original' ? 'mini-tab-active' : ''}`}
              onClick={() => setSelectedTab('original')}
            >
              {t('Gốc', 'Original')}
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={activeTab === 'summary'}
              className={`mini-tab ${activeTab === 'summary' ? 'mini-tab-active' : ''}`}
              onClick={() => setSelectedTab('summary')}
            >
              {t('Tóm tắt', 'Summary')}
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

      <div className="mini-reading-band">{renderReadingContent()}</div>
    </div>
  );
};
