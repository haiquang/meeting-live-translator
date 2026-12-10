import Foundation
import Combine

@MainActor
public final class MeetingSessionViewModel: ObservableObject {
    @Published public var isRunning: Bool = false
    @Published public var elapsedSeconds: Int = 0
    @Published public var audioLevel: Float = 0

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
    @Published public var errorBanner: String?

    public let settings: AppSettings

    private let audioCapture = SystemAudioCapture()
    private let translateClient = LiveTranslateClient()
    private let summaryClient = LiveSummaryClient()
    private let refinerClient = LiveTranslationRefinerClient()
    private let questionClient = LiveQuestionCoachClient()
    private let autoSaveStore = MeetingAutoSaveStore()

    private var sessionStartedAt: Date?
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

    public init(settings: AppSettings = AppSettings()) {
        self.settings = settings
        setupCallbacks()
        observeSettings()

        Task {
            await refreshSources()
        }
    }

    private func setupCallbacks() {
        audioCapture.onPCMChunk = { [weak self] pcmChunk in
            self?.translateClient.sendAudioChunk(pcmChunk)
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
                if let noteID = self.pendingNoteID,
                   let idx = self.summaryNotes.firstIndex(where: { $0.id == noteID }) {
                    let parsed = SummaryBulletParser.parseBullets(from: finalText)
                    self.summaryNotes[idx].rawText = finalText
                    self.summaryNotes[idx].bullets = parsed
                    self.summaryNotes[idx].isFinal = true
                }
                self.isUpdatingSummary = false
                self.lastSummaryUpdatedAt = Date()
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
                self.hasUnsavedChanges = true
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
                guard let self,
                      let idx = self.viEntries.firstIndex(where: { $0.id == viEntryID }) else {
                    return
                }
                self.viEntries[idx].text = refinedText
                self.viEntries[idx].isRefined = true
                self.hasUnsavedChanges = true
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
                self.errorBanner = "Gợi ý câu hỏi: \(msg)"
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
                guard let self, self.isRunning else { return }
                let key = self.settings.trimmedAPIKey
                guard !key.isEmpty else { return }

                self.translateClient.disconnect()
                self.translateClient.connect(
                    apiKey: key,
                    model: self.settings.translateModel,
                    targetLanguageCode: newLanguageCode,
                    translationDomainID: self.settings.translationDomainID,
                    glossary: self.settings.glossaryContext,
                    enableTranslationOutput: self.settings.enableLiveTranslation
                )

                self.summaryClient.disconnect()
                self.summaryClient.connect(
                    apiKey: key,
                    model: self.settings.summaryModel,
                    targetLanguageCode: newLanguageCode,
                    translationDomainID: self.settings.translationDomainID,
                    glossary: self.settings.glossaryContext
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
                guard let self, self.isRunning else { return }
                let key = self.settings.trimmedAPIKey
                guard !key.isEmpty else { return }

                self.translateClient.disconnect()
                self.translateClient.connect(
                    apiKey: key,
                    model: self.settings.translateModel,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: newDomainID,
                    glossary: self.settings.glossaryContext,
                    enableTranslationOutput: self.settings.enableLiveTranslation
                )

                self.summaryClient.disconnect()
                self.summaryClient.connect(
                    apiKey: key,
                    model: self.settings.summaryModel,
                    targetLanguageCode: self.settings.targetLanguageCode,
                    translationDomainID: newDomainID,
                    glossary: self.settings.glossaryContext
                )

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
                guard let self, self.isRunning else { return }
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
                            enableTranslationOutput: true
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

    public func start() {
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = "Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi bắt đầu."
            return
        }

        errorBanner = nil
        isRunning = true
        sessionStartedAt = sessionStartedAt ?? Date()
        elapsedSeconds = 0
        lastSummaryWindowElapsed = 0

        translateClient.connect(
            apiKey: key,
            model: settings.translateModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.translationDomainID,
            glossary: settings.glossaryContext,
            enableTranslationOutput: settings.enableLiveTranslation
        )

        summaryClient.connect(
            apiKey: key,
            model: settings.summaryModel,
            targetLanguageCode: settings.targetLanguageCode,
            translationDomainID: settings.translationDomainID,
            glossary: settings.glossaryContext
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

        Task {
            do {
                try await audioCapture.start(
                    source: selectedSource,
                    captureMicrophone: settings.captureMicrophone,
                    enableSilenceGate: settings.enableSilenceGate
                )
            } catch {
                self.errorBanner = "Không thể thu âm hệ thống: \(error.localizedDescription). Hãy cấp quyền Screen & System Audio Recording trong System Settings > Privacy & Security."
                self.stop()
            }
        }
    }

    public func stop() {
        isRunning = false
        stopTimers()
        finalizeActiveEntries()
        triggerAutoSaveIfNeeded(force: true)

        translateClient.disconnect()
        summaryClient.disconnect()
        refinerClient.disconnect()
        questionClient.disconnect()

        Task {
            await audioCapture.stop()
        }
    }

    public func clearSession() {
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
        refinedENEntryIDs.removeAll()
        lastSummarizedENCount = 0
        lastSummarizedTailText = ""
        compressedSummaryNoteCount = 0
        hasUnsavedChanges = false
        lastPeriodicAutoSaveElapsed = 0
        elapsedSeconds = 0
        sessionStartedAt = isRunning ? Date() : nil
        errorBanner = nil
        autoSaveStore.resetSession()
    }

    public func triggerSummaryNow(manual: Bool = false) {
        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = "Thiếu Gemini API Key."
            return
        }
        guard !isUpdatingSummary && !isCompressingStage else { return }

        guard let payload = buildWindowPayload(allowAllIfEmptyNotes: manual && summaryNotes.isEmpty) else {
            return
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
            translationDomainID: settings.translationDomainID,
            timeRangeLabel: note.timeRangeLabel,
            previousContextLines: payload.previousContextLines,
            windowLines: payload.windowLines,
            glossary: settings.glossaryContext
        )
    }

    public func sendQuestionIdea(_ rawText: String) {
        let userIdea = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !userIdea.isEmpty, !isGeneratingQuestion else { return }

        let key = settings.trimmedAPIKey
        guard !key.isEmpty else {
            errorBanner = "Vui lòng nhập Gemini API Key trong phần Cài đặt trước khi dùng Gợi ý câu hỏi."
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

    private var hasSessionContent: Bool {
        !enEntries.isEmpty || !viEntries.isEmpty || !summaryNotes.isEmpty || !stageSummaries.isEmpty
    }

    private func triggerAutoSaveIfNeeded(force: Bool = false) {
        guard settings.enableAutoSave, force || hasUnsavedChanges, hasSessionContent else {
            return
        }
        let markdown = exportMarkdown()
        let startedAt = sessionStartedAt ?? Date()
        let directory = settings.autoSaveDirectoryPath
        hasUnsavedChanges = false
        lastPeriodicAutoSaveElapsed = elapsedSeconds

        autoSaveStore.saveAsync(
            markdown: markdown,
            sessionStartedAt: startedAt,
            directoryPath: directory
        ) { [weak self] result in
            if case let .success(fileURL) = result {
                Task { @MainActor [weak self] in
                    self?.lastAutoSavedAt = Date()
                    self?.currentAutoSaveFileURL = fileURL
                }
            }
        }
    }

    private func maybeCompressStageIfNeeded() {
        guard !isUpdatingSummary,
              !isCompressingStage,
              isRunning else {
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
            translationDomainID: settings.translationDomainID,
            stageIndex: stageIndex,
            timeRangeLabel: timeRangeLabel,
            intervalNotesText: intervalNotesText,
            glossary: settings.glossaryContext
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
                enEntries[lastIndex].text = updated

                if updated.count >= 280,
                   let lastChar = updated.trimmingCharacters(in: .whitespaces).last,
                   ".!?。".contains(lastChar) {
                    enEntries[lastIndex].isFinal = true
                    enqueueRefinementIfNeeded(forENIndex: lastIndex)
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
                viEntries[lastIndex].text = updated

                if updated.count >= 280,
                   let lastChar = updated.trimmingCharacters(in: .whitespaces).last,
                   ".!?。".contains(lastChar) {
                    viEntries[lastIndex].isFinal = true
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
                isFinal: true,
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
        guard isRunning, !isUpdatingSummary, !isCompressingStage else { return }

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
                guard let self, self.isRunning else { return }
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
}
