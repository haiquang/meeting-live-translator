import Foundation

public struct RefineTranslationRequest: Sendable {
    public let viEntryID: UUID
    public let sentence: String
    public let draftVI: String?
    public let recentEN: [String]
    public let summaryBullets: [String]

    public init(
        viEntryID: UUID,
        sentence: String,
        draftVI: String?,
        recentEN: [String],
        summaryBullets: [String]
    ) {
        self.viEntryID = viEntryID
        self.sentence = sentence
        self.draftVI = draftVI
        self.recentEN = recentEN
        self.summaryBullets = summaryBullets
    }
}

public final class LiveTranslationRefinerClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    public var onStateChange: ((ConnectionState) -> Void)?
    public var onRefinedTranslation: ((UUID, String) -> Void)?
    public var onRefineFailed: ((UUID) -> Void)?

    private var session: URLSession!
    private let queue = DispatchQueue(label: "com.meetinglivetranslator.ws.refiner")

    private var webSocketTask: URLSessionWebSocketTask?
    private var isSetupComplete = false
    private var shouldStayConnected = false
    private var useAudioFallback = false
    private var retryAttempt = 0
    private let maxRetries = 5
    private let maxQueueDepth = 4
    private var completedTurnsInSession = 0
    private let maxTurnsPerSession: Int

    private var apiKey: String = ""
    private var model: String = "models/gemini-4-live"
    private var targetLanguageCode: String = "vi"
    private var translationDomainID: String = TranslationDomain.defaultID
    private var glossary: String = ""

    private var pendingQueue: [RefineTranslationRequest] = []
    private var activeRequest: RefineTranslationRequest?
    private var currentBuffer: String = ""
    private var timeoutWorkItem: DispatchWorkItem?

    private var lastCloseCode: URLSessionWebSocketTask.CloseCode?
    private var lastCloseReason: String?

    public init(maxTurnsPerSession: Int = 10) {
        self.maxTurnsPerSession = max(1, maxTurnsPerSession)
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
            if !self.shouldStayConnected {
                self.emitState(.disconnected)
            }
        }
    }

    public func reconnectNowIfNeeded() {
        queue.async { [weak self] in
            guard let self, self.shouldStayConnected else { return }
            self.retryAttempt = 0
            self.rebuildSessionLocked()
            if !self.pendingQueue.isEmpty {
                self.openConnectionIfNeeded()
            } else {
                self.emitState(.disconnected)
            }
        }
    }

    public func connect(
        apiKey: String,
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            self.shouldStayConnected = true
            self.retryAttempt = 0
            self.rebuildSessionLocked()
            self.openConnectionIfNeeded()
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            let interruptedID = self.activeRequest?.viEntryID
            self.shouldStayConnected = false
            self.isSetupComplete = false
            self.completedTurnsInSession = 0
            let queuedIDs = self.pendingQueue.map(\.viEntryID)
            self.pendingQueue.removeAll()
            self.activeRequest = nil
            self.currentBuffer = ""
            self.timeoutWorkItem?.cancel()
            self.timeoutWorkItem = nil
            let oldTask = self.webSocketTask
            self.webSocketTask = nil
            oldTask?.cancel(with: .normalClosure, reason: nil)
            self.emitState(.disconnected)
            if interruptedID != nil || !queuedIDs.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    if let interruptedID {
                        self?.onRefineFailed?(interruptedID)
                    }
                    for qid in queuedIDs {
                        self?.onRefineFailed?(qid)
                    }
                }
            }
        }
    }

    public func enqueue(_ request: RefineTranslationRequest) {
        queue.async { [weak self] in
            guard let self, self.shouldStayConnected else { return }

            // Avoid duplicate request for the same VI row
            if let existingIdx = self.pendingQueue.firstIndex(where: { $0.viEntryID == request.viEntryID }) {
                self.pendingQueue[existingIdx] = request
            } else {
                self.pendingQueue.append(request)
                if self.pendingQueue.count > self.maxQueueDepth {
                    let dropCount = self.pendingQueue.count - self.maxQueueDepth
                    let dropped = Array(self.pendingQueue.prefix(dropCount))
                    self.pendingQueue.removeFirst(dropCount)
                    DispatchQueue.main.async { [weak self] in
                        for item in dropped {
                            self?.onRefineFailed?(item.viEntryID)
                        }
                    }
                }
            }

            if self.webSocketTask != nil && self.isSetupComplete {
                self.processNextIfIdle()
            } else {
                self.openConnectionIfNeeded()
            }
        }
    }

    public func enqueueOnDemand(
        apiKey: String,
        model: String,
        targetLanguageCode: String,
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        request: RefineTranslationRequest
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            let configChanged = self.apiKey != apiKey
                || self.model != model
                || self.targetLanguageCode != targetLanguageCode
                || self.translationDomainID != translationDomainID
                || self.glossary != glossary

            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            self.shouldStayConnected = true
            self.retryAttempt = 0

            if let existingIdx = self.pendingQueue.firstIndex(where: { $0.viEntryID == request.viEntryID }) {
                self.pendingQueue[existingIdx] = request
            } else {
                self.pendingQueue.append(request)
                if self.pendingQueue.count > self.maxQueueDepth {
                    let dropped = Array(self.pendingQueue.prefix(self.pendingQueue.count - self.maxQueueDepth))
                    self.pendingQueue.removeFirst(self.pendingQueue.count - self.maxQueueDepth)
                    DispatchQueue.main.async { [weak self] in
                        for item in dropped {
                            self?.onRefineFailed?(item.viEntryID)
                        }
                    }
                }
            }

            if configChanged && self.webSocketTask != nil && self.activeRequest == nil {
                self.rebuildSessionLocked()
                self.openConnectionIfNeeded()
            } else if self.webSocketTask != nil && self.isSetupComplete {
                self.processNextIfIdle()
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
        guard webSocketTask == nil, shouldStayConnected else { return }
        guard let url = GeminiProtocol.webSocketURL(apiKey: apiKey) else {
            emitState(.error("URL WebSocket Refiner không hợp lệ"))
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
            let setupJSON = try GeminiProtocol.buildRefineSetupJSON(
                model: model,
                targetLanguageCode: targetLanguageCode,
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
        }
    }

    private func processNextIfIdle() {
        guard activeRequest == nil,
              !pendingQueue.isEmpty,
              let task = webSocketTask,
              isSetupComplete else {
            return
        }

        let request = pendingQueue.removeFirst()
        activeRequest = request
        currentBuffer = ""

        let prompt = GeminiProtocol.buildRefineTranslationPrompt(
            sentenceToTranslate: request.sentence,
            draftVietnamese: request.draftVI,
            recentEnglishContext: request.recentEN,
            recentSummaryBullets: request.summaryBullets,
            glossary: glossary,
            targetLanguageCode: targetLanguageCode,
            translationDomainID: translationDomainID,
            plainSpokenStyle: useAudioFallback
        )

        scheduleTimeout(for: request.viEntryID)

        do {
            let turnJSON = try GeminiProtocol.buildClientTextTurnJSON(text: prompt)
            task.send(.string(turnJSON)) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.queue.async {
                        self.timeoutWorkItem?.cancel()
                        self.activeRequest = nil
                        self.pendingQueue.insert(request, at: 0)
                        self.handleConnectionClosed(errorMessage: error.localizedDescription)
                    }
                }
            }
        } catch {
            timeoutWorkItem?.cancel()
            activeRequest = nil
            processNextIfIdle()
        }
    }

    private func scheduleTimeout(for entryID: UUID) {
        timeoutWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.activeRequest?.viEntryID == entryID else { return }
            self.timeoutWorkItem = nil
            let partial = Self.cleanRefinedOutput(self.currentBuffer)
            self.currentBuffer = ""
            self.activeRequest = nil
            if !partial.isEmpty {
                DispatchQueue.main.async {
                    self.onRefinedTranslation?(entryID, partial)
                }
            } else {
                DispatchQueue.main.async {
                    self.onRefineFailed?(entryID)
                }
            }
            self.processNextIfIdle()
        }
        timeoutWorkItem = item
        queue.asyncAfter(deadline: .now() + 18.0, execute: item)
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

                    if self.shouldStayConnected && self.webSocketTask === task {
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
            processNextIfIdle()

        case let .serverContent(_, outputText, modelText, turnComplete, _):
            let textChunk = (modelText?.isEmpty == false ? modelText : nil) ?? outputText
            if let textChunk, !textChunk.isEmpty {
                currentBuffer += textChunk
            }
            if turnComplete {
                timeoutWorkItem?.cancel()
                timeoutWorkItem = nil
                let completedID = activeRequest?.viEntryID
                let cleaned = Self.cleanRefinedOutput(currentBuffer)
                currentBuffer = ""
                activeRequest = nil
                completedTurnsInSession += 1

                if let completedID, !cleaned.isEmpty {
                    DispatchQueue.main.async { [weak self] in
                        self?.onRefinedTranslation?(completedID, cleaned)
                    }
                }
                if completedTurnsInSession >= maxTurnsPerSession {
                    recycleSession()
                } else {
                    processNextIfIdle()
                }
            }

        case .goAway:
            recycleSession()

        case let .error(message):
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            let failedID = activeRequest?.viEntryID
            activeRequest = nil
            emitState(.error(message))
            if let failedID {
                DispatchQueue.main.async { [weak self] in
                    self?.onRefineFailed?(failedID)
                }
            }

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

        if let interrupted = activeRequest {
            activeRequest = nil
            pendingQueue.insert(interrupted, at: 0)
        }

        guard shouldStayConnected else {
            emitState(.disconnected)
            return
        }

        // If idle when socket dropped, stay armed and reopen lazily on next enqueue
        if pendingQueue.isEmpty && activeRequest == nil {
            rebuildSessionLocked()
            emitState(.disconnected)
            return
        }

        if closedBeforeSetup && !useAudioFallback {
            useAudioFallback = true
            rebuildSessionLocked()
            emitState(.reconnecting)
            queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.shouldStayConnected else { return }
                self.openConnectionIfNeeded()
            }
            return
        }

        if retryAttempt < maxRetries {
            retryAttempt += 1
            rebuildSessionLocked()
            let delay = min(8.0, Double(retryAttempt) * 1.5)
            emitState(.reconnecting)
            queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.shouldStayConnected else { return }
                self.openConnectionIfNeeded()
            }
        } else {
            let dropped = pendingQueue
            pendingQueue.removeAll()
            rebuildSessionLocked()
            emitState(.error(errorMessage))
            if !dropped.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    for item in dropped {
                        self?.onRefineFailed?(item.viEntryID)
                    }
                }
            }
        }
    }

    private func recycleSession() {
        completedTurnsInSession = 0
        isSetupComplete = false
        let oldTask = webSocketTask
        webSocketTask = nil
        oldTask?.cancel(with: .normalClosure, reason: nil)

        guard shouldStayConnected else {
            emitState(.disconnected)
            return
        }
        if !pendingQueue.isEmpty {
            emitState(.reconnecting)
        }
        queue.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.openConnectionIfNeeded()
        }
    }

    private func emitState(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }

    static func cleanRefinedOutput(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["Bản dịch:", "Dịch:", "Translation:", "Tiếng Việt:"] {
            if text.lowercased().hasPrefix(prefix.lowercased()) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if (text.hasPrefix("\"") && text.hasSuffix("\"")) || (text.hasPrefix("“") && text.hasSuffix("”")) {
            if text.count >= 2 {
                text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }
}
