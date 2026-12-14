import SwiftUI
import Combine
import MeetingCore

private struct AnimatedBurst: Identifiable {
    let id: Int
    let text: String
    let revealedAtNs: UInt64
    var opacity: Double
}

@MainActor
private final class SmoothTextDriver: ObservableObject {
    @Published var settledText: String = ""
    @Published var animatedBursts: [AnimatedBurst] = []
    @Published var refinedOpacity: Double = 1.0
    @Published var isSkipping: Bool = true

    private var currentEntryKey: String?
    private var liveText: String = ""
    private var liveIsFinal: Bool = false
    private var liveIsRefined: Bool = false
    private var liveEnabled: Bool = true
    private var onRevealProgress: (() -> Void)?

    private var pacer = SmoothTextPacer()
    private var bursts: [AnimatedBurst] = []
    private var nextBurstID: Int = 1
    private var timerTask: Task<Void, Never>?
    private var settleResetTask: Task<Void, Never>?

    private let fadeDurationNs: Double = 240_000_000.0
    private let maxActiveBursts = 14

    deinit {
        timerTask?.cancel()
        settleResetTask?.cancel()
    }

    func sync(
        entryKey: String,
        text: String,
        isFinal: Bool,
        isRefined: Bool,
        enabled: Bool,
        onRevealProgress: (() -> Void)?
    ) {
        self.onRevealProgress = onRevealProgress

        let entryChanged = currentEntryKey != entryKey
        if entryChanged {
            timerTask?.cancel()
            timerTask = nil
            settleResetTask?.cancel()
            settleResetTask = nil
            currentEntryKey = entryKey
            liveIsRefined = isRefined
            liveText = text
            liveIsFinal = isFinal
            liveEnabled = enabled
            bursts = []
            refinedOpacity = 1.0

            let immediate = !enabled || isFinal
            isSkipping = !enabled
            pacer = SmoothTextPacer(initialText: immediate ? text : "", showImmediately: immediate)
            settledText = immediate ? text : ""
            animatedBursts = []
        }

        if isSkipping != !enabled {
            isSkipping = !enabled
        }

        if !enabled {
            timerTask?.cancel()
            timerTask = nil
            settleResetTask?.cancel()
            settleResetTask = nil
            refinedOpacity = 1.0
            pacer = SmoothTextPacer(initialText: text, showImmediately: true)
            bursts = []
            settledText = text
            animatedBursts = []
            liveText = text
            liveIsFinal = isFinal
            liveIsRefined = isRefined
            liveEnabled = enabled
            return
        }

        let refinedJustCompleted = isRefined && !liveIsRefined
        liveText = text
        liveIsFinal = isFinal
        liveIsRefined = isRefined
        liveEnabled = enabled

        let nowNs = DispatchTime.now().uptimeNanoseconds
        let nowMs = Double(nowNs) / 1_000_000.0
        let prevTarget = pacer.targetText
        let beforeDisplayed = pacer.displayedCharCount
        pacer.syncTarget(text, snap: false, smoothReplace: true, nowMs: nowMs)

        if refinedJustCompleted {
            refinedOpacity = 0.65
            withAnimation(.easeOut(duration: 0.22)) {
                refinedOpacity = 1.0
            }
        }

        if pacer.isCaughtUp && pacer.targetText != prevTarget {
            timerTask?.cancel()
            timerTask = nil
            bursts = []
            settledText = pacer.targetText
            animatedBursts = []
            onRevealProgress?()
            return
        }

        if pacer.isCaughtUp && bursts.isEmpty {
            return
        }

        // Emit the first grapheme immediately at t=0 so Summary/Transcript bullets never show an empty dot
        if beforeDisplayed == 0 && !pacer.isCaughtUp {
            let initialStep = pacer.step(deltaMs: 16.0, isFinal: isFinal)
            if !initialStep.newlyRevealed.isEmpty {
                bursts.append(
                    AnimatedBurst(
                        id: nextBurstID,
                        text: initialStep.newlyRevealed,
                        revealedAtNs: nowNs,
                        opacity: 0.08
                    )
                )
                nextBurstID += 1
                settledText = initialStep.settledText
                animatedBursts = bursts
                onRevealProgress?()
            }
            if initialStep.isCaughtUp && bursts.isEmpty {
                return
            }
        }

        ensureLoopRunning()
    }

    private func ensureLoopRunning() {
        guard timerTask == nil else { return }
        timerTask = Task { @MainActor [weak self] in
            var lastTick = DispatchTime.now().uptimeNanoseconds
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 16_000_000)
                if Task.isCancelled { break }
                guard let self else { break }

                let now = DispatchTime.now().uptimeNanoseconds
                let dtMs = Double(now &- lastTick) / 1_000_000.0
                lastTick = now

                let result = self.pacer.step(deltaMs: dtMs, isFinal: self.liveIsFinal)
                var didAdvance = false

                if !result.newlyRevealed.isEmpty {
                    self.bursts.append(
                        AnimatedBurst(
                            id: self.nextBurstID,
                            text: result.newlyRevealed,
                            revealedAtNs: now,
                            opacity: 0.08
                        )
                    )
                    self.nextBurstID += 1
                    didAdvance = true
                }

                // Update real 60fps per-word ease-out opacities and graduate finished bursts
                var activeLen = 0
                var remaining: [AnimatedBurst] = []
                remaining.reserveCapacity(self.bursts.count)

                for var burst in self.bursts {
                    let age = Double(now &- burst.revealedAtNs)
                    let progress = min(1.0, age / self.fadeDurationNs)
                    if progress >= 1.0 && remaining.isEmpty {
                        continue
                    }
                    let eased = 1.0 - pow(1.0 - progress, 3.0)
                    burst.opacity = 0.08 + 0.92 * eased
                    activeLen += burst.text.count
                    remaining.append(burst)
                }

                while remaining.count > self.maxActiveBursts {
                    let removed = remaining.removeFirst()
                    activeLen -= removed.text.count
                }

                self.bursts = remaining
                let full = self.pacer.displayedText
                let settledCount = max(0, full.count - activeLen)
                self.settledText = settledCount > 0 ? String(full.prefix(settledCount)) : ""
                self.animatedBursts = remaining

                if didAdvance {
                    self.onRevealProgress?()
                }

                if self.pacer.isCaughtUp && self.bursts.isEmpty {
                    self.settledText = self.pacer.targetText
                    self.animatedBursts = []
                    break
                }
            }
            self?.timerTask = nil
        }
    }
}

struct SmoothStreamingTextView: View {
    let entryKey: String
    let text: String
    let isFinal: Bool
    var isRefined: Bool = false
    let enabled: Bool
    let font: Font
    var lineSpacing: CGFloat = 3.5
    var foregroundColor: Color
    var shadowColor: Color = .clear
    var shadowRadius: CGFloat = 0
    var isSelectable: Bool = true
    var onRevealProgress: (() -> Void)? = nil

    @StateObject private var driver = SmoothTextDriver()

    init(
        entryKey: String,
        text: String,
        isFinal: Bool,
        isRefined: Bool = false,
        enabled: Bool,
        font: Font,
        lineSpacing: CGFloat = 3.5,
        foregroundColor: Color,
        shadowColor: Color = .clear,
        shadowRadius: CGFloat = 0,
        isSelectable: Bool = true,
        onRevealProgress: (() -> Void)? = nil
    ) {
        self.entryKey = entryKey
        self.text = text
        self.isFinal = isFinal
        self.isRefined = isRefined
        self.enabled = enabled
        self.font = font
        self.lineSpacing = lineSpacing
        self.foregroundColor = foregroundColor
        self.shadowColor = shadowColor
        self.shadowRadius = shadowRadius
        self.isSelectable = isSelectable
        self.onRevealProgress = onRevealProgress
    }

    init(
        entryID: UUID,
        text: String,
        isFinal: Bool,
        isRefined: Bool = false,
        enabled: Bool,
        font: Font,
        lineSpacing: CGFloat = 3.5,
        foregroundColor: Color,
        shadowColor: Color = .clear,
        shadowRadius: CGFloat = 0,
        isSelectable: Bool = true,
        onRevealProgress: (() -> Void)? = nil
    ) {
        self.init(
            entryKey: entryID.uuidString,
            text: text,
            isFinal: isFinal,
            isRefined: isRefined,
            enabled: enabled,
            font: font,
            lineSpacing: lineSpacing,
            foregroundColor: foregroundColor,
            shadowColor: shadowColor,
            shadowRadius: shadowRadius,
            isSelectable: isSelectable,
            onRevealProgress: onRevealProgress
        )
    }

    var body: some View {
        renderedText
            .font(font)
            .lineSpacing(lineSpacing)
            .shadow(color: shadowColor, radius: shadowRadius, y: shadowRadius > 0 ? 1 : 0)
            .opacity(enabled ? driver.refinedOpacity : 1.0)
            .modifier(SelectableTextModifier(isSelectable: isSelectable))
            .onAppear { syncDriver() }
            .onChange(of: entryKey) { syncDriver() }
            .onChange(of: text) { syncDriver() }
            .onChange(of: isFinal) { syncDriver() }
            .onChange(of: isRefined) { syncDriver() }
            .onChange(of: enabled) { syncDriver() }
    }

    private func syncDriver() {
        driver.sync(
            entryKey: entryKey,
            text: text,
            isFinal: isFinal,
            isRefined: isRefined,
            enabled: enabled,
            onRevealProgress: onRevealProgress
        )
    }

    private var renderedText: Text {
        if !enabled || driver.isSkipping {
            return Text(text).foregroundColor(foregroundColor)
        }
        var composed = Text(driver.settledText).foregroundColor(foregroundColor)
        for burst in driver.animatedBursts {
            composed = composed + Text(burst.text).foregroundColor(foregroundColor.opacity(burst.opacity))
        }
        return composed
    }
}

private struct SelectableTextModifier: ViewModifier {
    let isSelectable: Bool

    func body(content: Content) -> some View {
        if isSelectable {
            content.textSelection(.enabled)
        } else {
            content
        }
    }
}
