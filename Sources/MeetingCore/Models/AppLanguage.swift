import Foundation

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case vietnamese = "vi"
    case english = "en"
    case chineseSimplified = "zh-Hans"
    case japanese = "ja"
    case korean = "ko"
    case french = "fr"
    case spanish = "es"
    case german = "de"
    case system = "system"

    public var id: String { rawValue }

    public static let defaultCode = "vi"

    public static func from(code: String) -> AppLanguage {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self.allCases.first { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame } ?? .vietnamese
    }

    public var resolved: AppLanguage {
        switch self {
        case .system:
            if let preferred = Locale.preferredLanguages.first?.lowercased() {
                if preferred.hasPrefix("vi") { return .vietnamese }
                if preferred.hasPrefix("zh") { return .chineseSimplified }
                if preferred.hasPrefix("ja") { return .japanese }
                if preferred.hasPrefix("ko") { return .korean }
                if preferred.hasPrefix("fr") { return .french }
                if preferred.hasPrefix("es") { return .spanish }
                if preferred.hasPrefix("de") { return .german }
            }
            return .english
        default:
            return self
        }
    }

    public var resolvedCode: String {
        resolved.rawValue
    }

    public var isVietnamese: Bool {
        resolved == .vietnamese
    }

    public func text(_ vi: String, _ en: String) -> String {
        let target = resolved
        if target == .vietnamese {
            return vi
        }
        if target == .english {
            return en
        }
        return AppLocalizationCatalog.translate(en: en, to: target) ?? en
    }

    public func format(_ viTemplate: String, _ enTemplate: String, _ args: String...) -> String {
        var result = text(viTemplate, enTemplate)
        for (index, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(index)}", with: arg)
        }
        return result
    }

    public func displayName(in uiLanguage: AppLanguage) -> String {
        switch self {
        case .vietnamese:
            return "Tiếng Việt"
        case .english:
            return "English"
        case .chineseSimplified:
            return "中文 (简体)"
        case .japanese:
            return "日本語"
        case .korean:
            return "한국어"
        case .french:
            return "Français"
        case .spanish:
            return "Español"
        case .german:
            return "Deutsch"
        case .system:
            return uiLanguage.text("Theo hệ thống (macOS)", "System Default (macOS)")
        }
    }
}
