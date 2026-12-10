import React, { useEffect, useState } from 'react';
import { X } from 'lucide-react';
import { MainWorkspace } from './components/MainWorkspace';
import { MeetingMinutesModal } from './components/MeetingMinutesModal';
import { MiniSubtitleBar } from './components/MiniSubtitleBar';
import { SettingsModal } from './components/SettingsModal';
import { TopControlBar } from './components/TopControlBar';
import { useMeetingSession } from './hooks/useMeetingSession';

export const App: React.FC = () => {
  const s = useMeetingSession();
  const [showClearConfirm, setShowClearConfirm] = useState(false);

  const canClear =
    s.enTranscripts.length > 0 ||
    s.viTranscripts.length > 0 ||
    s.summaryNotes.length > 0 ||
    s.stageSummaries.length > 0 ||
    s.questionMessages.length > 0;

  // Ctrl+Shift+M (or Cmd+Shift+M) toggles Mini / Full mode
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.shiftKey && e.key.toLowerCase() === 'm') {
        e.preventDefault();
        void s.setWindowMode(!s.isMiniMode);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [s.isMiniMode, s.setWindowMode]);

  if (s.isMiniMode) {
    return (
      <MiniSubtitleBar
        isCapturing={s.isCapturing}
        elapsedSeconds={s.elapsedSeconds}
        targetLanguageCode={s.settings.targetLanguageCode}
        enableLiveTranslation={s.settings.enableLiveTranslation}
        hideFromScreenShare={s.settings.hideFromScreenShare}
        miniOpacity={s.settings.miniOpacity}
        enTranscripts={s.enTranscripts}
        viTranscripts={s.viTranscripts}
        summaryNotes={s.summaryNotes}
        stageSummaries={s.stageSummaries}
        onToggleHideFromScreenShare={() =>
          s.updateSettings({ hideFromScreenShare: !s.settings.hideFromScreenShare })
        }
        onCycleOpacity={() => {
          const cur = s.settings.miniOpacity;
          const next = cur > 0.75 ? 0.6 : cur > 0.48 ? 0.35 : 0.85;
          s.updateSettings({ miniOpacity: next });
        }}
        onStart={() => void s.startCapture()}
        onStop={() => void s.stopCapture()}
        onExpandFull={() => void s.setWindowMode(false)}
        t={s.t}
      />
    );
  }

  const appOpacity = Math.max(0.55, Math.min(1, s.settings.fullModeOpacity));
  const chromeOpacity = Math.min(1, appOpacity + 0.04);
  const paneOpacity = Math.max(0.48, appOpacity - 0.04);

  return (
    <div
      className="studio-shell"
      style={
        {
          '--app-opacity': String(appOpacity),
          '--chrome-opacity': String(chromeOpacity),
          '--pane-opacity': String(paneOpacity),
        } as React.CSSProperties
      }
    >
      <TopControlBar
        platformOS={s.platformOS}
        isCapturing={s.isCapturing}
        audioLevel={s.audioLevel}
        elapsedSeconds={s.elapsedSeconds}
        audioSources={s.audioSources}
        selectedSourceID={s.selectedSourceID}
        onSelectSource={s.setSelectedSourceID}
        onRefreshSources={() => void s.refreshAudioSources()}
        captureMicrophone={s.settings.captureMicrophone}
        onToggleMicrophone={() =>
          s.updateSettings({ captureMicrophone: !s.settings.captureMicrophone })
        }
        fullModeAlwaysOnTop={s.settings.fullModeAlwaysOnTop}
        onToggleAlwaysOnTop={() =>
          s.updateSettings({ fullModeAlwaysOnTop: !s.settings.fullModeAlwaysOnTop })
        }
        onStart={() => void s.startCapture()}
        onStop={() => void s.stopCapture()}
        onOpenMinutes={() => void s.openMinutesSheet()}
        onOpenMiniMode={() => void s.setWindowMode(true)}
        canClear={canClear}
        onClearSession={() => setShowClearConfirm(true)}
        onOpenSettings={() => s.setIsSettingsOpen(true)}
        t={s.t}
      />

      {s.errorBanner && (
        <div className="banner-strip banner-error">
          <span>{s.errorBanner}</span>
          <button
            type="button"
            className="ctrl-btn"
            style={{ height: 22, padding: '0 6px' }}
            onClick={() => s.setErrorBanner(null)}
          >
            <X size={12} />
          </button>
        </div>
      )}

      {s.statusNotice && (
        <div className="banner-strip banner-info">
          <span>{s.statusNotice}</span>
          <button
            type="button"
            className="ctrl-btn"
            style={{ height: 22, padding: '0 6px' }}
            onClick={() => s.setStatusNotice(null)}
          >
            <X size={12} />
          </button>
        </div>
      )}

      <MainWorkspace
        uiLanguage={s.uiLanguage}
        t={s.t}
        targetLanguageCode={s.settings.targetLanguageCode}
        translationDomainID={s.settings.translationDomainID}
        enableLiveTranslation={s.settings.enableLiveTranslation}
        summaryIntervalSeconds={s.settings.summaryIntervalSeconds}
        enTranscripts={s.enTranscripts}
        viTranscripts={s.viTranscripts}
        summaryNotes={s.summaryNotes}
        stageSummaries={s.stageSummaries}
        questionMessages={s.questionMessages}
        isGeneratingQuestion={s.isGeneratingQuestion}
        translateState={s.translateState}
        summaryState={s.summaryState}
        refinerState={s.refinerState}
        onChangeTargetLanguage={s.changeTargetLanguage}
        onChangeDomain={s.changeDomain}
        onToggleLiveTranslation={s.applyLiveTranslationToggle}
        onSendQuestion={s.sendQuestion}
        onExportSessionMarkdown={() => void s.exportSessionMarkdown()}
      />

      <SettingsModal
        open={s.isSettingsOpen}
        settings={s.settings}
        uiLanguage={s.uiLanguage}
        platformOS={s.platformOS}
        onUpdate={s.updateSettings}
        onResetModels={s.resetModelSettingsToDefault}
        onClose={() => s.setIsSettingsOpen(false)}
        t={s.t}
      />

      <MeetingMinutesModal
        open={s.isMinutesOpen}
        onClose={() => s.setIsMinutesOpen(false)}
        savedSessions={s.savedSessions}
        isRefreshingHistory={s.isRefreshingHistory}
        selectedHistoryFilePath={s.selectedMinutesHistoryFilePath}
        selectedHistorySummary={s.selectedHistorySummary}
        externalHistorySession={s.externalHistorySession}
        hasCurrentContent={s.hasCurrentMinutesSourceContent}
        titleInput={s.minutesTitleInput}
        attendeesInput={s.minutesAttendeesInput}
        markdown={s.minutesMarkdown}
        isGenerating={s.isGeneratingMinutes}
        statusMessage={s.minutesStatusMessage}
        errorMessage={s.minutesErrorMessage}
        usedModel={s.minutesUsedModel}
        onRefreshHistory={() => void s.refreshSavedSessions()}
        onSelectHistory={(fp) => void s.selectHistorySession(fp)}
        onChooseExternalFile={() => void s.chooseExternalHistoryFile()}
        onTitleChange={s.setMinutesTitleInput}
        onAttendeesChange={s.setMinutesAttendeesInput}
        onMarkdownChange={s.setMinutesMarkdown}
        onGenerate={() => void s.generateMinutes()}
        onCancel={s.cancelMinutesGeneration}
        onExport={(fmt) => void s.exportMinutesFile(fmt)}
        t={s.t}
      />

      {showClearConfirm && (
        <div className="modal-backdrop" onClick={() => setShowClearConfirm(false)}>
          <div
            className="modal-card"
            style={{ maxWidth: 420 }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="modal-header">
              <strong style={{ fontSize: 14 }}>
                {s.t('Xóa nội dung phiên hiện tại?', 'Clear current session?')}
              </strong>
              <button
                type="button"
                className="ctrl-btn"
                style={{ padding: '0 7px' }}
                onClick={() => setShowClearConfirm(false)}
              >
                <X size={14} />
              </button>
            </div>
            <div className="modal-body" style={{ fontSize: 13, lineHeight: 1.5, color: 'var(--text-secondary)' }}>
              {s.t(
                'Toàn bộ transcript, bản dịch, tóm tắt và gợi ý câu hỏi đang hiển thị trên màn hình sẽ bị xóa. File lịch sử đã tự động lưu (.md) trên máy vẫn được giữ nguyên.',
                'All transcript, translation, summary notes, and suggested questions currently on screen will be cleared. Auto-saved history (.md) files on disk will not be deleted.'
              )}
            </div>
            <div className="modal-footer" style={{ justifyContent: 'flex-end' }}>
              <button
                type="button"
                className="ctrl-btn"
                onClick={() => setShowClearConfirm(false)}
              >
                {s.t('Hủy', 'Cancel')}
              </button>
              <button
                type="button"
                className="ctrl-btn ctrl-btn-danger"
                onClick={() => {
                  s.clearSession();
                  setShowClearConfirm(false);
                }}
              >
                {s.t('Xóa phiên', 'Clear Session')}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};

export default App;
