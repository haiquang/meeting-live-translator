import Foundation

public struct MinutesGenerationResult: Equatable, Sendable {
    public let text: String
    public let usedModel: String
    public let attemptCount: Int

    public init(text: String, usedModel: String, attemptCount: Int) {
        self.text = text
        self.usedModel = usedModel
        self.attemptCount = attemptCount
    }
}

public final class GeminiMinutesClient: @unchecked Sendable {
    public static let defaultPrimaryModel = "gemini-4-hydrogen"
    public static let defaultFallbackModels = ["gemini-3.8-flash", "gemma-4-31b-it"]

    private let lock = NSLock()
    private var activeSession: URLSession?
    private var activeTask: URLSessionDataTask?

    public init() {}

    deinit {
        cancel()
    }

    public func cancel() {
        lock.lock()
        let task = activeTask
        let session = activeSession
        activeTask = nil
        activeSession = nil
        lock.unlock()

        task?.cancel()
        session?.invalidateAndCancel()
    }

    public static func buildModelChain(
        primaryModel: String,
        fallbackModels: [String] = defaultFallbackModels
    ) -> [String] {
        let cleanPrimary = primaryModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawList = [cleanPrimary.isEmpty ? defaultPrimaryModel : cleanPrimary] + fallbackModels

        var seen = Set<String>()
        var ordered: [String] = []
        for item in rawList {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let normalizedKey = GeminiProtocol.normalizedModelName(trimmed).lowercased()
            if seen.insert(normalizedKey).inserted {
                ordered.append(trimmed)
            }
        }
        return ordered
    }

    public static func displayName(for modelID: String) -> String {
        let bare = GeminiProtocol.normalizedModelName(modelID)
            .replacingOccurrences(of: "models/", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch bare.lowercased() {
        case "gemini-4-hydrogen":
            return "Gemini 4 Hydrogen"
        case "gemini-3.8-flash":
            return "Gemini 3.8 Flash"
        case "gemma-4-31b-it":
            return "Gemma 4 31B"
        case "gemini-2.5-pro":
            return "Gemini 2.5 Pro"
        case "gemini-2.5-flash":
            return "Gemini 2.5 Flash"
        default:
            return bare.isEmpty ? "Gemini 4 Hydrogen" : bare
        }
    }

    public func generateMinutes(
        apiKey: String,
        model: String,
        fallbackModels: [String] = GeminiMinutesClient.defaultFallbackModels,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        stageSummariesText: [String],
        recentSummaryNotesText: [String],
        fallbackTranscriptLines: [String],
        questionHistoryText: [String],
        metadata: MeetingMinutesMetadata,
        glossary: String,
        filterOffTopicChatter: Bool = false,
        onStatusUpdate: (@Sendable (String) -> Void)? = nil
    ) async throws -> MinutesGenerationResult {
        cancel()

        let chain = Self.buildModelChain(primaryModel: model, fallbackModels: fallbackModels)
        return try await Self.executeWithRetryAndFallback(
            models: chain,
            maxAttemptsPerModel: 2,
            retryDelayNanoseconds: 1_500_000_000,
            onStatus: onStatusUpdate
        ) { [self] modelID in
            try await self.performSingleModelRequest(
                apiKey: apiKey,
                model: modelID,
                targetLanguageCode: targetLanguageCode,
                translationDomainID: translationDomainID,
                stageSummariesText: stageSummariesText,
                recentSummaryNotesText: recentSummaryNotesText,
                fallbackTranscriptLines: fallbackTranscriptLines,
                questionHistoryText: questionHistoryText,
                metadata: metadata,
                glossary: glossary,
                filterOffTopicChatter: filterOffTopicChatter
            )
        }
    }

    public static func executeWithRetryAndFallback(
        models: [String],
        maxAttemptsPerModel: Int = 2,
        retryDelayNanoseconds: UInt64 = 1_500_000_000,
        onStatus: (@Sendable (String) -> Void)? = nil,
        operation: (String) async throws -> String
    ) async throws -> MinutesGenerationResult {
        let resolvedModels = models.isEmpty ? [defaultPrimaryModel] : models
        let maxAttempts = max(1, maxAttemptsPerModel)
        var totalAttempts = 0
        var failureNotes: [String] = []

        for (modelIndex, modelID) in resolvedModels.enumerated() {
            let modelName = displayName(for: modelID)
            if modelIndex == 0 {
                onStatus?("Đang tạo biên bản bằng \(modelName)...")
            } else {
                onStatus?("Chuyển sang model dự phòng \(modelName)...")
            }

            for attempt in 1...maxAttempts {
                try Task.checkCancellation()
                totalAttempts += 1
                do {
                    let output = try await operation(modelID)
                    return MinutesGenerationResult(
                        text: output,
                        usedModel: modelID,
                        attemptCount: totalAttempts
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let message = error.localizedDescription
                    if shouldAbortImmediately(error) {
                        throw error
                    }

                    failureNotes.append("\(modelName): \(message)")

                    let hasNextModel = (modelIndex + 1) < resolvedModels.count
                    let shouldSkipRetry = shouldSkipRetryAndFallback(error)

                    if attempt < maxAttempts && !shouldSkipRetry {
                        onStatus?("\(modelName) gặp lỗi tạm thời, đang thử lại (lần \(attempt + 1))...")
                        if retryDelayNanoseconds > 0 {
                            try await Task.sleep(nanoseconds: retryDelayNanoseconds)
                        }
                        continue
                    }

                    if hasNextModel {
                        let nextName = displayName(for: resolvedModels[modelIndex + 1])
                        onStatus?("\(modelName) không khả dụng — chuyển sang \(nextName)...")
                    }
                    break
                }
            }
        }

        let summary = failureNotes.last ?? "Lỗi không xác định"
        let triedList = resolvedModels.map { displayName(for: $0) }.joined(separator: " → ")
        throw NSError(
            domain: "GeminiMinutesClient",
            code: -10,
            userInfo: [
                NSLocalizedDescriptionKey: "Không thể tạo biên bản sau khi đã thử các model (\(triedList)): \(summary)"
            ]
        )
    }

    private static func shouldAbortImmediately(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.code == 401 || ns.code == 403 {
            return true
        }
        let msg = error.localizedDescription.lowercased()
        return msg.contains("api key not valid")
            || msg.contains("permission_denied")
            || msg.contains("invalid api key")
    }

    private static func shouldSkipRetryAndFallback(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.code == 404 || ns.code == 429 || ns.code == 400 {
            return true
        }
        let msg = error.localizedDescription.lowercased()
        return msg.contains("quota")
            || msg.contains("resource_exhausted")
            || msg.contains("not found")
            || msg.contains("not supported")
            || msg.contains("rate limit")
    }

    private func performSingleModelRequest(
        apiKey: String,
        model: String,
        targetLanguageCode: String,
        translationDomainID: String,
        stageSummariesText: [String],
        recentSummaryNotesText: [String],
        fallbackTranscriptLines: [String],
        questionHistoryText: [String],
        metadata: MeetingMinutesMetadata,
        glossary: String,
        filterOffTopicChatter: Bool = false
    ) async throws -> String {
        guard let url = GeminiProtocol.generateContentURL(model: model) else {
            throw NSError(
                domain: "GeminiMinutesClient",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "URL Gemini generateContent không hợp lệ cho model '\(model)'."]
            )
        }

        let bodyData = try GeminiProtocol.buildMeetingMinutesGenerateContentBody(
            model: model,
            targetLanguageCode: targetLanguageCode,
            translationDomainID: translationDomainID,
            stageSummariesText: stageSummariesText,
            recentSummaryNotesText: recentSummaryNotesText,
            fallbackTranscriptLines: fallbackTranscriptLines,
            questionHistoryText: questionHistoryText,
            metadata: metadata,
            glossary: glossary,
            filterOffTopicChatter: filterOffTopicChatter
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = bodyData
        request.timeoutInterval = 120

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 150
        let session = URLSession(configuration: config)

        let responseData: Data
        let urlResponse: URLResponse
        do {
            (responseData, urlResponse) = try await withTaskCancellationHandler {
                try await performRequest(request, using: session)
            } onCancel: { [weak self] in
                self?.cancel()
            }
        } catch {
            clearSession(session)
            throw error
        }

        clearSession(session)

        if let http = urlResponse as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if let root = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any],
               let errorObj = root["error"] as? [String: Any],
               let message = errorObj["message"] as? String {
                throw NSError(
                    domain: "GeminiMinutesClient",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode): \(message)"]
                )
            }
            let rawText = String(data: responseData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw NSError(
                domain: "GeminiMinutesClient",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Lỗi API HTTP \(http.statusCode): \(rawText.prefix(200))"]
            )
        }

        return try GeminiProtocol.parseGenerateContentResponse(responseData)
    }

    private func performRequest(_ request: URLRequest, using session: URLSession) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let dataTask = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let response, let data else {
                    continuation.resume(throwing: NSError(
                        domain: "GeminiMinutesClient",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "Không nhận được phản hồi từ Gemini API."]
                    ))
                    return
                }
                continuation.resume(returning: (data, response))
            }

            lock.lock()
            activeSession = session
            activeTask = dataTask
            lock.unlock()

            dataTask.resume()
        }
    }

    private func clearSession(_ session: URLSession) {
        lock.lock()
        if activeSession === session {
            activeTask = nil
            activeSession = nil
        }
        lock.unlock()
        session.finishTasksAndInvalidate()
    }
}
