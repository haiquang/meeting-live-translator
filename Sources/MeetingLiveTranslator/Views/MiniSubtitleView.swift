import SwiftUI
import MeetingCore

enum MiniTab: String, CaseIterable {
    case translation
    case original
    case summary
}

struct MiniSubtitleView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Binding var isMiniMode: Bool

    @State private var selectedTab: MiniTab

    init(
        viewModel: MeetingSessionViewModel,
        settings: AppSettings,
        isMiniMode: Binding<Bool>,
        initialTab: MiniTab = .translation
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self._isMiniMode = isMiniMode
        self._selectedTab = State(initialValue: initialTab)
    }

    private var bgAlpha: Double { settings.miniOpacity }
    private var isTransparent: Bool { bgAlpha < 0.99 }
    private var legibilityShadow: Color { Color.black.opacity(isTransparent ? 0.86 : 0.45) }
    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }

    private var activeTab: MiniTab {
        if !settings.enableLiveTranslation && selectedTab == .translation {
            return .original
        }
        return selectedTab
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            microHeaderBar
            readingBand
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                StudioTheme.canvasBase.opacity(bgAlpha)
                if isTransparent && bgAlpha >= 0.45 {
                    Rectangle().fill(.ultraThinMaterial).opacity(0.22)
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline,
                    lineWidth: 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .preferredColorScheme(.dark)
    }

    // MARK: - Single-Row 24pt Top Micro-Rail

    private var microHeaderBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(
                    viewModel.isRunning
                        ? (viewModel.isPaused ? StudioTheme.accentAmber : StudioTheme.accentEmerald)
                        : StudioTheme.inkMuted.opacity(0.65)
                )
                .frame(width: 6.5, height: 6.5)

            Button {
                viewModel.toggleStartStop()
            } label: {
                Image(systemName: viewModel.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(viewModel.isRunning ? StudioTheme.accentCoral : StudioTheme.accentTeal)
                    )
                    .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .help(viewModel.isRunning ? t("Dừng dịch", "Stop") : t("Bắt đầu dịch", "Start"))

            if viewModel.isRunning {
                Button {
                    viewModel.togglePauseResume()
                } label: {
                    Image(systemName: viewModel.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(viewModel.isPaused ? StudioTheme.accentEmerald : StudioTheme.accentAmber.opacity(0.88))
                        )
                        .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .help(viewModel.isPaused ? t("Tiếp tục", "Resume") : t("Tạm dừng", "Pause"))
            }

            SessionTelemetryView(
                telemetry: viewModel.telemetry,
                isRunning: viewModel.isRunning,
                isPaused: viewModel.isPaused,
                compact: true,
                legibilityShadow: legibilityShadow
            )

            tabSwitcher

            Spacer(minLength: 4)

            Button {
                viewModel.toggleMicrophone()
            } label: {
                Image(systemName: settings.captureMicrophone ? "mic.fill" : "mic.slash.fill")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(settings.captureMicrophone ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                    .frame(width: 24, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(settings.captureMicrophone ? Color(hex: 0x113334, alpha: 0.94) : StudioTheme.controlFillSolid.opacity(0.92))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(t("Bật / Tắt Microphone", "Toggle Microphone"))

            Button {
                cycleMiniOpacity()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 10, weight: .medium))
                    Text("\(Int((bgAlpha * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .foregroundStyle(isTransparent ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(StudioTheme.controlFillSolid.opacity(0.92))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(t("Chuyển nhanh độ trong suốt nền Mini", "Cycle mini background opacity"))

            Button {
                settings.hideFromScreenShare.toggle()
            } label: {
                Image(systemName: settings.hideFromScreenShare ? "eye.slash.fill" : "eye")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(settings.hideFromScreenShare ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                    .frame(width: 24, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(settings.hideFromScreenShare ? Color(hex: 0x113334, alpha: 0.94) : StudioTheme.controlFillSolid.opacity(0.92))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(t(
                "Ẩn khỏi chia sẻ màn hình (cũng ẩn khi chụp ảnh màn hình)",
                "Hide from screen share (also hides from macOS screenshots)"
            ))

            Button {
                isMiniMode = false
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "pip.exit")
                        .font(.system(size: 10.5, weight: .medium))
                    Text("Full")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(StudioTheme.inkPrimary)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(StudioTheme.controlFillSolid.opacity(0.92))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(t("Mở rộng về giao diện đầy đủ (⌘⇧M)", "Expand to Full Mode (⌘⇧M)"))
        }
        .frame(height: 24)
    }

    private var tabSwitcher: some View {
        let targetBadge = TargetLanguage.shortBadge(for: settings.targetLanguageCode)
        return HStack(spacing: 2) {
            miniTabButton(
                tab: .translation,
                label: "\(t("Dịch", "Translation")) · \(targetBadge)",
                isDisabled: !settings.enableLiveTranslation
            )
            miniTabButton(
                tab: .original,
                label: t("Gốc", "Original"),
                isDisabled: false
            )
            miniTabButton(
                tab: .summary,
                label: t("Tóm tắt", "Summary"),
                isDisabled: false
            )
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(StudioTheme.controlFillSolid.opacity(0.88))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(StudioTheme.elevatedBorder.opacity(0.8), lineWidth: 1)
        )
    }

    private func miniTabButton(tab: MiniTab, label: String, isDisabled: Bool) -> some View {
        let isActive = activeTab == tab && !isDisabled
        return Button {
            selectedTab = tab
        } label: {
            Text(label)
                .font(.system(size: 10.5, weight: isActive ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(
                    isDisabled
                        ? StudioTheme.inkMuted.opacity(0.5)
                        : (isActive ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
                )
                .padding(.horizontal, 7)
                .frame(height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(isActive ? StudioTheme.accentTeal.opacity(0.45) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Cardless Wide Reading Band

    private var readingBand: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            switch activeTab {
            case .translation:
                let entry = viewModel.viEntries.last
                inlineTag(
                    TargetLanguage.shortBadge(for: settings.targetLanguageCode),
                    tint: StudioTheme.accentTealBright,
                    fill: Color(hex: 0x113334, alpha: 0.88)
                )
                if let entry, !entry.text.isEmpty {
                    miniRollingCaption(entry: entry)
                    if entry.isFinal && entry.isRefined {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(StudioTheme.accentTealBright)
                    }
                } else {
                    emptyCaption(
                        viewModel.isRunning
                            ? (viewModel.isPaused
                                ? t("Đang tạm dừng...", "Paused...")
                                : t("Đang nghe cuộc họp...", "Listening to meeting..."))
                            : t("Nhấn ▶ để bắt đầu.", "Press ▶ to start.")
                    )
                }

            case .original:
                let entry = viewModel.enEntries.last
                inlineTag(
                    t("GỐC", "ORIG"),
                    tint: StudioTheme.inkSecondary,
                    fill: Color(hex: 0x222834, alpha: 0.88)
                )
                if let entry, !entry.text.isEmpty {
                    miniRollingCaption(entry: entry)
                } else {
                    emptyCaption(
                        viewModel.isRunning
                            ? (viewModel.isPaused
                                ? t("Đang tạm dừng...", "Paused...")
                                : t("Đang nghe cuộc họp...", "Listening to meeting..."))
                            : t("Nhấn ▶ để bắt đầu.", "Press ▶ to start.")
                    )
                }

            case .summary:
                if let latestNote = viewModel.summaryNotes.last(where: { !$0.bullets.isEmpty || !$0.rawText.isEmpty }) {
                    let rangeLabel = "\(formatElapsed(latestNote.elapsedStart))–\(formatElapsed(latestNote.elapsedEnd))"
                    let joined = latestNote.bullets.isEmpty ? latestNote.rawText : latestNote.bullets.joined(separator: " · ")
                    inlineTag(rangeLabel, tint: StudioTheme.accentTealBright, fill: Color(hex: 0x113334, alpha: 0.88))
                    miniRollingCaption(entryKey: latestNote.id.uuidString, text: joined, isFinal: latestNote.isFinal, isRefined: false)
                } else if let latestStage = viewModel.stageSummaries.last, !latestStage.bullets.isEmpty {
                    let stageLabel = "S\(latestStage.stageIndex)"
                    inlineTag(stageLabel, tint: StudioTheme.accentTealBright, fill: Color(hex: 0x113334, alpha: 0.88))
                    captionText(latestStage.bullets.joined(separator: " · "))
                } else {
                    inlineTag("NOTE", tint: StudioTheme.inkSecondary, fill: Color(hex: 0x222834, alpha: 0.88))
                    emptyCaption(t("Chưa có ghi chú tóm tắt.", "No summary notes yet."))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 2)
    }

    private func inlineTag(_ text: String, tint: Color, fill: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(fill)
            )
            .fixedSize()
    }

    private func miniRollingCaption(entry: TranscriptEntry) -> some View {
        MiniRollingCaptionViewport(
            entryKey: entry.id.uuidString,
            text: entry.text,
            isFinal: entry.isFinal,
            isRefined: entry.isRefined,
            enabled: settings.enableSmoothStreaming,
            legibilityShadow: legibilityShadow
        )
    }

    private func miniRollingCaption(entryKey: String, text: String, isFinal: Bool, isRefined: Bool) -> some View {
        MiniRollingCaptionViewport(
            entryKey: entryKey,
            text: text,
            isFinal: isFinal,
            isRefined: isRefined,
            enabled: settings.enableSmoothStreaming,
            legibilityShadow: legibilityShadow
        )
    }

    private func captionText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(StudioTheme.inkPrimary)
            .shadow(color: legibilityShadow, radius: 2, y: 1)
            .lineLimit(2)
            .lineSpacing(2)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func emptyCaption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(StudioTheme.inkSecondary.opacity(0.9))
            .shadow(color: legibilityShadow, radius: 2, y: 1)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cycleMiniOpacity() {
        let current = settings.miniOpacity
        if current > 0.75 {
            settings.miniOpacity = 0.60
        } else if current > 0.48 {
            settings.miniOpacity = 0.35
        } else {
            settings.miniOpacity = 0.85
        }
    }

    private func formatElapsed(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct MiniRollingCaptionViewport: View {
    let entryKey: String
    let text: String
    let isFinal: Bool
    let isRefined: Bool
    let enabled: Bool
    let legibilityShadow: Color

    @State private var lastScrollAt: CFAbsoluteTime = 0
    private let tailAnchorID = "mini-caption-tail-anchor"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    SmoothStreamingTextView(
                        entryKey: entryKey,
                        text: text,
                        isFinal: isFinal,
                        isRefined: isRefined,
                        enabled: enabled,
                        font: .system(size: 13.5, weight: .medium),
                        lineSpacing: 2,
                        foregroundColor: StudioTheme.inkPrimary,
                        shadowColor: legibilityShadow,
                        shadowRadius: 2,
                        onRevealProgress: {
                            scrollToTail(proxy: proxy)
                        }
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Color.clear
                        .frame(height: 1)
                        .id(tailAnchorID)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 38, alignment: .topLeading)
            .onAppear {
                proxy.scrollTo(tailAnchorID, anchor: .bottom)
            }
            .onChange(of: entryKey) {
                proxy.scrollTo(tailAnchorID, anchor: .bottom)
            }
            .onChange(of: text) {
                scrollToTail(proxy: proxy)
            }
        }
    }

    private func scrollToTail(proxy: ScrollViewProxy) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastScrollAt >= 0.08 else { return }
        lastScrollAt = now
        withAnimation(.easeOut(duration: 0.12)) {
            proxy.scrollTo(tailAnchorID, anchor: .bottom)
        }
    }
}
