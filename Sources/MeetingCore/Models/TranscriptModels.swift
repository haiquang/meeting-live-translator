import Foundation

public enum TargetLanguage: String, CaseIterable, Identifiable, Sendable {
    case vietnamese = "vi"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case chineseSimplified = "zh-Hans"
    case french = "fr"
    case german = "de"
    case spanish = "es"

    public var id: String { rawValue }

    public var displayName: String {
        displayName(in: .vietnamese)
    }

    public func displayName(in appLang: AppLanguage) -> String {
        if appLang.isVietnamese {
            switch self {
            case .vietnamese: return "Tiếng Việt"
            case .english: return "English"
            case .japanese: return "日本語 (Tiếng Nhật)"
            case .korean: return "한국어 (Tiếng Hàn)"
            case .chineseSimplified: return "中文 (Trung giản thể)"
            case .french: return "Français (Tiếng Pháp)"
            case .german: return "Deutsch (Tiếng Đức)"
            case .spanish: return "Español (Tây Ban Nha)"
            }
        }
        switch self {
        case .vietnamese: return "Tiếng Việt"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .chineseSimplified: return "中文 (简体)"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        }
    }

    public var shortBadge: String {
        switch self {
        case .vietnamese: return "VI"
        case .english: return "EN"
        case .japanese: return "JA"
        case .korean: return "KO"
        case .chineseSimplified: return "ZH"
        case .french: return "FR"
        case .german: return "DE"
        case .spanish: return "ES"
        }
    }

    public var promptName: String {
        switch self {
        case .vietnamese: return "Vietnamese"
        case .english: return "English"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .chineseSimplified: return "Simplified Chinese"
        case .french: return "French"
        case .german: return "German"
        case .spanish: return "Spanish"
        }
    }

    public static func from(code: String) -> TargetLanguage? {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.allCases.first { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    public static func shortBadge(for code: String) -> String {
        if let known = from(code: code) {
            return known.shortBadge
        }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "VI" }
        return String(cleaned.prefix(2)).uppercased()
    }

    public static func displayName(for code: String) -> String {
        if let known = from(code: code) {
            return known.displayName
        }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Tiếng Việt" : cleaned
    }

    public static func promptName(for code: String) -> String {
        if let known = from(code: code) {
            return known.promptName
        }
        let cleaned = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Vietnamese" : cleaned
    }
}

public struct TranscriptEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public var text: String
    public var isFinal: Bool
    public var isRefined: Bool
    public var linkedENID: UUID?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        text: String,
        isFinal: Bool = false,
        isRefined: Bool = false,
        linkedENID: UUID? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.text = text
        self.isFinal = isFinal
        self.isRefined = isRefined
        self.linkedENID = linkedENID
    }
}

public struct SummaryNote: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let elapsedStart: Int
    public var elapsedEnd: Int
    public let createdAt: Date
    public var bullets: [String]
    public var rawText: String
    public var isFinal: Bool

    public init(
        id: UUID = UUID(),
        elapsedStart: Int,
        elapsedEnd: Int,
        createdAt: Date = Date(),
        bullets: [String] = [],
        rawText: String = "",
        isFinal: Bool = false
    ) {
        self.id = id
        self.elapsedStart = elapsedStart
        self.elapsedEnd = elapsedEnd
        self.createdAt = createdAt
        self.bullets = bullets
        self.rawText = rawText
        self.isFinal = isFinal
    }

    public var timeRangeLabel: String {
        "\(Self.formatSeconds(elapsedStart)) – \(Self.formatSeconds(elapsedEnd))"
    }

    public static func formatSeconds(_ totalSeconds: Int) -> String {
        let clamped = max(0, totalSeconds)
        if clamped >= 3600 {
            let hours = clamped / 3600
            let mins = (clamped % 3600) / 60
            let secs = clamped % 60
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

public struct StageSummary: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let stageIndex: Int
    public let elapsedStart: Int
    public let elapsedEnd: Int
    public let coveredNoteCount: Int
    public let bullets: [String]
    public let rawText: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        stageIndex: Int,
        elapsedStart: Int,
        elapsedEnd: Int,
        coveredNoteCount: Int,
        bullets: [String],
        rawText: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.stageIndex = stageIndex
        self.elapsedStart = elapsedStart
        self.elapsedEnd = elapsedEnd
        self.coveredNoteCount = coveredNoteCount
        self.bullets = bullets
        self.rawText = rawText
        self.createdAt = createdAt
    }

    public var timeRangeLabel: String {
        "\(SummaryNote.formatSeconds(elapsedStart)) – \(SummaryNote.formatSeconds(elapsedEnd))"
    }
}

public struct QuestionChatMessage: Identifiable, Equatable, Sendable {
    public enum Role: Sendable, Equatable {
        case user
        case assistant
    }

    public let id: UUID
    public let role: Role
    public var text: String
    public let timestamp: Date
    public var isStreaming: Bool

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        timestamp: Date = Date(),
        isStreaming: Bool = false
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.isStreaming = isStreaming
    }
}

public enum SummaryBulletParser {
    private static let leadingHeadersToIgnore: Set<String> = [
        "tóm tắt", "tóm tắt:", "ý chính", "ý chính:", "các ý chính", "các ý chính:",
        "ghi chú", "ghi chú:", "key points", "key points:"
    ]

    private static let skipTokens: Set<String> = [
        "skip",
        "bỏ qua",
        "bo qua",
        "none",
        "no_relevant_content",
        "no relevant content",
        "không có nội dung công việc",
        "khong co noi dung cong viec"
    ]

    private static let streamingBracketSkipPrefixes: [String] = [
        "[SKIP]",
        "[BỎ QUA]",
        "[BO QUA]",
        "[NO_RELEVANT_CONTENT]"
    ]

    private static func normalizeSkipCandidate(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let stripped = stripBulletPrefix(text) {
            text = stripped
        }
        let trimSet = CharacterSet(charactersIn: "[]()`\"'.,!?;: \t\n\r")
        text = text.trimmingCharacters(in: trimSet)
        let collapsed = text
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        return collapsed.lowercased()
    }

    public static func isSkippedInterval(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        if skipTokens.contains(normalizeSkipCandidate(trimmed)) {
            return true
        }

        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !leadingHeadersToIgnore.contains($0.lowercased()) }

        guard !lines.isEmpty else { return false }
        return lines.allSatisfy { skipTokens.contains(normalizeSkipCandidate($0)) }
    }

    public static func isStreamingSkipPrefix(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if isSkippedInterval(trimmed) { return true }

        let upper = trimmed.uppercased()
        if upper.hasPrefix("[") {
            return streamingBracketSkipPrefixes.contains { $0.hasPrefix(upper) }
        }
        return false
    }

    public static func parseBullets(from raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSkippedInterval(trimmed) else { return [] }

        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var explicitBullets: [String] = []
        var nonBulletLines: [String] = []

        for line in lines {
            let lower = line.lowercased()
            if leadingHeadersToIgnore.contains(lower) || skipTokens.contains(normalizeSkipCandidate(line)) {
                continue
            }

            if let stripped = stripBulletPrefix(line) {
                if !stripped.isEmpty && !skipTokens.contains(normalizeSkipCandidate(stripped)) {
                    explicitBullets.append(stripped)
                }
            } else {
                nonBulletLines.append(line)
            }
        }

        if !explicitBullets.isEmpty {
            return explicitBullets
        }

        // Spoken output from outputAudioTranscription often arrives as sentences without newlines
        let joined = nonBulletLines.joined(separator: " ")
        return splitIntoSentences(joined).filter { !skipTokens.contains(normalizeSkipCandidate($0)) }
    }

    private static func stripBulletPrefix(_ line: String) -> String? {
        for prefix in ["- ", "• ", "* ", "– ", "— "] {
            if line.hasPrefix(prefix) {
                return String(line.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        // Numbered list like "1. " or "2) "
        if let range = line.range(of: #"^\d+[\.\)]\s+"#, options: .regularExpression) {
            return String(line[range.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func splitIntoSentences(_ text: String) -> [String] {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        var results: [String] = []
        cleaned.enumerateSubstrings(in: cleaned.startIndex..<cleaned.endIndex, options: .bySentences) { substring, _, _, _ in
            guard let s = substring?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else {
                return
            }
            // Remove leading filler like "Ý chính:" if it slipped into sentence 1
            let lowered = s.lowercased()
            for header in ["tóm tắt:", "ý chính:", "các ý chính:", "ghi chú:"] {
                if lowered.hasPrefix(header) {
                    let remainder = String(s.dropFirst(header.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !remainder.isEmpty {
                        results.append(remainder)
                    }
                    return
                }
            }
            results.append(s)
        }

        return results.isEmpty ? [cleaned] : results
    }
}

public enum AudioSourceOption: Identifiable, Hashable, Sendable {
    case systemAll
    case application(bundleID: String, name: String, pid: pid_t)

    public var id: String {
        switch self {
        case .systemAll:
            return "system-all"
        case let .application(bundleID, _, pid):
            return "\(bundleID)-\(pid)"
        }
    }

    public var displayName: String {
        displayName(in: .vietnamese)
    }

    public func displayName(in lang: AppLanguage) -> String {
        switch self {
        case .systemAll:
            return lang.text("Toàn bộ hệ thống (All Apps)", "All System Audio (All Apps)")
        case let .application(_, name, _):
            return name
        }
    }
}

public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case error(String)

    public var label: String {
        label(in: .vietnamese)
    }

    public func label(in lang: AppLanguage) -> String {
        switch self {
        case .disconnected:
            return lang.text("Chưa kết nối", "Disconnected")
        case .connecting:
            return lang.text("Đang kết nối...", "Connecting...")
        case .connected:
            return lang.text("Đang live", "Live")
        case .reconnecting:
            return lang.text("Đang kết nối lại...", "Reconnecting...")
        case let .error(message):
            return lang.format("Lỗi: {0}", "Error: {0}", message)
        }
    }

    public var isActive: Bool {
        switch self {
        case .connected, .connecting, .reconnecting:
            return true
        case .disconnected, .error:
            return false
        }
    }
}

public enum MeetingExportFormatter {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    public static func markdown(
        en: [TranscriptEntry],
        vi: [TranscriptEntry],
        summaryNotes: [SummaryNote],
        startedAt: Date?,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        stageSummaries: [StageSummary] = [],
        questionMessages: [QuestionChatMessage] = []
    ) -> String {
        let targetName = TargetLanguage.displayName(for: targetLanguageCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)
        var lines: [String] = []
        lines.append("# Meeting Live Transcript & Key Points")
        if let startedAt {
            lines.append("- **Bắt đầu:** \(dateTimeFormatter.string(from: startedAt))")
        }
        lines.append("- **Ngôn ngữ dịch:** \(targetName) (`\(targetLanguageCode)`)")
        lines.append("- **Chuyên ngành dịch:** \(domain.displayName)")
        lines.append("- **Xuất lúc:** \(dateTimeFormatter.string(from: Date()))")
        lines.append("")

        if !stageSummaries.isEmpty {
            lines.append("## Tổng kết theo chặng (\(targetName))")
            for stage in stageSummaries {
                lines.append("### Chặng \(stage.stageIndex) [\(stage.timeRangeLabel)]")
                let bullets = stage.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: stage.rawText) : stage.bullets
                if bullets.isEmpty {
                    lines.append("- _Chưa có nội dung._")
                } else {
                    for bullet in bullets {
                        lines.append("- \(bullet)")
                    }
                }
                lines.append("")
            }
        }

        lines.append("## Ghi chú ý chính theo từng khoảng thời gian (\(targetName))")
        if summaryNotes.isEmpty {
            lines.append("_Chưa có ghi chú._")
        } else {
            for note in summaryNotes {
                lines.append("### [\(note.timeRangeLabel)]")
                let bullets = note.bullets.isEmpty ? SummaryBulletParser.parseBullets(from: note.rawText) : note.bullets
                if bullets.isEmpty {
                    lines.append("- _Đang tổng hợp..._")
                } else {
                    for bullet in bullets {
                        lines.append("- \(bullet)")
                    }
                }
                lines.append("")
            }
        }
        lines.append("")

        lines.append("## Dịch Live (\(targetName))")
        if vi.isEmpty {
            lines.append("_Chưa có nội dung._")
        } else {
            for entry in vi {
                let ts = timeFormatter.string(from: entry.timestamp)
                lines.append("- **[\(ts)]** \(entry.text)")
            }
        }
        lines.append("")

        lines.append("## Transcript Gốc (Original)")
        if en.isEmpty {
            lines.append("_No transcript recorded._")
        } else {
            for entry in en {
                let ts = timeFormatter.string(from: entry.timestamp)
                lines.append("- **[\(ts)]** \(entry.text)")
            }
        }
        lines.append("")

        if !questionMessages.isEmpty {
            lines.append("## Gợi ý câu hỏi đã tạo")
            for msg in questionMessages {
                let ts = timeFormatter.string(from: msg.timestamp)
                let roleLabel = msg.role == .user ? "Ý muốn hỏi" : "Câu hỏi gợi ý"
                lines.append("- **[\(ts)] \(roleLabel):** \(msg.text)")
            }
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }
}

public struct MeetingMinutesMetadata: Equatable, Sendable {
    public let title: String
    public let startedAt: Date?
    public let endedAt: Date
    public let durationSeconds: Int
    public let sourceName: String
    public let targetLanguageCode: String
    public let translationDomainID: String
    public let attendeesHint: String

    public init(
        title: String = "",
        startedAt: Date?,
        endedAt: Date = Date(),
        durationSeconds: Int,
        sourceName: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        attendeesHint: String = ""
    ) {
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.durationSeconds = durationSeconds
        self.sourceName = sourceName
        self.targetLanguageCode = targetLanguageCode
        self.translationDomainID = translationDomainID
        self.attendeesHint = attendeesHint
    }
}

public enum MeetingMinutesFormatter {
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    public static func buildMetadataSection(metadata: MeetingMinutesMetadata) -> String {
        let isVI = metadata.targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix("vi")
        let domain = TranslationDomain.resolve(id: metadata.translationDomainID)
        let targetName = TargetLanguage.displayName(for: metadata.targetLanguageCode)

        let cleanTitle = metadata.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAttendees = metadata.attendeesHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let startRef = metadata.startedAt ?? metadata.endedAt.addingTimeInterval(TimeInterval(-max(0, metadata.durationSeconds)))
        let dateStr = dateFormatter.string(from: startRef)
        let timeWindow = "\(shortTimeFormatter.string(from: startRef)) – \(shortTimeFormatter.string(from: metadata.endedAt))"
        let durationStr = SummaryNote.formatSeconds(metadata.durationSeconds)
        let cleanSource = metadata.sourceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (isVI ? "Họp trực tuyến" : "Online Meeting")
            : metadata.sourceName.trimmingCharacters(in: .whitespacesAndNewlines)

        var lines: [String] = []
        if isVI {
            lines.append("# BIÊN BẢN CUỘC HỌP")
            if !cleanTitle.isEmpty {
                lines.append("**Chủ đề:** \(cleanTitle)")
            }
            lines.append("")
            lines.append("## I. Thông tin chung")
            lines.append("| Mục | Chi tiết |")
            lines.append("| :--- | :--- |")
            lines.append("| **Ngày họp** | \(dateStr) |")
            lines.append("| **Thời gian** | \(timeWindow) (`\(durationStr)`) |")
            lines.append("| **Hình thức / Nguồn** | Trực tuyến (\(escapeTableCell(cleanSource))) |")
            lines.append("| **Ngôn ngữ biên bản** | \(targetName) |")
            if !domain.isDefault {
                lines.append("| **Chuyên ngành** | \(escapeTableCell(domain.displayName)) |")
            }
            lines.append("| **Thành phần tham dự** | \(cleanAttendees.isEmpty ? "_Cần bổ sung_" : escapeTableCell(cleanAttendees)) |")
        } else {
            lines.append("# MINUTES OF MEETING")
            if !cleanTitle.isEmpty {
                lines.append("**Subject:** \(cleanTitle)")
            }
            lines.append("")
            lines.append("## I. Meeting Metadata")
            lines.append("| Field | Details |")
            lines.append("| :--- | :--- |")
            lines.append("| **Date** | \(dateStr) |")
            lines.append("| **Time** | \(timeWindow) (`\(durationStr)`) |")
            lines.append("| **Source / Platform** | Online (\(escapeTableCell(cleanSource))) |")
            lines.append("| **Language** | \(targetName) |")
            if !domain.isDefault {
                lines.append("| **Domain** | \(escapeTableCell(domain.englishName)) |")
            }
            lines.append("| **Attendees** | \(cleanAttendees.isEmpty ? "_TBD_" : escapeTableCell(cleanAttendees)) |")
        }

        return lines.joined(separator: "\n")
    }

    public static func assemble(metadata: MeetingMinutesMetadata, aiBody: String) -> String {
        let header = buildMetadataSection(metadata: metadata)
        let cleaned = cleanAIBody(aiBody)
        if cleaned.isEmpty {
            return header
        }
        return "\(header)\n\n\(cleaned)\n"
    }

    static func cleanAIBody(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        if text.hasPrefix("```") {
            var lines = text.components(separatedBy: .newlines)
            if lines.first?.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("```") == true {
                lines.removeFirst()
            }
            if lines.last?.trimmingCharacters(in: .whitespacesAndNewlines) == "```" {
                lines.removeLast()
            }
            text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // If the model echoed a top heading or Section I metadata table, slice cleanly from Section II onward
        if let sec2Range = text.range(of: #"(?m)^##\s*(II\.|2\.)"#, options: .regularExpression) {
            let prefix = text[..<sec2Range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
            if prefix.hasPrefix("#") || prefix.contains("| :---") || prefix.localizedCaseInsensitiveContains("Thông tin chung") || prefix.localizedCaseInsensitiveContains("Meeting Metadata") {
                text = String(text[sec2Range.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        return text
    }

    private static func escapeTableCell(_ text: String) -> String {
        text.replacingOccurrences(of: "|", with: "\\|")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
