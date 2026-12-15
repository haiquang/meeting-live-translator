import SwiftUI
import AppKit
import MeetingCore

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case translation
    case models
    case storageDrive
    case display

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .translation: return "captions.bubble"
        case .models: return "cpu"
        case .storageDrive: return "icloud.and.arrow.up"
        case .display: return "macwindow"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var activeTab: SettingsTab = .general
    @State private var hoveredTab: SettingsTab? = nil
    @State private var revealAPIKey = false
    @State private var revealDriveSecret = false
    @State private var showCustomDriveOAuth = false
    @State private var showDomainPopover = false
    @State private var isCustomTranslateModel = false
    @State private var isCustomSummaryModel = false
    @State private var isCustomMinutesModel = false

    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }
    private func f(_ vi: String, _ en: String, _ arg0: String) -> String { lang.format(vi, en, arg0) }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Rectangle()
                .fill(StudioTheme.paneDivider)
                .frame(height: 1)

            HStack(spacing: 0) {
                sidebarRail

                Rectangle()
                    .fill(StudioTheme.paneDivider)
                    .frame(width: 1)

                detailPane
            }
        }
        .frame(width: 740, height: 575)
        .background(StudioTheme.canvasBase)
        .preferredColorScheme(.dark)
    }

    // MARK: - Header & Sidebar

    private var headerBar: some View {
        HStack {
            Text(t("Cài đặt Meeting Live Translator", "Meeting Live Translator Settings"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(StudioTheme.inkPrimary)

            Spacer()

            Button(t("Xong", "Done")) {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioTheme.accentTeal)
            .controlSize(.regular)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 18)
        .frame(height: 48)
        .background(StudioTheme.toolbarSurface)
    }

    private var sidebarRail: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(SettingsTab.allCases) { tab in
                sidebarButton(for: tab)
            }

            Spacer()

            Text("Dark Studio Ink · GPLv3")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioTheme.inkMuted)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
        }
        .padding(10)
        .frame(width: 204)
        .frame(maxHeight: .infinity)
        .background(StudioTheme.canvasRecessed)
    }

    private func sidebarButton(for tab: SettingsTab) -> some View {
        let isActive = activeTab == tab
        let isHovered = hoveredTab == tab

        return Button {
            activeTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isActive ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                    .frame(width: 16)

                Text(tabTitle(tab))
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let dotColor = tabStatusDotColor(tab) {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isActive
                            ? StudioTheme.accentTeal.opacity(0.24)
                            : (isHovered ? Color.white.opacity(0.05) : Color.clear)
                    )
            )
            .overlay {
                if isActive {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(StudioTheme.accentTealBright.opacity(0.32), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredTab = hovering ? tab : (hoveredTab == tab ? nil : hoveredTab)
        }
    }

    private func tabTitle(_ tab: SettingsTab) -> String {
        switch tab {
        case .general: return t("Chung & API", "General & API")
        case .translation: return t("Dịch & Tóm tắt", "Translation & Summary")
        case .models: return t("Mô hình AI", "AI Models")
        case .storageDrive: return t("Lưu trữ & Drive", "Storage & Drive")
        case .display: return t("Hiển thị", "Display")
        }
    }

    private func tabSubtitle(_ tab: SettingsTab) -> String {
        switch tab {
        case .general:
            return t("Ngôn ngữ giao diện, Gemini API Key và lưu ý bảo mật", "Language, Gemini API key, and privacy behavior")
        case .translation:
            return t("Dịch trực tiếp, chuyên ngành, tóm tắt chặng và thuật ngữ riêng", "Live translation, domain context, summaries, and glossary")
        case .models:
            return t("Chọn mô hình Gemini cho dịch, tóm tắt và biên bản cuộc họp", "Choose Gemini models for translation, summary, and minutes")
        case .storageDrive:
            return t("Tự động lưu lịch sử trên máy và đồng bộ lên Google Drive", "Local session auto-save and Google Drive sync")
        case .display:
            return t("Độ trong suốt, ẩn chia sẻ màn hình và hiển thị chữ mượt", "Transparency, screen-share privacy, and smooth text reveal")
        }
    }

    private func tabStatusDotColor(_ tab: SettingsTab) -> Color? {
        switch tab {
        case .general:
            return settings.trimmedAPIKey.isEmpty ? StudioTheme.accentAmber : StudioTheme.accentEmerald
        case .storageDrive:
            return viewModel.isGoogleDriveConnected ? StudioTheme.accentEmerald : nil
        case .translation, .models, .display:
            return nil
        }
    }

    // MARK: - Detail Content

    private var detailPane: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tabTitle(activeTab))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(StudioTheme.inkPrimary)
                    Text(tabSubtitle(activeTab))
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkSecondary)
                }

                hairlineDivider

                switch activeTab {
                case .general:
                    generalTabContent
                case .translation:
                    translationTabContent
                case .models:
                    modelsTabContent
                case .storageDrive:
                    storageDriveTabContent
                case .display:
                    displayTabContent
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(StudioTheme.canvasBase)
    }

    // MARK: - Tab 1: General & API

    private var generalTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsGroup(title: t("Ngôn ngữ ứng dụng", "App Language")) {
                HStack {
                    Text(t("Ngôn ngữ giao diện", "App Language"))
                        .font(.system(size: 13))
                        .foregroundStyle(StudioTheme.inkPrimary)
                    Spacer()
                    Picker("", selection: $settings.appLanguageCode) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName(in: lang)).tag(option.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }

                Text(t(
                    "Thay đổi ngôn ngữ hiển thị toàn bộ ứng dụng ngay lập tức (không cần khởi động lại). Tách biệt với Ngôn ngữ dịch đích bên dưới.",
                    "Changes the app UI language immediately without restarting. Independent from Target Translation Language below."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(StudioTheme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            }

            hairlineDivider

            settingsGroup(title: t("Gemini API Key (Gói miễn phí Google AI Studio)", "Gemini API Key (Google AI Studio Free Tier)")) {
                HStack(spacing: 8) {
                    if revealAPIKey {
                        TextField("AIza...", text: $settings.apiKey)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                    } else {
                        SecureField("AIza...", text: $settings.apiKey)
                            .textFieldStyle(.roundedBorder)
                    }
                    Button(revealAPIKey ? t("Ẩn", "Hide") : t("Hiện", "Show")) {
                        revealAPIKey.toggle()
                    }
                    .controlSize(.small)
                }

                HStack {
                    Link(
                        t("Lấy Free API Key tại Google AI Studio", "Get Free API Key at Google AI Studio"),
                        destination: URL(string: "https://aistudio.google.com/apikey")!
                    )
                    .font(.system(size: 11.5))
                    Spacer()
                    Text(t("Hỗ trợ biến môi trường GEMINI_API_KEY", "Supports GEMINI_API_KEY env variable"))
                        .font(.system(size: 11))
                        .foregroundStyle(StudioTheme.inkMuted)
                }
            }

            hairlineDivider

            settingsGroup(title: t("Lưu ý quyền riêng tư & hiển thị", "Privacy & Window Behavior Notes")) {
                Text(t(
                    "• Trên gói miễn phí của Google AI Studio, dữ liệu audio/transcript gửi lên có thể được Google sử dụng để cải thiện mô hình. App không tự lưu file ghi âm xuống ổ cứng; chỉ tự động lưu biên bản chữ (.md) khi bật Auto-save.\n• Khi bật \"Ẩn khỏi chia sẻ màn hình\", cửa sổ sẽ ẩn khỏi cả Meet/Zoom và công cụ chụp ảnh màn hình của macOS.",
                    "• On the Google AI Studio free tier, sent audio/transcript data may be used by Google to improve models. This app never writes raw audio to disk; it only saves Markdown transcripts/notes (.md) when Auto-save is enabled.\n• When \"Hide from screen share\" is enabled, the window is hidden from Meet/Zoom screen sharing and macOS screenshots."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(StudioTheme.inkSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Tab 2: Translation & Summary

    private var translationTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsGroup(title: t("Dịch thuật trực tiếp", "Live Translation")) {
                Toggle(
                    t("Bật dịch trực tiếp (tắt để chỉ ghi gốc & tóm tắt từ transcript gốc)", "Enable live translation (turn off to transcribe & summarize from original only)"),
                    isOn: $settings.enableLiveTranslation
                )
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack {
                    Text(t("Ngôn ngữ dịch đích", "Target Translation Language"))
                        .font(.system(size: 13))
                        .foregroundStyle(settings.enableLiveTranslation ? StudioTheme.inkPrimary : StudioTheme.inkMuted)
                    Spacer()
                    Picker("", selection: $settings.targetLanguageCode) {
                        ForEach(TargetLanguage.allCases) { targetLang in
                            Text(targetLang.displayName(in: lang)).tag(targetLang.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
                .disabled(!settings.enableLiveTranslation)

                HStack {
                    Text(t("Chuyên ngành dịch", "Translation Domain"))
                        .font(.system(size: 13))
                        .foregroundStyle(settings.enableLiveTranslation ? StudioTheme.inkPrimary : StudioTheme.inkMuted)
                    Spacer()
                    Text(TranslationDomain.resolve(id: settings.translationDomainID).localizedDisplayName(in: lang))
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkSecondary)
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

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        t("Chuẩn hóa bản dịch theo ngữ cảnh (Dịch 2 nhịp - Free Tier)", "Context-Aware Translation Refiner (2-pass - Free Tier)"),
                        isOn: $settings.enableContextRefiner
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!settings.enableLiveTranslation)
                    .help(t("Hiện bản dịch nháp tức thời (<2s), rồi tự động dịch chuẩn lại theo ngữ cảnh cuộc họp ngay khi hết câu.", "Shows instant draft translation (<2s), then refines with meeting context once a sentence finishes."))

                    Text(t(
                        "Mặc định tắt để tránh chữ nhảy/viết lại khi đang đọc. Bạn vẫn có thể bấm nút ✨ trên từng dòng để dịch chuẩn theo yêu cầu.",
                        "Off by default to avoid distracting rewrites while reading. You can still click ✨ on any line to refine it on demand."
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkSecondary)
                }
            }

            hairlineDivider

            settingsGroup(title: t("Tóm tắt & Bộ lọc", "Summaries & Filtering")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(t("Chu kỳ note ý chính (tự nới ±5–10s nếu đang nói):", "Key-point note interval (auto-pads ±5–10s if speaking):"))
                            .font(.system(size: 13))
                            .foregroundStyle(StudioTheme.inkPrimary)
                        Spacer()
                        Text(lang.format("{0} giây", "{0} sec", "\(Int(settings.summaryIntervalSeconds))"))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(StudioTheme.accentTealBright)
                    }
                    Slider(value: $settings.summaryIntervalSeconds, in: 15...90, step: 5)
                }

                Toggle(
                    t("Lọc khoảng lặng (Silence Gate - tiết kiệm 20K TPM)", "Silence Gate (saves 20K TPM quota)"),
                    isOn: $settings.enableSilenceGate
                )
                .toggleStyle(.switch)
                .controlSize(.small)

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        t("Lọc chuyện cá nhân & ngoài lề khi tóm tắt và lập biên bản", "Filter personal small talk & off-topic chatter in summaries & minutes"),
                        isOn: $settings.filterOffTopicChatter
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    Text(t(
                        "Tắt mặc định để mọi cuộc trò chuyện bình thường đều được tóm tắt. Bật trong họp công việc để tự bỏ qua tán gẫu ngoài lề, chào hỏi và kiểm tra mic/màn hình.",
                        "Off by default so normal conversations are always summarized. Turn on during work meetings to skip off-topic small talk, greetings, and mic/screen checks."
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }

            hairlineDivider

            settingsGroup(title: t("Glossary / Ngữ cảnh cuộc họp (tùy chọn)", "Glossary / Meeting Context (Optional)")) {
                Text(t("Dán tên dự án, thành viên, thuật ngữ viết tắt để dịch chuẩn hơn:", "Paste project names, speakers, acronyms, or domain terms for higher accuracy:"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioTheme.inkSecondary)

                TextEditor(text: $settings.glossaryContext)
                    .font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 92)
                    .background(StudioTheme.canvasRecessed)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.hairline, lineWidth: 1)
                    )
            }
        }
    }

    // MARK: - Tab 3: AI Models

    private var modelsTabContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(t("Chọn mô hình", "Model Selection"))
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(StudioTheme.accentTealBright)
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

            modelPickerRow(
                title: t("Model Dịch (Translate)", "Translate Model"),
                selectionValue: $settings.translateModel,
                isCustomFlag: $isCustomTranslateModel,
                options: GeminiModelCatalog.translateModels,
                placeholder: GeminiModelCatalog.defaultTranslateModel
            )

            hairlineDivider

            modelPickerRow(
                title: t("Model Tóm tắt & Chuẩn hóa", "Summary & Refiner Model"),
                selectionValue: $settings.summaryModel,
                isCustomFlag: $isCustomSummaryModel,
                options: GeminiModelCatalog.summaryModels,
                placeholder: GeminiModelCatalog.defaultSummaryModel
            )

            hairlineDivider

            modelPickerRow(
                title: t("Model Biên bản (MoM)", "Minutes Model (MoM)"),
                selectionValue: $settings.minutesModel,
                isCustomFlag: $isCustomMinutesModel,
                options: GeminiModelCatalog.minutesModels,
                placeholder: GeminiModelCatalog.defaultMinutesModel
            )

            hairlineDivider

            Text(t("Tự động retry & fallback: gemini-3.8-flash → gemma-4-31b-it", "Automatic retry & fallback: gemini-3.8-flash → gemma-4-31b-it"))
                .font(.system(size: 11.5))
                .foregroundStyle(StudioTheme.inkMuted)
        }
    }

    // MARK: - Tab 4: Storage & Drive

    private var storageDriveTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsGroup(title: t("Tự động lưu trên máy (.md)", "Local Auto-Save (.md)")) {
                Toggle(
                    t("Tự động lưu biên bản Markdown (.md)", "Auto-save meeting transcripts & notes (.md)"),
                    isOn: $settings.enableAutoSave
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(t("Tự động lưu sau mỗi lượt Summary, định kỳ mỗi phút, khi dừng hoặc khi thoát app.", "Auto-saves on every summary update, every 60s, on Stop, and before app quit."))

                VStack(alignment: .leading, spacing: 8) {
                    Text(t("Thư mục lưu:", "Save folder:"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkSecondary)

                    Text(settings.autoSaveDirectoryPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(StudioTheme.canvasRecessed)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(StudioTheme.hairline, lineWidth: 1)
                        )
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
                .opacity(settings.enableAutoSave ? 1.0 : 0.55)
            }

            hairlineDivider

            settingsGroup(title: t("Đồng bộ Google Drive", "Google Drive Sync")) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(viewModel.isGoogleDriveConnected ? StudioTheme.accentEmerald : StudioTheme.inkMuted.opacity(0.6))
                        .frame(width: 8, height: 8)
                    if viewModel.isGoogleDriveConnected {
                        Text(
                            viewModel.googleDriveEmail.isEmpty
                                ? t("Đã kết nối Google Drive", "Google Drive Connected")
                                : f("Đã kết nối: {0}", "Connected: {0}", viewModel.googleDriveEmail)
                        )
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(StudioTheme.inkPrimary)
                    } else {
                        Text(t("Chưa kết nối Google Drive", "Not connected to Google Drive"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(StudioTheme.inkSecondary)
                    }
                    Spacer()
                    if viewModel.isConnectingGoogleDrive {
                        ProgressView()
                            .controlSize(.small)
                    }
                    if viewModel.isGoogleDriveConnected {
                        Button(t("Ngắt kết nối", "Disconnect")) {
                            viewModel.disconnectGoogleDrive()
                        }
                        .controlSize(.small)
                    } else {
                        Button(t("Kết nối Google Drive", "Connect Google Drive")) {
                            viewModel.connectGoogleDrive()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioTheme.accentTeal)
                        .controlSize(.small)
                        .disabled(viewModel.isConnectingGoogleDrive)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(StudioTheme.canvasRecessed)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(StudioTheme.hairline, lineWidth: 1)
                )

                Toggle(
                    t("Tự động đồng bộ lên Google Drive sau khi tạo Biên bản", "Auto-sync to Google Drive after generating Minutes"),
                    isOn: $settings.enableGoogleDriveSync
                )
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 8) {
                    TextField(t("Thư mục chính trên Drive (mặc định: Summary)", "Root Drive Folder Name (default: Summary)"), text: $settings.googleDriveRootFolderName)
                        .textFieldStyle(.roundedBorder)

                    TextField(t("Folder ID hoặc URL thư mục Drive (tùy chọn)", "Drive Folder ID or URL (optional)"), text: $settings.googleDriveRootFolderID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(t("Định dạng Biên bản đồng bộ:", "Synced Minutes Formats:"))
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkSecondary)

                    HStack(spacing: 16) {
                        Toggle("Word (.docx)", isOn: $settings.googleDriveSyncDocx)
                        Toggle("PDF (.pdf)", isOn: $settings.googleDriveSyncPdf)
                        Toggle("Markdown (.md)", isOn: $settings.googleDriveSyncMarkdown)
                    }
                    .toggleStyle(.checkbox)

                    Text(t(
                        "Transcript & Bản dịch luôn xuất dạng .md. Cấu trúc lưu: <Thư mục>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Tiêu đề>.",
                        "Transcript & Translation always sync as .md. Saved under <RootFolder>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Title>."
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }

                let hasBuiltInOAuth = GoogleDriveOAuthConfig.hasBuiltInCredentials
                let hasCustomOAuthID = !settings.googleDriveClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let showCustomOAuthSection = showCustomDriveOAuth || !hasBuiltInOAuth || hasCustomOAuthID

                VStack(alignment: .leading, spacing: 8) {
                    if hasBuiltInOAuth && !hasCustomOAuthID {
                        Text(t(
                            "Ứng dụng đã tích hợp sẵn Google Drive OAuth — chỉ cần nhấn Kết nối ở trên.",
                            "Built-in Google Drive OAuth is ready — just click Connect above."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkSecondary)
                    } else if hasCustomOAuthID {
                        Text(t(
                            "Đang sử dụng OAuth Client riêng từ Google Cloud của bạn.",
                            "Using your own Google Cloud OAuth Client credentials."
                        ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.accentTealBright)
                    }

                    if hasBuiltInOAuth {
                        Button {
                            showCustomDriveOAuth.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: showCustomOAuthSection ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(t("Cấu hình OAuth Client riêng (Nâng cao)", "Custom OAuth Client (Advanced)"))
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(StudioTheme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }

                    if showCustomOAuthSection {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(t("OAuth Client ID (Desktop App)", "OAuth Client ID (Desktop App)"), text: $settings.googleDriveClientID)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))

                            HStack(spacing: 8) {
                                if revealDriveSecret {
                                    TextField(t("OAuth Client Secret (tùy chọn)", "OAuth Client Secret (optional)"), text: $settings.googleDriveClientSecret)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                } else {
                                    SecureField(t("OAuth Client Secret (tùy chọn)", "OAuth Client Secret (optional)"), text: $settings.googleDriveClientSecret)
                                        .textFieldStyle(.roundedBorder)
                                }
                                Button(revealDriveSecret ? t("Ẩn", "Hide") : t("Hiện", "Show")) {
                                    revealDriveSecret.toggle()
                                }
                                .controlSize(.small)
                            }

                            Toggle(
                                t("Cho phép ghi vào folder đã tạo thủ công (quyền drive)", "Allow writing into existing folders (full drive scope)"),
                                isOn: $settings.googleDriveUseFullScope
                            )
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .help(t(
                                "Mặc định chỉ xin quyền drive.file (an toàn tối đa). Bật tùy chọn này rồi kết nối lại nếu muốn đẩy vào thư mục có sẵn ngoài app.",
                                "Defaults to minimal drive.file scope. Enable and reconnect to upload into pre-existing Drive folders."
                            ))

                            Link(
                                t("Tạo OAuth Client ID tại Google Cloud Console", "Create OAuth Client ID at Google Cloud Console"),
                                destination: URL(string: "https://console.cloud.google.com/apis/credentials")!
                            )
                            .font(.system(size: 11.5))
                        }
                        .padding(10)
                        .background(StudioTheme.canvasRecessed)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(StudioTheme.hairline, lineWidth: 1)
                        )
                    }
                }

                if let driveErr = viewModel.googleDriveSyncError, !driveErr.isEmpty {
                    Text(driveErr)
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.accentCoral)
                } else if let driveNotice = viewModel.googleDriveSyncNotice, !driveNotice.isEmpty {
                    HStack(spacing: 8) {
                        Text(driveNotice)
                            .font(.system(size: 11.5))
                            .foregroundStyle(StudioTheme.accentEmerald)
                        if let folderURL = viewModel.lastGoogleDriveFolderURL {
                            Spacer()
                            Button(t("Mở trên Drive", "Open in Drive")) {
                                NSWorkspace.shared.open(folderURL)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 5: Display

    private var displayTabContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsGroup(title: t("Cửa sổ & Chia sẻ màn hình", "Window & Screen Sharing")) {
                Toggle(
                    t("Ẩn app khi chia sẻ màn hình (Hide from Screen Share)", "Hide window during screen sharing"),
                    isOn: $settings.hideFromScreenShare
                )
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle(
                    t("Hiện ô transcript gốc trong Mini Mode", "Show original transcript row in Mini Mode"),
                    isOn: $settings.miniShowEnglish
                )
                .toggleStyle(.switch)
                .controlSize(.small)

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        t("Hiển thị chữ mượt từng từ (Adaptive Smooth Reveal)", "Smooth word-by-word text reveal (Adaptive)"),
                        isOn: $settings.enableSmoothStreaming
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .help(t(
                        "Nhả từng từ tự nhiên thay vì bật cả đoạn từ Gemini Live, tự tăng tốc khi hàng đợi dài.",
                        "Smooths out batch text from Gemini Live by revealing words progressively with adaptive catch-up."
                    ))

                    Text(t(
                        "Bật: hiển thị chữ mượt từng cụm từ · Tắt: hiển thị theo từng batch như cũ",
                        "On: smooth adaptive text reveal · Off: classic batch display"
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkSecondary)
                }
            }

            hairlineDivider

            settingsGroup(title: t("Độ mờ trong suốt", "Opacity & Transparency")) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(t("Độ mờ cửa sổ chính (Full Mode):", "Main Window Opacity (Full Mode):"))
                            .font(.system(size: 13))
                            .foregroundStyle(StudioTheme.inkPrimary)
                        Spacer()
                        Text("\(Int((settings.fullModeOpacity * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(StudioTheme.accentTealBright)
                    }
                    Slider(value: $settings.fullModeOpacity, in: 0.55...1.0, step: 0.05)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(t("Độ mờ cửa sổ Mini PiP:", "Mini PiP Window Opacity:"))
                            .font(.system(size: 13))
                            .foregroundStyle(StudioTheme.inkPrimary)
                        Spacer()
                        Text("\(Int((settings.miniOpacity * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(StudioTheme.accentTealBright)
                    }
                    Slider(value: $settings.miniOpacity, in: 0.25...1.0, step: 0.05)
                }
            }
        }
    }

    // MARK: - Helpers

    private var hairlineDivider: some View {
        Rectangle()
            .fill(StudioTheme.hairline)
            .frame(height: 1)
    }

    @ViewBuilder
    private func settingsGroup<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
                .tracking(0.5)
                .foregroundStyle(StudioTheme.accentTealBright)

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(StudioTheme.inkPrimary)
                Spacer()
                Picker(
                    "",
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
                .labelsHidden()
                .frame(maxWidth: 260)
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
