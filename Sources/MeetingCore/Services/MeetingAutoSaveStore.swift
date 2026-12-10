import Foundation

public final class MeetingAutoSaveStore: @unchecked Sendable {
    public static var defaultDirectoryPath: String {
        if let docsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            return docsURL
                .appendingPathComponent("MeetingLiveTranslator", isDirectory: true)
                .appendingPathComponent("Sessions", isDirectory: true)
                .path
        }
        return (NSHomeDirectory() as NSString)
            .appendingPathComponent("Documents/MeetingLiveTranslator/Sessions")
    }

    private static let fileNameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return formatter
    }()

    private let ioQueue = DispatchQueue(label: "com.meetinglivetranslator.autosave", qos: .utility)
    private var activeFileURL: URL?
    private var activeDirectoryPath: String?

    public init() {}

    public func saveAsync(
        markdown: String,
        sessionStartedAt: Date,
        directoryPath: String,
        completion: (@Sendable (Result<URL, Error>) -> Void)? = nil
    ) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            do {
                let fileURL = try self.writeSync(
                    markdown: markdown,
                    sessionStartedAt: sessionStartedAt,
                    directoryPath: directoryPath
                )
                completion?(.success(fileURL))
            } catch {
                completion?(.failure(error))
            }
        }
    }

    @discardableResult
    public func flushSync(
        markdown: String,
        sessionStartedAt: Date,
        directoryPath: String
    ) -> URL? {
        ioQueue.sync {
            try? writeSync(
                markdown: markdown,
                sessionStartedAt: sessionStartedAt,
                directoryPath: directoryPath
            )
        }
    }

    public func resetSession() {
        ioQueue.async { [weak self] in
            self?.activeFileURL = nil
            self?.activeDirectoryPath = nil
        }
    }

    public func saveMinutesAsync(
        markdown: String,
        sessionStartedAt: Date,
        directoryPath: String,
        completion: (@Sendable (Result<URL, Error>) -> Void)? = nil
    ) {
        ioQueue.async {
            do {
                let trimmed = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
                let expandedDir = trimmed.isEmpty
                    ? Self.defaultDirectoryPath
                    : (trimmed as NSString).expandingTildeInPath
                let dirURL = URL(fileURLWithPath: expandedDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let timestamp = Self.fileNameFormatter.string(from: sessionStartedAt)
                let fileURL = dirURL.appendingPathComponent("bien-ban-\(timestamp).md", isDirectory: false)
                try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
                completion?(.success(fileURL))
            } catch {
                completion?(.failure(error))
            }
        }
    }

    public func saveMinutesAsync(
        markdown: String,
        to fileURL: URL,
        completion: (@Sendable (Result<URL, Error>) -> Void)? = nil
    ) {
        ioQueue.async {
            do {
                let dirURL = fileURL.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
                completion?(.success(fileURL))
            } catch {
                completion?(.failure(error))
            }
        }
    }

    private func resolveFileURL(directoryPath: String, sessionStartedAt: Date) -> URL {
        let trimmed = directoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let expandedDir = trimmed.isEmpty
            ? Self.defaultDirectoryPath
            : (trimmed as NSString).expandingTildeInPath

        if let existing = activeFileURL, activeDirectoryPath == expandedDir {
            return existing
        }

        let dirURL = URL(fileURLWithPath: expandedDir, isDirectory: true)
        let timestamp = Self.fileNameFormatter.string(from: sessionStartedAt)
        let fileURL = dirURL.appendingPathComponent("meeting-\(timestamp).md", isDirectory: false)
        activeFileURL = fileURL
        activeDirectoryPath = expandedDir
        return fileURL
    }

    private func writeSync(
        markdown: String,
        sessionStartedAt: Date,
        directoryPath: String
    ) throws -> URL {
        let fileURL = resolveFileURL(directoryPath: directoryPath, sessionStartedAt: sessionStartedAt)
        let dirURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        try markdown.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }
}
