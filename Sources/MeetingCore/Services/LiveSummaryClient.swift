import Foundation

public final class LiveSummaryClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    public var onStateChange: ((ConnectionState) -> Void)?
    public var onSummaryDelta: ((String) -> Void)?
    public var onSummaryComplete: ((String) -> Void)?
    public var onSummaryError: ((String) -> Void)?
    public var onStageSummaryComplete: ((String) -> Void)?
    public var onStageSummaryError: ((String) -> Void)?

    private enum PendingRequest {
        case interval(timeRangeLabel: String, previousContextLines: [String], windowLines: [String], recentWorkBullets: [String])
        case stage(stageIndex: Int, timeRangeLabel: String, intervalNotesText: [String])
    }

    private var session: URLSession!
    private let queue = DispatchQueue(label: "com.meetinglivetranslator.ws.summary")

    private var webSocketTask: URLSessionWebSocketTask?
    private var isSetupComplete = false
    private var isActiveSession = false
    private var useAudioFallback = false
    private var retryAttempt = 0
    private let maxRetries = 3
    private var completedTurnsInSession = 0
    private let maxTurnsPerSession = 8

    private var apiKey: String = ""
    private var model: String = "models/gemini-4-live"
    private var targetLanguageCode: String = "vi"
    private var translationDomainID: String = TranslationDomain.defaultID
    private var glossary: String = ""
    private var filterOffTopicChatter: Bool = false

    private var pendingRequest: PendingRequest?
    private var activeRequestKindIsStage = false
    private var currentBuffer: String = ""
    private var timeoutWorkItem: DispatchWorkItem?

    private var lastCloseCode: URLSessionWebSocketTask.CloseCode?
    private var lastCloseReason: String?

    public override init() {
        super.init()
        self.session = makeFreshSession()
    }

    deinit {
        session?.invalidateAndCancel()
    }

    private func makeFreshSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    private func rebuildSessionLocked() {
        let oldTask = webSocketTask
        webSocketTask = nil
        isSetupComplete = false
        completedTurnsInSession = 0
        oldTask?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        session = makeFreshSession()
    }

    public func resetTransport() {
        queue.async { [weak self] in
            guard let self else { return }
            self.timeoutWorkItem?.cancel()
            self.timeoutWorkItem = nil
            self.retryAttempt = 0
            self.rebuildSessionLocked()
            if !self.isActiveSession {
                self.emitState(.disconnected)
            }
        }
    }

    public func connect(
        apiKey: String,
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        filterOffTopicChatter: Bool = false
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            self.filterOffTopicChatter = filterOffTopicChatter
            self.isActiveSession = true
            self.retryAttempt = 0
            self.rebuildSessionLocked()
            self.openConnectionIfNeeded()
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isActiveSession = false
            self.isSetupComplete = false
            self.completedTurnsInSession = 0
            self.pendingRequest = nil
            self.activeRequestKindIsStage = false
            self.currentBuffer = ""
            self.timeoutWorkItem?.cancel()
            self.timeoutWorkItem = nil
            let oldTask = self.webSocketTask
            self.webSocketTask = nil
            oldTask?.cancel(with: .normalClosure, reason: nil)
            self.emitState(.disconnected)
        }
    }

    public func requestIntervalSummary(
        apiKey: String,
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        timeRangeLabel: String,
        previousContextLines: [String],
        windowLines: [String],
        glossary: String,
        recentWorkBullets: [String] = [],
        filterOffTopicChatter: Bool? = nil
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            if let filterOffTopicChatter {
                self.filterOffTopicChatter = filterOffTopicChatter
            }
            self.isActiveSession = true
            self.retryAttempt = 0
            self.pendingRequest = .interval(
                timeRangeLabel: timeRangeLabel,
                previousContextLines: previousContextLines,
                windowLines: windowLines,
                recentWorkBullets: recentWorkBullets
            )
            self.currentBuffer = ""

            if self.webSocketTask != nil && self.isSetupComplete {
                self.flushPendingPrompt()
            } else {
                self.openConnectionIfNeeded()
            }
        }
    }

    public func requestStageSummary(
        apiKey: String,
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        stageIndex: Int,
        timeRangeLabel: String,
        intervalNotesText: [String],
        glossary: String,
        filterOffTopicChatter: Bool? = nil
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            if let filterOffTopicChatter {
                self.filterOffTopicChatter = filterOffTopicChatter
            }
            self.isActiveSession = true
            self.retryAttempt = 0
            self.pendingRequest = .stage(
                stageIndex: stageIndex,
                timeRangeLabel: timeRangeLabel,
                intervalNotesText: intervalNotesText
            )
            self.currentBuffer = ""

            if self.webSocketTask != nil && self.isSetupComplete {
                self.flushPendingPrompt()
            } else {
                self.openConnectionIfNeeded()
            }
        }
    }

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        let reasonText = reason.flatMap { String(data: $0, encoding: .utf8) }
        queue.async { [weak self] in
            guard let self, self.webSocketTask === webSocketTask else { return }
            self.lastCloseCode = closeCode
            self.lastCloseReason = reasonText
        }
    }

    private func openConnectionIfNeeded() {
        guard webSocketTask == nil else { return }
        guard let url = GeminiProtocol.webSocketURL(apiKey: apiKey) else {
            let msg = "URL WebSocket Summary không hợp lệ"
            emitState(.error(msg))
            emitSummaryError(msg)
            return
        }

        isSetupComplete = false
        completedTurnsInSession = 0
        lastCloseCode = nil
        lastCloseReason = nil
        emitState(.connecting)

        let task = session.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()

        do {
            let setupJSON = try GeminiProtocol.buildSummarySetupJSON(
                model: model,
                targetLanguageCode: targetLanguageCode,
                translationDomainID: translationDomainID,
                glossary: glossary,
                useAudioModality: useAudioFallback,
                filterOffTopicChatter: filterOffTopicChatter
            )
            task.send(.string(setupJSON)) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.queue.async {
                        guard self.webSocketTask === task else { return }
                        self.handleConnectionClosed(errorMessage: error.localizedDescription)
                    }
                }
            }
            receiveLoop(for: task)
        } catch {
            emitState(.error(error.localizedDescription))
            emitSummaryError(error.localizedDescription)
        }
    }

    private func flushPendingPrompt() {
        guard let request = pendingRequest,
              let task = webSocketTask,
              isSetupComplete else {
            return
        }

        pendingRequest = nil
        currentBuffer = ""

        let prompt: String
        switch request {
        case let .interval(timeRangeLabel, previousContextLines, windowLines, recentWorkBullets):
            activeRequestKindIsStage = false
            prompt = GeminiProtocol.buildIntervalNotesPrompt(
                previousContextLines: previousContextLines,
                windowLines: windowLines,
                timeRangeLabel: timeRangeLabel,
                glossary: glossary,
                targetLanguageCode: targetLanguageCode,
                translationDomainID: translationDomainID,
                plainSpokenStyle: useAudioFallback,
                recentWorkBullets: recentWorkBullets,
                filterOffTopicChatter: filterOffTopicChatter
            )
        case let .stage(stageIndex, timeRangeLabel, intervalNotesText):
            activeRequestKindIsStage = true
            prompt = GeminiProtocol.buildStageCompressionPrompt(
                stageIndex: stageIndex,
                timeRangeLabel: timeRangeLabel,
                intervalNotesText: intervalNotesText,
                glossary: glossary,
                targetLanguageCode: targetLanguageCode,
                translationDomainID: translationDomainID,
                plainSpokenStyle: useAudioFallback,
                filterOffTopicChatter: filterOffTopicChatter
            )
        }

        scheduleTimeout()

        do {
            let turnJSON = try GeminiProtocol.buildClientTextTurnJSON(text: prompt)
            task.send(.string(turnJSON)) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.queue.async {
                        self.timeoutWorkItem?.cancel()
                        self.pendingRequest = request
                        self.handleConnectionClosed(errorMessage: error.localizedDescription)
                    }
                }
            }
        } catch {
            timeoutWorkItem?.cancel()
            emitState(.error(error.localizedDescription))
            emitActiveError(error.localizedDescription)
        }
    }

    private func scheduleTimeout() {
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.timeoutWorkItem = nil
            let partial = self.currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !partial.isEmpty {
                self.currentBuffer = ""
                self.emitActiveComplete(partial)
            } else {
                self.emitActiveError("Summary quá thời gian chờ phản hồi (25s). Thử bấm Cập nhật lại.")
            }
        }
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + 25.0, execute: item)
    }

    private func receiveLoop(for task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard self.webSocketTask === task else { return }

                switch result {
                case let .success(message):
                    let payloadData: Data?
                    switch message {
                    case let .string(text):
                        payloadData = text.data(using: .utf8)
                    case let .data(data):
                        payloadData = data
                    @unknown default:
                        payloadData = nil
                    }

                    if let payloadData {
                        self.handleServerPayload(payloadData)
                    }

                    if self.isActiveSession && self.webSocketTask === task {
                        self.receiveLoop(for: task)
                    }

                case let .failure(error):
                    let reasonFromTask = task.closeReason.flatMap { String(data: $0, encoding: .utf8) }
                    let detail = self.formatCloseDetail(
                        closeCode: self.lastCloseCode ?? task.closeCode,
                        reason: self.lastCloseReason ?? reasonFromTask,
                        fallback: error.localizedDescription
                    )
                    self.handleConnectionClosed(errorMessage: detail)
                }
            }
        }
    }

    private func formatCloseDetail(
        closeCode: URLSessionWebSocketTask.CloseCode,
        reason: String?,
        fallback: String
    ) -> String {
        let codeNum = closeCode.rawValue
        let cleanReason = reason?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if codeNum != 0 && !cleanReason.isEmpty {
            return "WebSocket \(codeNum): \(cleanReason)"
        } else if codeNum != 0 {
            return "WebSocket đóng (mã \(codeNum)): \(fallback)"
        }
        return fallback
    }

    private func handleServerPayload(_ data: Data) {
        switch GeminiProtocol.parseServerMessage(data) {
        case .setupComplete:
            isSetupComplete = true
            retryAttempt = 0
            emitState(.connected)
            flushPendingPrompt()

        case let .serverContent(_, outputText, modelText, turnComplete, _):
            let textChunk = (modelText?.isEmpty == false ? modelText : nil) ?? outputText
            if let textChunk, !textChunk.isEmpty {
                currentBuffer += textChunk
                if !activeRequestKindIsStage {
                    let snapshot = currentBuffer
                    DispatchQueue.main.async { [weak self] in
                        self?.onSummaryDelta?(snapshot)
                    }
                }
            }
            if turnComplete {
                timeoutWorkItem?.cancel()
                timeoutWorkItem = nil
                let finalText = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                currentBuffer = ""
                completedTurnsInSession += 1
                if !finalText.isEmpty {
                    emitActiveComplete(finalText)
                } else {
                    emitActiveError("Summary trả về rỗng.")
                }
                if completedTurnsInSession >= maxTurnsPerSession {
                    recycleSession()
                }
            }

        case .goAway:
            isSetupComplete = false
            completedTurnsInSession = 0
            let oldTask = webSocketTask
            webSocketTask = nil
            oldTask?.cancel(with: .goingAway, reason: nil)
            if pendingRequest != nil && isActiveSession {
                emitState(.reconnecting)
                queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self, self.isActiveSession else { return }
                    self.openConnectionIfNeeded()
                }
            } else {
                emitState(.disconnected)
            }

        case let .error(message):
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            emitState(.error(message))
            emitActiveError(message)

        case .unknown:
            break
        }
    }

    private func handleConnectionClosed(errorMessage: String) {
        let closedBeforeSetup = !isSetupComplete
        isSetupComplete = false
        webSocketTask = nil
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil

        guard isActiveSession else {
            emitState(.disconnected)
            return
        }

        // If idle when socket dropped (e.g. macOS sleep / network transition), stay ready and reopen cleanly on next turn
        guard pendingRequest != nil else {
            rebuildSessionLocked()
            emitState(.disconnected)
            return
        }

        // If TEXT modality was rejected before setupComplete, switch automatically to AUDIO + outputAudioTranscription
        if closedBeforeSetup && !useAudioFallback {
            useAudioFallback = true
            rebuildSessionLocked()
            emitState(.reconnecting)
            queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.isActiveSession else { return }
                self.openConnectionIfNeeded()
            }
            return
        }

        if retryAttempt < maxRetries {
            retryAttempt += 1
            rebuildSessionLocked()
            let delay = Double(retryAttempt)
            emitState(.reconnecting)
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isActiveSession else { return }
                self.openConnectionIfNeeded()
            }
        } else {
            pendingRequest = nil
            rebuildSessionLocked()
            emitState(.error(errorMessage))
            emitActiveError(errorMessage)
        }
    }

    private func recycleSession() {
        completedTurnsInSession = 0
        isSetupComplete = false
        let oldTask = webSocketTask
        webSocketTask = nil
        oldTask?.cancel(with: .normalClosure, reason: nil)

        guard isActiveSession else {
            emitState(.disconnected)
            return
        }
        queue.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.isActiveSession else { return }
            self.openConnectionIfNeeded()
        }
    }

    private func emitState(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }

    private func emitActiveComplete(_ text: String) {
        let isStage = activeRequestKindIsStage
        DispatchQueue.main.async { [weak self] in
            if isStage {
                self?.onStageSummaryComplete?(text)
            } else {
                self?.onSummaryComplete?(text)
            }
        }
    }

    private func emitActiveError(_ message: String) {
        let isStage = activeRequestKindIsStage
        DispatchQueue.main.async { [weak self] in
            if isStage {
                self?.onStageSummaryError?(message)
            } else {
                self?.onSummaryError?(message)
            }
        }
    }

    private func emitSummaryError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onSummaryError?(message)
        }
    }
}
