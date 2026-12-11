import React from 'react';
import {
  FileText,
  Mic,
  MicOff,
  Minimize2,
  Pin,
  PinOff,
  Play,
  RefreshCw,
  Settings,
  Square,
  Trash2,
} from 'lucide-react';
import { formatElapsedSeconds } from '../services/formatters';
import { useAudioLevel, useElapsedSeconds } from '../services/telemetryStore';
import { AudioSourceOption, PlatformOS } from '../models/types';

interface Props {
  platformOS: PlatformOS;
  isCapturing: boolean;
  audioSources: AudioSourceOption[];
  selectedSourceID: string;
  onSelectSource: (id: string) => void;
  onRefreshSources: () => void;
  captureMicrophone: boolean;
  onToggleMicrophone: () => void;
  fullModeAlwaysOnTop: boolean;
  onToggleAlwaysOnTop: () => void;
  onStart: () => void;
  onStop: () => void;
  onOpenMinutes: () => void;
  onOpenMiniMode: () => void;
  canClear: boolean;
  onClearSession: () => void;
  onOpenSettings: () => void;
  t: (vi: string, en: string) => string;
}

const SessionTelemetryMeter: React.FC<{ isCapturing: boolean }> = React.memo(({ isCapturing }) => {
  const audioLevel = useAudioLevel();
  const elapsedSeconds = useElapsedSeconds();

  return (
    <div className="vu-meter">
      {isCapturing && <span className="rec-dot" />}
      <div className="vu-bar-track" title="Input Audio Level">
        <div
          className="vu-bar-fill"
          style={{ width: `${Math.min(100, Math.round(audioLevel * 100))}%` }}
        />
      </div>
      <span className="elapsed-mono">{formatElapsedSeconds(elapsedSeconds)}</span>
    </div>
  );
});
SessionTelemetryMeter.displayName = 'SessionTelemetryMeter';

export const TopControlBar: React.FC<Props> = React.memo(({
  isCapturing,
  audioSources,
  selectedSourceID,
  onSelectSource,
  onRefreshSources,
  captureMicrophone,
  onToggleMicrophone,
  fullModeAlwaysOnTop,
  onToggleAlwaysOnTop,
  onStart,
  onStop,
  onOpenMinutes,
  onOpenMiniMode,
  canClear,
  onClearSession,
  onOpenSettings,
  t,
}) => {
  return (
    <header className="top-bar">
      <div className="top-bar-left">
        {!isCapturing ? (
          <button
            type="button"
            className="ctrl-btn ctrl-btn-primary"
            onClick={onStart}
          >
            <Play size={13} />
            <span>{t('Bắt đầu', 'Start')}</span>
          </button>
        ) : (
          <button
            type="button"
            className="ctrl-btn ctrl-btn-danger"
            onClick={onStop}
          >
            <Square size={12} />
            <span>{t('Dừng', 'Stop')}</span>
          </button>
        )}

        <SessionTelemetryMeter isCapturing={isCapturing} />

        <select
          className="ctrl-select"
          value={selectedSourceID}
          disabled={isCapturing}
          onChange={(e) => onSelectSource(e.target.value)}
          title={t('Chọn nguồn âm thanh cuộc họp', 'Select meeting audio source')}
        >
          {audioSources.map((src) => (
            <option key={src.id} value={src.id}>
              {src.isDefaultAll
                ? t('Toàn bộ âm thanh hệ thống (All Apps)', 'All System Audio (All Apps)')
                : src.name}
            </option>
          ))}
        </select>

        <button
          type="button"
          className="ctrl-icon-btn"
          disabled={isCapturing}
          onClick={onRefreshSources}
          title={t('Làm mới danh sách nguồn âm thanh', 'Refresh audio sources')}
          aria-label={t('Làm mới danh sách nguồn âm thanh', 'Refresh audio sources')}
        >
          <RefreshCw size={13} />
        </button>
      </div>

      <div className="top-bar-right">
        <div className="ctrl-icon-pill">
          <button
            type="button"
            className={`ctrl-icon-btn ctrl-icon-in-pill ${captureMicrophone ? 'ctrl-btn-mic-on' : ''}`}
            aria-pressed={captureMicrophone}
            onClick={onToggleMicrophone}
            title={t(
              'Thu thêm giọng nói từ microphone của bạn',
              'Also capture voice from your microphone'
            )}
            aria-label={t('Mic', 'Mic')}
          >
            {captureMicrophone ? <Mic size={14} /> : <MicOff size={14} />}
          </button>

          <button
            type="button"
            className={`ctrl-icon-btn ctrl-icon-in-pill ${fullModeAlwaysOnTop ? 'ctrl-btn-pin-on' : ''}`}
            aria-pressed={fullModeAlwaysOnTop}
            onClick={onToggleAlwaysOnTop}
            title={t(
              'Ghim cửa sổ luôn nổi trên cùng (mặc định tắt để bạn Alt+Tab / Cmd+Tab thoải mái)',
              'Pin window Always-on-Top (off by default so you can Alt+Tab / Cmd+Tab freely)'
            )}
            aria-label={t('Ghim', 'Pin')}
          >
            {fullModeAlwaysOnTop ? <Pin size={14} /> : <PinOff size={14} />}
          </button>
        </div>

        <button
          type="button"
          className="ctrl-btn"
          onClick={onOpenMinutes}
          title={t(
            'Tạo Biên bản cuộc họp chính thức & Xuất Word/PDF',
            'Generate official Meeting Minutes & Export Word/PDF'
          )}
        >
          <FileText size={13} />
          <span>{t('Biên bản', 'Minutes')}</span>
        </button>

        <button
          type="button"
          className="ctrl-btn"
          onClick={onOpenMiniMode}
          title={t('Thu gọn thành thanh phụ đề nổi (Ctrl+Shift+M)', 'Switch to compact floating subtitle bar')}
        >
          <Minimize2 size={13} />
          <span>{t('Mini', 'Mini')}</span>
        </button>

        <button
          type="button"
          className="ctrl-icon-btn"
          disabled={!canClear}
          onClick={onClearSession}
          title={t('Xóa nội dung phiên hiện tại', 'Clear current session')}
          aria-label={t('Xóa', 'Clear')}
        >
          <Trash2 size={14} />
        </button>

        <button
          type="button"
          className="ctrl-icon-btn"
          onClick={onOpenSettings}
          title={t('Cài đặt API Key & Ngôn ngữ & Chuyên ngành', 'Settings: API Key, Languages & Domain')}
          aria-label={t('Cài đặt API Key & Ngôn ngữ & Chuyên ngành', 'Settings: API Key, Languages & Domain')}
        >
          <Settings size={14} />
        </button>
      </div>
    </header>
  );
});
TopControlBar.displayName = 'TopControlBar';
