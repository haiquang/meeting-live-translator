import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MeetingCore

private enum AssistantPaneTab {
    case questions
    case teleprompter
}

struct ContentView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Binding var isMiniMode: Bool
    @Binding var showSettings: Bool

    @State private var assistantTab: AssistantPaneTab = .questions
    @State private var isEditingTeleprompter = false
    @State private var showOpacityPopover = false
    @State private var showDomainPopover = false
    @State private var showQuickContextPopover = false
    @State private var quickContextDraft = ""
    @State private var showMinutesSheet = false
    @State private var showClearConfirm = false
    @State private var autoScrollEN = true
    @State private var autoScrollVI = true
    @State private var autoScrollSummary = true
    @State private var showStageSummaries = false
    @State private var questionDraft = ""
    @State private var copiedMessageID: UUID?
    @State private var topRowRatio: CGFloat = 0.42
    @State private var topSplitRatio: CGFloat = 0.36
    @State private var bottomSplitRatio: CGFloat = 0.48
    @State private var dragStartTopRowHeight: CGFloat?
    @State private var dragStartTopLeftWidth: CGFloat?
    @State private var dragStartBottomLeftWidth: CGFloat?

    private var bgAlpha: Double { settings.fullModeOpacity }
    private var hasSessionContent: Bool {
        !viewModel.enEntries.isEmpty ||
        !viewModel.viEntries.isEmpty ||
        !viewModel.summaryNotes.isEmpty ||
        !viewModel.stageSummaries.isEmpty ||
        !viewModel.questionMessages.isEmpty
    }
    private var isTransparent: Bool { bgAlpha < 0.99 }
    private var textShadow: Color { isTransparent ? Color.black.opacity(0.65) : .clear }
    private var borderStroke: Color { isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline }
    private var barSurface: Color { StudioTheme.toolbarSurface.opacity(min(1.0, bgAlpha + 0.14)) }
    private var headerSurface: Color { StudioTheme.toolbarSurface.opacity(min(1.0, bgAlpha + 0.12)) }
    private var buttonShadow: Color { isTransparent ? Color.black.opacity(0.35) : .clear }
    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }
    private func f(_ vi: String, _ en: String, _ args: String...) -> String {
        var result = lang.text(vi, en)
        for (idx, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(idx)}", with: arg)
        }
        return result
    }
    private let panelHeaderHeight: CGFloat = 38

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            topControlBar
            Rectangle().fill(StudioTheme.paneDivider).frame(height: 1)

            if viewModel.isRunning && viewModel.isPaused {
                pausedStrip
                Rectangle().fill(StudioTheme.paneDivider).frame(height: 1)
            }

            if let errorBanner = viewModel.errorBanner {
                errorStrip(message: errorBanner)
                Rectangle().fill(StudioTheme.paneDivider).frame(height: 1)
            }

            if let readyNotice = viewModel.minutesReadyNotice {
                minutesReadyBanner(message: readyNotice)
                Rectangle().fill(StudioTheme.paneDivider).frame(height: 1)
            }

            GeometryReader { geo in
                let availableHeight = max(1, geo.size.height - 1)
                let minTopH = min(195, availableHeight * 0.45)
                let minBottomH = min(220, availableHeight * 0.55)
                let topH = min(
                    max(availableHeight * topRowRatio, minTopH),
                    max(minTopH, availableHeight - minBottomH)
                )
                let bottomH = max(0, availableHeight - topH)

                let availableWidth = max(1, geo.size.width - 1)
                let minTopLeftW = min(270, availableWidth * 0.4)
                let minTopRightW = min(440, availableWidth * 0.5)
                let topLeftW = min(
                    max(availableWidth * topSplitRatio, minTopLeftW),
                    max(minTopLeftW, availableWidth - minTopRightW)
                )
                let topRightW = max(0, availableWidth - topLeftW)

                let minBottomLeftW = min(300, availableWidth * 0.45)
                let minBottomRightW = min(320, availableWidth * 0.45)
                let bottomLeftW = min(
                    max(availableWidth * bottomSplitRatio, minBottomLeftW),
                    max(minBottomLeftW, availableWidth - minBottomRightW)
                )
                let bottomRightW = max(0, availableWidth - bottomLeftW)

                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        questionCoachPanel
                            .frame(width: topLeftW, height: topH)
                            .clipped()

                        PaneResizeDivider(
                            axis: .vertical,
                            onDragChanged: { deltaWidth in
                                let startWidth = dragStartTopLeftWidth ?? topLeftW
                                if dragStartTopLeftWidth == nil {
                                    dragStartTopLeftWidth = topLeftW
                                }
                                let clamped = min(
                                    max(startWidth + deltaWidth, minTopLeftW),
                                    max(minTopLeftW, availableWidth - minTopRightW)
                                )
                                topSplitRatio = clamped / availableWidth
                            },
                            onDragEnded: {
                                dragStartTopLeftWidth = nil
                            },
                            onDoubleClick: {
                                topSplitRatio = 0.36
                            }
                        )

                        summaryPanel
                            .frame(width: topRightW, height: topH)
                            .clipped()
                    }
                    .frame(width: geo.size.width, height: topH)

                    PaneResizeDivider(
                        axis: .horizontal,
                        onDragChanged: { deltaHeight in
                            let startHeight = dragStartTopRowHeight ?? topH
                            if dragStartTopRowHeight == nil {
                                dragStartTopRowHeight = topH
                            }
                            let clamped = min(
                                max(startHeight + deltaHeight, minTopH),
                                max(minTopH, availableHeight - minBottomH)
                            )
                            topRowRatio = clamped / availableHeight
                        },
                        onDragEnded: {
                            dragStartTopRowHeight = nil
                        },
                        onDoubleClick: {
                            topRowRatio = 0.42
                        }
                    )

                    HStack(spacing: 0) {
                        transcriptColumn(
                            title: t("Transcript gốc", "Original Transcript"),
                            tag: "AUTO",
                            tagColor: StudioTheme.inkSecondary,
                            surface: StudioTheme.canvasRecessed,
                            isPrimaryTrack: false,
                            entries: viewModel.enEntries,
                            autoScroll: $autoScrollEN,
                            emptyIcon: "waveform",
                            emptyTitle: t("Chưa có transcript gốc", "No original transcript yet"),
                            emptySubtitle: t(
                                "Nhấn \"Bắt đầu\" khi Google Meet, Zoom hoặc trình duyệt đang phát âm thanh.",
                                "Click \"Start\" while Google Meet, Zoom, or your browser is playing audio."
                            )
                        )
                        .frame(width: bottomLeftW, height: bottomH)
                        .clipped()

                        PaneResizeDivider(
                            axis: .vertical,
                            onDragChanged: { deltaWidth in
                                let startWidth = dragStartBottomLeftWidth ?? bottomLeftW
                                if dragStartBottomLeftWidth == nil {
                                    dragStartBottomLeftWidth = bottomLeftW
                                }
                                let clamped = min(
                                    max(startWidth + deltaWidth, minBottomLeftW),
                                    max(minBottomLeftW, availableWidth - minBottomRightW)
                                )
                                bottomSplitRatio = clamped / availableWidth
                            },
                            onDragEnded: {
                                dragStartBottomLeftWidth = nil
                            },
                            onDoubleClick: {
                                bottomSplitRatio = 0.48
                            }
                        )

                        transcriptColumn(
                            title: t("Dịch trực tiếp", "Live Translation"),
                            tag: TargetLanguage.shortBadge(for: settings.targetLanguageCode),
                            tagColor: StudioTheme.accentTealBright,
                            surface: StudioTheme.canvasBase,
                            isPrimaryTrack: true,
                            entries: viewModel.viEntries,
                            autoScroll: $autoScrollVI,
                            emptyIcon: "character.bubble",
                            emptyTitle: f(
                                "Bản dịch {0} trực tiếp",
                                "Live {0} Translation",
                                TargetLanguage.from(code: settings.targetLanguageCode)?.displayName(in: lang)
                                    ?? TargetLanguage.displayName(for: settings.targetLanguageCode)
                            ),
                            emptySubtitle: t(
                                "Các câu dịch sẽ hiển thị theo thời gian thực ngay tại đây, đồng bộ với cột bên trái.",
                                "Translated sentences appear here in real time, synced with the original column on the left."
                            )
                        )
                        .frame(width: bottomRightW, height: bottomH)
                        .clipped()
                    }
                    .frame(width: geo.size.width, height: bottomH)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Rectangle().fill(StudioTheme.paneDivider).frame(height: 1)
            statusFooter
        }
        .background(Color.clear)
        .scrollContentBackground(.hidden)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(viewModel: viewModel, settings: settings)
        }
        .sheet(isPresented: $showMinutesSheet) {
            MeetingMinutesSheet(viewModel: viewModel, settings: settings)
        }
        .alert(t("Xóa nội dung phiên hiện tại?", "Clear current session?"), isPresented: $showClearConfirm) {
            Button(t("Xóa phiên", "Clear Session"), role: .destructive) {
                viewModel.clearSession()
            }
            Button(t("Hủy", "Cancel"), role: .cancel) {}
        } message: {
            Text(
                t(
                    "Toàn bộ transcript, bản dịch, tóm tắt và gợi ý câu hỏi đang hiển thị trên màn hình sẽ bị xóa. File lịch sử đã tự động lưu (.md) trên máy vẫn được giữ nguyên.",
                    "All transcript, translation, summary notes, and suggested questions currently on screen will be cleared. Auto-saved history (.md) files on disk will not be deleted."
                )
            )
        }
    }

    // MARK: - Top Control Bar (Single Row, Zero Truncation)

    private var topControlBar: some View {
        HStack(spacing: 10) {
            Button(action: { viewModel.toggleStartStop() }) {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.isRunning ? "stop.fill" : "record.circle")
                        .font(.system(size: 12, weight: .semibold))
                    Text(viewModel.isRunning ? t("Dừng", "Stop") : t("Bắt đầu", "Start"))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(viewModel.isRunning ? StudioTheme.accentCoral : StudioTheme.accentTeal)
                )
                .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(viewModel.isRunning ? t("Dừng phiên dịch hiện tại", "Stop the active session") : t("Bắt đầu thu âm và dịch trực tiếp", "Start capturing & translating live audio"))

            if viewModel.isRunning {
                Button(action: { viewModel.togglePauseResume() }) {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(viewModel.isPaused ? t("Tiếp tục", "Resume") : t("Tạm dừng", "Pause"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(viewModel.isPaused ? Color.white : StudioTheme.accentAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(viewModel.isPaused ? StudioTheme.accentEmerald : StudioTheme.accentAmber.opacity(0.16))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(
                                viewModel.isPaused ? StudioTheme.accentEmerald : StudioTheme.accentAmber.opacity(0.45),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: buttonShadow, radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help(
                    viewModel.isPaused
                        ? t("Tiếp tục thu âm & tóm tắt trong phiên hiện tại", "Resume audio capture & summary in the current session")
                        : t("Tạm dừng thu âm & tóm tắt (dùng khi giải lao hoặc nói chuyện riêng)", "Pause audio capture & summary (for breaks or off-the-record talk)")
                )
            }

            SessionTelemetryView(
                telemetry: viewModel.telemetry,
                isRunning: viewModel.isRunning,
                isPaused: viewModel.isPaused
            )
                .help(t("Thời lượng & mức âm thanh đầu vào", "Session elapsed time & audio input level"))

            Rectangle()
                .fill(StudioTheme.hairline)
                .frame(width: 1, height: 18)

            HStack(spacing: 6) {
                Picker(t("Nguồn âm thanh", "Audio source"), selection: $viewModel.selectedSource) {
                    ForEach(viewModel.availableSources) { source in
                        Text(source.displayName(in: lang)).tag(source)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 160, maxWidth: 260)
                .disabled(viewModel.isRunning)

                StudioIconButton(
                    systemName: "arrow.clockwise",
                    tooltip: t("Làm mới danh sách ứng dụng đang mở", "Refresh open audio apps"),
                    isDisabled: viewModel.isRunning
                ) {
                    Task { await viewModel.refreshSources() }
                }
            }

            Spacer(minLength: 8)

            // Grouped icon toggles (Mic, Ghim, Ẩn Share) — compact & zero clipping
            HStack(spacing: 2) {
                StudioIconToggle(
                    isOn: Binding(
                        get: { settings.captureMicrophone },
                        set: { desired in
                            if desired != settings.captureMicrophone {
                                viewModel.toggleMicrophone()
                            }
                        }
                    ),
                    activeIcon: "mic.fill",
                    inactiveIcon: "mic.slash.fill",
                    tooltip: t(
                        "Bật/tắt thu thêm giọng của bạn qua Microphone ngay cả khi đang họp (tắt mặc định để giữ chất lượng tai nghe Bluetooth)",
                        "Toggle capturing your own voice via Microphone anytime (off by default to preserve Bluetooth audio quality)"
                    ),
                    inPill: true
                )

                StudioIconToggle(
                    isOn: $settings.fullModeAlwaysOnTop,
                    activeIcon: "pin.fill",
                    inactiveIcon: "pin",
                    tooltip: t(
                        "Ghim cửa sổ Full luôn nổi (tắt mặc định để Cmd+Tab bình thường)",
                        "Keep Full Mode window always on top (off by default for normal Cmd+Tab)"
                    ),
                    inPill: true
                )

                StudioIconToggle(
                    isOn: $settings.hideFromScreenShare,
                    activeIcon: "eye.slash.fill",
                    inactiveIcon: "eye",
                    tooltip: t(
                        "Ẩn cửa sổ này khi chia sẻ màn hình Meet/Zoom (cũng ẩn khi chụp ảnh màn hình)",
                        "Hide this window when sharing your screen on Meet/Zoom (also hides from macOS screenshots)"
                    ),
                    inPill: true
                )
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(StudioTheme.controlFillSolid)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
            )
            .shadow(color: buttonShadow, radius: 2, y: 1)

            Button {
                isMiniMode = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "pip.enter")
                        .font(.system(size: 12, weight: .medium))
                    Text("Mini")
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(StudioTheme.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(StudioTheme.controlFillSolid)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
                .shadow(color: buttonShadow, radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(t("Thu gọn thành thanh phụ đề nổi (⌘⇧M)", "Switch to floating Mini Subtitle bar (⌘⇧M)"))

            HStack(spacing: 6) {
                Button {
                    showOpacityPopover.toggle()
                } label: {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(settings.fullModeOpacity < 0.99 ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                        .frame(width: 28, height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(settings.fullModeOpacity < 0.99 ? Color(hex: 0x113334, alpha: 0.96) : StudioTheme.controlFillSolid)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                        )
                        .shadow(color: buttonShadow, radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .help(t("Chỉnh độ trong suốt cửa sổ", "Adjust window background opacity"))
                .popover(isPresented: $showOpacityPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(t("Độ trong suốt nền app", "Window Background Opacity"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(StudioTheme.inkPrimary)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(t("Cửa sổ chính (Full Mode)", "Main Window (Full Mode)"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(StudioTheme.inkSecondary)
                                Spacer()
                                Text("\(Int((settings.fullModeOpacity * 100).rounded()))%")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(StudioTheme.inkMuted)
                            }
                            Slider(value: $settings.fullModeOpacity, in: 0.55...1.0, step: 0.05)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Mini PiP")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(StudioTheme.inkSecondary)
                                Spacer()
                                Text("\(Int((settings.miniOpacity * 100).rounded()))%")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(StudioTheme.inkMuted)
                            }
                            Slider(value: $settings.miniOpacity, in: 0.25...1.0, step: 0.05)
                        }
                    }
                    .padding(14)
                    .frame(width: 250)
                }

                StudioIconButton(
                    systemName: "square.and.arrow.up",
                    tooltip: t("Xuất biên bản cuộc họp ra file Markdown (.md)", "Export session transcript & notes as Markdown (.md)"),
                    isDisabled: viewModel.enEntries.isEmpty && viewModel.viEntries.isEmpty && viewModel.summaryNotes.isEmpty
                ) {
                    saveMarkdownFile()
                }

                StudioIconButton(
                    systemName: "trash",
                    tooltip: t("Xóa nội dung phiên hiện tại", "Clear current session"),
                    isDisabled: !hasSessionContent
                ) {
                    showClearConfirm = true
                }

                StudioIconButton(
                    systemName: "gearshape",
                    tooltip: t("Cài đặt API Key, Ngôn ngữ, Glossary & Hiển thị", "Open Settings (API Key, Language, Glossary & Appearance)")
                ) {
                    showSettings = true
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(height: 48)
        .background(barSurface)
    }

    // MARK: - Actionable Error Strip

    private var pausedStrip: some View {
        HStack(spacing: 10) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(StudioTheme.accentAmber)

            Text(t(
                "Đang tạm dừng thu âm & tóm tắt (chuyện riêng / giải lao) — Nhấn \"Tiếp tục\" khi quay lại nội dung họp.",
                "Audio capture & summary paused (off-the-record / break) — Click \"Resume\" when back on topic."
            ))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(StudioTheme.inkPrimary)
                .lineLimit(1)

            Spacer()

            Button(t("Tiếp tục", "Resume")) {
                viewModel.resume()
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioTheme.accentEmerald)
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(StudioTheme.accentAmber.opacity(0.13))
    }

    private func errorStrip(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundStyle(StudioTheme.accentAmber)

            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(StudioTheme.inkPrimary)
                .lineLimit(2)

            Spacer()

            if message.localizedCaseInsensitiveContains("Screen") || message.localizedCaseInsensitiveContains("quyền") || message.localizedCaseInsensitiveContains("permission") {
                Button(t("Mở Privacy Settings", "Open Privacy Settings")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }

            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkSecondary)
            }
            .buttonStyle(.plain)
            .help(t("Đóng thông báo", "Dismiss"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioTheme.accentCoral.opacity(0.14))
    }

    private func minutesReadyBanner(message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(StudioTheme.accentEmerald)

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(StudioTheme.inkPrimary)
                .lineLimit(1)

            Spacer()

            Button(t("Xem biên bản", "View Minutes")) {
                viewModel.minutesReadyNotice = nil
                showMinutesSheet = true
            }
            .buttonStyle(.borderedProminent)
            .tint(StudioTheme.accentTeal)
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)

            Button {
                viewModel.minutesReadyNotice = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkSecondary)
            }
            .buttonStyle(.plain)
            .help(t("Đóng thông báo", "Dismiss"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(StudioTheme.accentEmerald.opacity(0.13))
    }

    // MARK: - Cardless Dual-Track Transcript Column

    private func transcriptColumn(
        title: String,
        tag: String,
        tagColor: Color,
        surface: Color,
        isPrimaryTrack: Bool,
        entries: [TranscriptEntry],
        autoScroll: Binding<Bool>,
        emptyIcon: String,
        emptyTitle: String,
        emptySubtitle: String
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isPrimaryTrack ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if isPrimaryTrack {
                    let activeDomain = TranslationDomain.resolve(id: settings.translationDomainID)

                    Menu {
                        ForEach(TargetLanguage.allCases) { targetLang in
                            Button {
                                settings.targetLanguageCode = targetLang.rawValue
                            } label: {
                                if settings.targetLanguageCode.caseInsensitiveCompare(targetLang.rawValue) == .orderedSame {
                                    Label(targetLang.displayName(in: lang), systemImage: "checkmark")
                                } else {
                                    Text(targetLang.displayName(in: lang))
                                }
                            }
                        }
                    } label: {
                        Text("\(tag) ▾")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(tagColor)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(hex: 0x113334, alpha: 0.95))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(tagColor.opacity(0.45), lineWidth: 1)
                    )
                    .shadow(color: buttonShadow, radius: 2, y: 1)
                    .fixedSize()
                    .help(t("Chọn ngôn ngữ dịch đích (mặc định: Tiếng Việt)", "Select target translation language (default: Vietnamese)"))

                    Button {
                        showDomainPopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "briefcase")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("\(activeDomain.localizedShortLabel(in: lang)) ▾")
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(
                            !settings.enableLiveTranslation
                                ? StudioTheme.inkMuted
                                : (activeDomain.isDefault ? StudioTheme.inkPrimary : StudioTheme.accentTealBright)
                        )
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(activeDomain.isDefault ? StudioTheme.controlFillSolid : Color(hex: 0x113334, alpha: 0.95))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(activeDomain.isDefault ? StudioTheme.elevatedBorder : StudioTheme.accentTealBright.opacity(0.45), lineWidth: 1)
                        )
                        .shadow(color: buttonShadow, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(!settings.enableLiveTranslation)
                    .help(f(
                        "Chuyên ngành dịch: {0} (nhấn để tìm & đổi chuyên ngành)",
                        "Translation domain: {0} (click to search & switch)",
                        activeDomain.localizedDisplayName(in: lang)
                    ))
                    .popover(isPresented: $showDomainPopover, arrowEdge: .bottom) {
                        DomainPickerPopover(selectedDomainID: $settings.translationDomainID, appLanguage: lang) {
                            showDomainPopover = false
                        }
                    }

                    let hasGlossary = !settings.glossaryContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        quickContextDraft = settings.glossaryContext
                        showQuickContextPopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "text.book.closed")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(t("Ngữ cảnh", "Context"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                            if hasGlossary {
                                Circle()
                                    .fill(StudioTheme.accentEmerald)
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .foregroundStyle(hasGlossary ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(hasGlossary ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(hasGlossary ? StudioTheme.accentTealBright.opacity(0.45) : StudioTheme.elevatedBorder, lineWidth: 1)
                        )
                        .shadow(color: buttonShadow, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help(t(
                        "Nhập nhanh từ khóa, tên người, hệ thống để dịch live chuẩn ngay từ lượt đầu",
                        "Quickly add names, projects, or terms for accurate first-pass live translation"
                    ))
                    .popover(isPresented: $showQuickContextPopover, arrowEdge: .bottom) {
                        quickContextPopoverContent
                    }

                    Button {
                        settings.enableLiveTranslation.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(settings.enableLiveTranslation ? StudioTheme.accentEmerald : StudioTheme.inkMuted.opacity(0.6))
                                .frame(width: 6, height: 6)
                            Text(settings.enableLiveTranslation ? t("Bật", "On") : t("Tắt", "Off"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(settings.enableLiveTranslation ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(settings.enableLiveTranslation ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                        )
                        .shadow(color: buttonShadow, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help(t(
                        "Bật/tắt dịch trực tiếp. Khi tắt, chỉ ghi Transcript gốc và Summary từ Transcript gốc.",
                        "Toggle live translation. When off, only original transcript and original-based summaries run."
                    ))
                } else {
                    Text(tag)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(tagColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(hex: 0x222834, alpha: 0.95))
                        )
                        .fixedSize()
                }

                Spacer()

                Button {
                    autoScroll.wrappedValue.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.to.line.compact")
                            .font(.system(size: 11, weight: .medium))
                        Text(t("Tự cuộn", "Auto-scroll"))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(autoScroll.wrappedValue ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(autoScroll.wrappedValue ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(isTransparent ? StudioTheme.elevatedBorder : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help(t("Tự động cuộn xuống câu mới nhất", "Automatically scroll to latest line"))
            }
            .padding(.horizontal, 14)
            .frame(height: panelHeaderHeight)
            .background(headerSurface)

            Rectangle().fill(borderStroke).frame(height: 1)

            if isPrimaryTrack && !settings.enableLiveTranslation && !entries.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioTheme.accentAmber)
                    Text(t(
                        "Dịch trực tiếp đang tắt — các câu mới chỉ ghi ở Transcript gốc & dùng cho Summary.",
                        "Live translation is off — new speech is only recorded on the left & summarized directly."
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(StudioTheme.accentAmber.opacity(0.10))

                Rectangle().fill(borderStroke).frame(height: 1)
            }

            if entries.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: (isPrimaryTrack && !settings.enableLiveTranslation) ? "pause.circle" : emptyIcon)
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(StudioTheme.inkMuted.opacity(0.7))

                    Text((isPrimaryTrack && !settings.enableLiveTranslation) ? t("Dịch trực tiếp đang tắt", "Live translation is off") : emptyTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(StudioTheme.inkSecondary)

                    Text((isPrimaryTrack && !settings.enableLiveTranslation) ? t("App đang chỉ ghi Transcript gốc và tóm tắt (Summary) trực tiếp từ Transcript gốc.", "Recording original transcript only and summarizing directly from original speech.") : emptySubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)

                    if isPrimaryTrack && !settings.enableLiveTranslation {
                        Button(t("Bật dịch trực tiếp", "Enable Live Translation")) {
                            settings.enableLiveTranslation = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioTheme.accentTeal)
                        .controlSize(.small)
                        .padding(.top, 4)
                    } else if isPrimaryTrack && settings.trimmedAPIKey.isEmpty {
                        Button(t("Nhập Gemini API Key", "Enter Gemini API Key")) {
                            showSettings = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioTheme.accentTeal)
                        .controlSize(.small)
                        .padding(.top, 4)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else {
                TranscriptColumnScrollList(
                    entries: entries,
                    isPrimaryTrack: isPrimaryTrack,
                    enableContextRefiner: settings.enableContextRefiner,
                    enableSmoothStreaming: settings.enableSmoothStreaming,
                    refiningEntryIDs: isPrimaryTrack ? viewModel.refiningVIEntryIDs : [],
                    isTransparent: isTransparent,
                    textShadow: textShadow,
                    lang: lang,
                    autoScroll: autoScroll,
                    onRefineEntry: isPrimaryTrack ? { entryID in
                        viewModel.refineTranslationEntry(viEntryID: entryID)
                    } : nil
                )
            }
        }
        .background(surface.opacity(bgAlpha))
    }

    private var quickContextPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(t("Ngữ cảnh & Từ khóa cuộc họp", "Meeting Context & Keywords"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkPrimary)
                Text(t(
                    "Nhập tên người, dự án, thuật ngữ để dịch live chuẩn ngay từ lượt đầu.",
                    "Add names, projects, or terms so live translation gets them right on the first pass."
                ))
                .font(.system(size: 11))
                .foregroundStyle(StudioTheme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $quickContextDraft)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 84, maxHeight: 130)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.canvasRecessed)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )

                if quickContextDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(t(
                        "VD: Họp EUDR với Fabien, Isabelle; hệ thống Upchain, pre-prod 2, test tenant",
                        "e.g. EUDR meeting with Fabien, Isabelle; Upchain, pre-prod 2, test tenant"
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
                }
            }

            HStack {
                Button(t("Xóa", "Clear")) {
                    quickContextDraft = ""
                    viewModel.applyGlossaryContext("")
                    showQuickContextPopover = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(
                    quickContextDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && settings.glossaryContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )

                Spacer()

                Button(t("Áp dụng ngay", "Apply now")) {
                    viewModel.applyGlossaryContext(quickContextDraft)
                    showQuickContextPopover = false
                }
                .buttonStyle(.borderedProminent)
                .tint(StudioTheme.accentTeal)
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(StudioTheme.toolbarSurface)
    }

    // MARK: - Bottom Context Summary Drawer

    private var summaryPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.accentTealBright)

                Text(t("Ghi chú ý chính", "Key Notes"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(TargetLanguage.shortBadge(for: settings.targetLanguageCode))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioTheme.accentTealBright)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(hex: 0x113334, alpha: 0.95))
                    )
                    .fixedSize()

                if viewModel.isUpdatingSummary {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.75)
                }

                if let updatedAt = viewModel.lastSummaryUpdatedAt {
                    Text(Self.timestampFormatter.string(from: updatedAt))
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .shadow(color: textShadow, radius: 1.5, y: 1)
                        .lineLimit(1)
                        .fixedSize()
                }

                Spacer(minLength: 6)

                Button {
                    settings.filterOffTopicChatter.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(settings.filterOffTopicChatter ? StudioTheme.accentEmerald : StudioTheme.inkMuted.opacity(0.6))
                            .frame(width: 6, height: 6)
                        Text(t("Lọc ngoài lề", "Filter off-topic"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(settings.filterOffTopicChatter ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(settings.filterOffTopicChatter ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(
                                settings.filterOffTopicChatter ? StudioTheme.accentTealBright.opacity(0.45) : StudioTheme.elevatedBorder,
                                lineWidth: 1
                            )
                    )
                    .shadow(color: buttonShadow, radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help(t(
                    "Bật/tắt lọc chuyện cá nhân & ngoài lề cho Tóm tắt và Biên bản (tắt mặc định)",
                    "Toggle off-topic & small-talk filter for summaries and meeting minutes (off by default)"
                ))

                Button {
                    autoScrollSummary.toggle()
                } label: {
                    Image(systemName: "arrow.down.to.line.compact")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(autoScrollSummary ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                        .frame(width: 26, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(autoScrollSummary ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(isTransparent ? StudioTheme.elevatedBorder : Color.clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(t("Tự động cuộn xuống ghi chú mới nhất", "Automatically scroll to latest note"))

                Button {
                    viewModel.triggerSummaryNow(manual: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .medium))
                        Text(t("Tóm tắt ngay", "Summarize"))
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(
                        (viewModel.isUpdatingSummary || (viewModel.enEntries.isEmpty && viewModel.viEntries.isEmpty))
                            ? StudioTheme.inkMuted.opacity(0.65)
                            : StudioTheme.inkPrimary
                    )
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                    .shadow(color: buttonShadow, radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(viewModel.isUpdatingSummary || (viewModel.enEntries.isEmpty && viewModel.viEntries.isEmpty))
                .help(t("Note nhanh các ý chính từ đoạn vừa nói tới hiện tại", "Summarize recent key points right now"))

                Button {
                    showMinutesSheet = true
                } label: {
                    let hasHighlight = (!viewModel.isRunning && viewModel.canGenerateMinutes) || !viewModel.meetingMinutesMarkdown.isEmpty
                    HStack(spacing: 5) {
                        if viewModel.isGeneratingMinutes {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.65)
                        } else {
                            Image(systemName: "doc.text")
                                .font(.system(size: 11, weight: .medium))
                        }
                        Text(viewModel.isGeneratingMinutes ? t("Đang tạo...", "Generating...") : t("Biên bản", "Minutes"))
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(
                        hasHighlight ? StudioTheme.accentTealBright : StudioTheme.inkPrimary
                    )
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(
                                hasHighlight
                                    ? Color(hex: 0x113334, alpha: 0.95)
                                    : StudioTheme.controlFillSolid
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(
                                hasHighlight
                                    ? StudioTheme.accentTealBright.opacity(0.45)
                                    : StudioTheme.elevatedBorder,
                                lineWidth: 1
                            )
                    )
                    .shadow(color: buttonShadow, radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .help(t(
                    "Tạo biên bản cuộc họp (MoM) từ phiên hiện tại hoặc chọn lại từ lịch sử đã lưu",
                    "Generate Meeting Minutes (MoM) from current session or saved history"
                ))
            }
            .padding(.horizontal, 12)
            .frame(height: panelHeaderHeight)
            .background(headerSurface)

            Rectangle().fill(borderStroke).frame(height: 1)

            if !viewModel.stageSummaries.isEmpty {
                stageSummaryStrip
                Rectangle().fill(borderStroke).frame(height: 1)
            }

            if viewModel.summaryNotes.isEmpty {
                ScrollView {
                    Text(f(
                        "Các ý chính theo từng khoảng ~{0} giây (±5–10s khi đang nói) sẽ được ghi nối tiếp tại đây...",
                        "Key bullet points every ~{0}s (±5–10s while speaking) will appear sequentially here...",
                        "\(Int(settings.summaryIntervalSeconds))"
                    ))
                        .font(.system(size: 13))
                        .foregroundStyle(StudioTheme.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            } else {
                SummaryNotesScrollList(
                    summaryNotes: viewModel.summaryNotes,
                    enableSmoothStreaming: settings.enableSmoothStreaming,
                    textShadow: textShadow,
                    lang: lang,
                    autoScroll: $autoScrollSummary,
                    onDeleteNote: { viewModel.deleteSummaryNote(id: $0) }
                )
            }
        }
        .background(StudioTheme.summarySurface.opacity(bgAlpha))
    }

    private var stageSummaryStrip: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    showStageSummaries.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: showStageSummaries ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(StudioTheme.accentTealBright)

                    Text(f("Tổng kết chặng ({0})", "Stage Roll-ups ({0})", "\(viewModel.stageSummaries.count)"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .shadow(color: textShadow, radius: 1.5, y: 1)
                        .lineLimit(1)

                    if let latestStage = viewModel.stageSummaries.last {
                        Text(latestStage.timeRangeLabel)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(StudioTheme.accentTealBright)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color(hex: 0x113334, alpha: 0.95))
                            )
                            .fixedSize()
                    }

                    if viewModel.isCompressingStage {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.65)
                    }

                    Spacer()

                    Text(showStageSummaries ? t("Thu gọn", "Collapse") : t("Xem bối cảnh cũ", "Show earlier context"))
                        .font(.system(size: 11))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .shadow(color: textShadow, radius: 1.5, y: 1)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(StudioTheme.toolbarSurface.opacity(min(1.0, bgAlpha + 0.08)))
            }
            .buttonStyle(.plain)

            if showStageSummaries {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(viewModel.stageSummaries) { stage in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(f("Chặng {0} · {1}", "Stage {0} · {1}", "\(stage.stageIndex)", stage.timeRangeLabel))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(StudioTheme.accentTealBright)
                                    .shadow(color: textShadow, radius: 1.5, y: 1)

                                ForEach(Array(stage.bullets.enumerated()), id: \.offset) { _, bullet in
                                    HStack(alignment: .top, spacing: 6) {
                                        Text("•")
                                            .font(.system(size: 11.5, weight: .bold))
                                            .foregroundStyle(StudioTheme.accentTealBright)
                                        Text(bullet)
                                            .font(.system(size: 12))
                                            .foregroundStyle(StudioTheme.inkPrimary)
                                            .shadow(color: textShadow, radius: 1.5, y: 1)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(StudioTheme.controlFillSolid.opacity(0.9))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .frame(maxHeight: 135)
                .background(StudioTheme.canvasRecessed.opacity(min(1.0, bgAlpha + 0.06)))
            }
        }
    }

    private var questionCoachPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    assistantTabButton(
                        tab: .questions,
                        icon: "bubble.left.and.text.bubble.right",
                        title: t("Câu hỏi", "Questions")
                    )
                    assistantTabButton(
                        tab: .teleprompter,
                        icon: "text.alignleft",
                        title: t("Thuyết trình", "Script")
                    )
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(StudioTheme.canvasBase.opacity(isTransparent ? 0.65 : 0.9))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(borderStroke, lineWidth: 1)
                )
                .fixedSize()

                if assistantTab == .questions {
                    Text(t("GỐC", "ORIG"))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(hex: 0x222834, alpha: 0.95))
                        )
                        .fixedSize()
                }

                Spacer(minLength: 4)

                if assistantTab == .questions {
                    if !viewModel.questionMessages.isEmpty {
                        Button {
                            viewModel.clearQuestionChat()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(StudioTheme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                        .help(t("Xóa lịch sử gợi ý câu hỏi", "Clear question chat history"))
                    }
                } else {
                    HStack(spacing: 4) {
                        Button {
                            importTeleprompterScriptFile()
                        } label: {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(StudioTheme.inkSecondary)
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(StudioTheme.controlFillSolid)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(t("Nhập kịch bản từ file (.md, .txt)", "Import script from file (.md, .txt)"))

                        Button {
                            viewModel.adjustTeleprompterFontSize(delta: -1.5)
                        } label: {
                            Text("A-")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(StudioTheme.inkSecondary)
                                .frame(width: 24, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(StudioTheme.controlFillSolid)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(t("Giảm cỡ chữ", "Decrease font size"))

                        Button {
                            viewModel.adjustTeleprompterFontSize(delta: 1.5)
                        } label: {
                            Text("A+")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(StudioTheme.inkSecondary)
                                .frame(width: 24, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(StudioTheme.controlFillSolid)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(t("Tăng cỡ chữ", "Increase font size"))

                        Button {
                            if !isEditingTeleprompter && viewModel.teleprompterIsPlaying {
                                viewModel.stopTeleprompter()
                            }
                            isEditingTeleprompter.toggle()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: isEditingTeleprompter ? "book" : "pencil")
                                    .font(.system(size: 10, weight: .semibold))
                                Text(isEditingTeleprompter ? t("Đọc", "Read") : t("Sửa", "Edit"))
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(isEditingTeleprompter ? .white : StudioTheme.inkSecondary)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(isEditingTeleprompter ? StudioTheme.accentTeal : StudioTheme.controlFillSolid)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: panelHeaderHeight)
            .background(headerSurface)

            Rectangle().fill(borderStroke).frame(height: 1)

            if assistantTab == .teleprompter {
                TeleprompterTabView(
                    viewModel: viewModel,
                    settings: settings,
                    isEditing: $isEditingTeleprompter,
                    onImportFile: importTeleprompterScriptFile
                )
            } else {
                questionCoachBody
            }
        }
        .background(StudioTheme.canvasRecessed.opacity(bgAlpha))
    }

    private func assistantTabButton(
        tab: AssistantPaneTab,
        icon: String,
        title: String
    ) -> some View {
        let isSelected = assistantTab == tab
        return Button {
            assistantTab = tab
            if tab == .teleprompter && settings.teleprompterScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                isEditingTeleprompter = true
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isSelected ? StudioTheme.accentTealBright : StudioTheme.inkMuted)
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(isSelected ? StudioTheme.controlFillActive : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private func importTeleprompterScriptFile() {
        if TeleprompterFileImporter.presentOpenPanel(for: viewModel) {
            isEditingTeleprompter = false
        }
    }

    @ViewBuilder
    private var questionCoachBody: some View {
            if viewModel.questionMessages.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "text.bubble")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(StudioTheme.inkMuted.opacity(0.65))
                    Text(t(
                        "Gõ ý muốn hỏi (VD: \"thắc mắc về site và business partner\") để AI tạo câu hỏi văn nói bằng ngôn ngữ cuộc họp.",
                        "Type what you want to ask (e.g., \"clarify site vs business partner\") and AI will draft natural spoken questions in the meeting's language."
                    ))
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkMuted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2.5)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(viewModel.questionMessages) { msg in
                                questionBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: viewModel.questionMessages.count) {
                        guard let lastID = viewModel.questionMessages.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                    .onChange(of: viewModel.questionMessages.last?.text) {
                        guard let lastID = viewModel.questionMessages.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            Rectangle().fill(borderStroke).frame(height: 1)

            HStack(spacing: 6) {
                TextField(t("Nhập ý muốn hỏi...", "Type question idea..."), text: $questionDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                    .onSubmit {
                        submitQuestion()
                    }
                    .disabled(viewModel.isGeneratingQuestion)

                Button {
                    submitQuestion()
                } label: {
                    Group {
                        if viewModel.isGeneratingQuestion {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.7)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(canSubmitQuestion ? StudioTheme.accentTeal : StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                    .shadow(color: buttonShadow, radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .disabled(!canSubmitQuestion)
                .help(t("Tạo câu hỏi văn nói dựa trên Summary", "Draft spoken question from meeting summary"))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(barSurface)
    }

    private func questionBubble(_ msg: QuestionChatMessage) -> some View {
        Group {
            if msg.role == .user {
                HStack {
                    Spacer(minLength: 24)
                    Text(msg.text)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(StudioTheme.controlFillSolid)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                        )
                        .shadow(color: buttonShadow, radius: 2, y: 1)
                        .textSelection(.enabled)
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    if msg.text.isEmpty {
                        Text(t("Đang tạo câu hỏi theo ngữ cảnh...", "Drafting question from context..."))
                            .font(.system(size: 12.5))
                            .foregroundStyle(StudioTheme.inkMuted)
                            .lineSpacing(3.5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        SmoothStreamingTextView(
                            entryID: msg.id,
                            text: msg.text,
                            isFinal: !msg.isStreaming,
                            enabled: settings.enableSmoothStreaming,
                            font: .system(size: 12.5),
                            lineSpacing: 3.5,
                            foregroundColor: StudioTheme.inkPrimary
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !msg.text.isEmpty && !msg.isStreaming {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(msg.text, forType: .string)
                            copiedMessageID = msg.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                if copiedMessageID == msg.id {
                                    copiedMessageID = nil
                                }
                            }
                        } label: {
                            Image(systemName: copiedMessageID == msg.id ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(copiedMessageID == msg.id ? StudioTheme.accentEmerald : StudioTheme.inkSecondary)
                                .frame(width: 22, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(StudioTheme.controlFillSolid)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(t("Copy câu hỏi", "Copy question"))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: 0x0F1115, alpha: 0.94))
                )
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(msg.isStreaming ? StudioTheme.accentEmerald : StudioTheme.accentTealBright)
                        .frame(width: 2.5)
                        .padding(.vertical, 4)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
                .shadow(color: buttonShadow, radius: 3, y: 1)
            }
        }
    }

    private var canSubmitQuestion: Bool {
        !viewModel.isGeneratingQuestion && !questionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitQuestion() {
        let draft = questionDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty, !viewModel.isGeneratingQuestion else { return }
        questionDraft = ""
        viewModel.sendQuestionIdea(draft)
    }

    // MARK: - Slim Bottom Status Footer

    private var statusFooter: some View {
        HStack(spacing: 14) {
            statusDotLabel(
                name: settings.enableLiveTranslation ? "Translate" : "Transcript",
                state: viewModel.translateState,
                quotaHint: settings.enableLiveTranslation
                    ? "gemini-4-live-translate · Free Tier 20K TPM / Unlimited RPD"
                    : t("Đang tắt dịch trực tiếp · Chỉ ghi Transcript gốc (20K TPM)", "Live translation off · Original transcript only (20K TPM)")
            )

            statusDotLabel(
                name: "Summary",
                state: viewModel.summaryState,
                quotaHint: t("gemini-4-live (Note) · Free Tier 65K TPM / Unlimited RPD", "gemini-4-live (Notes) · Free Tier 65K TPM / Unlimited RPD")
            )

            if settings.enableLiveTranslation && settings.enableContextRefiner {
                statusDotLabel(
                    name: "Refiner",
                    state: viewModel.refinerState,
                    quotaHint: t("gemini-4-live (Chuẩn hóa dịch) · Free Tier 65K TPM / Unlimited RPD", "gemini-4-live (Translation Refiner) · Free Tier 65K TPM / Unlimited RPD")
                )
            }

            Spacer()

            Button {
                settings.enableSmoothStreaming.toggle()
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(settings.enableSmoothStreaming ? StudioTheme.accentEmerald : StudioTheme.inkMuted.opacity(0.6))
                        .frame(width: 5.5, height: 5.5)
                    Text(settings.enableSmoothStreaming
                        ? t("Hiển thị: Mượt", "Display: Smooth")
                        : t("Hiển thị: Batch", "Display: Batch"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(settings.enableSmoothStreaming ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(settings.enableSmoothStreaming ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .stroke(
                            settings.enableSmoothStreaming ? StudioTheme.accentTealBright.opacity(0.45) : StudioTheme.elevatedBorder,
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(t(
                "Bật: hiển thị chữ mượt từng cụm từ · Tắt: hiển thị theo từng batch như cũ",
                "On: smooth adaptive text reveal · Off: classic batch display"
            ))

            if settings.trimmedAPIKey.isEmpty {
                Button(t("Thiếu API Key — Nhấn để cài đặt", "Missing API Key — Click to Configure")) {
                    showSettings = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(StudioTheme.accentAmber)
            } else {
                HStack(spacing: 10) {
                    if settings.enableAutoSave, let savedAt = viewModel.lastAutoSavedAt {
                        Button {
                            if let url = viewModel.currentAutoSaveFileURL {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            } else {
                                let dirURL = URL(fileURLWithPath: (settings.autoSaveDirectoryPath as NSString).expandingTildeInPath, isDirectory: true)
                                NSWorkspace.shared.open(dirURL)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(StudioTheme.accentEmerald)
                                Text(f("Đã lưu {0}", "Saved {0}", Self.timestampFormatter.string(from: savedAt)))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(StudioTheme.inkSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .help(viewModel.currentAutoSaveFileURL?.path ?? settings.autoSaveDirectoryPath)
                    }

                    Text(
                        (settings.enableAutoSave && viewModel.lastAutoSavedAt != nil)
                            ? "·  ⌘⇧M Mini PiP"
                            : "Silence Gate: \(settings.enableSilenceGate ? t("Bật", "On") : t("Tắt", "Off"))  ·  ⌘⇧M Mini PiP"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Silence Gate: \(settings.enableSilenceGate ? t("Bật", "On") : t("Tắt", "Off"))")
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(barSurface)
    }

    private func statusDotLabel(name: String, state: ConnectionState, quotaHint: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(colorForState(state))
                .frame(width: 6.5, height: 6.5)
            Text("\(name): \(state.label(in: lang))")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(StudioTheme.inkSecondary)
                .lineLimit(1)
        }
        .help(quotaHint)
    }

    private func colorForState(_ state: ConnectionState) -> Color {
        switch state {
        case .connected: return StudioTheme.accentEmerald
        case .connecting, .reconnecting: return StudioTheme.accentAmber
        case .disconnected: return StudioTheme.inkMuted.opacity(0.65)
        case .error: return StudioTheme.accentCoral
        }
    }

    private func formatElapsed(_ seconds: Int) -> String {
        SummaryNote.formatSeconds(seconds)
    }

    private func saveMarkdownFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "meeting-transcript-\(Int(Date().timeIntervalSince1970)).md"
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            let markdown = viewModel.exportMarkdown()
            try? markdown.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

struct MarkdownTextView: View {
    let markdown: String

    var body: some View {
        if let attributed = try? AttributedString(
            markdown: markdown,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(.system(size: 13.5))
                .foregroundStyle(StudioTheme.inkPrimary)
                .textSelection(.enabled)
                .lineSpacing(5)
        } else {
            Text(markdown)
                .font(.system(size: 13.5))
                .foregroundStyle(StudioTheme.inkPrimary)
                .textSelection(.enabled)
                .lineSpacing(5)
        }
    }
}

private struct PaneResizeDivider: View {
    enum Axis {
        case horizontal
        case vertical
    }

    let axis: Axis
    let onDragChanged: (CGFloat) -> Void
    let onDragEnded: () -> Void
    let onDoubleClick: () -> Void

    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        Rectangle()
            .fill((isHovered || isDragging) ? StudioTheme.accentTealBright.opacity(0.75) : StudioTheme.paneDivider)
            .frame(
                width: axis == .vertical ? 1 : nil,
                height: axis == .horizontal ? 1 : nil
            )
            .overlay {
                Color.clear
                    .frame(
                        width: axis == .vertical ? 7 : nil,
                        height: axis == .horizontal ? 7 : nil
                    )
                    .frame(
                        maxWidth: axis == .horizontal ? .infinity : nil,
                        maxHeight: axis == .vertical ? .infinity : nil
                    )
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if hovering && !isHovered {
                            (axis == .vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
                        } else if !hovering && isHovered {
                            NSCursor.pop()
                        }
                        isHovered = hovering
                    }
                    .onTapGesture(count: 2) {
                        onDoubleClick()
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                isDragging = true
                                onDragChanged(axis == .vertical ? value.translation.width : value.translation.height)
                            }
                            .onEnded { _ in
                                isDragging = false
                                onDragEnded()
                            }
                    )
            }
            .onDisappear {
                if isHovered {
                    NSCursor.pop()
                    isHovered = false
                }
            }
            .zIndex(5)
    }
}

private struct TranscriptColumnScrollList: View {
    let entries: [TranscriptEntry]
    let isPrimaryTrack: Bool
    let enableContextRefiner: Bool
    let enableSmoothStreaming: Bool
    let refiningEntryIDs: Set<UUID>
    let isTransparent: Bool
    let textShadow: Color
    let lang: AppLanguage
    @Binding var autoScroll: Bool
    var onRefineEntry: ((UUID) -> Void)?

    @State private var lastScrollAt: CFAbsoluteTime = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(entries) { entry in
                        let rowScrollTrigger: (() -> Void)? = (!entry.isFinal && autoScroll)
                            ? { scrollToBottomThrottled(proxy: proxy, targetID: entry.id) }
                            : nil
                        let refiningThisRow = isPrimaryTrack && refiningEntryIDs.contains(entry.id)
                        TranscriptRowView(
                            entry: entry,
                            isPrimaryTrack: isPrimaryTrack,
                            enableContextRefiner: enableContextRefiner,
                            enableSmoothStreaming: enableSmoothStreaming,
                            isRefining: refiningThisRow,
                            isTransparent: isTransparent,
                            textShadow: textShadow,
                            lang: lang,
                            onRevealProgress: rowScrollTrigger,
                            onRefine: onRefineEntry.map { handler in { handler(entry.id) } }
                        )
                        .equatable()
                        .id(entry.id)
                    }
                }
            }
            .onChange(of: entries.count) {
                guard autoScroll, let lastID = entries.last?.id else { return }
                scrollToBottomThrottled(proxy: proxy, targetID: lastID)
            }
            .onChange(of: entries.last?.text) {
                guard autoScroll, let lastID = entries.last?.id else { return }
                scrollToBottomThrottled(proxy: proxy, targetID: lastID)
            }
        }
    }

    private func scrollToBottomThrottled(proxy: ScrollViewProxy, targetID: UUID) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastScrollAt >= 0.09 else { return }
        lastScrollAt = now
        withAnimation(.easeOut(duration: 0.14)) {
            proxy.scrollTo(targetID, anchor: .bottom)
        }
    }
}

private struct TranscriptRowView: View, Equatable {
    let entry: TranscriptEntry
    let isPrimaryTrack: Bool
    let enableContextRefiner: Bool
    let enableSmoothStreaming: Bool
    let isRefining: Bool
    let isTransparent: Bool
    let textShadow: Color
    let lang: AppLanguage
    var onRevealProgress: (() -> Void)?
    var onRefine: (() -> Void)?

    @State private var isHovered = false

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func == (lhs: TranscriptRowView, rhs: TranscriptRowView) -> Bool {
        lhs.entry == rhs.entry
            && lhs.isPrimaryTrack == rhs.isPrimaryTrack
            && lhs.enableContextRefiner == rhs.enableContextRefiner
            && lhs.enableSmoothStreaming == rhs.enableSmoothStreaming
            && lhs.isRefining == rhs.isRefining
            && lhs.isTransparent == rhs.isTransparent
            && lhs.lang == rhs.lang
    }

    var body: some View {
        let isLiveStreaming = !entry.isFinal
        let showRefinedBadge = isPrimaryTrack && entry.isFinal && entry.isRefined
        let showDraftBadge = isPrimaryTrack && entry.isFinal && !entry.isRefined && enableContextRefiner
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.timestampFormatter.string(from: entry.timestamp))
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isLiveStreaming ? StudioTheme.accentEmerald : StudioTheme.inkMuted)

                    if showRefinedBadge {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(StudioTheme.accentTealBright.opacity(0.85))
                            .help(lang.text("Đã chuẩn hóa theo ngữ cảnh cuộc họp", "Refined with meeting context"))
                    } else if showDraftBadge {
                        Text(lang.text("Nháp", "Draft"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(StudioTheme.inkMuted.opacity(0.8))
                            .help(lang.text("Bản dịch nháp tức thời — đang chuẩn hóa...", "Instant draft translation — refining..."))
                    }
                }
                .frame(width: 56, alignment: .leading)
                .padding(.top, 2)

                SmoothStreamingTextView(
                    entryID: entry.id,
                    text: entry.text,
                    isFinal: entry.isFinal,
                    isRefined: entry.isRefined,
                    enabled: enableSmoothStreaming,
                    font: .system(size: isPrimaryTrack ? 14.5 : 13.5, weight: .regular),
                    lineSpacing: isPrimaryTrack ? 4 : 3,
                    foregroundColor: isPrimaryTrack
                        ? (entry.isRefined ? StudioTheme.inkPrimary : StudioTheme.inkPrimary.opacity(0.92))
                        : (isLiveStreaming ? StudioTheme.inkPrimary : StudioTheme.inkSecondary),
                    shadowColor: textShadow,
                    shadowRadius: 1.5,
                    onRevealProgress: onRevealProgress
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if isPrimaryTrack && entry.isFinal, let onRefine {
                    Button {
                        onRefine()
                    } label: {
                        Group {
                            if isRefining {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(isHovered ? StudioTheme.accentTealBright : StudioTheme.inkMuted.opacity(0.8))
                            }
                        }
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(StudioTheme.controlFillSolid.opacity(isHovered || isRefining ? 0.95 : 0.55))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .stroke(
                                    (isHovered || isRefining) ? StudioTheme.accentTealBright.opacity(0.45) : StudioTheme.hairline,
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isRefining)
                    .opacity((isHovered || isRefining) ? 1.0 : 0.42)
                    .help(lang.text("Dịch chuẩn lại câu này theo ngữ cảnh cuộc họp", "Re-translate this line with full meeting context"))
                    .accessibilityLabel(lang.text("Dịch chuẩn lại câu này theo ngữ cảnh cuộc họp", "Re-translate this line with full meeting context"))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isLiveStreaming ? StudioTheme.accentEmerald.opacity(0.07) : Color.clear)
            .onHover { isHovered = $0 }
            .overlay(alignment: .leading) {
                if isLiveStreaming {
                    Rectangle()
                        .fill(StudioTheme.accentEmerald)
                        .frame(width: 2.5)
                }
            }

            Rectangle()
                .fill(StudioTheme.rowDivider)
                .frame(height: 1)
        }
    }
}

private struct SummaryNotesScrollList: View {
    let summaryNotes: [SummaryNote]
    let enableSmoothStreaming: Bool
    let textShadow: Color
    let lang: AppLanguage
    @Binding var autoScroll: Bool
    var onDeleteNote: (UUID) -> Void

    @State private var lastScrollAt: CFAbsoluteTime = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(summaryNotes) { note in
                        let scrollTrigger: (() -> Void)? = (!note.isFinal && autoScroll)
                            ? { scrollToBottomThrottled(proxy: proxy, targetID: note.id) }
                            : nil
                        SummaryNoteRowView(
                            note: note,
                            enableSmoothStreaming: enableSmoothStreaming,
                            textShadow: textShadow,
                            lang: lang,
                            onRevealProgress: scrollTrigger,
                            onDelete: { onDeleteNote(note.id) }
                        )
                        .equatable()
                        .id(note.id)
                    }
                }
            }
            .onChange(of: summaryNotes.count) {
                guard autoScroll, let lastID = summaryNotes.last?.id else { return }
                scrollToBottomThrottled(proxy: proxy, targetID: lastID)
            }
            .onChange(of: summaryNotes.last?.rawText) {
                guard autoScroll, let lastID = summaryNotes.last?.id else { return }
                scrollToBottomThrottled(proxy: proxy, targetID: lastID)
            }
        }
    }

    private func scrollToBottomThrottled(proxy: ScrollViewProxy, targetID: UUID) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastScrollAt >= 0.09 else { return }
        lastScrollAt = now
        withAnimation(.easeOut(duration: 0.14)) {
            proxy.scrollTo(targetID, anchor: .bottom)
        }
    }
}

private struct SummaryNoteRowView: View, Equatable {
    let note: SummaryNote
    let enableSmoothStreaming: Bool
    let textShadow: Color
    let lang: AppLanguage
    var onRevealProgress: (() -> Void)?
    var onDelete: () -> Void

    @State private var isHovered = false

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func == (lhs: SummaryNoteRowView, rhs: SummaryNoteRowView) -> Bool {
        lhs.note == rhs.note
            && lhs.enableSmoothStreaming == rhs.enableSmoothStreaming
            && lhs.lang == rhs.lang
    }

    var body: some View {
        let isStreaming = !note.isFinal
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.timeRangeLabel)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isStreaming ? StudioTheme.accentEmerald : StudioTheme.accentTealBright)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(hex: 0x113334, alpha: 0.95))
                        )
                        .fixedSize()

                    Text(Self.timestampFormatter.string(from: note.createdAt))
                        .font(.system(size: 10.5, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .shadow(color: textShadow, radius: 1.5, y: 1)
                        .padding(.leading, 2)
                }
                .frame(width: 106, alignment: .leading)

                VStack(alignment: .leading, spacing: 5) {
                    if note.bullets.isEmpty {
                        if !note.rawText.isEmpty && isStreaming {
                            SmoothStreamingTextView(
                                entryID: note.id,
                                text: note.rawText,
                                isFinal: false,
                                enabled: enableSmoothStreaming,
                                font: .system(size: 13),
                                lineSpacing: 3.5,
                                foregroundColor: StudioTheme.inkSecondary,
                                shadowColor: textShadow,
                                shadowRadius: 1.5,
                                onRevealProgress: onRevealProgress
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(note.rawText.isEmpty ? lang.text("Đang trích xuất ý chính...", "Extracting key points...") : note.rawText)
                                .font(.system(size: 13))
                                .foregroundStyle(StudioTheme.inkSecondary)
                                .shadow(color: textShadow, radius: 1.5, y: 1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        ForEach(Array(note.bullets.enumerated()), id: \.offset) { idx, bullet in
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(isStreaming ? StudioTheme.accentEmerald : StudioTheme.accentTealBright)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 6)

                                SmoothStreamingTextView(
                                    entryKey: "\(note.id.uuidString)-b\(idx)",
                                    text: bullet,
                                    isFinal: note.isFinal,
                                    enabled: enableSmoothStreaming,
                                    font: .system(size: 13.5, weight: .regular),
                                    lineSpacing: 3.5,
                                    foregroundColor: StudioTheme.inkPrimary,
                                    shadowColor: textShadow,
                                    shadowRadius: 1.5,
                                    onRevealProgress: onRevealProgress
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }

                if note.isFinal {
                    Button {
                        onDelete()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isHovered ? StudioTheme.accentCoral : StudioTheme.inkMuted.opacity(0.75))
                            .frame(width: 22, height: 22)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(StudioTheme.controlFillSolid.opacity(isHovered ? 0.95 : 0.65))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(isHovered ? StudioTheme.accentCoral.opacity(0.5) : StudioTheme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .opacity(isHovered ? 1.0 : 0.45)
                    .help(lang.text("Xóa ghi chú này (không lưu và không đưa vào biên bản)", "Delete this note (exclude from auto-save & meeting minutes)"))
                    .accessibilityLabel(lang.text("Xóa ghi chú này (không lưu và không đưa vào biên bản)", "Delete this note (exclude from auto-save & meeting minutes)"))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(isStreaming ? StudioTheme.accentEmerald.opacity(0.06) : Color.clear)
            .onHover { isHovered = $0 }
            .overlay(alignment: .leading) {
                if isStreaming {
                    Rectangle()
                        .fill(StudioTheme.accentEmerald)
                        .frame(width: 2.5)
                }
            }

            Rectangle()
                .fill(StudioTheme.rowDivider)
                .frame(height: 1)
        }
    }
}
