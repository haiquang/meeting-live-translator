import XCTest
@testable import MeetingCore

final class CoreTests: XCTestCase {
    func testTranslateSetupJSONStructure() throws {
        let jsonString = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "vi",
            glossary: "Project Atlas, K8s"
        )
        let data = try XCTUnwrap(jsonString.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])

        XCTAssertEqual(setup["model"] as? String, "models/gemini-4-live-translate")
        XCTAssertNotNil(setup["inputAudioTranscription"])
        XCTAssertNotNil(setup["outputAudioTranscription"])

        let genConfig = try XCTUnwrap(setup["generationConfig"] as? [String: Any])
        XCTAssertEqual(genConfig["responseModalities"] as? [String], ["AUDIO"])

        let transConfig = try XCTUnwrap(genConfig["translationConfig"] as? [String: Any])
        XCTAssertEqual(transConfig["targetLanguageCode"] as? String, "vi")
        XCTAssertEqual(transConfig["echoTargetLanguage"] as? Bool, false)

        let transcriptOnlyJSON = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "vi",
            glossary: "",
            enableTranslationOutput: false
        )
        let transcriptOnlyData = try XCTUnwrap(transcriptOnlyJSON.data(using: .utf8))
        let transcriptOnlyRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: transcriptOnlyData) as? [String: Any])
        let transcriptOnlySetup = try XCTUnwrap(transcriptOnlyRoot["setup"] as? [String: Any])
        XCTAssertNotNil(transcriptOnlySetup["inputAudioTranscription"])
        XCTAssertNil(transcriptOnlySetup["outputAudioTranscription"])
    }

    func testSummarySetupJSONStructure() throws {
        let textModeJSON = try GeminiProtocol.buildSummarySetupJSON(
            model: "models/gemini-4-live",
            glossary: "",
            useAudioModality: false
        )
        let textData = try XCTUnwrap(textModeJSON.data(using: .utf8))
        let textRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: textData) as? [String: Any])
        let textSetup = try XCTUnwrap(textRoot["setup"] as? [String: Any])

        XCTAssertEqual(textSetup["model"] as? String, "models/gemini-4-live")
        XCTAssertNil(textSetup["contextWindowCompression"])
        XCTAssertNil(textSetup["outputAudioTranscription"])
        let textGenConfig = try XCTUnwrap(textSetup["generationConfig"] as? [String: Any])
        XCTAssertEqual(textGenConfig["responseModalities"] as? [String], ["TEXT"])

        let audioFallbackJSON = try GeminiProtocol.buildSummarySetupJSON(
            model: "models/gemini-4-live",
            glossary: "K8s",
            useAudioModality: true
        )
        let audioData = try XCTUnwrap(audioFallbackJSON.data(using: .utf8))
        let audioRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: audioData) as? [String: Any])
        let audioSetup = try XCTUnwrap(audioRoot["setup"] as? [String: Any])
        XCTAssertNotNil(audioSetup["outputAudioTranscription"])
        let audioGenConfig = try XCTUnwrap(audioSetup["generationConfig"] as? [String: Any])
        XCTAssertEqual(audioGenConfig["responseModalities"] as? [String], ["AUDIO"])
    }

    func testParseServerMessages() throws {
        let setupData = Data(#"{"setupComplete":{}}"#.utf8)
        XCTAssertEqual(GeminiProtocol.parseServerMessage(setupData), .setupComplete)

        let translatePayload = Data(#"""
        {
          "serverContent": {
            "inputTranscription": { "text": "Let's ship tomorrow." },
            "outputTranscription": { "text": "Hãy phát hành vào ngày mai." },
            "turnComplete": true
          }
        }
        """#.utf8)
        XCTAssertEqual(
            GeminiProtocol.parseServerMessage(translatePayload),
            .serverContent(
                inputText: "Let's ship tomorrow.",
                outputText: "Hãy phát hành vào ngày mai.",
                modelText: nil,
                turnComplete: true,
                interrupted: false
            )
        )

        let summaryPayload = Data(#"""
        {
          "serverContent": {
            "modelTurn": {
              "parts": [
                { "text": "**Chủ đề:** " },
                { "text": "Lịch release" }
              ]
            },
            "turnComplete": false
          }
        }
        """#.utf8)
        XCTAssertEqual(
            GeminiProtocol.parseServerMessage(summaryPayload),
            .serverContent(
                inputText: nil,
                outputText: nil,
                modelText: "**Chủ đề:** Lịch release",
                turnComplete: false,
                interrupted: false
            )
        )

        let goAwayData = Data(#"{"goAway":{"timeLeft":"10.0s"}}"#.utf8)
        XCTAssertEqual(GeminiProtocol.parseServerMessage(goAwayData), .goAway(timeLeft: "10.0s"))
    }

    func testPCMConverterDownsample48kStereoTo16kMono() {
        // 4800 frames at 48kHz = 0.1s -> should become 1600 frames at 16kHz = 3200 bytes
        let frameCount = 4800
        var left = [Float](repeating: 0, count: frameCount)
        var right = [Float](repeating: 0, count: frameCount)
        for i in 0..<frameCount {
            let val = sinf(Float(i) * 0.05) * 0.5
            left[i] = val
            right[i] = val
        }

        let pcmData = PCMConverter.convertToPCM16kMono(
            floatChannels: [left, right],
            sourceSampleRate: 48_000.0
        )

        XCTAssertEqual(pcmData.count, 3200)
        let rms = PCMConverter.normalizedRMS(pcm16Data: pcmData)
        XCTAssertGreaterThan(rms, 0.2)
    }

    func testAudioChunkerAndVADWithPreRoll() {
        let chunker = AudioChunkerAndVAD(
            chunkByteSize: 3200,
            rmsThreshold: 0.01,
            hangoverChunks: 2,
            preRollChunks: 2
        )

        let silence = Data(repeating: 0, count: 3200)
        // First 3 silent chunks should be held only in 2-chunk pre-roll, nothing emitted yet
        XCTAssertTrue(chunker.append(pcm16Data: silence, enableSilenceGate: true).isEmpty)
        XCTAssertTrue(chunker.append(pcm16Data: silence, enableSilenceGate: true).isEmpty)
        XCTAssertTrue(chunker.append(pcm16Data: silence, enableSilenceGate: true).isEmpty)

        // Active tone should flush the 2 pre-roll chunks + 1 active chunk = 3 chunks
        var tone = Data(capacity: 3200)
        for _ in 0..<1600 {
            var sample = Int16(10_000).littleEndian
            withUnsafeBytes(of: &sample) { tone.append(contentsOf: $0) }
        }
        XCTAssertEqual(chunker.append(pcm16Data: tone, enableSilenceGate: true).count, 3)

        // Next 2 silent chunks pass via hangover, 3rd is dropped
        XCTAssertEqual(chunker.append(pcm16Data: silence, enableSilenceGate: true).count, 1)
        XCTAssertEqual(chunker.append(pcm16Data: silence, enableSilenceGate: true).count, 1)
        XCTAssertEqual(chunker.append(pcm16Data: silence, enableSilenceGate: true).count, 0)
    }

    func testRefineSetupAndPromptJSON() throws {
        let textSetup = try GeminiProtocol.buildRefineSetupJSON(
            model: "models/gemini-4-live",
            glossary: "API, Sprint",
            useAudioModality: false
        )
        let textData = try XCTUnwrap(textSetup.data(using: .utf8))
        let textRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: textData) as? [String: Any])
        let textSetupObj = try XCTUnwrap(textRoot["setup"] as? [String: Any])
        let textGenConfig = try XCTUnwrap(textSetupObj["generationConfig"] as? [String: Any])
        XCTAssertEqual(textGenConfig["responseModalities"] as? [String], ["TEXT"])

        let audioSetup = try GeminiProtocol.buildRefineSetupJSON(
            model: "models/gemini-4-live",
            glossary: "",
            useAudioModality: true
        )
        let audioData = try XCTUnwrap(audioSetup.data(using: .utf8))
        let audioRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: audioData) as? [String: Any])
        let audioSetupObj = try XCTUnwrap(audioRoot["setup"] as? [String: Any])
        XCTAssertNotNil(audioSetupObj["outputAudioTranscription"])

        let prompt = GeminiProtocol.buildRefineTranslationPrompt(
            sentenceToTranslate: "Let's push the cutover to next sprint.",
            draftVietnamese: "Hãy đẩy cắt qua tuần sau.",
            recentEnglishContext: ["Load testing showed higher p99 latency."],
            recentSummaryBullets: ["Độ trễ p99 tăng 12% khi load test."],
            glossary: "Cutover = chuyển đổi hệ thống"
        )
        XCTAssertTrue(prompt.contains("Let's push the cutover to next sprint."))
        XCTAssertTrue(prompt.contains("Load testing showed higher p99 latency."))
        XCTAssertTrue(prompt.contains("Độ trễ p99 tăng 12% khi load test."))
        XCTAssertTrue(prompt.contains("Cutover = chuyển đổi hệ thống"))
    }

    func testIntervalNotesPromptIncludesOverlapAndWindow() {
        let prompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: ["We tested the new payment gateway yesterday."],
            windowLines: ["Load testing showed 12% higher p99 latency.", "We recommend moving cutover to next sprint."],
            timeRangeLabel: "00:30 – 01:02",
            glossary: "Cutover = chuyển đổi hệ thống"
        )
        XCTAssertTrue(prompt.contains("00:30 – 01:02"))
        XCTAssertTrue(prompt.contains("We tested the new payment gateway yesterday."))
        XCTAssertTrue(prompt.contains("Load testing showed 12% higher p99 latency."))
        XCTAssertTrue(prompt.contains("Cutover = chuyển đổi hệ thống"))
    }

    func testSummaryBulletParserMarkdownAndSpoken() {
        let markdown = """
        Ý chính:
        - Độ trễ p99 tăng 12% khi load test.
        - Đề xuất dời lịch sang sprint tới.
        """
        XCTAssertEqual(
            SummaryBulletParser.parseBullets(from: markdown),
            [
                "Độ trễ p99 tăng 12% khi load test.",
                "Đề xuất dời lịch sang sprint tới."
            ]
        )

        let spoken = "Độ trễ tăng 12% khi test tải. Team đề xuất dời lịch sang tuần sau."
        XCTAssertEqual(
            SummaryBulletParser.parseBullets(from: spoken),
            [
                "Độ trễ tăng 12% khi test tải.",
                "Team đề xuất dời lịch sang tuần sau."
            ]
        )
    }

    func testAppSettingsDualModeDefaults() {
        let suiteName = "CoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.fullModeAlwaysOnTop)
        XCTAssertTrue(settings.hideFromScreenShare)
        XCTAssertTrue(settings.miniShowEnglish)
        XCTAssertEqual(settings.miniOpacity, 0.92, accuracy: 0.001)
        XCTAssertEqual(settings.fullModeOpacity, 1.0, accuracy: 0.001)
        XCTAssertTrue(settings.enableContextRefiner)
        XCTAssertTrue(settings.enableLiveTranslation)
        XCTAssertTrue(settings.enableAutoSave)
        XCTAssertFalse(settings.autoSaveDirectoryPath.isEmpty)
        XCTAssertEqual(settings.targetLanguageCode, "vi")
        XCTAssertEqual(settings.translationDomainID, TranslationDomain.defaultID)
    }

    func testTargetLanguageSelectionAndDynamicPrompts() throws {
        XCTAssertEqual(TargetLanguage.shortBadge(for: "zh-Hans"), "ZH")
        XCTAssertEqual(TargetLanguage.displayName(for: "vi"), "Tiếng Việt")

        let translateJSON = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "ja",
            glossary: ""
        )
        let data = try XCTUnwrap(translateJSON.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])
        let genConfig = try XCTUnwrap(setup["generationConfig"] as? [String: Any])
        let transConfig = try XCTUnwrap(genConfig["translationConfig"] as? [String: Any])
        XCTAssertEqual(transConfig["targetLanguageCode"] as? String, "ja")
        XCTAssertTrue(translateJSON.contains("Japanese"))

        let refinePrompt = GeminiProtocol.buildRefineTranslationPrompt(
            sentenceToTranslate: "Chúng ta sẽ dời lịch release sang tuần sau.",
            draftVietnamese: nil,
            recentEnglishContext: [],
            recentSummaryBullets: [],
            glossary: "",
            targetLanguageCode: "en"
        )
        XCTAssertTrue(refinePrompt.contains("English"))

        let summaryPrompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: [],
            windowLines: ["We agreed to cut latency by 10%."],
            timeRangeLabel: "00:00 – 00:30",
            glossary: "",
            targetLanguageCode: "ko"
        )
        XCTAssertTrue(summaryPrompt.contains("Korean"))
    }

    func testQuestionCoachSetupAndPrompt() throws {
        let textSetup = try GeminiProtocol.buildQuestionCoachSetupJSON(
            model: "models/gemini-4-live",
            glossary: "Destination Site",
            useAudioModality: false
        )
        let data = try XCTUnwrap(textSetup.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])
        let genConfig = try XCTUnwrap(setup["generationConfig"] as? [String: Any])
        XCTAssertEqual(genConfig["responseModalities"] as? [String], ["TEXT"])

        let audioSetup = try GeminiProtocol.buildQuestionCoachSetupJSON(
            model: "models/gemini-4-live",
            glossary: "",
            useAudioModality: true
        )
        let audioData = try XCTUnwrap(audioSetup.data(using: .utf8))
        let audioRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: audioData) as? [String: Any])
        let audioSetupObj = try XCTUnwrap(audioRoot["setup"] as? [String: Any])
        XCTAssertNotNil(audioSetupObj["outputAudioTranscription"])

        let prompt = GeminiProtocol.buildSpokenQuestionPrompt(
            userIdea: "thắc mắc về site và business partner",
            summaryNotesText: ["[00:00 – 00:34] Chốt danh sách Destination Site với business partner."],
            recentOriginalLines: ["We need to verify each destination site with the business partner first."],
            glossary: "Site = Destination Site"
        )
        XCTAssertTrue(prompt.contains("thắc mắc về site và business partner"))
        XCTAssertTrue(prompt.contains("Chốt danh sách Destination Site"))
        XCTAssertTrue(prompt.contains("verify each destination site"))
        XCTAssertTrue(prompt.contains("Site = Destination Site"))
    }

    func testStageSummaryAndLongElapsedFormatting() {
        XCTAssertEqual(SummaryNote.formatSeconds(72), "01:12")
        XCTAssertEqual(SummaryNote.formatSeconds(3599), "59:59")
        XCTAssertEqual(SummaryNote.formatSeconds(3725), "1:02:05")

        let stage = StageSummary(
            stageIndex: 2,
            elapsedStart: 600,
            elapsedEnd: 3725,
            coveredNoteCount: 12,
            bullets: ["Chốt dời cutover sang tuần sau."],
            rawText: "- Chốt dời cutover sang tuần sau."
        )
        XCTAssertEqual(stage.timeRangeLabel, "10:00 – 1:02:05")
    }

    func testStageCompressionAndTwoTierQuestionPrompt() {
        let viStagePrompt = GeminiProtocol.buildStageCompressionPrompt(
            stageIndex: 1,
            timeRangeLabel: "00:00 – 10:00",
            intervalNotesText: ["[00:00 – 00:30] Thống nhất timeline API"],
            glossary: "Cutover = chuyển đổi",
            targetLanguageCode: "vi",
            plainSpokenStyle: false
        )
        XCTAssertTrue(viStagePrompt.contains("Chặng 1"))
        XCTAssertTrue(viStagePrompt.contains("00:00 – 10:00"))
        XCTAssertTrue(viStagePrompt.contains("Thống nhất timeline API"))
        XCTAssertTrue(viStagePrompt.contains("Cutover = chuyển đổi"))

        let enPlainPrompt = GeminiProtocol.buildStageCompressionPrompt(
            stageIndex: 2,
            timeRangeLabel: "10:00 – 20:00",
            intervalNotesText: ["[10:00 – 10:30] Latency p99 is 110ms"],
            glossary: "",
            targetLanguageCode: "en",
            plainSpokenStyle: true
        )
        XCTAssertTrue(enPlainPrompt.contains("Stage 2"))
        XCTAssertTrue(enPlainPrompt.contains("no Markdown symbols"))

        let twoTierQuestion = GeminiProtocol.buildSpokenQuestionPrompt(
            userIdea: "ask about rollback",
            summaryNotesText: ["[10:30 – 11:00] Cần backup trước khi cutover"],
            recentOriginalLines: ["We should verify rollback scripts."],
            glossary: "",
            stageSummariesText: ["[Chặng 1 · 00:00 – 10:00] Đã chốt API gateway mới."]
        )
        XCTAssertTrue(twoTierQuestion.contains("Earlier meeting stage summaries"))
        XCTAssertTrue(twoTierQuestion.contains("Đã chốt API gateway mới"))
        XCTAssertTrue(twoTierQuestion.contains("Cần backup trước khi cutover"))
    }

    func testMarkdownExportIncludesStagesAndQuestions() {
        let md = MeetingExportFormatter.markdown(
            en: [TranscriptEntry(text: "Let's check latency.", isFinal: true)],
            vi: [TranscriptEntry(text: "Hãy kiểm tra độ trễ.", isFinal: true, isRefined: true)],
            summaryNotes: [SummaryNote(elapsedStart: 0, elapsedEnd: 30, bullets: ["Kiểm tra latency"], isFinal: true)],
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            targetLanguageCode: "vi",
            stageSummaries: [
                StageSummary(
                    stageIndex: 1,
                    elapsedStart: 0,
                    elapsedEnd: 600,
                    coveredNoteCount: 12,
                    bullets: ["Chốt kiểm tra latency trước Friday."],
                    rawText: "- Chốt kiểm tra latency trước Friday."
                )
            ],
            questionMessages: [
                QuestionChatMessage(role: .user, text: "hỏi về latency"),
                QuestionChatMessage(role: .assistant, text: "• What is our target p99 latency?")
            ]
        )

        XCTAssertTrue(md.contains("## Tổng kết theo chặng"))
        XCTAssertTrue(md.contains("### Chặng 1 [00:00 – 10:00]"))
        XCTAssertTrue(md.contains("Chốt kiểm tra latency trước Friday."))
        XCTAssertTrue(md.contains("## Gợi ý câu hỏi đã tạo"))
        XCTAssertTrue(md.contains("What is our target p99 latency?"))
    }

    func testReconnectAudioBufferBoundedFIFO() {
        var buffer = ReconnectAudioBuffer(maxChunks: 3)
        buffer.append(Data([1]))
        buffer.append(Data([2]))
        buffer.append(Data([3]))
        buffer.append(Data([4]))

        XCTAssertEqual(buffer.count, 3)
        XCTAssertEqual(buffer.drain(), [Data([2]), Data([3]), Data([4])])
        XCTAssertEqual(buffer.count, 0)

        buffer.append(Data([5]))
        buffer.clear()
        XCTAssertEqual(buffer.count, 0)
    }

    func testMeetingAutoSaveStoreSyncAndAsyncWrite() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlt-autosave-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = MeetingAutoSaveStore()
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)

        let firstURL = store.flushSync(
            markdown: "# Session v1",
            sessionStartedAt: startedAt,
            directoryPath: tempRoot.path
        )
        let unwrappedFirst = try XCTUnwrap(firstURL)
        XCTAssertEqual(try String(contentsOf: unwrappedFirst, encoding: .utf8), "# Session v1")

        let secondURL: URL? = await withCheckedContinuation { continuation in
            store.saveAsync(
                markdown: "# Session v2",
                sessionStartedAt: startedAt.addingTimeInterval(30),
                directoryPath: tempRoot.path
            ) { result in
                switch result {
                case let .success(url):
                    continuation.resume(returning: url)
                case .failure:
                    continuation.resume(returning: nil)
                }
            }
        }

        XCTAssertEqual(secondURL, unwrappedFirst)
        XCTAssertEqual(try String(contentsOf: unwrappedFirst, encoding: .utf8), "# Session v2")

        store.resetSession()
        let newURL = store.flushSync(
            markdown: "# New Session",
            sessionStartedAt: startedAt.addingTimeInterval(120),
            directoryPath: tempRoot.path
        )
        let unwrappedNew = try XCTUnwrap(newURL)
        XCTAssertNotEqual(unwrappedNew, unwrappedFirst)
        XCTAssertEqual(try String(contentsOf: unwrappedNew, encoding: .utf8), "# New Session")
    }

    func testTranslationDomainCatalogAndSearch() {
        XCTAssertGreaterThanOrEqual(TranslationDomain.catalog.count, 20)
        XCTAssertEqual(TranslationDomain.general.id, "general")
        XCTAssertTrue(TranslationDomain.general.isDefault)
        XCTAssertEqual(TranslationDomain.resolve(id: "unknown-domain").id, "general")

        XCTAssertEqual(TranslationDomain.search("").count, TranslationDomain.catalog.count)
        XCTAssertTrue(TranslationDomain.search("tai chinh").contains { $0.id == "finance_banking" })
        XCTAssertTrue(TranslationDomain.search("dau tu").contains { $0.id == "investment_crypto" })
        XCTAssertTrue(TranslationDomain.search("sap").contains { $0.id == "erp_sap" })
        XCTAssertTrue(TranslationDomain.search("business partner").contains { $0.id == "erp_sap" })
        XCTAssertTrue(TranslationDomain.search("y te").contains { $0.id == "medical_healthcare" })
        XCTAssertTrue(TranslationDomain.search("bds").contains { $0.id == "construction_realestate" })
    }

    func testDomainAwareMultiLanguagePrompts() throws {
        let generalTranslateJSON = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "vi",
            translationDomainID: "general",
            glossary: ""
        )
        XCTAssertFalse(generalTranslateJSON.contains("Kubernetes"))

        let financeJapaneseJSON = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "ja",
            translationDomainID: "finance_banking",
            glossary: ""
        )
        XCTAssertTrue(financeJapaneseJSON.contains("Japanese"))
        XCTAssertTrue(financeJapaneseJSON.contains("Finance, Banking & Accounting"))
        XCTAssertTrue(financeJapaneseJSON.contains("EBITDA"))

        let refineSetupJSON = try GeminiProtocol.buildRefineSetupJSON(
            model: "models/gemini-4-live",
            targetLanguageCode: "ko",
            translationDomainID: "erp_sap",
            glossary: ""
        )
        XCTAssertTrue(refineSetupJSON.contains("Korean"))
        XCTAssertTrue(refineSetupJSON.contains("Enterprise Resource Planning"))

        let refinePrompt = GeminiProtocol.buildRefineTranslationPrompt(
            sentenceToTranslate: "We need to verify the destination site for this business partner.",
            draftVietnamese: nil,
            recentEnglishContext: [],
            recentSummaryBullets: [],
            glossary: "",
            targetLanguageCode: "ja",
            translationDomainID: "erp_sap"
        )
        XCTAssertTrue(refinePrompt.contains("Japanese"))
        XCTAssertTrue(refinePrompt.contains("Enterprise Resource Planning"))

        let summaryPrompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: [],
            windowLines: ["Clinical trial enrollment increased."],
            timeRangeLabel: "00:00 – 00:30",
            glossary: "",
            targetLanguageCode: "en",
            translationDomainID: "medical_healthcare"
        )
        XCTAssertTrue(summaryPrompt.contains("Healthcare, Clinical Medicine & Pharmaceuticals"))

        let stagePrompt = GeminiProtocol.buildStageCompressionPrompt(
            stageIndex: 1,
            timeRangeLabel: "00:00 – 10:00",
            intervalNotesText: ["[00:00 – 00:30] Verified customs clearance."],
            glossary: "",
            targetLanguageCode: "vi",
            translationDomainID: "logistics_supply_chain"
        )
        XCTAssertTrue(stagePrompt.contains("Logistics"))

        let questionPrompt = GeminiProtocol.buildSpokenQuestionPrompt(
            userIdea: "hỏi về bảo hiểm bồi thường",
            summaryNotesText: ["[00:00 – 00:30] Claim settlement timeline is 14 days."],
            recentOriginalLines: ["Let's check the deductible terms."],
            glossary: "",
            translationDomainID: "insurance"
        )
        XCTAssertTrue(questionPrompt.contains("Insurance, Underwriting & Risk Management"))
    }
}
