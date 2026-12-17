import SwiftUI
import AppKit
import UniformTypeIdentifiers
import MeetingCore

enum TeleprompterFileImporter {
    @MainActor
    @discardableResult
    static func presentOpenPanel(for viewModel: MeetingSessionViewModel) -> Bool {
        let panel = NSOpenPanel()
        panel.level = .modalPanel
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var allowedTypes: [UTType] = [.plainText]
        if let markdownType = UTType(filenameExtension: "markdown") {
            allowedTypes.insert(markdownType, at: 0)
        }
        if let mdType = UTType(filenameExtension: "md") {
            allowedTypes.insert(mdType, at: 0)
        }
        panel.allowedContentTypes = allowedTypes
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        return viewModel.importTeleprompterScript(from: url)
            && viewModel.teleprompterScriptModel.speakableCount > 0
    }
}

/// Word-wrapping horizontal flow layout with zero reflow jitter when a single active token changes styling.
struct TeleprompterWordWrapLayout: Layout {
    var horizontalSpacing: CGFloat = 1
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && maxWidth.isFinite && currentX + horizontalSpacing + size.width > maxWidth {
                maxLineWidth = max(maxLineWidth, currentX)
                currentX = size.width
                currentY += lineHeight + verticalSpacing
                lineHeight = size.height
            } else {
                if currentX > 0 {
                    currentX += horizontalSpacing
                }
                currentX += size.width
                lineHeight = max(lineHeight, size.height)
            }
        }

        maxLineWidth = max(maxLineWidth, currentX)
        let totalHeight = subviews.isEmpty ? 0 : currentY + lineHeight
        let resolvedWidth = maxWidth.isFinite ? maxWidth : maxLineWidth
        return CGSize(width: resolvedWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > bounds.minX && currentX + horizontalSpacing + size.width > bounds.minX + maxWidth {
                currentX = bounds.minX
                currentY += lineHeight + verticalSpacing
                lineHeight = size.height
            } else {
                if currentX > bounds.minX {
                    currentX += horizontalSpacing
                }
                lineHeight = max(lineHeight, size.height)
            }

            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            currentX += size.width
        }
    }
}

struct TeleprompterTabView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Binding var isEditing: Bool
    var isMiniContext: Bool = false
    var onImportFile: () -> Void = {}

    @State private var isDropTargeted = false

    private var bgAlpha: Double { isMiniContext ? settings.miniOpacity : settings.fullModeOpacity }
    private var isTransparent: Bool { bgAlpha < 0.99 }
    private var legibilityShadow: Color {
        isMiniContext ? Color.black.opacity(isTransparent ? 0.86 : 0.45) : .clear
    }
    private var borderStroke: Color { isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline }
    private var barSurface: Color {
        StudioTheme.toolbarSurface.opacity(
            isMiniContext ? min(1.0, max(0.78, bgAlpha + 0.14)) : min(1.0, bgAlpha + 0.14)
        )
    }
    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }
    private func f(_ vi: String, _ en: String, _ args: String...) -> String {
        var result = lang.text(vi, en)
        for (idx, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(idx)}", with: arg)
        }
        return result
    }

    private var scriptBinding: Binding<String> {
        Binding(
            get: { settings.teleprompterScript },
            set: { viewModel.syncTeleprompterScript($0) }
        )
    }

    private var isSharedMeetingMicActive: Bool {
        viewModel.isRunning && !viewModel.isPaused && settings.captureMicrophone
    }

    private var selectedVoiceEngine: TeleprompterVoiceEngine {
        TeleprompterVoiceEngine(rawValue: settings.teleprompterVoiceEngine) ?? .apple
    }

    private var selectedSpeechLocale: TeleprompterSpeechLocale {
        TeleprompterSpeechLocale.resolve(settings.teleprompterSpeechLocale)
    }

    var body: some View {
        VStack(spacing: 0) {
            if isEditing {
                editorView
            } else {
                readerView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? StudioTheme.accentTealBright : Color.clear,
                    style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                )
                .padding(4)
                .allowsHitTesting(false)
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDroppedFiles(providers)
        }
    }

    // MARK: - Edit Mode

    private var sampleMarkdownScript: String {
        t(
            """
            # Slide 1: Mở đầu & Mục tiêu
            > Nhìn camera, nói chậm và rõ
            Xin chào mọi người, hôm nay chúng ta tổng kết **tiến độ Q4** và chốt kế hoạch phát hành.
            [Chuyển Slide 2]
            - Điểm 1: Hiệu năng API `p99` đã giảm 18%
            - Điểm 2: Kiểm thử hoàn tất, *sẵn sàng deploy*
            """,
            """
            # Slide 1: Opening & Goals
            > Eye contact, steady pace
            Hello everyone, today we are reviewing **Q4 progress** and finalizing the release plan.
            [Next: Slide 2]
            - Point 1: API `p99` latency improved by 18%
            - Point 2: QA sign-off complete, *ready to deploy*
            """
        )
    }

    private var markdownPlaceholder: String {
        t(
            "# Slide 1: Tiêu đề\n> Ghi chú riêng (không đọc)\nNội dung **nhấn mạnh** [Chuyển slide]...",
            "# Slide 1: Title\n> Presenter note (skipped)\nSpoken script with **emphasis** [Next slide]..."
        )
    }

    private var editorView: some View {
        let script = viewModel.teleprompterScriptModel
        let wordCount = script.speakableCount
        let estSeconds = script.estimatedRemainingSeconds(from: 0, wpm: settings.teleprompterWPM)
        let isScriptBlank = settings.teleprompterScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: isMiniContext ? 4 : 8) {
                if !isMiniContext {
                    Text(t(
                        "Markdown: # Tiêu đề slide, > Ghi chú, [nhắc nhịp] sẽ tự bỏ qua khi đọc; **in đậm** để nhấn mạnh.",
                        "Markdown cues: # Slide headers, > Notes, and [inline cues] are skipped while reading; **bold** adds emphasis."
                    ))
                    .font(.system(size: 11))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }

                ZStack(alignment: .topLeading) {
                    if isScriptBlank {
                        Text(markdownPlaceholder)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(StudioTheme.inkMuted.opacity(0.65))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: scriptBinding)
                        .font(.system(size: 13))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(isMiniContext ? 4 : 6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(StudioTheme.canvasBase.opacity(isTransparent ? 0.52 : 0.78))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(borderStroke, lineWidth: 1)
                )
            }
            .padding(isMiniContext ? 6 : 10)

            if let errorMsg = viewModel.teleprompterError, !errorMsg.isEmpty {
                errorBanner(errorMsg)
            }

            Rectangle().fill(borderStroke).frame(height: 1)

            HStack(spacing: 6) {
                Text(f("{0} từ · ~{1}", "{0} words · ~{1}", "\(wordCount)", formatDuration(estSeconds)))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    onImportFile()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(t("Nhập file", "Import"))
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help(t("Nhập kịch bản từ file (.md, .txt)", "Import script from file (.md, .txt)"))

                if isScriptBlank {
                    Button {
                        viewModel.syncTeleprompterScript(sampleMarkdownScript)
                    } label: {
                        Text(t("Chèn mẫu", "Insert Sample"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioTheme.accentTealBright)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(StudioTheme.controlFillSolid)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(StudioTheme.accentTealBright.opacity(0.4), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        viewModel.syncTeleprompterScript("")
                        viewModel.resetTeleprompter()
                    } label: {
                        Text(t("Xóa", "Clear"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(StudioTheme.controlFillSolid)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    isEditing = false
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.viewfinder")
                            .font(.system(size: 11, weight: .semibold))
                        Text(t("Bắt đầu đọc", "Start Reading"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(wordCount > 0 ? StudioTheme.accentTeal : StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(wordCount == 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(barSurface)
        }
    }

    // MARK: - Read Mode (Highlight Style b + Markdown Cues)

    private var readerView: some View {
        let script = viewModel.teleprompterScriptModel
        let cursor = viewModel.teleprompterCursorIndex
        let progress = script.progress(at: cursor)
        let activeRange = script.activeSentenceRange(around: cursor)
        let activeHeadingID = script.activeHeadingBlockID(at: cursor)
        let fontSize = settings.teleprompterFontSize

        return VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                    Rectangle()
                        .fill(StudioTheme.accentTealBright)
                        .frame(width: max(0, geo.size.width * progress))
                        .animation(.easeOut(duration: 0.16), value: progress)
                }
            }
            .frame(height: 2)

            if script.speakableCount == 0 {
                VStack(spacing: isMiniContext ? 8 : 10) {
                    Spacer()
                    if !isMiniContext {
                        Image(systemName: "text.alignleft")
                            .font(.system(size: 22, weight: .light))
                            .foregroundStyle(StudioTheme.inkMuted.opacity(0.65))
                    }
                    Text(t(
                        "Chưa có nội dung thuyết trình.",
                        "No presentation script yet."
                    ))
                    .font(.system(size: 12))
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .shadow(color: legibilityShadow, radius: isMiniContext ? 2 : 0, y: isMiniContext ? 1 : 0)

                    if isMiniContext {
                        HStack(spacing: 8) {
                            Button {
                                onImportFile()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "folder.badge.plus")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text(t("Nhập file", "Import"))
                                        .font(.system(size: 11, weight: .medium))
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
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.syncTeleprompterScript(sampleMarkdownScript)
                            } label: {
                                Text(t("Chèn mẫu", "Insert Sample"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(StudioTheme.accentTealBright)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(StudioTheme.controlFillSolid)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .stroke(StudioTheme.accentTealBright.opacity(0.45), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)

                            Button {
                                isEditing = true
                            } label: {
                                Text(t("Sửa", "Edit"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(StudioTheme.accentTeal)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Button {
                            isEditing = true
                        } label: {
                            Text(t("Sửa", "Edit"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(StudioTheme.accentTeal)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(script.blocks) { block in
                                blockView(
                                    block: block,
                                    cursor: cursor,
                                    activeRange: activeRange,
                                    activeHeadingID: activeHeadingID,
                                    fontSize: fontSize
                                )
                                .id("tp-block-\(block.id)")
                            }
                        }
                        .padding(.horizontal, isMiniContext ? 8 : 12)
                        .padding(.top, isMiniContext ? 6 : 10)
                        .padding(.bottom, isMiniContext ? 30 : 56)
                    }
                    .onChange(of: cursor) { _, nextCursor in
                        scrollReader(proxy: proxy, script: script, cursor: nextCursor)
                    }
                    .onAppear {
                        scrollReader(proxy: proxy, script: script, cursor: cursor)
                    }
                }
                .help(t("Nhấn vào bất kỳ từ nào để nhảy tới vị trí đó", "Click any word to jump"))
            }

            if let errorMsg = viewModel.teleprompterError, !errorMsg.isEmpty {
                errorBanner(errorMsg)
            }

            Rectangle().fill(borderStroke).frame(height: 1)

            bottomControlBar(script: script, cursor: cursor, progress: progress)
        }
    }

    @ViewBuilder
    private func blockView(
        block: TeleprompterBlock,
        cursor: Int,
        activeRange: ClosedRange<Int>?,
        activeHeadingID: Int?,
        fontSize: Double
    ) -> some View {
        switch block.kind {
        case .divider:
            Rectangle()
                .fill(Color.white.opacity(0.12))
                .frame(height: 1)
                .padding(.vertical, 5)

        case let .heading(level, text):
            let isActiveHeading = block.id == activeHeadingID
            let isPastHeading = block.anchorTokenIndex < cursor && !isActiveHeading
            let headingSize = level <= 1 ? max(12, fontSize * 0.88) : max(11.5, fontSize * 0.80)

            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isActiveHeading ? StudioTheme.accentTealBright : StudioTheme.inkMuted.opacity(0.6))
                    .frame(width: 3, height: 14)

                Image(systemName: "rectangle.stack")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isActiveHeading ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)

                Text(text)
                    .font(.system(size: headingSize, weight: .bold))
                    .foregroundStyle(isActiveHeading ? .white : StudioTheme.inkSecondary)
                    .shadow(color: legibilityShadow, radius: isMiniContext ? 1.5 : 0, y: isMiniContext ? 1 : 0)
                    .lineLimit(2)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isActiveHeading
                            ? StudioTheme.accentTealBright.opacity(0.15)
                            : Color(hex: 0x222834, alpha: 0.72)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(
                        isActiveHeading
                            ? StudioTheme.accentTealBright.opacity(0.50)
                            : Color.white.opacity(0.08),
                        lineWidth: 1
                    )
            )
            .opacity(isPastHeading ? 0.42 : 1.0)
            .padding(.top, block.id > 0 ? 8 : 0)
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.seekTeleprompter(to: block.anchorTokenIndex)
            }
            .help(t("Nhấn để nhảy tới phần này", "Click to jump to this section"))

        case let .note(text):
            let isPastNote = cursor > block.anchorTokenIndex
            HStack(alignment: .top, spacing: 6) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(StudioTheme.accentAmber.opacity(0.85))
                    .frame(width: 2.5)

                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(StudioTheme.accentAmber)
                    .padding(.top, 2)

                Text(text)
                    .font(.system(size: max(11, fontSize * 0.78), weight: .medium).italic())
                    .foregroundStyle(Color(hex: 0xFCD34D))
                    .shadow(color: legibilityShadow, radius: isMiniContext ? 1.5 : 0, y: isMiniContext ? 1 : 0)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(hex: 0xF59E0B, alpha: 0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color(hex: 0xF59E0B, alpha: 0.25), lineWidth: 1)
            )
            .opacity(isPastNote ? 0.38 : 1.0)
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.seekTeleprompter(to: block.anchorTokenIndex)
            }

        case let .bullet(marker):
            let blockAllPast = block.tokens.allSatisfy { $0.id < cursor }
            HStack(alignment: .top, spacing: 6) {
                Text(marker)
                    .font(.system(size: max(12, fontSize * 0.90), weight: .bold))
                    .foregroundStyle(
                        blockAllPast
                            ? StudioTheme.inkMuted.opacity(0.35)
                            : StudioTheme.accentTealBright.opacity(0.85)
                    )
                    .frame(minWidth: 14, alignment: .trailing)
                    .padding(.top, 1)

                TeleprompterWordWrapLayout(
                    horizontalSpacing: 1,
                    verticalSpacing: max(5, fontSize * 0.34)
                ) {
                    ForEach(block.tokens) { token in
                        tokenView(
                            token: token,
                            cursor: cursor,
                            activeRange: activeRange,
                            fontSize: fontSize
                        )
                        .id("tp-tok-\(token.id)")
                    }
                }
            }
            .padding(.top, block.isNewParagraph && block.id > 0 ? 3 : 0)

        case .paragraph:
            TeleprompterWordWrapLayout(
                horizontalSpacing: 1,
                verticalSpacing: max(5, fontSize * 0.34)
            ) {
                ForEach(block.tokens) { token in
                    tokenView(
                        token: token,
                        cursor: cursor,
                        activeRange: activeRange,
                        fontSize: fontSize
                    )
                    .id("tp-tok-\(token.id)")
                }
            }
            .padding(.top, block.isNewParagraph && block.id > 0 ? max(8, fontSize * 0.45) : 0)
        }
    }

    @ViewBuilder
    private func tokenView(
        token: TeleprompterToken,
        cursor: Int,
        activeRange: ClosedRange<Int>?,
        fontSize: Double
    ) -> some View {
        let isPast = token.id < cursor

        if token.kind == .cue {
            Text("▸ \(token.displayText)")
                .font(.system(size: max(11, fontSize * 0.76), weight: .semibold).italic())
                .foregroundStyle(Color(hex: 0xFCD34D))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(hex: 0xF59E0B, alpha: 0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color(hex: 0xF59E0B, alpha: 0.35), lineWidth: 1)
                )
                .opacity(isPast ? 0.34 : 0.95)
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.seekTeleprompter(to: token.id)
                }
        } else {
            let isCurrent = token.id == cursor
            let isInActiveSentence = activeRange?.contains(token.id) ?? false

            let textColor: Color = {
                if isCurrent { return .white }
                if isPast { return StudioTheme.inkSecondary.opacity(0.32) }
                if token.isBold { return .white }
                if isInActiveSentence { return StudioTheme.inkPrimary.opacity(1.0) }
                return StudioTheme.inkPrimary.opacity(0.80)
            }()

            let fontWeight: Font.Weight = {
                if isCurrent || token.isBold { return .bold }
                if !isPast && isInActiveSentence { return .medium }
                return .regular
            }()

            let baseFont = Font.system(
                size: fontSize,
                weight: fontWeight,
                design: token.isCode ? .monospaced : .default
            )
            let styledFont = token.isItalic ? baseFont.italic() : baseFont

            Text(token.displayText)
                .font(styledFont)
                .foregroundStyle(textColor)
                .shadow(color: legibilityShadow, radius: isMiniContext ? 2 : 0, y: isMiniContext ? 1 : 0)
                .padding(.horizontal, 3)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isCurrent
                                ? StudioTheme.accentTealBright.opacity(0.30)
                                : (token.isCode ? Color.white.opacity(0.08) : Color.clear)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(isCurrent ? StudioTheme.accentTealBright.opacity(0.85) : Color.clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    viewModel.seekTeleprompter(to: token.id)
                }
        }
    }

    private func bottomControlBar(
        script: TeleprompterScript,
        cursor: Int,
        progress: Double
    ) -> some View {
        let estSeconds = script.estimatedRemainingSeconds(from: cursor, wpm: settings.teleprompterWPM)
        let pct = Int((progress * 100).rounded())

        return HStack(spacing: 6) {
            Button {
                viewModel.toggleTeleprompterPlayback()
            } label: {
                Image(systemName: viewModel.teleprompterIsPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(viewModel.teleprompterIsPlaying ? StudioTheme.accentEmerald : StudioTheme.accentTeal)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(script.speakableCount == 0)
            .help(viewModel.teleprompterIsPlaying ? t("Tạm dừng", "Pause") : t("Bắt đầu đọc", "Start Reading"))

            Button {
                viewModel.resetTeleprompter()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkSecondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(t("Đặt lại", "Reset"))

            // Mode segmented switch: Auto vs Voice
            HStack(spacing: 1) {
                modePillButton(title: t("Tự động", "Auto"), mode: .autoWPM)
                modePillButton(title: t("Giọng", "Voice"), mode: .voiceFollow)
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(StudioTheme.canvasBase.opacity(0.8))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderStroke, lineWidth: 1)
            )
            .fixedSize()

            if viewModel.teleprompterMode == .autoWPM {
                HStack(spacing: 2) {
                    Button {
                        viewModel.adjustTeleprompterWPM(delta: -10)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .frame(width: 18, height: 22)
                    }
                    .buttonStyle(.plain)

                    Text("\(settings.teleprompterWPM)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(StudioTheme.inkPrimary)
                        .frame(minWidth: 26)
                        .help(t("Từ mỗi phút", "Words per minute"))

                    Button {
                        viewModel.adjustTeleprompterWPM(delta: 10)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .frame(width: 18, height: 22)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(StudioTheme.controlFillSolid)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
                .fixedSize()
            } else {
                voiceSettingsMenu
            }

            Spacer(minLength: 2)

            if isMiniContext {
                HStack(spacing: 4) {
                    Button {
                        onImportFile()
                    } label: {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 10.5, weight: .semibold))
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
                    .help(t("Giảm cỡ chữ", "Decrease font size"))

                    Button {
                        viewModel.adjustTeleprompterFontSize(delta: 1.5)
                    } label: {
                        Text("A+")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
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
                    .help(t("Tăng cỡ chữ", "Increase font size"))

                    Button {
                        if viewModel.teleprompterIsPlaying {
                            viewModel.stopTeleprompter()
                        }
                        isEditing = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "pencil")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(t("Sửa", "Edit"))
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(StudioTheme.inkSecondary)
                        .padding(.horizontal, 6)
                        .frame(height: 22)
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
                    .fixedSize()
                }
            }

            Text("\(pct)% · \(formatDuration(estSeconds))")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(StudioTheme.inkMuted)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, isMiniContext ? 6 : 8)
        .padding(.vertical, isMiniContext ? 4 : 6)
        .background(barSurface)
    }

    private func modePillButton(title: String, mode: TeleprompterMode) -> some View {
        let isSelected = viewModel.teleprompterMode == mode
        return Button {
            viewModel.setTeleprompterMode(mode)
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? StudioTheme.inkPrimary : StudioTheme.inkMuted)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(isSelected ? StudioTheme.controlFillActive : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private var voiceSettingsMenu: some View {
        let isActiveVoice = viewModel.teleprompterIsPlaying && viewModel.teleprompterMode == .voiceFollow
        let pulseScale = 1.0 + CGFloat(min(1.0, viewModel.teleprompterAudioLevel * 2.5)) * 0.35

        return Menu {
            Section(t("Nhận diện giọng nói", "Speech Recognition")) {
                Button {
                    switchVoiceEngine(.apple)
                } label: {
                    if selectedVoiceEngine == .apple {
                        Label(t("Apple Speech (Trên máy)", "Apple Speech (On-device)"), systemImage: "checkmark")
                    } else {
                        Text(t("Apple Speech (Trên máy)", "Apple Speech (On-device)"))
                    }
                }

                Button {
                    switchVoiceEngine(.gemini)
                } label: {
                    if selectedVoiceEngine == .gemini {
                        Label(t("Gemini Live (Song ngữ)", "Gemini Live (Bilingual)"), systemImage: "checkmark")
                    } else {
                        Text(t("Gemini Live (Song ngữ)", "Gemini Live (Bilingual)"))
                    }
                }
            }

            if selectedVoiceEngine == .apple {
                Section(t("Ngôn ngữ", "Language")) {
                    ForEach(TeleprompterSpeechLocale.allCases) { loc in
                        Button {
                            switchSpeechLocale(loc)
                        } label: {
                            if selectedSpeechLocale == loc {
                                Label(loc.displayName, systemImage: "checkmark")
                            } else {
                                Text(loc.displayName)
                            }
                        }
                    }
                }
            }

            Divider()
            Text(isSharedMeetingMicActive
                 ? t("Đang dùng chung mic cuộc họp", "Using meeting mic")
                 : t("Mic được chia sẻ chỉ-đọc, không ảnh hưởng cuộc họp online", "Microphone is shared read-only cleanly with online meetings"))
        } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(
                        isActiveVoice
                            ? StudioTheme.accentEmerald
                            : (isSharedMeetingMicActive ? StudioTheme.accentTealBright : StudioTheme.inkMuted)
                    )
                    .frame(width: 6, height: 6)
                    .scaleEffect(isActiveVoice ? pulseScale : 1.0)
                    .animation(.easeOut(duration: 0.12), value: viewModel.teleprompterAudioLevel)

                Text(selectedVoiceEngine == .gemini ? "AI" : selectedSpeechLocale.shortBadge)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(StudioTheme.inkPrimary)

                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(StudioTheme.inkMuted)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(StudioTheme.controlFillSolid)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(
            isSharedMeetingMicActive
                ? t("Đang dùng chung mic cuộc họp", "Using meeting mic")
                : t("Mic được chia sẻ chỉ-đọc, không ảnh hưởng cuộc họp online", "Microphone is shared read-only cleanly with online meetings")
        )
    }

    private func switchVoiceEngine(_ engine: TeleprompterVoiceEngine) {
        let wasPlaying = viewModel.teleprompterIsPlaying && viewModel.teleprompterMode == .voiceFollow
        if wasPlaying {
            viewModel.stopTeleprompter()
        }
        settings.teleprompterVoiceEngine = engine.rawValue
        if wasPlaying {
            viewModel.toggleTeleprompterPlayback()
        }
    }

    private func switchSpeechLocale(_ loc: TeleprompterSpeechLocale) {
        let wasPlaying = viewModel.teleprompterIsPlaying && viewModel.teleprompterMode == .voiceFollow
        if wasPlaying {
            viewModel.stopTeleprompter()
        }
        settings.teleprompterSpeechLocale = loc.rawValue
        if wasPlaying {
            viewModel.toggleTeleprompterPlayback()
        }
    }

    private func scrollReader(proxy: ScrollViewProxy, script: TeleprompterScript, cursor: Int) {
        guard !script.tokens.isEmpty else { return }
        let clamped = max(0, min(cursor, script.tokens.count - 1))
        let blockID = script.tokens[clamped].blockIndex
        withAnimation(.easeOut(duration: 0.22)) {
            proxy.scrollTo("tp-tok-\(clamped)", anchor: UnitPoint(x: 0.5, y: 0.28))
        }
        _ = blockID
    }

    private func errorBanner(_ errorMsg: String) -> some View {
        let needsSpeechSettings = errorMsg.localizedCaseInsensitiveContains("Speech Recognition")
        let needsMicSettings = errorMsg.localizedCaseInsensitiveContains("Microphone")
        let needsPrivacyAction = needsSpeechSettings || needsMicSettings

        return HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10.5))
                .foregroundStyle(StudioTheme.accentAmber)
            Text(errorMsg)
                .font(.system(size: 11))
                .foregroundStyle(StudioTheme.inkPrimary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if needsPrivacyAction {
                Button(t("Mở Cài đặt", "Open Settings")) {
                    let pane = needsSpeechSettings ? "Privacy_SpeechRecognition" : "Privacy_Microphone"
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            Button {
                viewModel.teleprompterError = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(StudioTheme.inkMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(hex: 0x3A2410, alpha: 0.72))
    }

    private func handleDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }) else {
            return false
        }
        let vm = viewModel
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let resolvedURL: URL? = (item as? URL) ?? (item as? Data).flatMap {
                URL(dataRepresentation: $0, relativeTo: nil)
            }
            guard let url = resolvedURL else { return }
            let ext = url.pathExtension.lowercased()
            guard ext == "md" || ext == "markdown" || ext == "txt" else { return }
            Task { @MainActor in
                if vm.importTeleprompterScript(from: url),
                   vm.teleprompterScriptModel.speakableCount > 0 {
                    isEditing = false
                }
            }
        }
        return true
    }

    private func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%d:%02d", mins, secs)
    }
}
