import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  formatLocalized,
  resolveConcreteLanguage,
  translateText,
} from '../models/appLanguage';
import { DEFAULT_MINUTES_FALLBACK_MODELS } from '../models/modelCatalog';
import {
  AppSettings,
  createDefaultSettings,
  effectiveSummaryDomainID,
  loadSettings,
  saveSettings,
} from '../models/settings';
import {
  AudioSourceOption,
  ConnectionState,
  ParsedSavedMeeting,
  PlatformOS,
  QuestionChatMessage,
  SavedMeetingSession,
  StageSummary,
  SummaryNote,
  TranscriptEntry,
} from '../models/types';
import {
  formatFileStamp,
  formatTimeRange,
  MeetingExportFormatter,
  MeetingHistoryParser,
  MeetingMinutesFormatter,
  SummaryBulletParser,
} from '../services/formatters';
import { GeminiMinutesClient } from '../services/geminiMinutesClient';
import {
  DRIVE_MINUTES_MIME_TYPES,
  GoogleDriveClient,
  GoogleDriveFileNaming,
  GoogleDriveOAuthConfig,
  GoogleDriveSyncFilePayload,
  selectedGoogleDriveMinutesFormats,
} from '../services/googleDriveClient';
import {
  LiveQuestionCoachClient,
  LiveSummaryClient,
  LiveTranslateClient,
  LiveTranslationRefinerClient,
} from '../services/liveClients';
import { exportDOCX, exportPDF } from '../services/minutesExporter';
import { PlatformBridge } from '../services/platformBridge';
import { splitLongLiveTranscript } from '../services/smoothText';
import { telemetryStore } from '../services/telemetryStore';

function uid(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `${Date.now()}-${Math.random().toString(36).slice(2, 10)}`;
}

function appendStreamingText(existing: string, incoming: string): string {
  if (!existing) return incoming.trimStart();
  if (!incoming) return existing;
  const trimmedIn = incoming.trim();
  if (trimmedIn && existing.trim() === trimmedIn) return existing;
  const lastChar = existing[existing.length - 1];
  const firstChar = incoming[0];
  const needsSpace =
    !/\s/.test(lastChar) &&
    !/\s/.test(firstChar) &&
    !/[.,!?;:)\]}]/.test(firstChar);
  return needsSpace ? `${existing} ${incoming}` : `${existing}${incoming}`;
}

export function useMeetingSession() {
  const [settings, setSettingsState] = useState<AppSettings>(() => loadSettings());
  const settingsRef = useRef<AppSettings>(settings);
  settingsRef.current = settings;

  const [platformOS, setPlatformOS] = useState<PlatformOS>('browser');
  const [audioSources, setAudioSources] = useState<AudioSourceOption[]>([
    { id: 'system-all', name: 'All System Audio (All Apps)', isDefaultAll: true },
  ]);
  const [selectedSourceID, setSelectedSourceID] = useState<string>('system-all');

  const [isCapturing, setIsCapturing] = useState(false);
  const [isPaused, setIsPaused] = useState(false);
  const [errorBanner, setErrorBanner] = useState<string | null>(null);
  const [statusNotice, setStatusNotice] = useState<string | null>(null);

  const [translateState, setTranslateState] = useState<ConnectionState>({ kind: 'disconnected' });
  const [summaryState, setSummaryState] = useState<ConnectionState>({ kind: 'disconnected' });
  const [refinerState, setRefinerState] = useState<ConnectionState>({ kind: 'disconnected' });

  const [enTranscripts, setEnTranscripts] = useState<TranscriptEntry[]>([]);
  const [viTranscripts, setViTranscripts] = useState<TranscriptEntry[]>([]);
  const [summaryNotes, setSummaryNotes] = useState<SummaryNote[]>([]);
  const [stageSummaries, setStageSummaries] = useState<StageSummary[]>([]);
  const [questionMessages, setQuestionMessages] = useState<QuestionChatMessage[]>([]);
  const [isGeneratingQuestion, setIsGeneratingQuestion] = useState(false);
  const [refiningVIEntryIDs, setRefiningVIEntryIDs] = useState<string[]>([]);
  const refiningVIIDsRef = useRef<string[]>([]);

  const [isMiniMode, setIsMiniModeState] = useState(false);
  const isMiniModeRef = useRef(false);
  isMiniModeRef.current = isMiniMode;
  const [isSettingsOpen, setIsSettingsOpen] = useState(false);
  const [isMinutesOpen, setIsMinutesOpen] = useState(false);

  const [savedSessions, setSavedSessions] = useState<SavedMeetingSession[]>([]);
  const [isRefreshingHistory, setIsRefreshingHistory] = useState(false);
  const [selectedMinutesHistoryFilePath, setSelectedMinutesHistoryFilePath] = useState<string | null>(null);
  const [externalHistorySession, setExternalHistorySession] = useState<SavedMeetingSession | null>(null);
  const [minutesTitleInput, setMinutesTitleInput] = useState('');
  const [minutesAttendeesInput, setMinutesAttendeesInput] = useState('');
  const [minutesMarkdown, setMinutesMarkdown] = useState('');
  const [isGeneratingMinutes, setIsGeneratingMinutes] = useState(false);
  const [minutesStatusMessage, setMinutesStatusMessage] = useState('');
  const [minutesErrorMessage, setMinutesErrorMessage] = useState<string | null>(null);
  const [minutesUsedModel, setMinutesUsedModel] = useState<string | null>(null);
  const [isGoogleDriveConnected, setIsGoogleDriveConnected] = useState(false);
  const [googleDriveEmail, setGoogleDriveEmail] = useState('');
  const [isConnectingGoogleDrive, setIsConnectingGoogleDrive] = useState(false);
  const [isSyncingGoogleDrive, setIsSyncingGoogleDrive] = useState(false);
  const [googleDriveSyncNotice, setGoogleDriveSyncNotice] = useState<string | null>(null);
  const [googleDriveSyncError, setGoogleDriveSyncError] = useState<string | null>(null);
  const [lastGoogleDriveFolderURL, setLastGoogleDriveFolderURL] = useState<string | null>(null);

  // Refs synced for async callbacks
  const isCapturingRef = useRef(false);
  const isPausedRef = useRef(false);
  const sessionStartMsRef = useRef<number | null>(null);
  const pausedAccumulatedMsRef = useRef(0);
  const pauseStartedAtMsRef = useRef<number | null>(null);
  const currentSessionFilePathRef = useRef<string | null>(null);
  const enRef = useRef<TranscriptEntry[]>([]);
  const viRef = useRef<TranscriptEntry[]>([]);
  const notesRef = useRef<SummaryNote[]>([]);
  const stagesRef = useRef<StageSummary[]>([]);
  const questionsRef = useRef<QuestionChatMessage[]>([]);
  const lastSummaryTickSecRef = useRef(0);
  const lastSummaryWallMsRef = useRef<number | null>(null);
  const activeSummaryNoteIDRef = useRef<string | null>(null);
  const lastSummarizedNoteCountRef = useRef(0);
  const lastChunkMsRef = useRef<number>(Date.now());
  const autoSaveTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const liveInputTranscriptListenerRef = useRef<((chunk: string) => void) | null>(null);
  const registerLiveInputTranscriptListener = useCallback(
    (fn: ((chunk: string) => void) | null) => {
      liveInputTranscriptListenerRef.current = fn;
    },
    []
  );
  const isGoogleDriveConnectedRef = useRef(false);
  const isSyncingGoogleDriveRef = useRef(false);
  const activeMinutesMetaRef = useRef<{
    startedAtMs: number;
    targetLanguageCode: string;
    title: string;
    historyFilePath: string | null;
  } | null>(null);

  enRef.current = enTranscripts;
  viRef.current = viTranscripts;
  notesRef.current = summaryNotes;
  stagesRef.current = stageSummaries;
  questionsRef.current = questionMessages;
  refiningVIIDsRef.current = refiningVIEntryIDs;
  isCapturingRef.current = isCapturing;
  isPausedRef.current = isPaused;
  isGoogleDriveConnectedRef.current = isGoogleDriveConnected;

  const buildLiveDynamicContext = useCallback((): string => {
    const lines: string[] = [];
    const stageBullets = stagesRef.current
      .slice(-2)
      .flatMap((s) => s.bullets)
      .slice(0, 4)
      .map((b) => b.trim())
      .filter(Boolean);
    for (const b of stageBullets) lines.push(`- ${b.slice(0, 160)}`);

    const noteBullets = notesRef.current
      .filter((n) => n.isFinal)
      .slice(-3)
      .flatMap((n) => n.bullets)
      .slice(0, 6)
      .map((b) => b.trim())
      .filter(Boolean);
    for (const b of noteBullets) lines.push(`- ${b.slice(0, 160)}`);

    const recentEN = enRef.current
      .filter((e) => e.isFinal)
      .slice(-3)
      .map((e) => e.text.trim())
      .filter(Boolean);
    if (recentEN.length > 0) {
      lines.push(`Recent utterances: ${recentEN.map((u) => u.slice(0, 160)).join(' | ')}`);
    }
    return lines.join('\n').slice(0, 900);
  }, []);

  // Live service clients
  const translateClientRef = useRef<LiveTranslateClient | null>(null);
  const summaryClientRef = useRef<LiveSummaryClient | null>(null);
  const refinerClientRef = useRef<LiveTranslationRefinerClient | null>(null);
  const questionClientRef = useRef<LiveQuestionCoachClient | null>(null);
  const minutesClientRef = useRef<GeminiMinutesClient | null>(null);
  const googleDriveClientRef = useRef<GoogleDriveClient | null>(null);

  if (!translateClientRef.current) translateClientRef.current = new LiveTranslateClient();
  if (!summaryClientRef.current) summaryClientRef.current = new LiveSummaryClient();
  if (!refinerClientRef.current) refinerClientRef.current = new LiveTranslationRefinerClient();
  if (!questionClientRef.current) questionClientRef.current = new LiveQuestionCoachClient();
  if (!minutesClientRef.current) minutesClientRef.current = new GeminiMinutesClient();
  if (!googleDriveClientRef.current) googleDriveClientRef.current = new GoogleDriveClient();

  const uiLanguage = useMemo(
    () => resolveConcreteLanguage(settings.appLanguageCode),
    [settings.appLanguageCode]
  );

  const t = useCallback(
    (vi: string, en: string) => translateText(settings.appLanguageCode, vi, en),
    [settings.appLanguageCode]
  );

  const f = useCallback(
    (vi: string, en: string, ...args: string[]) =>
      formatLocalized(settings.appLanguageCode, vi, en, ...args),
    [settings.appLanguageCode]
  );

  const updateSettings = useCallback((patch: Partial<AppSettings>) => {
    setSettingsState((prev) => {
      const next = { ...prev, ...patch };
      saveSettings(next);
      return next;
    });
    if ('filterOffTopicChatter' in patch && isCapturingRef.current && !isPausedRef.current) {
      summaryClientRef.current?.disconnect();
    }
  }, []);

  const resetModelSettingsToDefault = useCallback(() => {
    const defaults = createDefaultSettings(settingsRef.current.autoSaveDirectoryPath);
    updateSettings({
      translateModel: defaults.translateModel,
      summaryModel: defaults.summaryModel,
      minutesModel: defaults.minutesModel,
    });
  }, [updateSettings]);

  const refreshAudioSources = useCallback(async () => {
    try {
      const list = await PlatformBridge.listAudioSources();
      if (list.length > 0) {
        setAudioSources(list);
        setSelectedSourceID((cur) => (list.some((s) => s.id === cur) ? cur : list[0].id));
      }
    } catch (err) {
      setErrorBanner(err instanceof Error ? err.message : String(err));
    }
  }, []);

  const refreshSavedSessions = useCallback(async () => {
    const dir = settingsRef.current.autoSaveDirectoryPath;
    if (!dir) {
      setSavedSessions([]);
      return;
    }
    setIsRefreshingHistory(true);
    try {
      const list = await PlatformBridge.listSavedSessions(dir);
      setSavedSessions(list);
    } catch {
      setSavedSessions([]);
    } finally {
      setIsRefreshingHistory(false);
    }
  }, []);

  const persistAutoSaveNow = useCallback(async () => {
    const curSettings = settingsRef.current;
    if (!curSettings.enableAutoSave || !curSettings.autoSaveDirectoryPath) return;
    if (
      enRef.current.length === 0 &&
      viRef.current.length === 0 &&
      notesRef.current.length === 0 &&
      questionsRef.current.length === 0 &&
      !currentSessionFilePathRef.current
    ) {
      return;
    }
    const startMs = sessionStartMsRef.current ?? Date.now();
    if (!currentSessionFilePathRef.current) {
      currentSessionFilePathRef.current = PlatformBridge.joinPath(
        curSettings.autoSaveDirectoryPath,
        `meeting-${formatFileStamp(startMs)}.md`
      );
    }
    const md = MeetingExportFormatter.markdown({
      en: enRef.current,
      vi: viRef.current,
      summaryNotes: notesRef.current,
      startedAtMs: startMs,
      targetLanguageCode: curSettings.targetLanguageCode,
      translationDomainID: curSettings.translationDomainID,
      stageSummaries: stagesRef.current,
      questionMessages: questionsRef.current,
    });
    try {
      await PlatformBridge.saveTextFile(currentSessionFilePathRef.current, md);
    } catch {
      // ignore background auto-save failure
    }
  }, []);

  const scheduleAutoSave = useCallback(() => {
    if (!settingsRef.current.enableAutoSave) return;
    if (autoSaveTimerRef.current !== null) return;
    autoSaveTimerRef.current = setTimeout(() => {
      autoSaveTimerRef.current = null;
      void persistAutoSaveNow();
    }, 1500);
  }, [persistAutoSaveNow]);

  // Initial environment setup & sample preview mode
  useEffect(() => {
    let active = true;
    void (async () => {
      const [os, defaultDir] = await Promise.all([
        PlatformBridge.getPlatformOS(),
        PlatformBridge.getDefaultSessionsDir(),
      ]);
      if (!active) return;
      setPlatformOS(os);
      setSettingsState((prev) => {
        if (prev.autoSaveDirectoryPath) return prev;
        const next = { ...prev, autoSaveDirectoryPath: defaultDir };
        saveSettings(next);
        return next;
      });
      await refreshAudioSources();
      const existingTokens = await googleDriveClientRef.current?.loadTokens();
      if (active && existingTokens) {
        setIsGoogleDriveConnected(true);
        setGoogleDriveEmail(existingTokens.connectedEmail ?? '');
      }
    })();

    if (typeof window !== 'undefined' && window.location.search.includes('preview=1')) {
      const now = Date.now();
      setEnTranscripts([
        {
          id: 'p-en-1',
          timestampMs: now - 45_000,
          text: "Let's finalize the rollout timeline and confirm ownership for the staging cluster migration.",
          isFinal: true,
          isRefined: false,
        },
        {
          id: 'p-en-2',
          timestampMs: now - 15_000,
          text: 'The backend team will complete API schema validation by Thursday afternoon before code freeze.',
          isFinal: true,
          isRefined: false,
        },
      ]);
      setViTranscripts([
        {
          id: 'p-vi-1',
          timestampMs: now - 45_000,
          text: 'Hãy chốt mốc thời gian triển khai và xác nhận người phụ trách việc di chuyển cụm staging.',
          isFinal: true,
          isRefined: true,
          linkedENID: 'p-en-1',
        },
        {
          id: 'p-vi-2',
          timestampMs: now - 15_000,
          text: 'Đội backend sẽ hoàn tất kiểm tra schema API vào chiều thứ Năm trước khi đóng băng mã nguồn.',
          isFinal: true,
          isRefined: true,
          linkedENID: 'p-en-2',
        },
      ]);
      setSummaryNotes([
        {
          id: 'p-sum-1',
          elapsedStart: 0,
          elapsedEnd: 30,
          createdAtMs: now - 10_000,
          bullets: [
            'Chốt kế hoạch di chuyển cụm staging và phân công đầu mối phụ trách.',
            'Backend hoàn tất kiểm tra schema API vào chiều thứ Năm trước khi đóng băng mã.',
          ],
          rawText: '',
          isFinal: true,
        },
      ]);
      setQuestionMessages([
        {
          id: 'p-q-1',
          role: 'user',
          text: 'Hỏi về rủi ro rollback nếu migration DB gặp lỗi',
          timestampMs: now - 20_000,
          isStreaming: false,
        },
        {
          id: 'p-q-2',
          role: 'assistant',
          text: 'If the staging schema validation surfaces breaking changes on Thursday, what is our rollback plan before code freeze?',
          timestampMs: now - 19_000,
          isStreaming: false,
        },
      ]);
    }

    return () => {
      active = false;
    };
  }, [refreshAudioSources]);

  // Window flags sync
  useEffect(() => {
    void PlatformBridge.setHideFromScreenShare(settings.hideFromScreenShare);
  }, [settings.hideFromScreenShare]);

  useEffect(() => {
    if (!isMiniMode) {
      void PlatformBridge.setAlwaysOnTop(settings.fullModeAlwaysOnTop);
    }
  }, [settings.fullModeAlwaysOnTop, isMiniMode]);

  useEffect(() => {
    void PlatformBridge.setSilenceGate(settings.enableSilenceGate);
  }, [settings.enableSilenceGate]);

  // Refiner enqueue helper for completed EN turn
  const enqueueRefineIfNeeded = useCallback((enEntry: TranscriptEntry) => {
    const cur = settingsRef.current;
    if (!cur.enableLiveTranslation || !cur.enableContextRefiner) return;
    const viEntry = viRef.current.find((v) => v.linkedENID === enEntry.id);
    if (!viEntry) return;
    const recentOriginal = enRef.current
      .slice(-6)
      .map((e) => e.text)
      .filter(Boolean);
    const summaryBullets = [
      ...stagesRef.current.slice(-2).flatMap((s) => s.bullets),
      ...notesRef.current.slice(-3).flatMap((n) => n.bullets),
    ].slice(-8);

    refinerClientRef.current?.enqueue({
      viEntryID: viEntry.id,
      sentence: enEntry.text,
      draftTranslation: viEntry.text,
      recentOriginal,
      summaryBullets,
    });
  }, []);

  // Wire client callbacks once
  useEffect(() => {
    const translate = translateClientRef.current!;
    const summary = summaryClientRef.current!;
    const refiner = refinerClientRef.current!;
    const question = questionClientRef.current!;

    translate.onStateChange = setTranslateState;
    summary.onStateChange = setSummaryState;
    refiner.onStateChange = setRefinerState;

    translate.onInputTranscript = (chunk) => {
      lastChunkMsRef.current = Date.now();
      liveInputTranscriptListenerRef.current?.(chunk);
      let splitFinalizedEN: TranscriptEntry | null = null;
      setEnTranscripts((prev) => {
        const last = prev[prev.length - 1];
        if (last && !last.isFinal) {
          const joined = appendStreamingText(last.text, chunk);
          const split = splitLongLiveTranscript(joined);
          if (split) {
            splitFinalizedEN = { ...last, text: split.completed, isFinal: true };
            const nextRows = [...prev.slice(0, -1), splitFinalizedEN];
            if (split.remainder) {
              nextRows.push({
                id: uid(),
                timestampMs: Date.now(),
                text: split.remainder,
                isFinal: false,
                isRefined: false,
              });
            }
            return nextRows;
          }
          return [...prev.slice(0, -1), { ...last, text: joined }];
        }
        return [
          ...prev,
          {
            id: uid(),
            timestampMs: Date.now(),
            text: chunk.trimStart(),
            isFinal: false,
            isRefined: false,
          },
        ];
      });
      if (splitFinalizedEN) {
        const captured = splitFinalizedEN;
        setTimeout(() => enqueueRefineIfNeeded(captured), 60);
      }
      scheduleAutoSave();
    };

    translate.onOutputTranslation = (chunk) => {
      if (!settingsRef.current.enableLiveTranslation) return;
      lastChunkMsRef.current = Date.now();
      const currentEnDraft = enRef.current[enRef.current.length - 1];
      const linkedEnId = currentEnDraft && !currentEnDraft.isFinal ? currentEnDraft.id : enRef.current[enRef.current.length - 1]?.id;

      setViTranscripts((prev) => {
        const last = prev[prev.length - 1];
        if (last && !last.isFinal) {
          const joined = appendStreamingText(last.text, chunk);
          const split = splitLongLiveTranscript(joined);
          if (split) {
            const finalizedVI: TranscriptEntry = {
              ...last,
              text: split.completed,
              isFinal: true,
              linkedENID: last.linkedENID ?? linkedEnId,
            };
            const nextRows = [...prev.slice(0, -1), finalizedVI];
            if (split.remainder) {
              nextRows.push({
                id: uid(),
                timestampMs: Date.now(),
                text: split.remainder,
                isFinal: false,
                isRefined: false,
                linkedENID: linkedEnId,
              });
            }
            return nextRows;
          }
          const updated = {
            ...last,
            text: joined,
            linkedENID: last.linkedENID ?? linkedEnId,
          };
          return [...prev.slice(0, -1), updated];
        }
        return [
          ...prev,
          {
            id: uid(),
            timestampMs: Date.now(),
            text: chunk.trimStart(),
            isFinal: false,
            isRefined: false,
            linkedENID: linkedEnId,
          },
        ];
      });
      scheduleAutoSave();
    };

    translate.onTurnComplete = () => {
      let finalizedEN: TranscriptEntry | null = null;
      setEnTranscripts((prev) => {
        const last = prev[prev.length - 1];
        if (!last || last.isFinal) return prev;
        finalizedEN = { ...last, isFinal: true };
        return [...prev.slice(0, -1), finalizedEN];
      });
      setViTranscripts((prev) => {
        const last = prev[prev.length - 1];
        if (!last || last.isFinal) return prev;
        const linkedId = last.linkedENID ?? finalizedEN?.id;
        return [...prev.slice(0, -1), { ...last, isFinal: true, linkedENID: linkedId }];
      });
      if (finalizedEN) {
        const captured = finalizedEN;
        setTimeout(() => enqueueRefineIfNeeded(captured), 60);
      }
      scheduleAutoSave();
    };

    refiner.onRefinedTranslation = (viEntryID, refinedText) => {
      setRefiningVIEntryIDs((prev) => prev.filter((id) => id !== viEntryID));
      setViTranscripts((prev) =>
        prev.map((item) =>
          item.id === viEntryID ? { ...item, text: refinedText.trim(), isRefined: true } : item
        )
      );
      scheduleAutoSave();
    };

    refiner.onRefineFailed = (viEntryID) => {
      setRefiningVIEntryIDs((prev) => prev.filter((id) => id !== viEntryID));
    };

    summary.onSummaryDelta = (partial) => {
      const targetID = activeSummaryNoteIDRef.current;
      if (!targetID) return;
      if (settingsRef.current.filterOffTopicChatter && SummaryBulletParser.isStreamingSkipPrefix(partial)) return;
      const bullets = SummaryBulletParser.parseBullets(partial);
      setSummaryNotes((prev) =>
        prev.map((n) => (n.id === targetID ? { ...n, rawText: partial, bullets } : n))
      );
    };

    summary.onSummaryComplete = (finalText) => {
      const targetID = activeSummaryNoteIDRef.current;
      activeSummaryNoteIDRef.current = null;
      if (!targetID) return;
      const bullets = SummaryBulletParser.parseBullets(finalText);
      const isSkipped =
        (settingsRef.current.filterOffTopicChatter && SummaryBulletParser.isSkippedInterval(finalText)) ||
        (bullets.length === 0 && !finalText.trim());

      if (isSkipped) {
        setSummaryNotes((prev) => {
          const filtered = prev.filter((n) => n.id !== targetID);
          notesRef.current = filtered;
          return filtered;
        });
        return;
      }

      setSummaryNotes((prev) => {
        const updated = prev.map((n) =>
          n.id === targetID ? { ...n, rawText: finalText, bullets, isFinal: true } : n
        );
        notesRef.current = updated;
        translate.updateDynamicContext(buildLiveDynamicContext());
        // Trigger stage roll-up compression when finalized unrolled notes hit 16
        const unrolled = updated.slice(lastSummarizedNoteCountRef.current);
        if (unrolled.length >= 16) {
          const slice12 = unrolled.slice(0, 12);
          lastSummarizedNoteCountRef.current += 12;
          const nextStageIndex = stagesRef.current.length + 1;
          const stageStart = slice12[0].elapsedStart;
          const stageEnd = slice12[slice12.length - 1].elapsedEnd;
          const cur = settingsRef.current;
          if (cur.apiKey) {
            summary.requestStageSummary({
              apiKey: cur.apiKey,
              model: cur.summaryModel,
              targetLanguageCode: cur.targetLanguageCode,
              translationDomainID: effectiveSummaryDomainID(cur),
              stageIndex: nextStageIndex,
              timeRangeLabel: formatTimeRange(stageStart, stageEnd),
              intervalNotesText: slice12.map(
                (n) => `[${formatTimeRange(n.elapsedStart, n.elapsedEnd)}] ${n.bullets.join('; ')}`
              ),
              glossary: cur.glossaryContext,
              filterOffTopicChatter: cur.filterOffTopicChatter,
            });
          }
        }
        return updated;
      });
      scheduleAutoSave();
    };

    summary.onSummaryError = (message) => {
      const failedID = activeSummaryNoteIDRef.current;
      activeSummaryNoteIDRef.current = null;
      if (failedID) {
        setSummaryNotes((prev) =>
          prev.filter(
            (n) => !(n.id === failedID && n.bullets.length === 0 && !n.rawText.trim())
          )
        );
      }
      setErrorBanner(`Summary: ${message}`);
    };

    summary.onStageSummaryComplete = (finalText) => {
      const bullets = SummaryBulletParser.parseBullets(finalText);
      const startNoteIdx = Math.max(0, lastSummarizedNoteCountRef.current - 12);
      const batch = notesRef.current.slice(startNoteIdx, lastSummarizedNoteCountRef.current);
      const elapsedStart = batch[0]?.elapsedStart ?? 0;
      const elapsedEnd = batch[batch.length - 1]?.elapsedEnd ?? elapsedStart;
      setStageSummaries((prev) => {
        const nextStages = [
          ...prev,
          {
            id: uid(),
            stageIndex: prev.length + 1,
            elapsedStart,
            elapsedEnd,
            coveredNoteCount: batch.length || 12,
            bullets,
            rawText: finalText,
            createdAtMs: Date.now(),
          },
        ];
        stagesRef.current = nextStages;
        translate.updateDynamicContext(buildLiveDynamicContext());
        return nextStages;
      });
      scheduleAutoSave();
    };

    summary.onStageSummaryError = (message) => {
      setErrorBanner(`Stage summary: ${message}`);
    };

    question.onDelta = (partial) => {
      setQuestionMessages((prev) => {
        const last = prev[prev.length - 1];
        if (!last || last.role !== 'assistant' || !last.isStreaming) return prev;
        return [...prev.slice(0, -1), { ...last, text: partial }];
      });
    };

    question.onComplete = (finalText) => {
      setIsGeneratingQuestion(false);
      setQuestionMessages((prev) => {
        const last = prev[prev.length - 1];
        if (!last || last.role !== 'assistant') return prev;
        return [...prev.slice(0, -1), { ...last, text: finalText, isStreaming: false }];
      });
      scheduleAutoSave();
    };

    question.onError = (message) => {
      setIsGeneratingQuestion(false);
      setQuestionMessages((prev) => {
        const last = prev[prev.length - 1];
        if (!last || last.role !== 'assistant') return prev;
        return [
          ...prev.slice(0, -1),
          { ...last, text: `⚠️ ${message}`, isStreaming: false },
        ];
      });
    };
  }, [enqueueRefineIfNeeded, scheduleAutoSave]);

  // Tauri audio event listeners
  useEffect(() => {
    let unsubs: Array<() => void> = [];
    void (async () => {
      const u1 = await PlatformBridge.onAudioChunk(({ pcm16Base64 }) => {
        translateClientRef.current?.sendAudioChunk(pcm16Base64);
      });
      const u2 = await PlatformBridge.onAudioLevel(({ level }) => {
        telemetryStore.setAudioLevel(level);
      });
      const u3 = await PlatformBridge.onAudioError(({ message }) => {
        setErrorBanner(message);
      });
      const u4 = await PlatformBridge.onAudioStopped(({ message }) => {
        if (isCapturingRef.current && !isPausedRef.current) {
          setIsCapturing(false);
          if (message) setErrorBanner(message);
        }
      });
      unsubs = [u1, u2, u3, u4];
    })();
    return () => {
      unsubs.forEach((u) => u());
    };
  }, []);

  // Elapsed timer, silence finalization, & interval summary trigger
  const triggerIntervalSummary = useCallback((nowElapsedSec: number) => {
    const cur = settingsRef.current;
    if (!cur.apiKey.trim()) return;

    const startWindowSec = lastSummaryTickSecRef.current;
    if (nowElapsedSec <= startWindowSec) return;
    lastSummaryTickSecRef.current = nowElapsedSec;

    const sessionStartMs = sessionStartMsRef.current ?? Date.now();
    const windowStartMs = lastSummaryWallMsRef.current ?? (sessionStartMs + startWindowSec * 1000);
    const windowEndMs = Date.now();
    lastSummaryWallMsRef.current = windowEndMs;
    const preRollStartMs = Math.max(sessionStartMs, windowStartMs - 8000);

    const filterInWindow = (list: TranscriptEntry[], minMs: number, maxMs: number, inclusiveEnd: boolean) =>
      list
        .filter((item) => {
          const inRange =
            item.timestampMs >= minMs &&
            (inclusiveEnd ? item.timestampMs <= maxMs : item.timestampMs < maxMs);
          return inRange || (inclusiveEnd && !item.isFinal);
        })
        .map((item) => item.text.trim())
        .filter(Boolean);

    const viWindowLines = cur.enableLiveTranslation
      ? filterInWindow(viRef.current, windowStartMs, windowEndMs, true)
      : [];
    const useVI = viWindowLines.length > 0;
    const windowLines = useVI
      ? viWindowLines
      : filterInWindow(enRef.current, windowStartMs, windowEndMs, true);

    if (windowLines.length === 0) return;

    const previousContextLines = filterInWindow(
      useVI ? viRef.current : enRef.current,
      preRollStartMs,
      windowStartMs,
      false
    );

    let topicAnchorBullets: string[] = [];
    if (cur.filterOffTopicChatter) {
      const finalizedWork = notesRef.current
        .filter((n) => n.isFinal)
        .slice(-3)
        .flatMap((n) => n.bullets)
        .slice(-5);
      topicAnchorBullets =
        finalizedWork.length > 0
          ? finalizedWork
          : stagesRef.current.slice(-1).flatMap((s) => s.bullets).slice(-5);
    }

    const noteID = uid();
    activeSummaryNoteIDRef.current = noteID;
    setSummaryNotes((prev) => [
      ...prev,
      {
        id: noteID,
        elapsedStart: startWindowSec,
        elapsedEnd: nowElapsedSec,
        createdAtMs: Date.now(),
        bullets: [],
        rawText: '',
        isFinal: false,
      },
    ]);

    summaryClientRef.current?.requestIntervalSummary({
      apiKey: cur.apiKey.trim(),
      model: cur.summaryModel,
      targetLanguageCode: cur.targetLanguageCode,
      translationDomainID: effectiveSummaryDomainID(cur),
      timeRangeLabel: formatTimeRange(startWindowSec, nowElapsedSec),
      previousContextLines,
      windowLines,
      glossary: cur.glossaryContext,
      recentWorkBullets: topicAnchorBullets,
      filterOffTopicChatter: cur.filterOffTopicChatter,
    });
  }, []);

  useEffect(() => {
    if (!isCapturing || isPaused) return;
    const timer = setInterval(() => {
      const start = sessionStartMsRef.current ?? Date.now();
      const sec = Math.max(
        0,
        Math.floor((Date.now() - start - pausedAccumulatedMsRef.current) / 1000)
      );
      telemetryStore.setElapsedSeconds(sec);

      // Finalize open streaming turn after 1.6s of inactivity
      if (Date.now() - lastChunkMsRef.current > 1600) {
        const lastEN = enRef.current[enRef.current.length - 1];
        if (lastEN && !lastEN.isFinal) {
          translateClientRef.current?.onTurnComplete?.();
        }
      }

      const intervalSec = Math.max(15, settingsRef.current.summaryIntervalSeconds || 30);
      if (sec - lastSummaryTickSecRef.current >= intervalSec && !activeSummaryNoteIDRef.current) {
        triggerIntervalSummary(sec);
      }
    }, 500);
    return () => clearInterval(timer);
  }, [isCapturing, isPaused, triggerIntervalSummary]);

  // Network/wake recovery
  useEffect(() => {
    const handleWakeOrOnline = () => {
      if (!isCapturingRef.current || isPausedRef.current) return;
      translateClientRef.current?.reconnectNowIfNeeded();
      if (settingsRef.current.enableLiveTranslation && settingsRef.current.enableContextRefiner) {
        refinerClientRef.current?.reconnectNowIfNeeded();
      }
    };
    window.addEventListener('online', handleWakeOrOnline);
    const onVis = () => {
      if (document.visibilityState === 'visible') handleWakeOrOnline();
    };
    document.addEventListener('visibilitychange', onVis);
    return () => {
      window.removeEventListener('online', handleWakeOrOnline);
      document.removeEventListener('visibilitychange', onVis);
    };
  }, []);

  const startCapture = useCallback(async () => {
    const cur = settingsRef.current;
    const key = cur.apiKey.trim();
    if (!key) {
      setIsSettingsOpen(true);
      setErrorBanner(
        t(
          'Vui lòng nhập Gemini API Key trong Cài đặt trước khi bắt đầu.',
          'Please enter your Gemini API Key in Settings before starting.'
        )
      );
      return;
    }

    setErrorBanner(null);
    sessionStartMsRef.current = Date.now();
    pausedAccumulatedMsRef.current = 0;
    pauseStartedAtMsRef.current = null;
    lastSummaryWallMsRef.current = sessionStartMsRef.current;
    currentSessionFilePathRef.current = cur.enableAutoSave && cur.autoSaveDirectoryPath
      ? PlatformBridge.joinPath(
          cur.autoSaveDirectoryPath,
          `meeting-${formatFileStamp(sessionStartMsRef.current)}.md`
        )
      : null;
    lastSummaryTickSecRef.current = 0;
    activeSummaryNoteIDRef.current = null;
    lastSummarizedNoteCountRef.current = 0;
    telemetryStore.setElapsedSeconds(0);
    isPausedRef.current = false;
    setIsPaused(false);

    try {
      translateClientRef.current?.connect({
        apiKey: key,
        model: cur.translateModel,
        targetLanguageCode: cur.targetLanguageCode,
        translationDomainID: cur.translationDomainID,
        glossary: cur.glossaryContext,
        enableTranslationOutput: cur.enableLiveTranslation,
        dynamicContext: buildLiveDynamicContext(),
      });

      summaryClientRef.current?.connect({
        apiKey: key,
        model: cur.summaryModel,
        targetLanguageCode: cur.targetLanguageCode,
        translationDomainID: effectiveSummaryDomainID(cur),
        glossary: cur.glossaryContext,
        filterOffTopicChatter: cur.filterOffTopicChatter,
      });

      if (cur.enableLiveTranslation && cur.enableContextRefiner) {
        refinerClientRef.current?.connect({
          apiKey: key,
          model: cur.summaryModel,
          targetLanguageCode: cur.targetLanguageCode,
          translationDomainID: cur.translationDomainID,
          glossary: cur.glossaryContext,
        });
      }

      await PlatformBridge.startAudioCapture({
        sourceId: selectedSourceID,
        captureMicrophone: cur.captureMicrophone,
        enableSilenceGate: cur.enableSilenceGate,
      });
      setIsCapturing(true);
    } catch (err) {
      translateClientRef.current?.disconnect();
      summaryClientRef.current?.disconnect();
      refinerClientRef.current?.disconnect();
      setIsCapturing(false);
      setErrorBanner(err instanceof Error ? err.message : String(err));
    }
  }, [selectedSourceID, t]);

  const stopCapture = useCallback(async () => {
    if (pauseStartedAtMsRef.current !== null) {
      pausedAccumulatedMsRef.current += Math.max(0, Date.now() - pauseStartedAtMsRef.current);
      pauseStartedAtMsRef.current = null;
    }
    const endSec = sessionStartMsRef.current
      ? Math.max(
          0,
          Math.floor((Date.now() - sessionStartMsRef.current - pausedAccumulatedMsRef.current) / 1000)
        )
      : telemetryStore.getElapsedSeconds();

    if (!isPausedRef.current && endSec > lastSummaryTickSecRef.current && !activeSummaryNoteIDRef.current) {
      triggerIntervalSummary(endSec);
    }

    isPausedRef.current = false;
    setIsPaused(false);
    isCapturingRef.current = false;
    setIsCapturing(false);
    telemetryStore.setAudioLevel(0);
    await PlatformBridge.stopAudioCapture();
    translateClientRef.current?.disconnect();
    refinerClientRef.current?.disconnect();
    if (!activeSummaryNoteIDRef.current) {
      summaryClientRef.current?.disconnect();
    }
    await persistAutoSaveNow();
    void refreshSavedSessions();
  }, [persistAutoSaveNow, refreshSavedSessions, triggerIntervalSummary]);

  const pauseCapture = useCallback(async () => {
    if (!isCapturingRef.current || isPausedRef.current) return;
    translateClientRef.current?.onTurnComplete?.();
    pauseStartedAtMsRef.current = Date.now();
    isPausedRef.current = true;
    setIsPaused(true);
    telemetryStore.setAudioLevel(0);
    await PlatformBridge.stopAudioCapture();
    translateClientRef.current?.disconnect();
    refinerClientRef.current?.disconnect();
    if (!activeSummaryNoteIDRef.current) {
      summaryClientRef.current?.disconnect();
    }
    await persistAutoSaveNow();
  }, [persistAutoSaveNow]);

  const resumeCapture = useCallback(async () => {
    if (!isCapturingRef.current || !isPausedRef.current) return;
    const cur = settingsRef.current;
    const key = cur.apiKey.trim();
    if (!key) {
      setIsSettingsOpen(true);
      setErrorBanner(
        t(
          'Vui lòng nhập Gemini API Key trong Cài đặt trước khi tiếp tục.',
          'Please enter your Gemini API Key in Settings before resuming.'
        )
      );
      return;
    }

    if (pauseStartedAtMsRef.current !== null) {
      pausedAccumulatedMsRef.current += Math.max(0, Date.now() - pauseStartedAtMsRef.current);
      pauseStartedAtMsRef.current = null;
    }
    isPausedRef.current = false;
    setIsPaused(false);
    setErrorBanner(null);
    lastChunkMsRef.current = Date.now();

    try {
      translateClientRef.current?.connect({
        apiKey: key,
        model: cur.translateModel,
        targetLanguageCode: cur.targetLanguageCode,
        translationDomainID: cur.translationDomainID,
        glossary: cur.glossaryContext,
        enableTranslationOutput: cur.enableLiveTranslation,
        dynamicContext: buildLiveDynamicContext(),
      });

      summaryClientRef.current?.connect({
        apiKey: key,
        model: cur.summaryModel,
        targetLanguageCode: cur.targetLanguageCode,
        translationDomainID: effectiveSummaryDomainID(cur),
        glossary: cur.glossaryContext,
        filterOffTopicChatter: cur.filterOffTopicChatter,
      });

      if (cur.enableLiveTranslation && cur.enableContextRefiner) {
        refinerClientRef.current?.connect({
          apiKey: key,
          model: cur.summaryModel,
          targetLanguageCode: cur.targetLanguageCode,
          translationDomainID: cur.translationDomainID,
          glossary: cur.glossaryContext,
        });
      }

      await PlatformBridge.startAudioCapture({
        sourceId: selectedSourceID,
        captureMicrophone: cur.captureMicrophone,
        enableSilenceGate: cur.enableSilenceGate,
      });
    } catch (err) {
      pauseStartedAtMsRef.current = Date.now();
      isPausedRef.current = true;
      setIsPaused(true);
      translateClientRef.current?.disconnect();
      refinerClientRef.current?.disconnect();
      if (!activeSummaryNoteIDRef.current) {
        summaryClientRef.current?.disconnect();
      }
      setErrorBanner(err instanceof Error ? err.message : String(err));
    }
  }, [selectedSourceID, t]);

  const togglePauseCapture = useCallback(async () => {
    if (!isCapturingRef.current) return;
    if (isPausedRef.current) {
      await resumeCapture();
    } else {
      await pauseCapture();
    }
  }, [pauseCapture, resumeCapture]);

  const deleteSummaryNote = useCallback(
    (noteID: string) => {
      if (activeSummaryNoteIDRef.current === noteID) {
        activeSummaryNoteIDRef.current = null;
      }
      setSummaryNotes((prev) => {
        const idx = prev.findIndex((n) => n.id === noteID);
        if (idx === -1) return prev;
        const wasFinal = prev[idx].isFinal;
        const finalizedBefore = prev.slice(0, idx).filter((n) => n.isFinal).length;
        const next = prev.filter((n) => n.id !== noteID);
        if (wasFinal && finalizedBefore < lastSummarizedNoteCountRef.current) {
          lastSummarizedNoteCountRef.current = Math.max(0, lastSummarizedNoteCountRef.current - 1);
        }
        lastSummarizedNoteCountRef.current = Math.min(
          lastSummarizedNoteCountRef.current,
          next.filter((n) => n.isFinal).length
        );
        notesRef.current = next;
        return next;
      });
      scheduleAutoSave();
    },
    [scheduleAutoSave]
  );

  const clearSession = useCallback(() => {
    summaryClientRef.current?.disconnect();
    isPausedRef.current = false;
    setIsPaused(false);
    pausedAccumulatedMsRef.current = 0;
    pauseStartedAtMsRef.current = null;
    setEnTranscripts([]);
    setViTranscripts([]);
    setSummaryNotes([]);
    setStageSummaries([]);
    setQuestionMessages([]);
    setRefiningVIEntryIDs([]);
    telemetryStore.setElapsedSeconds(0);
    lastSummaryTickSecRef.current = 0;
    lastSummaryWallMsRef.current = isCapturingRef.current ? Date.now() : null;
    activeSummaryNoteIDRef.current = null;
    lastSummarizedNoteCountRef.current = 0;
    sessionStartMsRef.current = isCapturingRef.current ? Date.now() : null;
    currentSessionFilePathRef.current = null;
  }, []);

  const toggleMicrophone = useCallback(async () => {
    const next = !settingsRef.current.captureMicrophone;
    updateSettings({ captureMicrophone: next });
    if (isCapturingRef.current && !isPausedRef.current) {
      try {
        await PlatformBridge.startAudioCapture({
          sourceId: selectedSourceID,
          captureMicrophone: next,
          enableSilenceGate: settingsRef.current.enableSilenceGate,
        });
      } catch (err) {
        updateSettings({ captureMicrophone: !next });
        setErrorBanner(err instanceof Error ? err.message : String(err));
      }
    }
  }, [selectedSourceID, updateSettings]);

  // Reconnect live translation/domain settings cleanly when user changes domain, target language, or live translation toggle
  const applyLiveTranslationToggle = useCallback(
    (enabled: boolean) => {
      updateSettings({ enableLiveTranslation: enabled });
      if (isCapturingRef.current && !isPausedRef.current && settingsRef.current.apiKey.trim()) {
        const cur = { ...settingsRef.current, enableLiveTranslation: enabled };
        translateClientRef.current?.connect({
          apiKey: cur.apiKey.trim(),
          model: cur.translateModel,
          targetLanguageCode: cur.targetLanguageCode,
          translationDomainID: cur.translationDomainID,
          glossary: cur.glossaryContext,
          enableTranslationOutput: enabled,
          dynamicContext: buildLiveDynamicContext(),
        });
        if (enabled && cur.enableContextRefiner) {
          refinerClientRef.current?.connect({
            apiKey: cur.apiKey.trim(),
            model: cur.summaryModel,
            targetLanguageCode: cur.targetLanguageCode,
            translationDomainID: cur.translationDomainID,
            glossary: cur.glossaryContext,
          });
        } else {
          refinerClientRef.current?.disconnect();
        }
        summaryClientRef.current?.disconnect();
      }
    },
    [updateSettings]
  );

  const changeDomain = useCallback(
    (domainID: string) => {
      updateSettings({ translationDomainID: domainID });
      if (isCapturingRef.current && !isPausedRef.current && settingsRef.current.apiKey.trim()) {
        const cur = { ...settingsRef.current, translationDomainID: domainID };
        translateClientRef.current?.connect({
          apiKey: cur.apiKey.trim(),
          model: cur.translateModel,
          targetLanguageCode: cur.targetLanguageCode,
          translationDomainID: domainID,
          glossary: cur.glossaryContext,
          enableTranslationOutput: cur.enableLiveTranslation,
          dynamicContext: buildLiveDynamicContext(),
        });
        if (cur.enableLiveTranslation) {
          summaryClientRef.current?.disconnect();
        }
        if (cur.enableLiveTranslation && cur.enableContextRefiner) {
          refinerClientRef.current?.connect({
            apiKey: cur.apiKey.trim(),
            model: cur.summaryModel,
            targetLanguageCode: cur.targetLanguageCode,
            translationDomainID: domainID,
            glossary: cur.glossaryContext,
          });
        }
      }
    },
    [updateSettings]
  );

  const changeTargetLanguage = useCallback(
    (code: string) => {
      updateSettings({ targetLanguageCode: code });
      if (isCapturingRef.current && !isPausedRef.current && settingsRef.current.apiKey.trim()) {
        const cur = { ...settingsRef.current, targetLanguageCode: code };
        translateClientRef.current?.connect({
          apiKey: cur.apiKey.trim(),
          model: cur.translateModel,
          targetLanguageCode: code,
          translationDomainID: cur.translationDomainID,
          glossary: cur.glossaryContext,
          enableTranslationOutput: cur.enableLiveTranslation,
          dynamicContext: buildLiveDynamicContext(),
        });
        if (cur.enableLiveTranslation && cur.enableContextRefiner) {
          refinerClientRef.current?.connect({
            apiKey: cur.apiKey.trim(),
            model: cur.summaryModel,
            targetLanguageCode: code,
            translationDomainID: cur.translationDomainID,
            glossary: cur.glossaryContext,
          });
        }
      }
    },
    [buildLiveDynamicContext, updateSettings]
  );

  const applyGlossaryContext = useCallback(
    (newGlossary: string) => {
      updateSettings({ glossaryContext: newGlossary });
      if (isCapturingRef.current && !isPausedRef.current && settingsRef.current.apiKey.trim()) {
        const cur = { ...settingsRef.current, glossaryContext: newGlossary };
        translateClientRef.current?.updateDynamicContext(buildLiveDynamicContext());
        translateClientRef.current?.updateGlossary(newGlossary, true);
        if (!activeSummaryNoteIDRef.current) {
          summaryClientRef.current?.disconnect();
          summaryClientRef.current?.connect({
            apiKey: cur.apiKey.trim(),
            model: cur.summaryModel,
            targetLanguageCode: cur.targetLanguageCode,
            translationDomainID: effectiveSummaryDomainID(cur),
            glossary: newGlossary,
            filterOffTopicChatter: cur.filterOffTopicChatter,
          });
        }
        if (cur.enableLiveTranslation && cur.enableContextRefiner) {
          refinerClientRef.current?.connect({
            apiKey: cur.apiKey.trim(),
            model: cur.summaryModel,
            targetLanguageCode: cur.targetLanguageCode,
            translationDomainID: cur.translationDomainID,
            glossary: newGlossary,
          });
        }
      }
    },
    [buildLiveDynamicContext, updateSettings]
  );

  const refineTranslationRow = useCallback(
    (viEntryID: string) => {
      const cur = settingsRef.current;
      const key = cur.apiKey.trim();
      if (!key) {
        setIsSettingsOpen(true);
        setErrorBanner(
          t(
            'Vui lòng nhập Gemini API Key trong Cài đặt trước khi dịch chuẩn lại.',
            'Please enter your Gemini API Key in Settings before refining.'
          )
        );
        return;
      }
      if (refiningVIIDsRef.current.includes(viEntryID)) return;
      const viEntry = viRef.current.find((v) => v.id === viEntryID);
      if (!viEntry) return;

      let matchedIdx = viEntry.linkedENID
        ? enRef.current.findIndex((e) => e.id === viEntry.linkedENID)
        : -1;
      if (matchedIdx < 0) {
        let bestDelta = Infinity;
        enRef.current.forEach((candidate, idx) => {
          const delta = Math.abs(candidate.timestampMs - viEntry.timestampMs);
          if (delta <= 15_000 && delta < bestDelta) {
            bestDelta = delta;
            matchedIdx = idx;
          }
        });
      }

      let sourceSentence = viEntry.text.trim();
      let recentOriginal: string[] = [];
      if (matchedIdx >= 0) {
        const matchedEN = enRef.current[matchedIdx].text.trim();
        if (matchedEN) sourceSentence = matchedEN;
        recentOriginal = enRef.current
          .slice(Math.max(0, matchedIdx - 5), matchedIdx)
          .map((e) => e.text.trim())
          .filter(Boolean);
      } else {
        recentOriginal = enRef.current
          .slice(-5)
          .map((e) => e.text.trim())
          .filter(Boolean);
      }
      if (!sourceSentence) return;

      const summaryBullets = [
        ...stagesRef.current.slice(-1).flatMap((s) => s.bullets).slice(0, 2),
        ...notesRef.current.filter((n) => n.isFinal).slice(-3).flatMap((n) => n.bullets),
      ].slice(-6);

      refiningVIIDsRef.current = [...refiningVIIDsRef.current, viEntryID];
      setRefiningVIEntryIDs((prev) => (prev.includes(viEntryID) ? prev : [...prev, viEntryID]));
      refinerClientRef.current?.enqueueOnDemand(
        {
          apiKey: key,
          model: cur.summaryModel,
          targetLanguageCode: cur.targetLanguageCode,
          translationDomainID: cur.translationDomainID,
          glossary: cur.glossaryContext,
        },
        {
          viEntryID,
          sentence: sourceSentence,
          draftTranslation: viEntry.text,
          recentOriginal,
          summaryBullets,
        }
      );
    },
    [t]
  );

  const sendQuestion = useCallback((ideaRaw: string) => {
    const idea = ideaRaw.trim();
    if (!idea) return;
    const cur = settingsRef.current;
    if (!cur.apiKey.trim()) {
      if (isMiniModeRef.current) {
        setErrorBanner(
          t(
            'Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi dùng Gợi ý câu hỏi.',
            'Please enter your Gemini API Key in Settings before using Question Coach.'
          )
        );
      } else {
        setIsSettingsOpen(true);
      }
      return;
    }

    const userMsg: QuestionChatMessage = {
      id: uid(),
      role: 'user',
      text: idea,
      timestampMs: Date.now(),
      isStreaming: false,
    };
    const assistantMsg: QuestionChatMessage = {
      id: uid(),
      role: 'assistant',
      text: '',
      timestampMs: Date.now(),
      isStreaming: true,
    };
    setQuestionMessages((prev) => [...prev, userMsg, assistantMsg]);
    setIsGeneratingQuestion(true);

    questionClientRef.current?.generateQuestion({
      apiKey: cur.apiKey.trim(),
      model: cur.summaryModel,
      userIdea: idea,
      translationDomainID: cur.translationDomainID,
      stageSummariesText: stagesRef.current.map(
        (s) => `Chặng ${s.stageIndex} [${formatTimeRange(s.elapsedStart, s.elapsedEnd)}]: ${s.bullets.join('; ')}`
      ),
      summaryNotesText: notesRef.current.map(
        (n) => `[${formatTimeRange(n.elapsedStart, n.elapsedEnd)}] ${n.bullets.join('; ')}`
      ),
      recentOriginalLines: enRef.current
        .slice(-8)
        .map((e) => e.text)
        .filter(Boolean),
      glossary: cur.glossaryContext,
    });
  }, [t]);

  const clearQuestionMessages = useCallback(() => {
    setQuestionMessages([]);
    setIsGeneratingQuestion(false);
  }, []);

  const setWindowMode = useCallback(async (mini: boolean) => {
    setIsMiniModeState(mini);
    if (mini) {
      setIsSettingsOpen(false);
      setIsMinutesOpen(false);
    }
    await PlatformBridge.setWindowMode(mini);
  }, []);

  const openMinutesSheet = useCallback(async () => {
    setIsMinutesOpen(true);
    setMinutesErrorMessage(null);
    await refreshSavedSessions();
  }, [refreshSavedSessions]);

  const selectHistorySession = useCallback(async (filePath: string | null) => {
    setSelectedMinutesHistoryFilePath(filePath);
    setMinutesErrorMessage(null);
    setGoogleDriveSyncError(null);
    setGoogleDriveSyncNotice(null);
    setLastGoogleDriveFolderURL(null);
    if (!filePath) return;
    const match =
      savedSessions.find((s) => s.filePath === filePath) ??
      (externalHistorySession?.filePath === filePath ? externalHistorySession : null);
    if (match?.existingMinutesPath) {
      try {
        const existing = await PlatformBridge.readTextFile(match.existingMinutesPath);
        if (existing.trim()) {
          setMinutesMarkdown(existing);
          activeMinutesMetaRef.current = {
            startedAtMs: match.startedAtMs || match.modifiedAtMs,
            targetLanguageCode: settingsRef.current.targetLanguageCode,
            title: '',
            historyFilePath: match.filePath,
          };
        }
      } catch {
        // ignore missing minutes preview
      }
    }
  }, [externalHistorySession, savedSessions]);

  const chooseExternalHistoryFile = useCallback(async () => {
    const picked = await PlatformBridge.openMarkdownFileDialog(
      settingsRef.current.autoSaveDirectoryPath || undefined
    );
    if (!picked) return;
    const inspected = await PlatformBridge.inspectSessionFile(picked);
    if (inspected) {
      setExternalHistorySession(inspected);
      setSelectedMinutesHistoryFilePath(inspected.filePath);
      if (inspected.existingMinutesPath) {
        try {
          const existing = await PlatformBridge.readTextFile(inspected.existingMinutesPath);
          if (existing.trim()) setMinutesMarkdown(existing);
        } catch {
          // ignore
        }
      }
    }
  }, []);

  const hasCurrentMinutesSourceContent = useMemo(
    () =>
      summaryNotes.some((n) => n.bullets.length > 0 || n.rawText.trim().length > 0) ||
      stageSummaries.length > 0 ||
      enTranscripts.length > 0 ||
      viTranscripts.length > 0,
    [summaryNotes, stageSummaries, enTranscripts, viTranscripts]
  );

  const selectedHistorySummary = useMemo(() => {
    if (!selectedMinutesHistoryFilePath) return null;
    return (
      savedSessions.find((s) => s.filePath === selectedMinutesHistoryFilePath) ??
      (externalHistorySession?.filePath === selectedMinutesHistoryFilePath
        ? externalHistorySession
        : null)
    );
  }, [externalHistorySession, savedSessions, selectedMinutesHistoryFilePath]);

  const generateMinutes = useCallback(async () => {
    const cur = settingsRef.current;
    const key = cur.apiKey.trim();
    if (!key) {
      setMinutesErrorMessage(
        t(
          'Vui lòng nhập Gemini API Key trong Cài đặt trước khi tạo biên bản.',
          'Please enter your Gemini API Key in Settings first.'
        )
      );
      return;
    }

    setMinutesErrorMessage(null);
    setMinutesUsedModel(null);
    setIsGeneratingMinutes(true);
    setMinutesStatusMessage(
      t('Đang chuẩn bị dữ liệu tạo biên bản...', 'Preparing meeting context for minutes...')
    );

    try {
      let parsedFromHistory: ParsedSavedMeeting | null = null;
      let historyRawMarkdown = '';
      if (selectedMinutesHistoryFilePath) {
        historyRawMarkdown = await PlatformBridge.readTextFile(selectedMinutesHistoryFilePath);
        parsedFromHistory = MeetingHistoryParser.parseMarkdown(
          historyRawMarkdown,
          selectedMinutesHistoryFilePath
        );
        if (!parsedFromHistory.hasUsableContent) {
          throw new Error(
            t(
              'File lịch sử được chọn không có nội dung tóm tắt hoặc transcript hợp lệ.',
              'Selected history file has no usable summary or transcript content.'
            )
          );
        }
      }

      const sourceMeta = audioSources.find((a) => a.id === selectedSourceID);
      const startedAtMs = parsedFromHistory
        ? parsedFromHistory.startedAtMs
        : sessionStartMsRef.current ?? Date.now();
      const endedAtMs = parsedFromHistory ? parsedFromHistory.endedAtMs : Date.now();
      const durationSeconds = parsedFromHistory
        ? parsedFromHistory.durationSeconds
        : telemetryStore.getElapsedSeconds();
      const targetLanguageCode = parsedFromHistory
        ? parsedFromHistory.targetLanguageCode
        : cur.targetLanguageCode;
      const translationDomainID = parsedFromHistory
        ? parsedFromHistory.translationDomainID
        : cur.translationDomainID;

      const stageSummariesText = parsedFromHistory
        ? parsedFromHistory.stageSummariesText
        : stagesRef.current.map(
            (s) =>
              `Chặng ${s.stageIndex} · ${formatTimeRange(s.elapsedStart, s.elapsedEnd)}: ${s.bullets.join('; ')}`
          );

      const recentSummaryNotesText = parsedFromHistory
        ? parsedFromHistory.summaryNotesText
        : notesRef.current.map(
            (n) => `[${formatTimeRange(n.elapsedStart, n.elapsedEnd)}] ${n.bullets.join('; ')}`
          );

      const fallbackTranscriptLines = parsedFromHistory
        ? parsedFromHistory.fallbackTranscriptLines
        : (viRef.current.length > 0 ? viRef.current : enRef.current).map((e) => e.text);

      const questionHistoryText = parsedFromHistory
        ? parsedFromHistory.questionTopics
        : questionsRef.current.filter((q) => q.role === 'user').map((q) => q.text);

      const metadata = {
        title: minutesTitleInput.trim(),
        attendeesHint: minutesAttendeesInput.trim(),
        startedAtMs,
        endedAtMs,
        durationSeconds,
        sourceName: sourceMeta?.name ?? 'Online Meeting',
        targetLanguageCode,
        translationDomainID,
      };

      const res = await minutesClientRef.current!.generateMinutes({
        apiKey: key,
        model: cur.minutesModel,
        fallbackModels: DEFAULT_MINUTES_FALLBACK_MODELS,
        targetLanguageCode,
        translationDomainID,
        stageSummariesText,
        recentSummaryNotesText,
        fallbackTranscriptLines,
        questionHistoryText,
        metadata,
        glossary: cur.glossaryContext,
        filterOffTopicChatter: cur.filterOffTopicChatter,
        onStatusUpdate: setMinutesStatusMessage,
      });

      const assembled = MeetingMinutesFormatter.assemble(metadata, res.text);
      activeMinutesMetaRef.current = {
        startedAtMs,
        targetLanguageCode,
        title: metadata.title,
        historyFilePath: selectedMinutesHistoryFilePath,
      };
      setMinutesMarkdown(assembled);
      setMinutesUsedModel(res.usedModel);
      setMinutesStatusMessage(
        f('Hoàn tất bằng {0}.', 'Completed with {0}.', res.usedModel)
      );

      // Auto-save bien-ban-*.md next to source or autoSave dir
      if (cur.enableAutoSave && cur.autoSaveDirectoryPath) {
        const stamp = formatFileStamp(startedAtMs);
        const savePath = PlatformBridge.joinPath(
          cur.autoSaveDirectoryPath,
          `bien-ban-cuoc-hop-${stamp}.md`
        );
        await PlatformBridge.saveTextFile(savePath, assembled);
        void refreshSavedSessions();
      }

      void PlatformBridge.sendNotification(
        t('Biên bản cuộc họp đã sẵn sàng', 'Meeting Minutes Ready'),
        minutesTitleInput.trim() || t('Nhấn để xem và xuất Word/PDF', 'Open window to review or export Word/PDF')
      );

      if (cur.enableGoogleDriveSync && isGoogleDriveConnectedRef.current && assembled.trim()) {
        const transcriptMD = selectedMinutesHistoryFilePath
          ? historyRawMarkdown
          : MeetingExportFormatter.markdown({
              en: enRef.current,
              vi: viRef.current,
              summaryNotes: notesRef.current,
              startedAtMs,
              targetLanguageCode,
              translationDomainID,
              stageSummaries: stagesRef.current,
              questionMessages: questionsRef.current,
            });
        void performSyncToGoogleDrive({
          minutesMarkdown: assembled,
          transcriptMarkdown: transcriptMD,
          startedAtMs,
          explicitTitle: metadata.title,
          targetLanguageCode,
        });
      }
    } catch (err) {
      if (!(err instanceof DOMException && err.name === 'AbortError')) {
        setMinutesErrorMessage(err instanceof Error ? err.message : String(err));
      }
    } finally {
      setIsGeneratingMinutes(false);
    }
  }, [
    audioSources,
    f,
    minutesAttendeesInput,
    minutesTitleInput,
    refreshSavedSessions,
    selectedMinutesHistoryFilePath,
    selectedSourceID,
    t,
  ]);

  const performSyncToGoogleDrive = useCallback(
    async (params: {
      minutesMarkdown: string;
      transcriptMarkdown: string;
      startedAtMs: number;
      explicitTitle: string;
      targetLanguageCode: string;
    }) => {
      if (isSyncingGoogleDriveRef.current) return;
      isSyncingGoogleDriveRef.current = true;
      setIsSyncingGoogleDrive(true);
      setGoogleDriveSyncError(null);
      setGoogleDriveSyncNotice(
        t(
          'Đang đẩy biên bản và transcript lên Google Drive...',
          'Syncing minutes and transcript to Google Drive...'
        )
      );

      try {
        const cur = settingsRef.current;
        const isVI = params.targetLanguageCode.trim().toLowerCase().startsWith('vi');
        const resolvedTitle = GoogleDriveFileNaming.resolveMeetingTitle(
          params.explicitTitle,
          params.minutesMarkdown,
          isVI
        );
        const encoder = new TextEncoder();
        const payloads: GoogleDriveSyncFilePayload[] = [];

        if (params.transcriptMarkdown.trim()) {
          payloads.push({
            fileName: GoogleDriveFileNaming.transcriptFileName(
              params.startedAtMs,
              resolvedTitle,
              isVI
            ),
            mimeType: 'text/markdown; charset=utf-8',
            data: encoder.encode(params.transcriptMarkdown),
          });
        }

        const formats = selectedGoogleDriveMinutesFormats(cur);
        for (const fmt of formats) {
          const fileName = GoogleDriveFileNaming.minutesFileName(
            params.startedAtMs,
            resolvedTitle,
            fmt,
            isVI
          );
          let bytes: Uint8Array;
          if (fmt === 'docx') {
            bytes = exportDOCX(params.minutesMarkdown, resolvedTitle);
          } else if (fmt === 'pdf') {
            bytes = await exportPDF(params.minutesMarkdown, resolvedTitle);
          } else {
            bytes = encoder.encode(params.minutesMarkdown);
          }
          payloads.push({
            fileName,
            mimeType: DRIVE_MINUTES_MIME_TYPES[fmt],
            data: bytes,
          });
        }

        const resolvedOAuth = GoogleDriveOAuthConfig.resolve(cur);
        const result = await googleDriveClientRef.current!.syncFiles({
          clientID: resolvedOAuth.clientID,
          clientSecret: resolvedOAuth.clientSecret,
          rootFolderName: cur.googleDriveRootFolderName,
          rootFolderIDInput: cur.googleDriveRootFolderID,
          meetingDateMs: params.startedAtMs,
          files: payloads,
        });

        setLastGoogleDriveFolderURL(result.dayFolderURL);
        setGoogleDriveSyncError(null);
        setGoogleDriveSyncNotice(
          f(
            'Đã đồng bộ {0} file vào {1}/{2}',
            'Synced {0} file(s) to {1}/{2}',
            String(result.uploadedFileNames.length),
            result.rootFolderName,
            result.dayFolderName
          )
        );
      } catch (err) {
        setGoogleDriveSyncNotice(null);
        setGoogleDriveSyncError(err instanceof Error ? err.message : String(err));
      } finally {
        isSyncingGoogleDriveRef.current = false;
        setIsSyncingGoogleDrive(false);
      }
    },
    [f, t]
  );

  const connectGoogleDrive = useCallback(async () => {
    if (isConnectingGoogleDrive) return;
    const cur = settingsRef.current;
    const resolvedOAuth = GoogleDriveOAuthConfig.resolve(cur);
    if (!resolvedOAuth.clientID) {
      setGoogleDriveSyncError(
        t(
          'Vui lòng nhập Google OAuth Client ID trước khi kết nối.',
          'Please enter your Google OAuth Client ID before connecting.'
        )
      );
      return;
    }

    setIsConnectingGoogleDrive(true);
    setGoogleDriveSyncError(null);
    setGoogleDriveSyncNotice(
      t(
        'Đang mở trình duyệt để xác thực Google Drive...',
        'Opening browser to authorize Google Drive...'
      )
    );
    try {
      const tokens = await googleDriveClientRef.current!.signIn(
        resolvedOAuth.clientID,
        resolvedOAuth.clientSecret,
        resolvedOAuth.useFullScope
      );
      setIsGoogleDriveConnected(true);
      setGoogleDriveEmail(tokens.connectedEmail ?? '');
      setGoogleDriveSyncError(null);
      setGoogleDriveSyncNotice(
        t('Đã kết nối Google Drive thành công.', 'Connected to Google Drive.')
      );
    } catch (err) {
      setGoogleDriveSyncNotice(null);
      setGoogleDriveSyncError(err instanceof Error ? err.message : String(err));
    } finally {
      setIsConnectingGoogleDrive(false);
    }
  }, [isConnectingGoogleDrive, t]);

  const disconnectGoogleDrive = useCallback(async () => {
    try {
      await googleDriveClientRef.current?.disconnect();
    } catch (err) {
      setGoogleDriveSyncError(err instanceof Error ? err.message : String(err));
    }
    setIsGoogleDriveConnected(false);
    setGoogleDriveEmail('');
    setGoogleDriveSyncNotice(null);
    setLastGoogleDriveFolderURL(null);
  }, []);

  const forceSyncCurrentMinutesToDrive = useCallback(async () => {
    if (!minutesMarkdown.trim()) {
      setGoogleDriveSyncError(
        t(
          'Chưa có nội dung biên bản để đẩy lên Google Drive.',
          'No meeting minutes content available to sync to Google Drive.'
        )
      );
      return;
    }
    if (!isGoogleDriveConnectedRef.current) {
      setGoogleDriveSyncError(
        t(
          'Chưa kết nối tài khoản Google Drive. Hãy vào Cài đặt để đăng nhập.',
          'Google Drive is not connected. Sign in from Settings first.'
        )
      );
      return;
    }

    const cur = settingsRef.current;
    const historyPath = selectedMinutesHistoryFilePath ?? activeMinutesMetaRef.current?.historyFilePath ?? null;
    const historyMeta = historyPath
      ? savedSessions.find((s) => s.filePath === historyPath) ??
        (externalHistorySession?.filePath === historyPath ? externalHistorySession : null)
      : null;

    const startedAtMs =
      activeMinutesMetaRef.current?.startedAtMs ??
      historyMeta?.startedAtMs ??
      sessionStartMsRef.current ??
      Date.now();
    const targetLanguageCode =
      activeMinutesMetaRef.current?.targetLanguageCode ?? cur.targetLanguageCode;
    const explicitTitle =
      minutesTitleInput.trim() || activeMinutesMetaRef.current?.title || '';

    let transcriptMD = '';
    if (historyPath) {
      try {
        transcriptMD = await PlatformBridge.readTextFile(historyPath);
      } catch {
        transcriptMD = '';
      }
    }
    if (!transcriptMD.trim()) {
      transcriptMD = MeetingExportFormatter.markdown({
        en: enRef.current,
        vi: viRef.current,
        summaryNotes: notesRef.current,
        startedAtMs,
        targetLanguageCode,
        translationDomainID: cur.translationDomainID,
        stageSummaries: stagesRef.current,
        questionMessages: questionsRef.current,
      });
    }

    await performSyncToGoogleDrive({
      minutesMarkdown,
      transcriptMarkdown: transcriptMD,
      startedAtMs,
      explicitTitle,
      targetLanguageCode,
    });
  }, [
    externalHistorySession,
    minutesMarkdown,
    minutesTitleInput,
    performSyncToGoogleDrive,
    savedSessions,
    selectedMinutesHistoryFilePath,
    t,
  ]);

  const cancelMinutesGeneration = useCallback(() => {
    minutesClientRef.current?.cancel();
    setIsGeneratingMinutes(false);
    setMinutesStatusMessage('');
  }, []);

  const exportMinutesFile = useCallback(
    async (format: 'docx' | 'pdf' | 'md') => {
      if (!minutesMarkdown.trim()) return;
      const stamp = formatFileStamp(Date.now());
      const defaultName = `bien-ban-cuoc-hop-${stamp}.${format}`;
      const chosen = await PlatformBridge.saveFileDialog(defaultName, [format]);
      if (!chosen) return;
      const docTitle = minutesTitleInput.trim() || 'Biên bản cuộc họp';

      if (format === 'md') {
        await PlatformBridge.saveTextFile(chosen, minutesMarkdown);
      } else if (format === 'docx') {
        const bytes = exportDOCX(minutesMarkdown, docTitle);
        await PlatformBridge.saveBinaryFile(chosen, bytes);
      } else {
        const bytes = await exportPDF(minutesMarkdown, docTitle);
        await PlatformBridge.saveBinaryFile(chosen, bytes);
      }
      setStatusNotice(f('Đã xuất file: {0}', 'Exported: {0}', chosen));
      await PlatformBridge.revealInFileManager(chosen);
    },
    [f, minutesMarkdown, minutesTitleInput]
  );

  const exportSessionMarkdown = useCallback(async () => {
    const cur = settingsRef.current;
    const defaultName = `meeting-${formatFileStamp(sessionStartMsRef.current ?? Date.now())}.md`;
    const chosen = await PlatformBridge.saveFileDialog(defaultName, ['md']);
    if (!chosen) return;
    const md = MeetingExportFormatter.markdown({
      en: enRef.current,
      vi: viRef.current,
      summaryNotes: notesRef.current,
      startedAtMs: sessionStartMsRef.current ?? undefined,
      targetLanguageCode: cur.targetLanguageCode,
      translationDomainID: cur.translationDomainID,
      stageSummaries: stagesRef.current,
      questionMessages: questionsRef.current,
    });
    await PlatformBridge.saveTextFile(chosen, md);
    setStatusNotice(f('Đã lưu Markdown: {0}', 'Saved Markdown: {0}', chosen));
  }, [f]);

    return {
    settings,
    updateSettings,
    resetModelSettingsToDefault,
    platformOS,
    uiLanguage,
    t,
    f,
    audioSources,
    selectedSourceID,
    setSelectedSourceID,
    refreshAudioSources,
    isCapturing,
    isPaused,
    errorBanner,
    setErrorBanner,
    statusNotice,
    setStatusNotice,
    translateState,
    summaryState,
    refinerState,
    enTranscripts,
    viTranscripts,
    summaryNotes,
    stageSummaries,
    questionMessages,
    isGeneratingQuestion,
    refiningVIEntryIDs,
    isMiniMode,
    setWindowMode,
    isSettingsOpen,
    setIsSettingsOpen,
    isMinutesOpen,
    setIsMinutesOpen,
    openMinutesSheet,
    savedSessions,
    isRefreshingHistory,
    refreshSavedSessions,
    selectedMinutesHistoryFilePath,
    selectedHistorySummary,
    externalHistorySession,
    selectHistorySession,
    chooseExternalHistoryFile,
    hasCurrentMinutesSourceContent,
    minutesTitleInput,
    setMinutesTitleInput,
    minutesAttendeesInput,
    setMinutesAttendeesInput,
    minutesMarkdown,
    setMinutesMarkdown,
    isGeneratingMinutes,
    minutesStatusMessage,
    minutesErrorMessage,
    minutesUsedModel,
    generateMinutes,
    cancelMinutesGeneration,
    exportMinutesFile,
    exportSessionMarkdown,
    isGoogleDriveConnected,
    googleDriveEmail,
    isConnectingGoogleDrive,
    isSyncingGoogleDrive,
    googleDriveSyncNotice,
    googleDriveSyncError,
    lastGoogleDriveFolderURL,
    connectGoogleDrive,
    disconnectGoogleDrive,
    forceSyncCurrentMinutesToDrive,
    startCapture,
    stopCapture,
    pauseCapture,
    resumeCapture,
    togglePauseCapture,
    deleteSummaryNote,
    clearSession,
    applyLiveTranslationToggle,
    changeDomain,
    changeTargetLanguage,
    applyGlossaryContext,
    refineTranslationRow,
    registerLiveInputTranscriptListener,
    sendQuestion,
    clearQuestionMessages,
    toggleMicrophone,
  };
}
