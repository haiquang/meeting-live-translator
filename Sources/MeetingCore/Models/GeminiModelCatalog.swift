import Foundation

public struct GeminiModelOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let badge: String
    public let isDefault: Bool

    public init(id: String, name: String, badge: String, isDefault: Bool) {
        self.id = id
        self.name = name
        self.badge = badge
        self.isDefault = isDefault
    }

    public func label(in lang: AppLanguage) -> String {
        if isDefault {
            let def = lang.text("Mặc định", "Default")
            return badge.isEmpty ? "\(name) (\(def))" : "\(name) (\(def) · \(badge))"
        }
        return badge.isEmpty ? name : "\(name) (\(badge))"
    }
}

public enum GeminiModelCatalog {
    public static let customSelectionTag = "__custom__"
    public static let defaultTranslateModel = "models/gemini-4-live-translate"
    public static let defaultSummaryModel = "models/gemini-4-live"
    public static let defaultMinutesModel = "gemini-4-hydrogen"

    public static let translateModels: [GeminiModelOption] = [
        GeminiModelOption(
            id: "models/gemini-4-live-translate",
            name: "Gemini 4 Live Translate",
            badge: "20K TPM",
            isDefault: true
        ),
        GeminiModelOption(
            id: "models/gemini-4-live",
            name: "Gemini 4 Live",
            badge: "65K TPM",
            isDefault: false
        ),
        GeminiModelOption(
            id: "models/gemini-2.5-flash-native-audio-preview-12-2025",
            name: "Gemini 2.5 Flash Native Audio",
            badge: "Live API",
            isDefault: false
        ),
        GeminiModelOption(
            id: "models/gemini-2.0-flash-live-001",
            name: "Gemini 2.0 Flash Live",
            badge: "Live API",
            isDefault: false
        )
    ]

    public static let summaryModels: [GeminiModelOption] = [
        GeminiModelOption(
            id: "models/gemini-4-live",
            name: "Gemini 4 Live",
            badge: "65K TPM",
            isDefault: true
        ),
        GeminiModelOption(
            id: "models/gemini-4-live-translate",
            name: "Gemini 4 Live Translate",
            badge: "20K TPM",
            isDefault: false
        ),
        GeminiModelOption(
            id: "models/gemini-2.5-flash-native-audio-preview-12-2025",
            name: "Gemini 2.5 Flash Native Audio",
            badge: "Live API",
            isDefault: false
        ),
        GeminiModelOption(
            id: "models/gemini-2.0-flash-live-001",
            name: "Gemini 2.0 Flash Live",
            badge: "Live API",
            isDefault: false
        )
    ]

    public static let minutesModels: [GeminiModelOption] = [
        GeminiModelOption(
            id: "gemini-4-hydrogen",
            name: "Gemini 4 Hydrogen",
            badge: "",
            isDefault: true
        ),
        GeminiModelOption(
            id: "gemini-3.8-flash",
            name: "Gemini 3.8 Flash",
            badge: "",
            isDefault: false
        ),
        GeminiModelOption(
            id: "gemma-4-31b-it",
            name: "Gemma 4 31B",
            badge: "",
            isDefault: false
        ),
        GeminiModelOption(
            id: "gemini-2.5-pro",
            name: "Gemini 2.5 Pro",
            badge: "",
            isDefault: false
        ),
        GeminiModelOption(
            id: "gemini-2.5-flash",
            name: "Gemini 2.5 Flash",
            badge: "",
            isDefault: false
        )
    ]

    public static func matchingPresetID(for value: String, in options: [GeminiModelOption]) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalizedTarget = normalizedBareModelID(trimmed)
        return options.first { normalizedBareModelID($0.id) == normalizedTarget }?.id
    }

    private static func normalizedBareModelID(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("models/") {
            return String(lower.dropFirst("models/".count))
        }
        return lower
    }
}
