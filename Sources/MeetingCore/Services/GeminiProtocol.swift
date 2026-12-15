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

    public static func generateContentURL(model: String) -> URL? {
        let modelPath = normalizedModelName(model)
        var components = URLComponents()
        components.scheme = "https"
        components.host = "generativelanguage.googleapis.com"
        components.path = "/v1beta/\(modelPath):generateContent"
        return components.url
    }

    public static func normalizedModelName(_ model: String) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("models/") {
            return trimmed
        }
        return "models/\(trimmed)"
    }

    private static let inlineDataMarker = Data("\"inlineData\"".utf8)
    private static let inputTranscriptionMarker = Data("\"inputTranscription\"".utf8)
    private static let outputTranscriptionMarker = Data("\"outputTranscription\"".utf8)
    private static let turnCompleteMarker = Data("\"turnComplete\"".utf8)
    private static let interruptedMarker = Data("\"interrupted\"".utf8)
    private static let goAwayMarker = Data("\"goAway\"".utf8)
    private static let errorMarker = Data("\"error\"".utf8)
    private static let setupCompleteMarker = Data("\"setupComplete\"".utf8)
    private static let textFieldMarker = Data("\"text\"".utf8)

    public static func buildTranslateSetupJSON(
        model: String,
        targetLanguageCode: String,
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        enableTranslationOutput: Bool = true,
        enableContextWindowCompression: Bool = true,
        dynamicContext: String = ""
    ) throws -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        var instructionText: String
        if domain.isDefault {
            instructionText = """
            You are a professional \(targetName) simultaneous interpreter for live meetings and conversations.
            Translate spoken meeting audio accurately into natural, idiomatic \(targetName) by meaning—never literal word-by-word.
            Keep pronouns, speaker intent, and technical terminology consistent across consecutive sentences, and omit meaningless filler words ("uh", "um", "you know") unless they carry emphasis.
            Preserve proper nouns, people's names, product/environment names, and widely used acronyms accurately, using the meeting context to disambiguate fast or slightly muffled speech.
            """
        } else {
            instructionText = """
            You are a specialist \(targetName) simultaneous interpreter in \(domain.englishName).
            Translate spoken meeting audio accurately into natural, idiomatic \(targetName) using the proper \(domain.englishName) terminology and register in \(targetName).
            Keep pronouns, speaker intent, and technical terms consistent across consecutive sentences, omit meaningless filler words, and preserve proper nouns, product/system names, and acronyms accurately using the meeting context.
            Domain guidance: \(domain.promptGuidance)
            """
        }
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            instructionText += "\n\nMeeting glossary & context (keep these terms accurate):\n\(cleanGlossary)"
        }
        let cleanDynamic = dynamicContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanDynamic.isEmpty {
            instructionText += "\n\nOngoing meeting context (recent discussion & established terms — stay consistent with this context; do NOT re-translate this context):\n\(cleanDynamic)"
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

        if enableContextWindowCompression {
            setup["contextWindowCompression"] = [
                "slidingWindow": [String: Any]()
            ]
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
        useAudioModality: Bool = false,
        filterOffTopicChatter: Bool = false
    ) throws -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        var instructionText: String
        if resolvedCode.lowercased().hasPrefix("vi") {
            if filterOffTopicChatter {
                instructionText = """
                Bạn là trợ lý ghi chú cuộc họp theo thời gian thực (real-time meeting key-point note-taker).
                Nhiệm vụ: với mỗi khoảng thời gian (ví dụ 30 giây), chỉ trích xuất 1-4 ý chính quan trọng nhất vừa được nói bằng tiếng Việt thật súc tích theo từng point, KHÔNG viết lại hay lặp lại các đoạn cũ.
                BỘ LỌC NHIỄU CUỘC HỌP (CHẾ ĐỘ LỌC CHỦ ĐỘNG):
                - Chỉ bỏ qua những đoạn RÕ RÀNG không phải nội dung trao đổi chính: kiểm tra kỹ thuật cuộc gọi ("nghe rõ không", "thấy màn hình chưa", mic/loa/mạng lag), chào hỏi đợi mọi người vào họp, hoặc chuyện tán gẫu riêng tư xen ngang lạc hoàn toàn khỏi mạch cuộc họp (ăn trưa, thời tiết, nói chuyện với người bên cạnh).
                - Nếu trong đoạn có ý chính trao đổi: chỉ tóm tắt các ý chính đó.
                - Quy tắc an toàn: nếu phân vân hoặc câu chuyện có thể là nội dung chính đang trao đổi, HÃY TÓM TẮT bình thường — chỉ trả về `[SKIP]` khi chắc chắn 100% cả đoạn chỉ toàn kiểm tra mic/màn hình, chào hỏi đợi người hoặc tán gẫu xen ngang không liên quan.
                """
            } else {
                instructionText = """
                Bạn là trợ lý ghi chú cuộc họp theo thời gian thực (real-time meeting key-point note-taker).
                Nhiệm vụ: với mỗi khoảng thời gian (ví dụ 30 giây), chỉ trích xuất 2-4 ý chính quan trọng nhất vừa được nói bằng tiếng Việt thật súc tích theo từng point, KHÔNG viết lại hay lặp lại các đoạn cũ.
                """
            }
        } else {
            if filterOffTopicChatter {
                instructionText = """
                You are a real-time meeting key-point note-taker.
                Task: for each meeting interval (e.g., 30 seconds), extract ONLY the 1-4 most important newly spoken key points in concise \(targetName) bullet points. NEVER rewrite or repeat earlier intervals.
                OFF-TOPIC NOISE FILTER (OPT-IN MODE):
                - Ignore ONLY unmistakable non-meeting filler: technical call checks ("can you hear me", "can you see my screen", mic/speaker/lag checks), opening/closing waiting-room pleasantries, and obvious personal side-chatter unrelated to the ongoing discussion (lunch, weather, talking to someone nearby).
                - If mixed, summarize the relevant discussion points.
                - Safety rule: if unsure or if the conversation may be the main topic being discussed, SUMMARIZE it normally — output ONLY `[SKIP]` ONLY when 100% certain the entire interval is pure mic/screen checks, waiting-room pleasantries, or unrelated side chatter.
                """
            } else {
                instructionText = """
                You are a real-time meeting key-point note-taker.
                Task: for each meeting interval (e.g., 30 seconds), extract ONLY the 2-4 most important newly spoken key points in concise \(targetName) bullet points. NEVER rewrite or repeat earlier intervals.
                """
            }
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
        plainSpokenStyle: Bool = false,
        recentWorkBullets: [String] = [],
        filterOffTopicChatter: Bool = false
    ) -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        let cleanWork = filterOffTopicChatter
            ? recentWorkBullets.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            : []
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
            if filterOffTopicChatter {
                if plainSpokenStyle {
                    parts.append("Hãy tóm tắt CHỈ những ý chính quan trọng mới được nói trong khung thời gian [\(timeRangeLabel)] thành 1 đến 4 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý chính độc lập), giữ nguyên thuật ngữ chuyên ngành cần thiết. Bỏ qua phần kiểm tra mic/màn hình, chào hỏi đợi người và chuyện tán gẫu xen ngang rõ ràng. Quy tắc an toàn: nếu phân vân hoặc câu chuyện có thể là nội dung chính đang trao đổi, HÃY TÓM TẮT bình thường — chỉ nói đúng từ `SKIP` khi chắc chắn 100% cả đoạn chỉ toàn kiểm tra mic/màn hình, chào hỏi đợi người hoặc tán gẫu xen ngang không liên quan. Không thêm lời dẫn, không dùng ký tự Markdown.")
                } else {
                    parts.append("Hãy note CHỈ các ý chính quan trọng mới được nói trong khung thời gian [\(timeRangeLabel)] thành 1 đến 4 gạch đầu dòng tiếng Việt thật ngắn gọn (mỗi dòng bắt đầu bằng `- `), giữ nguyên thuật ngữ chuyên ngành cần thiết. Bỏ qua phần kiểm tra mic/màn hình, chào hỏi đợi người và chuyện tán gẫu xen ngang rõ ràng. Quy tắc an toàn: nếu phân vân hoặc câu chuyện có thể là nội dung chính đang trao đổi, HÃY TÓM TẮT bình thường — chỉ trả về đúng `[SKIP]` khi chắc chắn 100% cả đoạn chỉ toàn kiểm tra mic/màn hình, chào hỏi đợi người hoặc tán gẫu xen ngang không liên quan. Không thêm tiêu đề hay lời dẫn.")
                }
            } else {
                if plainSpokenStyle {
                    parts.append("Hãy tóm tắt CHỈ những ý chính mới được nói trong khung thời gian [\(timeRangeLabel)] thành 2 đến 4 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý chính độc lập), giữ nguyên thuật ngữ chuyên ngành cần thiết. Không cần câu mở đầu hay kết thúc, không dùng ký tự Markdown.")
                } else {
                    parts.append("Hãy note CHỈ các ý chính mới được nói trong khung thời gian [\(timeRangeLabel)] thành 2 đến 4 gạch đầu dòng tiếng Việt thật ngắn gọn (mỗi dòng bắt đầu bằng `- `), giữ nguyên thuật ngữ chuyên ngành cần thiết. Không thêm tiêu đề hay lời dẫn.")
                }
            }
            if !domain.isDefault {
                parts.append("Chuyên ngành cuộc họp: \(domain.displayName) (\(domain.englishName)). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Ngữ cảnh:\n\(cleanGlossary)")
            }
            if !cleanWork.isEmpty {
                parts.append("Mạch chủ đề gần nhất (CHỈ dùng làm neo chủ đề để nhận biết chuyện xen ngang lạc đề, KHÔNG tóm tắt lại):\n- " + cleanWork.joined(separator: "\n- "))
            }
            if !contextText.isEmpty {
                parts.append("Ngữ cảnh 5–10 giây ngay trước đó (CHỈ dùng để hiểu mạch câu/đại từ, TUYỆT ĐỐI KHÔNG tóm tắt lại phần này):\n\(contextText)")
            }
            parts.append("Nội dung chính cần tóm tắt trong đoạn [\(timeRangeLabel)]:\n\(windowText)")
        } else {
            if filterOffTopicChatter {
                if plainSpokenStyle {
                    parts.append("Summarize ONLY the new relevant key points spoken in [\(timeRangeLabel)] into 1 to 4 ultra-concise \(targetName) sentences (each sentence = 1 independent key point). Ignore unmistakable mic/screen checks, waiting-room pleasantries, and obvious unrelated side chatter. Safety rule: if unsure or if the conversation may be the main topic being discussed, SUMMARIZE it normally — output ONLY the word `SKIP` ONLY when 100% certain the entire segment is pure mic/screen checks, waiting-room greetings, or unrelated side chatter. No intro/outro filler and no Markdown symbols.")
                } else {
                    parts.append("Summarize ONLY the new relevant key points spoken in [\(timeRangeLabel)] into 1 to 4 concise \(targetName) bullet points (each line starting with `- `). Ignore unmistakable mic/screen checks, waiting-room pleasantries, and obvious unrelated side chatter. Safety rule: if unsure or if the conversation may be the main topic being discussed, SUMMARIZE it normally — output ONLY `[SKIP]` ONLY when 100% certain the entire segment is pure mic/screen checks, waiting-room greetings, or unrelated side chatter. No titles or intro filler.")
                }
            } else {
                if plainSpokenStyle {
                    parts.append("Summarize ONLY the new key points spoken in [\(timeRangeLabel)] into 2 to 4 ultra-concise \(targetName) sentences (each sentence = 1 independent key point). No intro/outro filler and no Markdown symbols.")
                } else {
                    parts.append("Summarize ONLY the new key points spoken in [\(timeRangeLabel)] into 2 to 4 concise \(targetName) bullet points (each line starting with `- `). No titles or intro filler.")
                }
            }
            if !domain.isDefault {
                parts.append("Domain context: \(domain.englishName). Use accurate \(domain.englishName) terminology in \(targetName). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Context:\n\(cleanGlossary)")
            }
            if !cleanWork.isEmpty {
                parts.append("Recent discussion context (ONLY use as a topic anchor to distinguish the main topic from unrelated side talk, DO NOT re-summarize):\n- " + cleanWork.joined(separator: "\n- "))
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
        plainSpokenStyle: Bool = false,
        filterOffTopicChatter: Bool = false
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
            let filterClause = filterOffTopicChatter ? ", loại bỏ các đoạn test mic hoặc tán gẫu xen ngang nếu còn sót," : ""
            if plainSpokenStyle {
                parts.append("Hãy tổng hợp chuỗi ghi chú cuộc họp trong Chặng \(stageIndex) [\(timeRangeLabel)] thành 3 đến 5 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý cốt lõi). Tập trung vào quyết định, vướng mắc, mốc thời gian, người phụ trách và số liệu\(filterClause) giữ nguyên thuật ngữ chuyên ngành cần thiết. Không mở đầu/kết thúc, không dùng ký tự Markdown.")
            } else {
                parts.append("Hãy tổng hợp chuỗi ghi chú cuộc họp trong Chặng \(stageIndex) [\(timeRangeLabel)] thành 3 đến 5 gạch đầu dòng tiếng Việt cô đọng nhất (mỗi dòng bắt đầu bằng `- `). Tập trung vào quyết định đã chốt, vướng mắc, mốc thời gian, người phụ trách và số liệu\(filterClause); giữ nguyên thuật ngữ chuyên ngành cần thiết. Không thêm tiêu đề hay lời dẫn.")
            }
            if !domain.isDefault {
                parts.append("Chuyên ngành cuộc họp: \(domain.displayName) (\(domain.englishName)). \(domain.promptGuidance)")
            }
            if !cleanGlossary.isEmpty {
                parts.append("Glossary/Ngữ cảnh:\n\(cleanGlossary)")
            }
            parts.append("Chi tiết các mốc trong Chặng \(stageIndex) [\(timeRangeLabel)]:\n\(cleanNotes)")
        } else {
            let filterClause = filterOffTopicChatter ? " while discarding any stray mic checks or unrelated side chatter" : ""
            if plainSpokenStyle {
                parts.append("Compress the meeting notes from Stage \(stageIndex) [\(timeRangeLabel)] into 3 to 5 ultra-concise \(targetName) sentences (each sentence = 1 core takeaway), focusing on decisions, blockers, timelines, owners, and numbers\(filterClause). No intro/outro and no Markdown symbols.")
            } else {
                parts.append("Compress the meeting notes from Stage \(stageIndex) [\(timeRangeLabel)] into 3 to 5 concise \(targetName) bullet points (each starting with `- `), focusing on decisions, blockers, timelines, owners, and numbers\(filterClause). Preserve domain terms. No titles or intro filler.")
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

    public static func buildMeetingMinutesSystemInstruction(
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        filterOffTopicChatter: Bool = false
    ) -> String {
        let resolvedCode = targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: translationDomainID)

        var instructionText: String
        if resolvedCode.lowercased().hasPrefix("vi") {
            if filterOffTopicChatter {
                instructionText = """
                Bạn là thư ký điều hành cấp cao chuyên lập Biên bản cuộc họp (Minutes of Meeting) chuẩn mực doanh nghiệp bằng tiếng Việt.
                Nhiệm vụ: từ các tóm tắt cuộc họp, tổng hợp theo chủ đề thành biên bản súc tích, khách quan, mạch lạc và có thể hành động ngay.
                Nguyên tắc lọc nhiễu & biên tập: RÀ SOÁT và LOẠI BỎ TRIỆT ĐỂ mọi chuyện cá nhân, tán gẫu đời thường ngoài lề (ăn uống, thời tiết, gia đình, chuyện riêng tư), xã giao chào hỏi/đợi người vào họp, câu đùa ngoài lề và kiểm tra kỹ thuật mic/màn hình khỏi biên bản; CHỈ giữ lại mục tiêu, thảo luận chính, quyết định và Action Items.
                Nguyên tắc tuyệt đối: KHÔNG bịa tên người tham dự, deadline, con số hoặc quyết định không có trong dữ liệu nguồn; nếu thiếu người phụ trách hoặc hạn chót thì ghi rõ "Chưa xác định".
                """
            } else {
                instructionText = """
                Bạn là thư ký điều hành cấp cao chuyên lập Biên bản cuộc họp (Minutes of Meeting) chuẩn mực doanh nghiệp bằng tiếng Việt.
                Nhiệm vụ: từ các tóm tắt cuộc họp, tổng hợp theo chủ đề thành biên bản súc tích, khách quan, mạch lạc và có thể hành động ngay.
                Nguyên tắc tuyệt đối: KHÔNG bịa tên người tham dự, deadline, con số hoặc quyết định không có trong dữ liệu nguồn; nếu thiếu người phụ trách hoặc hạn chót thì ghi rõ "Chưa xác định".
                """
            }
        } else {
            if filterOffTopicChatter {
                instructionText = """
                You are a senior executive meeting secretary producing well-structured, objective, action-oriented Minutes of Meeting (MoM) in \(targetName).
                Task: synthesize meeting summaries thematically into clear executive minutes.
                Editorial noise filter: Screen out and EXCLUDE residual unrelated personal chatter, casual waiting-room greetings, off-topic jokes, and mic/screen checks from source notes or fallback transcripts; retain all substantive discussions, decisions, risks, and Action Items.
                Strict rule: NEVER invent attendee names, deadlines, numbers, or decisions not present in the source notes; write "TBD" when an owner or due date is unstated.
                """
            } else {
                instructionText = """
                You are a senior executive meeting secretary producing well-structured, objective, action-oriented Minutes of Meeting (MoM) in \(targetName).
                Task: synthesize meeting summaries thematically into clear executive minutes.
                Strict rule: NEVER invent attendee names, deadlines, numbers, or decisions not present in the source notes; write "TBD" when an owner or due date is unstated.
                """
            }
        }
        if !domain.isDefault {
            instructionText += "\n\nDomain specialty: \(domain.englishName). Use accurate \(domain.englishName) terminology in \(targetName). \(domain.promptGuidance)"
        }
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanGlossary.isEmpty {
            instructionText += "\n\nMeeting glossary & context:\n\(cleanGlossary)"
        }
        return instructionText
    }

    public static func buildMeetingMinutesSetupJSON(
        model: String,
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        glossary: String,
        useAudioModality: Bool = false,
        filterOffTopicChatter: Bool = false
    ) throws -> String {
        let instructionText = buildMeetingMinutesSystemInstruction(
            targetLanguageCode: targetLanguageCode,
            translationDomainID: translationDomainID,
            glossary: glossary,
            filterOffTopicChatter: filterOffTopicChatter
        )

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

    public static func buildMeetingMinutesPrompt(
        stageSummariesText: [String],
        recentSummaryNotesText: [String],
        fallbackTranscriptLines: [String],
        questionHistoryText: [String],
        metadata: MeetingMinutesMetadata,
        glossary: String,
        plainSpokenStyle: Bool = false,
        filterOffTopicChatter: Bool = false
    ) -> String {
        let resolvedCode = metadata.targetLanguageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "vi" : metadata.targetLanguageCode
        let targetName = TargetLanguage.promptName(for: resolvedCode)
        let domain = TranslationDomain.resolve(id: metadata.translationDomainID)
        let cleanTitle = metadata.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAttendees = metadata.attendeesHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)

        var parts: [String] = []
        if resolvedCode.lowercased().hasPrefix("vi") {
            if plainSpokenStyle {
                parts.append("""
                Dựa trên nội dung tóm tắt cuộc họp bên dưới, hãy viết phần nội dung Biên bản cuộc họp tiếng Việt theo 6 mục đánh số từ II đến VII (không viết lại phần I Thông tin chung và không dùng bảng Markdown):
                II. Tóm tắt điều hành (2-4 câu tổng quan mục tiêu và kết quả chính)
                III. Nội dung thảo luận chính (gom nhóm theo chủ đề, nêu bối cảnh, ý chính và vướng mắc)
                IV. Các quyết định đã thống nhất
                V. Kế hoạch hành động (nêu rõ Hạng mục, Người phụ trách, Thời hạn; ghi Chưa xác định nếu chưa nêu)
                VI. Vấn đề tồn đọng & Câu hỏi mở
                VII. Bước tiếp theo
                """)
            } else {
                parts.append("""
                Dựa trên nội dung tóm tắt cuộc họp bên dưới, hãy biên tập thành Biên bản cuộc họp chuẩn chuyên nghiệp bằng tiếng Việt. Bắt đầu ngay từ Mục II (KHÔNG lặp lại tiêu đề lớn hay Mục I Thông tin chung vì hệ thống đã tạo sẵn) và trình bày đúng cấu trúc Markdown sau:

                ## II. Tóm tắt điều hành (Executive Summary)
                (2–4 câu tổng quan mục tiêu cuộc họp, kết luận lớn nhất và trạng thái chung)

                ## III. Nội dung thảo luận chính
                (Gom nhóm theo từng chủ đề bằng tiêu đề phụ `### 3.1 ...`, KHÔNG chép lại máy móc từng mốc 30 giây; mỗi chủ đề nêu ngắn gọn: Bối cảnh, Các ý chính đã thảo luận, Rủi ro / Vướng mắc nếu có)

                ## IV. Các quyết định đã thống nhất
                (Liệt kê rõ các chốt/đồng thuận cuối cùng; dùng blockquote `> ` cho quyết định quan trọng; nếu chưa có quyết định chốt thì ghi `_Chưa có quyết định chính thức được chốt._`)

                ## V. Kế hoạch hành động (Action Items)
                (Trình bày dạng bảng Markdown: `| STT | Hạng mục công việc | Người phụ trách (PIC) | Thời hạn | Ghi chú |`. Ghi `Chưa xác định` nếu dữ liệu không nêu rõ PIC hoặc thời hạn)

                ## VI. Vấn đề tồn đọng & Câu hỏi mở
                (Các điểm cần kiểm tra thêm hoặc hoãn sang buổi sau)

                ## VII. Bước tiếp theo
                (2–4 gạch đầu dòng hành động tiếp theo)
                """)
            }
        } else {
            if plainSpokenStyle {
                parts.append("""
                Synthesize the meeting summaries below into structured Minutes of Meeting in \(targetName) starting at Section II through VII (do NOT repeat Section I metadata and avoid pipe tables):
                II. Executive Summary (2-4 sentences)
                III. Key Discussions (grouped by theme)
                IV. Decisions Made
                V. Action Items (Task, Owner/PIC, Due Date; write TBD if unstated)
                VI. Open Issues & Parking Lot
                VII. Next Steps
                """)
            } else {
                parts.append("""
                Synthesize the meeting summaries below into executive Minutes of Meeting (MoM) in \(targetName). Start directly at Section II (do NOT repeat the document title or Section I metadata table) using this exact Markdown structure:

                ## II. Executive Summary
                (2-4 concise sentences on meeting purpose, main outcome, and status)

                ## III. Key Discussions
                (Group thematically with `### 3.1 ...` subheadings rather than copying 30s timestamps; cover context, key points, and blockers/risks)

                ## IV. Decisions Made
                (List clear decisions using bullets or `> ` blockquotes; write `_No formal decisions finalized._` if none)

                ## V. Action Items
                (Markdown table: `| # | Task / Deliverable | Owner (PIC) | Due Date | Notes |`. Use `TBD` if owner or deadline was not stated)

                ## VI. Open Questions & Parking Lot
                (Unresolved items or deferred topics)

                ## VII. Next Steps
                (2-4 clear follow-up bullets)
                """)
            }
        }

        if !domain.isDefault {
            parts.append("Domain specialty: \(domain.englishName). Use accurate \(domain.englishName) terminology in \(targetName). \(domain.promptGuidance)")
        }
        if !cleanTitle.isEmpty {
            parts.append("Meeting subject/title: \(cleanTitle)")
        }
        if !cleanAttendees.isEmpty {
            parts.append("Known attendees/participants: \(cleanAttendees)")
        }
        if !cleanGlossary.isEmpty {
            parts.append("Glossary/Context:\n\(cleanGlossary)")
        }

        if filterOffTopicChatter {
            if resolvedCode.lowercased().hasPrefix("vi") {
                parts.append("Lưu ý biên tập: Bỏ qua mọi chi tiết tán gẫu ngoài lề không liên quan, chào hỏi đợi người hoặc kiểm tra mic/màn hình nếu còn sót trong dữ liệu nguồn.")
            } else {
                parts.append("Editorial filter: Omit any residual unrelated side small talk, waiting-room greetings, or mic/screen checks if present in the source data.")
            }
        }

        let cleanStages = stageSummariesText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanStages.isEmpty {
            parts.append("Stage summaries (high-level chronological blocks):\n" + cleanStages.joined(separator: "\n"))
        }

        let cleanNotes = recentSummaryNotesText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanNotes.isEmpty {
            parts.append("Detailed interval summary notes:\n" + cleanNotes.joined(separator: "\n"))
        } else {
            let cleanTranscript = fallbackTranscriptLines
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !cleanTranscript.isEmpty {
                parts.append("Meeting transcript (fallback source):\n" + cleanTranscript.joined(separator: "\n"))
            }
        }

        let cleanQuestions = questionHistoryText
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanQuestions.isEmpty {
            parts.append("Topics raised by the user during the call:\n- " + cleanQuestions.joined(separator: "\n- "))
        }

        return parts.joined(separator: "\n\n")
    }

    public static func parseServerMessage(_ data: Data) -> GeminiServerEvent {
        if data.count > 2048,
           data.range(of: inlineDataMarker) != nil,
           data.range(of: inputTranscriptionMarker) == nil,
           data.range(of: outputTranscriptionMarker) == nil,
           data.range(of: turnCompleteMarker) == nil,
           data.range(of: interruptedMarker) == nil,
           data.range(of: goAwayMarker) == nil,
           data.range(of: errorMarker) == nil,
           data.range(of: setupCompleteMarker) == nil,
           data.range(of: textFieldMarker) == nil {
            return .unknown
        }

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

    public static func buildMeetingMinutesGenerateContentBody(
        model: String = "gemini-4-hydrogen",
        targetLanguageCode: String = "vi",
        translationDomainID: String = TranslationDomain.defaultID,
        stageSummariesText: [String],
        recentSummaryNotesText: [String],
        fallbackTranscriptLines: [String],
        questionHistoryText: [String],
        metadata: MeetingMinutesMetadata,
        glossary: String,
        filterOffTopicChatter: Bool = false
    ) throws -> Data {
        let systemInstruction = buildMeetingMinutesSystemInstruction(
            targetLanguageCode: targetLanguageCode,
            translationDomainID: translationDomainID,
            glossary: glossary,
            filterOffTopicChatter: filterOffTopicChatter
        )
        let prompt = buildMeetingMinutesPrompt(
            stageSummariesText: stageSummariesText,
            recentSummaryNotesText: recentSummaryNotesText,
            fallbackTranscriptLines: fallbackTranscriptLines,
            questionHistoryText: questionHistoryText,
            metadata: metadata,
            glossary: glossary,
            plainSpokenStyle: false,
            filterOffTopicChatter: filterOffTopicChatter
        )

        let isGemmaModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .contains("gemma")

        var payload: [String: Any]
        if isGemmaModel {
            let combinedText = "\(systemInstruction)\n\n---\n\n\(prompt)"
            payload = [
                "contents": [
                    [
                        "role": "user",
                        "parts": [
                            ["text": combinedText]
                        ]
                    ]
                ],
                "generationConfig": [
                    "temperature": 0.25
                ]
            ]
        } else {
            payload = [
                "systemInstruction": [
                    "parts": [
                        ["text": systemInstruction]
                    ]
                ],
                "contents": [
                    [
                        "role": "user",
                        "parts": [
                            ["text": prompt]
                        ]
                    ]
                ],
                "generationConfig": [
                    "temperature": 0.25
                ]
            ]
        }
        return try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
    }

    public static func parseGenerateContentResponse(_ data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let rawPreview = String(data: data, encoding: .utf8)?.prefix(200) ?? ""
            throw NSError(
                domain: "GeminiProtocol",
                code: -2,
                userInfo: [NSLocalizedDescriptionKey: "Phản hồi Gemini không hợp lệ: \(rawPreview)"]
            )
        }

        if let errorObj = root["error"] as? [String: Any] {
            let message = (errorObj["message"] as? String) ?? "Lỗi từ Gemini generateContent API"
            let code = (errorObj["code"] as? Int) ?? -3
            throw NSError(
                domain: "GeminiProtocol",
                code: code,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        if let candidates = root["candidates"] as? [[String: Any]], let first = candidates.first {
            if let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                let texts = parts.compactMap { $0["text"] as? String }.filter { !$0.isEmpty }
                let joined = texts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !joined.isEmpty {
                    return joined
                }
            }
            if let finishReason = first["finishReason"] as? String, !finishReason.isEmpty {
                throw NSError(
                    domain: "GeminiProtocol",
                    code: -4,
                    userInfo: [NSLocalizedDescriptionKey: "Gemini không trả về nội dung (\(finishReason))."]
                )
            }
        }

        throw NSError(
            domain: "GeminiProtocol",
            code: -5,
            userInfo: [NSLocalizedDescriptionKey: "Gemini không trả về nội dung biên bản."]
        )
    }

    private static func encodeJSONString(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        guard let string = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "GeminiProtocol", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode JSON UTF-8"])
        }
        return string
    }
}
