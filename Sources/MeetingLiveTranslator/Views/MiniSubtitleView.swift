import SwiftUI
import MeetingCore

struct MiniSubtitleView: View {
    @ObservedObject var viewModel: MeetingSessionViewModel
    @ObservedObject var settings: AppSettings
    @Binding var isMiniMode: Bool

    private var bgAlpha: Double { settings.miniOpacity }
    private var isTransparent: Bool { bgAlpha < 0.99 }
    private var textShadow: Color { isTransparent ? Color.black.opacity(0.65) : .clear }
    private var lang: AppLanguage { settings.appLanguage }
    private func t(_ vi: String, _ en: String) -> String { lang.text(vi, en) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerBar

            VStack(alignment: .leading, spacing: 6) {
                if settings.enableLiveTranslation && settings.miniShowEnglish,
                   let latestEN = viewModel.enEntries.last?.text,
                   !latestEN.isEmpty {
                    HStack(alignment: .top, spacing: 7) {
                        Text(settings.targetLanguageCode.lowercased().hasPrefix("en") ? t("GỐC", "ORIG") : "EN")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(Color(hex: 0x222834, alpha: 0.96))
                            )
                            .fixedSize()
                            .padding(.top, 1)

                        Text(latestEN)
                            .font(.system(size: 12))
                            .foregroundStyle(StudioTheme.inkSecondary)
                            .shadow(color: textShadow, radius: 1.5, y: 1)
                            .lineLimit(2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(StudioTheme.canvasRecessed.opacity(min(0.95, bgAlpha + 0.14)))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline, lineWidth: 1)
                    )
                }

                viPrimaryBlock
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                StudioTheme.canvasBase.opacity(bgAlpha)
                if isTransparent {
                    Rectangle().fill(.ultraThinMaterial).opacity(0.45)
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .stroke(isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline, lineWidth: 1)
        )
        .preferredColorScheme(.dark)
    }

    private var headerBar: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(viewModel.isRunning ? StudioTheme.accentCoral : StudioTheme.inkMuted.opacity(0.6))
                .frame(width: 7, height: 7)

            Text(formatElapsed(viewModel.elapsedSeconds))
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(viewModel.isRunning ? StudioTheme.inkPrimary : StudioTheme.inkMuted)
                .shadow(color: textShadow, radius: 1.5, y: 1)
                .frame(width: 38, alignment: .leading)

            AcousticLevelBars(level: viewModel.audioLevel, isRunning: viewModel.isRunning)

            Button {
                viewModel.toggleStartStop()
            } label: {
                Image(systemName: viewModel.isRunning ? "stop.fill" : "play.fill")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(viewModel.isRunning ? StudioTheme.accentCoral : StudioTheme.accentTeal)
                    )
                    .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .help(viewModel.isRunning ? t("Dừng dịch", "Stop") : t("Bắt đầu dịch", "Start"))

            Spacer(minLength: 6)

            Button {
                settings.miniShowEnglish.toggle()
            } label: {
                Text("EN")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .foregroundStyle(settings.miniShowEnglish ? StudioTheme.accentTealBright : StudioTheme.inkSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(settings.miniShowEnglish ? Color(hex: 0x113334, alpha: 0.95) : StudioTheme.controlFillSolid)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(t("Hiện/ẩn ô transcript gốc phía trên", "Show/hide original transcript row above"))

            StudioIconToggle(
                isOn: $settings.hideFromScreenShare,
                activeIcon: "eye.slash.fill",
                inactiveIcon: "eye",
                tooltip: t("Ẩn khỏi chia sẻ màn hình (cũng ẩn khi chụp ảnh màn hình)", "Hide from screen share (also hides from macOS screenshots)")
            )

            Button {
                isMiniMode = false
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "pip.exit")
                        .font(.system(size: 11, weight: .medium))
                    Text("Full")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(StudioTheme.inkPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(StudioTheme.controlFillSolid)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help(t("Mở rộng về giao diện đầy đủ (⌘⇧M)", "Expand to Full Mode (⌘⇧M)"))
        }
    }

    private var viPrimaryBlock: some View {
        let showingOriginalOnly = !settings.enableLiveTranslation
        let latestEntry = showingOriginalOnly ? viewModel.enEntries.last : viewModel.viEntries.last
        let latestText = latestEntry?.text
        return HStack(alignment: .top, spacing: 7) {
            VStack(spacing: 3) {
                Text(showingOriginalOnly ? t("GỐC", "ORIG") : TargetLanguage.shortBadge(for: settings.targetLanguageCode))
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(showingOriginalOnly ? StudioTheme.inkSecondary : StudioTheme.accentTealBright)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(showingOriginalOnly ? Color(hex: 0x222834, alpha: 0.96) : Color(hex: 0x113334, alpha: 0.96))
                    )
                    .fixedSize()

                if !showingOriginalOnly, let latestEntry, latestEntry.isFinal {
                    if latestEntry.isRefined {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(StudioTheme.accentTealBright)
                    } else if settings.enableContextRefiner {
                        Text(t("Nháp", "Draft"))
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(StudioTheme.inkMuted)
                    }
                }
            }
            .padding(.top, 2)

            if let latestText, !latestText.isEmpty {
                Text(latestText)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(StudioTheme.inkPrimary)
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .lineLimit(3)
                    .lineSpacing(2.5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(viewModel.isRunning ? t("Đang nghe cuộc họp...", "Listening to meeting...") : t("Nhấn ▶ để bắt đầu.", "Press ▶ to start."))
                    .font(.system(size: 13.5))
                    .foregroundStyle(StudioTheme.inkMuted)
                    .shadow(color: textShadow, radius: 1.5, y: 1)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(StudioTheme.canvasBase.opacity(min(0.96, bgAlpha + 0.16)))
        )
        .overlay(alignment: .leading) {
            if viewModel.isRunning {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(StudioTheme.accentEmerald)
                    .frame(width: 2.5)
                    .padding(.vertical, 4)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isTransparent ? StudioTheme.elevatedBorder : StudioTheme.hairline, lineWidth: 1)
        )
    }

    private func formatElapsed(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
