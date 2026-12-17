import SwiftUI
import AppKit
import MeetingCore

typealias MiniTab = MiniModeTab

struct MiniSubtitleView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Binding var isMiniMode: Bool
    @Binding var selectedTab: MiniTab
    var onOpenSettings: () -> Void = {}

    @State private var questionDraft: String = ""
    @State private var copiedMessageID: UUID?
    @State private var isEditingTeleprompter: Bool = false

    init(
        viewModel: MeetingSessionViewModel,
        settings: AppSettings,
        isMiniMode: Binding<Bool>,
        selectedTab: Binding<MiniTab>,
        onOpenSettings: @escaping () -> Void = {}
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self._isMiniMode = isMiniMode
        self._selectedTab = selectedTab
        self.onOpenSettings = onOpenSettings
    }

    private var bgAlpha: Double { settings.miniOpacity }
    private var isTransparent: Bool { bgAlpha < 0.99 }
    private var legibilityShadow: Color { Color.black.opacity(isTransparent ? 0.86 : 0.45) }
    private var hairlineStroke: Color { isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline }
    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }

    private var activeTab: MiniTab {
        if !settings.enableLiveTranslation && selectedTab == .translation {
            return .original
        }
        return selectedTab
    }

    var body: some View {
        VStack(alignment: .leading, spacing: activeTab.isExpandedPanel ? 0 : 5) {
            microHeaderBar
                .padding(.horizontal, 11)
                .padding(.top, 7)
                .padding(.bottom, activeTab.isExpandedPanel ? 6 : 0)

            switch activeTab {
            case .translation, .original, .summary:
                readingBand
                    .padding(.horizontal, 11)
                    .padding(.bottom, 7)

            case .questions:
                Rectangle().fill(hairlineStroke).frame(height: 1)
                miniQuestionsPanel

            case .teleprompter:
                Rectangle().fill(hairlineStroke).frame(height: 1)
                miniTeleprompterPanel
            }
        }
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
        .onChange(of: selectedTab) { _, nextTab in
            if nextTab != .teleprompter {
                isEditingTeleprompter = false
            }
        }
    }

    // MARK: - Single-Row Top Micro-Rail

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
        ViewThatFits(in: .horizontal) {
            tabPillStrip(compact: false)
            tabPillStrip(compact: true)
        }
    }

    private func tabPillStrip(compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(MiniTab.allCases, id: \.self) { tab in
                miniTabButton(tab: tab, compact: compact)
            }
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

    private func tabMetadata(for tab: MiniTab) -> (label: String, icon: String, isDisabled: Bool, hasLiveDot: Bool) {
        let targetBadge = TargetLanguage.shortBadge(for: settings.targetLanguageCode)
        switch tab {
        case .translation:
            return ("\(t("Dịch", "Translation")) · \(targetBadge)", "character.bubble", !settings.enableLiveTranslation, false)
        case .original:
            return (t("Gốc", "Original"), "waveform", false, false)
        case .summary:
            return (t("Tóm tắt", "Summary"), "sparkles", false, false)
        case .questions:
            return (t("Câu hỏi", "Questions"), "bubble.left.and.text.bubble.right", false, viewModel.isGeneratingQuestion)
        case .teleprompter:
            return (t("Thuyết trình", "Script"), "text.alignleft", false, viewModel.teleprompterIsPlaying)
        }
    }

    private func miniTabButton(tab: MiniTab, compact: Bool) -> some View {
        let meta = tabMetadata(for: tab)
        let isActive = activeTab == tab && !meta.isDisabled
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 4) {
                if compact {
                    Image(systemName: meta.icon)
                        .font(.system(size: 10, weight: isActive ? .semibold : .medium))
                    if isActive {
                        Text(meta.label)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                } else {
                    Text(meta.label)
                        .font(.system(size: 10.5, weight: isActive ? .semibold : .medium))
                        .lineLimit(1)
                }

                if meta.hasLiveDot {
                    Circle()
                        .fill(StudioTheme.accentEmerald)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(
                meta.isDisabled
                    ? StudioTheme.inkMuted.opacity(0.5)
                    : (isActive ? StudioTheme.inkPrimary : StudioTheme.inkSecondary)
            )
            .padding(.horizontal, compact && !isActive ? 6 : 7)
            .frame(height: 18)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(isActive ? StudioTheme.accentTeal.opacity(0.45) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .disabled(meta.isDisabled)
        .fixedSize(horizontal: true, vertical: false)
        .help(meta.label)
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

            case .questions, .teleprompter:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 2)
    }

    // MARK: - Expanded Mini Questions Panel

    private var miniQuestionsPanel: some View {
        VStack(spacing: 0) {
            if viewModel.questionMessages.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: "text.bubble")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(StudioTheme.inkMuted.opacity(0.7))
                    Text(t(
                        "Gõ ý muốn hỏi (VD: \"thắc mắc về site và business partner\") để AI tạo câu hỏi văn nói bằng ngôn ngữ cuộc họp.",
                        "Type what you want to ask (e.g., \"clarify site vs business partner\") and AI will draft natural spoken questions in the meeting's language."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .shadow(color: legibilityShadow, radius: 1.5, y: 1)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .padding(.horizontal, 20)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(viewModel.questionMessages) { msg in
                                miniQuestionBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                    }
                    .onAppear {
                        if let lastID = viewModel.questionMessages.last?.id {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                    .onChange(of: viewModel.questionMessages.count) {
                        guard let lastID = viewModel.questionMessages.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                    .onChange(of: viewModel.questionMessages.last?.text) {
                        guard let lastID = viewModel.questionMessages.last?.id else { return }
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }

            if let errorMsg = viewModel.errorBanner, !errorMsg.isEmpty {
                Rectangle().fill(hairlineStroke).frame(height: 1)
                miniErrorStrip(message: errorMsg)
            }

            Rectangle().fill(hairlineStroke).frame(height: 1)

            HStack(spacing: 6) {
                inlineTag(
                    t("GỐC", "ORIG"),
                    tint: StudioTheme.inkSecondary,
                    fill: Color(hex: 0x222834, alpha: 0.95)
                )

                TextField(t("Nhập ý muốn hỏi...", "Type question idea..."), text: $questionDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.controlFillSolid.opacity(0.92))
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
                                .scaleEffect(0.65)
                        } else {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(canSubmitQuestion ? StudioTheme.accentTeal : StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmitQuestion)
                .help(t("Tạo câu hỏi văn nói dựa trên Summary", "Draft spoken question from meeting summary"))

                if !viewModel.questionMessages.isEmpty {
                    Button {
                        viewModel.clearQuestionChat()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(StudioTheme.controlFillSolid.opacity(0.9))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(t("Xóa lịch sử gợi ý câu hỏi", "Clear question chat history"))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(StudioTheme.toolbarSurface.opacity(min(1.0, max(0.75, bgAlpha + 0.1))))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func miniQuestionBubble(_ msg: QuestionChatMessage) -> some View {
        Group {
            if msg.role == .user {
                HStack {
                    Spacer(minLength: 28)
                    Text(msg.text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(StudioTheme.controlFillSolid.opacity(0.94))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                        )
                        .textSelection(.enabled)
                }
            } else {
                HStack(alignment: .top, spacing: 8) {
                    if msg.text.isEmpty {
                        Text(t("Đang tạo câu hỏi theo ngữ cảnh...", "Drafting question from context..."))
                            .font(.system(size: 12))
                            .foregroundStyle(StudioTheme.inkMuted)
                            .lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        SmoothStreamingTextView(
                            entryID: msg.id,
                            text: msg.text,
                            isFinal: !msg.isStreaming,
                            enabled: settings.enableSmoothStreaming,
                            font: .system(size: 12.5),
                            lineSpacing: 3,
                            foregroundColor: StudioTheme.inkPrimary,
                            shadowColor: legibilityShadow,
                            shadowRadius: 2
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
                                .font(.system(size: 10, weight: .medium))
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
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: 0x0F1115, alpha: max(0.76, bgAlpha)))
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
            }
        }
    }

    private func miniErrorStrip(message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioTheme.accentAmber)

            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(StudioTheme.inkPrimary)
                .lineLimit(2)

            Spacer(minLength: 4)

            if message.localizedCaseInsensitiveContains("API Key") {
                Button(t("Mở Cài đặt", "Open Settings")) {
                    onOpenSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .fixedSize(horizontal: true, vertical: false)
            }

            Button {
                viewModel.errorBanner = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(StudioTheme.accentCoral.opacity(0.16))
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

    // MARK: - Expanded Mini Teleprompter Panel

    private var miniTeleprompterPanel: some View {
        TeleprompterTabView(
            viewModel: viewModel,
            settings: settings,
            isEditing: $isEditingTeleprompter,
            isMiniContext: true,
            onImportFile: {
                if TeleprompterFileImporter.presentOpenPanel(for: viewModel) {
                    isEditingTeleprompter = false
                }
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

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
