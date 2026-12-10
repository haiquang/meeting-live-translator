import React, { useEffect } from 'react';
import { X } from 'lucide-react';
import { MainWorkspace } from './components/MainWorkspace';
import { MeetingMinutesModal } from './components/MeetingMinutesModal';
import { MiniSubtitleBar } from './components/MiniSubtitleBar';
import { SettingsModal } from './components/SettingsModal';
import { TopControlBar } from './components/TopControlBar';
import { useMeetingSession } from './hooks/useMeetingSession';

export const App: React.FC = () => {
  const s = useMeetingSession();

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
        miniShowEnglish={s.settings.miniShowEnglish}
        miniOpacity={s.settings.miniOpacity}
        enTranscripts={s.enTranscripts}
        viTranscripts={s.viTranscripts}
        onToggleShowEnglish={() =>
          s.updateSettings({ miniShowEnglish: !s.settings.miniShowEnglish })
        }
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
        onClearSession={s.clearSession}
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
    </div>
  );
};

export default App;
