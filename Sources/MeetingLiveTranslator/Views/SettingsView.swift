import SwiftUI
import AppKit
import MeetingCore

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var revealAPIKey = false
    @State private var showDomainPopover = false
    @State private var isCustomTranslateModel = false
    @State private var isCustomSummaryModel = false
    @State private var isCustomMinutesModel = false

    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(t("Cài đặt Meeting Live Translator", "Meeting Live Translator Settings"))
                    .font(.headline)
                Spacer()
                Button(t("Xong", "Done")) {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            Form {
                Section(t("Chung", "General")) {
                    Picker(t("Ngôn ngữ giao diện", "App Language"), selection: $settings.appLanguageCode) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName(in: lang)).tag(option.rawValue)
                        }
                    }

                    Text(t(
                        "Thay đổi ngôn ngữ hiển thị toàn bộ ứng dụng ngay lập tức (không cần khởi động lại). Tách biệt với Ngôn ngữ dịch đích bên dưới.",
                        "Changes the app UI language immediately without restarting. Independent from Target Translation Language below."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Section(t("Gemini API Key (Gói miễn phí Google AI Studio)", "Gemini API Key (Google AI Studio Free Tier)")) {
                    HStack {
                        if revealAPIKey {
                            TextField("AIza...", text: $settings.apiKey)
                                .textFieldStyle(.roundedBorder)
                        } else {
                            SecureField("AIza...", text: $settings.apiKey)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button(revealAPIKey ? t("Ẩn", "Hide") : t("Hiện", "Show")) {
                            revealAPIKey.toggle()
                        }
                    }

                    HStack {
                        Link(t("Lấy Free API Key tại Google AI Studio", "Get Free API Key at Google AI Studio"), destination: URL(string: "https://aistudio.google.com/apikey")!)
                            .font(.caption)
                        Spacer()
                        Text(t("Hỗ trợ biến môi trường GEMINI_API_KEY", "Supports GEMINI_API_KEY env variable"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Section(t("Dịch & Tóm tắt Live", "Live Translation & Summary")) {
                    Toggle(t("Bật dịch trực tiếp (tắt để chỉ ghi gốc & tóm tắt từ transcript gốc)", "Enable live translation (turn off to transcribe & summarize from original only)"), isOn: $settings.enableLiveTranslation)

                    Picker(t("Ngôn ngữ dịch đích", "Target Translation Language"), selection: $settings.targetLanguageCode) {
                        ForEach(TargetLanguage.allCases) { targetLang in
                            Text(targetLang.displayName(in: lang)).tag(targetLang.rawValue)
                        }
                    }
                    .disabled(!settings.enableLiveTranslation)
                    .help(t("Mặc định là Tiếng Việt (vi). Thay đổi ngay cả khi đang họp.", "Defaults to Vietnamese (vi). Can be switched live during a meeting."))

                    HStack {
                        Text(t("Chuyên ngành dịch", "Translation Domain"))
                        Spacer()
                        Text(TranslationDomain.resolve(id: settings.translationDomainID).localizedDisplayName(in: lang))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button(t("Chọn / Tìm...", "Choose / Search...")) {
                            showDomainPopover.toggle()
                        }
                        .controlSize(.small)
                        .popover(isPresented: $showDomainPopover, arrowEdge: .trailing) {
                            DomainPickerPopover(selectedDomainID: $settings.translationDomainID, appLanguage: lang) {
                                showDomainPopover = false
                            }
                        }
                    }
                    .disabled(!settings.enableLiveTranslation)
                    .help(t("Mặc định là Bình thường. Có thể tìm kiếm và đổi chuyên ngành ngay cả khi đang họp.", "Defaults to General. Search and switch domains live even mid-meeting."))

                    VStack(alignment: .leading) {
                        HStack {
                            Text(t("Chu kỳ note ý chính (tự nới ±5–10s nếu đang nói):", "Key-point note interval (auto-pads ±5–10s if speaking):"))
                            Spacer()
                            Text(lang.format("{0} giây", "{0} sec", "\(Int(settings.summaryIntervalSeconds))"))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.summaryIntervalSeconds, in: 15...90, step: 5)
                    }

                    Toggle(t("Lọc khoảng lặng (Silence Gate - tiết kiệm 20K TPM)", "Silence Gate (saves 20K TPM quota)"), isOn: $settings.enableSilenceGate)

                    Toggle(t("Chuẩn hóa bản dịch theo ngữ cảnh (Dịch 2 nhịp - Free Tier)", "Context-Aware Translation Refiner (2-pass - Free Tier)"), isOn: $settings.enableContextRefiner)
                        .disabled(!settings.enableLiveTranslation)
                        .help(t("Hiện bản dịch nháp tức thời (<2s), rồi tự động dịch chuẩn lại theo ngữ cảnh cuộc họp ngay khi hết câu.", "Shows instant draft translation (<2s), then refines with meeting context once a sentence finishes."))

                    Toggle(t("Lọc chuyện cá nhân & ngoài lề khi tóm tắt và lập biên bản", "Filter personal small talk & off-topic chatter in summaries & minutes"), isOn: $settings.filterOffTopicChatter)
                        .help(t(
                            "Tắt mặc định để mọi cuộc trò chuyện bình thường đều được tóm tắt. Bật trong họp công việc để tự bỏ qua tán gẫu ngoài lề, chào hỏi và kiểm tra mic/màn hình.",
                            "Off by default so normal conversations are always summarized. Turn on during work meetings to skip off-topic small talk, greetings, and mic/screen checks."
                        ))
                }

                Section(t("Hiển thị & Trong suốt (Full & Mini PiP)", "Appearance & Transparency (Full & Mini PiP)")) {
                    Toggle(t("Hiện ô transcript gốc trong Mini Mode", "Show original transcript row in Mini Mode"), isOn: $settings.miniShowEnglish)

                    Toggle(t("Hiển thị chữ mượt từng từ (Adaptive Smooth Reveal)", "Smooth word-by-word text reveal (Adaptive)"), isOn: $settings.enableSmoothStreaming)
                        .help(t(
                            "Nhả từng từ tự nhiên thay vì bật cả đoạn từ Gemini Live, tự tăng tốc khi hàng đợi dài.",
                            "Smooths out batch text from Gemini Live by revealing words progressively with adaptive catch-up."
                        ))

                    VStack(alignment: .leading) {
                        HStack {
                            Text(t("Độ mờ cửa sổ chính (Full Mode):", "Main Window Opacity (Full Mode):"))
                            Spacer()
                            Text("\(Int((settings.fullModeOpacity * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.fullModeOpacity, in: 0.55...1.0, step: 0.05)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text(t("Độ mờ cửa sổ Mini PiP:", "Mini PiP Window Opacity:"))
                            Spacer()
                            Text("\(Int((settings.miniOpacity * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $settings.miniOpacity, in: 0.25...1.0, step: 0.05)
                    }
                }

                Section(t("Tự động lưu biên bản (Auto-save)", "Auto-Save Sessions (.md)")) {
                    Toggle(t("Tự động lưu biên bản Markdown (.md)", "Auto-save meeting transcripts & notes (.md)"), isOn: $settings.enableAutoSave)
                        .help(t("Tự động lưu sau mỗi lượt Summary, định kỳ mỗi phút, khi dừng hoặc khi thoát app.", "Auto-saves on every summary update, every 60s, on Stop, and before app quit."))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(t("Thư mục lưu:", "Save folder:"))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(settings.autoSaveDirectoryPath)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .textSelection(.enabled)

                        HStack(spacing: 8) {
                            Button(t("Chọn thư mục...", "Choose Folder...")) {
                                chooseAutoSaveDirectory()
                            }
                            .controlSize(.small)

                            Button(t("Mở thư mục", "Open Folder")) {
                                let expanded = (settings.autoSaveDirectoryPath as NSString).expandingTildeInPath
                                let url = URL(fileURLWithPath: expanded, isDirectory: true)
                                try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                                NSWorkspace.shared.open(url)
                            }
                            .controlSize(.small)
                        }
                    }
                    .disabled(!settings.enableAutoSave)
                }

                Section(t("Glossary / Ngữ cảnh cuộc họp (tùy chọn)", "Glossary / Meeting Context (Optional)")) {
                    Text(t("Dán tên dự án, thành viên, thuật ngữ viết tắt để dịch chuẩn hơn:", "Paste project names, speakers, acronyms, or domain terms for higher accuracy:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $settings.glossaryContext)
                        .font(.callout)
                        .frame(height: 90)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                }

                Section(t("Mô hình AI (Models)", "AI Models")) {
                    modelPickerRow(
                        title: t("Model Dịch (Translate)", "Translate Model"),
                        selectionValue: $settings.translateModel,
                        isCustomFlag: $isCustomTranslateModel,
                        options: GeminiModelCatalog.translateModels,
                        placeholder: GeminiModelCatalog.defaultTranslateModel
                    )

                    modelPickerRow(
                        title: t("Model Tóm tắt & Chuẩn hóa", "Summary & Refiner Model"),
                        selectionValue: $settings.summaryModel,
                        isCustomFlag: $isCustomSummaryModel,
                        options: GeminiModelCatalog.summaryModels,
                        placeholder: GeminiModelCatalog.defaultSummaryModel
                    )

                    modelPickerRow(
                        title: t("Model Biên bản (MoM)", "Minutes Model (MoM)"),
                        selectionValue: $settings.minutesModel,
                        isCustomFlag: $isCustomMinutesModel,
                        options: GeminiModelCatalog.minutesModels,
                        placeholder: GeminiModelCatalog.defaultMinutesModel
                    )

                    HStack(spacing: 8) {
                        Text(t("Tự động retry & fallback: gemini-3.8-flash → gemma-4-31b-it", "Automatic retry & fallback: gemini-3.8-flash → gemma-4-31b-it"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(t("Khôi phục mặc định", "Reset Defaults")) {
                            settings.translateModel = GeminiModelCatalog.defaultTranslateModel
                            settings.summaryModel = GeminiModelCatalog.defaultSummaryModel
                            settings.minutesModel = GeminiModelCatalog.defaultMinutesModel
                            isCustomTranslateModel = false
                            isCustomSummaryModel = false
                            isCustomMinutesModel = false
                        }
                        .controlSize(.small)
                        .disabled(isUsingAllDefaultModels)
                    }
                }

                Section(t("Lưu ý quyền riêng tư & hiển thị", "Privacy & Window Behavior Notes")) {
                    Text(t(
                        "• Trên gói miễn phí của Google AI Studio, dữ liệu audio/transcript gửi lên có thể được Google sử dụng để cải thiện mô hình. App không tự lưu file ghi âm xuống ổ cứng; chỉ tự động lưu biên bản chữ (.md) khi bật Auto-save.\n• Khi bật \"Ẩn khỏi chia sẻ màn hình\", cửa sổ sẽ ẩn khỏi cả Meet/Zoom và công cụ chụp ảnh màn hình của macOS.",
                        "• On the Google AI Studio free tier, sent audio/transcript data may be used by Google to improve models. This app never writes raw audio to disk; it only saves Markdown transcripts/notes (.md) when Auto-save is enabled.\n• When \"Hide from screen share\" is enabled, the window is hidden from Meet/Zoom screen sharing and macOS screenshots."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 560, height: 700)
        .preferredColorScheme(.dark)
    }

    private var isUsingAllDefaultModels: Bool {
        GeminiModelCatalog.matchingPresetID(for: settings.translateModel, in: GeminiModelCatalog.translateModels) == GeminiModelCatalog.defaultTranslateModel
            && GeminiModelCatalog.matchingPresetID(for: settings.summaryModel, in: GeminiModelCatalog.summaryModels) == GeminiModelCatalog.defaultSummaryModel
            && GeminiModelCatalog.matchingPresetID(for: settings.minutesModel, in: GeminiModelCatalog.minutesModels) == GeminiModelCatalog.defaultMinutesModel
            && !isCustomTranslateModel
            && !isCustomSummaryModel
            && !isCustomMinutesModel
    }

    @ViewBuilder
    private func modelPickerRow(
        title: String,
        selectionValue: Binding<String>,
        isCustomFlag: Binding<Bool>,
        options: [GeminiModelOption],
        placeholder: String
    ) -> some View {
        let matchedID = GeminiModelCatalog.matchingPresetID(for: selectionValue.wrappedValue, in: options)
        let showingCustomField = isCustomFlag.wrappedValue || matchedID == nil

        VStack(alignment: .leading, spacing: 6) {
            Picker(
                title,
                selection: Binding<String>(
                    get: {
                        if isCustomFlag.wrappedValue {
                            return GeminiModelCatalog.customSelectionTag
                        }
                        return matchedID ?? GeminiModelCatalog.customSelectionTag
                    },
                    set: { newTag in
                        if newTag == GeminiModelCatalog.customSelectionTag {
                            isCustomFlag.wrappedValue = true
                        } else {
                            isCustomFlag.wrappedValue = false
                            selectionValue.wrappedValue = newTag
                        }
                    }
                )
            ) {
                ForEach(options) { option in
                    Text(option.label(in: lang)).tag(option.id)
                }
                Divider()
                Text(t("Tùy chỉnh (Custom ID)...", "Custom Model ID...")).tag(GeminiModelCatalog.customSelectionTag)
            }

            if showingCustomField {
                TextField(placeholder, text: selectionValue)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
            }
        }
    }

    private func chooseAutoSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let currentDir = (settings.autoSaveDirectoryPath as NSString).expandingTildeInPath
        panel.directoryURL = URL(fileURLWithPath: currentDir, isDirectory: true)

        if panel.runModal() == .OK, let url = panel.url {
            settings.autoSaveDirectoryPath = url.path
        }
    }
}
