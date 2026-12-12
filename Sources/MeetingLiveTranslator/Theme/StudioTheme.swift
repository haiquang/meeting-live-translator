import SwiftUI
import MeetingCore

enum StudioTheme {
    // Surfaces — Dark Studio Ink
    static let canvasBase = Color(hex: 0x0F1115)       // Primary VI reading surface
    static let canvasRecessed = Color(hex: 0x13161C)   // Quieter EN reference surface
    static let toolbarSurface = Color(hex: 0x161A22)   // Committed header & footer rail
    static let summarySurface = Color(hex: 0x12151B)   // Context summary drawer
    static let controlFill = Color(hex: 0x1E232E)
    static let controlFillSolid = Color(hex: 0x1E232E, alpha: 0.96)
    static let controlFillActive = Color(hex: 0x262D3B)

    static let hairline = Color.white.opacity(0.08)
    static let elevatedBorder = Color.white.opacity(0.16)
    static let rowDivider = Color.white.opacity(0.05)
    static let paneDivider = Color(hex: 0x262C38)

    // Ink hierarchy (WCAG AA+ against dark surfaces)
    static let inkPrimary = Color(hex: 0xF2F4F8)       // VI translation & summary body
    static let inkSecondary = Color(hex: 0xA6B0C3)     // EN reference & secondary labels
    static let inkMuted = Color(hex: 0x7A8499)         // Timestamps & footer metadata

    // Semantic accents
    static let accentTeal = Color(hex: 0x0F766E)       // Primary Start CTA
    static let accentTealBright = Color(hex: 0x14B8A6) // Active control highlight
    static let accentEmerald = Color(hex: 0x10B981)    // Live streaming bar & connected dot
    static let accentCoral = Color(hex: 0xE11D48)      // Stop CTA & recording indicator
    static let accentAmber = Color(hex: 0xF59E0B)      // Reconnecting / warning
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

struct StudioIconButton: View {
    let systemName: String
    let tooltip: String
    var isDisabled: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isDisabled ? StudioTheme.inkMuted.opacity(0.75) : (isHovered ? StudioTheme.inkPrimary : StudioTheme.inkSecondary))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isHovered && !isDisabled ? StudioTheme.controlFillActive : StudioTheme.controlFillSolid)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.35), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovered = $0 }
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }
}

struct StudioIconToggle: View {
    @Binding var isOn: Bool
    let activeIcon: String
    let inactiveIcon: String
    let tooltip: String
    var isDisabled: Bool = false
    var inPill: Bool = false

    @State private var isHovered = false

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Image(systemName: isOn ? activeIcon : inactiveIcon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(
                    isDisabled
                        ? StudioTheme.inkMuted.opacity(0.75)
                        : (isOn ? StudioTheme.accentTealBright : (isHovered ? StudioTheme.inkPrimary : StudioTheme.inkSecondary))
                )
                .frame(width: 28, height: inPill ? 26 : 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(
                            isOn
                                ? StudioTheme.accentTeal.opacity(0.34)
                                : (inPill ? (isHovered && !isDisabled ? StudioTheme.controlFillActive : Color.clear) : StudioTheme.controlFillSolid)
                        )
                )
                .overlay {
                    if !inPill {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(StudioTheme.elevatedBorder, lineWidth: 1)
                    }
                }
                .shadow(color: inPill ? .clear : Color.black.opacity(0.35), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { isHovered = $0 }
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }
}

struct AcousticLevelBars: View {
    let level: Float
    let isRunning: Bool

    private let thresholds: [Float] = [0.02, 0.06, 0.14, 0.25, 0.40]

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<thresholds.count, id: \.self) { idx in
                let active = isRunning && level >= thresholds[idx]
                let barHeight = CGFloat(4 + (idx % 3) * 3 + (idx == 2 ? 2 : 0))
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(active ? StudioTheme.accentEmerald : StudioTheme.inkMuted.opacity(0.42))
                    .frame(width: 2.5, height: active ? max(barHeight, CGFloat(min(14, 5 + Int(level * 22)))) : 4)
                    .animation(.easeOut(duration: 0.12), value: level)
            }
        }
        .frame(width: 24, height: 14)
    }
}

struct SessionTelemetryView: View {
    @ObservedObject var telemetry: MeetingTelemetryStore
    let isRunning: Bool
    var isPaused: Bool = false
    var compact: Bool = false
    var legibilityShadow: Color = .clear

    var body: some View {
        HStack(spacing: compact ? 6 : 7) {
            Text(SummaryNote.formatSeconds(telemetry.elapsedSeconds))
                .font(.system(size: compact ? 11 : 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(
                    isRunning
                        ? (isPaused ? StudioTheme.accentAmber : StudioTheme.inkPrimary)
                        : StudioTheme.inkMuted
                )
                .shadow(color: legibilityShadow, radius: compact ? 1.5 : 0, y: compact ? 1 : 0)
                .frame(minWidth: compact ? 36 : 42, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)

            AcousticLevelBars(level: telemetry.audioLevel, isRunning: isRunning && !isPaused)
        }
    }
}
