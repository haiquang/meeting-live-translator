import Foundation

public enum SmoothTextTokenizer {
    /// Returns true for CJK Unified Ideographs, Hiragana, Katakana, Hangul, and Fullwidth ranges.
    public static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x3040...0x30FF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x4E00...0x9FFF).contains(v)
            || (0xAC00...0xD7AF).contains(v)
            || (0xFF00...0xFFEF).contains(v)
    }

    private static func isCJK(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains(where: isCJK)
    }

    private static func isCJKTrailingPunct(_ ch: Character) -> Bool {
        "、。！？；：，「」『』（）【】・…—".contains(ch)
    }

    /// Splits text into whole-word / CJK units (used for word-prefix preservation on Refiner replacements).
    public static func tokenize(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let chars = Array(text)
        var tokens: [String] = []
        tokens.reserveCapacity(max(1, chars.count / 4))
        var i = 0

        while i < chars.count {
            if chars[i].isWhitespace {
                var wsEnd = i + 1
                while wsEnd < chars.count && chars[wsEnd].isWhitespace {
                    wsEnd += 1
                }
                let ws = String(chars[i..<wsEnd])
                if !tokens.isEmpty {
                    tokens[tokens.count - 1] += ws
                } else {
                    tokens.append(ws)
                }
                i = wsEnd
                continue
            }

            if isCJK(chars[i]) {
                var end = i + 1
                if end < chars.count && isCJK(chars[end]) {
                    end += 1
                }
                while end < chars.count && isCJKTrailingPunct(chars[end]) {
                    end += 1
                }
                while end < chars.count && chars[end].isWhitespace {
                    end += 1
                }
                tokens.append(String(chars[i..<end]))
                i = end
                continue
            }

            var end = i + 1
            while end < chars.count && !chars[end].isWhitespace && !isCJK(chars[end]) {
                end += 1
            }
            while end < chars.count && chars[end].isWhitespace {
                end += 1
            }
            tokens.append(String(chars[i..<end]))
            i = end
        }

        return tokens
    }
}

public enum TranscriptParagraphSplitter {
    /// Splits overly long live transcript paragraphs into readable 3-5 line chunks (~190 chars on sentence end,
    /// or 340 chars on whitespace) to prevent 15+ line blocks from causing layout/scroll jumps.
    public static func splitIfNeeded(_ text: String) -> (completed: String, remainder: String?)? {
        let chars = Array(text)
        guard chars.count >= 190 else { return nil }

        for i in stride(from: chars.count - 1, through: 130, by: -1) {
            if ".!?。！？".contains(chars[i]) {
                let atEnd = (i == chars.count - 1)
                let followedBySpace = !atEnd && chars[i + 1].isWhitespace
                if atEnd || followedBySpace {
                    let completed = String(chars[0...i]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let remainder = i + 1 < chars.count
                        ? String(chars[(i + 1)..<chars.count]).trimmingCharacters(in: .whitespacesAndNewlines)
                        : ""
                    if !completed.isEmpty {
                        return (completed, remainder.isEmpty ? nil : remainder)
                    }
                }
            }
        }

        if chars.count >= 340 {
            let startScan = min(chars.count - 1, 300)
            for i in stride(from: startScan, through: 120, by: -1) {
                if chars[i].isWhitespace {
                    let completed = String(chars[0..<i]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let remainder = String(chars[(i + 1)..<chars.count]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !completed.isEmpty && !remainder.isEmpty {
                        return (completed, remainder)
                    }
                }
            }
        }

        return nil
    }
}

public struct SmoothTextPacer: Sendable, Equatable {
    public private(set) var targetText: String
    private var targetChars: [Character]
    private var stepEndOffsets: [Int]
    private var wordEndOffsets: [Int]
    public private(set) var displayedCharCount: Int
    public private(set) var carryMs: Double
    public private(set) var observedMsPerChar: Double?
    private var lastSyncAtMs: Double?

    public var isCaughtUp: Bool {
        displayedCharCount >= targetChars.count
    }

    public var displayedCount: Int {
        stepEndOffsets.reduce(0) { count, end in
            end <= displayedCharCount ? count + 1 : count
        }
    }

    public var displayedText: String {
        if displayedCharCount >= targetChars.count {
            return targetText
        }
        guard displayedCharCount > 0 else { return "" }
        return String(targetChars[0..<displayedCharCount])
    }

    public init(initialText: String = "", showImmediately: Bool = false) {
        let chars = Array(initialText)
        let words = SmoothTextTokenizer.tokenize(initialText)
        self.targetText = initialText
        self.targetChars = chars
        self.stepEndOffsets = Self.buildGraphemeStepOffsets(chars)
        self.wordEndOffsets = Self.buildTokenEndOffsets(words)
        self.displayedCharCount = showImmediately ? chars.count : 0
        self.carryMs = 0
        self.observedMsPerChar = nil
        self.lastSyncAtMs = nil
    }

    private static func buildTokenEndOffsets(_ tokens: [String]) -> [Int] {
        var offsets: [Int] = []
        offsets.reserveCapacity(tokens.count)
        var cursor = 0
        for tok in tokens {
            cursor += tok.count
            offsets.append(cursor)
        }
        return offsets
    }

    /// Groups each non-whitespace grapheme with trailing whitespace so reveal frames
    /// never burn a step on an invisible space character.
    public static func buildGraphemeStepOffsets(_ graphemes: [Character]) -> [Int] {
        guard !graphemes.isEmpty else { return [] }
        var offsets: [Int] = []
        offsets.reserveCapacity(graphemes.count)
        var i = 0

        while i < graphemes.count && graphemes[i].isWhitespace {
            i += 1
        }
        if i >= graphemes.count {
            return [graphemes.count]
        }

        while i < graphemes.count {
            var end = i + 1
            while end < graphemes.count && graphemes[end].isWhitespace {
                end += 1
            }
            offsets.append(end)
            i = end
        }
        return offsets
    }

    public static func adaptiveMsPerChar(
        backlog: Int,
        isFinal: Bool,
        observedMsPerChar: Double? = nil
    ) -> Double {
        guard backlog > 0 else { return 0 }
        if isFinal {
            return min(24.0, max(8.0, 360.0 / Double(max(1, backlog))))
        }

        let base: Double
        if backlog <= 12 { base = 52.0 }
        else if backlog <= 30 { base = 40.0 }
        else if backlog <= 60 { base = 28.0 }
        else if backlog <= 110 { base = 19.0 }
        else { base = max(8.0, 1500.0 / Double(backlog)) }

        if let observed = observedMsPerChar, observed.isFinite {
            if backlog <= 14 {
                return max(base, min(72.0, observed * 1.12))
            }
            if backlog <= 35 {
                return 0.5 * base + 0.5 * observed
            }
        }
        return base
    }

    public mutating func syncTarget(
        _ nextText: String,
        snap: Bool = false,
        smoothReplace: Bool = false,
        nowMs: Double? = nil
    ) {
        if nextText == targetText && !snap {
            return
        }

        let nextChars = Array(nextText)
        let nextSteps = Self.buildGraphemeStepOffsets(nextChars)
        let nextWords = Self.buildTokenEndOffsets(SmoothTextTokenizer.tokenize(nextText))

        let deltaChars = max(0, nextChars.count - targetChars.count)
        if !snap, deltaChars >= 4, let prevAt = lastSyncAtMs, let nowMs {
            let dt = nowMs - prevAt
            if dt >= 150.0 && dt <= 3500.0 {
                let sample = max(14.0, min(95.0, dt / Double(deltaChars)))
                observedMsPerChar = observedMsPerChar.map { $0 * 0.65 + sample * 0.35 } ?? sample
            }
        }
        if let nowMs {
            lastSyncAtMs = nowMs
        }

        if snap {
            targetText = nextText
            targetChars = nextChars
            stepEndOffsets = nextSteps
            wordEndOffsets = nextWords
            displayedCharCount = nextChars.count
            carryMs = 0
            return
        }

        if displayedCharCount <= 0 || targetText.isEmpty {
            targetText = nextText
            targetChars = nextChars
            stepEndOffsets = nextSteps
            wordEndOffsets = nextWords
            displayedCharCount = 0
            if !nextChars.isEmpty {
                carryMs = max(carryMs, 80.0)
            }
            return
        }

        let prevDisplayedChars = Array(targetChars[0..<displayedCharCount])
        let prevDisplayed = String(prevDisplayedChars)
        let prevTrimmed = prevDisplayed.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        let prevTrimmedLen = prevTrimmed.count

        let limit = min(prevDisplayedChars.count, nextChars.count)
        var commonChars = 0
        while commonChars < limit && prevDisplayedChars[commonChars] == nextChars[commonChars] {
            commonChars += 1
        }

        // Prefix shrink (e.g. paragraph splitter trimmed trailing remainder cleanly)
        if commonChars == nextChars.count && nextChars.count < displayedCharCount {
            targetText = nextText
            targetChars = nextChars
            stepEndOffsets = nextSteps
            wordEndOffsets = nextWords
            displayedCharCount = nextChars.count
            carryMs = 0
            return
        }

        // Preserve displayed character offset as long as the already-displayed content
        // (ignoring trailing space) remains intact at the prefix of nextText.
        let isExtension = commonChars >= prevTrimmedLen
        if !isExtension {
            if smoothReplace {
                var safeWordPrefixEnd = 0
                for end in nextWords {
                    if end <= commonChars {
                        safeWordPrefixEnd = end
                    } else {
                        break
                    }
                }
                targetText = nextText
                targetChars = nextChars
                stepEndOffsets = nextSteps
                wordEndOffsets = nextWords
                displayedCharCount = safeWordPrefixEnd
                carryMs = safeWordPrefixEnd < nextChars.count ? 80.0 : 0.0
                return
            }

            targetText = nextText
            targetChars = nextChars
            stepEndOffsets = nextSteps
            wordEndOffsets = nextWords
            displayedCharCount = nextChars.count
            carryMs = 0
            return
        }

        targetText = nextText
        targetChars = nextChars
        stepEndOffsets = nextSteps
        wordEndOffsets = nextWords
        displayedCharCount = commonChars
    }

    private func collectActionableBoundaries() -> [Int] {
        var actionable: [Int] = []
        var segStart = displayedCharCount
        for end in stepEndOffsets where end > displayedCharCount {
            let segment = String(targetChars[segStart..<end])
            if !segment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                actionable.append(end)
                segStart = end
            }
        }
        return actionable
    }

    @discardableResult
    public mutating func step(deltaMs: Double, isFinal: Bool) -> (settledText: String, newlyRevealed: String, isCaughtUp: Bool) {
        let totalChars = targetChars.count
        if displayedCharCount >= totalChars {
            carryMs = 0
            return (targetText, "", true)
        }

        let actionableEnds = collectActionableBoundaries()
        if actionableEnds.isEmpty {
            let settled = displayedText
            let trailing = String(targetChars[displayedCharCount..<totalChars])
            displayedCharCount = totalChars
            carryMs = 0
            return (settled, trailing, true)
        }

        let clampedDelta = max(0.0, min(100.0, deltaMs))
        let backlog = actionableEnds.count
        let msPerChar = Self.adaptiveMsPerChar(backlog: backlog, isFinal: isFinal, observedMsPerChar: observedMsPerChar)
        let budget = carryMs + clampedDelta
        let stepCount = msPerChar > 0 ? Int(floor(budget / msPerChar)) : backlog

        if stepCount <= 0 {
            carryMs = budget
            return (displayedText, "", false)
        }

        let boundedSteps = min(backlog, stepCount)
        let nextCharCount = boundedSteps >= backlog ? totalChars : actionableEnds[boundedSteps - 1]
        let nextCarry = nextCharCount >= totalChars ? 0.0 : max(0.0, budget - Double(boundedSteps) * msPerChar)
        let settled = displayedText
        let newly = String(targetChars[displayedCharCount..<nextCharCount])

        displayedCharCount = nextCharCount
        carryMs = nextCarry
        return (settled, newly, nextCharCount >= totalChars)
    }
}
