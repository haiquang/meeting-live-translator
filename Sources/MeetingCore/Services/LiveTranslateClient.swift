import Foundation

public struct ReconnectAudioBuffer: Sendable {
    public let maxChunks: Int
    private var chunks: [Data] = []

    public init(maxChunks: Int = 30) {
        self.maxChunks = max(1, maxChunks)
    }

    public var count: Int { chunks.count }

    public mutating func append(_ chunk: Data) {
        chunks.append(chunk)
        if chunks.count > maxChunks {
            chunks.removeFirst(chunks.count - maxChunks)
        }
    }

    public mutating func drain() -> [Data] {
        let drained = chunks
        chunks.removeAll(keepingCapacity: true)
        return drained
    }

    public mutating func clear() {
        chunks.removeAll(keepingCapacity: true)
    }
}

public final class LiveTranslateClient: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    public var onStateChange: ((ConnectionState) -> Void)?
    public var onInputTranscript: ((String) -> Void)?
    public var onOutputTranslation: ((String) -> Void)?
    public var onTurnComplete: (() -> Void)?

    private var session: URLSession!
    private let queue = DispatchQueue(label: "com.meetinglivetranslator.ws.translate")

    private var webSocketTask: URLSessionWebSocketTask?
    private var shouldStayConnected = false
    private var isSetupComplete = false
    private var useContextWindowCompression = true
    private var reconnectAttempt = 0
    private var pendingReconnectWorkItem: DispatchWorkItem?
    private var reconnectBuffer = ReconnectAudioBuffer(maxChunks: 30)
    private var isBufferingForReconnect = false

    private let softRotationSeconds: TimeInterval
    private let hardRotationSeconds: TimeInterval
    private let maxInFlightSends: Int
    private let maxConsecutiveDroppedChunks = 25
    private var sessionOpenedAt: Date?
    private var inFlightSendCount = 0
    private var consecutiveDroppedChunks = 0
    private var lastCloseCode: URLSessionWebSocketTask.CloseCode?
    private var lastCloseReason: String?

    private var apiKey: String = ""
    private var model: String = "models/gemini-4-live-translate"
    private var targetLanguageCode: String = "vi"
    private var translationDomainID: String = TranslationDomain.defaultID
    private var glossary: String = ""
    private var dynamicContext: String = ""
    private var hasAppliedInitialDynamicContext = false
    private var pendingContextRotation = false
    private let initialContextWarmupSeconds: TimeInterval = 90
    public private(set) var isTranslationOutputEnabled: Bool = true

    public init(
        softRotationSeconds: TimeInterval = 360,
        hardRotationSeconds: TimeInterval = 450,
        maxInFlightSends: Int = 6
    ) {
        self.softRotationSeconds = max(30, softRotationSeconds)
        self.hardRotationSeconds = max(self.softRotationSeconds + 15, hardRotationSeconds)
        self.maxInFlightSends = max(1, maxInFlightSends)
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
        sessionOpenedAt = nil
        inFlightSendCount = 0
        consecutiveDroppedChunks = 0
        lastCloseCode = nil
        lastCloseReason = nil
        oldTask?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        session = makeFreshSession()
    }

    public func resetTransport() {
        queue.async { [weak self] in
            guard let self else { return }
            self.pendingReconnectWorkItem?.cancel()
            self.pendingReconnectWorkItem = nil
            self.reconnectAttempt = 0
            self.rebuildSessionLocked()
            if !self.shouldStayConnected {
                self.isBufferingForReconnect = false
                self.reconnectBuffer.clear()
                self.emitState(.disconnected)
            }
        }
    }

    public func reconnectNowIfNeeded() {
        queue.async { [weak self] in
            guard let self, self.shouldStayConnected else { return }
            self.pendingReconnectWorkItem?.cancel()
            self.pendingReconnectWorkItem = nil
            self.reconnectAttempt = 0
            self.isBufferingForReconnect = true
            self.rebuildSessionLocked()
            self.openConnection(isReconnect: true)
        }
    }

    public func connect(
        apiKey: String,
        model: String,
        targetLanguageCode: String,
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        enableTranslationOutput: Bool = true,
        dynamicContext: String = ""
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            self.dynamicContext = dynamicContext.trimmingCharacters(in: .whitespacesAndNewlines)
            self.hasAppliedInitialDynamicContext = !self.dynamicContext.isEmpty
            self.pendingContextRotation = false
            self.isTranslationOutputEnabled = enableTranslationOutput
            self.shouldStayConnected = true
            self.useContextWindowCompression = true
            self.reconnectAttempt = 0
            self.isBufferingForReconnect = false
            self.reconnectBuffer.clear()
            self.rebuildSessionLocked()
            self.openConnection(isReconnect: false)
        }
    }

    public func updateDynamicContext(_ context: String) {
        queue.async { [weak self] in
            guard let self else { return }
            let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
            self.dynamicContext = trimmed
            if !trimmed.isEmpty && !self.hasAppliedInitialDynamicContext {
                self.pendingContextRotation = true
            }
        }
    }

    public func updateGlossary(_ newGlossary: String, applyImmediately: Bool = true) {
        queue.async { [weak self] in
            guard let self else { return }
            self.glossary = newGlossary
            if applyImmediately && self.shouldStayConnected && self.isSetupComplete {
                self.rotateSessionLocked()
            }
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.shouldStayConnected = false
            self.pendingReconnectWorkItem?.cancel()
            self.pendingReconnectWorkItem = nil
            self.isSetupComplete = false
            self.sessionOpenedAt = nil
            self.inFlightSendCount = 0
            self.consecutiveDroppedChunks = 0
            self.isBufferingForReconnect = false
            self.reconnectBuffer.clear()
            let oldTask = self.webSocketTask
            self.webSocketTask = nil
            oldTask?.cancel(with: .normalClosure, reason: nil)
            self.emitState(.disconnected)
        }
    }

    public func sendAudioChunk(_ pcm16Data: Data) {
        queue.async { [weak self] in
            guard let self, self.shouldStayConnected else { return }
            if !self.isSetupComplete {
                if self.isBufferingForReconnect {
                    self.reconnectBuffer.append(pcm16Data)
                }
                return
            }
            if self.shouldRotateSession(atTurnComplete: false) {
                self.reconnectBuffer.append(pcm16Data)
                self.rotateSessionLocked()
                return
            }
            if self.inFlightSendCount >= self.maxInFlightSends {
                self.consecutiveDroppedChunks += 1
                if self.consecutiveDroppedChunks >= self.maxConsecutiveDroppedChunks {
                    self.reconnectBuffer.append(pcm16Data)
                    self.rotateSessionLocked()
                }
                return
            }
            guard let task = self.webSocketTask else { return }
            do {
                let json = try GeminiProtocol.buildRealtimeAudioJSON(pcm16Data: pcm16Data)
                self.consecutiveDroppedChunks = 0
                self.inFlightSendCount += 1
                task.send(.string(json)) { [weak self] error in
                    guard let self else { return }
                    self.queue.async {
                        guard self.webSocketTask === task else { return }
                        self.inFlightSendCount = max(0, self.inFlightSendCount - 1)
                        if let error {
                            self.handleDisconnect(errorMessage: error.localizedDescription)
                        }
                    }
                }
            } catch {
                self.emitState(.error(error.localizedDescription))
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

    private func shouldRotateSession(atTurnComplete: Bool) -> Bool {
        guard isSetupComplete, let openedAt = sessionOpenedAt else { return false }
        let age = Date().timeIntervalSince(openedAt)
        if atTurnComplete && pendingContextRotation && !dynamicContext.isEmpty && age >= initialContextWarmupSeconds {
            return true
        }
        return age >= (atTurnComplete ? softRotationSeconds : hardRotationSeconds)
    }

    private func rotateSessionLocked() {
        guard shouldStayConnected else { return }
        pendingReconnectWorkItem?.cancel()
        pendingReconnectWorkItem = nil
        reconnectAttempt = 0
        pendingContextRotation = false
        if !dynamicContext.isEmpty {
            hasAppliedInitialDynamicContext = true
        }
        isBufferingForReconnect = true
        rebuildSessionLocked()
        openConnection(isReconnect: true)
    }

    private func openConnection(isReconnect: Bool) {
        pendingReconnectWorkItem?.cancel()
        pendingReconnectWorkItem = nil
        isSetupComplete = false
        sessionOpenedAt = nil
        inFlightSendCount = 0
        consecutiveDroppedChunks = 0
        lastCloseCode = nil
        lastCloseReason = nil
        let oldTask = webSocketTask
        webSocketTask = nil
        oldTask?.cancel(with: .goingAway, reason: nil)

        guard let url = GeminiProtocol.webSocketURL(apiKey: apiKey) else {
            emitState(.error("URL WebSocket không hợp lệ"))
            return
        }

        emitState(isReconnect ? .reconnecting : .connecting)

        let task = session.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()

        do {
            let setupJSON = try GeminiProtocol.buildTranslateSetupJSON(
                model: model,
                targetLanguageCode: targetLanguageCode,
                translationDomainID: translationDomainID,
                glossary: glossary,
                enableTranslationOutput: isTranslationOutputEnabled,
                enableContextWindowCompression: useContextWindowCompression,
                dynamicContext: dynamicContext
            )
            if !dynamicContext.isEmpty {
                hasAppliedInitialDynamicContext = true
                pendingContextRotation = false
            }
            task.send(.string(setupJSON)) { [weak self] error in
                guard let self else { return }
                if let error {
                    self.queue.async {
                        guard self.webSocketTask === task else { return }
                        self.handleDisconnect(errorMessage: "Lỗi gửi setup: \(error.localizedDescription)")
                    }
                }
            }
            receiveLoop(for: task)
        } catch {
            emitState(.error("Lỗi tạo setup JSON: \(error.localizedDescription)"))
        }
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
                    if self.lastCloseCode == nil && task.closeCode != .invalid {
                        self.lastCloseCode = task.closeCode
                    }
                    let closeReason = self.lastCloseReason
                        ?? task.closeReason.flatMap { String(data: $0, encoding: .utf8) }
                    let detail = closeReason ?? error.localizedDescription
                    self.handleDisconnect(errorMessage: detail)
                }
            }
        }
    }

    private func handleServerPayload(_ data: Data) {
        switch GeminiProtocol.parseServerMessage(data) {
        case .setupComplete:
            isSetupComplete = true
            sessionOpenedAt = Date()
            isBufferingForReconnect = false
            reconnectAttempt = 0
            consecutiveDroppedChunks = 0
            let bufferedChunks = reconnectBuffer.drain()
            if !bufferedChunks.isEmpty, let task = webSocketTask {
                for chunk in bufferedChunks {
                    if let json = try? GeminiProtocol.buildRealtimeAudioJSON(pcm16Data: chunk) {
                        inFlightSendCount += 1
                        task.send(.string(json)) { [weak self] error in
                            guard let self else { return }
                            self.queue.async {
                                guard self.webSocketTask === task else { return }
                                self.inFlightSendCount = max(0, self.inFlightSendCount - 1)
                                if let error {
                                    self.handleDisconnect(errorMessage: error.localizedDescription)
                                }
                            }
                        }
                    }
                }
            }
            emitState(.connected)

        case let .serverContent(inputText, outputText, _, turnComplete, _):
            if let inputText, !inputText.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.onInputTranscript?(inputText)
                }
            }
            if let outputText, !outputText.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.onOutputTranslation?(outputText)
                }
            }
            if turnComplete {
                DispatchQueue.main.async { [weak self] in
                    self?.onTurnComplete?()
                }
                if shouldRotateSession(atTurnComplete: true) {
                    rotateSessionLocked()
                }
            }

        case .goAway:
            if shouldStayConnected {
                isBufferingForReconnect = true
                scheduleReconnect(delay: 0.3)
            }

        case let .error(message):
            if !isSetupComplete, useContextWindowCompression, isCompressionRejection(message: message) {
                useContextWindowCompression = false
                isBufferingForReconnect = true
                rebuildSessionLocked()
                emitState(.reconnecting)
                scheduleReconnect(delay: 0.15)
                return
            }
            emitState(.error(message))

        case .unknown:
            break
        }
    }

    private func isCompressionRejection(message: String) -> Bool {
        if lastCloseCode?.rawValue == 1007 {
            return true
        }
        let lower = message.lowercased()
        return lower.contains("invalid")
            || lower.contains("unknown")
            || lower.contains("contextwindowcompression")
    }

    private func handleDisconnect(errorMessage: String) {
        let wasSetupComplete = isSetupComplete
        let rejectionDetected = !wasSetupComplete
            && useContextWindowCompression
            && isCompressionRejection(message: errorMessage)

        isSetupComplete = false
        webSocketTask = nil
        guard shouldStayConnected else {
            emitState(.disconnected)
            return
        }

        if rejectionDetected {
            useContextWindowCompression = false
            isBufferingForReconnect = true
            rebuildSessionLocked()
            emitState(.reconnecting)
            scheduleReconnect(delay: 0.15)
            return
        }

        reconnectAttempt += 1
        if reconnectAttempt <= 8 {
            isBufferingForReconnect = true
            rebuildSessionLocked()
            let delay = min(12.0, pow(2.0, Double(reconnectAttempt - 1)) * 0.5)
            emitState(.reconnecting)
            scheduleReconnect(delay: delay)
        } else {
            shouldStayConnected = false
            isBufferingForReconnect = false
            reconnectBuffer.clear()
            emitState(.error(errorMessage))
        }
    }

    private func scheduleReconnect(delay: Double) {
        pendingReconnectWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.shouldStayConnected else { return }
            self.openConnection(isReconnect: true)
        }
        pendingReconnectWorkItem = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func emitState(_ state: ConnectionState) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChange?(state)
        }
    }
}
