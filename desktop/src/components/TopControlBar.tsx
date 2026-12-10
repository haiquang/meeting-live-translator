import React from 'react';
import {
  FileText,
  Mic,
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
import { AudioSourceOption } from '../models/types';
import { PlatformOS } from '../models/types';

interface Props {
  platformOS: PlatformOS;
  isCapturing: boolean;
  audioLevel: number;
  elapsedSeconds: number;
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

export const TopControlBar: React.FC<Props> = ({
  isCapturing,
  audioLevel,
  elapsedSeconds,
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
      <div className="top-bar-group">
        <div className="app-brand">
          <div className="app-brand-badge">ML</div>
          <span style={{ fontWeight: 700, fontSize: 13.5, whiteSpace: 'nowrap' }}>
            Meeting Live Translator
          </span>
        </div>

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
          className="ctrl-btn"
          disabled={isCapturing}
          onClick={onRefreshSources}
          title={t('Làm mới danh sách nguồn âm thanh', 'Refresh audio sources')}
          style={{ padding: '0 8px' }}
        >
          <RefreshCw size={13} />
        </button>

        <button
          type="button"
          className={`ctrl-btn ${captureMicrophone ? 'ctrl-btn-active' : ''}`}
          disabled={isCapturing}
          onClick={onToggleMicrophone}
          title={t(
            'Thu thêm giọng nói từ microphone của bạn',
            'Also capture voice from your microphone'
          )}
        >
          <Mic size={13} />
          <span>{t('Mic', 'Mic')}</span>
        </button>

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
      </div>

      <div className="top-bar-group">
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
          className={`ctrl-btn ${fullModeAlwaysOnTop ? 'ctrl-btn-active' : ''}`}
          onClick={onToggleAlwaysOnTop}
          title={t(
            'Ghim cửa sổ luôn nổi trên cùng (mặc định tắt để bạn Alt+Tab / Cmd+Tab thoải mái)',
            'Pin window Always-on-Top (off by default so you can Alt+Tab / Cmd+Tab freely)'
          )}
        >
          {fullModeAlwaysOnTop ? <Pin size={13} /> : <PinOff size={13} />}
          <span>{fullModeAlwaysOnTop ? t('Đang ghim', 'Pinned') : t('Ghim', 'Pin')}</span>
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
          className="ctrl-btn"
          disabled={!canClear}
          onClick={onClearSession}
          title={t('Xóa nội dung phiên hiện tại', 'Clear current session')}
        >
          <Trash2 size={13} />
          <span>{t('Xóa', 'Clear')}</span>
        </button>

        <button
          type="button"
          className="ctrl-btn"
          onClick={onOpenSettings}
          title={t('Cài đặt API Key & Ngôn ngữ & Chuyên ngành', 'Settings: API Key, Languages & Domain')}
          style={{ padding: '0 8px' }}
        >
          <Settings size={14} />
        </button>
      </div>
    </header>
  );
};
