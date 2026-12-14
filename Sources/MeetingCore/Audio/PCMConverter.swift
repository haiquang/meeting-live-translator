import Foundation
import CoreMedia
import AudioToolbox

public enum PCMConverter {
    public static let targetSampleRate: Double = 16_000.0

    /// Converts multi-channel floating-point samples at `sourceSampleRate` to
    /// 16kHz mono 16-bit little-endian signed PCM (`audio/pcm;rate=16000`).
    public static func convertToPCM16kMono(
        floatChannels: [[Float]],
        sourceSampleRate: Double
    ) -> Data {
        guard !floatChannels.isEmpty, sourceSampleRate > 0 else {
            return Data()
        }

        let frameCount = floatChannels.map(\.count).min() ?? 0
        guard frameCount > 0 else { return Data() }

        let channelCount = Float(floatChannels.count)
        var mono = [Float](repeating: 0, count: frameCount)

        if floatChannels.count == 1 {
            mono = floatChannels[0]
        } else {
            for i in 0..<frameCount {
                var sum: Float = 0
                for c in 0..<floatChannels.count {
                    sum += floatChannels[c][i]
                }
                mono[i] = sum / channelCount
            }
        }

        let resampled: [Float]
        if abs(sourceSampleRate - targetSampleRate) < 1.0 {
            resampled = mono
        } else if sourceSampleRate > targetSampleRate {
            // Anti-aliased bin averaging across each decimation window to preserve speech clarity
            let ratio = sourceSampleRate / targetSampleRate
            let outCount = max(1, Int((Double(frameCount) / ratio).rounded(.down)))
            var output = [Float](repeating: 0, count: outCount)
            for outIdx in 0..<outCount {
                let startPos = Double(outIdx) * ratio
                let endPos = min(Double(frameCount), Double(outIdx + 1) * ratio)
                let startIdx = min(Int(startPos.rounded(.down)), frameCount - 1)
                let endIdx = max(startIdx + 1, min(Int(endPos.rounded(.up)), frameCount))
                var sum: Float = 0
                for srcIdx in startIdx..<endIdx {
                    sum += mono[srcIdx]
                }
                output[outIdx] = sum / Float(endIdx - startIdx)
            }
            resampled = output
        } else {
            let ratio = sourceSampleRate / targetSampleRate
            let outCount = max(1, Int((Double(frameCount) / ratio).rounded(.down)))
            var output = [Float](repeating: 0, count: outCount)
            for outIdx in 0..<outCount {
                let srcPos = Double(outIdx) * ratio
                let idx0 = min(Int(srcPos), frameCount - 1)
                let idx1 = min(idx0 + 1, frameCount - 1)
                let frac = Float(srcPos - Double(idx0))
                output[outIdx] = mono[idx0] * (1.0 - frac) + mono[idx1] * frac
            }
            resampled = output
        }

        var pcmData = Data(capacity: resampled.count * 2)
        for sample in resampled {
            let clamped = max(-1.0 as Float, min(1.0 as Float, sample))
            let scaled = Int16((clamped * 32767.0).rounded())
            var le = scaled.littleEndian
            withUnsafeBytes(of: &le) { pcmData.append(contentsOf: $0) }
        }
        return pcmData
    }

    /// Safely extracts per-channel Float32 samples and sample rate from a CMSampleBuffer
    /// (handling both planar/non-interleaved and interleaved Float32/Int16 formats).
    public static func extractFloatChannels(from sampleBuffer: CMSampleBuffer) -> (channels: [[Float]], sampleRate: Double)? {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription) else {
            return nil
        }

        let asbd = asbdPtr.pointee
        let sampleRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 48_000.0
        let channelCount = max(1, Int(asbd.mChannelsPerFrame))
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let bitsPerChannel = Int(asbd.mBitsPerChannel)

        let expectedBufferCount = isNonInterleaved ? channelCount : 1
        let bufferList = AudioBufferList.allocate(maximumBuffers: expectedBufferCount)
        defer {
            free(bufferList.unsafeMutablePointer)
        }

        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: bufferList.unsafeMutablePointer,
            bufferListSize: AudioBufferList.sizeInBytes(maximumBuffers: expectedBufferCount),
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: UInt32(kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment),
            blockBufferOut: &blockBuffer
        )

        guard status == noErr else {
            return nil
        }

        let buffers = UnsafeMutableAudioBufferListPointer(bufferList.unsafeMutablePointer)
        guard !buffers.isEmpty else { return nil }

        if isNonInterleaved {
            var channels: [[Float]] = []
            channels.reserveCapacity(buffers.count)
            for audioBuffer in buffers {
                guard let mData = audioBuffer.mData, audioBuffer.mDataByteSize > 0 else { continue }
                if isFloat && bitsPerChannel == 32 {
                    let count = Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
                    let ptr = mData.assumingMemoryBound(to: Float.self)
                    channels.append(Array(UnsafeBufferPointer(start: ptr, count: count)))
                } else if !isFloat && bitsPerChannel == 16 {
                    let count = Int(audioBuffer.mDataByteSize) / MemoryLayout<Int16>.size
                    let ptr = mData.assumingMemoryBound(to: Int16.self)
                    var floats = [Float](repeating: 0, count: count)
                    for i in 0..<count {
                        floats[i] = Float(ptr[i]) / 32768.0
                    }
                    channels.append(floats)
                }
            }
            guard !channels.isEmpty else { return nil }
            return (channels, sampleRate)
        } else {
            let audioBuffer = buffers[0]
            guard let mData = audioBuffer.mData, audioBuffer.mDataByteSize > 0 else { return nil }

            var channels = Array(repeating: [Float](), count: channelCount)
            if isFloat && bitsPerChannel == 32 {
                let totalSamples = Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
                let frameCount = totalSamples / channelCount
                let ptr = mData.assumingMemoryBound(to: Float.self)
                for c in 0..<channelCount {
                    channels[c].reserveCapacity(frameCount)
                }
                for f in 0..<frameCount {
                    let base = f * channelCount
                    for c in 0..<channelCount {
                        channels[c].append(ptr[base + c])
                    }
                }
            } else if !isFloat && bitsPerChannel == 16 {
                let totalSamples = Int(audioBuffer.mDataByteSize) / MemoryLayout<Int16>.size
                let frameCount = totalSamples / channelCount
                let ptr = mData.assumingMemoryBound(to: Int16.self)
                for c in 0..<channelCount {
                    channels[c].reserveCapacity(frameCount)
                }
                for f in 0..<frameCount {
                    let base = f * channelCount
                    for c in 0..<channelCount {
                        channels[c].append(Float(ptr[base + c]) / 32768.0)
                    }
                }
            } else {
                return nil
            }
            return (channels, sampleRate)
        }
    }

    public static func sampleBufferToPCM16kMono(_ sampleBuffer: CMSampleBuffer) -> Data? {
        guard let extracted = extractFloatChannels(from: sampleBuffer) else {
            return nil
        }
        let data = convertToPCM16kMono(floatChannels: extracted.channels, sourceSampleRate: extracted.sampleRate)
        return data.isEmpty ? nil : data
    }

    /// Computes normalized RMS [0.0, 1.0] for 16-bit little-endian PCM data.
    public static func normalizedRMS(pcm16Data: Data) -> Float {
        let sampleCount = pcm16Data.count / 2
        guard sampleCount > 0 else { return 0 }

        var sumSquares: Double = 0
        pcm16Data.withUnsafeBytes { rawBuffer in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            for i in 0..<sampleCount {
                let low = UInt16(bytes[i * 2])
                let high = UInt16(bytes[i * 2 + 1]) << 8
                let sample = Int16(bitPattern: low | high)
                let normalized = Double(sample) / 32768.0
                sumSquares += normalized * normalized
            }
        }
        let rms = sqrt(sumSquares / Double(sampleCount))
        return Float(min(1.0, max(0.0, rms)))
    }
}

/// Buffers raw 16kHz mono Int16 PCM into fixed-size chunks (default 100ms = 3200 bytes)
/// and applies optional RMS silence gating with pre-roll (300ms) + hangover (2.0s)
/// so word onsets and sentence boundaries stay intact while saving Free Tier TPM.
public final class AudioChunkerAndVAD {
    public let chunkByteSize: Int
    public let rmsThreshold: Float
    public let hangoverChunks: Int
    public let preRollChunks: Int

    private var buffer = Data()
    private var preRollBuffer: [Data] = []
    private var remainingHangover = 0

    /// 16kHz * 1ch * 2 bytes * 0.1s = 3200 bytes
    public init(
        chunkByteSize: Int = 3200,
        rmsThreshold: Float = 0.004,
        hangoverChunks: Int = 20,
        preRollChunks: Int = 3
    ) {
        self.chunkByteSize = chunkByteSize
        self.rmsThreshold = rmsThreshold
        self.hangoverChunks = hangoverChunks
        self.preRollChunks = preRollChunks
    }

    public func append(pcm16Data: Data, enableSilenceGate: Bool) -> [(chunk: Data, rms: Float)] {
        guard !pcm16Data.isEmpty else { return [] }
        buffer.append(pcm16Data)

        var output: [(chunk: Data, rms: Float)] = []
        while buffer.count >= chunkByteSize {
            let chunk = Data(buffer.prefix(chunkByteSize))
            buffer.removeFirst(chunkByteSize)

            let rms = PCMConverter.normalizedRMS(pcm16Data: chunk)
            if !enableSilenceGate {
                preRollBuffer.removeAll(keepingCapacity: false)
                output.append((chunk, rms))
                continue
            }

            if rms >= rmsThreshold {
                if remainingHangover == 0 && !preRollBuffer.isEmpty {
                    for preChunk in preRollBuffer {
                        let preRMS = PCMConverter.normalizedRMS(pcm16Data: preChunk)
                        output.append((preChunk, preRMS))
                    }
                    preRollBuffer.removeAll(keepingCapacity: false)
                }
                remainingHangover = hangoverChunks
                output.append((chunk, rms))
            } else if remainingHangover > 0 {
                remainingHangover -= 1
                output.append((chunk, rms))
            } else if preRollChunks > 0 {
                preRollBuffer.append(chunk)
                if preRollBuffer.count > preRollChunks {
                    preRollBuffer.removeFirst(preRollBuffer.count - preRollChunks)
                }
            }
        }
        return output
    }

    public func reset() {
        buffer.removeAll(keepingCapacity: false)
        preRollBuffer.removeAll(keepingCapacity: false)
        remainingHangover = 0
    }
}

/// Mixes system audio and microphone 16kHz mono PCM streams into a single 1.0x realtime
/// 100ms (1,600-sample / 3,200-byte) stream so enabling the mic never doubles the WebSocket bitrate.
public final class DualChannelPCMMixer {
    public let chunkSampleCount: Int
    public let maxBufferedSamples: Int
    public let systemSilenceFallbackSeconds: TimeInterval

    private var systemSamples: [Int16] = []
    private var micSamples: [Int16] = []
    private var lastSystemTimestamp: TimeInterval?

    public init(
        chunkSampleCount: Int = 1600,
        maxBufferedSamples: Int = 6400,
        systemSilenceFallbackSeconds: TimeInterval = 0.25
    ) {
        self.chunkSampleCount = max(1, chunkSampleCount)
        self.maxBufferedSamples = max(self.chunkSampleCount, maxBufferedSamples)
        self.systemSilenceFallbackSeconds = max(0.05, systemSilenceFallbackSeconds)
    }

    public func appendSystemPCM(_ pcm16Data: Data, timestamp: TimeInterval = CFAbsoluteTimeGetCurrent()) -> [Data] {
        Self.appendDecodedSamples(pcm16Data, into: &systemSamples, maxBufferedSamples: maxBufferedSamples)
        lastSystemTimestamp = timestamp

        var chunks: [Data] = []
        while systemSamples.count >= chunkSampleCount {
            let sysSlice = Array(systemSamples.prefix(chunkSampleCount))
            systemSamples.removeFirst(chunkSampleCount)

            let micCount = min(chunkSampleCount, micSamples.count)
            var mixed = sysSlice
            if micCount > 0 {
                for i in 0..<micCount {
                    mixed[i] = Int16(clamping: Int32(sysSlice[i]) + Int32(micSamples[i]))
                }
                micSamples.removeFirst(micCount)
            }
            chunks.append(Self.encodePCM16(mixed))
        }
        return chunks
    }

    public func appendMicPCM(_ pcm16Data: Data, timestamp: TimeInterval = CFAbsoluteTimeGetCurrent()) -> [Data] {
        Self.appendDecodedSamples(pcm16Data, into: &micSamples, maxBufferedSamples: maxBufferedSamples)

        let systemInactive = lastSystemTimestamp.map { (timestamp - $0) >= systemSilenceFallbackSeconds } ?? true
        guard systemInactive else {
            return []
        }

        var chunks: [Data] = []
        while micSamples.count >= chunkSampleCount {
            let micSlice = Array(micSamples.prefix(chunkSampleCount))
            micSamples.removeFirst(chunkSampleCount)
            chunks.append(Self.encodePCM16(micSlice))
        }
        return chunks
    }

    public func clearMic() {
        micSamples.removeAll(keepingCapacity: false)
    }

    public func reset() {
        systemSamples.removeAll(keepingCapacity: false)
        micSamples.removeAll(keepingCapacity: false)
        lastSystemTimestamp = nil
    }

    private static func appendDecodedSamples(
        _ data: Data,
        into target: inout [Int16],
        maxBufferedSamples: Int
    ) {
        let sampleCount = data.count / 2
        guard sampleCount > 0 else { return }
        target.reserveCapacity(target.count + sampleCount)
        data.withUnsafeBytes { rawBuffer in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            for i in 0..<sampleCount {
                let low = UInt16(bytes[i * 2])
                let high = UInt16(bytes[i * 2 + 1]) << 8
                target.append(Int16(bitPattern: low | high))
            }
        }
        if target.count > maxBufferedSamples {
            target.removeFirst(target.count - maxBufferedSamples)
        }
    }

    private static func encodePCM16(_ samples: [Int16]) -> Data {
        var data = Data(capacity: samples.count * 2)
        for sample in samples {
            var le = sample.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }
}
