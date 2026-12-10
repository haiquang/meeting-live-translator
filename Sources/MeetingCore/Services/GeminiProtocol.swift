import Foundation

public enum GeminiServerEvent: Equatable, Sendable {
    case setupComplete
    case serverContent(
        inputText: String?,
        outputText: String?,
        modelText: String?,
        turnComplete: Bool,
        interrupted: Bool
    )
    case goAway(timeLeft: String?)
    case error(message: String)
    case unknown
}

public enum GeminiProtocol {
    public static func webSocketURL(apiKey: String) -> URL? {
        var components = URLComponents()
        components.scheme = "wss"
        components.host = "generativelanguage.googleapis.com"
        components.path = "/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey)
        ]
        return components.url
    }

    public static func normalizedModelName(_ model: String) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("models/") {
            return trimmed
        }
        return "models/\(trimmed)"
    }

    public static func buildTranslateSetupJSON(
        model: String,
        targetLanguageCode: String,
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        enableTranslationOutput: Bool = true
    ) throws -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        var instructionText: String
        if domain.isDefault {
            instructionText = """
            You are a professional \(targetName) simultaneous interpreter for live meetings and conversations.
            Translate spoken meeting audio accurately into natural, idiomatic \(targetName) by meaning—never literal word-by-word.
            Preserve proper nouns, product names, and widely used acronyms cleanly.
            """
        } else {
            instructionText = """
            You are a specialist \(targetName) simultaneous interpreter in \(domain.englishName).
            Translate spoken meeting audio accurately into natural, idiomatic \(targetName) using the proper \(domain.englishName) terminology and register in \(targetName).
            Domain guidance: \(domain.promptGuidance)
            """
        }
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            instructionText += "\n\nMeeting glossary & context (keep these terms accurate):\n\(cleanGlossary)"
        }

        var setup: [String: Any] = [
            "model": normalizedModelName(model),
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "translationConfig": [
                    "targetLanguageCode": resolvedCode,
                    "echoTargetLanguage": false
                ]
            ],
            "systemInstruction": [
                "parts": [
                    ["text": instructionText]
                ]
            ],
            "inputAudioTranscription": [:]
        ]

        if enableTranslationOutput {
            setup["outputAudioTranscription"] = [:]
        }

        let payload: [String: Any] = ["setup": setup]
        return try encodeJSONString(payload)
    }

    public static func buildRealtimeAudioJSON(pcm16Data: Data) throws -> String {
        let payload: [String: Any] = [
            "realtimeInput": [
                "audio": [
                    "data": pcm16Data.base64EncodedString(),
                    "mimeType": "audio/pcm;rate=16000"
                ]
            ]
        ]
        return try encodeJSONString(payload)
    }

    public static func buildSummarySetupJSON(
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        useAudioModality: Bool = false
    ) throws -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        var instructionText: String
        if resolvedCode.lowercased().hasPrefix("vi") {
            instructionText = """
            Bạn là trợ lý ghi chú cuộc họp theo thời gian thực (real-time meeting key-point note-taker).
            Nhiệm vụ: với mỗi khoảng thời gian (ví dụ 30 giây), chỉ trích xuất 2-4 ý chính quan trọng nhất vừa được nói bằng tiếng Việt thật súc tích theo từng point, KHÔNG viết lại hay lặp lại các đoạn cũ.
            """
        } else {
            instructionText = """
            You are a real-time meeting key-point note-taker.
            Task: for each meeting interval (e.g., 30 seconds), extract ONLY the 2-4 most important newly spoken key points in concise \(targetName) bullet points. NEVER rewrite or repeat earlier intervals.
            """
        }
        if !domain.isDefault {
            instructionText += "\n\nDomain context: \(domain.englishName). Use accurate \(domain.englishName) terminology in \(targetName). \(domain.promptGuidance)"
        }
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            instructionText += "\n\nMeeting glossary & context:\n\(cleanGlossary)"
        }

        var setup: [String: Any] = [
            "model": normalizedModelName(model),
            "generationConfig": [
                "responseModalities": [useAudioModality ? "AUDIO" : "TEXT"]
            ],
            "systemInstruction": [
                "parts": [
                    ["text": instructionText]
                ]
            ]
        ]

        if useAudioModality {
            setup["outputAudioTranscription"] = [:]
        }

        let payload: [String: Any] = ["setup": setup]
        return try encodeJSONString(payload)
    }

    public static func buildClientTextTurnJSON(text: String) throws -> String {
        let payload: [String: Any] = [
            "clientContent": [
                "turns": [
                    [
                        "role": "user",
                        "parts": [
                            ["text": text]
                        ]
                    ]
                ],
                "turnComplete": true
            ]
        ]
        return try encodeJSONString(payload)
    }

    public static func buildIntervalNotesPrompt(
        previousContextLines: [String],
        windowLines: [String],
        timeRangeLabel: String,
        glossary: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        plainSpokenStyle: Bool = false
    ) -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        let contextText = previousContextLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let windowText = windowLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)

        var parts: [String] = []
        if resolvedCode.lowercased().hasPrefix("vi") {
            if plainSpokenStyle {
                parts.append("Hãy tóm tắt CHỈ những ý chính mới được nói trong khung thời gian [\(timeRangeLabel)] thành 2 đến 4 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý chính độc lập), giữ nguyên thuật ngữ chuyên ngành cần thiết. Không cần câu mở đầu hay kết thúc, không dùng ký tự Markdown.")
            } else {
                parts.append("Hãy note CHỈ các ý chính mới được nói trong khung thời gian [\(timeRangeLabel)] thành 2 đến 4 gạch đầu dòng tiếng Việt thật ngắn gọn (mỗi dòng bắt đầu bằng `- `), giữ nguyên thuật ngữ chuyên ngành cần thiết. Không thêm tiêu đề hay lời dẫn.")
            }
            if !domain.isDefault {
                parts.append("Chuyên ngành cuộc họp: \(domain.displayName) (\(domain.englishName)). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Ngữ cảnh:\n\(cleanGlossary)")
            }
            if !contextText.isEmpty {
                parts.append("Ngữ cảnh 5–10 giây ngay trước đó (CHỈ dùng để hiểu mạch câu/đại từ, TUYỆT ĐỐI KHÔNG tóm tắt lại phần này):\n\(contextText)")
            }
            parts.append("Nội dung chính cần tóm tắt trong đoạn [\(timeRangeLabel)]:\n\(windowText)")
        } else {
            if plainSpokenStyle {
                parts.append("Summarize ONLY the new key points spoken in [\(timeRangeLabel)] into 2 to 4 ultra-concise \(targetName) sentences (each sentence = 1 independent key point). No intro/outro filler and no Markdown symbols.")
            } else {
                parts.append("Summarize ONLY the new key points spoken in [\(timeRangeLabel)] into 2 to 4 concise \(targetName) bullet points (each line starting with `- `). No titles or intro filler.")
            }
            if !domain.isDefault {
                parts.append("Domain context: \(domain.englishName). Use accurate \(domain.englishName) terminology in \(targetName). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Context:\n\(cleanGlossary)")
            }
            if !contextText.isEmpty {
                parts.append("Previous 5–10s context (ONLY for continuity/pronoun resolution, DO NOT summarize this part):\n\(contextText)")
            }
            parts.append("Target transcript segment [\(timeRangeLabel)] to summarize in \(targetName):\n\(windowText)")
        }

        return parts.joined(separator: "\n\n")
    }

    public static func buildStageCompressionPrompt(
        stageIndex: Int,
        timeRangeLabel: String,
        intervalNotesText: [String],
        glossary: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        plainSpokenStyle: Bool = false
    ) -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)
        let cleanNotes = intervalNotesText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)

        var parts: [String] = []
        if resolvedCode.lowercased().hasPrefix("vi") {
            if plainSpokenStyle {
                parts.append("Hãy tổng hợp chuỗi ghi chú cuộc họp trong Chặng \(stageIndex) [\(timeRangeLabel)] thành 3 đến 5 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý cốt lõi). Tập trung vào quyết định, vướng mắc, mốc thời gian, người phụ trách và số liệu, giữ nguyên thuật ngữ chuyên ngành cần thiết. Không mở đầu/kết thúc, không dùng ký tự Markdown.")
            } else {
                parts.append("Hãy tổng hợp chuỗi ghi chú cuộc họp trong Chặng \(stageIndex) [\(timeRangeLabel)] thành 3 đến 5 gạch đầu dòng tiếng Việt cô đọng nhất (mỗi dòng bắt đầu bằng `- `). Tập trung vào quyết định đã chốt, vướng mắc, mốc thời gian, người phụ trách và số liệu; giữ nguyên thuật ngữ chuyên ngành cần thiết. Không thêm tiêu đề hay lời dẫn.")
            }
            if !domain.isDefault {
                parts.append("Chuyên ngành cuộc họp: \(domain.displayName) (\(domain.englishName)). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Ngữ cảnh:\n\(cleanGlossary)")
            }
            parts.append("Chi tiết các mốc trong Chặng \(stageIndex) [\(timeRangeLabel)]:\n\(cleanNotes)")
        } else {
            if plainSpokenStyle {
                parts.append("Compress the meeting notes from Stage \(stageIndex) [\(timeRangeLabel)] into 3 to 5 ultra-concise \(targetName) sentences (each sentence = 1 core takeaway), focusing on decisions, blockers, timelines, owners, and numbers. No intro/outro and no Markdown symbols.")
            } else {
                parts.append("Compress the meeting notes from Stage \(stageIndex) [\(timeRangeLabel)] into 3 to 5 concise \(targetName) bullet points (each starting with `- `), focusing on decisions, blockers, timelines, owners, and numbers. Preserve domain terms. No titles or intro filler.")
            }
            if !domain.isDefault {
                parts.append("Domain context: \(domain.englishName). Use accurate \(domain.englishName) terminology in \(targetName). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Context:\n\(cleanGlossary)")
            }
            parts.append("Interval notes for Stage \(stageIndex) [\(timeRangeLabel)]:\n\(cleanNotes)")
        }

        return parts.joined(separator: "\n\n")
    }

    public static func buildRefineSetupJSON(
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        useAudioModality: Bool = false
    ) throws -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        var instructionText: String
        if resolvedCode.lowercased().hasPrefix("vi") {
            if domain.isDefault {
                instructionText = """
                Bạn là biên dịch viên cao cấp chuyên dịch hội họp sang tiếng Việt chuẩn xác, tự nhiên theo đúng ngữ cảnh.
                Khi nhận một câu gốc kèm ngữ cảnh cuộc họp, chỉ trả về DUY NHẤT câu dịch tiếng Việt hoàn chỉnh.
                Không thêm lời giải thích, không ngoặc kép, không mở đầu bằng nhãn như "Bản dịch:".
                Giữ nguyên tên riêng và thuật ngữ viết tắt phổ biến khi phù hợp.
                """
            } else {
                instructionText = """
                Bạn là biên dịch viên cao cấp chuyên ngành \(domain.displayName) (\(domain.englishName)), chuyên dịch hội họp sang tiếng Việt chuẩn xác và tự nhiên theo đúng ngữ cảnh chuyên ngành.
                Hướng dẫn chuyên ngành: \(domain.promptGuidance)
                Khi nhận một câu gốc kèm ngữ cảnh cuộc họp, chỉ trả về DUY NHẤT câu dịch tiếng Việt hoàn chỉnh.
                Không thêm lời giải thích, không ngoặc kép, không mở đầu bằng nhãn như "Bản dịch:".
                """
            }
        } else {
            if domain.isDefault {
                instructionText = """
                You are a senior conference interpreter translating into natural, accurate \(targetName) with full meeting context.
                When given a spoken sentence and recent meeting context, return ONLY the single complete \(targetName) translation.
                Do not add explanations, quotes, or prefixes like "Translation:".
                """
            } else {
                instructionText = """
                You are a senior specialist interpreter in \(domain.englishName) translating into natural, accurate \(targetName) with full meeting context.
                Domain guidance: \(domain.promptGuidance)
                Use authentic \(domain.englishName) terminology in \(targetName).
                When given a spoken sentence and recent meeting context, return ONLY the single complete \(targetName) translation.
                Do not add explanations, quotes, or prefixes like "Translation:".
                """
            }
        }
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            instructionText += "\n\nMeeting glossary & context:\n\(cleanGlossary)"
        }

        var setup: [String: Any] = [
            "model": normalizedModelName(model),
            "generationConfig": [
                "responseModalities": [useAudioModality ? "AUDIO" : "TEXT"]
            ],
            "systemInstruction": [
                "parts": [
                    ["text": instructionText]
                ]
            ]
        ]

        if useAudioModality {
            setup["outputAudioTranscription"] = [:]
        }

        let payload: [String: Any] = ["setup": setup]
        return try encodeJSONString(payload)
    }

    public static func buildRefineTranslationPrompt(
        sentenceToTranslate: String,
        draftVietnamese: String?,
        recentEnglishContext: [String],
        recentSummaryBullets: [String],
        glossary: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        plainSpokenStyle: Bool = false
    ) -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)
        var parts: [String] = []

        if resolvedCode.lowercased().hasPrefix("vi") {
            if plainSpokenStyle {
                parts.append("Dựa vào ngữ cảnh cuộc họp bên dưới, hãy dịch chuẩn xác và tự nhiên câu mục tiêu sang một câu tiếng Việt hoàn chỉnh. Chỉ đọc duy nhất câu dịch, không giải thích.")
            } else {
                parts.append("Dựa vào ngữ cảnh cuộc họp bên dưới, hãy dịch chuẩn xác và tự nhiên câu mục tiêu sang tiếng Việt (chỉ trả về duy nhất câu dịch tiếng Việt, không ngoặc kép, không giải thích).")
            }
        } else {
            parts.append("Using the meeting context below, translate the target sentence accurately and naturally into \(targetName). Return ONLY the final \(targetName) translation with no quotes or explanation.")
        }

        if !domain.isDefault {
            parts.append("Domain specialty: \(domain.englishName) — Translate into \(targetName) using proper domain terminology. \(domain.promptGuidance)")
        }

        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            parts.append("Glossary/Context:\n\(cleanGlossary)")
        }

        let summaryLines = recentSummaryBullets
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !summaryLines.isEmpty {
            parts.append("Recent meeting key points:\n- " + summaryLines.joined(separator: "\n- "))
        }

        let enContext = recentEnglishContext
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !enContext.isEmpty {
            parts.append("Preceding spoken context (ONLY for continuity & pronouns):\n" + enContext.joined(separator: "\n"))
        }

        if let draft = draftVietnamese?.trimmingCharacters(in: .whitespacesAndNewlines), !draft.isEmpty {
            parts.append("Instant rough draft translation (refine for accuracy & natural \(targetName)):\n\(draft)")
        }

        parts.append("Target sentence to translate accurately into \(targetName):\n\(sentenceToTranslate.trimmingCharacters(in: .whitespacesAndNewlines))")

        return parts.joined(separator: "\n\n")
    }

    public static func buildQuestionCoachSetupJSON(
        model: String,
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        useAudioModality: Bool = false
    ) throws -> String {
        let domain = TranslationDomain.resolve(id: translationDomainID)
        var instructionText = """
        You are a live meeting speaking coach.
        Given meeting summary notes, recent lines from the original meeting transcript (to identify the exact spoken language and domain terms), and the user's rough question topic, generate 1 to 2 short, natural spoken-style questions in the EXACT language of the original transcript (default to English if no transcript is available yet).
        Make the questions conversational, polite, and immediately ready to speak aloud on a call.
        Output ONLY the spoken questions with zero preamble, zero explanation, and zero translation back to another language.
        """
        if !domain.isDefault {
            instructionText += "\n\nDomain context: \(domain.englishName) (\(domain.promptGuidance))"
        }
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            instructionText += "\n\nMeeting glossary & context:\n\(cleanGlossary)"
        }

        var setup: [String: Any] = [
            "model": normalizedModelName(model),
            "generationConfig": [
                "responseModalities": [useAudioModality ? "AUDIO" : "TEXT"]
            ],
            "systemInstruction": [
                "parts": [
                    ["text": instructionText]
                ]
            ]
        ]

        if useAudioModality {
            setup["outputAudioTranscription"] = [:]
        }

        let payload: [String: Any] = ["setup": setup]
        return try encodeJSONString(payload)
    }

    public static func buildSpokenQuestionPrompt(
        userIdea: String,
        summaryNotesText: [String],
        recentOriginalLines: [String],
        glossary: String,
        translationDomainID: String = TranslationDomain.defaultID,
        plainSpokenStyle: Bool = false,
        stageSummariesText: [String] = []
    ) -> String {
        let domain = TranslationDomain.resolve(id: translationDomainID)
        var parts: [String] = []

        if plainSpokenStyle {
            parts.append("Using the meeting summary and the language of the original transcript below, formulate 1 or 2 short, natural spoken questions addressing the user's topic in the EXACT language of the original transcript (English if unclear). Output only the spoken questions with no Markdown symbols and no intro text.")
        } else {
            parts.append("Using the meeting summary and the language of the original transcript below, formulate 2 short, natural spoken-style question options addressing the user's topic in the EXACT language of the original transcript (English if unclear). Put each option on its own line starting with `• `. No preamble or explanation.")
        }

        if !domain.isDefault {
            parts.append("Domain context: \(domain.englishName) (\(domain.promptGuidance))")
        }

        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            parts.append("Glossary/Context:\n\(cleanGlossary)")
        }

        let cleanStages = stageSummariesText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanStages.isEmpty {
            parts.append("Earlier meeting stage summaries (high-level history):\n" + cleanStages.joined(separator: "\n"))
        }

        let cleanSummary = summaryNotesText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanSummary.isEmpty {
            parts.append("Meeting summary context:\n" + cleanSummary.joined(separator: "\n"))
        }

        let cleanOriginal = recentOriginalLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanOriginal.isEmpty {
            parts.append("Recent original transcript (match this exact spoken language and terminology):\n" + cleanOriginal.joined(separator: "\n"))
        }

        parts.append("User wants to ask about:\n\(userIdea.trimmingCharacters(in: .whitespacesAndNewlines))")

        return parts.joined(separator: "\n\n")
    }

    public static func parseServerMessage(_ data: Data) -> GeminiServerEvent {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .unknown
        }

        if let errorObj = root["error"] as? [String: Any] {
            let message = (errorObj["message"] as? String) ?? "Lỗi từ Gemini server"
            return .error(message: message)
        }

        if root["setupComplete"] != nil {
            return .setupComplete
        }

        if let goAway = root["goAway"] as? [String: Any] {
            let timeLeft = goAway["timeLeft"] as? String
            return .goAway(timeLeft: timeLeft)
        }

        if let serverContent = root["serverContent"] as? [String: Any] {
            let inputTranscription = serverContent["inputTranscription"] as? [String: Any]
            let inputText = inputTranscription?["text"] as? String

            let outputTranscription = serverContent["outputTranscription"] as? [String: Any]
            let outputText = outputTranscription?["text"] as? String

            var modelTexts: [String] = []
            if let modelTurn = serverContent["modelTurn"] as? [String: Any],
               let parts = modelTurn["parts"] as? [[String: Any]] {
                for part in parts {
                    if let text = part["text"] as? String, !text.isEmpty {
                        modelTexts.append(text)
                    }
                }
            }

            let modelText = modelTexts.isEmpty ? nil : modelTexts.joined()
            let turnComplete = (serverContent["turnComplete"] as? Bool) ?? false
            let interrupted = (serverContent["interrupted"] as? Bool) ?? false

            return .serverContent(
                inputText: inputText,
                outputText: outputText,
                modelText: modelText,
                turnComplete: turnComplete,
                interrupted: interrupted
            )
        }

        return .unknown
    }

    private static func encodeJSONString(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        guard let string = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "GeminiProtocol", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode JSON UTF-8"])
        }
        return string
    }
}
