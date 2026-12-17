import Foundation

public enum TeleprompterImportError: Error, Equatable, Sendable {
    case fileTooLarge
    case emptyFile
    case unreadableFile
}

public enum TeleprompterTokenKind: String, Sendable, Equatable {
    case word
    case cue
}

public struct TeleprompterToken: Identifiable, Sendable, Equatable {
    public let id: Int
    public let blockIndex: Int
    public let paragraphID: Int
    public let kind: TeleprompterTokenKind
    public let displayText: String
    public let normalizedExact: String
    public let normalizedFolded: String
    public let isSpeakable: Bool
    public let pauseWeight: Double
    public let isBold: Bool
    public let isItalic: Bool
    public let isCode: Bool

    public init(
        id: Int,
        blockIndex: Int,
        paragraphID: Int = 0,
        kind: TeleprompterTokenKind = .word,
        displayText: String,
        normalizedExact: String,
        normalizedFolded: String,
        isSpeakable: Bool,
        pauseWeight: Double,
        isBold: Bool = false,
        isItalic: Bool = false,
        isCode: Bool = false
    ) {
        self.id = id
        self.blockIndex = blockIndex
        self.paragraphID = paragraphID
        self.kind = kind
        self.displayText = displayText
        self.normalizedExact = normalizedExact
        self.normalizedFolded = normalizedFolded
        self.isSpeakable = isSpeakable
        self.pauseWeight = pauseWeight
        self.isBold = isBold
        self.isItalic = isItalic
        self.isCode = isCode
    }
}

public enum TeleprompterBlockKind: Sendable, Equatable {
    case paragraph
    case bullet(marker: String)
    case heading(level: Int, text: String)
    case note(text: String)
    case divider
}

public struct TeleprompterBlock: Identifiable, Sendable, Equatable {
    public let id: Int
    public let kind: TeleprompterBlockKind
    public let isNewParagraph: Bool
    public let anchorTokenIndex: Int
    public let tokens: [TeleprompterToken]

    public init(
        id: Int,
        kind: TeleprompterBlockKind = .paragraph,
        isNewParagraph: Bool,
        anchorTokenIndex: Int = 0,
        tokens: [TeleprompterToken]
    ) {
        self.id = id
        self.kind = kind
        self.isNewParagraph = isNewParagraph
        self.anchorTokenIndex = anchorTokenIndex
        self.tokens = tokens
    }
}

private enum TeleprompterInlineSegment {
    case cue(String)
    case spoken(text: String, isBold: Bool, isItalic: Bool, isCode: Bool)
}

public struct TeleprompterScript: Sendable, Equatable {
    public let rawText: String
    public let tokens: [TeleprompterToken]
    public let blocks: [TeleprompterBlock]
    public let speakableCount: Int

    public init(
        rawText: String,
        tokens: [TeleprompterToken],
        blocks: [TeleprompterBlock],
        speakableCount: Int
    ) {
        self.rawText = rawText
        self.tokens = tokens
        self.blocks = blocks
        self.speakableCount = speakableCount
    }

    public static func parse(_ text: String) -> TeleprompterScript {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return TeleprompterScript(rawText: text, tokens: [], blocks: [], speakableCount: 0)
        }

        let rawLines = text.components(separatedBy: .newlines)
        var allTokens: [TeleprompterToken] = []
        var blocks: [TeleprompterBlock] = []
        var speakableCount = 0
        var paragraphID = 0

        for line in rawLines {
            let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedLine.isEmpty {
                continue
            }

            if isDividerLine(trimmedLine) {
                blocks.append(
                    TeleprompterBlock(
                        id: blocks.count,
                        kind: .divider,
                        isNewParagraph: true,
                        anchorTokenIndex: allTokens.count,
                        tokens: []
                    )
                )
                continue
            }

            if let (level, headingText) = parseHeadingLine(trimmedLine) {
                blocks.append(
                    TeleprompterBlock(
                        id: blocks.count,
                        kind: .heading(level: level, text: headingText),
                        isNewParagraph: true,
                        anchorTokenIndex: allTokens.count,
                        tokens: []
                    )
                )
                continue
            }

            if let quoteNote = parseBlockquoteLine(trimmedLine) {
                blocks.append(
                    TeleprompterBlock(
                        id: blocks.count,
                        kind: .note(text: quoteNote),
                        isNewParagraph: true,
                        anchorTokenIndex: allTokens.count,
                        tokens: []
                    )
                )
                continue
            }

            if let htmlNote = parseStandaloneHTMLComment(trimmedLine) {
                blocks.append(
                    TeleprompterBlock(
                        id: blocks.count,
                        kind: .note(text: htmlNote),
                        isNewParagraph: true,
                        anchorTokenIndex: allTokens.count,
                        tokens: []
                    )
                )
                continue
            }

            if let bracketNote = parseStandaloneBracketCue(trimmedLine) {
                blocks.append(
                    TeleprompterBlock(
                        id: blocks.count,
                        kind: .note(text: bracketNote),
                        isNewParagraph: true,
                        anchorTokenIndex: allTokens.count,
                        tokens: []
                    )
                )
                continue
            }

            let (lineKind, spokenBody) = parseSpokenLineKind(trimmedLine)
            let segments = parseInlineSegments(spokenBody)
            guard !segments.isEmpty else { continue }

            paragraphID += 1
            var currentBlockTokens: [TeleprompterToken] = []
            var isFirstBlockOfParagraph = true

            func appendTokenToBlocks(_ token: TeleprompterToken, isSentenceBoundary: Bool) {
                allTokens.append(token)
                currentBlockTokens.append(token)

                let shouldFlush = (currentBlockTokens.count >= 180 && isSentenceBoundary)
                    || currentBlockTokens.count >= 320
                if shouldFlush {
                    let blockKind: TeleprompterBlockKind
                    switch lineKind {
                    case let .bullet(marker):
                        blockKind = .bullet(marker: isFirstBlockOfParagraph ? marker : "")
                    default:
                        blockKind = lineKind
                    }
                    let anchor = currentBlockTokens.first?.id ?? allTokens.count
                    blocks.append(
                        TeleprompterBlock(
                            id: blocks.count,
                            kind: blockKind,
                            isNewParagraph: isFirstBlockOfParagraph,
                            anchorTokenIndex: anchor,
                            tokens: currentBlockTokens
                        )
                    )
                    currentBlockTokens = []
                    isFirstBlockOfParagraph = false
                }
            }

            for segment in segments {
                switch segment {
                case let .cue(cueText):
                    let blockID = blocks.count
                    let token = TeleprompterToken(
                        id: allTokens.count,
                        blockIndex: blockID,
                        paragraphID: paragraphID,
                        kind: .cue,
                        displayText: cueText,
                        normalizedExact: "",
                        normalizedFolded: "",
                        isSpeakable: false,
                        pauseWeight: 0
                    )
                    appendTokenToBlocks(token, isSentenceBoundary: false)

                case let .spoken(segText, isBold, isItalic, isCode):
                    let rawUnits = splitLineIntoSurfaceTokens(segText)
                    for unit in rawUnits {
                        let exact = normalizeWordExact(unit)
                        let folded = normalizeWordFolded(exact)
                        let speakable = !folded.isEmpty
                        let weight = computePauseWeight(for: unit)

                        // Attach trailing punctuation (e.g. comma/period right after **bold** or [link](url))
                        // onto the preceding word token so no awkward space appears before punctuation.
                        if !speakable,
                           shouldAttachToPreviousWord(unit),
                           let lastTok = allTokens.last,
                           lastTok.paragraphID == paragraphID,
                           lastTok.kind == .word,
                           !currentBlockTokens.isEmpty {
                            let mergedDisplay = lastTok.displayText + unit
                            let merged = TeleprompterToken(
                                id: lastTok.id,
                                blockIndex: lastTok.blockIndex,
                                paragraphID: lastTok.paragraphID,
                                kind: lastTok.kind,
                                displayText: mergedDisplay,
                                normalizedExact: lastTok.normalizedExact,
                                normalizedFolded: lastTok.normalizedFolded,
                                isSpeakable: lastTok.isSpeakable,
                                pauseWeight: max(lastTok.pauseWeight, weight),
                                isBold: lastTok.isBold,
                                isItalic: lastTok.isItalic,
                                isCode: lastTok.isCode
                            )
                            allTokens[allTokens.count - 1] = merged
                            currentBlockTokens[currentBlockTokens.count - 1] = merged
                            continue
                        }

                        let blockID = blocks.count
                        if speakable { speakableCount += 1 }

                        let token = TeleprompterToken(
                            id: allTokens.count,
                            blockIndex: blockID,
                            paragraphID: paragraphID,
                            kind: .word,
                            displayText: unit,
                            normalizedExact: exact,
                            normalizedFolded: folded,
                            isSpeakable: speakable,
                            pauseWeight: weight,
                            isBold: isBold,
                            isItalic: isItalic,
                            isCode: isCode
                        )
                        let isSentenceBoundary = unit.last.map { ".!?。！？".contains($0) } ?? false
                        appendTokenToBlocks(token, isSentenceBoundary: isSentenceBoundary)
                    }
                }
            }

            if !currentBlockTokens.isEmpty {
                let blockKind: TeleprompterBlockKind
                switch lineKind {
                case let .bullet(marker):
                    blockKind = .bullet(marker: isFirstBlockOfParagraph ? marker : "")
                default:
                    blockKind = lineKind
                }
                let anchor = currentBlockTokens.first?.id ?? allTokens.count
                blocks.append(
                    TeleprompterBlock(
                        id: blocks.count,
                        kind: blockKind,
                        isNewParagraph: isFirstBlockOfParagraph,
                        anchorTokenIndex: anchor,
                        tokens: currentBlockTokens
                    )
                )
            }
        }

        return TeleprompterScript(
            rawText: text,
            tokens: allTokens,
            blocks: blocks,
            speakableCount: speakableCount
        )
    }

    public func activeHeadingBlockID(at cursorIndex: Int) -> Int? {
        var latestHeadingID: Int?
        for block in blocks {
            if case .heading = block.kind, block.anchorTokenIndex <= cursorIndex {
                latestHeadingID = block.id
            }
        }
        return latestHeadingID
    }

    public func firstSpeakableIndex(from index: Int) -> Int {
        guard !tokens.isEmpty else { return 0 }
        let start = max(0, min(index, tokens.count))
        for i in start..<tokens.count where tokens[i].isSpeakable {
            return i
        }
        return tokens.count
    }

    public func activeSentenceRange(around cursorIndex: Int) -> ClosedRange<Int>? {
        guard !tokens.isEmpty else { return nil }
        let clamped = max(0, min(cursorIndex, tokens.count - 1))
        let targetParagraph = tokens[clamped].paragraphID

        var start = clamped
        while start > 0 {
            let prev = tokens[start - 1]
            if prev.paragraphID != targetParagraph {
                break
            }
            if prev.kind == .word, prev.displayText.last.map({ ".!?。！？".contains($0) }) == true {
                break
            }
            if clamped - start >= 10 {
                break
            }
            start -= 1
        }

        var end = clamped
        while end < tokens.count - 1 {
            let next = tokens[end + 1]
            if next.paragraphID != targetParagraph {
                break
            }
            if tokens[end].kind == .word, tokens[end].displayText.last.map({ ".!?。！？".contains($0) }) == true {
                break
            }
            if end - clamped >= 12 {
                break
            }
            end += 1
        }

        return start...end
    }

    public func progress(at cursorIndex: Int) -> Double {
        guard speakableCount > 0 else { return 0 }
        let clamped = max(0, min(cursorIndex, tokens.count))
        var done = 0
        for i in 0..<clamped where tokens[i].isSpeakable {
            done += 1
        }
        return min(1.0, max(0.0, Double(done) / Double(speakableCount)))
    }

    public func estimatedRemainingSeconds(from cursorIndex: Int, wpm: Int) -> Int {
        let clamped = max(0, min(cursorIndex, tokens.count))
        let safeWPM = max(40, wpm)
        var remainingWeight = 0.0
        for i in clamped..<tokens.count where tokens[i].isSpeakable {
            remainingWeight += 1.0
        }
        guard remainingWeight > 0 else { return 0 }
        return Int(ceil((remainingWeight / Double(safeWPM)) * 60.0))
    }

    private static func splitLineIntoSurfaceTokens(_ line: String) -> [String] {
        let rough = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var result: [String] = []
        result.reserveCapacity(rough.count)

        for piece in rough {
            let chars = Array(piece)
            let hasCJK = chars.contains { $0.unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) }
            if !hasCJK || chars.count <= 2 {
                result.append(piece)
                continue
            }

            var i = 0
            while i < chars.count {
                if chars[i].unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) {
                    var end = i + 1
                    if end < chars.count && chars[end].unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) {
                        end += 1
                    }
                    while end < chars.count && "、。！？；：，「」『』（）【】・…—,.!?;:".contains(chars[end]) {
                        end += 1
                    }
                    result.append(String(chars[i..<end]))
                    i = end
                } else {
                    var end = i + 1
                    while end < chars.count && !chars[end].unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) {
                        end += 1
                    }
                    result.append(String(chars[i..<end]))
                    i = end
                }
            }
        }
        return result
    }

    private static func shouldAttachToPreviousWord(_ unit: String) -> Bool {
        guard !unit.isEmpty else { return false }
        let trailingPunctuation = ".,;:!?)]}\"'”’…%。，！？；：、」』）】"
        return unit.allSatisfy { trailingPunctuation.contains($0) }
    }

    private static func computePauseWeight(for unit: String) -> Double {
        guard let last = unit.last else { return 1.0 }
        if ".!?。！？".contains(last) { return 1.75 }
        if ",;:、，；：".contains(last) { return 1.35 }
        return 1.0
    }

    public static func normalizeWordExact(_ raw: String) -> String {
        let trimSet = CharacterSet.punctuationCharacters.union(.symbols).union(.whitespacesAndNewlines)
        return raw.trimmingCharacters(in: trimSet).lowercased()
    }

    public static func normalizeWordFolded(_ exact: String) -> String {
        guard !exact.isEmpty else { return "" }
        let replaced = exact
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        return replaced.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    public static let maxImportFileBytes = 2 * 1024 * 1024

    public static func sanitizeImportedText(_ raw: String) -> String {
        var text = raw
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    public static func loadText(from url: URL) throws -> String {
        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let fileSize = values.fileSize,
           fileSize > maxImportFileBytes {
            throw TeleprompterImportError.fileTooLarge
        }

        let raw: String
        do {
            raw = try String(contentsOf: url, encoding: .utf8)
        } catch {
            var usedEncoding = String.Encoding.utf8
            guard let fallback = try? String(contentsOf: url, usedEncoding: &usedEncoding) else {
                throw TeleprompterImportError.unreadableFile
            }
            raw = fallback
        }

        let cleaned = sanitizeImportedText(raw)
        if cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw TeleprompterImportError.emptyFile
        }
        return cleaned
    }

    // MARK: - Markdown & Cue Helpers

    private static func isDividerLine(_ trimmed: String) -> Bool {
        let stripped = trimmed.filter { !$0.isWhitespace }
        guard stripped.count >= 3, let first = stripped.first, "-*_".contains(first) else {
            return false
        }
        return stripped.allSatisfy { $0 == first }
    }

    private static func parseHeadingLine(_ trimmed: String) -> (Int, String)? {
        guard trimmed.hasPrefix("#") else { return nil }
        var level = 0
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex && trimmed[idx] == "#" && level < 7 {
            level += 1
            idx = trimmed.index(after: idx)
        }
        guard (1...6).contains(level), idx < trimmed.endIndex, trimmed[idx].isWhitespace else {
            return nil
        }
        var body = String(trimmed[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        while body.hasSuffix("#") {
            let withoutTrailing = String(body.dropLast()).trimmingCharacters(in: .whitespaces)
            if withoutTrailing.isEmpty { break }
            body = withoutTrailing
        }
        let cleaned = stripHeadingFormatting(body)
        guard !cleaned.isEmpty else { return nil }
        return (level, cleaned)
    }

    private static func stripHeadingFormatting(_ raw: String) -> String {
        var out = ""
        let segments = parseInlineSegments(raw)
        for seg in segments {
            switch seg {
            case let .cue(c):
                if !out.isEmpty { out += " " }
                out += "[\(c)]"
            case let .spoken(text, _, _, _):
                out += text
            }
        }
        let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? raw : trimmed
    }

    private static func parseBlockquoteLine(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix(">") else { return nil }
        var idx = trimmed.startIndex
        while idx < trimmed.endIndex && (trimmed[idx] == ">" || trimmed[idx].isWhitespace) {
            idx = trimmed.index(after: idx)
        }
        let body = String(trimmed[idx...]).trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    private static func parseStandaloneHTMLComment(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix("<!--"), trimmed.hasSuffix("-->") else { return nil }
        let start = trimmed.index(trimmed.startIndex, offsetBy: 4)
        let end = trimmed.index(trimmed.endIndex, offsetBy: -3)
        guard start <= end else { return nil }
        let inner = String(trimmed[start..<end])
        if inner.contains("-->") { return nil }
        let clean = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func parseStandaloneBracketCue(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.count >= 2 else {
            return nil
        }
        let innerStart = trimmed.index(after: trimmed.startIndex)
        let innerEnd = trimmed.index(before: trimmed.endIndex)
        let inner = String(trimmed[innerStart..<innerEnd])
        if inner.contains("]") || inner.contains("](") {
            return nil
        }
        let clean = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func parseSpokenLineKind(_ trimmed: String) -> (TeleprompterBlockKind, String) {
        for prefix in ["- ", "* ", "+ ", "• ", "-\t", "*\t", "+\t", "•\t"] {
            if trimmed.hasPrefix(prefix) {
                let body = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty {
                    return (.bullet(marker: "•"), body)
                }
            }
        }

        // Ordered list: e.g. "1. Intro" or "2) Details"
        var digitEnd = trimmed.startIndex
        var digitCount = 0
        while digitEnd < trimmed.endIndex && trimmed[digitEnd].isASCII && trimmed[digitEnd].isNumber && digitCount < 3 {
            digitCount += 1
            digitEnd = trimmed.index(after: digitEnd)
        }
        if digitCount > 0, digitEnd < trimmed.endIndex {
            let punct = trimmed[digitEnd]
            let afterPunct = trimmed.index(after: digitEnd)
            if (punct == "." || punct == ")"),
               afterPunct < trimmed.endIndex,
               trimmed[afterPunct].isWhitespace {
                let marker = String(trimmed[trimmed.startIndex...digitEnd])
                let body = String(trimmed[afterPunct...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty {
                    return (.bullet(marker: marker), body)
                }
            }
        }

        return (.paragraph, trimmed)
    }

    private static func parseInlineSegments(_ body: String) -> [TeleprompterInlineSegment] {
        var result: [TeleprompterInlineSegment] = []
        var plainBuffer = ""
        var idx = body.startIndex

        func flushPlain() {
            guard !plainBuffer.isEmpty else { return }
            result.append(.spoken(text: plainBuffer, isBold: false, isItalic: false, isCode: false))
            plainBuffer = ""
        }

        func isWordChar(_ c: Character) -> Bool {
            c.isLetter || c.isNumber
        }

        while idx < body.endIndex {
            let ch = body[idx]

            // Escape backslash
            if ch == "\\" {
                let nextIdx = body.index(after: idx)
                if nextIdx < body.endIndex {
                    plainBuffer.append(body[nextIdx])
                    idx = body.index(after: nextIdx)
                    continue
                }
            }

            // Inline HTML comment <!-- cue -->
            if body[idx...].hasPrefix("<!--") {
                let searchStart = body.index(idx, offsetBy: 4)
                if searchStart <= body.endIndex, let closeRange = body[searchStart...].range(of: "-->") {
                    flushPlain()
                    let inner = String(body[searchStart..<closeRange.lowerBound])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !inner.isEmpty {
                        result.append(.cue(inner))
                    }
                    idx = closeRange.upperBound
                    continue
                }
            }

            // Markdown link [label](url) OR inline cue [cue text]
            if ch == "[" {
                let innerStart = body.index(after: idx)
                if innerStart < body.endIndex,
                   let closeBracket = body[innerStart...].firstIndex(of: "]") {
                    let afterBracket = body.index(after: closeBracket)
                    if afterBracket < body.endIndex,
                       body[afterBracket] == "(",
                       let closeParen = body[body.index(after: afterBracket)...].firstIndex(of: ")") {
                        flushPlain()
                        let label = String(body[innerStart..<closeBracket])
                        let labelSegs = parseInlineSegments(label)
                        for s in labelSegs {
                            if case .spoken = s {
                                result.append(s)
                            }
                        }
                        idx = body.index(after: closeParen)
                        continue
                    } else {
                        let rawCue = String(body[innerStart..<closeBracket])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !rawCue.isEmpty, !rawCue.contains("[") {
                            flushPlain()
                            result.append(.cue(rawCue))
                            idx = afterBracket
                            continue
                        }
                    }
                }
            }

            // Inline code `code`
            if ch == "`" {
                let innerStart = body.index(after: idx)
                if innerStart < body.endIndex,
                   let closeTick = body[innerStart...].firstIndex(of: "`") {
                    let inner = String(body[innerStart..<closeTick])
                    if !inner.isEmpty {
                        flushPlain()
                        result.append(.spoken(text: inner, isBold: false, isItalic: false, isCode: true))
                        idx = body.index(after: closeTick)
                        continue
                    }
                }
            }

            // Bold **text** or __text__
            if body[idx...].hasPrefix("**") || body[idx...].hasPrefix("__") {
                let marker = String(body[idx..<body.index(idx, offsetBy: 2)])
                let innerStart = body.index(idx, offsetBy: 2)
                if innerStart < body.endIndex,
                   let closeRange = body[innerStart...].range(of: marker) {
                    let inner = String(body[innerStart..<closeRange.lowerBound])
                    if !inner.trimmingCharacters(in: .whitespaces).isEmpty {
                        flushPlain()
                        if inner.hasPrefix("*"), inner.hasSuffix("*"), inner.count > 2, marker == "__" {
                            let stripped = String(inner.dropFirst().dropLast())
                            result.append(.spoken(text: stripped, isBold: true, isItalic: true, isCode: false))
                        } else {
                            result.append(.spoken(text: inner, isBold: true, isItalic: false, isCode: false))
                        }
                        idx = closeRange.upperBound
                        continue
                    }
                }
            }

            // Italic *text* or _text_
            if ch == "*" || ch == "_" {
                let prevChar = idx > body.startIndex ? body[body.index(before: idx)] : nil
                let nextIdx = body.index(after: idx)
                let nextChar = nextIdx < body.endIndex ? body[nextIdx] : nil
                let validOpener: Bool
                if ch == "_" {
                    validOpener = (prevChar.map { !isWordChar($0) } ?? true)
                        && (nextChar.map { !$0.isWhitespace } ?? false)
                } else {
                    validOpener = nextChar.map { !$0.isWhitespace } ?? false
                }

                if validOpener, nextIdx < body.endIndex {
                    var scan = nextIdx
                    var foundClose: String.Index?
                    while scan < body.endIndex {
                        if body[scan] == ch {
                            let beforeClose = body[body.index(before: scan)]
                            let afterCloseIdx = body.index(after: scan)
                            let afterClose = afterCloseIdx < body.endIndex ? body[afterCloseIdx] : nil
                            let validCloser: Bool
                            if ch == "_" {
                                validCloser = !beforeClose.isWhitespace && (afterClose.map { !isWordChar($0) } ?? true)
                            } else {
                                validCloser = !beforeClose.isWhitespace
                            }
                            if validCloser {
                                foundClose = scan
                                break
                            }
                        }
                        scan = body.index(after: scan)
                    }
                    if let closeIdx = foundClose {
                        let inner = String(body[nextIdx..<closeIdx])
                        if !inner.isEmpty {
                            flushPlain()
                            result.append(.spoken(text: inner, isBold: false, isItalic: true, isCode: false))
                            idx = body.index(after: closeIdx)
                            continue
                        }
                    }
                }
            }

            plainBuffer.append(ch)
            idx = body.index(after: idx)
        }

        flushPlain()
        return result
    }
}

public struct TeleprompterAligner: Sendable {
    public private(set) var script: TeleprompterScript
    public private(set) var cursorIndex: Int
    private var recentSpokenWords: [(exact: String, folded: String)] = []

    private static let fillerWords: Set<String> = [
        "uh", "um", "erm", "ah", "oh", "hmm", "a", "o", "u", "umh"
    ]

    public init(script: TeleprompterScript) {
        self.script = script
        self.cursorIndex = script.firstSpeakableIndex(from: 0)
    }

    public mutating func updateScript(_ newScript: TeleprompterScript, preserveCursor: Bool = true) {
        self.script = newScript
        if preserveCursor {
            self.cursorIndex = newScript.firstSpeakableIndex(from: min(cursorIndex, newScript.tokens.count))
        } else {
            self.cursorIndex = newScript.firstSpeakableIndex(from: 0)
            self.recentSpokenWords.removeAll(keepingCapacity: true)
        }
    }

    public mutating func reset() {
        cursorIndex = script.firstSpeakableIndex(from: 0)
        recentSpokenWords.removeAll(keepingCapacity: true)
    }

    public mutating func seek(to index: Int) {
        let clamped = max(0, min(index, script.tokens.count))
        cursorIndex = script.firstSpeakableIndex(from: clamped)
        recentSpokenWords.removeAll(keepingCapacity: true)
    }

    @discardableResult
    public mutating func advanceOneWord() -> Bool {
        guard cursorIndex < script.tokens.count else { return false }
        let current = script.firstSpeakableIndex(from: cursorIndex)
        guard current < script.tokens.count else {
            cursorIndex = script.tokens.count
            return false
        }
        cursorIndex = script.firstSpeakableIndex(from: current + 1)
        return cursorIndex < script.tokens.count
    }

    @discardableResult
    public mutating func applySpokenText(_ text: String, isCumulativePartial: Bool) -> Int {
        let extracted = Self.extractSpokenWords(text)
        guard !extracted.isEmpty else { return cursorIndex }

        if isCumulativePartial {
            recentSpokenWords = Array(extracted.suffix(18))
        } else {
            recentSpokenWords.append(contentsOf: extracted)
            if recentSpokenWords.count > 18 {
                recentSpokenWords.removeFirst(recentSpokenWords.count - 18)
            }
        }

        let speakablePositions = collectWindowSpeakablePositions(maxLookahead: 24)
        guard !speakablePositions.isEmpty else { return cursorIndex }

        var bestScore = -Double.infinity
        var bestEndPos: Int?

        let tailCounts = [4, 3, 2, 1]
        for (windowIdx, candidateTokenIdx) in speakablePositions.enumerated() {
            let jump = windowIdx

            for tailLen in tailCounts {
                guard recentSpokenWords.count >= tailLen else { continue }
                let spokenSlice = Array(recentSpokenWords.suffix(tailLen))
                let lastSpoken = spokenSlice[tailLen - 1]
                let candidateToken = script.tokens[candidateTokenIdx]
                let anchorSim = Self.wordSimilarity(spoken: lastSpoken, scriptToken: candidateToken)
                guard anchorSim >= 0.72 else { continue }

                var totalSim = anchorSim
                var matchCount = 1
                var scanPosIdx = windowIdx - 1
                var sIdx = tailLen - 2

                while sIdx >= 0 && scanPosIdx >= 0 {
                    let sWord = spokenSlice[sIdx]
                    var matchedHere = false
                    let minLookback = max(0, scanPosIdx - 1)
                    for lookback in stride(from: scanPosIdx, through: minLookback, by: -1) {
                        let sim = Self.wordSimilarity(spoken: sWord, scriptToken: script.tokens[speakablePositions[lookback]])
                        if sim >= 0.72 {
                            totalSim += sim
                            matchCount += 1
                            scanPosIdx = lookback - 1
                            matchedHere = true
                            break
                        }
                    }
                    if !matchedHere {
                        scanPosIdx -= 1
                    }
                    sIdx -= 1
                }

                let avgSim = totalSim / Double(matchCount)

                let valid: Bool
                if jump <= 2 {
                    if matchCount == 1 {
                        valid = anchorSim >= 0.85 && (jump == 0 || lastSpoken.folded.count >= 3)
                    } else {
                        valid = avgSim >= 0.72
                    }
                } else if jump <= 8 {
                    valid = matchCount >= 2 && avgSim >= 0.75
                } else {
                    valid = matchCount >= 3 && avgSim >= 0.78
                }
                guard valid else { continue }

                let score = Double(matchCount) * avgSim - 0.015 * Double(jump)
                if score > bestScore {
                    bestScore = score
                    bestEndPos = candidateTokenIdx
                }
            }
        }

        if let bestEndPos {
            cursorIndex = script.firstSpeakableIndex(from: bestEndPos + 1)
        }
        return cursorIndex
    }

    private func collectWindowSpeakablePositions(maxLookahead: Int) -> [Int] {
        var positions: [Int] = []
        positions.reserveCapacity(maxLookahead + 1)
        let start = script.firstSpeakableIndex(from: cursorIndex)
        var i = start
        while i < script.tokens.count && positions.count <= maxLookahead {
            if script.tokens[i].isSpeakable {
                positions.append(i)
            }
            i += 1
        }
        return positions
    }

    private static func extractSpokenWords(_ text: String) -> [(exact: String, folded: String)] {
        let rough = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var out: [(exact: String, folded: String)] = []
        for piece in rough {
            let chars = Array(piece)
            let hasCJK = chars.contains { $0.unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) }
            if hasCJK && chars.count > 2 {
                var i = 0
                while i < chars.count {
                    if chars[i].unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) {
                        let end = min(chars.count, i + (i + 1 < chars.count && chars[i + 1].unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) ? 2 : 1))
                        let sub = String(chars[i..<end])
                        let exact = TeleprompterScript.normalizeWordExact(sub)
                        let folded = TeleprompterScript.normalizeWordFolded(exact)
                        if !folded.isEmpty {
                            out.append((exact, folded))
                        }
                        i = end
                    } else {
                        var end = i + 1
                        while end < chars.count && !chars[end].unicodeScalars.contains(where: SmoothTextTokenizer.isCJK) {
                            end += 1
                        }
                        let sub = String(chars[i..<end])
                        let exact = TeleprompterScript.normalizeWordExact(sub)
                        let folded = TeleprompterScript.normalizeWordFolded(exact)
                        if !folded.isEmpty && !fillerWords.contains(folded) {
                            out.append((exact, folded))
                        }
                        i = end
                    }
                }
            } else {
                let exact = TeleprompterScript.normalizeWordExact(piece)
                let folded = TeleprompterScript.normalizeWordFolded(exact)
                if !folded.isEmpty && !fillerWords.contains(folded) {
                    out.append((exact, folded))
                }
            }
        }
        return out
    }

    private static func wordSimilarity(spoken: (exact: String, folded: String), scriptToken: TeleprompterToken) -> Double {
        guard scriptToken.isSpeakable, !spoken.folded.isEmpty else { return 0 }
        if spoken.exact == scriptToken.normalizedExact { return 1.0 }
        if spoken.folded == scriptToken.normalizedFolded { return 0.94 }

        let a = spoken.folded
        let b = scriptToken.normalizedFolded
        if min(a.count, b.count) >= 4 && (a.hasPrefix(b) || b.hasPrefix(a)) {
            return 0.82
        }

        let maxLen = max(a.count, b.count)
        guard min(a.count, b.count) >= 4 else { return 0 }
        let dist = levenshtein(a, b)
        let sim = 1.0 - (Double(dist) / Double(maxLen))
        return sim >= 0.72 ? 0.75 * sim : 0
    }

    private static func levenshtein(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs)
        let b = Array(rhs)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }
}
