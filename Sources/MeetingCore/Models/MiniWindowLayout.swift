import Foundation

public enum MiniModeTab: String, CaseIterable, Sendable {
    case translation
    case original
    case summary
    case questions
    case teleprompter

    public var isExpandedPanel: Bool {
        self == .questions || self == .teleprompter
    }

    public var defaultHeight: Double {
        isExpandedPanel ? Self.defaultExpandedHeight : Self.defaultCompactHeight
    }

    public var minHeight: Double {
        isExpandedPanel ? 180 : 70
    }

    public static let minWidth: Double = 560
    public static let defaultCompactHeight: Double = 84
    public static let defaultExpandedHeight: Double = 260
}

public struct MiniWindowRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2.0 }
    public var midY: Double { y + height / 2.0 }
}

public enum MiniWindowLayoutCalculator {
    public static func computeInitialFrame(
        visibleFrame: MiniWindowRect,
        isExpanded: Bool,
        savedCompactFrame: MiniWindowRect?,
        savedExpandedWidth: Double?,
        savedExpandedHeight: Double?
    ) -> MiniWindowRect {
        let defaultWidth = min(820.0, max(620.0, visibleFrame.width - 120.0))

        let width: Double
        let height: Double
        var x: Double
        var y: Double

        if isExpanded {
            let maxAllowedHeight = max(180.0, visibleFrame.height - 40.0)
            height = clamp(
                savedExpandedHeight ?? MiniModeTab.defaultExpandedHeight,
                min: 180.0,
                max: maxAllowedHeight
            )
            let desiredWidth = savedExpandedWidth ?? savedCompactFrame?.width ?? defaultWidth
            width = clamp(
                desiredWidth,
                min: min(MiniModeTab.minWidth, visibleFrame.width),
                max: max(MiniModeTab.minWidth, visibleFrame.width)
            )
            if let compact = savedCompactFrame {
                x = compact.x
                if compact.midY > visibleFrame.midY {
                    y = compact.maxY - height
                } else {
                    y = compact.minY
                }
            } else {
                x = visibleFrame.midX - width / 2.0
                y = visibleFrame.minY + 28.0
            }
        } else {
            if let compact = savedCompactFrame {
                width = clamp(
                    compact.width,
                    min: min(MiniModeTab.minWidth, visibleFrame.width),
                    max: max(MiniModeTab.minWidth, visibleFrame.width)
                )
                height = clamp(compact.height, min: 70.0, max: 140.0)
                x = compact.x
                y = compact.y
            } else {
                width = clamp(
                    defaultWidth,
                    min: min(MiniModeTab.minWidth, visibleFrame.width),
                    max: max(MiniModeTab.minWidth, visibleFrame.width)
                )
                height = MiniModeTab.defaultCompactHeight
                x = visibleFrame.midX - width / 2.0
                y = visibleFrame.minY + 28.0
            }
        }

        return clampRect(
            MiniWindowRect(x: x, y: y, width: width, height: height),
            inside: visibleFrame
        )
    }

    public static func computeTabTransitionFrame(
        currentFrame: MiniWindowRect,
        visibleFrame: MiniWindowRect,
        targetExpanded: Bool,
        savedCompactHeight: Double?,
        savedExpandedHeight: Double?
    ) -> MiniWindowRect {
        let width = clamp(
            currentFrame.width,
            min: min(MiniModeTab.minWidth, visibleFrame.width),
            max: max(MiniModeTab.minWidth, visibleFrame.width)
        )

        let targetHeight: Double
        if targetExpanded {
            let maxAllowedHeight = max(180.0, visibleFrame.height - 40.0)
            targetHeight = clamp(
                savedExpandedHeight ?? MiniModeTab.defaultExpandedHeight,
                min: 180.0,
                max: maxAllowedHeight
            )
        } else {
            targetHeight = clamp(
                savedCompactHeight ?? MiniModeTab.defaultCompactHeight,
                min: 70.0,
                max: 140.0
            )
        }

        let newY: Double
        if currentFrame.midY > visibleFrame.midY {
            newY = currentFrame.maxY - targetHeight
        } else {
            newY = currentFrame.minY
        }

        return clampRect(
            MiniWindowRect(x: currentFrame.x, y: newY, width: width, height: targetHeight),
            inside: visibleFrame
        )
    }

    private static func clampRect(_ rect: MiniWindowRect, inside visibleFrame: MiniWindowRect) -> MiniWindowRect {
        let minX = visibleFrame.minX
        let maxX = max(minX, visibleFrame.maxX - rect.width)
        let minY = visibleFrame.minY
        let maxY = max(minY, visibleFrame.maxY - rect.height)
        return MiniWindowRect(
            x: clamp(rect.x, min: minX, max: maxX),
            y: clamp(rect.y, min: minY, max: maxY),
            width: rect.width,
            height: rect.height
        )
    }

    private static func clamp(_ value: Double, min minVal: Double, max maxVal: Double) -> Double {
        Swift.min(maxVal, Swift.max(minVal, value))
    }
}
