import XCTest
import PDFKit
@testable import MeetingCore

final class CoreTests: XCTestCase {
    func testTranslateSetupJSONStructure() throws {
        let jsonString = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "vi",
            glossary: "Project Atlas, K8s",
            dynamicContext: "- Cutover on Upchain pre-prod 2."
        )
        let data = try XCTUnwrap(jsonString.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let setup = try XCTUnwrap(root["setup"] as? [String: Any])

        XCTAssertEqual(setup["model"] as? String, "models/gemini-4-live-translate")
        XCTAssertNotNil(setup["inputAudioTranscription"])
        XCTAssertNotNil(setup["outputAudioTranscription"])
        let compression = try XCTUnwrap(setup["contextWindowCompression"] as? [String: Any])
        XCTAssertNotNil(compression["slidingWindow"])

        let sysInst = try XCTUnwrap(setup["systemInstruction"] as? [String: Any])
        let sysParts = try XCTUnwrap(sysInst["parts"] as? [[String: Any]])
        let sysText = try XCTUnwrap(sysParts.first?["text"] as? String)
        XCTAssertTrue(sysText.contains("Ongoing meeting context"))
        XCTAssertTrue(sysText.contains("Upchain pre-prod 2"))
        XCTAssertTrue(sysText.contains("Keep pronouns, speaker intent"))

        let genConfig = try XCTUnwrap(setup["generationConfig"] as? [String: Any])
        XCTAssertEqual(genConfig["responseModalities"] as? [String], ["AUDIO"])

        let transConfig = try XCTUnwrap(genConfig["translationConfig"] as? [String: Any])
        XCTAssertEqual(transConfig["targetLanguageCode"] as? String, "vi")
        XCTAssertEqual(transConfig["echoTargetLanguage"] as? Bool, false)

        let transcriptOnlyJSON = try GeminiProtocol.buildTranslateSetupJSON(
            model: "gemini-4-live-translate",
            targetLanguageCode: "vi",
            glossary: "",
            enableTranslationOutput: false,
            enableContextWindowCompression: false
        )
        let transcriptOnlyData = try XCTUnwrap(transcriptOnlyJSON.data(using: .utf8))
        let transcriptOnlyRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: transcriptOnlyData) as? [String: Any])
        let transcriptOnlySetup = try XCTUnwrap(transcriptOnlyRoot["setup"] as? [String: Any])
        XCTAssertNotNil(transcriptOnlySetup["inputAudioTranscription"])
        XCTAssertNil(transcriptOnlySetup["outputAudioTranscription"])
        XCTAssertNil(transcriptOnlySetup["contextWindowCompression"])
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
        XCTAssertFalse(settings.enableContextRefiner)
        XCTAssertTrue(settings.enableLiveTranslation)
        XCTAssertTrue(settings.enableAutoSave)
        XCTAssertFalse(settings.autoSaveDirectoryPath.isEmpty)
        XCTAssertEqual(settings.targetLanguageCode, "vi")
        XCTAssertEqual(settings.translationDomainID, TranslationDomain.defaultID)
        XCTAssertEqual(settings.minutesModel, "gemini-4-hydrogen")
        XCTAssertFalse(settings.filterOffTopicChatter)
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

    func testMeetingMinutesFormatterAndAssembly() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let end = start.addingTimeInterval(3725)

        let viMeta = MeetingMinutesMetadata(
            title: "Rà soát API Gateway",
            startedAt: start,
            endedAt: end,
            durationSeconds: 3725,
            sourceName: "Google Chrome",
            targetLanguageCode: "vi",
            translationDomainID: "erp_sap",
            attendeesHint: "Quang, Partner A"
        )
        let header = MeetingMinutesFormatter.buildMetadataSection(metadata: viMeta)
        XCTAssertTrue(header.contains("# BIÊN BẢN CUỘC HỌP"))
        XCTAssertTrue(header.contains("**Chủ đề:** Rà soát API Gateway"))
        XCTAssertTrue(header.contains("`1:02:05`"))
        XCTAssertTrue(header.contains("ERP, SAP & Hệ thống DN"))
        XCTAssertTrue(header.contains("Quang, Partner A"))

        let enMeta = MeetingMinutesMetadata(
            title: "",
            startedAt: start,
            endedAt: start.addingTimeInterval(1800),
            durationSeconds: 1800,
            sourceName: "Zoom",
            targetLanguageCode: "en",
            translationDomainID: "general",
            attendeesHint: ""
        )
        let enHeader = MeetingMinutesFormatter.buildMetadataSection(metadata: enMeta)
        XCTAssertTrue(enHeader.contains("# MINUTES OF MEETING"))
        XCTAssertTrue(enHeader.contains("_TBD_"))

        let noisyAI = """
        ```markdown
        # BIÊN BẢN CUỘC HỌP

        ## I. Thông tin chung
        | Mục | Chi tiết |
        | :--- | :--- |
        | **Ngày** | 2026 |

        ## II. Tóm tắt điều hành (Executive Summary)
        Cuộc họp thống nhất dời cutover sang tuần sau.
        ```
        """
        let assembled = MeetingMinutesFormatter.assemble(metadata: viMeta, aiBody: noisyAI)
        XCTAssertEqual(assembled.components(separatedBy: "# BIÊN BẢN CUỘC HỌP").count - 1, 1)
        XCTAssertEqual(assembled.components(separatedBy: "## I. Thông tin chung").count - 1, 1)
        XCTAssertTrue(assembled.contains("## II. Tóm tắt điều hành (Executive Summary)"))
        XCTAssertFalse(assembled.contains("```"))
    }

    func testMeetingMinutesSetupAndPrompt() throws {
        let textSetup = try GeminiProtocol.buildMeetingMinutesSetupJSON(
            model: "models/gemini-4-live",
            targetLanguageCode: "vi",
            translationDomainID: "finance_banking",
            glossary: "EBITDA",
            useAudioModality: false
        )
        let textData = try XCTUnwrap(textSetup.data(using: .utf8))
        let textRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: textData) as? [String: Any])
        let setupObj = try XCTUnwrap(textRoot["setup"] as? [String: Any])
        let genConfig = try XCTUnwrap(setupObj["generationConfig"] as? [String: Any])
        XCTAssertEqual(genConfig["responseModalities"] as? [String], ["TEXT"])
        XCTAssertTrue(textSetup.contains("Finance, Banking & Accounting"))
        XCTAssertTrue(textSetup.contains("Chưa xác định"))

        let audioSetup = try GeminiProtocol.buildMeetingMinutesSetupJSON(
            model: "models/gemini-4-live",
            targetLanguageCode: "ja",
            translationDomainID: "general",
            glossary: "",
            useAudioModality: true
        )
        XCTAssertTrue(audioSetup.contains("outputAudioTranscription"))
        XCTAssertTrue(audioSetup.contains("Japanese"))

        let meta = MeetingMinutesMetadata(
            title: "Sprint Sync",
            startedAt: Date(),
            endedAt: Date(),
            durationSeconds: 1200,
            sourceName: "Google Meet",
            targetLanguageCode: "vi",
            translationDomainID: "software_it",
            attendeesHint: ""
        )
        let promptFromSummary = GeminiProtocol.buildMeetingMinutesPrompt(
            stageSummariesText: ["[Chặng 1 · 00:00 – 10:00] Chốt kiến trúc API mới."],
            recentSummaryNotesText: ["[10:00 – 10:30] Nam phụ trách update Jira trước thứ Sáu."],
            fallbackTranscriptLines: ["Should not use fallback"],
            questionHistoryText: ["hỏi về deadline migration"],
            metadata: meta,
            glossary: "Cutover = chuyển đổi"
        )
        XCTAssertTrue(promptFromSummary.contains("## V. Kế hoạch hành động (Action Items)"))
        XCTAssertTrue(promptFromSummary.contains("Chốt kiến trúc API mới"))
        XCTAssertTrue(promptFromSummary.contains("Nam phụ trách update Jira"))
        XCTAssertFalse(promptFromSummary.contains("Should not use fallback"))
        XCTAssertTrue(promptFromSummary.contains("hỏi về deadline migration"))

        let fallbackPrompt = GeminiProtocol.buildMeetingMinutesPrompt(
            stageSummariesText: [],
            recentSummaryNotesText: [],
            fallbackTranscriptLines: ["We agreed to ship next Monday."],
            questionHistoryText: [],
            metadata: meta,
            glossary: ""
        )
        XCTAssertTrue(fallbackPrompt.contains("We agreed to ship next Monday."))

        XCTAssertEqual(
            GeminiProtocol.generateContentURL(model: "gemini-4-hydrogen")?.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen:generateContent"
        )

        let bodyData = try GeminiProtocol.buildMeetingMinutesGenerateContentBody(
            targetLanguageCode: "vi",
            translationDomainID: "software_it",
            stageSummariesText: ["[Chặng 1] Chốt API mới."],
            recentSummaryNotesText: ["[10:00 – 10:30] Nam update Jira."],
            fallbackTranscriptLines: [],
            questionHistoryText: [],
            metadata: meta,
            glossary: ""
        )
        let bodyRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        XCTAssertNotNil(bodyRoot["systemInstruction"])
        XCTAssertNotNil(bodyRoot["contents"])
        XCTAssertNotNil(bodyRoot["generationConfig"])

        let okResponse = Data(#"""
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  { "text": "## II. Tóm tắt điều hành\n" },
                  { "text": "Cuộc họp đã chốt lịch phát hành." }
                ]
              }
            }
          ]
        }
        """#.utf8)
        let parsed = try GeminiProtocol.parseGenerateContentResponse(okResponse)
        XCTAssertTrue(parsed.contains("Cuộc họp đã chốt lịch phát hành."))

        let errResponse = Data(#"{"error":{"code":429,"message":"Rate limit exceeded"}}"#.utf8)
        XCTAssertThrowsError(try GeminiProtocol.parseGenerateContentResponse(errResponse))
    }

    func testMeetingAutoSaveStoreMinutesWrite() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlt-minutes-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = MeetingAutoSaveStore()
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)

        let savedURL: URL? = await withCheckedContinuation { continuation in
            store.saveMinutesAsync(
                markdown: "# BIÊN BẢN CUỘC HỌP\nNội dung test",
                sessionStartedAt: startedAt,
                directoryPath: tempRoot.path
            ) { result in
                if case let .success(url) = result {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }

        let unwrappedURL = try XCTUnwrap(savedURL)
        XCTAssertTrue(unwrappedURL.lastPathComponent.hasPrefix("bien-ban-"))
        XCTAssertTrue(unwrappedURL.lastPathComponent.hasSuffix(".md"))
        XCTAssertEqual(try String(contentsOf: unwrappedURL, encoding: .utf8), "# BIÊN BẢN CUỘC HỌP\nNội dung test")
    }

    @MainActor
    func testStopAndSleepResetInFlightSummaryState() {
        let suiteName = "CoreTests.Lifecycle.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.apiKey = "AIza-test-key"
        settings.enableAutoSave = false
        let vm = MeetingSessionViewModel(settings: settings)

        vm.enEntries = [TranscriptEntry(text: "Let's finalize the deployment schedule.", isFinal: true)]
        vm.triggerSummaryNow(manual: true)
        XCTAssertTrue(vm.isUpdatingSummary)
        XCTAssertEqual(vm.summaryNotes.count, 1)

        vm.isCompressingStage = true
        vm.isGeneratingQuestion = true

        vm.stop()

        XCTAssertFalse(vm.isRunning)
        XCTAssertFalse(vm.isUpdatingSummary)
        XCTAssertFalse(vm.isCompressingStage)
        XCTAssertFalse(vm.isGeneratingQuestion)
        XCTAssertTrue(vm.summaryNotes.isEmpty)

        // Trigger again and verify sleep handler also resets in-flight state cleanly
        vm.triggerSummaryNow(manual: true)
        vm.isCompressingStage = true
        vm.isGeneratingQuestion = true
        vm.isRunning = true

        vm.handleSystemWillSleep()
        XCTAssertFalse(vm.isRunning)
        XCTAssertFalse(vm.isUpdatingSummary)
        XCTAssertFalse(vm.isCompressingStage)
        XCTAssertFalse(vm.isGeneratingQuestion)
        XCTAssertTrue(vm.summaryNotes.isEmpty)
        vm.stop()
    }

    @MainActor
    func testMeetingMinutesExportDOCXAndPDF() throws {
        let sampleMD = """
        # BIÊN BẢN CUỘC HỌP
        **Chủ đề:** Quy trình tiếp nhận Đơn đặt hàng (PO) & Cấu trúc Ochan API

        ## I. Thông tin chung
        | Mục | Chi tiết |
        | :--- | :--- |
        | **Ngày họp** | 2026-12-10 |
        | **Thời gian** | 09:45 – 09:51 (`06:06`) |
        | **Hình thức / Nguồn** | Trực tuyến (History (meeting-2026-12-10_09-45-14.md)) |
        | **Ngôn ngữ biên bản** | Tiếng Việt |
        | **Chuyên ngành** | Logistics & Xuất nhập khẩu |
        | **Thành phần tham dự** | _Cần bổ sung_ |

        ## II. Tóm tắt điều hành (Executive Summary)
        Cuộc họp tập trung chuẩn hóa quy trình thực hiện Đơn đặt hàng (PO), công tác chuẩn bị dữ liệu gốc (Master Data) và cấu trúc định danh đối tượng trên hệ thống Ochan (bao gồm cả giao diện người dùng và API). Kết luận trọng tâm là nhà cung cấp bắt buộc phải đợi khách hàng đăng tải Đơn đặt hàng chính thức trước khi phản hồi, đồng thời cần nắm vững quy tắc phân biệt địa điểm nội bộ và đối tác kinh doanh thông qua trường dữ liệu `owning organization ID` trên API.

        ## III. Nội dung thảo luận chính
        ### 3.1 Quy trình tiếp nhận và xử lý Đơn đặt hàng (PO)
        - **Bối cảnh:** Đảm bảo các bên trong chuỗi cung ứng tuân thủ đúng trình tự xử lý đơn hàng và chuẩn bị sẵn sàng dữ liệu đầu vào trước khi giao dịch.
        - **Các ý chính đã thảo luận:**
          - Quy trình thực hiện đơn hàng bắt buộc phải đi theo đúng trình tự: nhà cung cấp phải chờ khách hàng đăng tải Đơn đặt hàng trước khi tiến hành phản hồi.
          - Dữ liệu chính thức từ Đơn đặt hàng của khách hàng là cơ sở bắt buộc để xử lý các giao dịch tiếp theo.
          - Nhà cung cấp cần chủ động tập hợp thông tin định danh, thông tin tổ chức và chuẩn bị sẵn dữ liệu gốc về địa điểm cũng như danh mục hàng hóa.
        - **Rủi ro / Vướng mắc:** Nghiêm cấm tuyệt đối việc nhà cung cấp tự ý tạo Đơn đặt hàng trên hệ thống thay cho khách hàng nhằm tránh sai lệch dữ liệu và quy trình vận hành.

        ### 3.2 Cấu trúc Dữ liệu gốc và Định danh đối tượng trên Giao diện Ochan vs. API
        - **Bối cảnh:** Làm rõ cách hệ thống phân loại các cơ sở thuộc sở hữu nội bộ (kho hàng, nhà máy, trang trại) và các đối tác giao thương, cũng như cách ánh xạ dữ liệu này trên giao diện lập trình ứng dụng (API).
        - **Các ý chính đã thảo luận:**
          - Trên giao diện Ochan: Hệ thống tách biệt rõ 2 nhóm đối tượng gồm Địa điểm (cơ sở thuộc sở hữu của tổ chức như trang trại, nhà máy, kho hàng) và Đối tác kinh doanh (các đơn vị có quan hệ giao thương như khách hàng, nhà cung cấp, nhà đồng sản xuất).
          - Trên API: Cả địa điểm và đối tác kinh doanh đều quy về một đối tượng duy nhất là `site`. Hệ thống phân biệt đối tượng dựa vào trường `owning organization ID`: điền mã này cho `site` nội bộ, hoặc để trống để hệ thống tự động nhận diện đó là đối tác kinh doanh.
          - Áp dụng ví dụ thực tế: Nhà cung cấp Thonda sử dụng mã CNUF làm mã nhận diện doanh nghiệp duy nhất. Khi khai báo nhiều địa điểm nội bộ, Thonda sử dụng điểm cuối địa điểm (`site endpoint`) kèm mã tổ chức sở hữu.
        - **Rủi ro / Vướng mắc:** Có sự khác biệt về thuật ngữ giữa giao diện người dùng và tài liệu API (`site` gộp chung cả địa điểm nội bộ và đối tác kinh doanh).

        ## IV. Các quyết định đã thống nhất
        > Tuyệt đối không tự ý tạo Đơn đặt hàng trên hệ thống thay cho khách hàng; nhà cung cấp bắt buộc phải đợi khách hàng đăng tải Đơn đặt hàng chính thức trước khi phản hồi và triển khai các bước tiếp theo.
        > Áp dụng quy tắc phân biệt đối tượng trên API đối với `site`: ghi nhận thông tin vào trường `owning organization ID` cho các địa điểm thuộc sở hữu nội bộ và để trống trường này khi khai báo đối tác kinh doanh.

        ## V. Kế hoạch hành động (Action Items)
        | STT | Hạng mục công việc | Người phụ trách (PIC) | Thời hạn | Ghi chú |
        | :--- | :--- | :--- | :--- | :--- |
        | 1 | Tập hợp thông tin định danh, thông tin tổ chức và chuẩn bị dữ liệu gốc (địa điểm, danh mục hàng hóa) | Nhà cung cấp (Chưa xác định cá nhân) | Chưa xác định | Phục vụ công tác chuẩn bị cho các giao dịch sau khi nhận Đơn đặt hàng chính thức từ khách hàng. |
        | 2 | Làm rõ cách sử dụng trường `owning organization ID` và mã CNUF thông qua ví dụ thực tế (Thonda, Decathlon) | Chưa xác định | Chưa xác định | Giải quyết thắc mắc của người tham dự về việc chưa hiểu `owning organization ID`. |

        ## VI. Vấn đề tồn đọng & Câu hỏi mở
        - Người tham dự vẫn chưa hiểu rõ trường `owning organization ID` và cách vận dụng chính xác trong quá trình khai báo dữ liệu.
        - Sự khác biệt về thuật ngữ giữa giao diện người dùng Ochan và API vẫn còn gây lúng túng, cần được làm rõ thêm qua các tình huống cụ thể.

        ## VII. Bước tiếp theo
        - Nghỉ giải lao ngắn để người tham dự hệ thống hóa lại các nội dung phức tạp về định danh và dữ liệu gốc.
        - Tiếp tục phiên thảo luận bằng ví dụ thực tế của Thonda (dùng mã CNUF, phân biệt cách khai báo địa điểm nội bộ so với nhà cung cấp cấp 2 và khách hàng Decathlon).
        - Nhà cung cấp hoàn thiện dữ liệu gốc về địa điểm và danh mục hàng hóa.
        """

        let html = MeetingMinutesExporter.renderHTML(markdown: sampleMD, documentTitle: "Biên bản test")
        XCTAssertTrue(html.contains("<table>"))
        XCTAssertTrue(html.contains("<colgroup>"))
        XCTAssertTrue(html.contains("<blockquote>"))
        XCTAssertTrue(html.contains("Biên bản test"))
        XCTAssertTrue(html.contains("owning organization ID"))

        let docxData = try MeetingMinutesExporter.exportDOCX(markdown: sampleMD, documentTitle: "Biên bản test")
        XCTAssertGreaterThan(docxData.count, 1000)
        // Standard DOCX is a ZIP container starting with PK\x03\x04
        XCTAssertEqual(Array(docxData.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
        let docxString = String(decoding: docxData, as: UTF8.self)
        XCTAssertTrue(docxString.contains("[Content_Types].xml"))
        XCTAssertTrue(docxString.contains("word/document.xml"))
        XCTAssertTrue(docxString.contains(#"<w:pgSz w:w="11906" w:h="16838"/>"#))
        XCTAssertTrue(docxString.contains(#"<w:tblLayout w:type="fixed"/>"#))
        XCTAssertTrue(docxString.contains("<w:tblHeader/>"))
        XCTAssertTrue(docxString.contains("Tập hợp thông tin định danh"))

        let pdfData = try MeetingMinutesExporter.exportPDF(markdown: sampleMD, documentTitle: "Biên bản test")
        XCTAssertGreaterThan(pdfData.count, 1000)
        XCTAssertEqual(String(data: pdfData.prefix(5), encoding: .ascii), "%PDF-")
        let pdfDoc = try XCTUnwrap(PDFDocument(data: pdfData))
        XCTAssertGreaterThanOrEqual(pdfDoc.pageCount, 2)
        for idx in 0..<pdfDoc.pageCount {
            let page = try XCTUnwrap(pdfDoc.page(at: idx))
            let box = page.bounds(for: .mediaBox)
            XCTAssertEqual(box.width, 595.28, accuracy: 1.0)
            XCTAssertEqual(box.height, 841.89, accuracy: 1.0)
        }
    }

    func testWebSocketClientsResetTransportAndDisconnectSafely() {
        let translate = LiveTranslateClient()
        let summary = LiveSummaryClient()
        let refiner = LiveTranslationRefinerClient()
        let coach = LiveQuestionCoachClient()
        let minutes = GeminiMinutesClient()

        translate.resetTransport()
        summary.resetTransport()
        refiner.resetTransport()
        coach.resetTransport()
        minutes.cancel()

        translate.disconnect()
        summary.disconnect()
        refiner.disconnect()
        coach.disconnect()
    }

    func testGemmaBodyInlinesSystemInstruction() throws {
        let meta = MeetingMinutesMetadata(
            title: "Sprint Review",
            startedAt: Date(),
            endedAt: Date(),
            durationSeconds: 900,
            sourceName: "Zoom",
            targetLanguageCode: "vi",
            translationDomainID: "software_it"
        )

        let gemmaData = try GeminiProtocol.buildMeetingMinutesGenerateContentBody(
            model: "gemma-4-31b-it",
            targetLanguageCode: "vi",
            translationDomainID: "software_it",
            stageSummariesText: [],
            recentSummaryNotesText: ["[00:00 – 00:30] Đã review API."],
            fallbackTranscriptLines: [],
            questionHistoryText: [],
            metadata: meta,
            glossary: ""
        )
        let gemmaRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: gemmaData) as? [String: Any])
        XCTAssertNil(gemmaRoot["systemInstruction"])
        let gemmaContents = try XCTUnwrap(gemmaRoot["contents"] as? [[String: Any]])
        let gemmaParts = try XCTUnwrap(gemmaContents.first?["parts"] as? [[String: Any]])
        let gemmaText = try XCTUnwrap(gemmaParts.first?["text"] as? String)
        XCTAssertTrue(gemmaText.contains("thư ký điều hành"))
        XCTAssertTrue(gemmaText.contains("Đã review API."))

        let flashData = try GeminiProtocol.buildMeetingMinutesGenerateContentBody(
            model: "gemini-3.8-flash",
            targetLanguageCode: "vi",
            translationDomainID: "software_it",
            stageSummariesText: [],
            recentSummaryNotesText: ["[00:00 – 00:30] Đã review API."],
            fallbackTranscriptLines: [],
            questionHistoryText: [],
            metadata: meta,
            glossary: ""
        )
        let flashRoot = try XCTUnwrap(try JSONSerialization.jsonObject(with: flashData) as? [String: Any])
        XCTAssertNotNil(flashRoot["systemInstruction"])
    }

    func testMinutesRetryAndFallbackChain() async throws {
        XCTAssertEqual(
            GeminiMinutesClient.buildModelChain(primaryModel: "gemini-4-hydrogen"),
            ["gemini-4-hydrogen", "gemini-3.8-flash", "gemma-4-31b-it"]
        )
        XCTAssertEqual(
            GeminiMinutesClient.buildModelChain(primaryModel: "gemini-3.8-flash"),
            ["gemini-3.8-flash", "gemma-4-31b-it"]
        )

        actor CallRecorder {
            var calls: [String] = []
            var statuses: [String] = []
            func recordCall(_ model: String) -> Int {
                calls.append(model)
                return calls.count
            }
            func recordStatus(_ status: String) {
                statuses.append(status)
            }
            func getCalls() -> [String] { calls }
            func getStatuses() -> [String] { statuses }
        }

        // 1. Transient 503 retry succeeds on primary
        let retryRecorder = CallRecorder()
        let retryResult = try await GeminiMinutesClient.executeWithRetryAndFallback(
            models: ["gemini-4-hydrogen", "gemini-3.8-flash", "gemma-4-31b-it"],
            maxAttemptsPerModel: 2,
            retryDelayNanoseconds: 1_000_000,
            onStatus: { status in Task { await retryRecorder.recordStatus(status) } }
        ) { model in
            let n = await retryRecorder.recordCall(model)
            if n == 1 {
                throw NSError(domain: "Test", code: 503, userInfo: [NSLocalizedDescriptionKey: "Service unavailable"])
            }
            return "OK primary"
        }
        XCTAssertEqual(retryResult.usedModel, "gemini-4-hydrogen")
        XCTAssertEqual(retryResult.attemptCount, 2)
        let retryCalls = await retryRecorder.getCalls()
        XCTAssertEqual(retryCalls, ["gemini-4-hydrogen", "gemini-4-hydrogen"])

        // 2. 429 skips retry on hydrogen -> 503 twice on flash -> succeeds on gemma-4-31b-it
        let fallbackRecorder = CallRecorder()
        let fallbackResult = try await GeminiMinutesClient.executeWithRetryAndFallback(
            models: ["gemini-4-hydrogen", "gemini-3.8-flash", "gemma-4-31b-it"],
            maxAttemptsPerModel: 2,
            retryDelayNanoseconds: 1_000_000,
            onStatus: { status in Task { await fallbackRecorder.recordStatus(status) } }
        ) { model in
            _ = await fallbackRecorder.recordCall(model)
            if model == "gemini-4-hydrogen" {
                throw NSError(domain: "Test", code: 429, userInfo: [NSLocalizedDescriptionKey: "HTTP 429: Quota exceeded"])
            }
            if model == "gemini-3.8-flash" {
                throw NSError(domain: "Test", code: 503, userInfo: [NSLocalizedDescriptionKey: "HTTP 503: Overloaded"])
            }
            return "OK gemma"
        }
        XCTAssertEqual(fallbackResult.usedModel, "gemma-4-31b-it")
        XCTAssertEqual(fallbackResult.attemptCount, 4)
        let fallbackCalls = await fallbackRecorder.getCalls()
        XCTAssertEqual(fallbackCalls, ["gemini-4-hydrogen", "gemini-3.8-flash", "gemini-3.8-flash", "gemma-4-31b-it"])

        // 3. 401 invalid API key aborts immediately
        let authRecorder = CallRecorder()
        do {
            _ = try await GeminiMinutesClient.executeWithRetryAndFallback(
                models: ["gemini-4-hydrogen", "gemini-3.8-flash", "gemma-4-31b-it"],
                maxAttemptsPerModel: 2,
                retryDelayNanoseconds: 1_000_000
            ) { model in
                _ = await authRecorder.recordCall(model)
                throw NSError(domain: "Test", code: 401, userInfo: [NSLocalizedDescriptionKey: "API key not valid"])
            }
            XCTFail("Expected 401 to throw immediately")
        } catch {
            let authCalls = await authRecorder.getCalls()
            XCTAssertEqual(authCalls, ["gemini-4-hydrogen"])
        }
    }

    func testMeetingHistoryParseRoundTrip() {
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let stages = [
            StageSummary(
                stageIndex: 1,
                elapsedStart: 0,
                elapsedEnd: 600,
                coveredNoteCount: 12,
                bullets: ["Chốt flow đơn hàng PO", "Xác nhận mã CNUF"],
                rawText: "- Chốt flow đơn hàng PO\n- Xác nhận mã CNUF",
                createdAt: startedAt.addingTimeInterval(600)
            )
        ]
        let notes = [
            SummaryNote(
                elapsedStart: 600,
                elapsedEnd: 3725,
                createdAt: startedAt.addingTimeInterval(3725),
                bullets: ["Phân biệt site nội bộ và business partner", "Để trống owningOrganizationId cho đối tác"],
                rawText: "- Phân biệt site nội bộ và business partner\n- Để trống owningOrganizationId cho đối tác",
                isFinal: true
            )
        ]
        let en = [
            TranscriptEntry(timestamp: startedAt.addingTimeInterval(15), text: "You must wait for the customer PO.", isFinal: true)
        ]
        let vi = [
            TranscriptEntry(timestamp: startedAt.addingTimeInterval(16), text: "Bạn phải đợi PO từ khách hàng.", isFinal: true)
        ]
        let questions = [
            QuestionChatMessage(role: .user, text: "thắc mắc về site và business partner", timestamp: startedAt.addingTimeInterval(700)),
            QuestionChatMessage(role: .assistant, text: "How do we mark a site as a business partner?", timestamp: startedAt.addingTimeInterval(702))
        ]

        let markdown = MeetingExportFormatter.markdown(
            en: en,
            vi: vi,
            summaryNotes: notes,
            startedAt: startedAt,
            targetLanguageCode: "vi",
            translationDomainID: "logistics_supply_chain",
            stageSummaries: stages,
            questionMessages: questions
        )

        let fakeURL = URL(fileURLWithPath: "/tmp/meeting-2026-12-10_09-06-22.md")
        let parsed = MeetingHistoryStore.parseMarkdown(markdown, fileURL: fakeURL)

        XCTAssertTrue(parsed.hasUsableContent)
        XCTAssertEqual(parsed.targetLanguageCode, "vi")
        XCTAssertEqual(parsed.translationDomainID, "logistics_supply_chain")
        XCTAssertEqual(parsed.durationSeconds, 3725)
        XCTAssertEqual(parsed.stageSummariesText, ["[Chặng 1 · 00:00 – 10:00] Chốt flow đơn hàng PO; Xác nhận mã CNUF"])
        XCTAssertEqual(parsed.summaryNotesText, ["[10:00 – 1:02:05] Phân biệt site nội bộ và business partner; Để trống owningOrganizationId cho đối tác"])
        XCTAssertEqual(parsed.fallbackTranscriptLines, ["You must wait for the customer PO."])
        XCTAssertEqual(parsed.questionTopics, ["thắc mắc về site và business partner"])
    }

    func testMeetingHistoryListSessionsAndPairedMinutes() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("mlt-history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let olderURL = tempRoot.appendingPathComponent("meeting-2026-12-10_08-30-00.md")
        let newerURL = tempRoot.appendingPathComponent("meeting-2026-12-10_09-45-14.md")
        let pairedMinutesURL = tempRoot.appendingPathComponent("bien-ban-2026-12-10_09-45-14.md")

        let olderMD = """
        # Meeting Live Transcript & Key Points
        - **Bắt đầu:** 2026-12-10 08:30:00
        - **Ngôn ngữ dịch:** Tiếng Việt (`vi`)
        - **Chuyên ngành dịch:** Bình thường (Mặc định)

        ## Ghi chú ý chính theo từng khoảng thời gian (Tiếng Việt)
        ### [00:00 – 00:30]
        - Giới thiệu tổng quan hệ thống cũ.

        ## Transcript Gốc (Original)
        - **[08:30:05]** Welcome to the kickoff call.
        """
        let newerMD = """
        # Meeting Live Transcript & Key Points
        - **Bắt đầu:** 2026-12-10 09:45:14
        - **Ngôn ngữ dịch:** Tiếng Việt (`vi`)
        - **Chuyên ngành dịch:** Logistics & Xuất nhập khẩu

        ## Ghi chú ý chính theo từng khoảng thời gian (Tiếng Việt)
        ### [00:00 – 00:36]
        - Chốt thứ tự xử lý PO với Decathlon.
        - Cần dữ liệu master data cho site.

        ## Transcript Gốc (Original)
        - **[09:45:17]** Sequence is critical for PO processing.
        """

        try olderMD.write(to: olderURL, atomically: true, encoding: .utf8)
        try newerMD.write(to: newerURL, atomically: true, encoding: .utf8)
        try "# BIÊN BẢN CUỘC HỌP\nNội dung cũ".write(to: pairedMinutesURL, atomically: true, encoding: .utf8)

        let sessions = MeetingHistoryStore.listSessions(in: tempRoot.path)
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions[0].fileName, "meeting-2026-12-10_09-45-14.md")
        XCTAssertEqual(sessions[1].fileName, "meeting-2026-12-10_08-30-00.md")
        XCTAssertTrue(sessions[0].hasExistingMinutes)
        XCTAssertEqual(sessions[0].existingMinutesURL?.lastPathComponent, "bien-ban-2026-12-10_09-45-14.md")
        XCTAssertFalse(sessions[1].hasExistingMinutes)
        XCTAssertEqual(sessions[0].summaryCount, 1)
        XCTAssertEqual(sessions[0].transcriptCount, 1)
        XCTAssertTrue(sessions[0].previewText.contains("Chốt thứ tự xử lý PO"))
    }

    func testMeetingHistoryParseExternalFallbackMarkdown() {
        let externalMD = """
        # Notes from Partner Call
        - Discussed warehouse onboarding timeline for Q1.
        - Agreed to validate CNUF codes before Friday.
        """
        let parsed = MeetingHistoryStore.parseMarkdown(
            externalMD,
            fileURL: URL(fileURLWithPath: "/tmp/partner-notes.md")
        )
        XCTAssertTrue(parsed.hasUsableContent)
        XCTAssertEqual(parsed.fallbackTranscriptLines, [
            "Discussed warehouse onboarding timeline for Q1.",
            "Agreed to validate CNUF codes before Friday."
        ])
    }

    func testAppLanguageSettingsAndLocalization() {
        let suiteName = "CoreTests.AppLanguage.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.appLanguageCode, "vi")
        XCTAssertEqual(settings.appLanguage, .vietnamese)

        settings.appLanguageCode = "en"
        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.appLanguageCode, "en")
        XCTAssertEqual(reloaded.appLanguage, .english)

        reloaded.appLanguage = .system
        XCTAssertEqual(AppSettings(defaults: defaults).appLanguageCode, "system")

        for lang in AppLanguage.allCases where lang != .system {
            reloaded.appLanguage = lang
            XCTAssertEqual(AppSettings(defaults: defaults).appLanguage, lang)
            XCTAssertEqual(lang.resolved, lang)
        }

        XCTAssertEqual(AppLanguage.vietnamese.text("Bắt đầu", "Start"), "Bắt đầu")
        XCTAssertEqual(AppLanguage.english.text("Bắt đầu", "Start"), "Start")
        XCTAssertEqual(AppLanguage.chineseSimplified.text("Bắt đầu", "Start"), "开始")
        XCTAssertEqual(AppLanguage.japanese.text("Bắt đầu", "Start"), "開始")
        XCTAssertEqual(AppLanguage.korean.text("Bắt đầu", "Start"), "시작")
        XCTAssertEqual(AppLanguage.french.text("Bắt đầu", "Start"), "Démarrer")
        XCTAssertEqual(AppLanguage.spanish.text("Bắt đầu", "Start"), "Iniciar")
        XCTAssertEqual(AppLanguage.german.text("Bắt đầu", "Start"), "Start")

        XCTAssertEqual(AppLanguage.japanese.format("Đã lưu {0}", "Saved {0}", "10:15:00"), "保存済み 10:15:00")
        XCTAssertEqual(AppLanguage.korean.format("Lỗi: {0}", "Error: {0}", "429"), "오류: 429")
        XCTAssertEqual(AppLanguage.french.format("Lịch sử · {0}", "History · {0}", "2026-12-10"), "Historique · 2026-12-10")

        XCTAssertEqual(ConnectionState.connected.label(in: .english), "Live")
        XCTAssertEqual(ConnectionState.connected.label(in: .japanese), "ライブ中")
        XCTAssertEqual(ConnectionState.disconnected.label(in: .vietnamese), "Chưa kết nối")
        XCTAssertTrue(AudioSourceOption.systemAll.displayName(in: .english).contains("All System Audio"))
        XCTAssertEqual(TranslationDomain.general.localizedDisplayName(in: .english), "General (Default)")
        XCTAssertEqual(TranslationDomain.general.localizedDisplayName(in: .japanese), "一般（標準）")
        XCTAssertEqual(TranslationDomain.general.localizedShortLabel(in: .english), "General")
        XCTAssertEqual(TranslationDomain.general.localizedShortLabel(in: .german), "Allgemein")

        // Verify every catalog entry has non-empty strings for all 6 extra languages and preserves placeholders
        for (enKey, localized) in AppLocalizationCatalog.entries {
            let pairs: [(AppLanguage, String)] = [
                (.chineseSimplified, localized.zh),
                (.japanese, localized.ja),
                (.korean, localized.ko),
                (.french, localized.fr),
                (.spanish, localized.es),
                (.german, localized.de)
            ]
            for (lang, value) in pairs {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty \(lang.rawValue) translation for \(enKey)")
                if enKey.contains("{0}") {
                    XCTAssertTrue(value.contains("{0}"), "Missing {0} in \(lang.rawValue) for \(enKey)")
                }
                if enKey.contains("{1}") {
                    XCTAssertTrue(value.contains("{1}"), "Missing {1} in \(lang.rawValue) for \(enKey)")
                }
            }
        }
    }

    func testGeminiModelCatalogDefaultsAndMatching() {
        let suiteName = "CoreTests.ModelCatalog.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.translateModel, GeminiModelCatalog.defaultTranslateModel)
        XCTAssertEqual(settings.summaryModel, GeminiModelCatalog.defaultSummaryModel)
        XCTAssertEqual(settings.minutesModel, GeminiModelCatalog.defaultMinutesModel)

        XCTAssertEqual(
            GeminiModelCatalog.matchingPresetID(for: "gemini-4-live", in: GeminiModelCatalog.summaryModels),
            "models/gemini-4-live"
        )
        XCTAssertEqual(
            GeminiModelCatalog.matchingPresetID(for: "models/gemini-4-live-translate", in: GeminiModelCatalog.translateModels),
            "models/gemini-4-live-translate"
        )
        XCTAssertEqual(
            GeminiModelCatalog.matchingPresetID(for: "gemini-4-hydrogen", in: GeminiModelCatalog.minutesModels),
            "gemini-4-hydrogen"
        )
        XCTAssertNil(
            GeminiModelCatalog.matchingPresetID(for: "custom-experimental-model", in: GeminiModelCatalog.minutesModels)
        )

        for option in GeminiModelCatalog.minutesModels {
            XCTAssertEqual(GeminiMinutesClient.displayName(for: option.id), option.name)
        }
        XCTAssertTrue(GeminiModelCatalog.translateModels.first?.label(in: .vietnamese).contains("Mặc định") == true)
        XCTAssertTrue(GeminiModelCatalog.translateModels.first?.label(in: .english).contains("Default") == true)
    }

    func testEffectiveSummaryDomainFallsBackToGeneralWhenLiveTranslationOff() {
        let suiteName = "CoreTests.SummaryDomainFallback.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.translationDomainID = "software_it"
        settings.enableLiveTranslation = true
        XCTAssertEqual(settings.effectiveSummaryDomainID, "software_it")

        let domainPrompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: [],
            windowLines: ["We need to verify the release gate before Friday."],
            timeRangeLabel: "00:00 – 00:30",
            glossary: "",
            targetLanguageCode: "vi",
            translationDomainID: settings.effectiveSummaryDomainID
        )
        XCTAssertTrue(domainPrompt.contains("Software Engineering"))

        settings.enableLiveTranslation = false
        XCTAssertEqual(settings.effectiveSummaryDomainID, TranslationDomain.defaultID)

        let generalPrompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: [],
            windowLines: ["We need to verify the release gate before Friday."],
            timeRangeLabel: "00:00 – 00:30",
            glossary: "",
            targetLanguageCode: "vi",
            translationDomainID: settings.effectiveSummaryDomainID
        )
        XCTAssertFalse(generalPrompt.contains("Software Engineering"))
    }

    func testSmoothTextTokenizerAndPacerBehavior() {
        let chars = Array("Và phong tiếng Việt mượt")
        let stepOffsets = SmoothTextPacer.buildGraphemeStepOffsets(chars)
        var steps: [String] = []
        var prev = 0
        for end in stepOffsets {
            steps.append(String(chars[prev..<end]))
            prev = end
        }
        XCTAssertEqual(Array(steps.prefix(4)), ["V", "à ", "p", "h"])
        XCTAssertEqual(steps.joined(), "Và phong tiếng Việt mượt")

        let viTokens = SmoothTextTokenizer.tokenize("Xin chào, hệ thống hoạt động tốt!")
        XCTAssertEqual(viTokens, ["Xin ", "chào, ", "hệ ", "thống ", "hoạt ", "động ", "tốt!"])

        let cjkTokens = SmoothTextTokenizer.tokenize("今日は会議を始めます。")
        XCTAssertGreaterThanOrEqual(cjkTokens.count, 4)
        XCTAssertEqual(cjkTokens.joined(), "今日は会議を始めます。")

        XCTAssertEqual(SmoothTextPacer.adaptiveMsPerChar(backlog: 6, isFinal: false), 52.0)
        XCTAssertEqual(SmoothTextPacer.adaptiveMsPerChar(backlog: 20, isFinal: false), 40.0)
        XCTAssertEqual(SmoothTextPacer.adaptiveMsPerChar(backlog: 45, isFinal: false), 28.0)
        XCTAssertEqual(SmoothTextPacer.adaptiveMsPerChar(backlog: 85, isFinal: false), 19.0)
        XCTAssertLessThanOrEqual(SmoothTextPacer.adaptiveMsPerChar(backlog: 20, isFinal: true), 24.0)

        let emaBlended = SmoothTextPacer.adaptiveMsPerChar(backlog: 10, isFinal: false, observedMsPerChar: 55.0)
        XCTAssertGreaterThan(emaBlended, 52.0)
        XCTAssertLessThanOrEqual(emaBlended, 72.0)

        var pacer = SmoothTextPacer(initialText: "", showImmediately: false)
        pacer.syncTarget("Một hai ba bốn", nowMs: 1000.0)
        XCTAssertEqual(pacer.displayedCount, 0)

        // Pre-seeded carry allows first grapheme immediately on tick 0 (16ms)
        let first = pacer.step(deltaMs: 16.0, isFinal: false)
        XCTAssertEqual(first.newlyRevealed, "M")
        XCTAssertFalse(first.isCaughtUp)

        pacer.syncTarget("Một hai ba bốn năm sáu", nowMs: 1600.0)
        XCTAssertEqual(pacer.displayedText, "M")
        XCTAssertNotNil(pacer.observedMsPerChar)

        for _ in 0..<40 where !pacer.isCaughtUp {
            pacer.step(deltaMs: 50.0, isFinal: true)
        }
        XCTAssertTrue(pacer.isCaughtUp)
        XCTAssertEqual(pacer.displayedText, "Một hai ba bốn năm sáu")

        // Regression: appending chunk after catching up MUST NOT snap due to trailing space change
        var multi = SmoothTextPacer(initialText: "", showImmediately: false)
        multi.syncTarget("Xin chào", nowMs: 2000.0)
        for _ in 0..<15 where !multi.isCaughtUp {
            multi.step(deltaMs: 50.0, isFinal: true)
        }
        XCTAssertTrue(multi.isCaughtUp)
        XCTAssertEqual(multi.displayedText, "Xin chào")

        multi.syncTarget("Xin chào các bạn hôm nay", nowMs: 2600.0)
        XCTAssertFalse(multi.isCaughtUp)
        XCTAssertEqual(multi.displayedText, "Xin chào")

        let nextTick = multi.step(deltaMs: 60.0, isFinal: false)
        XCTAssertEqual(nextTick.newlyRevealed, " c")
        XCTAssertEqual(multi.displayedText, "Xin chào c")
        XCTAssertFalse(multi.isCaughtUp)

        // Prefix shrink (after paragraph split) clamps cleanly
        var shrunk = SmoothTextPacer(initialText: "Đoạn một kết thúc. Đoạn hai mới", showImmediately: true)
        shrunk.syncTarget("Đoạn một kết thúc.")
        XCTAssertTrue(shrunk.isCaughtUp)
        XCTAssertEqual(shrunk.displayedText, "Đoạn một kết thúc.")

        // smoothReplace preserves shared leading words and glides refined tail grapheme-by-grapheme
        var refined = SmoothTextPacer(initialText: "Chúng ta cần check site", showImmediately: true)
        refined.syncTarget("Chúng ta cần kiểm tra địa điểm", smoothReplace: true)
        XCTAssertFalse(refined.isCaughtUp)
        XCTAssertEqual(refined.displayedText, "Chúng ta cần ")
        let refTick = refined.step(deltaMs: 16.0, isFinal: false)
        XCTAssertEqual(refTick.newlyRevealed, "ki")
        XCTAssertFalse(refTick.isCaughtUp)

        // Placeholder replacement starts fresh when zero leading words match
        var placeholder = SmoothTextPacer(initialText: "Đang dịch chuẩn theo ngữ cảnh...", showImmediately: true)
        placeholder.syncTarget("Tôi đồng ý với kế hoạch này.", smoothReplace: true)
        XCTAssertFalse(placeholder.isCaughtUp)
        XCTAssertEqual(placeholder.displayedText, "")

        // TranscriptParagraphSplitter splits cleanly on sentence boundary (>= 190 chars) and hard wraps (>= 340 chars)
        XCTAssertNil(TranscriptParagraphSplitter.splitIfNeeded("Câu ngắn."))

        let twoSentences = "Chúng ta đang xem xét lại toàn bộ phần đèn LED mới trên mẫu xe CX5 thế hệ năm nay với nhiều chi tiết thiết kế thể thao rất nổi bật và sắc nét hơn hẳn đời trước đó rất nhiều. Ngoài ra cụm đèn sau cũng đang kéo dài thêm"
        let sentSplit = TranscriptParagraphSplitter.splitIfNeeded(twoSentences)
        XCTAssertNotNil(sentSplit)
        XCTAssertEqual(sentSplit?.completed.hasSuffix("rất nhiều."), true)
        XCTAssertEqual(sentSplit?.remainder, "Ngoài ra cụm đèn sau cũng đang kéo dài thêm")

        let runOn = (0..<70).map { "word\($0)" }.joined(separator: " ")
        let hardSplit = TranscriptParagraphSplitter.splitIfNeeded(runOn)
        XCTAssertNotNil(hardSplit)
        XCTAssertLessThanOrEqual(hardSplit?.completed.count ?? 999, 305)
        XCTAssertNotNil(hardSplit?.remainder)
    }

    @MainActor
    func testAppSettingsEnableSmoothStreamingAndTelemetryStore() {
        let suiteName = "CoreTests.SmoothStreaming.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.enableSmoothStreaming)
        settings.enableSmoothStreaming = false

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertFalse(reloaded.enableSmoothStreaming)

        let store = MeetingTelemetryStore()
        store.audioLevel = 0.42
        XCTAssertEqual(store.audioLevel, 0.42, accuracy: 0.001)
        XCTAssertEqual(store.elapsedSeconds, 0)

        store.elapsedSeconds = 95
        XCTAssertEqual(store.elapsedSeconds, 95)
        XCTAssertEqual(store.audioLevel, 0.42, accuracy: 0.001)
    }

    func testSkipSentinelAndSmallTalkFilteringPrompts() throws {
        XCTAssertTrue(SummaryBulletParser.isSkippedInterval("[SKIP]"))
        XCTAssertTrue(SummaryBulletParser.isSkippedInterval("SKIP."))
        XCTAssertTrue(SummaryBulletParser.isSkippedInterval("- [SKIP]"))
        XCTAssertTrue(SummaryBulletParser.isSkippedInterval("[BỎ QUA]"))
        XCTAssertTrue(SummaryBulletParser.isSkippedInterval("NO_RELEVANT_CONTENT"))
        XCTAssertFalse(SummaryBulletParser.isSkippedInterval("- Chốt timeline Q4"))
        XCTAssertFalse(SummaryBulletParser.isSkippedInterval(""))

        XCTAssertTrue(SummaryBulletParser.isStreamingSkipPrefix("[SK"))
        XCTAssertTrue(SummaryBulletParser.isStreamingSkipPrefix("[BỎ"))
        XCTAssertFalse(SummaryBulletParser.isStreamingSkipPrefix("- Chốt"))

        XCTAssertEqual(SummaryBulletParser.parseBullets(from: "[SKIP]"), [])
        XCTAssertEqual(SummaryBulletParser.parseBullets(from: "- [SKIP]\n- Chốt rollout API"), ["Chốt rollout API"])

        // Default mode (filterOffTopicChatter: false) summarizes normal conversations without [SKIP]
        let defaultSummarySetup = try GeminiProtocol.buildSummarySetupJSON(
            model: "models/gemini-4-live",
            targetLanguageCode: "vi",
            glossary: ""
        )
        XCTAssertFalse(defaultSummarySetup.contains("[SKIP]"))

        let defaultIntervalPrompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: [],
            windowLines: ["We talked about weekend travel and dinner."],
            timeRangeLabel: "00:30 – 01:00",
            glossary: "",
            targetLanguageCode: "en",
            recentWorkBullets: ["Approved staging migration SLA"]
        )
        XCTAssertFalse(defaultIntervalPrompt.contains("[SKIP]"))
        XCTAssertFalse(defaultIntervalPrompt.contains("topic anchor"))

        let defaultMinutesBody = try GeminiProtocol.buildMeetingMinutesGenerateContentBody(
            model: "gemini-4-hydrogen",
            targetLanguageCode: "vi",
            stageSummariesText: [],
            recentSummaryNotesText: ["[00:00 – 00:30] Chốt API schema"],
            fallbackTranscriptLines: [],
            questionHistoryText: [],
            metadata: MeetingMinutesMetadata(
                title: "Sync",
                startedAt: Date(),
                endedAt: Date(),
                durationSeconds: 30,
                sourceName: "Zoom",
                targetLanguageCode: "vi"
            ),
            glossary: ""
        )
        let defaultBodyStr = try XCTUnwrap(String(data: defaultMinutesBody, encoding: .utf8))
        XCTAssertFalse(defaultBodyStr.contains("LOẠI BỎ TRIỆT ĐỂ"))

        // Opt-in mode (filterOffTopicChatter: true) adds calibrated [SKIP] + topic anchor + safety rule
        let filteredSummarySetup = try GeminiProtocol.buildSummarySetupJSON(
            model: "models/gemini-4-live",
            targetLanguageCode: "vi",
            glossary: "",
            filterOffTopicChatter: true
        )
        XCTAssertTrue(filteredSummarySetup.contains("[SKIP]"))
        XCTAssertTrue(filteredSummarySetup.contains("Quy tắc an toàn"))

        let filteredIntervalPrompt = GeminiProtocol.buildIntervalNotesPrompt(
            previousContextLines: [],
            windowLines: ["Did you eat lunch yet? Let's review Q4 OKRs."],
            timeRangeLabel: "01:00 – 01:30",
            glossary: "",
            targetLanguageCode: "en",
            recentWorkBullets: ["Approved staging migration SLA"],
            filterOffTopicChatter: true
        )
        XCTAssertTrue(filteredIntervalPrompt.contains("Approved staging migration SLA"))
        XCTAssertTrue(filteredIntervalPrompt.contains("topic anchor"))
        XCTAssertTrue(filteredIntervalPrompt.contains("[SKIP]"))
        XCTAssertTrue(filteredIntervalPrompt.contains("Safety rule"))

        let filteredMinutesBody = try GeminiProtocol.buildMeetingMinutesGenerateContentBody(
            model: "gemini-4-hydrogen",
            targetLanguageCode: "vi",
            stageSummariesText: [],
            recentSummaryNotesText: ["[00:00 – 00:30] Chốt API schema"],
            fallbackTranscriptLines: [],
            questionHistoryText: [],
            metadata: MeetingMinutesMetadata(
                title: "Sync",
                startedAt: Date(),
                endedAt: Date(),
                durationSeconds: 30,
                sourceName: "Zoom",
                targetLanguageCode: "vi"
            ),
            glossary: "",
            filterOffTopicChatter: true
        )
        let filteredBodyStr = try XCTUnwrap(String(data: filteredMinutesBody, encoding: .utf8))
        XCTAssertTrue(filteredBodyStr.contains("LOẠI BỎ TRIỆT ĐỂ"))
    }

    @MainActor
    func testViewModelDeleteSummaryNoteAndInitialPausedState() {
        let suiteName = "CoreTests.DeleteNote.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        settings.enableAutoSave = false
        let vm = MeetingSessionViewModel(settings: settings)
        XCTAssertFalse(vm.isPaused)

        let note1 = SummaryNote(
            elapsedStart: 0,
            elapsedEnd: 30,
            bullets: ["Hỏi thăm ăn trưa"],
            rawText: "- Hỏi thăm ăn trưa",
            isFinal: true
        )
        let note2 = SummaryNote(
            elapsedStart: 30,
            elapsedEnd: 60,
            bullets: ["Chốt release vào thứ Sáu"],
            rawText: "- Chốt release vào thứ Sáu",
            isFinal: true
        )
        vm.summaryNotes = [note1, note2]
        vm.deleteSummaryNote(id: note1.id)
        XCTAssertEqual(vm.summaryNotes.map(\.id), [note2.id])
    }

    func testGoogleDriveDefaultsAndFileNaming() {
        let suiteName = "CoreTests.GoogleDrive.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.enableGoogleDriveSync)
        XCTAssertEqual(settings.googleDriveRootFolderName, "Summary")
        XCTAssertEqual(settings.googleDriveRootFolderID, "")
        XCTAssertFalse(settings.googleDriveUseFullScope)
        XCTAssertTrue(settings.googleDriveSyncDocx)
        XCTAssertFalse(settings.googleDriveSyncPdf)
        XCTAssertFalse(settings.googleDriveSyncMarkdown)
        XCTAssertEqual(settings.selectedGoogleDriveMinutesFormats, [.docx])

        // Folder ID extraction from raw ID and Drive URLs
        XCTAssertNil(GoogleDriveFileNaming.extractFolderID(from: "   "))
        XCTAssertEqual(
            GoogleDriveFileNaming.extractFolderID(from: "1AbCDefGhIJkLmNoPqRsTuVwXyZ_123"),
            "1AbCDefGhIJkLmNoPqRsTuVwXyZ_123"
        )
        XCTAssertEqual(
            GoogleDriveFileNaming.extractFolderID(from: "https://drive.google.com/drive/folders/1AbCDefGhIJkLmNoPqRsTuVwXyZ_123?usp=sharing"),
            "1AbCDefGhIJkLmNoPqRsTuVwXyZ_123"
        )
        XCTAssertEqual(
            GoogleDriveFileNaming.extractFolderID(from: "https://drive.google.com/drive/u/0/folders/1XyZ_9876543210abcd"),
            "1XyZ_9876543210abcd"
        )

        // Daily folder & datetime prefix formatting
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 12
        comps.hour = 9
        comps.minute = 45
        let tz = TimeZone(secondsFromGMT: 7 * 3600)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let meetingDate = cal.date(from: comps)!

        XCTAssertEqual(GoogleDriveFileNaming.dailyFolderName(for: meetingDate, timeZone: tz), "20261212")
        XCTAssertEqual(GoogleDriveFileNaming.dateTimePrefix(for: meetingDate, timeZone: tz), "20261212_0945")

        // Title resolution priority: explicit > markdown subject field > non-generic H1 > fallback
        let mdWithSubject = "# BIÊN BẢN CUỘC HỌP\n**Chủ đề:** Họp chốt tiến độ API Q4 / Staging\n"
        XCTAssertEqual(
            GoogleDriveFileNaming.resolveMeetingTitle(explicitTitle: nil, minutesMarkdown: mdWithSubject, isVietnamese: true),
            "Họp chốt tiến độ API Q4 Staging"
        )
        XCTAssertEqual(
            GoogleDriveFileNaming.resolveMeetingTitle(explicitTitle: "Sprint 12: Review & Demo?", minutesMarkdown: mdWithSubject, isVietnamese: true),
            "Sprint 12 Review & Demo"
        )
        XCTAssertEqual(
            GoogleDriveFileNaming.resolveMeetingTitle(explicitTitle: "", minutesMarkdown: "# BIÊN BẢN CUỘC HỌP\n## I. Thông tin chung", isVietnamese: true),
            "Cuộc họp"
        )

        // Exact generated filenames
        XCTAssertEqual(
            GoogleDriveFileNaming.transcriptFileName(startedAt: meetingDate, title: "Họp chốt API Q4", isVietnamese: true, timeZone: tz),
            "20261212_0945 - Họp chốt API Q4 - Transcript & Dịch.md"
        )
        XCTAssertEqual(
            GoogleDriveFileNaming.minutesFileName(startedAt: meetingDate, title: "Họp chốt API Q4", format: .docx, isVietnamese: true, timeZone: tz),
            "20261212_0945 - Họp chốt API Q4 - Biên bản.docx"
        )
        XCTAssertEqual(
            GoogleDriveFileNaming.minutesFileName(startedAt: meetingDate, title: "API Kickoff", format: .pdf, isVietnamese: false, timeZone: tz),
            "20261212_0945 - API Kickoff - Minutes.pdf"
        )

        // Query literal escaping & multipart payload
        XCTAssertEqual(GoogleDriveFileNaming.escapeDriveQueryLiteral("Q4 'Sync' \\ test"), "Q4 \\'Sync\\' \\\\ test")
        let multipart = GoogleDriveFileNaming.buildMultipartUploadBody(
            metadataJSON: Data("{\"name\":\"a.md\"}".utf8),
            mimeType: "text/markdown",
            fileData: Data("hello".utf8),
            boundary: "B123"
        )
        let multipartStr = String(data: multipart, encoding: .utf8) ?? ""
        XCTAssertTrue(multipartStr.contains("--B123\r\nContent-Type: application/json"))
        XCTAssertTrue(multipartStr.contains("hello\r\n--B123--"))

        // PKCE & OAuth callback parser
        let pkce = PKCEPair.generate()
        XCTAssertGreaterThanOrEqual(pkce.codeVerifier.count, 40)
        XCTAssertNotEqual(pkce.codeVerifier, pkce.codeChallenge)
        let cb = OAuthCallbackResult.parse(requestLinePath: "/callback?code=abc%2F123&state=xyz")
        XCTAssertEqual(cb.code, "abc/123")
        XCTAssertEqual(cb.state, "xyz")
        XCTAssertNil(cb.error)

        // Built-in vs custom OAuth resolution
        let resolvedBuiltIn = GoogleDriveOAuthConfig.resolve(
            customClientID: "   ",
            customClientSecret: "",
            customUseFullScope: true,
            builtIn: (clientID: "built-in-id.apps.googleusercontent.com", clientSecret: "built-in-sec")
        )
        XCTAssertEqual(resolvedBuiltIn.clientID, "built-in-id.apps.googleusercontent.com")
        XCTAssertEqual(resolvedBuiltIn.clientSecret, "built-in-sec")
        XCTAssertFalse(resolvedBuiltIn.isCustom)
        XCTAssertFalse(resolvedBuiltIn.useFullScope)

        let resolvedCustom = GoogleDriveOAuthConfig.resolve(
            customClientID: "custom-id.apps.googleusercontent.com",
            customClientSecret: "custom-sec",
            customUseFullScope: true,
            builtIn: (clientID: "built-in-id.apps.googleusercontent.com", clientSecret: "built-in-sec")
        )
        XCTAssertEqual(resolvedCustom.clientID, "custom-id.apps.googleusercontent.com")
        XCTAssertEqual(resolvedCustom.clientSecret, "custom-sec")
        XCTAssertTrue(resolvedCustom.isCustom)
        XCTAssertTrue(resolvedCustom.useFullScope)
    }

    func testSystemAudioCaptureHotToggleMicrophoneSafeWhenIdle() throws {
        let capture = SystemAudioCapture()
        // Disabling microphone or requesting enable while idle must be safe no-ops without crashing
        XCTAssertNoThrow(try capture.setMicrophoneEnabled(false))
        XCTAssertNoThrow(try capture.setMicrophoneEnabled(true))
    }

    func testGoogleDriveFileTokenStoreRoundTripAndPermissions() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MLTTokenStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("gdrive-tokens.json", isDirectory: false)
        let store = GoogleDriveFileTokenStore(fileURL: fileURL)
        XCTAssertNil(store.load())

        let expires = Date(timeIntervalSince1970: 1_800_000_000)
        let tokens = GoogleDriveTokens(
            accessToken: "ya29.test-access",
            refreshToken: "1//test-refresh",
            expiresAt: expires,
            connectedEmail: "user@example.com",
            grantedScope: "https://www.googleapis.com/auth/drive.file"
        )
        try store.save(tokens)

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let posix = attrs[.posixPermissions] as? NSNumber
        XCTAssertEqual(posix?.intValue, 0o600)

        let loaded = store.load()
        XCTAssertEqual(loaded, tokens)

        try store.delete()
        XCTAssertNil(store.load())
    }

    func testParseServerMessageFastPathSkipsLargeAudioOnlyFrames() {
        let largeAudioBase64 = String(repeating: "A", count: 4096)
        let audioOnlyJSON = """
        {"serverContent":{"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"\(largeAudioBase64)"}}]}}}
        """
        XCTAssertEqual(GeminiProtocol.parseServerMessage(Data(audioOnlyJSON.utf8)), .unknown)

        let mixedJSON = """
        {"serverContent":{"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"\(largeAudioBase64)"}}]},"outputTranscription":{"text":"Xin chào"},"turnComplete":true}}
        """
        XCTAssertEqual(
            GeminiProtocol.parseServerMessage(Data(mixedJSON.utf8)),
            .serverContent(
                inputText: nil,
                outputText: "Xin chào",
                modelText: nil,
                turnComplete: true,
                interrupted: false
            )
        )
    }

    func testDualChannelPCMMixerMixesAt1xRealtimeWithClampingAndSilenceFallback() {
        func makePCM(sample: Int16, count: Int) -> Data {
            var data = Data(capacity: count * 2)
            for _ in 0..<count {
                var le = sample.littleEndian
                withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
            }
            return data
        }

        func decodePCM(_ data: Data) -> [Int16] {
            let count = data.count / 2
            return data.withUnsafeBytes { raw in
                let bytes = raw.bindMemory(to: UInt8.self)
                return (0..<count).map { idx in
                    let lo = UInt16(bytes[idx * 2])
                    let hi = UInt16(bytes[idx * 2 + 1]) << 8
                    return Int16(bitPattern: lo | hi)
                }
            }
        }

        let mixer = DualChannelPCMMixer(chunkSampleCount: 1600, maxBufferedSamples: 3200, systemSilenceFallbackSeconds: 0.25)

        // When system audio is active within 250ms, mic buffers cleanly without emitting a second 2x stream
        let sysFirst = mixer.appendSystemPCM(makePCM(sample: 20_000, count: 800), timestamp: 10.0)
        XCTAssertTrue(sysFirst.isEmpty)

        let micWhileSysActive = mixer.appendMicPCM(makePCM(sample: 20_000, count: 1600), timestamp: 10.05)
        XCTAssertTrue(micWhileSysActive.isEmpty)

        let sysSecond = mixer.appendSystemPCM(makePCM(sample: 20_000, count: 800), timestamp: 10.10)
        XCTAssertEqual(sysSecond.count, 1)
        let mixedSamples = decodePCM(sysSecond[0])
        XCTAssertEqual(mixedSamples.count, 1600)
        XCTAssertEqual(mixedSamples.first, Int16.max) // 20_000 + 20_000 saturates to 32_767
        XCTAssertEqual(mixedSamples.last, Int16.max)

        // When system audio has been silent for >= 0.25s, mic-only chunks emit directly
        let micAfterSilence = mixer.appendMicPCM(makePCM(sample: 1_234, count: 1600), timestamp: 10.50)
        XCTAssertEqual(micAfterSilence.count, 1)
        XCTAssertEqual(decodePCM(micAfterSilence[0]).first, 1_234)

        // Overflow cap drops oldest samples cleanly without crashing or exceeding chunk timing
        let cappedSys = mixer.appendSystemPCM(makePCM(sample: 500, count: 5000), timestamp: 11.0)
        XCTAssertEqual(cappedSys.count, 2) // maxBufferedSamples = 3200 -> 2 chunks of 1600
    }

    @MainActor
    func testBuildLiveDynamicContextSummarizesAndCapsLength() {
        let suite = "MeetingLiveTranslatorTests-DynamicContext-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let vm = MeetingSessionViewModel(settings: AppSettings(defaults: defaults))
        vm.stageSummaries = [
            StageSummary(
                stageIndex: 1,
                elapsedStart: 0,
                elapsedEnd: 300,
                coveredNoteCount: 8,
                bullets: ["Thảo luận triển khai Upchain trên pre-prod 2 cho dự án EUDR."],
                rawText: "- Thảo luận triển khai Upchain trên pre-prod 2 cho dự án EUDR."
            )
        ]
        vm.summaryNotes = [
            SummaryNote(
                elapsedStart: 300,
                elapsedEnd: 335,
                bullets: ["Fabien sẽ mời team vào test tenant mới."],
                rawText: "- Fabien sẽ mời team vào test tenant mới.",
                isFinal: true
            )
        ]
        vm.enEntries = [
            TranscriptEntry(text: "Please invite Isabelle to pre-prod 2.", isFinal: true)
        ]

        let ctx = vm.buildLiveDynamicContext()
        XCTAssertTrue(ctx.contains("Upchain"))
        XCTAssertTrue(ctx.contains("Fabien"))
        XCTAssertTrue(ctx.contains("Recent utterances:"))
        XCTAssertLessThanOrEqual(ctx.count, 900)
    }

    func testTeleprompterScriptParsingFoldingAndCJK() {
        let script = TeleprompterScript.parse("Xin chào các bạn.\n今日はプレゼンです。")
        XCTAssertEqual(script.blocks.count, 2)
        XCTAssertEqual(script.tokens.first?.normalizedFolded, "xin")
        // Verify Vietnamese 'đ' folding works cleanly
        let dScript = TeleprompterScript.parse("Đường đi đúng đắn.")
        XCTAssertEqual(dScript.tokens.map(\.normalizedFolded), ["duong", "di", "dung", "dan"])

        // Verify CJK chunks get split into <= 2-character segments rather than one monolithic token
        XCTAssertGreaterThan(script.speakableCount, 5)
        XCTAssertEqual(script.tokens.first(where: { $0.normalizedExact == "chào" })?.pauseWeight, 1.0)
        XCTAssertEqual(script.tokens.first(where: { $0.displayText == "bạn." })?.pauseWeight, 1.75)
    }

    func testTeleprompterAlignerTracksMonotonicallyAndResistsFalseJumps() {
        let text = "Xin chào mọi người, hôm nay chúng ta cùng tổng kết tiến độ triển khai hệ thống thanh toán mới cho quý bốn."
        let script = TeleprompterScript.parse(text)
        var aligner = TeleprompterAligner(script: script)

        // Step 1: exact cumulative partial recognition moves smoothly
        let idx1 = aligner.applySpokenText("xin chào mọi người", isCumulativePartial: true)
        XCTAssertEqual(idx1, 4)

        // Step 2: a noisy unrelated 1-word hallucination far ahead ('mới' at index ~17) must NOT trigger a premature jump
        let noisyJump = aligner.applySpokenText("mới", isCumulativePartial: false)
        XCTAssertEqual(noisyJump, 4)

        // Step 3: deliberate 3-word skip ahead catches up cleanly
        let caughtUp = aligner.applySpokenText("tổng kết tiến độ", isCumulativePartial: false)
        XCTAssertGreaterThanOrEqual(caughtUp, 11)

        // Step 4: seek & reset behavior
        aligner.seek(to: 2)
        XCTAssertEqual(aligner.cursorIndex, 2)
        aligner.reset()
        XCTAssertEqual(aligner.cursorIndex, 0)

        // Step 5: progress & estimated remaining seconds
        XCTAssertEqual(script.progress(at: 0), 0, accuracy: 0.001)
        XCTAssertGreaterThan(script.estimatedRemainingSeconds(from: 0, wpm: 140), 0)
    }

    @MainActor
    func testTeleprompterSettingsDefaults() {
        let suite = "MeetingLiveTranslatorTests-TeleprompterDefaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.teleprompterScript, "")
        XCTAssertEqual(settings.teleprompterWPM, 140)
        XCTAssertEqual(settings.teleprompterFontSize, 16.0)
        XCTAssertEqual(settings.teleprompterSpeechLocale, "vi-VN")
        XCTAssertEqual(settings.teleprompterVoiceEngine, "apple")
    }

    func testTeleprompterMarkdownCuesAreSkippedAndSlideSeekingWorks() {
        let md = """
        # Slide 1: **Intro**
        > Pause 2 seconds and smile
        [Slide 1 cue]
        <!-- Hidden HTML reminder -->
        ---
        Hello **world**, welcome to *our* `v2` [click next slide] demo with [API docs](https://example.com).
        # Slide 2: Metrics
        - Latency dropped by **18%**
        1. Deployed cleanly
        """
        let script = TeleprompterScript.parse(md)

        // Verify structural non-spoken blocks
        let headings = script.blocks.filter {
            if case .heading = $0.kind { return true }
            return false
        }
        XCTAssertEqual(headings.count, 2)
        if case let .heading(level, text) = headings[0].kind {
            XCTAssertEqual(level, 1)
            XCTAssertEqual(text, "Slide 1: Intro")
        }
        let notes = script.blocks.filter {
            if case .note = $0.kind { return true }
            return false
        }
        XCTAssertEqual(notes.count, 3)
        XCTAssertTrue(script.blocks.contains { $0.kind == .divider })

        // Verify bullets & numbered lists strip markers cleanly
        let bullets = script.blocks.filter {
            if case .bullet = $0.kind { return true }
            return false
        }
        XCTAssertEqual(bullets.count, 2)

        // Inline cue exists visually as non-speakable token, excluded from speakableCount
        let inlineCues = script.tokens.filter { $0.kind == .cue }
        XCTAssertEqual(inlineCues.count, 1)
        XCTAssertEqual(inlineCues[0].displayText, "click next slide")
        XCTAssertFalse(inlineCues[0].isSpeakable)

        // Markdown link drops URL and keeps spoken label
        XCTAssertTrue(script.tokens.contains { $0.displayText == "API" && $0.isSpeakable })
        XCTAssertTrue(script.tokens.contains { $0.displayText == "docs." && $0.isSpeakable })
        XCTAssertFalse(script.tokens.contains { $0.displayText.contains("example.com") })

        // Bold, italic, code flags preserved on spoken tokens
        XCTAssertTrue(script.tokens.contains { $0.normalizedFolded == "world" && $0.isBold })
        XCTAssertTrue(script.tokens.contains { $0.normalizedFolded == "our" && $0.isItalic })
        XCTAssertTrue(script.tokens.contains { $0.normalizedFolded == "v2" && $0.isCode })

        // Aligner & Auto WPM skip inline cues seamlessly
        var aligner = TeleprompterAligner(script: script)
        XCTAssertEqual(script.activeHeadingBlockID(at: aligner.cursorIndex), headings[0].id)

        // Seek to inline cue jumps directly to next speakable word ("demo"), NOT stuck on cue
        aligner.seek(to: inlineCues[0].id)
        XCTAssertGreaterThan(aligner.cursorIndex, inlineCues[0].id)
        XCTAssertTrue(script.tokens[aligner.cursorIndex].isSpeakable)

        // Seek to Slide 2 heading activates Slide 2 banner and lands on "Latency"
        aligner.seek(to: headings[1].anchorTokenIndex)
        XCTAssertEqual(script.activeHeadingBlockID(at: aligner.cursorIndex), headings[1].id)
        XCTAssertEqual(script.tokens[aligner.cursorIndex].normalizedFolded, "latency")
    }

    @MainActor
    func testTeleprompterFileImportSanitizesBOMAndValidatesErrors() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TeleprompterImportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let mdFile = tmpDir.appendingPathComponent("deck.md")
        let rawWithBOMAndCRLF = "\u{FEFF}# Slide 1: Intro\r\n> Stage cue\r\nHello **everyone**."
        try rawWithBOMAndCRLF.write(to: mdFile, atomically: true, encoding: .utf8)

        let loaded = try TeleprompterScript.loadText(from: mdFile)
        XCTAssertFalse(loaded.hasPrefix("\u{FEFF}"))
        XCTAssertFalse(loaded.contains("\r"))
        let parsedLoaded = TeleprompterScript.parse(loaded)
        if case let .heading(_, title) = parsedLoaded.blocks.first?.kind {
            XCTAssertEqual(title, "Slide 1: Intro")
        } else {
            XCTFail("Expected BOM-stripped first line to parse as heading")
        }

        let suite = "MeetingLiveTranslatorTests-Import-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = MeetingSessionViewModel(settings: AppSettings(defaults: defaults))

        XCTAssertTrue(vm.importTeleprompterScript(from: mdFile))
        XCTAssertEqual(vm.settings.teleprompterScript, "# Slide 1: Intro\n> Stage cue\nHello **everyone**.")
        XCTAssertEqual(vm.teleprompterCursorIndex, 0)
        XCTAssertNil(vm.teleprompterError)

        // Empty file should fail cleanly without overwriting existing script
        let emptyFile = tmpDir.appendingPathComponent("empty.txt")
        try "   \r\n  ".write(to: emptyFile, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try TeleprompterScript.loadText(from: emptyFile))
        XCTAssertFalse(vm.importTeleprompterScript(from: emptyFile))
        XCTAssertNotNil(vm.teleprompterError)
        XCTAssertEqual(vm.settings.teleprompterScript, "# Slide 1: Intro\n> Stage cue\nHello **everyone**.")
    }

    @MainActor
    func testTeleprompterVoiceTrackerStartStopLifecycleAndFailureReset() async throws {
        // 1. Calling stop() while inactive must NOT fire spurious onRunningChange(false)
        let tracker = TeleprompterVoiceTracker()
        var runningEvents: [Bool] = []
        tracker.onRunningChange = { running in
            runningEvents.append(running)
        }
        tracker.stop()
        XCTAssertTrue(runningEvents.isEmpty)

        // 2. Starting voice-follow with Gemini engine and missing API key must surface error and reset playing state
        let suite = "MeetingLiveTranslatorTests-VoiceLifecycle-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        settings.enableAutoSave = false
        settings.apiKey = ""
        settings.teleprompterVoiceEngine = TeleprompterVoiceEngine.gemini.rawValue
        settings.teleprompterScript = "Xin chào quý anh chị hôm nay."

        let vm = MeetingSessionViewModel(settings: settings)
        vm.setTeleprompterMode(.voiceFollow)
        vm.toggleTeleprompterPlayback()

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertFalse(vm.teleprompterIsPlaying)
        XCTAssertNotNil(vm.teleprompterError)
    }

    func testMiniModeTabPropertiesAndWindowLayoutCalculator() {
        XCTAssertFalse(MiniModeTab.translation.isExpandedPanel)
        XCTAssertFalse(MiniModeTab.original.isExpandedPanel)
        XCTAssertFalse(MiniModeTab.summary.isExpandedPanel)
        XCTAssertTrue(MiniModeTab.questions.isExpandedPanel)
        XCTAssertTrue(MiniModeTab.teleprompter.isExpandedPanel)

        XCTAssertEqual(MiniModeTab.translation.minHeight, 70)
        XCTAssertEqual(MiniModeTab.questions.minHeight, 180)
        XCTAssertEqual(MiniModeTab.teleprompter.minHeight, 180)
        XCTAssertEqual(MiniModeTab.minWidth, 560)

        let screen = MiniWindowRect(x: 0, y: 0, width: 1440, height: 900)

        // 1. Initial compact frame centered near bottom
        let initialCompact = MiniWindowLayoutCalculator.computeInitialFrame(
            visibleFrame: screen,
            isExpanded: false,
            savedCompactFrame: nil,
            savedExpandedWidth: nil,
            savedExpandedHeight: nil
        )
        XCTAssertEqual(initialCompact.height, 84)
        XCTAssertGreaterThanOrEqual(initialCompact.width, 620)
        XCTAssertEqual(initialCompact.minY, 28)

        // 2. Transition from bottom-anchored compact bar -> expands UPWARD keeping minY anchored
        let bottomCompact = MiniWindowRect(x: 320, y: 40, width: 780, height: 84)
        let expandedUpward = MiniWindowLayoutCalculator.computeTabTransitionFrame(
            currentFrame: bottomCompact,
            visibleFrame: screen,
            targetExpanded: true,
            savedCompactHeight: nil,
            savedExpandedHeight: nil
        )
        XCTAssertEqual(expandedUpward.width, 780)
        XCTAssertEqual(expandedUpward.height, 260)
        XCTAssertEqual(expandedUpward.minY, 40)

        // 3. Transition from top-anchored compact bar (below webcam) -> expands DOWNWARD keeping maxY anchored
        let topCompact = MiniWindowRect(x: 320, y: 780, width: 760, height: 84) // maxY = 864
        let expandedDownward = MiniWindowLayoutCalculator.computeTabTransitionFrame(
            currentFrame: topCompact,
            visibleFrame: screen,
            targetExpanded: true,
            savedCompactHeight: nil,
            savedExpandedHeight: 280
        )
        XCTAssertEqual(expandedDownward.width, 760)
        XCTAssertEqual(expandedDownward.height, 280)
        XCTAssertEqual(expandedDownward.maxY, 864)
        XCTAssertEqual(expandedDownward.minY, 584)

        // 4. Shrinking back to compact restores savedCompactHeight while preserving anchor
        let shrunkBack = MiniWindowLayoutCalculator.computeTabTransitionFrame(
            currentFrame: expandedDownward,
            visibleFrame: screen,
            targetExpanded: false,
            savedCompactHeight: 96,
            savedExpandedHeight: 280
        )
        XCTAssertEqual(shrunkBack.width, 760)
        XCTAssertEqual(shrunkBack.height, 96)
        XCTAssertEqual(shrunkBack.maxY, 864)

        // 5. Clamping inside visible screen bounds if pushed near right/top edge
        let nearEdge = MiniWindowRect(x: 1100, y: 830, width: 780, height: 84)
        let clampedExpanded = MiniWindowLayoutCalculator.computeTabTransitionFrame(
            currentFrame: nearEdge,
            visibleFrame: screen,
            targetExpanded: true,
            savedCompactHeight: nil,
            savedExpandedHeight: nil
        )
        XCTAssertLessThanOrEqual(clampedExpanded.maxX, screen.maxX)
        XCTAssertLessThanOrEqual(clampedExpanded.maxY, screen.maxY)
        XCTAssertGreaterThanOrEqual(clampedExpanded.minY, screen.minY)
    }

    func testTeleprompterLongParagraphNoMidSentenceBlockSplitAndPreservesStandaloneDash() {
        let paragraph = "Nhờ vậy, mọi hướng dẫn hôm nay đều bám sát thực tế vận hành tại nhà máy — từ lúc đăng ký trên `Optchain`, chuẩn hoá dữ liệu chất lượng và truy xuất nguồn gốc cho đến báo cáo và hỗ trợ áp dụng. Bây giờ, chúng ta cùng điểm qua các mốc thời gian quan trọng."
        let script = TeleprompterScript.parse(paragraph)

        // Over 45 tokens must stay in 1 continuous block without hard mid-sentence line breaks
        XCTAssertGreaterThan(script.tokens.count, 45)
        XCTAssertEqual(script.blocks.count, 1)

        // Standalone em-dash remains separate (isSpeakable == false) rather than gluing onto "máy"
        XCTAssertTrue(script.tokens.contains(where: { $0.displayText == "máy" && $0.isSpeakable }))
        XCTAssertFalse(script.tokens.contains(where: { $0.displayText == "máy—" }))
        guard let dashIndex = script.tokens.firstIndex(where: { $0.displayText == "—" }) else {
            return XCTFail("Expected standalone em-dash token")
        }
        XCTAssertFalse(script.tokens[dashIndex].isSpeakable)

        // Trailing comma immediately after inline code (`Optchain`,) still merges cleanly onto the token
        XCTAssertTrue(script.tokens.contains(where: { $0.displayText == "Optchain," && $0.isCode && $0.isSpeakable }))

        // Aligner skips standalone em-dash from "máy" straight to "từ"
        var aligner = TeleprompterAligner(script: script)
        aligner.seek(to: dashIndex - 1)
        XCTAssertEqual(script.tokens[aligner.cursorIndex].displayText, "máy")
        XCTAssertTrue(aligner.advanceOneWord())
        XCTAssertEqual(script.tokens[aligner.cursorIndex].displayText, "từ")
    }
}
