import Foundation

public struct SavedMeetingSession: Identifiable, Hashable, Sendable {
    public var id: String { fileURL.path }
    public let fileURL: URL
    public let fileName: String
    public let startedAt: Date
    public let modifiedAt: Date
    public let fileSizeBytes: Int64
    public let targetLanguageCode: String
    public let domainDisplayName: String
    public let previewText: String
    public let summaryCount: Int
    public let transcriptCount: Int
    public let existingMinutesURL: URL?

    public init(
        fileURL: URL,
        fileName: String,
        startedAt: Date,
        modifiedAt: Date,
        fileSizeBytes: Int64,
        targetLanguageCode: String,
        domainDisplayName: String,
        previewText: String,
        summaryCount: Int,
        transcriptCount: Int,
        existingMinutesURL: URL?
    ) {
        self.fileURL = fileURL
        self.fileName = fileName
        self.startedAt = startedAt
        self.modifiedAt = modifiedAt
        self.fileSizeBytes = fileSizeBytes
        self.targetLanguageCode = targetLanguageCode
        self.domainDisplayName = domainDisplayName
        self.previewText = previewText
        self.summaryCount = summaryCount
        self.transcriptCount = transcriptCount
        self.existingMinutesURL = existingMinutesURL
    }

    public var hasExistingMinutes: Bool {
        existingMinutesURL != nil
    }

    public var formattedDateLabel: String {
        MeetingHistoryStore.displayDateFormatter().string(from: startedAt)
    }

    public var formattedSizeLabel: String {
        if fileSizeBytes < 1024 {
            return "\(fileSizeBytes) B"
        }
        let kb = Double(fileSizeBytes) / 1024.0
        if kb < 1024.0 {
            return String(format: "%.1f KB", kb)
        }
        return String(format: "%.1f MB", kb / 1024.0)
    }
}

public struct ParsedSavedMeeting: Equatable, Sendable {
    public let fileURL: URL
    public let startedAt: Date
    public let endedAt: Date
    public let durationSeconds: Int
    public let targetLanguageCode: String
    public let translationDomainID: String
    public let stageSummariesText: [String]
    public let summaryNotesText: [String]
    public let fallbackTranscriptLines: [String]
    public let questionTopics: [String]

    public init(
        fileURL: URL,
        startedAt: Date,
        endedAt: Date,
        durationSeconds: Int,
        targetLanguageCode: String,
        translationDomainID: String,
        stageSummariesText: [String],
        summaryNotesText: [String],
        fallbackTranscriptLines: [String],
        questionTopics: [String]
    ) {
        self.fileURL = fileURL
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.targetLanguageCode = targetLanguageCode
        self.translationDomainID = translationDomainID
        self.stageSummariesText = stageSummariesText
        self.summaryNotesText = summaryNotesText
        self.fallbackTranscriptLines = fallbackTranscriptLines
        self.questionTopics = questionTopics
    }

    public var hasUsableContent: Bool {
        !stageSummariesText.isEmpty || !summaryNotesText.isEmpty || !fallbackTranscriptLines.isEmpty
    }
}

public enum MeetingHistoryStore {
    private enum SectionKind {
        case none
        case stages
        case notes
        case translatedTranscript
        case originalTranscript
        case questions
    }

    public static func resolveDirectoryURL(directoryPath: String) -> URL {
        let trimmed = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let expandedDir = trimmed.isEmpty
            ? MeetingAutoSaveStore.defaultDirectoryPath
            : (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expandedDir, isDirectory: true)
    }

    public static func existingMinutesURL(for meetingFileURL: URL) -> URL? {
        let name = meetingFileURL.lastPathComponent
        guard name.hasPrefix("meeting-") else { return nil }
        let suffix = String(name.dropFirst("meeting-".count))
        let candidate = meetingFileURL
            .deletingLastPathComponent()
            .appendingPathComponent("bien-ban-\(suffix)", isDirectory: false)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    public static func pairedMinutesURL(
        for meetingFileURL: URL,
        fallbackStartedAt: Date,
        directoryPath: String
    ) -> URL {
        let name = meetingFileURL.lastPathComponent
        if name.hasPrefix("meeting-") {
            let suffix = String(name.dropFirst("meeting-".count))
            return meetingFileURL
                .deletingLastPathComponent()
                .appendingPathComponent("bien-ban-\(suffix)", isDirectory: false)
        }
        let dirURL = resolveDirectoryURL(directoryPath: directoryPath)
        let stamp = fileNameDateFormatter().string(from: fallbackStartedAt)
        return dirURL.appendingPathComponent("bien-ban-\(stamp).md", isDirectory: false)
    }

    public static func listSessions(in directoryPath: String) -> [SavedMeetingSession] {
        let dirURL = resolveDirectoryURL(directoryPath: directoryPath)
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var sessions: [SavedMeetingSession] = []
        for url in urls {
            let name = url.lastPathComponent
            guard name.hasPrefix("meeting-"),
                  name.lowercased().hasSuffix(".md") else {
                continue
            }
            if let inspected = inspectSession(at: url) {
                sessions.append(inspected)
            }
        }

        return sessions.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt > rhs.startedAt
            }
            return lhs.modifiedAt > rhs.modifiedAt
        }
    }

    public static func inspectSession(
        at fileURL: URL,
        existingMinutesURL: URL? = nil
    ) -> SavedMeetingSession? {
        guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return nil
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? Int64(content.utf8.count)
        let modifiedAt = (attrs?[.modificationDate] as? Date) ?? Date()

        let parsed = parseMarkdown(content, fileURL: fileURL, fallbackModifiedAt: modifiedAt)
        let domain = TranslationDomain.resolve(id: parsed.translationDomainID)
        let pairedMinutes = existingMinutesURL ?? Self.existingMinutesURL(for: fileURL)
        let summaryCount = parsed.stageSummariesText.count + parsed.summaryNotesText.count
        let preview = buildPreviewText(from: parsed)

        return SavedMeetingSession(
            fileURL: fileURL,
            fileName: fileURL.lastPathComponent,
            startedAt: parsed.startedAt,
            modifiedAt: modifiedAt,
            fileSizeBytes: fileSize,
            targetLanguageCode: parsed.targetLanguageCode,
            domainDisplayName: domain.displayName,
            previewText: preview,
            summaryCount: summaryCount,
            transcriptCount: parsed.fallbackTranscriptLines.count,
            existingMinutesURL: pairedMinutes
        )
    }

    public static func parseSession(at fileURL: URL) throws -> ParsedSavedMeeting {
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
        let modifiedAt = (attrs?[.modificationDate] as? Date) ?? Date()
        return parseMarkdown(content, fileURL: fileURL, fallbackModifiedAt: modifiedAt)
    }

    public static func parseMarkdown(
        _ markdown: String,
        fileURL: URL,
        fallbackModifiedAt: Date = Date()
    ) -> ParsedSavedMeeting {
        let lines = markdown.components(separatedBy: .newlines)
        let headerFormatter = headerDateTimeFormatter()

        var startedAt: Date? = parseStartDateFromFileName(fileURL.lastPathComponent)
        var exportedAt: Date?
        var targetLanguageCode = "vi"
        var translationDomainID = TranslationDomain.defaultID

        var section: SectionKind = .none
        var stageEntries: [String] = []
        var noteEntries: [String] = []
        var originalTranscriptLines: [String] = []
        var translatedTranscriptLines: [String] = []
        var questionTopics: [String] = []
        var externalContentLines: [String] = []

        var currentGroupHeader: String?
        var currentGroupBullets: [String] = []
        var maxRangeEndSeconds = 0

        func flushCurrentGroup() {
            guard let header = currentGroupHeader else {
                currentGroupBullets.removeAll()
                return
            }
            let validBullets = currentGroupBullets
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !isPlaceholderLine($0) }

            if !validBullets.isEmpty {
                let formatted = "[\(header)] " + validBullets.joined(separator: "; ")
                switch section {
                case .stages:
                    stageEntries.append(formatted)
                case .notes:
                    noteEntries.append(formatted)
                default:
                    break
                }
            }
            currentGroupHeader = nil
            currentGroupBullets.removeAll()
        }

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)

            if trimmed.hasPrefix("## ") {
                flushCurrentGroup()
                let headingTitle = String(trimmed.dropFirst(3)).lowercased()
                if headingTitle.contains("tổng kết theo chặng") {
                    section = .stages
                } else if headingTitle.contains("ghi chú ý chính") {
                    section = .notes
                } else if headingTitle.contains("dịch live") {
                    section = .translatedTranscript
                } else if headingTitle.contains("transcript gốc") {
                    section = .originalTranscript
                } else if headingTitle.contains("gợi ý câu hỏi") {
                    section = .questions
                } else {
                    section = .none
                }
                continue
            }

            if trimmed.hasPrefix("# ") {
                continue
            }

            if section == .none {
                if let parsedStart = extractHeaderValue(trimmed, prefix: "- **Bắt đầu:**"),
                   let date = headerFormatter.date(from: parsedStart) {
                    startedAt = date
                    continue
                }
                if let parsedExported = extractHeaderValue(trimmed, prefix: "- **Xuất lúc:**"),
                   let date = headerFormatter.date(from: parsedExported) {
                    exportedAt = date
                    continue
                }
                if let parsedLangLine = extractHeaderValue(trimmed, prefix: "- **Ngôn ngữ dịch:**") {
                    if let code = extractBacktickCode(from: parsedLangLine) {
                        targetLanguageCode = code
                    }
                    continue
                }
                if let parsedDomainName = extractHeaderValue(trimmed, prefix: "- **Chuyên ngành dịch:**") {
                    translationDomainID = resolveDomainID(fromName: parsedDomainName)
                    continue
                }
                if !trimmed.isEmpty && !isPlaceholderLine(trimmed) {
                    externalContentLines.append(cleanTranscriptLine(trimmed))
                }
                continue
            }

            if (section == .stages || section == .notes), trimmed.hasPrefix("### ") {
                flushCurrentGroup()
                let heading = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
                currentGroupHeader = normalizeGroupHeader(heading, section: section)
                if let endSec = extractEndSeconds(from: heading) {
                    maxRangeEndSeconds = max(maxRangeEndSeconds, endSec)
                }
                continue
            }

            guard !trimmed.isEmpty else { continue }

            switch section {
            case .stages, .notes:
                if let bullet = stripBulletPrefix(trimmed), !isPlaceholderLine(bullet) {
                    currentGroupBullets.append(bullet)
                }
            case .originalTranscript:
                if !isPlaceholderLine(trimmed) {
                    let cleaned = cleanTranscriptLine(trimmed)
                    if !cleaned.isEmpty {
                        originalTranscriptLines.append(cleaned)
                    }
                }
            case .translatedTranscript:
                if !isPlaceholderLine(trimmed) {
                    let cleaned = cleanTranscriptLine(trimmed)
                    if !cleaned.isEmpty {
                        translatedTranscriptLines.append(cleaned)
                    }
                }
            case .questions:
                if let topic = extractQuestionIdea(from: trimmed) {
                    questionTopics.append(topic)
                }
            case .none:
                break
            }
        }

        flushCurrentGroup()

        let resolvedStartedAt = startedAt ?? exportedAt ?? fallbackModifiedAt
        let resolvedEndedAt: Date
        if let exportedAt, exportedAt >= resolvedStartedAt {
            resolvedEndedAt = exportedAt
        } else if maxRangeEndSeconds > 0 {
            resolvedEndedAt = resolvedStartedAt.addingTimeInterval(TimeInterval(maxRangeEndSeconds))
        } else {
            resolvedEndedAt = max(resolvedStartedAt, fallbackModifiedAt)
        }

        let resolvedDuration: Int
        if maxRangeEndSeconds > 0 {
            resolvedDuration = maxRangeEndSeconds
        } else {
            resolvedDuration = max(0, Int(resolvedEndedAt.timeIntervalSince(resolvedStartedAt)))
        }

        let fallbackTranscript: [String]
        if !originalTranscriptLines.isEmpty {
            fallbackTranscript = originalTranscriptLines
        } else if !translatedTranscriptLines.isEmpty {
            fallbackTranscript = translatedTranscriptLines
        } else if stageEntries.isEmpty && noteEntries.isEmpty {
            fallbackTranscript = externalContentLines.filter { !$0.isEmpty }
        } else {
            fallbackTranscript = []
        }

        return ParsedSavedMeeting(
            fileURL: fileURL,
            startedAt: resolvedStartedAt,
            endedAt: resolvedEndedAt,
            durationSeconds: resolvedDuration,
            targetLanguageCode: targetLanguageCode,
            translationDomainID: translationDomainID,
            stageSummariesText: stageEntries,
            summaryNotesText: noteEntries,
            fallbackTranscriptLines: fallbackTranscript,
            questionTopics: questionTopics
        )
    }

    public static func parseTimestampSeconds(_ label: String) -> Int? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 2 {
            return (parts[0] * 60) + parts[1]
        }
        if parts.count == 3 {
            return (parts[0] * 3600) + (parts[1] * 60) + parts[2]
        }
        return nil
    }

    // MARK: - Formatting & Helpers

    static func displayDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }

    private static func fileNameDateFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return formatter
    }

    private static func headerDateTimeFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }

    private static func parseStartDateFromFileName(_ fileName: String) -> Date? {
        guard fileName.hasPrefix("meeting-") else { return nil }
        var stem = String(fileName.dropFirst("meeting-".count))
        if stem.lowercased().hasSuffix(".md") {
            stem = String(stem.dropLast(3))
        }
        return fileNameDateFormatter().date(from: stem)
    }

    private static func buildPreviewText(from parsed: ParsedSavedMeeting) -> String {
        let rawCandidate = parsed.summaryNotesText.first
            ?? parsed.stageSummariesText.first
            ?? parsed.fallbackTranscriptLines.first
            ?? ""

        var cleaned = rawCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
        if let bracketRange = cleaned.range(of: #"^\[[^\]]+\]\s*"#, options: .regularExpression) {
            cleaned = String(cleaned[bracketRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cleaned.isEmpty {
            return "(Không có nội dung xem trước)"
        }
        if cleaned.count > 90 {
            return String(cleaned.prefix(87)) + "..."
        }
        return cleaned
    }

    private static func extractHeaderValue(_ line: String, prefix: String) -> String? {
        guard line.hasPrefix(prefix) else { return nil }
        return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractBacktickCode(from text: String) -> String? {
        guard let first = text.firstIndex(of: "`"),
              let second = text[text.index(after: first)...].firstIndex(of: "`") else {
            return nil
        }
        let code = String(text[text.index(after: first)..<second]).trimmingCharacters(in: .whitespacesAndNewlines)
        return code.isEmpty ? nil : code
    }

    private static func resolveDomainID(fromName rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return TranslationDomain.defaultID }
        if let exact = TranslationDomain.catalog.first(where: {
            $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame
                || $0.englishName.caseInsensitiveCompare(trimmed) == .orderedSame
                || $0.shortLabel.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            return exact.id
        }
        return TranslationDomain.defaultID
    }

    private static func normalizeGroupHeader(_ heading: String, section: SectionKind) -> String {
        if section == .stages {
            // e.g. "Chặng 1 [00:00 – 10:00]" -> "Chặng 1 · 00:00 – 10:00"
            if let openIdx = heading.firstIndex(of: "["),
               let closeIdx = heading[openIdx...].firstIndex(of: "]") {
                let prefix = String(heading[..<openIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
                let rangePart = String(heading[heading.index(after: openIdx)..<closeIdx])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty && !rangePart.isEmpty {
                    return "\(prefix) · \(rangePart)"
                }
                if !rangePart.isEmpty {
                    return rangePart
                }
            }
        }
        if heading.hasPrefix("[") && heading.hasSuffix("]") && heading.count >= 2 {
            return String(heading.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return heading
    }

    private static func extractEndSeconds(from heading: String) -> Int? {
        guard let openIdx = heading.firstIndex(of: "["),
              let closeIdx = heading[openIdx...].firstIndex(of: "]") else {
            return nil
        }
        let inside = String(heading[heading.index(after: openIdx)..<closeIdx])
        let normalized = inside
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
        let parts = normalized.split(separator: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let last = parts.last else { return nil }
        return parseTimestampSeconds(last)
    }

    private static func stripBulletPrefix(_ line: String) -> String? {
        for prefix in ["- ", "• ", "* "] {
            if line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func cleanTranscriptLine(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if let stripped = stripBulletPrefix(text) {
            text = stripped
        }
        if let tsRange = text.range(of: #"^\*\*\[[^\]]+\]\*\*\s*"#, options: .regularExpression) {
            text = String(text[tsRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let tsRange = text.range(of: #"^\[[^\]]+\]\s*"#, options: .regularExpression) {
            text = String(text[tsRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func extractQuestionIdea(from line: String) -> String? {
        var text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if let stripped = stripBulletPrefix(text) {
            text = stripped
        }
        if let range = text.range(of: #"(?:\*\*\[[^\]]+\]\s*)?Ý muốn hỏi:\*\*\s*"#, options: .regularExpression) {
            let idea = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            return idea.isEmpty ? nil : idea
        }
        if let range = text.range(of: "Ý muốn hỏi:") {
            let idea = String(text[range.upperBound...])
                .replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return idea.isEmpty ? nil : idea
        }
        return nil
    }

    private static func isPlaceholderLine(_ text: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower == "_chưa có ghi chú._"
            || lower == "_chưa có nội dung._"
            || lower == "_đang tổng hợp..._"
            || lower == "_no transcript recorded._"
    }
}
