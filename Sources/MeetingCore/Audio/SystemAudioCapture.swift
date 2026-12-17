import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreMedia

public final class SystemAudioCapture: NSObject, @unchecked Sendable {
    public var onPCMChunk: ((Data) -> Void)?
    public var onRawMicPCM16k: ((Data) -> Void)?
    public var onAudioLevel: ((Float) -> Void)?
    public var onError: ((String) -> Void)?
    public var onUnexpectedStop: ((String) -> Void)?

    private let sampleQueue = DispatchQueue(label: "com.meetinglivetranslator.audio.sample", qos: .userInteractive)
    private let micLock = NSLock()
    private var stream: SCStream?
    private var audioEngine: AVAudioEngine?
    private let chunker = AudioChunkerAndVAD()
    private let mixer = DualChannelPCMMixer()

    private var silenceGateEnabled: Bool = true
    private var isCapturing: Bool = false
    private var captureGeneration: UInt64 = 0
    private var lastAudioLevelDispatchAt: CFAbsoluteTime = 0

    private static let preferredMeetingBundleIDs: Set<String> = [
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.apple.Safari",
        "org.mozilla.firefox",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "us.zoom.xos",
        "com.microsoft.teams2",
        "com.microsoft.teams",
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.cisco.webexmeetingsapp"
    ]

    public func fetchAvailableSources() async throws -> [AudioSourceOption] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let currentPID = ProcessInfo.processInfo.processIdentifier

        let apps = content.applications.compactMap { app -> (AudioSourceOption, Bool)? in
            guard app.processID != currentPID else { return nil }
            let name = app.applicationName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            let bundleID = app.bundleIdentifier
            let isPreferred = Self.preferredMeetingBundleIDs.contains(bundleID)
            return (.application(bundleID: bundleID, name: name, pid: app.processID), isPreferred)
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 {
                return lhs.1 && !rhs.1
            }
            return lhs.0.displayName.localizedCaseInsensitiveCompare(rhs.0.displayName) == .orderedAscending
        }
        .map(\.0)

        return [.systemAll] + apps
    }

    public func start(
        source: AudioSourceOption,
        captureMicrophone: Bool,
        enableSilenceGate: Bool
    ) async throws {
        await stop()

        captureGeneration &+= 1
        let generation = captureGeneration
        self.silenceGateEnabled = enableSilenceGate
        self.chunker.reset()
        self.mixer.reset()
        self.lastAudioLevelDispatchAt = 0
        self.isCapturing = true

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw NSError(
                domain: "SystemAudioCapture",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy màn hình để khởi tạo ScreenCaptureKit."]
            )
        }

        let filter: SCContentFilter
        switch source {
        case .systemAll:
            filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        case let .application(bundleID, name, pid):
            if let matchedApp = content.applications.first(where: { $0.processID == pid })
                ?? content.applications.first(where: { $0.bundleIdentifier == bundleID }) {
                filter = SCContentFilter(display: display, including: [matchedApp], exceptingWindows: [])
            } else {
                throw NSError(
                    domain: "SystemAudioCapture",
                    code: -2,
                    userInfo: [NSLocalizedDescriptionKey: "Ứng dụng '\(name)' đã đóng hoặc không tìm thấy."]
                )
            }
        }

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 16_000
        config.channelCount = 1
        // Minimal dummy video stream to satisfy ScreenCaptureKit without burning CPU
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        config.showsCursor = false

        let newStream = SCStream(filter: filter, configuration: config, delegate: self)
        try newStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: sampleQueue)
        try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: sampleQueue)

        try await newStream.startCapture()
        guard captureGeneration == generation, isCapturing else {
            try? await newStream.stopCapture()
            return
        }
        self.stream = newStream

        if captureMicrophone {
            try setMicrophoneEnabled(true)
        }
    }

    public static func requestMicrophonePermissionIfNeeded() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    public func setMicrophoneEnabled(_ enabled: Bool) throws {
        if !enabled {
            stopMicrophoneCapture()
            sampleQueue.async { [weak self] in
                self?.mixer.clearMic()
            }
            return
        }

        guard isCapturing else { return }
        sampleQueue.async { [weak self] in
            self?.mixer.clearMic()
        }
        try startMicrophoneCapture()
    }

    public func stop() async {
        captureGeneration &+= 1
        isCapturing = false
        stopMicrophoneCapture()

        if let activeStream = stream {
            stream = nil
            try? await activeStream.stopCapture()
        }
        chunker.reset()
        mixer.reset()
        lastAudioLevelDispatchAt = 0
        DispatchQueue.main.async { [weak self] in
            self?.onAudioLevel?(0)
        }
    }

    private func emitAudioLevelThrottled(_ rms: Float) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastAudioLevelDispatchAt >= 0.066 else { return }
        lastAudioLevelDispatchAt = now
        DispatchQueue.main.async { [weak self] in
            self?.onAudioLevel?(rms)
        }
    }

    public func updateSilenceGate(_ enabled: Bool) {
        sampleQueue.async { [weak self] in
            self?.silenceGateEnabled = enabled
        }
    }

    private func startMicrophoneCapture() throws {
        micLock.lock()
        defer { micLock.unlock() }

        if audioEngine != nil {
            return
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(
                domain: "SystemAudioCapture",
                code: -3,
                userInfo: [NSLocalizedDescriptionKey: "Không tìm thấy thiết bị Microphone khả dụng."]
            )
        }

        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self, self.isCapturing else { return }
            guard let floatData = buffer.floatChannelData else { return }
            let channelCount = Int(buffer.format.channelCount)
            let frameLength = Int(buffer.frameLength)
            guard frameLength > 0 else { return }

            var channels: [[Float]] = []
            channels.reserveCapacity(channelCount)
            for c in 0..<channelCount {
                let ptr = floatData[c]
                channels.append(Array(UnsafeBufferPointer(start: ptr, count: frameLength)))
            }

            let pcmData = PCMConverter.convertToPCM16kMono(
                floatChannels: channels,
                sourceSampleRate: buffer.format.sampleRate
            )

            self.sampleQueue.async {
                guard self.isCapturing else { return }
                self.onRawMicPCM16k?(pcmData)
                let micRMS = PCMConverter.normalizedRMS(pcm16Data: pcmData)
                if micRMS > 0.002 {
                    self.emitAudioLevelThrottled(micRMS)
                }
                let mixedFrames = self.mixer.appendMicPCM(pcmData)
                for frame in mixedFrames {
                    let chunks = self.chunker.append(pcm16Data: frame, enableSilenceGate: self.silenceGateEnabled)
                    for item in chunks {
                        self.onPCMChunk?(item.chunk)
                    }
                }
            }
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

    private func stopMicrophoneCapture() {
        micLock.lock()
        let engine = audioEngine
        audioEngine = nil
        micLock.unlock()

        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }
}

extension SystemAudioCapture: SCStreamOutput, SCStreamDelegate {
    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard isCapturing else { return }
        if type == .screen {
            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
               let statusRaw = attachments.first?[.status] as? Int,
               let status = SCFrameStatus(rawValue: statusRaw),
               status == .stopped {
                handleUnexpectedStreamStop(
                    for: stream,
                    reason: "Luồng thu âm tạm dừng do màn hình khóa hoặc máy sleep."
                )
            }
            return
        }
        guard type == .audio else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        guard let pcmData = PCMConverter.sampleBufferToPCM16kMono(sampleBuffer) else {
            return
        }

        let instantRMS = PCMConverter.normalizedRMS(pcm16Data: pcmData)
        emitAudioLevelThrottled(instantRMS)

        let mixedFrames = mixer.appendSystemPCM(pcmData)
        for frame in mixedFrames {
            let chunks = chunker.append(pcm16Data: frame, enableSilenceGate: silenceGateEnabled)
            for item in chunks {
                onPCMChunk?(item.chunk)
            }
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        handleUnexpectedStreamStop(for: stream, reason: error.localizedDescription)
    }

    private func handleUnexpectedStreamStop(for failedStream: SCStream, reason: String) {
        guard isCapturing || stream === failedStream else { return }
        captureGeneration &+= 1
        isCapturing = false
        if stream === failedStream {
            stream = nil
        }
        stopMicrophoneCapture()
        chunker.reset()
        mixer.reset()
        lastAudioLevelDispatchAt = 0

        DispatchQueue.main.async { [weak self] in
            self?.onAudioLevel?(0)
            self?.onUnexpectedStop?(reason)
        }
    }
}
