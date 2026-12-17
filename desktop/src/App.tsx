import React, { useCallback, useEffect, useRef, useState } from 'react';
import { X } from 'lucide-react';
import { MainWorkspace } from './components/MainWorkspace';
import { MeetingMinutesModal } from './components/MeetingMinutesModal';
import { MiniSubtitleBar } from './components/MiniSubtitleBar';
import { SettingsModal } from './components/SettingsModal';
import { TopControlBar } from './components/TopControlBar';
import { useMeetingSession } from './hooks/useMeetingSession';
import { useTeleprompterSession } from './hooks/useTeleprompterSession';
import {
  MiniTab,
  isExpandedMiniTab,
  resolveMiniTargetDimensions,
} from './services/miniLayout';
import { PlatformBridge } from './services/platformBridge';

export const App: React.FC = () => {
  const s = useMeetingSession();
  const [showClearConfirm, setShowClearConfirm] = useState(false);
  const [miniTab, setMiniTab] = useState<MiniTab>('translation');
  const savedCompactHeightRef = useRef<number | undefined>(undefined);
  const savedExpandedHeightRef = useRef<number | undefined>(undefined);

  const handleUpdateTeleprompterScript = React.useCallback(
    (teleprompterScript: string) => {
      s.updateSettings({ teleprompterScript });
    },
    [s.updateSettings]
  );

  const handleUpdateTeleprompterWPM = React.useCallback(
    (teleprompterWPM: number) => {
      s.updateSettings({
        teleprompterWPM: Math.min(280, Math.max(60, Math.round(teleprompterWPM))),
      });
    },
    [s.updateSettings]
  );

  const handleUpdateTeleprompterFontSize = React.useCallback(
    (teleprompterFontSize: number) => {
      s.updateSettings({
        teleprompterFontSize: Math.min(26, Math.max(12, teleprompterFontSize)),
      });
    },
    [s.updateSettings]
  );

  const teleprompter = useTeleprompterSession({
    t: s.t,
    scriptText: s.settings.teleprompterScript,
    wpm: s.settings.teleprompterWPM,
    apiKey: s.settings.apiKey,
    translateModel: s.settings.translateModel,
    targetLanguageCode: s.settings.targetLanguageCode,
    isMeetingCapturing: s.isCapturing,
    isMeetingPaused: s.isPaused,
    isMeetingMicEnabled: s.settings.captureMicrophone,
    onUpdateScript: handleUpdateTeleprompterScript,
    registerLiveInputTranscriptListener: s.registerLiveInputTranscriptListener,
  });

  const setWindowModeWithSync = useCallback(
    async (mini: boolean) => {
      if (!mini && s.isMiniMode && typeof window !== 'undefined') {
        if (isExpandedMiniTab(miniTab)) {
          savedExpandedHeightRef.current = window.innerHeight;
        } else {
          savedCompactHeightRef.current = window.innerHeight;
        }
      }

      const targetTab: MiniTab = mini && teleprompter.isPlaying ? 'teleprompter' : miniTab;
      if (mini && teleprompter.isPlaying && miniTab !== 'teleprompter') {
        setMiniTab('teleprompter');
      }
      if (!mini) {
        teleprompter.setIsEditing(false);
      }

      await s.setWindowMode(mini);
      if (mini && isExpandedMiniTab(targetTab)) {
        const { width, height } = resolveMiniTargetDimensions(
          true,
          undefined,
          savedCompactHeightRef.current,
          savedExpandedHeightRef.current
        );
        await PlatformBridge.setMiniWindowSize(true, width, height);
      }
    },
    [s.isMiniMode, s.setWindowMode, miniTab, teleprompter]
  );

  const handleSelectMiniTab = useCallback(
    async (nextTab: MiniTab) => {
      const prevExpanded = isExpandedMiniTab(miniTab);
      const nextExpanded = isExpandedMiniTab(nextTab);
      if (nextTab !== 'teleprompter') {
        teleprompter.setIsEditing(false);
      }
      setMiniTab(nextTab);

      if (s.isMiniMode && prevExpanded !== nextExpanded) {
        if (typeof window !== 'undefined') {
          if (prevExpanded) {
            savedExpandedHeightRef.current = window.innerHeight;
          } else {
            savedCompactHeightRef.current = window.innerHeight;
          }
        }
        const currentWidth = typeof window !== 'undefined' ? window.innerWidth : undefined;
        const { width, height } = resolveMiniTargetDimensions(
          nextExpanded,
          currentWidth,
          savedCompactHeightRef.current,
          savedExpandedHeightRef.current
        );
        await PlatformBridge.setMiniWindowSize(nextExpanded, width, height);
      }
    },
    [miniTab, s.isMiniMode, teleprompter]
  );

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
        void setWindowModeWithSync(!s.isMiniMode);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [s.isMiniMode, setWindowModeWithSync]);

  const handleExpandFull = React.useCallback(() => {
    void setWindowModeWithSync(false);
  }, [setWindowModeWithSync]);

  const handleOpenSettingsFromMini = React.useCallback(async () => {
    await setWindowModeWithSync(false);
    s.setIsSettingsOpen(true);
  }, [setWindowModeWithSync, s.setIsSettingsOpen]);

  const handleToggleMiniHide = React.useCallback(() => {
    s.updateSettings({ hideFromScreenShare: !s.settings.hideFromScreenShare });
  }, [s.settings.hideFromScreenShare, s.updateSettings]);

  const handleCycleMiniOpacity = React.useCallback(() => {
    const cur = s.settings.miniOpacity;
    const next = cur > 0.75 ? 0.6 : cur > 0.48 ? 0.35 : 0.85;
    s.updateSettings({ miniOpacity: next });
  }, [s.settings.miniOpacity, s.updateSettings]);

  const handleStartCapture = React.useCallback(() => {
    void s.startCapture();
  }, [s.startCapture]);

  const handleStopCapture = React.useCallback(() => {
    void s.stopCapture();
  }, [s.stopCapture]);

  const handleTogglePause = React.useCallback(() => {
    void s.togglePauseCapture();
  }, [s.togglePauseCapture]);

  const handleRefreshSources = React.useCallback(() => {
    void s.refreshAudioSources();
  }, [s.refreshAudioSources]);

  const handleToggleMic = React.useCallback(() => {
    void s.toggleMicrophone();
  }, [s.toggleMicrophone]);

  const handleToggleAlwaysOnTop = React.useCallback(() => {
    s.updateSettings({ fullModeAlwaysOnTop: !s.settings.fullModeAlwaysOnTop });
  }, [s.settings.fullModeAlwaysOnTop, s.updateSettings]);

  const handleOpenMinutes = React.useCallback(() => {
    void s.openMinutesSheet();
  }, [s.openMinutesSheet]);

  const handleOpenMiniMode = React.useCallback(() => {
    void setWindowModeWithSync(true);
  }, [setWindowModeWithSync]);

  const handleOpenClearConfirm = React.useCallback(() => {
    setShowClearConfirm(true);
  }, []);

  const handleOpenSettings = React.useCallback(() => {
    s.setIsSettingsOpen(true);
  }, [s.setIsSettingsOpen]);

  const handleExportSessionMarkdown = React.useCallback(() => {
    void s.exportSessionMarkdown();
  }, [s.exportSessionMarkdown]);

  const handleToggleFilterOffTopic = React.useCallback(
    (enabled: boolean) => {
      s.updateSettings({ filterOffTopicChatter: enabled });
    },
    [s.updateSettings]
  );

  const handleToggleSmoothStreaming = React.useCallback(
    (enabled: boolean) => {
      s.updateSettings({ enableSmoothStreaming: enabled });
    },
    [s.updateSettings]
  );

  if (s.isMiniMode) {
    return (
      <MiniSubtitleBar
        isCapturing={s.isCapturing}
        isPaused={s.isPaused}
        targetLanguageCode={s.settings.targetLanguageCode}
        enableLiveTranslation={s.settings.enableLiveTranslation}
        enableSmoothStreaming={s.settings.enableSmoothStreaming}
        hideFromScreenShare={s.settings.hideFromScreenShare}
        miniOpacity={s.settings.miniOpacity}
        selectedTab={miniTab}
        onSelectTab={(tab) => void handleSelectMiniTab(tab)}
        enTranscripts={s.enTranscripts}
        viTranscripts={s.viTranscripts}
        summaryNotes={s.summaryNotes}
        stageSummaries={s.stageSummaries}
        questionMessages={s.questionMessages}
        isGeneratingQuestion={s.isGeneratingQuestion}
        errorBanner={s.errorBanner}
        onDismissError={() => s.setErrorBanner(null)}
        onOpenSettings={() => void handleOpenSettingsFromMini()}
        onSendQuestion={s.sendQuestion}
        onClearQuestions={s.clearQuestionMessages}
        teleprompter={teleprompter}
        teleprompterWPM={s.settings.teleprompterWPM}
        teleprompterFontSize={s.settings.teleprompterFontSize}
        onUpdateTeleprompterWPM={handleUpdateTeleprompterWPM}
        onUpdateTeleprompterFontSize={handleUpdateTeleprompterFontSize}
        onToggleHideFromScreenShare={handleToggleMiniHide}
        onCycleOpacity={handleCycleMiniOpacity}
        onStart={handleStartCapture}
        onStop={handleStopCapture}
        onTogglePause={handleTogglePause}
        onExpandFull={handleExpandFull}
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
        isPaused={s.isPaused}
        audioSources={s.audioSources}
        selectedSourceID={s.selectedSourceID}
        onSelectSource={s.setSelectedSourceID}
        onRefreshSources={handleRefreshSources}
        captureMicrophone={s.settings.captureMicrophone}
        onToggleMicrophone={handleToggleMic}
        fullModeAlwaysOnTop={s.settings.fullModeAlwaysOnTop}
        onToggleAlwaysOnTop={handleToggleAlwaysOnTop}
        onStart={handleStartCapture}
        onStop={handleStopCapture}
        onTogglePause={handleTogglePause}
        onOpenMinutes={handleOpenMinutes}
        onOpenMiniMode={handleOpenMiniMode}
        canClear={canClear}
        onClearSession={handleOpenClearConfirm}
        onOpenSettings={handleOpenSettings}
        t={s.t}
      />

      {s.isCapturing && s.isPaused && (
        <div className="banner-strip banner-warning">
          <span>
            {s.t(
              'Đang tạm dừng thu âm & tóm tắt (chuyện riêng / giải lao) — Nhấn "Tiếp tục" khi quay lại nội dung họp.',
              'Audio capture & summary paused (off-the-record / break) — Click "Resume" when back on topic.'
            )}
          </span>
          <button
            type="button"
            className="ctrl-btn ctrl-btn-emerald"
            style={{ height: 22, padding: '0 10px', fontSize: 11.5 }}
            onClick={handleTogglePause}
          >
            {s.t('Tiếp tục', 'Resume')}
          </button>
        </div>
      )}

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
        glossaryContext={s.settings.glossaryContext}
        enableLiveTranslation={s.settings.enableLiveTranslation}
        filterOffTopicChatter={s.settings.filterOffTopicChatter}
        enableSmoothStreaming={s.settings.enableSmoothStreaming}
        summaryIntervalSeconds={s.settings.summaryIntervalSeconds}
        teleprompter={teleprompter}
        teleprompterScript={s.settings.teleprompterScript}
        teleprompterWPM={s.settings.teleprompterWPM}
        teleprompterFontSize={s.settings.teleprompterFontSize}
        enTranscripts={s.enTranscripts}
        viTranscripts={s.viTranscripts}
        summaryNotes={s.summaryNotes}
        stageSummaries={s.stageSummaries}
        questionMessages={s.questionMessages}
        isGeneratingQuestion={s.isGeneratingQuestion}
        refiningVIEntryIDs={s.refiningVIEntryIDs}
        translateState={s.translateState}
        summaryState={s.summaryState}
        refinerState={s.refinerState}
        onChangeTargetLanguage={s.changeTargetLanguage}
        onChangeDomain={s.changeDomain}
        onApplyGlossaryContext={s.applyGlossaryContext}
        onRefineTranslationRow={s.refineTranslationRow}
        onToggleLiveTranslation={s.applyLiveTranslationToggle}
        onToggleFilterOffTopic={handleToggleFilterOffTopic}
        onToggleSmoothStreaming={handleToggleSmoothStreaming}
        onUpdateTeleprompterWPM={handleUpdateTeleprompterWPM}
        onUpdateTeleprompterFontSize={handleUpdateTeleprompterFontSize}
        onSendQuestion={s.sendQuestion}
        onDeleteSummaryNote={s.deleteSummaryNote}
        onExportSessionMarkdown={handleExportSessionMarkdown}
      />

      <SettingsModal
        open={s.isSettingsOpen}
        settings={s.settings}
        uiLanguage={s.uiLanguage}
        platformOS={s.platformOS}
        isGoogleDriveConnected={s.isGoogleDriveConnected}
        googleDriveEmail={s.googleDriveEmail}
        isConnectingGoogleDrive={s.isConnectingGoogleDrive}
        googleDriveSyncNotice={s.googleDriveSyncNotice}
        googleDriveSyncError={s.googleDriveSyncError}
        lastGoogleDriveFolderURL={s.lastGoogleDriveFolderURL}
        onConnectGoogleDrive={() => void s.connectGoogleDrive()}
        onDisconnectGoogleDrive={() => void s.disconnectGoogleDrive()}
        onUpdate={s.updateSettings}
        onResetModels={s.resetModelSettingsToDefault}
        onClose={() => s.setIsSettingsOpen(false)}
        t={s.t}
        f={s.f}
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
        isSyncingDrive={s.isSyncingGoogleDrive}
        driveSyncNotice={s.googleDriveSyncNotice}
        driveSyncError={s.googleDriveSyncError}
        driveFolderURL={s.lastGoogleDriveFolderURL}
        onRefreshHistory={() => void s.refreshSavedSessions()}
        onSelectHistory={(fp) => void s.selectHistorySession(fp)}
        onChooseExternalFile={() => void s.chooseExternalHistoryFile()}
        onTitleChange={s.setMinutesTitleInput}
        onAttendeesChange={s.setMinutesAttendeesInput}
        onMarkdownChange={s.setMinutesMarkdown}
        onGenerate={() => void s.generateMinutes()}
        onCancel={s.cancelMinutesGeneration}
        onExport={(fmt) => void s.exportMinutesFile(fmt)}
        onForceSyncDrive={() => void s.forceSyncCurrentMinutesToDrive()}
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
