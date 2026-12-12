import Foundation

public enum GoogleDriveMinutesFormat: String, CaseIterable, Sendable, Codable, Identifiable {
    case docx
    case pdf
    case markdown

    public var id: String { rawValue }

    public var fileExtension: String {
        switch self {
        case .docx: return "docx"
        case .pdf: return "pdf"
        case .markdown: return "md"
        }
    }

    public var mimeType: String {
        switch self {
        case .docx:
            return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case .pdf:
            return "application/pdf"
        case .markdown:
            return "text/markdown; charset=utf-8"
        }
    }
}

public struct GoogleDriveTokens: Codable, Sendable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var connectedEmail: String?
    public var grantedScope: String

    public init(
        accessToken: String,
        refreshToken: String,
        expiresAt: Date,
        connectedEmail: String? = nil,
        grantedScope: String = ""
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.connectedEmail = connectedEmail
        self.grantedScope = grantedScope
    }

    public var isExpiredOrExpiringSoon: Bool {
        Date().addingTimeInterval(60) >= expiresAt
    }
}

public struct GoogleDriveSyncFilePayload: Sendable {
    public let fileName: String
    public let mimeType: String
    public let data: Data

    public init(fileName: String, mimeType: String, data: Data) {
        self.fileName = fileName
        self.mimeType = mimeType
        self.data = data
    }
}

public struct GoogleDriveSyncResult: Sendable {
    public let dayFolderID: String
    public let dayFolderName: String
    public let rootFolderName: String
    public let dayFolderURL: URL
    public let uploadedFileNames: [String]
    public let syncedAt: Date

    public init(
        dayFolderID: String,
        dayFolderName: String,
        rootFolderName: String,
        dayFolderURL: URL,
        uploadedFileNames: [String],
        syncedAt: Date = Date()
    ) {
        self.dayFolderID = dayFolderID
        self.dayFolderName = dayFolderName
        self.rootFolderName = rootFolderName
        self.dayFolderURL = dayFolderURL
        self.uploadedFileNames = uploadedFileNames
        self.syncedAt = syncedAt
    }
}

public enum GoogleDriveError: LocalizedError, Sendable {
    case missingClientCredentials
    case browserLaunchFailed
    case cancelled
    case timedOut
    case stateMismatch
    case authorizationDenied(String)
    case notConnected
    case missingRefreshToken
    case invalidFolderInput
    case apiError(statusCode: Int, message: String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingClientCredentials:
            return "Vui lòng nhập Google OAuth Client ID trước khi kết nối."
        case .browserLaunchFailed:
            return "Không thể mở trình duyệt để đăng nhập Google."
        case .cancelled:
            return "Đã hủy đăng nhập Google Drive."
        case .timedOut:
            return "Quá thời gian chờ xác thực Google Drive (180s)."
        case .stateMismatch:
            return "Xác thực OAuth không khớp tham số bảo mật (state mismatch)."
        case let .authorizationDenied(reason):
            return "Google từ chối cấp quyền: \(reason)"
        case .notConnected:
            return "Chưa kết nối tài khoản Google Drive. Hãy vào Cài đặt để đăng nhập."
        case .missingRefreshToken:
            return "Phiên Google Drive đã hết hạn và thiếu refresh token. Hãy ngắt kết nối rồi đăng nhập lại."
        case .invalidFolderInput:
            return "Tên thư mục hoặc Folder ID Google Drive không hợp lệ."
        case let .apiError(statusCode, message):
            return "Google Drive API lỗi (\(statusCode)): \(message)"
        case .invalidResponse:
            return "Phản hồi từ Google Drive API không hợp lệ."
        }
    }
}

public enum GoogleDriveFileNaming {
    public static func dailyFolderName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd"
        return formatter.string(from: date)
    }

    public static func dateTimePrefix(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd_HHmm"
        return formatter.string(from: date)
    }

    public static func extractFolderID(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let foldersRange = trimmed.range(of: "/folders/") {
            let tail = trimmed[foldersRange.upperBound...]
            let candidate = tail.split(whereSeparator: { $0 == "/" || $0 == "?" || $0 == "#" || $0 == "&" }).first
            if let candidate {
                let clean = String(candidate).trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.count >= 8 { return clean }
            }
        }

        if let idRange = trimmed.range(of: "id=") {
            let tail = trimmed[idRange.upperBound...]
            let candidate = tail.split(whereSeparator: { $0 == "&" || $0 == "#" }).first
            if let candidate {
                let clean = String(candidate).trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.count >= 8 { return clean }
            }
        }

        // Reject arbitrary URLs without a recognized folder pattern
        if trimmed.contains("://") || trimmed.contains("/") || trimmed.contains(" ") {
            return nil
        }

        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        guard trimmed.count >= 8, trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return trimmed
    }

    public static func sanitizeFileComponent(_ raw: String, maxLength: Int = 80) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "\r", "\n", "\t"]
        var cleanedScalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                cleanedScalars.append(" ")
            } else {
                let ch = Character(scalar)
                if forbidden.contains(ch) {
                    cleanedScalars.append(" ")
                } else {
                    cleanedScalars.append(scalar)
                }
            }
        }

        let collapsed = String(cleanedScalars)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))

        guard !collapsed.isEmpty else { return "" }
        if collapsed.count <= maxLength {
            return collapsed
        }
        let endIdx = collapsed.index(collapsed.startIndex, offsetBy: maxLength)
        return String(collapsed[..<endIdx]).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }

    public static func resolveMeetingTitle(
        explicitTitle: String?,
        minutesMarkdown: String,
        isVietnamese: Bool
    ) -> String {
        if let explicit = explicitTitle {
            let sanitized = sanitizeFileComponent(explicit)
            if !sanitized.isEmpty {
                return sanitized
            }
        }

        let fieldPrefixes = [
            "**chủ đề:**", "**chủ đề**:", "chủ đề:",
            "**subject:**", "**subject**:", "subject:",
            "**topic:**", "**topic**:", "topic:",
            "**tiêu đề:**", "**tiêu đề**:", "tiêu đề:",
            "**title:**", "**title**:", "title:"
        ]

        let genericHeadings: Set<String> = [
            "biên bản cuộc họp",
            "minutes of meeting",
            "meeting minutes",
            "thông tin chung",
            "meeting metadata"
        ]

        let lines = minutesMarkdown.components(separatedBy: .newlines)
        for rawLine in lines {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = String(line.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let lower = line.lowercased()
            for prefix in fieldPrefixes {
                if lower.hasPrefix(prefix) {
                    let value = String(line.dropFirst(prefix.count))
                        .replacingOccurrences(of: "**", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let sanitized = sanitizeFileComponent(value)
                    if !sanitized.isEmpty {
                        return sanitized
                    }
                }
            }
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("# ") else { continue }
            var heading = String(line.dropFirst(2))
                .replacingOccurrences(of: "**", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            for genericPrefix in ["biên bản cuộc họp:", "biên bản cuộc họp -", "meeting minutes:", "meeting minutes -", "minutes of meeting:", "minutes of meeting -"] {
                if heading.lowercased().hasPrefix(genericPrefix) {
                    heading = String(heading.dropFirst(genericPrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }

            if !heading.isEmpty, !genericHeadings.contains(heading.lowercased()) {
                let sanitized = sanitizeFileComponent(heading)
                if !sanitized.isEmpty {
                    return sanitized
                }
            }
        }

        return isVietnamese ? "Cuộc họp" : "Meeting"
    }

    public static func transcriptFileName(
        startedAt: Date,
        title: String,
        isVietnamese: Bool,
        timeZone: TimeZone = .current
    ) -> String {
        let prefix = dateTimePrefix(for: startedAt, timeZone: timeZone)
        let sanitized = sanitizeFileComponent(title)
        let finalTitle = sanitized.isEmpty ? (isVietnamese ? "Cuộc họp" : "Meeting") : sanitized
        let suffix = isVietnamese ? "Transcript & Dịch" : "Transcript & Translation"
        return "\(prefix) - \(finalTitle) - \(suffix).md"
    }

    public static func minutesFileName(
        startedAt: Date,
        title: String,
        format: GoogleDriveMinutesFormat,
        isVietnamese: Bool,
        timeZone: TimeZone = .current
    ) -> String {
        let prefix = dateTimePrefix(for: startedAt, timeZone: timeZone)
        let sanitized = sanitizeFileComponent(title)
        let finalTitle = sanitized.isEmpty ? (isVietnamese ? "Cuộc họp" : "Meeting") : sanitized
        let suffix = isVietnamese ? "Biên bản" : "Minutes"
        return "\(prefix) - \(finalTitle) - \(suffix).\(format.fileExtension)"
    }

    public static func escapeDriveQueryLiteral(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
    }

    public static func buildMultipartUploadBody(
        metadataJSON: Data,
        mimeType: String,
        fileData: Data,
        boundary: String
    ) -> Data {
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Type: application/json; charset=UTF-8\r\n\r\n".utf8))
        body.append(metadataJSON)
        body.append(Data("\r\n--\(boundary)\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}

public enum GoogleDriveOAuthConfig {
    public static let infoPlistClientIDKey = "MLTGoogleDriveClientID"
    public static let infoPlistClientSecretKey = "MLTGoogleDriveClientSecret"

    public struct ResolvedCredentials: Sendable, Equatable {
        public let clientID: String
        public let clientSecret: String
        public let isCustom: Bool
        public let useFullScope: Bool
    }

    public static func builtInCredentials(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> (clientID: String, clientSecret: String) {
        let envID = (environment["GOOGLE_DRIVE_CLIENT_ID"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !envID.isEmpty {
            let envSecret = (environment["GOOGLE_DRIVE_CLIENT_SECRET"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return (envID, envSecret)
        }

        let plistID = (bundle.object(forInfoDictionaryKey: infoPlistClientIDKey) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !plistID.isEmpty {
            let plistSecret = (bundle.object(forInfoDictionaryKey: infoPlistClientSecretKey) as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (plistID, plistSecret)
        }
        return ("", "")
    }

    public static var hasBuiltInCredentials: Bool {
        !builtInCredentials().clientID.isEmpty
    }

    public static func resolve(
        customClientID: String,
        customClientSecret: String,
        customUseFullScope: Bool,
        builtIn: (clientID: String, clientSecret: String) = builtInCredentials()
    ) -> ResolvedCredentials {
        let trimmedCustomID = customClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustomID.isEmpty {
            let trimmedCustomSecret = customClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            return ResolvedCredentials(
                clientID: trimmedCustomID,
                clientSecret: trimmedCustomSecret,
                isCustom: true,
                useFullScope: customUseFullScope
            )
        }

        let builtInID = builtIn.clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let builtInSecret = builtIn.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        return ResolvedCredentials(
            clientID: builtInID,
            clientSecret: builtInSecret,
            isCustom: false,
            // Built-in verified app always uses drive.file so Google Cloud Verification stays CASA-free
            useFullScope: false
        )
    }
}
