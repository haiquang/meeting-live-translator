import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MeetingCore

struct MeetingMinutesSheet: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    private enum ViewMode: String, CaseIterable, Identifiable {
        case preview
        case raw
        var id: String { rawValue }
        func label(in lang: AppLanguage) -> String {
            switch self {
            case .preview: return lang.text("Xem trước", "Preview")
            case .raw: return "Markdown"
            }
        }
    }

    private enum ExportKind {
        case docx
        case pdf
        case markdown
    }

    @State private var viewMode: ViewMode = .preview
    @State private var customTitle = ""
    @State private var attendeesHint = ""
    @State private var copied = false
    @State private var exportError: String?
    @State private var lastExportedURL: URL?

    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }
    private func f(_ vi: String, _ en: String, _ args: String...) -> String {
        var result = lang.text(vi, en)
        for (idx, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(idx)}", with: arg)
        }
        return result
    }

    private static let fileDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH-mm"
        return f
    }()

    private var modelDisplayName: String {
        if let used = viewModel.lastMinutesModelUsed, !used.isEmpty {
            return GeminiMinutesClient.displayName(for: used)
        }
        return GeminiMinutesClient.displayName(for: settings.minutesModel)
    }

    private var selectedSourceButtonTitle: String {
        if let saved = viewModel.selectedSavedSession {
            return f(
                "Lịch sử · {0} · {1}",
                "History · {0} · {1}",
                saved.formattedDateLabel,
                saved.previewText
            )
        }
        if viewModel.canGenerateMinutes {
            return f(
                "Phiên hiện tại ({0} ghi chú)",
                "Current Session ({0} notes)",
                "\(viewModel.summaryNotes.count)"
            )
        }
        return t("Phiên hiện tại (Trống)", "Current Session (Empty)")
    }

    var body: some View {
        let activeDomain = TranslationDomain.resolve(id: settings.translationDomainID)

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudioTheme.accentTealBright)

                Text(t("Biên bản cuộc họp (MoM)", "Meeting Minutes (MoM)"))
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkPrimary)

                Text(TargetLanguage.shortBadge(for: settings.targetLanguageCode))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioTheme.accentTealBright)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(hex: 0x113334, alpha: 0.95))
                    )

                Text(modelDisplayName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(StudioTheme.controlFillSolid)
                    )

                if !activeDomain.isDefault {
                    Text(activeDomain.localizedShortLabel(in: lang))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(StudioTheme.controlFillSolid)
                        )
                }

                Spacer()

                Picker(t("Chế độ xem", "View mode"), selection: $viewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Text(mode.label(in: lang)).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)

                Button(t("Đóng", "Close")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(StudioTheme.toolbarSurface)

            Divider()

            // Source / History Selector
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.accentTealBright)

                Text(t("Nguồn dữ liệu:", "Source:"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .fixedSize()

                Menu {
                    Button {
                        lastExportedURL = nil
                        viewModel.selectMinutesSource(id: nil)
                    } label: {
                        let liveSummary = viewModel.canGenerateMinutes
                            ? f(
                                "Phiên hiện tại ({0} ghi chú · {1} câu)",
                                "Current Session ({0} notes · {1} lines)",
                                "\(viewModel.summaryNotes.count)",
                                "\(viewModel.enEntries.count)"
                            )
                            : t("Phiên hiện tại (Trống)", "Current Session (Empty)")
                        if viewModel.selectedMinutesSourceID == nil {
                            Label(liveSummary, systemImage: "checkmark")
                        } else {
                            Text(liveSummary)
                        }
                    }

                    Divider()

                    if viewModel.savedSessions.isEmpty {
                        Text(t("Chưa có lịch sử trong thư mục tự động lưu", "No history in Auto-Save folder yet"))
                    } else {
                        Section(f("Lịch sử đã lưu ({0})", "Saved History ({0})", "\(viewModel.savedSessions.count)")) {
                            ForEach(viewModel.savedSessions) { session in
                                Button {
                                    lastExportedURL = nil
                                    viewModel.selectMinutesSource(id: session.id)
                                } label: {
                                    let bbTag = session.hasExistingMinutes ? t(" · Đã có BB", " · Has MoM") : ""
                                    let itemLabel = "\(session.formattedDateLabel) (\(session.formattedSizeLabel)\(bbTag)) — \(session.previewText)"
                                    if viewModel.selectedMinutesSourceID == session.id {
                                        Label(itemLabel, systemImage: "checkmark")
                                    } else {
                                        Text(itemLabel)
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(selectedSourceButtonTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(StudioTheme.inkPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(StudioTheme.inkMuted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                viewModel.selectedSavedSession != nil
                                    ? StudioTheme.accentTealBright.opacity(0.45)
                                    : StudioTheme.elevatedBorder,
                                lineWidth: 1
                            )
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .disabled(viewModel.isGeneratingMinutes)

                if let saved = viewModel.selectedSavedSession {
                    Text(f("{0} ghi chú · {1} câu", "{0} notes · {1} lines", "\(saved.summaryCount)", "\(saved.transcriptCount)"))
                        .font(.system(size: 11))
                        .foregroundStyle(StudioTheme.inkMuted)
                        .fixedSize()

                    if saved.hasExistingMinutes {
                        Text(t("Đã có BB", "Has MoM"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(StudioTheme.accentEmerald)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(StudioTheme.accentEmerald.opacity(0.15))
                            )
                            .fixedSize()
                    }
                }

                Button {
                    viewModel.refreshSavedSessions()
                } label: {
                    if viewModel.isLoadingSavedSessions {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.65)
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .frame(width: 24, height: 24)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isGeneratingMinutes)
                .help(t("Quét lại thư mục lịch sử cuộc họp", "Rescan saved meeting history folder"))

                Button {
                    openExternalHistoryFile()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                        Text(t("Chọn .md...", "Choose .md..."))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
                .disabled(viewModel.isGeneratingMinutes)
                .help(t("Mở file lịch sử .md từ vị trí khác", "Open a meeting .md history file from disk"))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(StudioTheme.toolbarSurface)

            Divider()

            // Inputs & Generate Action
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t("Tên / Chủ đề cuộc họp (tùy chọn)", "Meeting Title / Topic (optional)"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(StudioTheme.inkMuted)
                    TextField(t("VD: Rà soát tiến độ API Gateway Q4", "e.g. Q4 API Gateway Migration Sync"), text: $customTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(t("Thành phần tham dự (tùy chọn)", "Attendees (optional)"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(StudioTheme.inkMuted)
                    TextField(t("VD: Quang, Team Mobile, Partner A", "e.g. Quang, Mobile Team, Partner A"), text: $attendeesHint)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(" ")
                        .font(.system(size: 10.5))
                    Button {
                        exportError = nil
                        lastExportedURL = nil
                        viewModel.generateMeetingMinutes(
                            customTitle: customTitle,
                            attendeesHint: attendeesHint
                        )
                    } label: {
                        HStack(spacing: 6) {
                            if viewModel.isGeneratingMinutes {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            Text(
                                viewModel.isGeneratingMinutes
                                    ? t("Đang tạo...", "Generating...")
                                    : (viewModel.meetingMinutesMarkdown.isEmpty ? t("Tạo biên bản", "Generate") : t("Tạo lại", "Regenerate"))
                            )
                            .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    (viewModel.isGeneratingMinutes || !viewModel.canGenerateMinutesForCurrentSelection)
                                        ? StudioTheme.controlFillActive
                                        : StudioTheme.accentTeal
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(viewModel.isGeneratingMinutes || !viewModel.canGenerateMinutesForCurrentSelection)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(StudioTheme.canvasRecessed)

            if let error = exportError ?? viewModel.minutesError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.accentAmber)
                    Text(error)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(StudioTheme.accentCoral.opacity(0.14))
            }

            Divider()

            // Body
            if viewModel.isGeneratingMinutes {
                VStack(spacing: 14) {
                    Spacer()
                    ProgressView()
                        .controlSize(.large)
                    Text(
                        viewModel.minutesStatusMessage.isEmpty
                            ? f("Đang tạo biên bản cuộc họp bằng {0}...", "Generating meeting minutes with {0}...", modelDisplayName)
                            : viewModel.minutesStatusMessage
                    )
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .multilineTextAlignment(.center)
                    Text(t(
                        "Tự động thử lại & chuyển dự phòng: Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\nBạn có thể đóng cửa sổ này — app sẽ gửi thông báo ngay khi hoàn tất.",
                        "Auto retry & fallback: Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\nYou can close this sheet — the app will notify you as soon as it's ready."
                    ))
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 480)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
                .background(StudioTheme.canvasBase)
            } else if viewModel.meetingMinutesMarkdown.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: viewModel.selectedSavedSession != nil ? "clock.arrow.circlepath" : "doc.text.magnifyingglass")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(StudioTheme.inkMuted)
                    if let saved = viewModel.selectedSavedSession {
                        Text(f("Lịch sử ngày {0}", "History from {0}", saved.formattedDateLabel))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(StudioTheme.inkPrimary)
                        Text(saved.previewText)
                            .font(.system(size: 12))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 480)
                        Button(t("Tạo biên bản từ lịch sử này", "Generate Minutes from History")) {
                            exportError = nil
                            lastExportedURL = nil
                            viewModel.generateMeetingMinutes(
                                customTitle: customTitle,
                                attendeesHint: attendeesHint
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioTheme.accentTeal)
                    } else {
                        Text(t("Tạo biên bản cuộc họp chuẩn MoM", "Generate Structured Meeting Minutes (MoM)"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(StudioTheme.inkPrimary)
                        Text(
                            viewModel.canGenerateMinutes
                                ? f(
                                    "Sử dụng {0} để tổng hợp theo chủ đề và xuất ra Word (.docx), PDF (.pdf) hoặc Markdown (.md).",
                                    "Uses {0} to synthesize key topics, decisions & action items into Word (.docx), PDF (.pdf), or Markdown (.md).",
                                    modelDisplayName
                                )
                                : t(
                                    "Phiên hiện tại chưa có dữ liệu. Hãy chọn một phiên từ menu Lịch sử ở trên hoặc mở trực tiếp file .md.",
                                    "Current session is empty. Choose a past meeting from the Source dropdown above or open an .md file."
                                )
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                        HStack(spacing: 10) {
                            Button(t("Tạo biên bản ngay", "Generate Now")) {
                                exportError = nil
                                lastExportedURL = nil
                                viewModel.generateMeetingMinutes(
                                    customTitle: customTitle,
                                    attendeesHint: attendeesHint
                                )
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(StudioTheme.accentTeal)
                            .disabled(!viewModel.canGenerateMinutesForCurrentSelection)

                            if !viewModel.canGenerateMinutes {
                                Button(t("Chọn file .md từ máy...", "Choose .md File...")) {
                                    openExternalHistoryFile()
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
                .background(StudioTheme.canvasBase)
            } else if viewMode == .preview {
                ScrollView {
                    MinutesMarkdownPreview(markdown: viewModel.meetingMinutesMarkdown)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(StudioTheme.canvasBase)
            } else {
                TextEditor(text: $viewModel.meetingMinutesMarkdown)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(StudioTheme.canvasBase)
            }

            Divider()

            if viewModel.isSyncingGoogleDrive
                || viewModel.googleDriveSyncError != nil
                || viewModel.googleDriveSyncNotice != nil {
                HStack(spacing: 8) {
                    if viewModel.isSyncingGoogleDrive {
                        ProgressView()
                            .controlSize(.small)
                    } else if viewModel.googleDriveSyncError != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    } else {
                        Image(systemName: "icloud.and.arrow.up.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioTheme.accentEmerald)
                    }

                    Text(viewModel.googleDriveSyncError ?? viewModel.googleDriveSyncNotice ?? "")
                        .font(.system(size: 11.5))
                        .foregroundStyle(viewModel.googleDriveSyncError != nil ? Color.red : StudioTheme.inkSecondary)
                        .lineLimit(2)

                    Spacer()

                    if let folderURL = viewModel.lastGoogleDriveFolderURL, viewModel.googleDriveSyncError == nil {
                        Button {
                            NSWorkspace.shared.open(folderURL)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.right.square")
                                Text(t("Mở trên Drive", "Open in Drive"))
                            }
                            .font(.system(size: 11.5, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(StudioTheme.toolbarSurface.opacity(0.95))
                Divider()
            }

            // Footer
            HStack(spacing: 8) {
                if let displayURL = lastExportedURL ?? viewModel.meetingMinutesFileURL {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([displayURL])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioTheme.accentEmerald)
                            Text(displayURL.lastPathComponent)
                                .font(.system(size: 11.5))
                                .foregroundStyle(StudioTheme.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(f("Mở trong Finder: {0}", "Reveal in Finder: {0}", displayURL.path))
                } else if viewModel.isGeneratingMinutes {
                    Text(f("Đang chờ {0} hoàn tất...", "Waiting for {0}...", modelDisplayName))
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkMuted)
                } else if let updatedAt = viewModel.meetingMinutesUpdatedAt {
                    Text(f("Tạo lúc {0}", "Generated at {0}", updatedAt.formatted(date: .omitted, time: .standard)))
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkMuted)
                }

                Spacer()

                Button {
                    viewModel.forceSyncCurrentMinutesToDrive(customTitle: customTitle)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "icloud.and.arrow.up")
                        Text(viewModel.isSyncingGoogleDrive
                             ? t("Đang đẩy...", "Syncing...")
                             : t("Đẩy lên Drive", "Force Sync Drive"))
                    }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.meetingMinutesMarkdown.isEmpty || viewModel.isGeneratingMinutes || viewModel.isSyncingGoogleDrive)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(viewModel.meetingMinutesMarkdown, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? t("Đã chép", "Copied") : t("Sao chép", "Copy"))
                    }
                }
                .disabled(viewModel.meetingMinutesMarkdown.isEmpty || viewModel.isGeneratingMinutes)

                Button {
                    exportMinutesFile(kind: .docx)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.richtext")
                        Text("Word (.docx)")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioTheme.accentTeal)
                .disabled(viewModel.meetingMinutesMarkdown.isEmpty || viewModel.isGeneratingMinutes)

                Button {
                    exportMinutesFile(kind: .pdf)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.fill")
                        Text("PDF (.pdf)")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.meetingMinutesMarkdown.isEmpty || viewModel.isGeneratingMinutes)

                Button {
                    exportMinutesFile(kind: .markdown)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                        Text(".md")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.meetingMinutesMarkdown.isEmpty || viewModel.isGeneratingMinutes)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(StudioTheme.toolbarSurface)
        }
        .frame(width: 840, height: 690)
        .preferredColorScheme(.dark)
        .onAppear {
            viewModel.minutesReadyNotice = nil
            viewModel.refreshSavedSessions(autoSelectIfCurrentEmpty: true)
            if viewModel.selectedMinutesSourceID == nil
                && viewModel.meetingMinutesMarkdown.isEmpty
                && !viewModel.isGeneratingMinutes
                && viewModel.canGenerateMinutes
                && !viewModel.isRunning
                && !settings.trimmedAPIKey.isEmpty {
                viewModel.generateMeetingMinutes(
                    customTitle: customTitle,
                    attendeesHint: attendeesHint
                )
            }
        }
    }

    private func openExternalHistoryFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var allowedTypes: [UTType] = [.plainText]
        if let mdType = UTType(filenameExtension: "md") {
            allowedTypes.insert(mdType, at: 0)
        }
        panel.allowedContentTypes = allowedTypes
        panel.directoryURL = MeetingHistoryStore.resolveDirectoryURL(directoryPath: settings.autoSaveDirectoryPath)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exportError = nil
        lastExportedURL = nil
        viewModel.importExternalHistorySession(url: url)
    }

    private func exportMinutesFile(kind: ExportKind) {
        exportError = nil
        let dateSuffix = Self.fileDateFormatter.string(from: viewModel.selectedSavedSession?.startedAt ?? Date())
        let baseTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? t("Biên bản cuộc họp", "Meeting Minutes")
            : customTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        let panel = NSSavePanel()
        panel.canCreateDirectories = true

        switch kind {
        case .docx:
            let docxType = UTType(filenameExtension: "docx") ?? .data
            panel.allowedContentTypes = [docxType]
            panel.nameFieldStringValue = "bien-ban-cuoc-hop-\(dateSuffix).docx"
        case .pdf:
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = "bien-ban-cuoc-hop-\(dateSuffix).pdf"
        case .markdown:
            panel.allowedContentTypes = [.plainText]
            panel.nameFieldStringValue = "bien-ban-cuoc-hop-\(dateSuffix).md"
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            switch kind {
            case .docx:
                let data = try MeetingMinutesExporter.exportDOCX(
                    markdown: viewModel.meetingMinutesMarkdown,
                    documentTitle: baseTitle
                )
                try data.write(to: url, options: .atomic)
            case .pdf:
                let data = try MeetingMinutesExporter.exportPDF(
                    markdown: viewModel.meetingMinutesMarkdown,
                    documentTitle: baseTitle
                )
                try data.write(to: url, options: .atomic)
            case .markdown:
                try viewModel.meetingMinutesMarkdown.write(to: url, atomically: true, encoding: .utf8)
            }
            lastExportedURL = url
        } catch {
            exportError = f("Lỗi xuất file: {0}", "Export error: {0}", error.localizedDescription)
        }
    }
}

private struct MinutesMarkdownPreview: View {
    let markdown: String

    private enum Block {
        case heading(level: Int, text: String)
        case quote(String)
        case bullet(String)
        case table(headers: [String], rows: [[String]])
        case paragraph(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(parseBlocks(markdown).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .heading(level, text):
                    inlineText(text)
                        .font(.system(
                            size: level == 1 ? 19 : (level == 2 ? 15 : 13.5),
                            weight: .bold
                        ))
                        .foregroundStyle(level == 2 ? StudioTheme.accentTealBright : StudioTheme.inkPrimary)
                        .padding(.top, level == 1 ? 0 : (level == 2 ? 8 : 4))
                        .textSelection(.enabled)

                case let .quote(text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(StudioTheme.accentTealBright)
                            .frame(width: 3)
                        inlineText(text)
                            .font(.system(size: 13))
                            .foregroundStyle(StudioTheme.inkPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(hex: 0x113334, alpha: 0.45))
                    )

                case let .bullet(text):
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(StudioTheme.accentTealBright)
                            .frame(width: 5, height: 5)
                            .padding(.top, 6)
                        inlineText(text)
                            .font(.system(size: 13))
                            .foregroundStyle(StudioTheme.inkPrimary)
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                case let .table(headers, rows):
                    tableView(headers: headers, rows: rows)

                case let .paragraph(text):
                    inlineText(text)
                        .font(.system(size: 13))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func inlineText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }

    private func tableView(headers: [String], rows: [[String]]) -> some View {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 1)
        return VStack(spacing: 0) {
            if !headers.isEmpty {
                tableRow(cells: headers, colCount: colCount, isHeader: true)
                Rectangle().fill(StudioTheme.elevatedBorder).frame(height: 1)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                tableRow(cells: row, colCount: colCount, isHeader: false)
                if idx < rows.count - 1 {
                    Rectangle().fill(StudioTheme.hairline).frame(height: 1)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(StudioTheme.canvasRecessed)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func tableRow(cells: [String], colCount: Int, isHeader: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<colCount, id: \.self) { col in
                let value = col < cells.count ? cells[col] : ""
                inlineText(value)
                    .font(.system(size: 12, weight: isHeader ? .semibold : .regular))
                    .foregroundStyle(isHeader ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                    .textSelection(.enabled)
                    .frame(
                        minWidth: col == 0 && colCount >= 4 ? 36 : nil,
                        maxWidth: col == 0 && colCount >= 4 ? 54 : .infinity,
                        alignment: .leading
                    )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isHeader ? StudioTheme.toolbarSurface : Color.clear)
    }

    private func parseBlocks(_ raw: String) -> [Block] {
        let lines = raw.components(separatedBy: .newlines)
        var blocks: [Block] = []
        var idx = 0

        while idx < lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                idx += 1
                continue
            }

            if trimmed.hasPrefix("### ") {
                blocks.append(.heading(level: 3, text: String(trimmed.dropFirst(4))))
                idx += 1
            } else if trimmed.hasPrefix("## ") {
                blocks.append(.heading(level: 2, text: String(trimmed.dropFirst(3))))
                idx += 1
            } else if trimmed.hasPrefix("# ") {
                blocks.append(.heading(level: 1, text: String(trimmed.dropFirst(2))))
                idx += 1
            } else if trimmed.hasPrefix("> ") {
                blocks.append(.quote(String(trimmed.dropFirst(2))))
                idx += 1
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                blocks.append(.bullet(String(trimmed.dropFirst(2))))
                idx += 1
            } else if trimmed.hasPrefix("|") {
                var tableLines: [String] = []
                while idx < lines.count {
                    let rowTrimmed = lines[idx].trimmingCharacters(in: .whitespaces)
                    guard rowTrimmed.hasPrefix("|") else { break }
                    tableLines.append(rowTrimmed)
                    idx += 1
                }
                if let parsedTable = parseTable(tableLines) {
                    blocks.append(parsedTable)
                }
            } else {
                blocks.append(.paragraph(trimmed))
                idx += 1
            }
        }

        return blocks
    }

    private func parseTable(_ rawLines: [String]) -> Block? {
        let parsedRows = rawLines.map { line -> [String] in
            var cells = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if cells.first?.isEmpty == true { cells.removeFirst() }
            if cells.last?.isEmpty == true { cells.removeLast() }
            return cells
        }
        guard !parsedRows.isEmpty else { return nil }

        let headers = parsedRows[0]
        var bodyRows: [[String]] = []
        for (i, row) in parsedRows.enumerated() where i > 0 {
            let isSeparator = row.allSatisfy { cell in
                let stripped = cell.replacingOccurrences(of: "-", with: "")
                    .replacingOccurrences(of: ":", with: "")
                    .trimmingCharacters(in: .whitespaces)
                return stripped.isEmpty
            }
            if !isSeparator {
                bodyRows.append(row)
            }
        }
        return .table(headers: headers, rows: bodyRows)
    }
}
