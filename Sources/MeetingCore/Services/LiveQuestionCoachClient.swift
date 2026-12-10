import Foundation

public final class LiveQuestionCoachClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    public var onStateChange: ((ConnectionState) -> Void)?
    public var onDelta: ((String) -> Void)?
    public var onComplete: ((String) -> Void)?
    public var onError: ((String) -> Void)?

    private var session: URLSession!
    private let queue = DispatchQueue(label: "com.meetinglivetranslator.ws.question")

    private var webSocketTask: URLSessionWebSocketTask?
    private var isSetupComplete = false
    private var isActiveSession = false
    private var useAudioFallback = false
    private var retryAttempt = 0
    private let maxRetries = 3
    private var completedTurnsInSession = 0
    private let maxTurnsPerSession = 4

    private var apiKey: String = ""
    private var model: String = "models/gemini-4-live"
    private var translationDomainID: String = TranslationDomain.defaultID
    private var glossary: String = ""

    private var pendingUserIdea: String?
    private var pendingStageSummariesText: [String]?
    private var pendingSummaryNotesText: [String]?
    private var pendingRecentOriginalLines: [String]?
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

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isActiveSession = false
            self.isSetupComplete = false
            self.completedTurnsInSession = 0
            self.pendingUserIdea = nil
            self.pendingStageSummariesText = nil
            self.pendingSummaryNotesText = nil
            self.pendingRecentOriginalLines = nil
            self.currentBuffer = ""
            self.timeoutWorkItem?.cancel()
            self.timeoutWorkItem = nil
            let oldTask = self.webSocketTask
            self.webSocketTask = nil
            oldTask?.cancel(with: .normalClosure, reason: nil)
            self.emitState(.disconnected)
        }
    }

    public func generateQuestion(
        apiKey: String,
        model: String,
        userIdea: String,
        translationDomainID: String = TranslationDomain.defaultID,
        stageSummariesText: [String] = [],
        summaryNotesText: [String],
        recentOriginalLines: [String],
        glossary: String
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            let domainChanged = self.translationDomainID != translationDomainID
            self.apiKey = apiKey
            self.model = model
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            self.isActiveSession = true
            self.retryAttempt = 0
            self.pendingUserIdea = userIdea
            self.pendingStageSummariesText = stageSummariesText
            self.pendingSummaryNotesText = summaryNotesText
            self.pendingRecentOriginalLines = recentOriginalLines
            self.currentBuffer = ""

            if domainChanged && self.webSocketTask != nil {
                self.isSetupComplete = false
                self.completedTurnsInSession = 0
                let oldTask = self.webSocketTask
                self.webSocketTask = nil
                oldTask?.cancel(with: .normalClosure, reason: nil)
            }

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
            let msg = "URL WebSocket Question Coach không hợp lệ"
            emitState(.error(msg))
            emitError(msg)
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
            let setupJSON = try GeminiProtocol.buildQuestionCoachSetupJSON(
                model: model,
                translationDomainID: translationDomainID,
                glossary: glossary,
                useAudioModality: useAudioFallback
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
            emitError(error.localizedDescription)
        }
    }

    private func flushPendingPrompt() {
        guard let userIdea = pendingUserIdea,
              let summaryNotes = pendingSummaryNotesText,
              let recentOriginal = pendingRecentOriginalLines,
              let task = webSocketTask,
              isSetupComplete else {
            return
        }

        let stageSummaries = pendingStageSummariesText ?? []
        pendingUserIdea = nil
        pendingStageSummariesText = nil
        pendingSummaryNotesText = nil
        pendingRecentOriginalLines = nil
        currentBuffer = ""

        let prompt = GeminiProtocol.buildSpokenQuestionPrompt(
            userIdea: userIdea,
            summaryNotesText: summaryNotes,
            recentOriginalLines: recentOriginal,
            glossary: glossary,
            translationDomainID: translationDomainID,
            plainSpokenStyle: useAudioFallback,
            stageSummariesText: stageSummaries
        )

        scheduleTimeout()

        do {
            let turnJSON = try GeminiProtocol.buildClientTextTurnJSON(text: prompt)
            task.send(.string(turnJSON)) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.queue.async {
                        self.timeoutWorkItem?.cancel()
                        self.pendingUserIdea = userIdea
                        self.pendingStageSummariesText = stageSummaries
                        self.pendingSummaryNotesText = summaryNotes
                        self.pendingRecentOriginalLines = recentOriginal
                        self.handleConnectionClosed(errorMessage: error.localizedDescription)
                    }
                }
            }
        } catch {
            timeoutWorkItem?.cancel()
            emitState(.error(error.localizedDescription))
            emitError(error.localizedDescription)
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
                DispatchQueue.main.async {
                    self.onComplete?(partial)
                }
            } else {
                self.emitError("Gợi ý câu hỏi quá thời gian chờ (20s). Thử gửi lại.")
            }
        }
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + 20.0, execute: item)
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
                let snapshot = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                DispatchQueue.main.async { [weak self] in
                    self?.onDelta?(snapshot)
                }
            }
            if turnComplete {
                timeoutWorkItem?.cancel()
                timeoutWorkItem = nil
                let finalText = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                currentBuffer = ""
                completedTurnsInSession += 1
                if !finalText.isEmpty {
                    DispatchQueue.main.async { [weak self] in
                        self?.onComplete?(finalText)
                    }
                } else {
                    emitError("Không nhận được gợi ý câu hỏi từ Gemini.")
                }
                if completedTurnsInSession >= maxTurnsPerSession {
                    recycleLazySession()
                }
            }

        case .goAway:
            recycleLazySession()

        case let .error(message):
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            emitState(.error(message))
            emitError(message)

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

        if pendingUserIdea != nil && retryAttempt < maxRetries {
            retryAttempt += 1
            rebuildSessionLocked()
            let delay = Double(retryAttempt)
            emitState(.reconnecting)
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.isActiveSession else { return }
                self.openConnectionIfNeeded()
            }
        } else {
            isActiveSession = false
            pendingUserIdea = nil
            pendingStageSummariesText = nil
            pendingSummaryNotesText = nil
            pendingRecentOriginalLines = nil
            rebuildSessionLocked()
            emitState(.error(errorMessage))
            emitError(errorMessage)
        }
    }

    private func recycleLazySession() {
        completedTurnsInSession = 0
        isSetupComplete = false
        let oldTask = webSocketTask
        webSocketTask = nil
        oldTask?.cancel(with: .normalClosure, reason: nil)
        emitState(.disconnected)
    }

    private func emitState(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }

    private func emitError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onError?(message)
        }
    }
}
