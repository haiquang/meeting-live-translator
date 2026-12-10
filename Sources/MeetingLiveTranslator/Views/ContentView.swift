import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MeetingCore

struct ContentView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Binding var isMiniMode: Bool

    @State private var showSettings = false
    @State private var showOpacityPopover = false
    @State private var showDomainPopover = false
    @State private var autoScrollEN = true
    @State private var autoScrollVI = true
    @State private var autoScrollSummary = true
    @State private var showStageSummaries = false
    @State private var questionDraft = ""
    @State private var copiedMessageID: UUID?

    private var bgAlpha: Double { settings.fullModeOpacity }
    private var isTransparent: Bool { bgAlpha < 0.99 }
    private var textShadow: Color { isTransparent ? Color.black.opacity(0.65) : .clear }
    private var borderStroke: Color { isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline }
    private var barSurface: Color { StudioTheme.toolbarSurface.opacity(min(1.0, bgAlpha + 0.14)) }
    private var headerSurface: Color { StudioTheme.toolbarSurface.opacity(min(1.0, bgAlpha + 0.12)) }
    private var buttonShadow: Color { isTransparent ? Color.black.opacity(0.35) : .clear }

    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            topControlBar
            Rectangle().fill(StudioTheme.hairline).frame(height: 1)

            if let errorBanner = viewModel.errorBanner {
                errorStrip(message: errorBanner)
                Rectangle().fill(StudioTheme.hairline).frame(height: 1)
            }

            VSplitView {
                HSplitView {
                    questionCoachPanel
                        .frame(minWidth: 270, idealWidth: 340)

                    summaryPanel
                        .frame(minWidth: 480)
                }
                .frame(minHeight: 195, idealHeight: 245)

                HSplitView {
                    transcriptColumn(
                        title: "Transcript gốc",
                        tag: "AUTO",
                        tagColor: StudioTheme.inkSecondary,
                        surface: StudioTheme.canvasRecessed,
                        isPrimaryTrack: false,
                        entries: viewModel.enEntries,
                        autoScroll: $autoScrollEN,
                        emptyIcon: "waveform",
                        emptyTitle: "Chưa có transcript gốc",
                        emptySubtitle: "Nhấn \"Bắt đầu\" khi Google Meet, Zoom hoặc trình duyệt đang phát âm thanh."
                    )
                    .frame(minWidth: 320)

                    transcriptColumn(
                        title: "Dịch trực tiếp",
                        tag: TargetLanguage.shortBadge(for: settings.targetLanguageCode),
                        tagColor: StudioTheme.accentTealBright,
                        surface: StudioTheme.canvasBase,
                        isPrimaryTrack: true,
                        entries: viewModel.viEntries,
                        autoScroll: $autoScrollVI,
                        emptyIcon: "character.bubble",
                        emptyTitle: "Bản dịch \(TargetLanguage.displayName(for: settings.targetLanguageCode)) trực tiếp",
                        emptySubtitle: "Các câu dịch sẽ hiển thị theo thời gian thực ngay tại đây, đồng bộ với cột bên trái."
                    )
                    .frame(minWidth: 340)
                }
                .frame(minHeight: 250)
            }

            Rectangle().fill(borderStroke).frame(height: 1)
            statusFooter
        }
        .background(Color.clear)
        .scrollContentBackground(.hidden)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) {
            SettingsView(settings: settings)
        }
    }

    // MARK: - Top Control Bar (Single Row, Zero Truncation)

    private var topControlBar: some View {
        HStack(spacing: 10) {
            Button(action: { viewModel.toggleStartStop() }) {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.isRunning ? "stop.fill" : "record.circle")
                        .font(.system(size: 12, weight: .semibold))
                    Text(viewModel.isRunning ? "Dừng" : "Bắt đầu")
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
            .help(viewModel.isRunning ? "Dừng phiên dịch hiện tại" : "Bắt đầu thu âm và dịch trực tiếp")

            HStack(spacing: 7) {
                Text(formatElapsed(viewModel.elapsedSeconds))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(viewModel.isRunning ? StudioTheme.inkPrimary : StudioTheme.inkMuted)
                    .frame(minWidth: 42, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)

                AcousticLevelBars(level: viewModel.audioLevel, isRunning: viewModel.isRunning)
            }
            .help("Thời lượng & mức âm thanh đầu vào")

            Rectangle()
                .fill(StudioTheme.hairline)
                .frame(width: 1, height: 18)

            HStack(spacing: 6) {
                Picker("Nguồn âm thanh", selection: $viewModel.selectedSource) {
                    ForEach(viewModel.availableSources) { source in
                        Text(source.displayName).tag(source)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 160, maxWidth: 260)
                .disabled(viewModel.isRunning)

                StudioIconButton(
                    systemName: "arrow.clockwise",
                    tooltip: "Làm mới danh sách ứng dụng đang mở",
                    isDisabled: viewModel.isRunning
                ) {
                    Task { await viewModel.refreshSources() }
                }
            }

            Spacer(minLength: 8)

            // Grouped icon toggles (Mic, Ghim, Ẩn Share) — compact & zero clipping
            HStack(spacing: 2) {
                StudioIconToggle(
                    isOn: $settings.captureMicrophone,
                    activeIcon: "mic.fill",
                    inactiveIcon: "mic.slash.fill",
                    tooltip: "Thu thêm giọng của bạn qua Microphone (tắt mặc định để giữ chất lượng tai nghe Bluetooth)",
                    isDisabled: viewModel.isRunning,
                    inPill: true
                )

                StudioIconToggle(
                    isOn: $settings.fullModeAlwaysOnTop,
                    activeIcon: "pin.fill",
                    inactiveIcon: "pin",
                    tooltip: "Ghim cửa sổ Full luôn nổi (tắt mặc định để Cmd+Tab bình thường)",
                    inPill: true
                )

                StudioIconToggle(
                    isOn: $settings.hideFromScreenShare,
                    activeIcon: "eye.slash.fill",
                    inactiveIcon: "eye",
                    tooltip: "Ẩn cửa sổ này khi chia sẻ màn hình Meet/Zoom (cũng ẩn khi chụp ảnh màn hình)",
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
            .help("Thu gọn thành thanh phụ đề nổi (⌘⇧M)")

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
                .help("Chỉnh độ trong suốt cửa sổ")
                .popover(isPresented: $showOpacityPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Độ trong suốt nền app")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(StudioTheme.inkPrimary)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Cửa sổ chính (Full Mode)")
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
                            Slider(value: $settings.miniOpacity, in: 0.55...1.0, step: 0.05)
                        }
                    }
                    .padding(14)
                    .frame(width: 250)
                }

                StudioIconButton(
                    systemName: "square.and.arrow.up",
                    tooltip: "Xuất biên bản cuộc họp ra file Markdown (.md)",
                    isDisabled: viewModel.enEntries.isEmpty && viewModel.viEntries.isEmpty && viewModel.summaryNotes.isEmpty
                ) {
                    saveMarkdownFile()
                }

                StudioIconButton(
                    systemName: "trash",
                    tooltip: "Xóa nội dung phiên hiện tại"
                ) {
                    viewModel.clearSession()
                }

                StudioIconButton(
                    systemName: "gearshape",
                    tooltip: "Cài đặt API Key, Glossary & Hiển thị"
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

            if message.localizedCaseInsensitiveContains("Screen") || message.localizedCaseInsensitiveContains("quyền") {
                Button("Mở Privacy Settings") {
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
            .help("Đóng thông báo")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(StudioTheme.accentCoral.opacity(0.14))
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
                        ForEach(TargetLanguage.allCases) { lang in
                            Button {
                                settings.targetLanguageCode = lang.rawValue
                            } label: {
                                if settings.targetLanguageCode.caseInsensitiveCompare(lang.rawValue) == .orderedSame {
                                    Label(lang.displayName, systemImage: "checkmark")
                                } else {
                                    Text(lang.displayName)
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
                    .help("Chọn ngôn ngữ dịch đích (mặc định: Tiếng Việt)")

                    Button {
                        showDomainPopover.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "briefcase")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("\(activeDomain.shortLabel) ▾")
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
                    .help("Chuyên ngành dịch: \(activeDomain.displayName) (nhấn để tìm & đổi chuyên ngành)")
                    .popover(isPresented: $showDomainPopover, arrowEdge: .bottom) {
                        DomainPickerPopover(selectedDomainID: $settings.translationDomainID) {
                            showDomainPopover = false
                        }
                    }

                    Button {
                        settings.enableLiveTranslation.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(settings.enableLiveTranslation ? StudioTheme.accentEmerald : StudioTheme.inkMuted.opacity(0.6))
                                .frame(width: 6, height: 6)
                            Text(settings.enableLiveTranslation ? "Bật" : "Tắt")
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
                    .help("Bật/tắt dịch trực tiếp. Khi tắt, chỉ ghi Transcript gốc và Summary từ Transcript gốc.")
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
                        Text("Tự cuộn")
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
                .help("Tự động cuộn xuống câu mới nhất")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(headerSurface)

            Rectangle().fill(borderStroke).frame(height: 1)

            if isPrimaryTrack && !settings.enableLiveTranslation && !entries.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(StudioTheme.accentAmber)
                    Text("Dịch trực tiếp đang tắt — các câu mới chỉ ghi ở Transcript gốc & dùng cho Summary.")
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

                    Text((isPrimaryTrack && !settings.enableLiveTranslation) ? "Dịch trực tiếp đang tắt" : emptyTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(StudioTheme.inkSecondary)

                    Text((isPrimaryTrack && !settings.enableLiveTranslation) ? "App đang chỉ ghi Transcript gốc và tóm tắt (Summary) trực tiếp từ Transcript gốc." : emptySubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(StudioTheme.inkMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)

                    if isPrimaryTrack && !settings.enableLiveTranslation {
                        Button("Bật dịch trực tiếp") {
                            settings.enableLiveTranslation = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(StudioTheme.accentTeal)
                        .controlSize(.small)
                        .padding(.top, 4)
                    } else if isPrimaryTrack && settings.trimmedAPIKey.isEmpty {
                        Button("Nhập Gemini API Key") {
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
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(entries) { entry in
                                transcriptRow(entry: entry, isPrimaryTrack: isPrimaryTrack)
                                    .id(entry.id)
                            }
                        }
                    }
                    .onChange(of: entries.last?.text) {
                        guard autoScroll.wrappedValue, let lastID = entries.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .background(surface.opacity(bgAlpha))
    }

    private func transcriptRow(entry: TranscriptEntry, isPrimaryTrack: Bool) -> some View {
        let isLiveStreaming = !entry.isFinal
        let showRefinedBadge = isPrimaryTrack && entry.isFinal && entry.isRefined
        let showDraftBadge = isPrimaryTrack && entry.isFinal && !entry.isRefined && settings.enableContextRefiner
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
                            .help("Đã chuẩn hóa theo ngữ cảnh cuộc họp")
                    } else if showDraftBadge {
                        Text("Nháp")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(StudioTheme.inkMuted.opacity(0.8))
                            .help("Bản dịch nháp tức thời — đang chuẩn hóa...")
                    }
                }
                .frame(width: 56, alignment: .leading)
                .padding(.top, 2)

                Text(entry.text)
                    .font(.system(size: isPrimaryTrack ? 14.5 : 13.5, weight: .regular))
                    .lineSpacing(isPrimaryTrack ? 4 : 3)
                    .foregroundStyle(
                        isPrimaryTrack
                            ? (entry.isRefined ? StudioTheme.inkPrimary : StudioTheme.inkPrimary.opacity(0.92))
                            : (isLiveStreaming ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                    )
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isLiveStreaming ? StudioTheme.accentEmerald.opacity(0.07) : Color.clear)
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

    // MARK: - Bottom Context Summary Drawer

    private var summaryPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.accentTealBright)

                Text("Ghi chú ý chính")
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
                .help("Tự động cuộn xuống ghi chú mới nhất")

                Button {
                    viewModel.triggerSummaryNow(manual: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .medium))
                        Text("Tóm tắt ngay")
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
                .help("Note nhanh các ý chính từ đoạn vừa nói tới hiện tại")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(headerSurface)

            Rectangle().fill(borderStroke).frame(height: 1)

            if !viewModel.stageSummaries.isEmpty {
                stageSummaryStrip
                Rectangle().fill(borderStroke).frame(height: 1)
            }

            if viewModel.summaryNotes.isEmpty {
                ScrollView {
                    Text("Các ý chính theo từng khoảng ~\(Int(settings.summaryIntervalSeconds)) giây (±5–10s khi đang nói) sẽ được ghi nối tiếp tại đây...")
                        .font(.system(size: 13))
                        .foregroundStyle(StudioTheme.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(viewModel.summaryNotes) { note in
                                summaryNoteRow(note)
                                    .id(note.id)
                            }
                        }
                    }
                    .onChange(of: viewModel.summaryNotes.count) {
                        guard autoScrollSummary, let lastID = viewModel.summaryNotes.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                    .onChange(of: viewModel.summaryNotes.last?.rawText) {
                        guard autoScrollSummary, let lastID = viewModel.summaryNotes.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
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

                    Text("Tổng kết chặng (\(viewModel.stageSummaries.count))")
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

                    Text(showStageSummaries ? "Thu gọn" : "Xem bối cảnh cũ")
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
                                Text("Chặng \(stage.stageIndex) · \(stage.timeRangeLabel)")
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

    private func summaryNoteRow(_ note: SummaryNote) -> some View {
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
                        Text(note.rawText.isEmpty ? "Đang trích xuất ý chính..." : note.rawText)
                            .font(.system(size: 13))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .shadow(color: textShadow, radius: 1.5, y: 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ForEach(Array(note.bullets.enumerated()), id: \.offset) { _, bullet in
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(isStreaming ? StudioTheme.accentEmerald : StudioTheme.accentTealBright)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 6)

                                Text(bullet)
                                    .font(.system(size: 13.5, weight: .regular))
                                    .foregroundStyle(StudioTheme.inkPrimary)
                                    .shadow(color: textShadow, radius: 1.5, y: 1)
                                    .lineSpacing(3.5)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(isStreaming ? StudioTheme.accentEmerald.opacity(0.06) : Color.clear)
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

    // MARK: - Spoken Question Coach Chat Column

    private var questionCoachPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.accentTealBright)

                Text("Gợi ý câu hỏi")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .lineLimit(1)

                Text("GỐC")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(hex: 0x222834, alpha: 0.95))
                    )
                    .fixedSize()

                Spacer()

                if !viewModel.questionMessages.isEmpty {
                    Button {
                        viewModel.clearQuestionChat()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(StudioTheme.inkSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Xóa lịch sử gợi ý câu hỏi")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(headerSurface)

            Rectangle().fill(borderStroke).frame(height: 1)

            if viewModel.questionMessages.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "text.bubble")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(StudioTheme.inkMuted.opacity(0.65))
                    Text("Gõ ý muốn hỏi (VD: \"thắc mắc về site và business partner\") để AI tạo câu hỏi văn nói bằng ngôn ngữ cuộc họp.")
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
                TextField("Nhập ý muốn hỏi...", text: $questionDraft)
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
                .help("Tạo câu hỏi văn nói dựa trên Summary")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(barSurface)
        }
        .background(StudioTheme.canvasRecessed.opacity(bgAlpha))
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
                    Text(msg.text.isEmpty ? "Đang tạo câu hỏi theo ngữ cảnh..." : msg.text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(msg.text.isEmpty ? StudioTheme.inkMuted : StudioTheme.inkPrimary)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)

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
                        .help("Copy câu hỏi")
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
                    : "Đang tắt dịch trực tiếp · Chỉ ghi Transcript gốc (20K TPM)"
            )

            statusDotLabel(
                name: "Summary",
                state: viewModel.summaryState,
                quotaHint: "gemini-4-live (Note) · Free Tier 65K TPM / Unlimited RPD"
            )

            if settings.enableLiveTranslation && settings.enableContextRefiner {
                statusDotLabel(
                    name: "Refiner",
                    state: viewModel.refinerState,
                    quotaHint: "gemini-4-live (Chuẩn hóa dịch) · Free Tier 65K TPM / Unlimited RPD"
                )
            }

            Spacer()

            if settings.trimmedAPIKey.isEmpty {
                Button("Thiếu API Key — Nhấn để cài đặt") {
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
                                Text("Đã lưu \(Self.timestampFormatter.string(from: savedAt))")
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
                            : "Silence Gate: \(settings.enableSilenceGate ? "Bật" : "Tắt")  ·  ⌘⇧M Mini PiP"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .help("Silence Gate: \(settings.enableSilenceGate ? "Bật" : "Tắt")")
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
            Text("\(name): \(state.label)")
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
