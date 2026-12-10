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

public final class LiveTranslateClient: @unchecked Sendable {
    public var onStateChange: ((ConnectionState) -> Void)?
    public var onInputTranscript: ((String) -> Void)?
    public var onOutputTranslation: ((String) -> Void)?
    public var onTurnComplete: (() -> Void)?

    private var session: URLSession!
    private let queue = DispatchQueue(label: "com.meetinglivetranslator.ws.translate")

    private var webSocketTask: URLSessionWebSocketTask?
    private var shouldStayConnected = false
    private var isSetupComplete = false
    private var reconnectAttempt = 0
    private var pendingReconnectWorkItem: DispatchWorkItem?
    private var reconnectBuffer = ReconnectAudioBuffer(maxChunks: 30)
    private var isBufferingForReconnect = false

    private var apiKey: String = ""
    private var model: String = "models/gemini-4-live-translate"
    private var targetLanguageCode: String = "vi"
    private var translationDomainID: String = TranslationDomain.defaultID
    private var glossary: String = ""
    public private(set) var isTranslationOutputEnabled: Bool = true

    public init() {
        self.session = Self.makeFreshSession()
    }

    deinit {
        session?.invalidateAndCancel()
    }

    private static func makeFreshSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }

    private func rebuildSessionLocked() {
        let oldTask = webSocketTask
        webSocketTask = nil
        isSetupComplete = false
        oldTask?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        session = Self.makeFreshSession()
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
        enableTranslationOutput: Bool = true
    ) {
        queue.async { [weak self] in
            guard let self else { return }
            self.apiKey = apiKey
            self.model = model
            self.targetLanguageCode = targetLanguageCode
            self.translationDomainID = translationDomainID
            self.glossary = glossary
            self.isTranslationOutputEnabled = enableTranslationOutput
            self.shouldStayConnected = true
            self.reconnectAttempt = 0
            self.isBufferingForReconnect = false
            self.reconnectBuffer.clear()
            self.rebuildSessionLocked()
            self.openConnection(isReconnect: false)
        }
    }

    public func disconnect() {
        queue.async { [weak self] in
            guard let self else { return }
            self.shouldStayConnected = false
            self.pendingReconnectWorkItem?.cancel()
            self.pendingReconnectWorkItem = nil
            self.isSetupComplete = false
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
            guard let task = self.webSocketTask else { return }
            do {
                let json = try GeminiProtocol.buildRealtimeAudioJSON(pcm16Data: pcm16Data)
                task.send(.string(json)) { _ in }
            } catch {
                self.emitState(.error(error.localizedDescription))
            }
        }
    }

    private func openConnection(isReconnect: Bool) {
        pendingReconnectWorkItem?.cancel()
        pendingReconnectWorkItem = nil
        isSetupComplete = false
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
                enableTranslationOutput: isTranslationOutputEnabled
            )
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
                    let closeReason = task.closeReason.flatMap { String(data: $0, encoding: .utf8) }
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
            isBufferingForReconnect = false
            reconnectAttempt = 0
            let bufferedChunks = reconnectBuffer.drain()
            if !bufferedChunks.isEmpty, let task = webSocketTask {
                for chunk in bufferedChunks {
                    if let json = try? GeminiProtocol.buildRealtimeAudioJSON(pcm16Data: chunk) {
                        task.send(.string(json)) { _ in }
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
            }

        case .goAway:
            if shouldStayConnected {
                isBufferingForReconnect = true
                scheduleReconnect(delay: 0.3)
            }

        case let .error(message):
            emitState(.error(message))

        case .unknown:
            break
        }
    }

    private func handleDisconnect(errorMessage: String) {
        isSetupComplete = false
        webSocketTask = nil
        guard shouldStayConnected else {
            emitState(.disconnected)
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
