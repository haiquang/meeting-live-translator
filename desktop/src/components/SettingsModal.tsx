import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  ChevronDown,
  ChevronRight,
  CloudUpload,
  Cpu,
  ExternalLink,
  FolderOpen,
  Languages,
  Monitor,
  RotateCcw,
  SlidersHorizontal,
  X,
} from 'lucide-react';
import {
  APP_LANGUAGE_OPTIONS,
  AppLanguageCode,
  appLanguageDisplayName,
} from '../models/appLanguage';
import {
  domainLocalizedDisplayName,
  TRANSLATION_DOMAINS,
} from '../models/domains';
import {
  formatModelOptionLabel,
  matchingPresetModelID,
  MINUTES_MODELS,
  SUMMARY_MODELS,
  TRANSLATE_MODELS,
} from '../models/modelCatalog';
import { AppSettings } from '../models/settings';
import { PlatformOS, TARGET_LANGUAGES } from '../models/types';
import { GoogleDriveOAuthConfig } from '../services/googleDriveClient';
import { PlatformBridge } from '../services/platformBridge';

type SettingsTabID = 'general' | 'translation' | 'models' | 'storageDrive' | 'display';

interface Props {
  open: boolean;
  settings: AppSettings;
  uiLanguage: AppLanguageCode;
  platformOS: PlatformOS;
  isGoogleDriveConnected: boolean;
  googleDriveEmail: string;
  isConnectingGoogleDrive: boolean;
  googleDriveSyncNotice: string | null;
  googleDriveSyncError: string | null;
  lastGoogleDriveFolderURL: string | null;
  onConnectGoogleDrive: () => void;
  onDisconnectGoogleDrive: () => void;
  onUpdate: (patch: Partial<AppSettings>) => void;
  onResetModels: () => void;
  onClose: () => void;
  t: (vi: string, en: string) => string;
  f: (vi: string, en: string, ...args: string[]) => string;
}

const CUSTOM_OPTION = '__custom__';

const TAB_ORDER: SettingsTabID[] = [
  'general',
  'translation',
  'models',
  'storageDrive',
  'display',
];

export const SettingsModal: React.FC<Props> = ({
  open,
  settings,
  uiLanguage,
  platformOS,
  isGoogleDriveConnected,
  googleDriveEmail,
  isConnectingGoogleDrive,
  googleDriveSyncNotice,
  googleDriveSyncError,
  lastGoogleDriveFolderURL,
  onConnectGoogleDrive,
  onDisconnectGoogleDrive,
  onUpdate,
  onResetModels,
  onClose,
  t,
  f,
}) => {
  const [activeTab, setActiveTab] = useState<SettingsTabID>('general');
  const [revealAPIKey, setRevealAPIKey] = useState(false);
  const [revealDriveSecret, setRevealDriveSecret] = useState(false);
  const [showCustomDriveOAuth, setShowCustomDriveOAuth] = useState(false);
  const [customTranslateOpen, setCustomTranslateOpen] = useState(false);
  const [customSummaryOpen, setCustomSummaryOpen] = useState(false);
  const [customMinutesOpen, setCustomMinutesOpen] = useState(false);
  const tabRefs = useRef<Record<SettingsTabID, HTMLButtonElement | null>>({
    general: null,
    translation: null,
    models: null,
    storageDrive: null,
    display: null,
  });

  const translatePreset = useMemo(
    () => matchingPresetModelID(settings.translateModel, TRANSLATE_MODELS),
    [settings.translateModel]
  );
  const summaryPreset = useMemo(
    () => matchingPresetModelID(settings.summaryModel, SUMMARY_MODELS),
    [settings.summaryModel]
  );
  const minutesPreset = useMemo(
    () => matchingPresetModelID(settings.minutesModel, MINUTES_MODELS),
    [settings.minutesModel]
  );

  useEffect(() => {
    if (!open) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        onClose();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onClose]);

  if (!open) return null;

  const chooseFolder = async () => {
    const dir = await PlatformBridge.chooseDirectoryDialog(
      settings.autoSaveDirectoryPath || undefined
    );
    if (dir) {
      onUpdate({ autoSaveDirectoryPath: dir });
    }
  };

  const handleTabKeyDown = (e: React.KeyboardEvent, tab: SettingsTabID) => {
    const idx = TAB_ORDER.indexOf(tab);
    if (idx < 0) return;
    let nextIdx: number | null = null;
    if (e.key === 'ArrowDown' || e.key === 'ArrowRight') {
      nextIdx = (idx + 1) % TAB_ORDER.length;
    } else if (e.key === 'ArrowUp' || e.key === 'ArrowLeft') {
      nextIdx = (idx - 1 + TAB_ORDER.length) % TAB_ORDER.length;
    } else if (e.key === 'Home') {
      nextIdx = 0;
    } else if (e.key === 'End') {
      nextIdx = TAB_ORDER.length - 1;
    }
    if (nextIdx !== null) {
      e.preventDefault();
      const target = TAB_ORDER[nextIdx];
      setActiveTab(target);
      tabRefs.current[target]?.focus();
    }
  };

  const tabs: Array<{
    id: SettingsTabID;
    label: string;
    subtitle: string;
    icon: React.ReactNode;
    dot?: 'ok' | 'warn';
  }> = [
    {
      id: 'general',
      label: t('Chung & API', 'General & API'),
      subtitle: t(
        'Ngôn ngữ giao diện, Gemini API Key và lưu ý bảo mật',
        'Language, Gemini API key, and privacy behavior'
      ),
      icon: <SlidersHorizontal size={14} className="settings-tab-icon" />,
      dot: settings.apiKey.trim() ? 'ok' : 'warn',
    },
    {
      id: 'translation',
      label: t('Dịch & Tóm tắt', 'Translation & Summary'),
      subtitle: t(
        'Dịch trực tiếp, chuyên ngành, tóm tắt chặng và thuật ngữ riêng',
        'Live translation, domain context, summaries, and glossary'
      ),
      icon: <Languages size={14} className="settings-tab-icon" />,
    },
    {
      id: 'models',
      label: t('Mô hình AI', 'AI Models'),
      subtitle: t(
        'Chọn mô hình Gemini cho dịch, tóm tắt và biên bản cuộc họp',
        'Choose Gemini models for translation, summary, and minutes'
      ),
      icon: <Cpu size={14} className="settings-tab-icon" />,
    },
    {
      id: 'storageDrive',
      label: t('Lưu trữ & Drive', 'Storage & Drive'),
      subtitle: t(
        'Tự động lưu lịch sử trên máy và đồng bộ lên Google Drive',
        'Local session auto-save and Google Drive sync'
      ),
      icon: <CloudUpload size={14} className="settings-tab-icon" />,
      dot: isGoogleDriveConnected ? 'ok' : undefined,
    },
    {
      id: 'display',
      label: t('Hiển thị', 'Display'),
      subtitle: t(
        'Độ trong suốt, ẩn chia sẻ màn hình và hiển thị chữ mượt',
        'Transparency, screen-share privacy, and smooth text reveal'
      ),
      icon: <Monitor size={14} className="settings-tab-icon" />,
    },
  ];

  const currentTab = tabs.find((item) => item.id === activeTab) ?? tabs[0];

  const showTranslateCustom = customTranslateOpen || translatePreset === null;
  const showSummaryCustom = customSummaryOpen || summaryPreset === null;
  const showMinutesCustom = customMinutesOpen || minutesPreset === null;

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div
        className="modal-card modal-card-settings"
        role="dialog"
        aria-modal="true"
        aria-labelledby="settings-modal-title"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="modal-header">
          <strong id="settings-modal-title" style={{ fontSize: 14 }}>
            {t('Cài đặt Meeting Live Translator', 'Meeting Live Translator Settings')}
          </strong>
          <button
            type="button"
            className="ctrl-btn"
            style={{ padding: '0 7px' }}
            aria-label={t('Đóng', 'Close')}
            onClick={onClose}
          >
            <X size={14} />
          </button>
        </div>

        <div className="settings-shell">
          <nav className="settings-sidebar" aria-label={t('Nhóm cài đặt', 'Settings categories')}>
            <div className="settings-tablist" role="tablist" aria-orientation="vertical">
              {tabs.map((tab) => {
                const selected = tab.id === activeTab;
                return (
                  <button
                    key={tab.id}
                    ref={(el) => {
                      tabRefs.current[tab.id] = el;
                    }}
                    type="button"
                    role="tab"
                    id={`settings-tab-${tab.id}`}
                    aria-selected={selected}
                    aria-controls={`settings-panel-${tab.id}`}
                    tabIndex={selected ? 0 : -1}
                    className={`settings-tab-btn${selected ? ' is-active' : ''}`}
                    onClick={() => setActiveTab(tab.id)}
                    onKeyDown={(e) => handleTabKeyDown(e, tab.id)}
                  >
                    {tab.icon}
                    <span className="settings-tab-label">{tab.label}</span>
                    {tab.dot && (
                      <span
                        className={`settings-tab-dot ${
                          tab.dot === 'ok' ? 'settings-tab-dot-ok' : 'settings-tab-dot-warn'
                        }`}
                      />
                    )}
                  </button>
                );
              })}
            </div>

            <div className="settings-sidebar-caption">Dark Studio Ink · GPLv3</div>
          </nav>

          <div
            className="settings-content"
            role="tabpanel"
            id={`settings-panel-${currentTab.id}`}
            aria-labelledby={`settings-tab-${currentTab.id}`}
          >
            <header className="settings-pane-header">
              <h2 className="settings-pane-title">{currentTab.label}</h2>
              <p className="settings-pane-desc">{currentTab.subtitle}</p>
            </header>

            <div className="settings-divider" />

            {activeTab === 'general' && (
              <>
                <section className="settings-group">
                  <div className="settings-group-title">{t('Ngôn ngữ ứng dụng', 'App Language')}</div>
                  <div className="settings-control-row">
                    <span>{t('Ngôn ngữ giao diện', 'Interface Language')}</span>
                    <select
                      className="ctrl-select"
                      style={{ maxWidth: 260 }}
                      value={settings.appLanguageCode}
                      onChange={(e) =>
                        onUpdate({ appLanguageCode: e.target.value as AppLanguageCode })
                      }
                    >
                      {APP_LANGUAGE_OPTIONS.map((code) => (
                        <option key={code} value={code}>
                          {appLanguageDisplayName(code, settings.appLanguageCode)}
                        </option>
                      ))}
                    </select>
                  </div>
                </section>

                <div className="settings-divider" />

                <section className="settings-group">
                  <div className="settings-group-title">Gemini API Key (Free Tier)</div>
                  <div className="settings-input-group">
                    <input
                      type={revealAPIKey ? 'text' : 'password'}
                      className="field-input"
                      style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                      value={settings.apiKey}
                      onChange={(e) => onUpdate({ apiKey: e.target.value })}
                      placeholder={t(
                        'Dán AIza... Gemini API Key của bạn vào đây',
                        'Paste your AIza... Gemini API Key here'
                      )}
                    />
                    <button
                      type="button"
                      className="ctrl-btn"
                      onClick={() => setRevealAPIKey((v) => !v)}
                    >
                      <span>{revealAPIKey ? t('Ẩn', 'Hide') : t('Hiện', 'Show')}</span>
                    </button>
                  </div>
                  <div className="settings-control-row">
                    <button
                      type="button"
                      className="ctrl-btn"
                      onClick={() =>
                        void PlatformBridge.openExternalURL('https://aistudio.google.com/apikey')
                      }
                    >
                      <ExternalLink size={12} />
                      <span>
                        {t(
                          'Lấy Gemini API Key miễn phí tại Google AI Studio',
                          'Get free Gemini API Key on Google AI Studio'
                        )}
                      </span>
                    </button>
                    <span className="settings-help-text">
                      {t('Key được lưu cục bộ trên máy bạn', 'Key is stored locally on your machine')}
                    </span>
                  </div>
                </section>

                <div className="settings-divider" />

                <section className="settings-group">
                  <div className="settings-group-title">
                    {t('Âm thanh & Quyền riêng tư', 'Audio & Privacy Notes')}
                  </div>
                  <div className="settings-help-text">
                    {platformOS === 'linux'
                      ? t(
                          'Ubuntu / Linux: App sử dụng PipeWire / PulseAudio monitor (.monitor) qua parec / pw-record để thu âm thanh cuộc họp.',
                          'Ubuntu / Linux: Captures system playback via PipeWire / PulseAudio monitor sources (parec / pw-record).'
                        )
                      : t(
                          'Windows: App sử dụng WASAPI Loopback trực tiếp từ thiết bị phát, không cần cài driver âm thanh ảo.',
                          'Windows: Captures system playback natively via WASAPI Loopback — no virtual audio cable required.'
                        )}
                  </div>
                </section>
              </>
            )}

            {activeTab === 'translation' && (
              <>
                <section className="settings-group">
                  <div className="settings-group-title">{t('Dịch thuật trực tiếp', 'Live Translation')}</div>

                  <label className="settings-toggle-row">
                    <span>{t('Bật dịch trực tiếp sang ngôn ngữ đích', 'Enable live translation')}</span>
                    <input
                      type="checkbox"
                      checked={settings.enableLiveTranslation}
                      onChange={(e) => onUpdate({ enableLiveTranslation: e.target.checked })}
                    />
                  </label>

                  <div className="settings-control-row">
                    <span>{t('Ngôn ngữ dịch đích mặc định', 'Default Target Translation Language')}</span>
                    <select
                      className="ctrl-select"
                      style={{ maxWidth: 240 }}
                      disabled={!settings.enableLiveTranslation}
                      value={settings.targetLanguageCode}
                      onChange={(e) => onUpdate({ targetLanguageCode: e.target.value })}
                    >
                      {TARGET_LANGUAGES.map((l) => (
                        <option key={l.code} value={l.code}>
                          {uiLanguage === 'vi' ? l.displayNameVI : l.displayNameNative}
                        </option>
                      ))}
                    </select>
                  </div>

                  <div className="settings-control-row">
                    <span>{t('Chuyên ngành mặc định', 'Default Translation Domain')}</span>
                    <select
                      className="ctrl-select"
                      style={{ maxWidth: 240 }}
                      disabled={!settings.enableLiveTranslation}
                      value={settings.translationDomainID}
                      onChange={(e) => onUpdate({ translationDomainID: e.target.value })}
                    >
                      {TRANSLATION_DOMAINS.map((d) => (
                        <option key={d.id} value={d.id}>
                          {domainLocalizedDisplayName(d, uiLanguage)}
                        </option>
                      ))}
                    </select>
                  </div>

                  <label
                    className={`settings-toggle-row${
                      !settings.enableLiveTranslation ? ' is-disabled' : ''
                    }`}
                  >
                    <span>
                      {t(
                        'Tinh chỉnh bản dịch theo ngữ cảnh (2-pass Refiner)',
                        'Context-aware 2-pass translation refiner'
                      )}
                    </span>
                    <input
                      type="checkbox"
                      disabled={!settings.enableLiveTranslation}
                      checked={settings.enableContextRefiner}
                      onChange={(e) => onUpdate({ enableContextRefiner: e.target.checked })}
                    />
                  </label>
                  <div className="settings-help-text">
                    {t(
                      'Mặc định tắt để tránh chữ nhảy/viết lại khi đang đọc. Bạn vẫn có thể bấm nút ✨ trên từng dòng để dịch chuẩn theo yêu cầu.',
                      'Off by default to avoid distracting rewrites while reading. You can still click ✨ on any line to refine it on demand.'
                    )}
                  </div>
                </section>

                <div className="settings-divider" />

                <section className="settings-group">
                  <div className="settings-group-title">{t('Tóm tắt & Bộ lọc', 'Summaries & Filtering')}</div>

                  <div className="settings-control-row">
                    <span>{t('Chu kỳ chốt ý chính tóm tắt:', 'Summary checkpoint interval:')}</span>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                      <input
                        type="range"
                        min={20}
                        max={60}
                        step={5}
                        value={settings.summaryIntervalSeconds}
                        onChange={(e) =>
                          onUpdate({ summaryIntervalSeconds: Number(e.target.value) })
                        }
                      />
                      <span className="settings-mono-value">{settings.summaryIntervalSeconds}s</span>
                    </div>
                  </div>

                  <label className="settings-toggle-row">
                    <span>
                      {t(
                        'Chặn gửi im lặng lên Gemini (Silence Gate)',
                        'Skip sending silence to Gemini (Silence Gate)'
                      )}
                    </span>
                    <input
                      type="checkbox"
                      checked={settings.enableSilenceGate}
                      onChange={(e) => onUpdate({ enableSilenceGate: e.target.checked })}
                    />
                  </label>

                  <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                    <label className="settings-toggle-row">
                      <span>
                        {t(
                          'Lọc chuyện cá nhân & ngoài lề khi tóm tắt và lập biên bản',
                          'Filter personal small talk & off-topic chatter in summaries & minutes'
                        )}
                      </span>
                      <input
                        type="checkbox"
                        checked={settings.filterOffTopicChatter}
                        onChange={(e) => onUpdate({ filterOffTopicChatter: e.target.checked })}
                      />
                    </label>
                    <div className="settings-help-text">
                      {t(
                        'Tắt mặc định để mọi cuộc trò chuyện bình thường đều được tóm tắt. Bật trong họp công việc để tự bỏ qua tán gẫu ngoài lề, chào hỏi và kiểm tra mic/màn hình.',
                        'Off by default so normal conversations are always summarized. Turn on during work meetings to skip off-topic small talk, greetings, and mic/screen checks.'
                      )}
                    </div>
                  </div>
                </section>

                <div className="settings-divider" />

                <section className="settings-group">
                  <div className="settings-group-title">
                    {t('Thuật ngữ riêng (Glossary / Context)', 'Custom Glossary / Project Terms')}
                  </div>
                  <textarea
                    className="field-textarea"
                    value={settings.glossaryContext}
                    onChange={(e) => onUpdate({ glossaryContext: e.target.value })}
                    placeholder="VD: OKR = Mục tiêu & Kết quả then chốt&#10;Sprint = Chu kỳ phát triển 2 tuần"
                  />
                </section>
              </>
            )}

            {activeTab === 'models' && (
              <>
                <div className="settings-group">
                  <div className="settings-group-header">
                    <div className="settings-group-title">{t('Chọn mô hình', 'Model Selection')}</div>
                    <button
                      type="button"
                      className="ctrl-btn"
                      onClick={() => {
                        setCustomTranslateOpen(false);
                        setCustomSummaryOpen(false);
                        setCustomMinutesOpen(false);
                        onResetModels();
                      }}
                    >
                      <RotateCcw size={12} />
                      <span>{t('Khôi phục mặc định', 'Reset to defaults')}</span>
                    </button>
                  </div>

                  {/* Translate Model */}
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div className="settings-control-row">
                      <span>{t('Dịch & Transcript trực tiếp', 'Live Transcription & Translation')}</span>
                      <select
                        className="ctrl-select"
                        style={{ maxWidth: 270 }}
                        value={showTranslateCustom ? CUSTOM_OPTION : translatePreset ?? CUSTOM_OPTION}
                        onChange={(e) => {
                          if (e.target.value === CUSTOM_OPTION) {
                            setCustomTranslateOpen(true);
                          } else {
                            setCustomTranslateOpen(false);
                            onUpdate({ translateModel: e.target.value });
                          }
                        }}
                      >
                        {TRANSLATE_MODELS.map((m) => (
                          <option key={m.id} value={m.id}>
                            {formatModelOptionLabel(m, uiLanguage)}
                          </option>
                        ))}
                        <option value={CUSTOM_OPTION}>
                          {t('Tùy chỉnh (nhập model ID)...', 'Custom (enter model ID)...')}
                        </option>
                      </select>
                    </div>
                    {showTranslateCustom && (
                      <input
                        type="text"
                        className="field-input"
                        style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                        value={settings.translateModel}
                        onChange={(e) => onUpdate({ translateModel: e.target.value })}
                        placeholder="models/gemini-4-live-translate"
                      />
                    )}
                  </div>

                  <div className="settings-divider" />

                  {/* Summary Model */}
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div className="settings-control-row">
                      <span>
                        {t(
                          'Tóm tắt, Tinh chỉnh & Gợi ý câu hỏi',
                          'Summary, Context Refiner & Question Coach'
                        )}
                      </span>
                      <select
                        className="ctrl-select"
                        style={{ maxWidth: 270 }}
                        value={showSummaryCustom ? CUSTOM_OPTION : summaryPreset ?? CUSTOM_OPTION}
                        onChange={(e) => {
                          if (e.target.value === CUSTOM_OPTION) {
                            setCustomSummaryOpen(true);
                          } else {
                            setCustomSummaryOpen(false);
                            onUpdate({ summaryModel: e.target.value });
                          }
                        }}
                      >
                        {SUMMARY_MODELS.map((m) => (
                          <option key={m.id} value={m.id}>
                            {formatModelOptionLabel(m, uiLanguage)}
                          </option>
                        ))}
                        <option value={CUSTOM_OPTION}>
                          {t('Tùy chỉnh (nhập model ID)...', 'Custom (enter model ID)...')}
                        </option>
                      </select>
                    </div>
                    {showSummaryCustom && (
                      <input
                        type="text"
                        className="field-input"
                        style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                        value={settings.summaryModel}
                        onChange={(e) => onUpdate({ summaryModel: e.target.value })}
                        placeholder="models/gemini-4-live"
                      />
                    )}
                  </div>

                  <div className="settings-divider" />

                  {/* Minutes Model */}
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                    <div className="settings-control-row">
                      <span>{t('Tạo Biên bản cuộc họp (chính)', 'Meeting Minutes Model (Primary)')}</span>
                      <select
                        className="ctrl-select"
                        style={{ maxWidth: 270 }}
                        value={showMinutesCustom ? CUSTOM_OPTION : minutesPreset ?? CUSTOM_OPTION}
                        onChange={(e) => {
                          if (e.target.value === CUSTOM_OPTION) {
                            setCustomMinutesOpen(true);
                          } else {
                            setCustomMinutesOpen(false);
                            onUpdate({ minutesModel: e.target.value });
                          }
                        }}
                      >
                        {MINUTES_MODELS.map((m) => (
                          <option key={m.id} value={m.id}>
                            {formatModelOptionLabel(m, uiLanguage)}
                          </option>
                        ))}
                        <option value={CUSTOM_OPTION}>
                          {t('Tùy chỉnh (nhập model ID)...', 'Custom (enter model ID)...')}
                        </option>
                      </select>
                    </div>
                    {showMinutesCustom && (
                      <input
                        type="text"
                        className="field-input"
                        style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                        value={settings.minutesModel}
                        onChange={(e) => onUpdate({ minutesModel: e.target.value })}
                        placeholder="gemini-4-hydrogen"
                      />
                    )}
                  </div>

                  <div className="settings-divider" />

                  <div className="settings-help-text">
                    {t(
                      'Tự động retry & fallback: gemini-3.8-flash → gemma-4-31b-it',
                      'Automatic retry & fallback: gemini-3.8-flash → gemma-4-31b-it'
                    )}
                  </div>
                </div>
              </>
            )}

            {activeTab === 'storageDrive' && (
              <>
                <section className="settings-group">
                  <div className="settings-group-title">
                    {t('Tự động lưu trên máy (.md)', 'Local Auto-Save (.md)')}
                  </div>

                  <label className="settings-toggle-row">
                    <span>
                      {t('Tự động lưu lịch sử cuộc họp (.md)', 'Auto-save meeting sessions (.md)')}
                    </span>
                    <input
                      type="checkbox"
                      checked={settings.enableAutoSave}
                      onChange={(e) => onUpdate({ enableAutoSave: e.target.checked })}
                    />
                  </label>

                  {settings.autoSaveDirectoryPath && (
                    <div className="settings-path-box">{settings.autoSaveDirectoryPath}</div>
                  )}

                  <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                    <button type="button" className="ctrl-btn" onClick={() => void chooseFolder()}>
                      <FolderOpen size={13} />
                      <span>{t('Chọn...', 'Browse...')}</span>
                    </button>
                    <button
                      type="button"
                      className="ctrl-btn"
                      onClick={() => void PlatformBridge.openDirectory(settings.autoSaveDirectoryPath)}
                      disabled={!settings.autoSaveDirectoryPath}
                    >
                      <span>{t('Mở', 'Open')}</span>
                    </button>
                  </div>
                </section>

                <div className="settings-divider" />

                <section className="settings-group">
                  <div className="settings-group-title">
                    {t('Đồng bộ Google Drive', 'Google Drive Sync')}
                  </div>

                  <div className="settings-status-strip">
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: 8, fontSize: 12.5 }}>
                      <span
                        className={`settings-tab-dot ${
                          isGoogleDriveConnected ? 'settings-tab-dot-ok' : ''
                        }`}
                        style={{
                          width: 8,
                          height: 8,
                          background: isGoogleDriveConnected ? undefined : '#64748b',
                        }}
                      />
                      {isGoogleDriveConnected
                        ? googleDriveEmail
                          ? f('Đã kết nối: {0}', 'Connected: {0}', googleDriveEmail)
                          : t('Đã kết nối Google Drive', 'Google Drive Connected')
                        : t('Chưa kết nối Google Drive', 'Not connected to Google Drive')}
                    </span>

                    {isGoogleDriveConnected ? (
                      <button
                        type="button"
                        className="ctrl-btn"
                        onClick={onDisconnectGoogleDrive}
                      >
                        <span>{t('Ngắt kết nối', 'Disconnect')}</span>
                      </button>
                    ) : (
                      <button
                        type="button"
                        className="ctrl-btn ctrl-btn-primary"
                        disabled={isConnectingGoogleDrive}
                        onClick={onConnectGoogleDrive}
                      >
                        <span>
                          {isConnectingGoogleDrive
                            ? t('Đang kết nối...', 'Connecting...')
                            : t('Kết nối Google Drive', 'Connect Google Drive')}
                        </span>
                      </button>
                    )}
                  </div>

                  <label className="settings-toggle-row">
                    <span>
                      {t(
                        'Tự động đồng bộ lên Google Drive sau khi tạo Biên bản',
                        'Auto-sync to Google Drive after generating Minutes'
                      )}
                    </span>
                    <input
                      type="checkbox"
                      checked={settings.enableGoogleDriveSync}
                      onChange={(e) => onUpdate({ enableGoogleDriveSync: e.target.checked })}
                    />
                  </label>

                  <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                    <input
                      type="text"
                      className="field-input"
                      placeholder={t(
                        'Thư mục chính trên Drive (mặc định: Summary)',
                        'Root Drive Folder Name (default: Summary)'
                      )}
                      value={settings.googleDriveRootFolderName}
                      onChange={(e) => onUpdate({ googleDriveRootFolderName: e.target.value })}
                    />
                    <input
                      type="text"
                      className="field-input"
                      style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                      placeholder={t(
                        'Folder ID hoặc URL thư mục Drive (tùy chọn)',
                        'Drive Folder ID or URL (optional)'
                      )}
                      value={settings.googleDriveRootFolderID}
                      onChange={(e) => onUpdate({ googleDriveRootFolderID: e.target.value })}
                    />
                  </div>

                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                    <div style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                      {t('Định dạng Biên bản đồng bộ:', 'Synced Minutes Formats:')}
                    </div>
                    <div style={{ display: 'flex', gap: 18, flexWrap: 'wrap', fontSize: 12.5 }}>
                      <label style={{ display: 'inline-flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                        <input
                          type="checkbox"
                          checked={settings.googleDriveSyncDocx}
                          onChange={(e) => onUpdate({ googleDriveSyncDocx: e.target.checked })}
                        />
                        <span>Word (.docx)</span>
                      </label>
                      <label style={{ display: 'inline-flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                        <input
                          type="checkbox"
                          checked={settings.googleDriveSyncPdf}
                          onChange={(e) => onUpdate({ googleDriveSyncPdf: e.target.checked })}
                        />
                        <span>PDF (.pdf)</span>
                      </label>
                      <label style={{ display: 'inline-flex', alignItems: 'center', gap: 6, cursor: 'pointer' }}>
                        <input
                          type="checkbox"
                          checked={settings.googleDriveSyncMarkdown}
                          onChange={(e) => onUpdate({ googleDriveSyncMarkdown: e.target.checked })}
                        />
                        <span>Markdown (.md)</span>
                      </label>
                    </div>
                    <div className="settings-help-text">
                      {t(
                        'Transcript & Bản dịch luôn xuất dạng .md. Cấu trúc lưu: <Thư mục>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Tiêu đề>.',
                        'Transcript & Translation always sync as .md. Saved under <RootFolder>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Title>.'
                      )}
                    </div>
                  </div>

                  {(() => {
                    const hasBuiltInOAuth = GoogleDriveOAuthConfig.hasBuiltInCredentials();
                    const hasCustomOAuthID = Boolean(settings.googleDriveClientID.trim());
                    const showCustomOAuthSection =
                      showCustomDriveOAuth || !hasBuiltInOAuth || hasCustomOAuthID;

                    return (
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                        {hasBuiltInOAuth && !hasCustomOAuthID && (
                          <div className="settings-help-text" style={{ color: 'var(--text-secondary)' }}>
                            {t(
                              'Ứng dụng đã tích hợp sẵn Google Drive OAuth — chỉ cần nhấn Kết nối ở trên.',
                              'Built-in Google Drive OAuth is ready — just click Connect above.'
                            )}
                          </div>
                        )}
                        {hasCustomOAuthID && (
                          <div className="settings-help-text" style={{ color: 'var(--accent-teal-bright)' }}>
                            {t(
                              'Đang sử dụng OAuth Client riêng từ Google Cloud của bạn.',
                              'Using your own Google Cloud OAuth Client credentials.'
                            )}
                          </div>
                        )}

                        {hasBuiltInOAuth && (
                          <div>
                            <button
                              type="button"
                              className="ctrl-btn"
                              onClick={() => setShowCustomDriveOAuth((v) => !v)}
                            >
                              {showCustomOAuthSection ? (
                                <ChevronDown size={13} />
                              ) : (
                                <ChevronRight size={13} />
                              )}
                              <span>
                                {t(
                                  'Cấu hình OAuth Client riêng (Nâng cao)',
                                  'Custom OAuth Client (Advanced)'
                                )}
                              </span>
                            </button>
                          </div>
                        )}

                        {showCustomOAuthSection && (
                          <div
                            style={{
                              display: 'flex',
                              flexDirection: 'column',
                              gap: 8,
                              padding: 10,
                              borderRadius: 6,
                              background: 'var(--bg-chrome)',
                              border: '1px solid rgba(255, 255, 255, 0.08)',
                            }}
                          >
                            <input
                              type="text"
                              className="field-input"
                              style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                              placeholder={t(
                                'OAuth Client ID (Desktop App)',
                                'OAuth Client ID (Desktop App)'
                              )}
                              value={settings.googleDriveClientID}
                              onChange={(e) => onUpdate({ googleDriveClientID: e.target.value })}
                            />
                            <div className="settings-input-group">
                              <input
                                type={revealDriveSecret ? 'text' : 'password'}
                                className="field-input"
                                style={{ fontFamily: 'ui-monospace, SFMono-Regular, monospace' }}
                                placeholder={t(
                                  'OAuth Client Secret (tùy chọn)',
                                  'OAuth Client Secret (optional)'
                                )}
                                value={settings.googleDriveClientSecret}
                                onChange={(e) =>
                                  onUpdate({ googleDriveClientSecret: e.target.value })
                                }
                              />
                              <button
                                type="button"
                                className="ctrl-btn"
                                onClick={() => setRevealDriveSecret((v) => !v)}
                              >
                                <span>{revealDriveSecret ? t('Ẩn', 'Hide') : t('Hiện', 'Show')}</span>
                              </button>
                            </div>

                            <label className="settings-toggle-row">
                              <span>
                                {t(
                                  'Cho phép ghi vào folder đã tạo thủ công (quyền drive)',
                                  'Allow writing into existing folders (full drive scope)'
                                )}
                              </span>
                              <input
                                type="checkbox"
                                checked={settings.googleDriveUseFullScope}
                                onChange={(e) =>
                                  onUpdate({ googleDriveUseFullScope: e.target.checked })
                                }
                              />
                            </label>

                            <div>
                              <button
                                type="button"
                                className="ctrl-btn"
                                onClick={() =>
                                  void PlatformBridge.openExternalURL(
                                    'https://console.cloud.google.com/apis/credentials'
                                  )
                                }
                              >
                                <ExternalLink size={12} />
                                <span>
                                  {t(
                                    'Tạo OAuth Client ID tại Google Cloud Console',
                                    'Create OAuth Client ID at Google Cloud Console'
                                  )}
                                </span>
                              </button>
                            </div>
                          </div>
                        )}
                      </div>
                    );
                  })()}

                  {googleDriveSyncError && (
                    <div style={{ fontSize: 11.5, color: '#f87171' }}>{googleDriveSyncError}</div>
                  )}
                  {!googleDriveSyncError && googleDriveSyncNotice && (
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
                      <span style={{ fontSize: 11.5, color: '#10b981' }}>{googleDriveSyncNotice}</span>
                      {lastGoogleDriveFolderURL && (
                        <button
                          type="button"
                          className="ctrl-btn"
                          onClick={() => void PlatformBridge.openExternalURL(lastGoogleDriveFolderURL)}
                        >
                          <ExternalLink size={12} />
                          <span>{t('Mở trên Drive', 'Open in Drive')}</span>
                        </button>
                      )}
                    </div>
                  )}
                </section>
              </>
            )}

            {activeTab === 'display' && (
              <>
                <section className="settings-group">
                  <div className="settings-group-title">
                    {t('Cửa sổ & Chia sẻ màn hình', 'Window & Screen Sharing')}
                  </div>

                  <label className="settings-toggle-row">
                    <span>
                      {t(
                        'Ẩn app khi chia sẻ màn hình (Hide from Screen Share)',
                        'Hide window during screen sharing'
                      )}
                    </span>
                    <input
                      type="checkbox"
                      checked={settings.hideFromScreenShare}
                      onChange={(e) => onUpdate({ hideFromScreenShare: e.target.checked })}
                    />
                  </label>

                  <label
                    className="settings-toggle-row"
                    title={t(
                      'Nhả từng từ tự nhiên thay vì bật cả đoạn từ Gemini Live, tự tăng tốc khi hàng đợi dài.',
                      'Smooths out batch text from Gemini Live by revealing words progressively with adaptive catch-up.'
                    )}
                  >
                    <span>
                      {t(
                        'Hiển thị chữ mượt từng từ (Adaptive Smooth Reveal)',
                        'Smooth word-by-word text reveal (Adaptive)'
                      )}
                    </span>
                    <input
                      type="checkbox"
                      checked={settings.enableSmoothStreaming}
                      onChange={(e) => onUpdate({ enableSmoothStreaming: e.target.checked })}
                    />
                  </label>
                  <div className="settings-help-text">
                    {t(
                      'Bật: hiển thị chữ mượt từng cụm từ · Tắt: hiển thị theo từng batch như cũ',
                      'On: smooth adaptive text reveal · Off: classic batch display'
                    )}
                  </div>
                </section>

                <div className="settings-divider" />

                <section className="settings-group">
                  <div className="settings-group-title">
                    {t('Độ mờ trong suốt', 'Opacity & Transparency')}
                  </div>

                  <div className="settings-control-row">
                    <span>{t('Độ mờ nền cửa sổ chính:', 'Main window opacity:')}</span>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                      <input
                        type="range"
                        min={0.55}
                        max={1}
                        step={0.05}
                        value={settings.fullModeOpacity}
                        onChange={(e) => onUpdate({ fullModeOpacity: Number(e.target.value) })}
                      />
                      <span className="settings-mono-value">
                        {Math.round(settings.fullModeOpacity * 100)}%
                      </span>
                    </div>
                  </div>

                  <div className="settings-control-row">
                    <span>{t('Độ mờ nền Mini Bar:', 'Mini Bar opacity:')}</span>
                    <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
                      <input
                        type="range"
                        min={0.25}
                        max={1}
                        step={0.05}
                        value={settings.miniOpacity}
                        onChange={(e) => onUpdate({ miniOpacity: Number(e.target.value) })}
                      />
                      <span className="settings-mono-value">
                        {Math.round(settings.miniOpacity * 100)}%
                      </span>
                    </div>
                  </div>
                </section>
              </>
            )}
          </div>
        </div>

        <div className="modal-footer">
          <span style={{ fontSize: 11.5, color: 'var(--text-muted)' }}>
            Meeting Live Translator · Cross-Platform Edition (GPLv3)
          </span>
          <button type="button" className="ctrl-btn ctrl-btn-primary" onClick={onClose}>
            {t('Xong', 'Done')}
          </button>
        </div>
      </div>
    </div>
  );
};
