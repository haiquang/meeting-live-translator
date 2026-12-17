import Foundation
import Combine
import AppKit
import Network

private final class LifecycleMonitorBag: @unchecked Sendable {
    var workspaceObservers: [NSObjectProtocol] = []
    var pathMonitor: NWPathMonitor?

    deinit {
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        pathMonitor?.cancel()
    }
}

@MainActor
public final class MeetingTelemetryStore: ObservableObject {
    @Published public var audioLevel: Float = 0
    @Published public var elapsedSeconds: Int = 0

    public init() {}
}

@MainActor
public final class MeetingSessionViewModel: ObservableObject {
    @Published public var isRunning: Bool = false
    @Published public var isPaused: Bool = false
    public let telemetry = MeetingTelemetryStore()

    public var elapsedSeconds: Int {
        get { telemetry.elapsedSeconds }
        set { telemetry.elapsedSeconds = newValue }
    }

    public var audioLevel: Float {
        get { telemetry.audioLevel }
        set { telemetry.audioLevel = newValue }
    }

    @Published public var availableSources: [AudioSourceOption] = [.systemAll]
    @Published public var selectedSource: AudioSourceOption = .systemAll

    @Published public var translateState: ConnectionState = .disconnected
    @Published public var summaryState: ConnectionState = .disconnected
    @Published public var refinerState: ConnectionState = .disconnected

    @Published public var enEntries: [TranscriptEntry] = []
    @Published public var viEntries: [TranscriptEntry] = []

    @Published public var summaryNotes: [SummaryNote] = []
    @Published public var stageSummaries: [StageSummary] = []
    @Published public var isUpdatingSummary: Bool = false
    @Published public var isCompressingStage: Bool = false
    @Published public var lastSummaryUpdatedAt: Date?
    @Published public var lastAutoSavedAt: Date?
    @Published public var currentAutoSaveFileURL: URL?
    @Published public var questionMessages: [QuestionChatMessage] = []
    @Published public var isGeneratingQuestion: Bool = false
    @Published public var meetingMinutesMarkdown: String = ""
    @Published public var isGeneratingMinutes: Bool = false
    @Published public var minutesStatusMessage: String = ""
    @Published public var lastMinutesModelUsed: String?
    @Published public var meetingMinutesUpdatedAt: Date?
    @Published public var meetingMinutesFileURL: URL?
    @Published public var minutesError: String?
    @Published public var minutesReadyNotice: String?
    @Published public var savedSessions: [SavedMeetingSession] = []
    @Published public var isLoadingSavedSessions: Bool = false
    @Published public var selectedMinutesSourceID: String? = nil
    @Published public var activeMinutesSourceLabel: String? = nil
    @Published public var isGoogleDriveConnected: Bool = false
    @Published public var googleDriveEmail: String = ""
    @Published public var isConnectingGoogleDrive: Bool = false
    @Published public var isSyncingGoogleDrive: Bool = false
    @Published public var googleDriveSyncNotice: String? = nil
    @Published public var googleDriveSyncError: String? = nil
    @Published public var lastGoogleDriveFolderURL: URL? = nil
    @Published public var refiningVIEntryIDs: Set<UUID> = []
    @Published public var teleprompterCursorIndex: Int = 0
    @Published public var teleprompterIsPlaying: Bool = false
    @Published public var teleprompterMode: TeleprompterMode = .autoWPM
    @Published public var teleprompterAudioLevel: Float = 0
    @Published public var teleprompterError: String? = nil
    @Published public var errorBanner: String?

    public let settings: AppSettings
    public private(set) var teleprompterScriptModel: TeleprompterScript

    private let audioCapture = SystemAudioCapture()
    private let translateClient = LiveTranslateClient()
    private let summaryClient = LiveSummaryClient()
    private let refinerClient = LiveTranslationRefinerClient()
    private let questionClient = LiveQuestionCoachClient()
    private let minutesClient = GeminiMinutesClient()
    private let googleDriveClient = GoogleDriveClient()
    private let teleprompterVoiceTracker = TeleprompterVoiceTracker()
    private var teleprompterAligner: TeleprompterAligner
    private var teleprompterWPMTask: Task<Void, Never>?
    private var teleprompterVoiceStartTask: Task<Void, Never>?
    private var teleprompterStartGeneration: UInt64 = 0
    private var minutesGenerationTask: Task<Void, Never>?
    private let autoSaveStore = MeetingAutoSaveStore()

    private var sessionStartedAt: Date?
    private var sessionEndedAt: Date?
    private var activeMinutesMetadata: MeetingMinutesMetadata?
    private var externalImportedSessions: [SavedMeetingSession] = []
    private var elapsedTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    private var lastSummaryWindowElapsed: Int = 0
    private var lastTranscriptActivityAt: Date?
    private var lastSummarizedENCount = 0
    private var lastSummarizedTailText = ""
    private var compressedSummaryNoteCount = 0
    private var hasUnsavedChanges = false
    private var lastPeriodicAutoSaveElapsed = 0

    private var pendingNoteID: UUID?
    private var pendingSummaryTargetCount: Int?
    private var pendingSummaryTargetTail: String?
    private var pendingWindowEndElapsed: Int?
    private var pendingStageRange: (index: Int, start: Int, end: Int, targetCount: Int)?

    private var activeENEntryID: UUID?
    private var refinedENEntryIDs = Set<UUID>()
    private var activeQuestionReplyID: UUID?

    private let summaryGraceMaxSeconds = 8
    private let overlapContextSeconds: TimeInterval = 10.0
    private let stageCompressionTriggerCount = 16
    private let stageCompressionBatchSize = 12

    private let lifecycleMonitors = LifecycleMonitorBag()
    private let pathMonitorQueue = DispatchQueue(label: "com.meetinglivetranslator.netmonitor")
    private var audioLifecycleTask: Task<Void, Never>?
    private var lastNetworkSatisfied: Bool = true
    private var shouldResumeAfterWake: Bool = false
    private var pendingWakeResumeTask: Task<Void, Never>?

    public init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        let parsedScript = TeleprompterScript.parse(settings.teleprompterScript)
        self.teleprompterScriptModel = parsedScript
        self.teleprompterAligner = TeleprompterAligner(script: parsedScript)
        self.teleprompterCursorIndex = parsedScript.firstSpeakableIndex(from: 0)
        setupCallbacks()
        observeSettings()
        setupSystemLifecycleMonitors()

        Task {
            await refreshSources()
            refreshSavedSessions()
            await refreshGoogleDriveConnectionState()
        }
    }

    private func setupCallbacks() {
        audioCapture.onPCMChunk = { [weak self] pcmChunk in
            self?.translateClient.sendAudioChunk(pcmChunk)
        }

        audioCapture.onRawMicPCM16k = { [weak self] pcmChunk in
            self?.teleprompterVoiceTracker.feedExternalPCM16k(pcmChunk)
        }

        teleprompterVoiceTracker.onTranscript = { [weak self] spokenText, isCumulative in
            guard let self, self.teleprompterIsPlaying, self.teleprompterMode == .voiceFollow else { return }
            let nextIdx = self.teleprompterAligner.applySpokenText(spokenText, isCumulativePartial: isCumulative)
            if nextIdx != self.teleprompterCursorIndex {
                self.teleprompterCursorIndex = nextIdx
            }
            if nextIdx >= self.teleprompterScriptModel.tokens.count {
                self.stopTeleprompter()
            }
        }

        teleprompterVoiceTracker.onAudioActivity = { [weak self] rms in
            self?.teleprompterAudioLevel = rms
        }

        teleprompterVoiceTracker.onError = { [weak self] msg in
            self?.teleprompterError = msg
        }

        teleprompterVoiceTracker.onRunningChange = { [weak self] running in
            guard let self else { return }
            guard self.teleprompterMode == .voiceFollow else { return }
            if running {
                self.teleprompterIsPlaying = true
            } else if self.teleprompterVoiceStartTask == nil && self.teleprompterIsPlaying {
                self.teleprompterIsPlaying = false
            }
        }

        audioCapture.onAudioLevel = { [weak self] level in
            Task { @MainActor in
                self?.audioLevel = level
            }
        }

        audioCapture.onError = { [weak self] message in
            Task { @MainActor in
                self?.errorBanner = message
            }
        }

        audioCapture.onUnexpectedStop = { [weak self] reason in
            Task { @MainActor in
                guard let self, self.isRunning, !self.isPaused else { return }
                self.shouldResumeAfterWake = true
                self.pauseForSystemInterruption(
                    notice: self.settings.appLanguage.format(
                        "{0} App sẽ tự kết nối lại khi màn hình/máy hoạt động lại.",
                        "{0} The app will automatically reconnect when your display or Mac wakes up.",
                        reason
                    )
                )
            }
        }

        translateClient.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.translateState = state
                if case let .error(msg) = state {
                    self?.errorBanner = "Translate API: \(msg)"
                }
            }
        }

        translateClient.onInputTranscript = { [weak self] chunk in
            Task { @MainActor in
                self?.appendChunk(chunk, to: .en)
            }
        }

        translateClient.onOutputTranslation = { [weak self] chunk in
            Task { @MainActor in
                guard let self, self.settings.enableLiveTranslation else { return }
                self.appendChunk(chunk, to: .vi)
            }
        }

        translateClient.onTurnComplete = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.finalizeActiveEntries()
                self.evaluateSummaryWindowIfNeeded(onSentenceEnd: true)
            }
        }

        summaryClient.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.summaryState = state
                if case let .error(msg) = state {
                    self?.errorBanner = "Summary API: \(msg)"
                }
            }
        }

        summaryClient.onSummaryDelta = { [weak self] partialText in
            Task { @MainActor in
                guard let self, let noteID = self.pendingNoteID,
                      let idx = self.summaryNotes.firstIndex(where: { $0.id == noteID }) else {
                    return
                }
                if self.settings.filterOffTopicChatter && SummaryBulletParser.isStreamingSkipPrefix(partialText) {
                    return
                }
                self.summaryNotes[idx].rawText = partialText
                let parsed = SummaryBulletParser.parseBullets(from: partialText)
                if !parsed.isEmpty {
                    self.summaryNotes[idx].bullets = parsed
                }
            }
        }

        summaryClient.onSummaryComplete = { [weak self] finalText in
            Task { @MainActor in
                guard let self else { return }
                let trimmedFinal = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
                let parsed = SummaryBulletParser.parseBullets(from: finalText)
                let isSkipped = (self.settings.filterOffTopicChatter && SummaryBulletParser.isSkippedInterval(finalText))
                    || (parsed.isEmpty && trimmedFinal.isEmpty)

                if let noteID = self.pendingNoteID,
                   let idx = self.summaryNotes.firstIndex(where: { $0.id == noteID }) {
                    if isSkipped {
                        self.summaryNotes.remove(at: idx)
                    } else {
                        self.summaryNotes[idx].rawText = finalText
                        self.summaryNotes[idx].bullets = parsed
                        self.summaryNotes[idx].isFinal = true
                    }
                }
                self.isUpdatingSummary = false
                if let count = self.pendingSummaryTargetCount {
                    self.lastSummarizedENCount = count
                }
                if let tail = self.pendingSummaryTargetTail {
                    self.lastSummarizedTailText = tail
                }
                if let windowEnd = self.pendingWindowEndElapsed {
                    self.lastSummaryWindowElapsed = windowEnd
                }
                self.pendingNoteID = nil
                self.pendingSummaryTargetCount = nil
                self.pendingSummaryTargetTail = nil
                self.pendingWindowEndElapsed = nil

                if isSkipped {
                    return
                }

                self.lastSummaryUpdatedAt = Date()
                self.hasUnsavedChanges = true
                self.translateClient.updateDynamicContext(self.buildLiveDynamicContext())
                self.triggerAutoSaveIfNeeded()
                self.maybeCompressStageIfNeeded()
            }
        }

        summaryClient.onSummaryError = { [weak self] msg in
            Task { @MainActor in
                guard let self else { return }
                if let noteID = self.pendingNoteID,
                   let idx = self.summaryNotes.firstIndex(where: { $0.id == noteID }),
                   self.summaryNotes[idx].bullets.isEmpty {
                    self.summaryNotes.remove(at: idx)
                }
                self.isUpdatingSummary = false
                self.pendingNoteID = nil
                self.pendingSummaryTargetCount = nil
                self.pendingSummaryTargetTail = nil
                self.pendingWindowEndElapsed = nil
                self.errorBanner = "Summary API: \(msg)"
            }
        }

        summaryClient.onStageSummaryComplete = { [weak self] finalText in
            Task { @MainActor in
                guard let self else { return }
                if let range = self.pendingStageRange {
                    let parsed = SummaryBulletParser.parseBullets(from: finalText)
                    let stage = StageSummary(
                        stageIndex: range.index,
                        elapsedStart: range.start,
                        elapsedEnd: range.end,
                        coveredNoteCount: range.targetCount - self.compressedSummaryNoteCount,
                        bullets: parsed,
                        rawText: finalText,
                        createdAt: Date()
                    )
                    self.stageSummaries.append(stage)
                    self.compressedSummaryNoteCount = range.targetCount
                    self.hasUnsavedChanges = true
                }
                self.pendingStageRange = nil
                self.isCompressingStage = false
                self.translateClient.updateDynamicContext(self.buildLiveDynamicContext())
                self.triggerAutoSaveIfNeeded()
            }
        }

        summaryClient.onStageSummaryError = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.pendingStageRange = nil
                self.isCompressingStage = false
            }
        }

        refinerClient.onStateChange = { [weak self] state in
            Task { @MainActor in
                self?.refinerState = state
            }
        }

        refinerClient.onRefinedTranslation = { [weak self] viEntryID, refinedText in
            Task { @MainActor in
                guard let self else { return }
                self.refiningVIEntryIDs.remove(viEntryID)
                guard let idx = self.viEntries.firstIndex(where: { $0.id == viEntryID }) else {
                    return
                }
                self.viEntries[idx].text = refinedText
                self.viEntries[idx].isFinal = true
                self.viEntries[idx].isRefined = true
                self.hasUnsavedChanges = true
                self.triggerAutoSaveIfNeeded()
            }
        }

        refinerClient.onRefineFailed = { [weak self] viEntryID in
            Task { @MainActor in
                self?.refiningVIEntryIDs.remove(viEntryID)
            }
        }

        questionClient.onDelta = { [weak self] partialText in
            Task { @MainActor in
                guard let self, let replyID = self.activeQuestionReplyID,
                      let idx = self.questionMessages.firstIndex(where: { $0.id == replyID }) else {
                    return
                }
                self.questionMessages[idx].text = partialText
            }
        }

        questionClient.onComplete = { [weak self] finalText in
            Task { @MainActor in
                guard let self else { return }
                if let replyID = self.activeQuestionReplyID,
                   let idx = self.questionMessages.firstIndex(where: { $0.id == replyID }) {
                    self.questionMessages[idx].text = finalText
                    self.questionMessages[idx].isStreaming = false
                }
                self.isGeneratingQuestion = false
                self.activeQuestionReplyID = nil
                self.hasUnsavedChanges = true
                self.triggerAutoSaveIfNeeded()
            }
        }

        questionClient.onError = { [weak self] msg in
            Task { @MainActor in
                guard let self else { return }
                if let replyID = self.activeQuestionReplyID,
                   let idx = self.questionMessages.firstIndex(where: { $0.id == replyID }),
                   self.questionMessages[idx].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.questionMessages.remove(at: idx)
                }
                self.isGeneratingQuestion = false
                self.activeQuestionReplyID = nil
                self.errorBanner = self.settings.appLanguage.format("Gợi ý câu hỏi: {0}", "Question Coach: {0}", msg)
            }
        }
    }

    private func observeSettings() {
        settings.$enableSilenceGate
            .dropFirst()
            .sink { [weak self] enabled in
                self?.audioCapture.updateSilenceGate(enabled)
            }
            .store(in: &cancellables)

        settings.$targetLanguageCode
            .dropFirst()
            .sink { [weak self] newLanguageCode in
                guard let self, self.isRunning, !self.isPaused else { return }
                let key = self.settings.trimmedAPIKey
                guard !key.isEmpty else { return }

                self.translateClient.disconnect()
                self.translateClient.connect(
                    apiKey: key,
                    model: self.settings.translateModel,
                    targetLanguageCode: newLanguageCode,
                    translationDomainID: self.settings.translationDomainID,
                    glossary: self.settings.glossaryContext,
                    enableTranslationOutput: self.settings.enableLiveTranslation,
                    dynamicContext: self.buildLiveDynamicContext()
                )

                self.summaryClient.disconnect()
                self.summaryClient.connect(
                    apiKey: key,
                    model: self.settings.summaryModel,
                    targetLanguageCode: newLanguageCode,
                    translationDomainID: self.settings.effectiveSummaryDomainID,
                    glossary: self.settings.glossaryContext,
                    filterOffTopicChatter: self.settings.filterOffTopicChatter
                )

                self.refinerClient.disconnect()
                if self.settings.enableLiveTranslation && self.settings.enableContextRefiner {
                    self.refinerClient.connect(
                        apiKey: key,
                        model: self.settings.summaryModel,
                        targetLanguageCode: newLanguageCode,
                        translationDomainID: self.settings.translationDomainID,
                        glossary: self.settings.glossaryContext
                    )
                }
            }
            .store(in: &cancellables)

        settings.$translationDomainID
            .dropFirst()
            .sink { [weak self] newDomainID in
                guard let self, self.isRunning, !self.isPaused else { return }
                let key = self.settings.trimmedAPIKey
                guard !key.isEmpty else { return }

                self.translateClient.disconnect()
                self.translateClient.connect(
                    apiKey: key,
                    model: self.settings.translateModel,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: newDomainID,
                    glossary: self.settings.glossaryContext,
                    enableTranslationOutput: self.settings.enableLiveTranslation,
                    dynamicContext: self.buildLiveDynamicContext()
                )

                self.summaryClient.disconnect()
                if self.settings.enableLiveTranslation {
                    self.summaryClient.connect(
                        apiKey: key,
                        model: self.settings.summaryModel,
                        targetLanguageCode: self.settings.targetLanguageCode,
                        translationDomainID: newDomainID,
                        glossary: self.settings.glossaryContext,
                        filterOffTopicChatter: self.settings.filterOffTopicChatter
                    )
                } else {
                    self.summaryClient.connect(
                        apiKey: key,
                        model: self.settings.summaryModel,
                        targetLanguageCode: self.settings.targetLanguageCode,
                        translationDomainID: TranslationDomain.defaultID,
                        glossary: self.settings.glossaryContext,
                        filterOffTopicChatter: self.settings.filterOffTopicChatter
                    )
                }

                self.refinerClient.disconnect()
                if self.settings.enableLiveTranslation && self.settings.enableContextRefiner {
                    self.refinerClient.connect(
                        apiKey: key,
                        model: self.settings.summaryModel,
                        targetLanguageCode: self.settings.targetLanguageCode,
                        translationDomainID: newDomainID,
                        glossary: self.settings.glossaryContext
                    )
                }

                self.questionClient.disconnect()
            }
            .store(in: &cancellables)

        settings.$enableLiveTranslation
            .dropFirst()
            .sink { [weak self] enabled in
                guard let self, self.isRunning, !self.isPaused else { return }
                let key = self.settings.trimmedAPIKey
                guard !key.isEmpty else { return }

                if enabled {
                    if !self.translateClient.isTranslationOutputEnabled {
                        self.translateClient.disconnect()
                        self.translateClient.connect(
                            apiKey: key,
                            model: self.settings.translateModel,
                            targetLanguageCode: self.settings.targetLanguageCode,
                            translationDomainID: self.settings.translationDomainID,
                            glossary: self.settings.glossaryContext,
                            enableTranslationOutput: true,
                            dynamicContext: self.buildLiveDynamicContext()
                        )
                    }
                    if self.settings.enableContextRefiner {
                        self.refinerClient.connect(
                            apiKey: key,
                            model: self.settings.summaryModel,
                            targetLanguageCode: self.settings.targetLanguageCode,
                            translationDomainID: self.settings.translationDomainID,
                            glossary: self.settings.glossaryContext
                        )
                    }
                } else {
                    self.refinerClient.disconnect()
                }

                self.summaryClient.disconnect()
                self.summaryClient.connect(
                    apiKey: key,
                    model: self.settings.summaryModel,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: self.settings.effectiveSummaryDomainID,
                    glossary: self.settings.glossaryContext,
                    filterOffTopicChatter: self.settings.filterOffTopicChatter
                )
            }
            .store(in: &cancellables)

        settings.$autoSaveDirectoryPath
            .dropFirst()
            .sink { [weak self] _ in
                self?.refreshSavedSessions()
            }
            .store(in: &cancellables)

        settings.$translateModel
            .dropFirst()
            .sink { [weak self] newModel in
                guard let self, self.isRunning, !self.isPaused else { return }
                let trimmed = newModel.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = self.settings.trimmedAPIKey
                guard !trimmed.isEmpty, !key.isEmpty else { return }

                self.translateClient.disconnect()
                self.translateClient.connect(
                    apiKey: key,
                    model: trimmed,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: self.settings.translationDomainID,
                    glossary: self.settings.glossaryContext,
                    enableTranslationOutput: self.settings.enableLiveTranslation
                )
            }
            .store(in: &cancellables)

        settings.$summaryModel
            .dropFirst()
            .sink { [weak self] newModel in
                guard let self, self.isRunning, !self.isPaused else { return }
                let trimmed = newModel.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = self.settings.trimmedAPIKey
                guard !trimmed.isEmpty, !key.isEmpty else { return }

                self.summaryClient.disconnect()
                self.summaryClient.connect(
                    apiKey: key,
                    model: trimmed,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: self.settings.effectiveSummaryDomainID,
                    glossary: self.settings.glossaryContext,
                    filterOffTopicChatter: self.settings.filterOffTopicChatter
                )

                self.refinerClient.disconnect()
                if self.settings.enableLiveTranslation && self.settings.enableContextRefiner {
                    self.refinerClient.connect(
                        apiKey: key,
                        model: trimmed,
                        targetLanguageCode: self.settings.targetLanguageCode,
                        translationDomainID: self.settings.translationDomainID,
                        glossary: self.settings.glossaryContext
                    )
                }

                self.questionClient.disconnect()
            }
            .store(in: &cancellables)

        settings.$filterOffTopicChatter
            .dropFirst()
            .sink { [weak self] enabled in
                guard let self, self.isRunning, !self.isPaused else { return }
                let key = self.settings.trimmedAPIKey
                guard !key.isEmpty else { return }

                self.summaryClient.disconnect()
                self.summaryClient.connect(
                    apiKey: key,
                    model: self.settings.summaryModel,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: self.settings.effectiveSummaryDomainID,
                    glossary: self.settings.glossaryContext,
                    filterOffTopicChatter: enabled
                )
            }
            .store(in: &cancellables)
    }

    public func refreshSources() async {
        do {
            let sources = try await audioCapture.fetchAvailableSources()
            availableSources = sources
            if !sources.contains(selectedSource) {
                selectedSource = .systemAll
            }
        } catch {
            availableSources = [.systemAll]
            selectedSource = .systemAll
        }
    }

    public func toggleStartStop() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    public func start(isAutoResume: Bool = false) {
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = settings.appLanguage.text(
                "Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi bắt đầu.",
                "Please enter your Gemini API Key in Settings before starting."
            )
            return
        }

        pendingWakeResumeTask?.cancel()
        pendingWakeResumeTask = nil
        shouldResumeAfterWake = false
        resetInFlightOperationState()
        resetAllClientTransports()

        errorBanner = nil
        isPaused = false
        isRunning = true
        sessionStartedAt = sessionStartedAt ?? Date()
        sessionEndedAt = nil
        if !hasSessionContent {
            elapsedSeconds = 0
            lastSummaryWindowElapsed = 0
        }

        translateClient.connect(
            apiKey: key,
            model: settings.translateModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.translationDomainID,
            glossary: settings.glossaryContext,
            enableTranslationOutput: settings.enableLiveTranslation,
            dynamicContext: buildLiveDynamicContext()
        )

        summaryClient.connect(
            apiKey: key,
            model: settings.summaryModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.effectiveSummaryDomainID,
            glossary: settings.glossaryContext,
            filterOffTopicChatter: settings.filterOffTopicChatter
        )

        if settings.enableLiveTranslation && settings.enableContextRefiner {
            refinerClient.connect(
                apiKey: key,
                model: settings.summaryModel,
                targetLanguageCode: settings.targetLanguageCode,
                translationDomainID: settings.translationDomainID,
                glossary: settings.glossaryContext
            )
        }

        startTimers()

        let previousTask = audioLifecycleTask
        let captureSource = selectedSource
        let silenceGate = settings.enableSilenceGate

        audioLifecycleTask = Task { @MainActor [weak self] in
            await previousTask?.value
            guard let self, self.isRunning else { return }
            do {
                try await self.audioCapture.start(
                    source: captureSource,
                    captureMicrophone: false,
                    enableSilenceGate: silenceGate
                )
                await self.attachMicrophoneIfEnabled()
            } catch {
                guard self.isRunning else { return }
                if isAutoResume {
                    self.errorBanner = self.settings.appLanguage.format(
                        "Không thể tự thu âm lại sau sleep: {0}. Hãy bấm Bắt đầu lại.",
                        "Unable to auto-resume audio after sleep: {0}. Please press Start again.",
                        error.localizedDescription
                    )
                } else {
                    self.errorBanner = self.settings.appLanguage.format(
                        "Không thể thu âm hệ thống: {0}. Hãy cấp quyền Screen & System Audio Recording trong System Settings > Privacy & Security.",
                        "Unable to capture system audio: {0}. Please grant Screen & System Audio Recording permission in System Settings > Privacy & Security.",
                        error.localizedDescription
                    )
                }
                self.stop()
            }
        }
    }

    public func stop() {
        shouldResumeAfterWake = false
        pendingWakeResumeTask?.cancel()
        pendingWakeResumeTask = nil

        isPaused = false
        isRunning = false
        audioLevel = 0
        sessionEndedAt = Date()
        stopTimers()
        finalizeActiveEntries()
        resetInFlightOperationState()
        triggerAutoSaveIfNeeded(force: true)

        translateClient.disconnect()
        summaryClient.disconnect()
        refinerClient.disconnect()
        questionClient.disconnect()
        syncTeleprompterExternalMicMode()

        let previousTask = audioLifecycleTask
        audioLifecycleTask = Task { @MainActor [weak self] in
            await previousTask?.value
            await self?.audioCapture.stop()
        }
    }

    public func togglePauseResume() {
        guard isRunning else { return }
        if isPaused {
            resume()
        } else {
            pause()
        }
    }

    public func pause() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        audioLevel = 0
        stopTimers()
        finalizeActiveEntries()
        triggerAutoSaveIfNeeded(force: true)

        translateClient.disconnect()
        refinerClient.disconnect()
        if !isUpdatingSummary && !isCompressingStage {
            summaryClient.disconnect()
        }
        syncTeleprompterExternalMicMode()

        let previousTask = audioLifecycleTask
        audioLifecycleTask = Task { @MainActor [weak self] in
            await previousTask?.value
            await self?.audioCapture.stop()
        }
    }

    public func resume() {
        guard isRunning, isPaused else { return }
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = settings.appLanguage.text(
                "Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi tiếp tục.",
                "Please enter your Gemini API Key in Settings before resuming."
            )
            return
        }

        isPaused = false
        errorBanner = nil

        translateClient.connect(
            apiKey: key,
            model: settings.translateModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.translationDomainID,
            glossary: settings.glossaryContext,
            enableTranslationOutput: settings.enableLiveTranslation,
            dynamicContext: buildLiveDynamicContext()
        )

        summaryClient.connect(
            apiKey: key,
            model: settings.summaryModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.effectiveSummaryDomainID,
            glossary: settings.glossaryContext,
            filterOffTopicChatter: settings.filterOffTopicChatter
        )

        if settings.enableLiveTranslation && settings.enableContextRefiner {
            refinerClient.connect(
                apiKey: key,
                model: settings.summaryModel,
                targetLanguageCode: settings.targetLanguageCode,
                translationDomainID: settings.translationDomainID,
                glossary: settings.glossaryContext
            )
        }

        startTimers()

        let previousTask = audioLifecycleTask
        let captureSource = selectedSource
        let silenceGate = settings.enableSilenceGate

        audioLifecycleTask = Task { @MainActor [weak self] in
            await previousTask?.value
            guard let self, self.isRunning, !self.isPaused else { return }
            do {
                try await self.audioCapture.start(
                    source: captureSource,
                    captureMicrophone: false,
                    enableSilenceGate: silenceGate
                )
                await self.attachMicrophoneIfEnabled()
            } catch {
                guard self.isRunning, !self.isPaused else { return }
                self.isPaused = true
                self.audioLevel = 0
                self.stopTimers()
                self.translateClient.disconnect()
                self.refinerClient.disconnect()
                if !self.isUpdatingSummary && !self.isCompressingStage {
                    self.summaryClient.disconnect()
                }
                self.errorBanner = self.settings.appLanguage.format(
                    "Không thể thu âm hệ thống: {0}. Hãy cấp quyền Screen & System Audio Recording trong System Settings > Privacy & Security.",
                    "Unable to capture system audio: {0}. Please grant Screen & System Audio Recording permission in System Settings > Privacy & Security.",
                    error.localizedDescription
                )
            }
        }
    }

    public func toggleMicrophone() {
        let next = !settings.captureMicrophone
        settings.captureMicrophone = next

        if !next {
            if isRunning && !isPaused {
                try? audioCapture.setMicrophoneEnabled(false)
            }
            syncTeleprompterExternalMicMode()
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.audioLifecycleTask?.value
            await self.attachMicrophoneIfEnabled()
            self.syncTeleprompterExternalMicMode()
        }
    }

    @MainActor
    private func attachMicrophoneIfEnabled() async {
        guard settings.captureMicrophone else { return }
        let lang = settings.appLanguage
        let granted = await SystemAudioCapture.requestMicrophonePermissionIfNeeded()
        guard granted else {
            settings.captureMicrophone = false
            syncTeleprompterExternalMicMode()
            errorBanner = lang.text(
                "Chưa có quyền Microphone. Hãy bật quyền trong System Settings > Privacy & Security > Microphone.",
                "Microphone permission denied. Enable it in System Settings > Privacy & Security > Microphone."
            )
            return
        }

        guard isRunning, !isPaused, settings.captureMicrophone else { return }
        do {
            try audioCapture.setMicrophoneEnabled(true)
            syncTeleprompterExternalMicMode()
        } catch {
            settings.captureMicrophone = false
            syncTeleprompterExternalMicMode()
            errorBanner = lang.format(
                "Không thể bật Microphone: {0}",
                "Unable to enable Microphone: {0}",
                error.localizedDescription
            )
        }
    }

    public func handleSystemWillSleep() {
        pendingWakeResumeTask?.cancel()
        pendingWakeResumeTask = nil
        if isRunning && !isPaused {
            shouldResumeAfterWake = true
            pauseForSystemInterruption(notice: nil)
        } else {
            resetAllClientTransports()
        }
    }

    public func handleSystemDidWake() {
        resetAllClientTransports()
        guard shouldResumeAfterWake, !isRunning else { return }

        pendingWakeResumeTask?.cancel()
        pendingWakeResumeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let self, !Task.isCancelled, self.shouldResumeAfterWake, !self.isRunning else {
                return
            }
            await self.refreshSources()
            guard self.shouldResumeAfterWake, !self.isRunning else { return }
            self.start(isAutoResume: true)
        }
    }

    private func pauseForSystemInterruption(notice: String?) {
        isPaused = false
        isRunning = false
        audioLevel = 0
        stopTimers()
        finalizeActiveEntries()
        resetInFlightOperationState()
        triggerAutoSaveIfNeeded(force: true)

        translateClient.disconnect()
        summaryClient.disconnect()
        refinerClient.disconnect()
        questionClient.disconnect()
        resetAllClientTransports()

        if let notice {
            errorBanner = notice
        }

        let previousTask = audioLifecycleTask
        audioLifecycleTask = Task { @MainActor [weak self] in
            await previousTask?.value
            await self?.audioCapture.stop()
        }
    }

    private func recoverNetworkConnections() {
        guard isRunning else { return }
        translateClient.reconnectNowIfNeeded()
        refinerClient.reconnectNowIfNeeded()
        summaryClient.resetTransport()
    }

    private func resetAllClientTransports() {
        translateClient.resetTransport()
        summaryClient.resetTransport()
        refinerClient.resetTransport()
        questionClient.resetTransport()
    }

    private func resetInFlightOperationState() {
        if let noteID = pendingNoteID,
           let idx = summaryNotes.firstIndex(where: { $0.id == noteID }),
           summaryNotes[idx].bullets.isEmpty {
            summaryNotes.remove(at: idx)
        }
        pendingNoteID = nil
        pendingSummaryTargetCount = nil
        pendingSummaryTargetTail = nil
        pendingWindowEndElapsed = nil
        pendingStageRange = nil
        isUpdatingSummary = false
        isCompressingStage = false

        if let replyID = activeQuestionReplyID,
           let idx = questionMessages.firstIndex(where: { $0.id == replyID }),
           questionMessages[idx].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            questionMessages.remove(at: idx)
        }
        activeQuestionReplyID = nil
        isGeneratingQuestion = false
    }

    private func setupSystemLifecycleMonitors() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let sleepObserver = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemWillSleep()
            }
        }
        let wakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemDidWake()
            }
        }
        let screenWakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemDidWake()
            }
        }
        lifecycleMonitors.workspaceObservers = [sleepObserver, wakeObserver, screenWakeObserver]

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = (path.status == .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let becameSatisfied = isSatisfied && !self.lastNetworkSatisfied
                self.lastNetworkSatisfied = isSatisfied
                guard becameSatisfied else { return }
                if self.isRunning && !self.isPaused {
                    self.recoverNetworkConnections()
                } else if self.shouldResumeAfterWake && self.pendingWakeResumeTask == nil {
                    self.handleSystemDidWake()
                }
            }
        }
        lifecycleMonitors.pathMonitor = monitor
        monitor.start(queue: pathMonitorQueue)
    }

    public func clearSession() {
        shouldResumeAfterWake = false
        pendingWakeResumeTask?.cancel()
        pendingWakeResumeTask = nil
        enEntries.removeAll()
        viEntries.removeAll()
        summaryNotes.removeAll()
        stageSummaries.removeAll()
        questionMessages.removeAll()
        lastSummaryUpdatedAt = nil
        lastAutoSavedAt = nil
        currentAutoSaveFileURL = nil
        lastSummaryWindowElapsed = 0
        lastTranscriptActivityAt = nil
        pendingNoteID = nil
        pendingSummaryTargetCount = nil
        pendingSummaryTargetTail = nil
        pendingWindowEndElapsed = nil
        pendingStageRange = nil
        isUpdatingSummary = false
        isCompressingStage = false
        activeENEntryID = nil
        activeQuestionReplyID = nil
        isGeneratingQuestion = false
        meetingMinutesMarkdown = ""
        isGeneratingMinutes = false
        minutesStatusMessage = ""
        lastMinutesModelUsed = nil
        meetingMinutesUpdatedAt = nil
        meetingMinutesFileURL = nil
        minutesError = nil
        minutesReadyNotice = nil
        selectedMinutesSourceID = nil
        activeMinutesSourceLabel = nil
        minutesGenerationTask?.cancel()
        minutesGenerationTask = nil
        sessionEndedAt = nil
        activeMinutesMetadata = nil
        refinedENEntryIDs.removeAll()
        refiningVIEntryIDs.removeAll()
        lastSummarizedENCount = 0
        lastSummarizedTailText = ""
        compressedSummaryNoteCount = 0
        hasUnsavedChanges = false
        lastPeriodicAutoSaveElapsed = 0
        elapsedSeconds = 0
        isPaused = false
        sessionStartedAt = isRunning ? Date() : nil
        errorBanner = nil
        minutesClient.cancel()
        autoSaveStore.resetSession()
    }

    public func triggerSummaryNow(manual: Bool = false) {
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = settings.appLanguage.text("Thiếu Gemini API Key.", "Missing Gemini API Key.")
            return
        }
        guard !isUpdatingSummary && !isCompressingStage else { return }

        guard let payload = buildWindowPayload(allowAllIfEmptyNotes: manual && summaryNotes.isEmpty) else {
            return
        }

        let topicAnchorBullets: [String]
        if settings.filterOffTopicChatter {
            let recentFinalized = summaryNotes.filter { $0.isFinal }.suffix(3).flatMap { $0.bullets }
            topicAnchorBullets = recentFinalized.isEmpty
                ? Array((stageSummaries.last?.bullets ?? []).suffix(5))
                : Array(recentFinalized.suffix(5))
        } else {
            topicAnchorBullets = []
        }

        let windowEnd = max(lastSummaryWindowElapsed + 1, elapsedSeconds)
        let note = SummaryNote(
            elapsedStart: lastSummaryWindowElapsed,
            elapsedEnd: windowEnd,
            createdAt: Date(),
            bullets: [],
            rawText: "",
            isFinal: false
        )
        summaryNotes.append(note)

        pendingNoteID = note.id
        pendingSummaryTargetCount = payload.targetCount
        pendingSummaryTargetTail = payload.targetTail
        pendingWindowEndElapsed = windowEnd
        isUpdatingSummary = true

        summaryClient.requestIntervalSummary(
            apiKey: key,
            model: settings.summaryModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.effectiveSummaryDomainID,
            timeRangeLabel: note.timeRangeLabel,
            previousContextLines: payload.previousContextLines,
            windowLines: payload.windowLines,
            glossary: settings.glossaryContext,
            recentWorkBullets: topicAnchorBullets,
            filterOffTopicChatter: settings.filterOffTopicChatter
        )
    }

    public func deleteSummaryNote(id: UUID) {
        guard let idx = summaryNotes.firstIndex(where: { $0.id == id }) else { return }
        if pendingNoteID == id {
            pendingNoteID = nil
            pendingSummaryTargetCount = nil
            pendingSummaryTargetTail = nil
            pendingWindowEndElapsed = nil
            isUpdatingSummary = false
        }

        let finalizedBefore = summaryNotes[0..<idx].filter { $0.isFinal }.count
        let wasFinal = summaryNotes[idx].isFinal
        summaryNotes.remove(at: idx)

        if wasFinal && finalizedBefore < compressedSummaryNoteCount {
            compressedSummaryNoteCount = max(0, compressedSummaryNoteCount - 1)
        }
        compressedSummaryNoteCount = min(compressedSummaryNoteCount, summaryNotes.filter { $0.isFinal }.count)

        if var range = pendingStageRange, idx < range.targetCount {
            range.targetCount = max(compressedSummaryNoteCount, range.targetCount - 1)
            pendingStageRange = range
        }

        hasUnsavedChanges = true
        triggerAutoSaveIfNeeded(force: true)
    }

    public func sendQuestionIdea(_ rawText: String) {
        let userIdea = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userIdea.isEmpty, !isGeneratingQuestion else { return }

        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = settings.appLanguage.text(
                "Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi dùng Gợi ý câu hỏi.",
                "Please enter your Gemini API Key in Settings before using Question Coach."
            )
            return
        }

        let userMsg = QuestionChatMessage(role: .user, text: userIdea, timestamp: Date(), isStreaming: false)
        let replyMsg = QuestionChatMessage(role: .assistant, text: "", timestamp: Date(), isStreaming: true)
        questionMessages.append(userMsg)
        questionMessages.append(replyMsg)

        activeQuestionReplyID = replyMsg.id
        isGeneratingQuestion = true

        let stageContext = stageSummaries.suffix(24).map { stage -> String in
            let bullets = stage.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: stage.rawText) : stage.bullets
            return "[Chặng \(stage.stageIndex) · \(stage.timeRangeLabel)] " + bullets.joined(separator: "; ")
        }
        let recentNotes = summaryNotes.dropFirst(min(compressedSummaryNoteCount, summaryNotes.count)).suffix(16)
        let summaryContext = recentNotes.map { note -> String in
            let bullets = note.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: note.rawText) : note.bullets
            return "[\(note.timeRangeLabel)] " + bullets.joined(separator: "; ")
        }
        let recentOriginal = enEntries.suffix(6).map { $0.text }

        questionClient.generateQuestion(
            apiKey: key,
            model: settings.summaryModel,
            userIdea: userIdea,
            translationDomainID: settings.translationDomainID,
            stageSummariesText: stageContext,
            summaryNotesText: summaryContext,
            recentOriginalLines: recentOriginal,
            glossary: settings.glossaryContext
        )
    }

    public func clearQuestionChat() {
        questionMessages.removeAll()
        activeQuestionReplyID = nil
        isGeneratingQuestion = false
    }

    public var canGenerateMinutes: Bool {
        !summaryNotes.isEmpty || !stageSummaries.isEmpty || !enEntries.isEmpty
    }

    public var selectedSavedSession: SavedMeetingSession? {
        guard let selectedMinutesSourceID else { return nil }
        return savedSessions.first { $0.id == selectedMinutesSourceID }
    }

    public var canGenerateMinutesForCurrentSelection: Bool {
        if selectedMinutesSourceID == nil {
            return canGenerateMinutes
        }
        return selectedSavedSession != nil
    }

    public func refreshSavedSessions(autoSelectIfCurrentEmpty: Bool = false) {
        let dir = settings.autoSaveDirectoryPath
        let imported = externalImportedSessions
        isLoadingSavedSessions = true

        Task { @MainActor [weak self] in
            let scanned = await Task.detached(priority: .utility) {
                var combined = MeetingHistoryStore.listSessions(in: dir)
                var seenIDs = Set(combined.map(\.id))
                for ext in imported where !seenIDs.contains(ext.id) {
                    if let refreshedExt = MeetingHistoryStore.inspectSession(at: ext.fileURL) {
                        combined.append(refreshedExt)
                        seenIDs.insert(refreshedExt.id)
                    }
                }
                return combined.sorted { lhs, rhs in
                    if lhs.startedAt != rhs.startedAt {
                        return lhs.startedAt > rhs.startedAt
                    }
                    return lhs.modifiedAt > rhs.modifiedAt
                }
            }.value

            guard let self else { return }
            self.savedSessions = scanned
            self.isLoadingSavedSessions = false

            if let selectedID = self.selectedMinutesSourceID,
               !scanned.contains(where: { $0.id == selectedID }) {
                self.selectedMinutesSourceID = nil
            }

            if autoSelectIfCurrentEmpty && !self.canGenerateMinutes && self.selectedMinutesSourceID == nil,
               let newest = scanned.first {
                self.selectMinutesSource(id: newest.id)
            }
        }
    }

    public func selectMinutesSource(id: String?) {
        selectedMinutesSourceID = id
        minutesError = nil
        googleDriveSyncError = nil
        googleDriveSyncNotice = nil
        lastGoogleDriveFolderURL = nil
        guard !isGeneratingMinutes else { return }

        guard let id else {
            activeMinutesSourceLabel = canGenerateMinutes ? settings.appLanguage.text("Phiên hiện tại", "Current Session") : nil
            if let fileURL = meetingMinutesFileURL {
                let currentStem = currentAutoSaveFileURL?.lastPathComponent.replacingOccurrences(of: "meeting-", with: "bien-ban-")
                if currentStem == nil || fileURL.lastPathComponent != currentStem {
                    meetingMinutesMarkdown = ""
                    meetingMinutesFileURL = nil
                    meetingMinutesUpdatedAt = nil
                    lastMinutesModelUsed = nil
                }
            }
            return
        }

        guard let session = savedSessions.first(where: { $0.id == id }) else {
            return
        }
        activeMinutesSourceLabel = settings.appLanguage.format(
            "Lịch sử · {0}",
            "History · {0}",
            session.formattedDateLabel
        )

        if let existingURL = session.existingMinutesURL,
           let content = try? String(contentsOf: existingURL, encoding: .utf8),
           !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let attrs = try? FileManager.default.attributesOfItem(atPath: existingURL.path)
            meetingMinutesMarkdown = content
            meetingMinutesFileURL = existingURL
            meetingMinutesUpdatedAt = (attrs?[.modificationDate] as? Date) ?? session.modifiedAt
            lastMinutesModelUsed = nil
        } else {
            meetingMinutesMarkdown = ""
            meetingMinutesFileURL = nil
            meetingMinutesUpdatedAt = nil
            lastMinutesModelUsed = nil
        }
    }

    public func importExternalHistorySession(url: URL) {
        guard let session = MeetingHistoryStore.inspectSession(at: url) else {
            minutesError = settings.appLanguage.format(
                "Không thể đọc file lịch sử: {0}",
                "Unable to read history file: {0}",
                url.lastPathComponent
            )
            return
        }
        externalImportedSessions.removeAll { $0.id == session.id }
        externalImportedSessions.insert(session, at: 0)
        savedSessions.removeAll { $0.id == session.id }
        savedSessions.insert(session, at: 0)
        selectMinutesSource(id: session.id)
    }

    public func generateMeetingMinutes(customTitle: String = "", attendeesHint: String = "") {
        guard !isGeneratingMinutes else { return }

        let lang = settings.appLanguage
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            minutesError = lang.text(
                "Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi tạo biên bản.",
                "Please enter your Gemini API Key in Settings before generating minutes."
            )
            return
        }

        let targetSavedSession = selectedSavedSession
        if targetSavedSession == nil && !canGenerateMinutes {
            minutesError = lang.text(
                "Chưa có dữ liệu tóm tắt hoặc transcript để tạo biên bản. Hãy chọn một phiên từ lịch sử.",
                "No summary or transcript data available yet. Please select a session from history."
            )
            return
        }

        MinutesNotificationService.requestAuthorizationIfNeeded()

        isGeneratingMinutes = true
        minutesError = nil
        minutesReadyNotice = nil
        meetingMinutesFileURL = nil
        lastMinutesModelUsed = nil

        let cleanTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAttendees = attendeesHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let autoSaveDir = settings.autoSaveDirectoryPath
        let shouldAutoSave = settings.enableAutoSave
        let targetLang = settings.targetLanguageCode
        let configuredDomainID = settings.translationDomainID
        let filterOffTopic = settings.filterOffTopicChatter
        let modelID = settings.minutesModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? GeminiMinutesClient.defaultPrimaryModel
            : settings.minutesModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let glossary = settings.glossaryContext

        if let savedSession = targetSavedSession {
            activeMinutesSourceLabel = lang.format(
                "Lịch sử · {0}",
                "History · {0}",
                savedSession.formattedDateLabel
            )
            minutesStatusMessage = lang.format(
                "Đang đọc lịch sử {0}...",
                "Reading history {0}...",
                savedSession.fileName
            )

            minutesGenerationTask?.cancel()
            minutesGenerationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let parsed = try await Task.detached(priority: .userInitiated) {
                        try MeetingHistoryStore.parseSession(at: savedSession.fileURL)
                    }.value
                    guard !Task.isCancelled else { return }

                    guard parsed.hasUsableContent else {
                        self.isGeneratingMinutes = false
                        self.minutesStatusMessage = ""
                        self.minutesError = self.settings.appLanguage.text(
                            "File lịch sử không có nội dung tóm tắt hoặc transcript để tạo biên bản.",
                            "History file contains no usable summary or transcript content."
                        )
                        return
                    }

                    let resolvedDomainID = TranslationDomain.resolve(id: configuredDomainID).isDefault
                        ? parsed.translationDomainID
                        : configuredDomainID

                    let metadata = MeetingMinutesMetadata(
                        title: cleanTitle,
                        startedAt: parsed.startedAt,
                        endedAt: parsed.endedAt,
                        durationSeconds: parsed.durationSeconds,
                        sourceName: "History (\(savedSession.fileName))",
                        targetLanguageCode: targetLang,
                        translationDomainID: resolvedDomainID,
                        attendeesHint: cleanAttendees
                    )
                    self.activeMinutesMetadata = metadata

                    let stageContext = Array(parsed.stageSummariesText.suffix(24))
                    let summaryContext: [String] = stageContext.isEmpty
                        ? Array(parsed.summaryNotesText.suffix(60))
                        : Array(parsed.summaryNotesText.suffix(24))
                    let fallbackTranscript: [String] = (stageContext.isEmpty && summaryContext.isEmpty)
                        ? Array(parsed.fallbackTranscriptLines.suffix(60))
                        : []
                    let questionTopics = Array(parsed.questionTopics.suffix(8))

                    self.minutesStatusMessage = self.settings.appLanguage.format(
                        "Đang tạo biên bản từ lịch sử bằng {0}...",
                        "Generating minutes from history with {0}...",
                        GeminiMinutesClient.displayName(for: modelID)
                    )

                    let result = try await self.minutesClient.generateMinutes(
                        apiKey: key,
                        model: modelID,
                        fallbackModels: GeminiMinutesClient.defaultFallbackModels,
                        targetLanguageCode: targetLang,
                        translationDomainID: resolvedDomainID,
                        stageSummariesText: stageContext,
                        recentSummaryNotesText: summaryContext,
                        fallbackTranscriptLines: fallbackTranscript,
                        questionHistoryText: questionTopics,
                        metadata: metadata,
                        glossary: glossary,
                        filterOffTopicChatter: filterOffTopic,
                        onStatusUpdate: { [weak self] statusText in
                            Task { @MainActor [weak self] in
                                self?.minutesStatusMessage = statusText
                            }
                        }
                    )
                    guard !Task.isCancelled else { return }

                    let assembled = MeetingMinutesFormatter.assemble(
                        metadata: metadata,
                        aiBody: result.text
                    )
                    let usedDisplayName = GeminiMinutesClient.displayName(for: result.usedModel)
                    let currentUILang = self.settings.appLanguage
                    self.meetingMinutesMarkdown = assembled
                    self.lastMinutesModelUsed = result.usedModel
                    self.minutesStatusMessage = ""
                    self.isGeneratingMinutes = false
                    self.meetingMinutesUpdatedAt = Date()
                    self.minutesError = nil
                    self.minutesReadyNotice = currentUILang.format(
                        "Biên bản từ lịch sử ({0}) đã tạo xong bằng {1}.",
                        "Minutes from history ({0}) ready via {1}.",
                        savedSession.formattedDateLabel,
                        usedDisplayName
                    )

                    let destinationURL = MeetingHistoryStore.pairedMinutesURL(
                        for: savedSession.fileURL,
                        fallbackStartedAt: parsed.startedAt,
                        directoryPath: autoSaveDir
                    )
                    if !assembled.isEmpty {
                        self.autoSaveStore.saveMinutesAsync(
                            markdown: assembled,
                            to: destinationURL
                        ) { [weak self] saveResult in
                            if case let .success(fileURL) = saveResult {
                                Task { @MainActor [weak self] in
                                    self?.meetingMinutesFileURL = fileURL
                                    self?.refreshSavedSessions()
                                }
                            }
                        }
                    }

                    let notifBody = cleanTitle.isEmpty
                        ? currentUILang.format(
                            "Đã tạo lại biên bản từ lịch sử {0} bằng {1}.",
                            "Regenerated minutes from history {0} via {1}.",
                            savedSession.formattedDateLabel,
                            usedDisplayName
                        )
                        : currentUILang.format(
                            "Biên bản \"{0}\" (từ lịch sử) đã tạo xong bằng {1}.",
                            "Minutes \"{0}\" (from history) ready via {1}.",
                            cleanTitle,
                            usedDisplayName
                        )
                    MinutesNotificationService.notifyMinutesReady(
                        title: currentUILang.text("Biên bản cuộc họp đã sẵn sàng", "Meeting Minutes Ready"),
                        body: notifBody
                    )
                    NSSound(named: "Glass")?.play()

                    if self.settings.enableGoogleDriveSync && self.isGoogleDriveConnected && !assembled.isEmpty {
                        await self.performSyncActiveMinutesToDrive(
                            minutesMarkdown: assembled,
                            customTitle: cleanTitle,
                            startedAt: metadata.startedAt ?? parsed.startedAt,
                            targetLanguageCode: metadata.targetLanguageCode,
                            historyFileURL: savedSession.fileURL
                        )
                    }
                } catch is CancellationError {
                    self.isGeneratingMinutes = false
                    self.minutesStatusMessage = ""
                } catch {
                    guard !Task.isCancelled else { return }
                    self.isGeneratingMinutes = false
                    self.minutesStatusMessage = ""
                    self.minutesError = error.localizedDescription
                }
            }
            return
        }

        let metadata = MeetingMinutesMetadata(
            title: cleanTitle,
            startedAt: sessionStartedAt,
            endedAt: sessionEndedAt ?? Date(),
            durationSeconds: elapsedSeconds,
            sourceName: selectedSource.displayName,
            targetLanguageCode: targetLang,
            translationDomainID: configuredDomainID,
            attendeesHint: cleanAttendees
        )

        let stageContext = stageSummaries.suffix(24).map { stage -> String in
            let bullets = stage.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: stage.rawText) : stage.bullets
            return "[Chặng \(stage.stageIndex) · \(stage.timeRangeLabel)] " + bullets.joined(separator: "; ")
        }

        let sourceNotes: ArraySlice<SummaryNote>
        if stageSummaries.isEmpty {
            sourceNotes = summaryNotes.suffix(60)
        } else {
            sourceNotes = summaryNotes.dropFirst(min(compressedSummaryNoteCount, summaryNotes.count)).suffix(24)
        }
        let summaryContext = sourceNotes.map { note -> String in
            let bullets = note.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: note.rawText) : note.bullets
            return "[\(note.timeRangeLabel)] " + bullets.joined(separator: "; ")
        }

        let fallbackTranscript: [String] = (stageContext.isEmpty && summaryContext.isEmpty)
            ? enEntries.suffix(60).map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            : []

        let questionTopics = questionMessages
            .filter { $0.role == .user }
            .suffix(8)
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        activeMinutesMetadata = metadata
        activeMinutesSourceLabel = lang.text("Phiên hiện tại", "Current Session")

        let captureStartedAt = sessionStartedAt ?? Date()
        minutesStatusMessage = lang.format(
            "Đang tạo biên bản bằng {0}...",
            "Generating minutes with {0}...",
            GeminiMinutesClient.displayName(for: modelID)
        )

        minutesGenerationTask?.cancel()
        minutesGenerationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.minutesClient.generateMinutes(
                    apiKey: key,
                    model: modelID,
                    fallbackModels: GeminiMinutesClient.defaultFallbackModels,
                    targetLanguageCode: targetLang,
                    translationDomainID: configuredDomainID,
                    stageSummariesText: stageContext,
                    recentSummaryNotesText: summaryContext,
                    fallbackTranscriptLines: fallbackTranscript,
                    questionHistoryText: questionTopics,
                    metadata: metadata,
                    glossary: glossary,
                    filterOffTopicChatter: filterOffTopic,
                    onStatusUpdate: { [weak self] statusText in
                        Task { @MainActor [weak self] in
                            self?.minutesStatusMessage = statusText
                        }
                    }
                )
                guard !Task.isCancelled else { return }

                let assembled = MeetingMinutesFormatter.assemble(
                    metadata: metadata,
                    aiBody: result.text
                )
                let usedDisplayName = GeminiMinutesClient.displayName(for: result.usedModel)
                let currentUILang = self.settings.appLanguage
                self.meetingMinutesMarkdown = assembled
                self.lastMinutesModelUsed = result.usedModel
                self.minutesStatusMessage = ""
                self.isGeneratingMinutes = false
                self.meetingMinutesUpdatedAt = Date()
                self.minutesError = nil
                self.minutesReadyNotice = currentUILang.format(
                    "Biên bản cuộc họp đã tạo xong bằng {0}.",
                    "Meeting minutes ready via {0}.",
                    usedDisplayName
                )

                if shouldAutoSave && !assembled.isEmpty {
                    self.autoSaveStore.saveMinutesAsync(
                        markdown: assembled,
                        sessionStartedAt: captureStartedAt,
                        directoryPath: autoSaveDir
                    ) { [weak self] saveResult in
                        if case let .success(fileURL) = saveResult {
                            Task { @MainActor [weak self] in
                                self?.meetingMinutesFileURL = fileURL
                                self?.refreshSavedSessions()
                            }
                        }
                    }
                }

                let notifBody = cleanTitle.isEmpty
                    ? currentUILang.format(
                        "Đã tổng hợp xong bằng {0} (hỗ trợ xuất Word, PDF, Markdown).",
                        "Synthesized via {0} (Word, PDF, Markdown export ready).",
                        usedDisplayName
                    )
                    : currentUILang.format(
                        "Biên bản \"{0}\" đã tạo xong bằng {1}.",
                        "Minutes \"{0}\" ready via {1}.",
                        cleanTitle,
                        usedDisplayName
                    )
                MinutesNotificationService.notifyMinutesReady(
                    title: currentUILang.text("Biên bản cuộc họp đã sẵn sàng", "Meeting Minutes Ready"),
                    body: notifBody
                )
                NSSound(named: "Glass")?.play()

                if self.settings.enableGoogleDriveSync && self.isGoogleDriveConnected && !assembled.isEmpty {
                    await self.performSyncActiveMinutesToDrive(
                        minutesMarkdown: assembled,
                        customTitle: cleanTitle,
                        startedAt: metadata.startedAt ?? captureStartedAt,
                        targetLanguageCode: metadata.targetLanguageCode,
                        historyFileURL: nil
                    )
                }
            } catch is CancellationError {
                self.isGeneratingMinutes = false
                self.minutesStatusMessage = ""
            } catch {
                guard !Task.isCancelled else { return }
                self.isGeneratingMinutes = false
                self.minutesStatusMessage = ""
                self.minutesError = error.localizedDescription
            }
        }
    }

    public func exportMarkdown() -> String {
        MeetingExportFormatter.markdown(
            en: enEntries,
            vi: viEntries,
            summaryNotes: summaryNotes,
            startedAt: sessionStartedAt,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.translationDomainID,
            stageSummaries: stageSummaries,
            questionMessages: questionMessages
        )
    }

    // MARK: - Google Drive OAuth & Single-Meeting Sync

    public func refreshGoogleDriveConnectionState() async {
        let tokens = await googleDriveClient.currentTokens()
        isGoogleDriveConnected = (tokens != nil)
        googleDriveEmail = tokens?.connectedEmail ?? ""
    }

    public func connectGoogleDrive() {
        guard !isConnectingGoogleDrive else { return }
        let lang = settings.appLanguage
        let resolved = GoogleDriveOAuthConfig.resolve(
            customClientID: settings.googleDriveClientID,
            customClientSecret: settings.googleDriveClientSecret,
            customUseFullScope: settings.googleDriveUseFullScope
        )
        let clientID = resolved.clientID
        let clientSecret = resolved.clientSecret
        let useFullScope = resolved.useFullScope

        guard !clientID.isEmpty else {
            googleDriveSyncError = lang.text(
                "Vui lòng nhập Google OAuth Client ID trước khi kết nối.",
                "Please enter your Google OAuth Client ID before connecting."
            )
            return
        }

        isConnectingGoogleDrive = true
        googleDriveSyncError = nil
        googleDriveSyncNotice = lang.text(
            "Đang mở trình duyệt để xác thực Google Drive...",
            "Opening browser to authorize Google Drive..."
        )

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isConnectingGoogleDrive = false }
            do {
                let tokens = try await self.googleDriveClient.signIn(
                    clientID: clientID,
                    clientSecret: clientSecret,
                    useFullScope: useFullScope,
                    openURL: { url in
                        NSWorkspace.shared.open(url)
                    }
                )
                self.isGoogleDriveConnected = true
                self.googleDriveEmail = tokens.connectedEmail ?? ""
                self.googleDriveSyncError = nil
                self.googleDriveSyncNotice = self.settings.appLanguage.text(
                    "Đã kết nối Google Drive thành công.",
                    "Connected to Google Drive."
                )
            } catch {
                self.googleDriveSyncNotice = nil
                self.googleDriveSyncError = error.localizedDescription
            }
        }
    }

    public func disconnectGoogleDrive() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.googleDriveClient.disconnect()
            } catch {
                self.googleDriveSyncError = error.localizedDescription
            }
            self.isGoogleDriveConnected = false
            self.googleDriveEmail = ""
            self.googleDriveSyncNotice = nil
            self.lastGoogleDriveFolderURL = nil
        }
    }

    public func forceSyncCurrentMinutesToDrive(customTitle: String = "") {
        let lang = settings.appLanguage
        let markdown = meetingMinutesMarkdown
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            googleDriveSyncError = lang.text(
                "Chưa có nội dung biên bản để đẩy lên Google Drive.",
                "No meeting minutes content available to sync to Google Drive."
            )
            return
        }
        guard isGoogleDriveConnected else {
            googleDriveSyncError = lang.text(
                "Chưa kết nối tài khoản Google Drive. Hãy vào Cài đặt để đăng nhập.",
                "Google Drive is not connected. Sign in from Settings first."
            )
            return
        }

        let targetSession = selectedSavedSession
        let startedAt = activeMinutesMetadata?.startedAt
            ?? targetSession?.startedAt
            ?? sessionStartedAt
            ?? Date()
        let targetLang = activeMinutesMetadata?.targetLanguageCode ?? settings.targetLanguageCode
        let effectiveTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (activeMinutesMetadata?.title ?? "")
            : customTitle

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performSyncActiveMinutesToDrive(
                minutesMarkdown: markdown,
                customTitle: effectiveTitle,
                startedAt: startedAt,
                targetLanguageCode: targetLang,
                historyFileURL: targetSession?.fileURL
            )
        }
    }

    @MainActor
    private func performSyncActiveMinutesToDrive(
        minutesMarkdown: String,
        customTitle: String,
        startedAt: Date,
        targetLanguageCode: String,
        historyFileURL: URL?
    ) async {
        guard !isSyncingGoogleDrive else { return }
        let lang = settings.appLanguage
        isSyncingGoogleDrive = true
        googleDriveSyncError = nil
        googleDriveSyncNotice = lang.text(
            "Đang đẩy biên bản và transcript lên Google Drive...",
            "Syncing minutes and transcript to Google Drive..."
        )
        defer { isSyncingGoogleDrive = false }

        do {
            let isVI = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
                .hasPrefix("vi")
            let resolvedTitle = GoogleDriveFileNaming.resolveMeetingTitle(
                explicitTitle: customTitle,
                minutesMarkdown: minutesMarkdown,
                isVietnamese: isVI
            )

            let transcriptMarkdown: String
            if let historyFileURL,
               let loaded = try? String(contentsOf: historyFileURL, encoding: .utf8),
               !loaded.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                transcriptMarkdown = loaded
            } else {
                transcriptMarkdown = exportMarkdown()
            }

            var payloads: [GoogleDriveSyncFilePayload] = []
            if !transcriptMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let transcriptName = GoogleDriveFileNaming.transcriptFileName(
                    startedAt: startedAt,
                    title: resolvedTitle,
                    isVietnamese: isVI
                )
                payloads.append(
                    GoogleDriveSyncFilePayload(
                        fileName: transcriptName,
                        mimeType: "text/markdown; charset=utf-8",
                        data: Data(transcriptMarkdown.utf8)
                    )
                )
            }

            for format in settings.selectedGoogleDriveMinutesFormats {
                let fileName = GoogleDriveFileNaming.minutesFileName(
                    startedAt: startedAt,
                    title: resolvedTitle,
                    format: format,
                    isVietnamese: isVI
                )
                let fileData: Data
                switch format {
                case .docx:
                    fileData = try MeetingMinutesExporter.exportDOCX(
                        markdown: minutesMarkdown,
                        documentTitle: resolvedTitle
                    )
                case .pdf:
                    fileData = try MeetingMinutesExporter.exportPDF(
                        markdown: minutesMarkdown,
                        documentTitle: resolvedTitle
                    )
                case .markdown:
                    fileData = Data(minutesMarkdown.utf8)
                }
                payloads.append(
                    GoogleDriveSyncFilePayload(
                        fileName: fileName,
                        mimeType: format.mimeType,
                        data: fileData
                    )
                )
            }

            let resolvedOAuth = GoogleDriveOAuthConfig.resolve(
                customClientID: settings.googleDriveClientID,
                customClientSecret: settings.googleDriveClientSecret,
                customUseFullScope: settings.googleDriveUseFullScope
            )
            let result = try await googleDriveClient.syncFiles(
                clientID: resolvedOAuth.clientID,
                clientSecret: resolvedOAuth.clientSecret,
                rootFolderName: settings.googleDriveRootFolderName,
                rootFolderIDInput: settings.googleDriveRootFolderID,
                meetingDate: startedAt,
                files: payloads
            )

            lastGoogleDriveFolderURL = result.dayFolderURL
            googleDriveSyncError = nil
            googleDriveSyncNotice = lang.format(
                "Đã đồng bộ {0} file vào {1}/{2}",
                "Synced {0} file(s) to {1}/{2}",
                "\(result.uploadedFileNames.count)",
                result.rootFolderName,
                result.dayFolderName
            )
        } catch {
            googleDriveSyncNotice = nil
            googleDriveSyncError = error.localizedDescription
        }
    }

    public func flushAutoSaveOnTerminate() {
        guard settings.enableAutoSave, hasSessionContent else { return }
        let markdown = exportMarkdown()
        let startedAt = sessionStartedAt ?? Date()
        let directory = settings.autoSaveDirectoryPath
        _ = autoSaveStore.flushSync(
            markdown: markdown,
            sessionStartedAt: startedAt,
            directoryPath: directory
        )
    }

    public func prepareForTermination() {
        stopTeleprompter()
        flushAutoSaveOnTerminate()
        if isRunning || isPaused {
            stop()
        }
    }

    private var hasSessionContent: Bool {
        !enEntries.isEmpty || !viEntries.isEmpty || !summaryNotes.isEmpty || !stageSummaries.isEmpty
    }

    private func triggerAutoSaveIfNeeded(force: Bool = false) {
        let shouldPersistEmptyFile = force && currentAutoSaveFileURL != nil
        guard settings.enableAutoSave, force || hasUnsavedChanges, hasSessionContent || shouldPersistEmptyFile else {
            return
        }
        let enSnapshot = enEntries
        let viSnapshot = viEntries
        let notesSnapshot = summaryNotes
        let stagesSnapshot = stageSummaries
        let questionsSnapshot = questionMessages
        let startedAt = sessionStartedAt ?? Date()
        let targetLang = settings.targetLanguageCode
        let domainID = settings.translationDomainID
        let directory = settings.autoSaveDirectoryPath
        let needsSessionListRefresh = (currentAutoSaveFileURL == nil) || !isRunning || force
        hasUnsavedChanges = false
        lastPeriodicAutoSaveElapsed = elapsedSeconds

        Task.detached(priority: .utility) { [weak self, autoSaveStore] in
            let markdown = MeetingExportFormatter.markdown(
                en: enSnapshot,
                vi: viSnapshot,
                summaryNotes: notesSnapshot,
                startedAt: startedAt,
                targetLanguageCode: targetLang,
                translationDomainID: domainID,
                stageSummaries: stagesSnapshot,
                questionMessages: questionsSnapshot
            )
            autoSaveStore.saveAsync(
                markdown: markdown,
                sessionStartedAt: startedAt,
                directoryPath: directory
            ) { [weak self] result in
                if case let .success(fileURL) = result {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        let isNewFile = self.currentAutoSaveFileURL != fileURL
                        self.lastAutoSavedAt = Date()
                        self.currentAutoSaveFileURL = fileURL
                        if needsSessionListRefresh || isNewFile {
                            self.refreshSavedSessions()
                        }
                    }
                }
            }
        }
    }

    private func maybeCompressStageIfNeeded() {
        guard !isUpdatingSummary,
              !isCompressingStage,
              isRunning,
              !isPaused else {
            return
        }
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else { return }

        let finalizedNotes = summaryNotes.filter { $0.isFinal }
        guard finalizedNotes.count - compressedSummaryNoteCount >= stageCompressionTriggerCount else {
            return
        }

        let endIndex = compressedSummaryNoteCount + stageCompressionBatchSize
        let batch = Array(finalizedNotes[compressedSummaryNoteCount..<endIndex])
        guard let first = batch.first, let last = batch.last else { return }

        let stageIndex = stageSummaries.count + 1
        let timeRangeLabel = "\(SummaryNote.formatSeconds(first.elapsedStart)) – \(SummaryNote.formatSeconds(last.elapsedEnd))"
        let intervalNotesText = batch.map { note -> String in
            let bullets = note.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: note.rawText) : note.bullets
            return "[\(note.timeRangeLabel)] " + bullets.joined(separator: "; ")
        }

        pendingStageRange = (
            index: stageIndex,
            start: first.elapsedStart,
            end: last.elapsedEnd,
            targetCount: endIndex
        )
        isCompressingStage = true

        summaryClient.requestStageSummary(
            apiKey: key,
            model: settings.summaryModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.effectiveSummaryDomainID,
            stageIndex: stageIndex,
            timeRangeLabel: timeRangeLabel,
            intervalNotesText: intervalNotesText,
            glossary: settings.glossaryContext,
            filterOffTopicChatter: settings.filterOffTopicChatter
        )
    }

    private enum Track {
        case en
        case vi
    }

    private func appendChunk(_ chunk: String, to track: Track) {
        guard !chunk.isEmpty else { return }
        lastTranscriptActivityAt = Date()
        hasUnsavedChanges = true

        switch track {
        case .en:
            if let lastIndex = enEntries.indices.last, !enEntries[lastIndex].isFinal {
                let updated = joinTokenStream(current: enEntries[lastIndex].text, addition: chunk)
                if let split = TranscriptParagraphSplitter.splitIfNeeded(updated) {
                    enEntries[lastIndex].text = split.completed
                    enEntries[lastIndex].isFinal = true
                    enqueueRefinementIfNeeded(forENIndex: lastIndex)

                    if let rem = split.remainder, !rem.isEmpty {
                        let nextEntry = TranscriptEntry(timestamp: Date(), text: rem, isFinal: false)
                        activeENEntryID = nextEntry.id
                        enEntries.append(nextEntry)
                    } else {
                        activeENEntryID = nil
                    }
                } else {
                    enEntries[lastIndex].text = updated
                }
            } else {
                let trimmed = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let entry = TranscriptEntry(timestamp: Date(), text: trimmed, isFinal: false)
                activeENEntryID = entry.id
                enEntries.append(entry)
            }

        case .vi:
            if let lastIndex = viEntries.indices.last, !viEntries[lastIndex].isFinal {
                let updated = joinTokenStream(current: viEntries[lastIndex].text, addition: chunk)
                if let split = TranscriptParagraphSplitter.splitIfNeeded(updated) {
                    viEntries[lastIndex].text = split.completed
                    viEntries[lastIndex].isFinal = true

                    if let rem = split.remainder, !rem.isEmpty {
                        let nextEntry = TranscriptEntry(
                            timestamp: Date(),
                            text: rem,
                            isFinal: false,
                            isRefined: false,
                            linkedENID: activeENEntryID
                        )
                        viEntries.append(nextEntry)
                    }
                } else {
                    viEntries[lastIndex].text = updated
                }
            } else {
                let trimmed = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let entry = TranscriptEntry(
                    timestamp: Date(),
                    text: trimmed,
                    isFinal: false,
                    isRefined: false,
                    linkedENID: activeENEntryID
                )
                viEntries.append(entry)
            }
        }
    }

    private func joinTokenStream(current: String, addition: String) -> String {
        if current.isEmpty {
            return addition.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let combined = current + addition
        return combined.replacingOccurrences(of: "  ", with: " ")
    }

    private func finalizeActiveEntries() {
        var finalizedENIndex: Int?
        if let idx = enEntries.indices.last, !enEntries[idx].isFinal {
            enEntries[idx].isFinal = true
            finalizedENIndex = idx
        }
        if let idx = viEntries.indices.last, !viEntries[idx].isFinal {
            viEntries[idx].isFinal = true
        }
        activeENEntryID = nil

        if let finalizedENIndex {
            enqueueRefinementIfNeeded(forENIndex: finalizedENIndex)
        }
    }

    private func enqueueRefinementIfNeeded(forENIndex enIndex: Int) {
        guard settings.enableLiveTranslation,
              settings.enableContextRefiner,
              isRunning,
              enIndex < enEntries.count else { return }
        let enEntry = enEntries[enIndex]
        let cleanEN = enEntry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanEN.count >= 14, !refinedENEntryIDs.contains(enEntry.id) else {
            return
        }
        refinedENEntryIDs.insert(enEntry.id)

        // Locate linked VI draft row, or fallback to latest unrefined VI row, or insert placeholder
        let viID: UUID
        var draftVI: String?
        if let matchedIdx = viEntries.firstIndex(where: { $0.linkedENID == enEntry.id }) {
            viID = viEntries[matchedIdx].id
            draftVI = viEntries[matchedIdx].text
        } else if let fallbackIdx = viEntries.indices.last,
                  !viEntries[fallbackIdx].isRefined,
                  abs(viEntries[fallbackIdx].timestamp.timeIntervalSince(enEntry.timestamp)) <= 12.0 {
            viEntries[fallbackIdx].linkedENID = enEntry.id
            viID = viEntries[fallbackIdx].id
            draftVI = viEntries[fallbackIdx].text
        } else {
            let placeholder = TranscriptEntry(
                timestamp: enEntry.timestamp,
                text: "Đang dịch chuẩn theo ngữ cảnh...",
                isFinal: false,
                isRefined: false,
                linkedENID: enEntry.id
            )
            viEntries.append(placeholder)
            viID = placeholder.id
            draftVI = nil
        }

        let contextStart = max(0, enIndex - 5)
        let recentEN = enEntries[contextStart..<enIndex]
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let recentSummaryBullets = summaryNotes
            .suffix(3)
            .flatMap { $0.bullets }

        refinerClient.enqueue(
            RefineTranslationRequest(
                viEntryID: viID,
                sentence: cleanEN,
                draftVI: draftVI,
                recentEN: recentEN,
                summaryBullets: recentSummaryBullets
            )
        )
    }

    public func buildLiveDynamicContext() -> String {
        var lines: [String] = []
        let stageBullets = stageSummaries
            .suffix(2)
            .flatMap { $0.bullets }
            .prefix(4)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for b in stageBullets {
            lines.append("- \(String(b.prefix(160)))")
        }

        let noteBullets = summaryNotes
            .filter { $0.isFinal }
            .suffix(3)
            .flatMap { $0.bullets }
            .prefix(6)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for b in noteBullets {
            lines.append("- \(String(b.prefix(160)))")
        }

        let recentENLines = enEntries
            .filter { $0.isFinal }
            .suffix(3)
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !recentENLines.isEmpty {
            lines.append("Recent utterances: " + recentENLines.map { String($0.prefix(160)) }.joined(separator: " | "))
        }

        let joined = lines.joined(separator: "\n")
        if joined.count <= 900 {
            return joined
        }
        return String(joined.prefix(900))
    }

    public func applyGlossaryContext(_ newGlossary: String) {
        settings.glossaryContext = newGlossary
        guard isRunning, !isPaused else { return }
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else { return }

        translateClient.updateGlossary(newGlossary, applyImmediately: true)

        if !isUpdatingSummary && !isCompressingStage {
            summaryClient.disconnect()
            summaryClient.connect(
                apiKey: key,
                model: settings.summaryModel,
                targetLanguageCode: settings.targetLanguageCode,
                translationDomainID: settings.effectiveSummaryDomainID,
                glossary: newGlossary,
                filterOffTopicChatter: settings.filterOffTopicChatter
            )
        }

        if settings.enableLiveTranslation && settings.enableContextRefiner {
            refinerClient.disconnect()
            refinerClient.connect(
                apiKey: key,
                model: settings.summaryModel,
                targetLanguageCode: settings.targetLanguageCode,
                translationDomainID: settings.translationDomainID,
                glossary: newGlossary
            )
        }
    }

    public func refineTranslationEntry(viEntryID: UUID) {
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = settings.appLanguage.text(
                "Vui lòng nhập Gemini API Key trong Cài đặt trước khi dịch chuẩn lại.",
                "Please enter your Gemini API Key in Settings before refining."
            )
            return
        }
        guard !refiningVIEntryIDs.contains(viEntryID),
              let viIdx = viEntries.firstIndex(where: { $0.id == viEntryID }) else {
            return
        }
        let viEntry = viEntries[viIdx]

        var matchedENIdx: Int?
        if let linkedID = viEntry.linkedENID {
            matchedENIdx = enEntries.firstIndex(where: { $0.id == linkedID })
        }
        if matchedENIdx == nil {
            var bestIdx: Int?
            var bestDelta = Double.greatestFiniteMagnitude
            for (idx, candidate) in enEntries.enumerated() {
                let delta = abs(candidate.timestamp.timeIntervalSince(viEntry.timestamp))
                if delta <= 15.0 && delta < bestDelta {
                    bestDelta = delta
                    bestIdx = idx
                }
            }
            matchedENIdx = bestIdx
        }

        let sourceSentence: String
        let recentEN: [String]
        if let enIdx = matchedENIdx {
            let candidateText = enEntries[enIdx].text.trimmingCharacters(in: .whitespacesAndNewlines)
            sourceSentence = candidateText.isEmpty ? viEntry.text : candidateText
            let startIdx = max(0, enIdx - 5)
            recentEN = enEntries[startIdx..<enIdx]
                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        } else {
            sourceSentence = viEntry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            recentEN = enEntries.suffix(5)
                .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        guard !sourceSentence.isEmpty else { return }

        var summaryBullets: [String] = []
        summaryBullets.append(contentsOf: stageSummaries.suffix(1).flatMap { $0.bullets }.prefix(2))
        summaryBullets.append(contentsOf: summaryNotes.filter { $0.isFinal }.suffix(3).flatMap { $0.bullets })
        summaryBullets = Array(summaryBullets.suffix(6))

        refiningVIEntryIDs.insert(viEntryID)
        refinerClient.enqueueOnDemand(
            apiKey: key,
            model: settings.summaryModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.translationDomainID,
            glossary: settings.glossaryContext,
            request: RefineTranslationRequest(
                viEntryID: viEntryID,
                sentence: sourceSentence,
                draftVI: viEntry.text,
                recentEN: recentEN,
                summaryBullets: summaryBullets
            )
        )
    }

    private var summarySourceEntries: [TranscriptEntry] {
        if settings.enableLiveTranslation {
            return !enEntries.isEmpty ? enEntries : viEntries
        }
        // When live translation is turned off, strictly summarize from original transcript
        return enEntries
    }

    private func buildWindowPayload(allowAllIfEmptyNotes: Bool) -> (
        previousContextLines: [String],
        windowLines: [String],
        targetCount: Int,
        targetTail: String
    )? {
        let sourceEntries = summarySourceEntries
        guard !sourceEntries.isEmpty else { return nil }

        let startIdx = allowAllIfEmptyNotes ? 0 : lastSummarizedENCount
        var windowLines: [String] = []
        var firstNewIndex: Int?

        if startIdx < sourceEntries.count {
            firstNewIndex = startIdx
            for idx in startIdx..<sourceEntries.count {
                let text = sourceEntries[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    windowLines.append(text)
                }
            }
        } else if let last = sourceEntries.last, last.text != lastSummarizedTailText {
            firstNewIndex = sourceEntries.count - 1
            let text = last.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                windowLines.append(text)
            }
        }

        guard !windowLines.isEmpty else { return nil }

        // Gather -5..-10s overlap context immediately preceding the new window
        var previousContextLines: [String] = []
        if let firstIdx = firstNewIndex, firstIdx > 0 {
            let windowStartTimestamp = sourceEntries[firstIdx].timestamp
            let cutoff = windowStartTimestamp.addingTimeInterval(-overlapContextSeconds)
            let contextStart = max(0, firstIdx - 2)
            for idx in contextStart..<firstIdx {
                let entry = sourceEntries[idx]
                if entry.timestamp >= cutoff || idx == firstIdx - 1 {
                    let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        previousContextLines.append(text)
                    }
                }
            }
        }

        return (
            previousContextLines: previousContextLines,
            windowLines: windowLines,
            targetCount: sourceEntries.count,
            targetTail: sourceEntries.last?.text ?? ""
        )
    }

    private func hasPendingTranscriptContent() -> Bool {
        let sourceEntries = summarySourceEntries
        guard !sourceEntries.isEmpty else { return false }
        if lastSummarizedENCount < sourceEntries.count {
            return true
        }
        if let last = sourceEntries.last, last.text != lastSummarizedTailText {
            return true
        }
        return false
    }

    private func evaluateSummaryWindowIfNeeded(onSentenceEnd: Bool) {
        guard isRunning, !isPaused, !isUpdatingSummary, !isCompressingStage else { return }

        let interval = Int(max(15.0, settings.summaryIntervalSeconds))
        let elapsedSinceLast = elapsedSeconds - lastSummaryWindowElapsed
        guard elapsedSinceLast >= interval else { return }

        guard hasPendingTranscriptContent() else {
            // Keep window aligned with actual speech if the meeting has been silent
            lastSummaryWindowElapsed = elapsedSeconds
            return
        }

        if onSentenceEnd {
            triggerSummaryNow(manual: false)
            return
        }

        let sourceEntries = summarySourceEntries
        let isMidSentence = (sourceEntries.last?.isFinal == false)
            && (lastTranscriptActivityAt.map { Date().timeIntervalSince($0) < 2.0 } ?? false)

        if !isMidSentence || elapsedSinceLast >= interval + summaryGraceMaxSeconds {
            triggerSummaryNow(manual: false)
        }
    }

    private func startTimers() {
        stopTimers()

        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isRunning, !self.isPaused else { return }
                self.elapsedSeconds += 1
                self.evaluateSummaryWindowIfNeeded(onSentenceEnd: false)
                if self.elapsedSeconds - self.lastPeriodicAutoSaveElapsed >= 60 && self.hasUnsavedChanges {
                    self.triggerAutoSaveIfNeeded()
                }
            }
        }
    }

    private func stopTimers() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }

    public func loadSamplePreviewData() {
        let now = Date()
        isRunning = true
        elapsedSeconds = 72
        audioLevel = 0.28
        translateState = .connected
        summaryState = .connected
        refinerState = .connected
        lastSummaryUpdatedAt = now
        lastAutoSavedAt = now
        currentAutoSaveFileURL = URL(fileURLWithPath: settings.autoSaveDirectoryPath)
            .appendingPathComponent("meeting-sample.md")

        stageSummaries = [
            StageSummary(
                stageIndex: 1,
                elapsedStart: 0,
                elapsedEnd: 600,
                coveredNoteCount: 12,
                bullets: [
                    "Chốt kiến trúc Payment Gateway mới và yêu cầu benchmark p99 latency dưới 120ms.",
                    "Team Mobile đồng ý chuẩn bị release branch trước thứ Năm tuần tới."
                ],
                rawText: "- Chốt kiến trúc Payment Gateway mới và yêu cầu benchmark p99 latency dưới 120ms.\n- Team Mobile đồng ý chuẩn bị release branch trước thứ Năm tuần tới.",
                createdAt: now.addingTimeInterval(-120)
            )
        ]

        enEntries = [
            TranscriptEntry(
                timestamp: now.addingTimeInterval(-65),
                text: "Let's review the Q4 API migration timeline. We originally planned to move the payment service to the new gateway this Friday.",
                isFinal: true
            ),
            TranscriptEntry(
                timestamp: now.addingTimeInterval(-35),
                text: "However, load testing showed a 12% spike in p99 latency under peak traffic, so engineering recommends pushing the cutover to next sprint.",
                isFinal: true
            ),
            TranscriptEntry(
                timestamp: now.addingTimeInterval(-10),
                text: "If everyone agrees, I will update the Jira roadmap and notify the mobile team right after this call.",
                isFinal: false
            )
        ]

        viEntries = [
            TranscriptEntry(
                timestamp: now.addingTimeInterval(-65),
                text: "Hãy cùng rà soát lại tiến độ chuyển đổi API trong Q4. Ban đầu chúng ta dự kiến đưa dịch vụ thanh toán sang gateway mới vào thứ Sáu tuần này.",
                isFinal: true,
                isRefined: true
            ),
            TranscriptEntry(
                timestamp: now.addingTimeInterval(-35),
                text: "Tuy nhiên, kết quả load test cho thấy độ trễ p99 tăng 12% khi lưu lượng đạt đỉnh, nên đội kỹ thuật đề xuất dời lịch chuyển đổi sang sprint tới.",
                isFinal: true,
                isRefined: true
            ),
            TranscriptEntry(
                timestamp: now.addingTimeInterval(-10),
                text: "Nếu mọi người đồng ý, mình sẽ cập nhật lại lộ trình trên Jira và báo cho team mobile ngay sau cuộc họp này.",
                isFinal: false,
                isRefined: false
            )
        ]

        summaryNotes = [
            SummaryNote(
                elapsedStart: 0,
                elapsedEnd: 34,
                createdAt: now.addingTimeInterval(-38),
                bullets: [
                    "Rà soát kế hoạch chuyển Payment Service sang API Gateway mới trong Q4.",
                    "Lịch dự kiến ban đầu là thứ Sáu tuần này."
                ],
                rawText: "- Rà soát kế hoạch chuyển Payment Service sang API Gateway mới trong Q4.\n- Lịch dự kiến ban đầu là thứ Sáu tuần này.",
                isFinal: true
            ),
            SummaryNote(
                elapsedStart: 34,
                elapsedEnd: 68,
                createdAt: now,
                bullets: [
                    "Load test ghi nhận p99 latency tăng 12% khi lưu lượng đạt đỉnh.",
                    "Team kỹ thuật đề xuất dời cutover sang sprint sau để tối ưu.",
                    "Chủ trì sẽ cập nhật Jira roadmap và báo team Mobile sau cuộc họp."
                ],
                rawText: "- Load test ghi nhận p99 latency tăng 12% khi lưu lượng đạt đỉnh.\n- Team kỹ thuật đề xuất dời cutover sang sprint sau để tối ưu.\n- Chủ trì sẽ cập nhật Jira roadmap và báo team Mobile sau cuộc họp.",
                isFinal: true
            )
        ]

        questionMessages = [
            QuestionChatMessage(
                role: .user,
                text: "thắc mắc về độ trễ và kế hoạch cutover",
                timestamp: now.addingTimeInterval(-8),
                isStreaming: false
            ),
            QuestionChatMessage(
                role: .assistant,
                text: "• What's driving that 12% p99 latency spike, and do we have a target fix before next sprint's cutover?\n• If we push the cutover to next sprint, will that block any mobile team milestones?",
                timestamp: now.addingTimeInterval(-5),
                isStreaming: false
            )
        ]
    }

    // MARK: - Presentation Teleprompter

    private var isSharedMeetingMicActive: Bool {
        isRunning && !isPaused && settings.captureMicrophone
    }

    private func syncTeleprompterExternalMicMode() {
        teleprompterVoiceTracker.switchExternalMicMode(useExternalMicFeed: isSharedMeetingMicActive)
    }

    public func syncTeleprompterScript(_ newText: String) {
        if settings.teleprompterScript != newText {
            settings.teleprompterScript = newText
        }
        let parsed = TeleprompterScript.parse(newText)
        teleprompterScriptModel = parsed
        teleprompterAligner.updateScript(parsed, preserveCursor: true)
        teleprompterCursorIndex = teleprompterAligner.cursorIndex
    }

    public func setTeleprompterMode(_ mode: TeleprompterMode) {
        guard teleprompterMode != mode else { return }
        stopTeleprompter()
        teleprompterError = nil
        teleprompterMode = mode
    }

    public func toggleTeleprompterPlayback() {
        if teleprompterIsPlaying {
            stopTeleprompter()
            return
        }

        guard teleprompterScriptModel.speakableCount > 0 else { return }
        if teleprompterCursorIndex >= teleprompterScriptModel.tokens.count {
            resetTeleprompter()
        }

        teleprompterError = nil
        switch teleprompterMode {
        case .autoWPM:
            teleprompterIsPlaying = true
            startTeleprompterWPMTask()

        case .voiceFollow:
            teleprompterVoiceStartTask?.cancel()
            teleprompterStartGeneration &+= 1
            let startGen = teleprompterStartGeneration
            teleprompterIsPlaying = true
            let engine = TeleprompterVoiceEngine(rawValue: settings.teleprompterVoiceEngine) ?? .apple
            let localeID = settings.teleprompterSpeechLocale
            let apiKey = settings.trimmedAPIKey
            let translateModel = settings.translateModel
            let useExternalMic = isSharedMeetingMicActive
            let appLang = settings.appLanguage

            teleprompterVoiceStartTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let started = await self.teleprompterVoiceTracker.start(
                    engine: engine,
                    localeIdentifier: localeID,
                    apiKey: apiKey,
                    translateModel: translateModel,
                    useExternalMicFeed: useExternalMic,
                    appLanguage: appLang
                )
                guard !Task.isCancelled,
                      self.teleprompterStartGeneration == startGen,
                      self.teleprompterMode == .voiceFollow else {
                    if started {
                        self.teleprompterVoiceTracker.stop()
                    }
                    return
                }
                self.teleprompterVoiceStartTask = nil
                self.teleprompterIsPlaying = started
            }
        }
    }

    public func stopTeleprompter() {
        teleprompterStartGeneration &+= 1
        teleprompterVoiceStartTask?.cancel()
        teleprompterVoiceStartTask = nil
        teleprompterWPMTask?.cancel()
        teleprompterWPMTask = nil
        teleprompterVoiceTracker.stop()
        teleprompterIsPlaying = false
        teleprompterAudioLevel = 0
    }

    public func resetTeleprompter() {
        stopTeleprompter()
        teleprompterError = nil
        teleprompterAligner.reset()
        teleprompterCursorIndex = teleprompterAligner.cursorIndex
    }

    public func seekTeleprompter(to tokenIndex: Int) {
        teleprompterAligner.seek(to: tokenIndex)
        teleprompterCursorIndex = teleprompterAligner.cursorIndex
    }

    public func adjustTeleprompterWPM(delta: Int) {
        settings.teleprompterWPM = min(280, max(60, settings.teleprompterWPM + delta))
    }

    public func adjustTeleprompterFontSize(delta: Double) {
        settings.teleprompterFontSize = min(26.0, max(12.0, settings.teleprompterFontSize + delta))
    }

    @discardableResult
    public func importTeleprompterScript(from url: URL) -> Bool {
        let lang = settings.appLanguage
        do {
            let text = try TeleprompterScript.loadText(from: url)
            stopTeleprompter()
            syncTeleprompterScript(text)
            resetTeleprompter()
            teleprompterError = nil
            return true
        } catch let error as TeleprompterImportError {
            switch error {
            case .fileTooLarge:
                teleprompterError = lang.text(
                    "File quá lớn (tối đa 2 MB).",
                    "File is too large (max 2 MB)."
                )
            case .emptyFile:
                teleprompterError = lang.text(
                    "File đã chọn đang trống.",
                    "The selected file is empty."
                )
            case .unreadableFile:
                teleprompterError = lang.text(
                    "Không thể đọc nội dung file đã chọn.",
                    "Unable to read the selected file."
                )
            }
            return false
        } catch {
            teleprompterError = lang.text(
                "Không thể đọc nội dung file đã chọn.",
                "Unable to read the selected file."
            )
            return false
        }
    }

    private func startTeleprompterWPMTask() {
        teleprompterWPMTask?.cancel()
        teleprompterWPMTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.teleprompterIsPlaying, self.teleprompterMode == .autoWPM else { break }
                let idx = self.teleprompterAligner.cursorIndex
                guard idx < self.teleprompterScriptModel.tokens.count else {
                    self.stopTeleprompter()
                    break
                }
                let token = self.teleprompterScriptModel.tokens[idx]
                let baseSeconds = 60.0 / Double(max(40, self.settings.teleprompterWPM))
                let delaySeconds = max(0.08, baseSeconds * token.pauseWeight)
                let delayNs = UInt64(delaySeconds * 1_000_000_000)

                try? await Task.sleep(nanoseconds: delayNs)
                if Task.isCancelled { break }
                guard self.teleprompterIsPlaying, self.teleprompterMode == .autoWPM else { break }

                let hasMore = self.teleprompterAligner.advanceOneWord()
                self.teleprompterCursorIndex = self.teleprompterAligner.cursorIndex
                if !hasMore {
                    self.stopTeleprompter()
                    break
                }
            }
        }
    }
}
