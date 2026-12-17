import Foundation
import AVFoundation
@preconcurrency import Speech

public enum TeleprompterMode: String, Sendable, Equatable {
    case autoWPM
    case voiceFollow
}

public enum TeleprompterVoiceEngine: String, CaseIterable, Identifiable, Sendable {
    case apple = "apple"
    case gemini = "gemini"

    public var id: String { rawValue }
}

public enum TeleprompterSpeechLocale: String, CaseIterable, Identifiable, Sendable {
    case viVN = "vi-VN"
    case enUS = "en-US"
    case jaJP = "ja-JP"
    case koKR = "ko-KR"
    case zhCN = "zh-CN"
    case frFR = "fr-FR"
    case esES = "es-ES"
    case deDE = "de-DE"

    public var id: String { rawValue }

    public var shortBadge: String {
        switch self {
        case .viVN: return "VI"
        case .enUS: return "EN"
        case .jaJP: return "JA"
        case .koKR: return "KO"
        case .zhCN: return "ZH"
        case .frFR: return "FR"
        case .esES: return "ES"
        case .deDE: return "DE"
        }
    }

    public var displayName: String {
        switch self {
        case .viVN: return "Tiếng Việt (vi-VN)"
        case .enUS: return "English (en-US)"
        case .jaJP: return "日本語 (ja-JP)"
        case .koKR: return "한국어 (ko-KR)"
        case .zhCN: return "中文 (zh-CN)"
        case .frFR: return "Français (fr-FR)"
        case .esES: return "Español (es-ES)"
        case .deDE: return "Deutsch (de-DE)"
        }
    }

    public static func resolve(_ raw: String) -> TeleprompterSpeechLocale {
        TeleprompterSpeechLocale(rawValue: raw) ?? .viVN
    }
}

/// Captures passive microphone audio (never enabling VPIO/AGC or exclusive capture,
/// and reusing the shared main-session mic feed whenever already active) to emit
/// real-time speech transcripts for the Teleprompter word aligner.
@MainActor
public final class TeleprompterVoiceTracker {
    public var onTranscript: ((String, Bool) -> Void)?
    public var onAudioActivity: ((Float) -> Void)?
    public var onError: ((String?) -> Void)?
    public var onRunningChange: ((Bool) -> Void)?

    private var isActive = false
    private var currentEngine: TeleprompterVoiceEngine = .apple
    private var currentLocaleID: String = "vi-VN"
    private var currentAPIKey: String = ""
    private var currentTranslateModel: String = "models/gemini-4-live-translate"
    private var currentAppLanguage: AppLanguage = .vietnamese
    private var usingExternalMicFeed = false

    private var startSequence: UInt64 = 0
    private var appleForceOnlineFallback = false
    private var appleConsecutiveFailures = 0
    private var appleTaskStartedAt: CFAbsoluteTime = 0
    private var appleReceivedResultInTask = false
    private var appleRetryTask: Task<Void, Never>?

    // Thread-safe audio consumer sink shared cleanly with AVAudioEngine / SystemAudioCapture queues
    private final class SharedAudioSink: @unchecked Sendable {
        private let lock = NSLock()
        private var acceptingExternalAudio = false
        private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
        private var geminiClient: LiveTranslateClient?
        private var lastActivityDispatchAt: CFAbsoluteTime = 0
        private let geminiChunker = AudioChunkerAndVAD(
            chunkByteSize: 3200,
            rmsThreshold: 0.004,
            hangoverChunks: 15,
            preRollChunks: 2
        )
        private let pcm16kFloatFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!

        func setAcceptingExternalAudio(_ value: Bool) {
            lock.withLock {
                acceptingExternalAudio = value
            }
        }

        func isAcceptingExternalAudio() -> Bool {
            lock.withLock {
                acceptingExternalAudio
            }
        }

        func swapRecognitionRequest(
            _ next: SFSpeechAudioBufferRecognitionRequest?
        ) -> SFSpeechAudioBufferRecognitionRequest? {
            lock.withLock {
                let prev = recognitionRequest
                recognitionRequest = next
                return prev
            }
        }

        func setGeminiClient(_ client: LiveTranslateClient?) -> LiveTranslateClient? {
            lock.withLock {
                let prev = geminiClient
                geminiClient = client
                geminiChunker.reset()
                return prev
            }
        }

        func resetAll() -> (SFSpeechAudioBufferRecognitionRequest?, LiveTranslateClient?) {
            lock.withLock {
                acceptingExternalAudio = false
                let req = recognitionRequest
                recognitionRequest = nil
                let client = geminiClient
                geminiClient = nil
                geminiChunker.reset()
                return (req, client)
            }
        }

        func shouldEmitActivity(now: CFAbsoluteTime, minInterval: CFAbsoluteTime = 0.08) -> Bool {
            lock.withLock {
                guard now - lastActivityDispatchAt >= minInterval else { return false }
                lastActivityDispatchAt = now
                return true
            }
        }

        func ingestPCM16k(_ pcm16Data: Data) {
            let sampleCount = pcm16Data.count / 2
            guard sampleCount > 0 else { return }

            let (activeReq, activeClient, pendingChunks): (
                SFSpeechAudioBufferRecognitionRequest?,
                LiveTranslateClient?,
                [Data]
            ) = lock.withLock {
                var chunks: [Data] = []
                if geminiClient != nil {
                    chunks = geminiChunker.append(pcm16Data: pcm16Data, enableSilenceGate: true).map(\.chunk)
                }
                return (recognitionRequest, geminiClient, chunks)
            }

            if let activeReq,
               let buffer = AVAudioPCMBuffer(
                   pcmFormat: pcm16kFloatFormat,
                   frameCapacity: AVAudioFrameCount(sampleCount)
               ),
               let dst = buffer.floatChannelData?[0] {
                buffer.frameLength = AVAudioFrameCount(sampleCount)
                pcm16Data.withUnsafeBytes { rawBuffer in
                    let bytes = rawBuffer.bindMemory(to: UInt8.self)
                    for i in 0..<sampleCount {
                        let lo = UInt16(bytes[i * 2])
                        let hi = UInt16(bytes[i * 2 + 1]) << 8
                        let s = Int16(bitPattern: lo | hi)
                        dst[i] = Float(s) / 32768.0
                    }
                }
                activeReq.append(buffer)
            }

            if let activeClient {
                for chunk in pendingChunks {
                    activeClient.sendAudioChunk(chunk)
                }
            }
        }
    }

    private let audioSink = SharedAudioSink()
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var recycleTimerTask: Task<Void, Never>?
    private var taskGeneration: UInt64 = 0

    public init() {}

    public func start(
        engine: TeleprompterVoiceEngine,
        localeIdentifier: String,
        apiKey: String,
        translateModel: String,
        useExternalMicFeed: Bool,
        appLanguage: AppLanguage
    ) async -> Bool {
        teardown(notifyStopped: false)
        startSequence &+= 1
        let seq = startSequence

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if engine == .gemini && trimmedKey.isEmpty {
            onError?(appLanguage.text(
                "Bám giọng bằng Gemini Live cần có Gemini API Key trong Cài đặt.",
                "Gemini Live voice tracking requires a Gemini API Key in Settings."
            ))
            return false
        }

        if engine == .apple {
            let speechStatus = await Self.requestSpeechAuthorizationIfNeeded()
            guard !Task.isCancelled, startSequence == seq else { return false }
            guard speechStatus == .authorized else {
                onError?(appLanguage.text(
                    "Bám giọng nói cần quyền Speech Recognition trong System Settings > Privacy & Security.",
                    "Voice track requires Speech Recognition permission in System Settings."
                ))
                return false
            }
        }

        if !useExternalMicFeed {
            let micGranted = await SystemAudioCapture.requestMicrophonePermissionIfNeeded()
            guard !Task.isCancelled, startSequence == seq else { return false }
            guard micGranted else {
                onError?(appLanguage.text(
                    "Bám giọng nói cần quyền Microphone trong System Settings > Privacy & Security.",
                    "Voice track requires Microphone permission in System Settings."
                ))
                return false
            }
        }

        guard !Task.isCancelled, startSequence == seq else { return false }

        self.currentEngine = engine
        self.currentLocaleID = localeIdentifier
        self.currentAPIKey = trimmedKey
        self.currentTranslateModel = translateModel
        self.currentAppLanguage = appLanguage
        self.usingExternalMicFeed = useExternalMicFeed
        self.appleForceOnlineFallback = false
        self.appleConsecutiveFailures = 0
        self.appleTaskStartedAt = 0
        self.appleReceivedResultInTask = false
        self.isActive = true
        self.onError?(nil)

        audioSink.setAcceptingExternalAudio(useExternalMicFeed)

        switch engine {
        case .apple:
            guard startAppleRecognitionSession(appLanguage: appLanguage) else {
                teardown(notifyStopped: true)
                return false
            }
            if !useExternalMicFeed {
                do {
                    try startPassiveMicrophoneTap()
                } catch {
                    onError?(error.localizedDescription)
                    teardown(notifyStopped: true)
                    return false
                }
            }
            scheduleAppleSessionRecycler()

        case .gemini:
            startGeminiTranscriptSession()
            if !useExternalMicFeed {
                do {
                    try startPassiveMicrophoneTap()
                } catch {
                    onError?(error.localizedDescription)
                    teardown(notifyStopped: true)
                    return false
                }
            }
        }

        onRunningChange?(true)
        return true
    }

    public func switchExternalMicMode(useExternalMicFeed: Bool) {
        guard isActive, usingExternalMicFeed != useExternalMicFeed else { return }
        usingExternalMicFeed = useExternalMicFeed
        audioSink.setAcceptingExternalAudio(useExternalMicFeed)
        if useExternalMicFeed {
            stopPassiveMicrophoneTap()
        } else {
            do {
                try startPassiveMicrophoneTap()
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    /// Thread-safe ingestion of 16kHz mono Int16 PCM chunks from `SystemAudioCapture.onRawMicPCM16k`.
    nonisolated public func feedExternalPCM16k(_ pcm16Data: Data) {
        guard audioSink.isAcceptingExternalAudio() else { return }

        let rms = PCMConverter.normalizedRMS(pcm16Data: pcm16Data)
        dispatchActivityThrottled(rms)
        audioSink.ingestPCM16k(pcm16Data)
    }

    public func stop() {
        teardown(notifyStopped: true)
    }

    private func teardown(notifyStopped: Bool) {
        let wasActive = isActive
        isActive = false
        startSequence &+= 1
        taskGeneration &+= 1

        recycleTimerTask?.cancel()
        recycleTimerTask = nil
        appleRetryTask?.cancel()
        appleRetryTask = nil

        stopPassiveMicrophoneTap()

        let (req, gClient) = audioSink.resetAll()
        let task = recognitionTask
        recognitionTask = nil

        req?.endAudio()
        task?.cancel()
        speechRecognizer = nil
        gClient?.disconnect()

        onAudioActivity?(0)
        if notifyStopped && wasActive {
            onRunningChange?(false)
        }
    }

    nonisolated private static func requestSpeechAuthorizationIfNeeded() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined {
            return current
        }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func startAppleRecognitionSession(appLanguage: AppLanguage) -> Bool {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: currentLocaleID))
            ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable else {
            onError?(appLanguage.text(
                "Bộ nhận dạng giọng nói Apple hiện không khả dụng trên máy.",
                "Apple Speech Recognition is currently unavailable."
            ))
            return false
        }

        self.speechRecognizer = recognizer
        openNextAppleRecognitionTask(with: recognizer)
        return true
    }

    private func openNextAppleRecognitionTask(with recognizer: SFSpeechRecognizer) {
        guard isActive, currentEngine == .apple else { return }

        appleRetryTask?.cancel()
        appleRetryTask = nil

        taskGeneration &+= 1
        let gen = taskGeneration
        let usedOnDevice = recognizer.supportsOnDeviceRecognition && !appleForceOnlineFallback
        appleTaskStartedAt = CFAbsoluteTimeGetCurrent()
        appleReceivedResultInTask = false

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if usedOnDevice {
            request.requiresOnDeviceRecognition = true
        }

        let oldRequest = audioSink.swapRecognitionRequest(request)
        let oldTask = recognitionTask
        recognitionTask = nil

        oldRequest?.endAudio()
        oldTask?.cancel()

        let task = Self.makeAppleRecognitionTask(
            recognizer: recognizer,
            request: request,
            onResult: { [weak self] text, isFinal in
                Task { @MainActor [weak self] in
                    guard let self, self.isActive, self.taskGeneration == gen else { return }
                    if !text.isEmpty {
                        self.appleReceivedResultInTask = true
                        self.appleConsecutiveFailures = 0
                        self.onTranscript?(text, true)
                    }
                    if isFinal, self.currentEngine == .apple, let activeRecognizer = self.speechRecognizer {
                        self.scheduleAppleTaskRestart(with: activeRecognizer, delayNanoseconds: 100_000_000)
                    }
                }
            },
            onFailure: { [weak self] nsErr in
                // Ignore expected cancellation when recycling tasks
                if nsErr.domain == "kLSRErrorDomain" && (nsErr.code == 301 || nsErr.code == 216) {
                    return
                }
                Task { @MainActor [weak self] in
                    guard let self, self.isActive, self.taskGeneration == gen, self.currentEngine == .apple else { return }
                    self.handleAppleRecognitionFailure(nsErr, usedOnDevice: usedOnDevice)
                }
            }
        )

        if taskGeneration == gen && isActive {
            recognitionTask = task
        } else {
            task.cancel()
        }
    }

    nonisolated private static func makeAppleRecognitionTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        onResult: @escaping @Sendable (String, Bool) -> Void,
        onFailure: @escaping @Sendable (NSError) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            if let result {
                onResult(result.bestTranscription.formattedString, result.isFinal)
                return
            }
            if let error {
                onFailure(error as NSError)
            }
        }
    }

    private func handleAppleRecognitionFailure(_ nsErr: NSError, usedOnDevice: Bool) {
        guard let activeRecognizer = speechRecognizer else { return }

        let elapsed = CFAbsoluteTimeGetCurrent() - appleTaskStartedAt
        let isNormalSilenceTimeout = (nsErr.domain == "kAFAssistantErrorDomain" && nsErr.code == 1110)
            || appleReceivedResultInTask
            || elapsed >= 3.0

        if isNormalSilenceTimeout {
            appleConsecutiveFailures = 0
            scheduleAppleTaskRestart(with: activeRecognizer, delayNanoseconds: 250_000_000)
            return
        }

        if usedOnDevice {
            appleForceOnlineFallback = true
            scheduleAppleTaskRestart(with: activeRecognizer, delayNanoseconds: 250_000_000)
            return
        }

        appleConsecutiveFailures += 1
        if appleConsecutiveFailures >= 3 {
            let detail = nsErr.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            let msg = currentAppLanguage.text(
                "Không thể khởi chạy nhận diện giọng nói Apple (\(detail)). Hãy kiểm tra Dictation / Speech Recognition hoặc chuyển sang Gemini Live (Song ngữ).",
                "Apple Speech Recognition failed to start (\(detail)). Check Dictation / Speech Recognition permissions or switch to Gemini Live (Bilingual)."
            )
            onError?(msg)
            teardown(notifyStopped: true)
            return
        }

        let backoffNs: UInt64 = appleConsecutiveFailures == 1 ? 400_000_000 : 800_000_000
        scheduleAppleTaskRestart(with: activeRecognizer, delayNanoseconds: backoffNs)
    }

    private func scheduleAppleTaskRestart(with recognizer: SFSpeechRecognizer, delayNanoseconds: UInt64) {
        appleRetryTask?.cancel()
        let gen = taskGeneration
        appleRetryTask = Task { @MainActor [weak self] in
            if delayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: delayNanoseconds)
            }
            guard !Task.isCancelled, let self, self.isActive, self.currentEngine == .apple, self.taskGeneration == gen else {
                return
            }
            if let activeRecognizer = self.speechRecognizer {
                self.openNextAppleRecognitionTask(with: activeRecognizer)
            } else {
                self.openNextAppleRecognitionTask(with: recognizer)
            }
        }
    }

    private func scheduleAppleSessionRecycler() {
        recycleTimerTask?.cancel()
        recycleTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 48_000_000_000)
                guard !Task.isCancelled, let self, self.isActive, self.currentEngine == .apple else {
                    break
                }
                if let recognizer = self.speechRecognizer {
                    self.openNextAppleRecognitionTask(with: recognizer)
                }
            }
        }
    }

    private func startGeminiTranscriptSession() {
        let client = LiveTranslateClient()
        client.onInputTranscript = { [weak self] chunk in
            guard let self, self.isActive else { return }
            self.onTranscript?(chunk, false)
        }
        client.onStateChange = { [weak self] state in
            guard let self, self.isActive else { return }
            if case let .error(msg) = state {
                self.onError?(msg)
                self.teardown(notifyStopped: true)
            }
        }

        let targetLang = String(currentLocaleID.prefix(2)).lowercased()
        client.connect(
            apiKey: currentAPIKey,
            model: currentTranslateModel,
            targetLanguageCode: targetLang.isEmpty ? "vi" : targetLang,
            translationDomainID: TranslationDomain.defaultID,
            glossary: "",
            enableTranslationOutput: false
        )

        let prevClient = audioSink.setGeminiClient(client)
        prevClient?.disconnect()
    }

    private func startPassiveMicrophoneTap() throws {
        stopPassiveMicrophoneTap()

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let sink = audioSink

        try Self.installPassiveTap(on: inputNode, sink: sink) { [weak self] rms in
            self?.dispatchActivityThrottled(rms)
        }

        engine.prepare()
        do {
            try engine.start()
            self.audioEngine = engine
        } catch {
            inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    nonisolated private static func installPassiveTap(
        on inputNode: AVAudioInputNode,
        sink: SharedAudioSink,
        onActivity: @escaping @Sendable (Float) -> Void
    ) throws {
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(
                domain: "TeleprompterVoiceTracker",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No available microphone input device."]
            )
        }

        // Passive read-only tap with format: nil so hardware/Bluetooth sample-rate transitions never mismatch.
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            let channelCount = Int(buffer.format.channelCount)
            let frameLength = Int(buffer.frameLength)
            guard channelCount > 0, frameLength > 0 else { return }

            var channels: [[Float]] = []
            channels.reserveCapacity(channelCount)

            if let floatData = buffer.floatChannelData {
                for c in 0..<channelCount {
                    let ptr = floatData[c]
                    channels.append(Array(UnsafeBufferPointer(start: ptr, count: frameLength)))
                }
            } else if let int16Data = buffer.int16ChannelData {
                for c in 0..<channelCount {
                    let ptr = int16Data[c]
                    var floats = [Float](repeating: 0, count: frameLength)
                    for i in 0..<frameLength {
                        floats[i] = Float(ptr[i]) / 32768.0
                    }
                    channels.append(floats)
                }
            } else {
                return
            }

            let pcm16k = PCMConverter.convertToPCM16kMono(
                floatChannels: channels,
                sourceSampleRate: buffer.format.sampleRate
            )
            guard !pcm16k.isEmpty else { return }

            let rms = PCMConverter.normalizedRMS(pcm16Data: pcm16k)
            onActivity(rms)
            sink.ingestPCM16k(pcm16k)
        }
    }

    private func stopPassiveMicrophoneTap() {
        if let engine = audioEngine {
            audioEngine = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    nonisolated private func dispatchActivityThrottled(_ rms: Float) {
        let now = CFAbsoluteTimeGetCurrent()
        guard audioSink.shouldEmitActivity(now: now) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isActive else { return }
            self.onAudioActivity?(rms)
        }
    }
}
