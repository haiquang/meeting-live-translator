import Foundation
import Combine

public final class AppSettings: ObservableObject {
    private enum Keys {
        static let apiKey = "mlt.apiKey"
        static let appLanguageCode = "mlt.appLanguageCode"
        static let targetLanguageCode = "mlt.targetLanguageCode"
        static let translationDomainID = "mlt.translationDomainID"
        static let translateModel = "mlt.translateModel"
        static let summaryModel = "mlt.summaryModel"
        static let minutesModel = "mlt.minutesModel"
        static let summaryIntervalSeconds = "mlt.summaryIntervalSeconds"
        static let glossaryContext = "mlt.glossaryContext"
        static let enableSilenceGate = "mlt.enableSilenceGate"
        static let captureMicrophone = "mlt.captureMicrophone"
        static let fullModeAlwaysOnTop = "mlt.fullModeAlwaysOnTop"
        static let hideFromScreenShare = "mlt.hideFromScreenShare"
        static let miniShowEnglish = "mlt.miniShowEnglish"
        static let miniOpacity = "mlt.miniOpacity"
        static let fullModeOpacity = "mlt.fullModeOpacity"
        static let enableContextRefiner = "mlt.enableContextRefiner"
        static let enableLiveTranslation = "mlt.enableLiveTranslation"
        static let enableAutoSave = "mlt.enableAutoSave"
        static let autoSaveDirectoryPath = "mlt.autoSaveDirectoryPath"
        static let enableSmoothStreaming = "mlt.enableSmoothStreaming"
        static let filterOffTopicChatter = "mlt.filterOffTopicChatter"
        static let enableGoogleDriveSync = "mlt.enableGoogleDriveSync"
        static let googleDriveClientID = "mlt.googleDriveClientID"
        static let googleDriveClientSecret = "mlt.googleDriveClientSecret"
        static let googleDriveRootFolderName = "mlt.googleDriveRootFolderName"
        static let googleDriveRootFolderID = "mlt.googleDriveRootFolderID"
        static let googleDriveUseFullScope = "mlt.googleDriveUseFullScope"
        static let googleDriveSyncDocx = "mlt.googleDriveSyncDocx"
        static let googleDriveSyncPdf = "mlt.googleDriveSyncPdf"
        static let googleDriveSyncMarkdown = "mlt.googleDriveSyncMarkdown"
        static let teleprompterScript = "mlt.teleprompterScript"
        static let teleprompterWPM = "mlt.teleprompterWPM"
        static let teleprompterFontSize = "mlt.teleprompterFontSize"
        static let teleprompterSpeechLocale = "mlt.teleprompterSpeechLocale"
        static let teleprompterVoiceEngine = "mlt.teleprompterVoiceEngine"
    }

    private let defaults: UserDefaults

    @Published public var apiKey: String {
        didSet { defaults.set(apiKey, forKey: Keys.apiKey) }
    }

    @Published public var appLanguageCode: String {
        didSet { defaults.set(appLanguageCode, forKey: Keys.appLanguageCode) }
    }

    @Published public var targetLanguageCode: String {
        didSet { defaults.set(targetLanguageCode, forKey: Keys.targetLanguageCode) }
    }

    @Published public var translationDomainID: String {
        didSet { defaults.set(translationDomainID, forKey: Keys.translationDomainID) }
    }

    @Published public var translateModel: String {
        didSet { defaults.set(translateModel, forKey: Keys.translateModel) }
    }

    @Published public var summaryModel: String {
        didSet { defaults.set(summaryModel, forKey: Keys.summaryModel) }
    }

    @Published public var minutesModel: String {
        didSet { defaults.set(minutesModel, forKey: Keys.minutesModel) }
    }

    @Published public var summaryIntervalSeconds: Double {
        didSet { defaults.set(summaryIntervalSeconds, forKey: Keys.summaryIntervalSeconds) }
    }

    @Published public var glossaryContext: String {
        didSet { defaults.set(glossaryContext, forKey: Keys.glossaryContext) }
    }

    @Published public var enableSilenceGate: Bool {
        didSet { defaults.set(enableSilenceGate, forKey: Keys.enableSilenceGate) }
    }

    @Published public var captureMicrophone: Bool {
        didSet { defaults.set(captureMicrophone, forKey: Keys.captureMicrophone) }
    }

    @Published public var fullModeAlwaysOnTop: Bool {
        didSet { defaults.set(fullModeAlwaysOnTop, forKey: Keys.fullModeAlwaysOnTop) }
    }

    @Published public var hideFromScreenShare: Bool {
        didSet { defaults.set(hideFromScreenShare, forKey: Keys.hideFromScreenShare) }
    }

    @Published public var miniShowEnglish: Bool {
        didSet { defaults.set(miniShowEnglish, forKey: Keys.miniShowEnglish) }
    }

    @Published public var miniOpacity: Double {
        didSet { defaults.set(miniOpacity, forKey: Keys.miniOpacity) }
    }

    @Published public var fullModeOpacity: Double {
        didSet { defaults.set(fullModeOpacity, forKey: Keys.fullModeOpacity) }
    }

    @Published public var enableContextRefiner: Bool {
        didSet { defaults.set(enableContextRefiner, forKey: Keys.enableContextRefiner) }
    }

    @Published public var enableLiveTranslation: Bool {
        didSet { defaults.set(enableLiveTranslation, forKey: Keys.enableLiveTranslation) }
    }

    @Published public var enableAutoSave: Bool {
        didSet { defaults.set(enableAutoSave, forKey: Keys.enableAutoSave) }
    }

    @Published public var autoSaveDirectoryPath: String {
        didSet { defaults.set(autoSaveDirectoryPath, forKey: Keys.autoSaveDirectoryPath) }
    }

    @Published public var enableSmoothStreaming: Bool {
        didSet { defaults.set(enableSmoothStreaming, forKey: Keys.enableSmoothStreaming) }
    }

    @Published public var filterOffTopicChatter: Bool {
        didSet { defaults.set(filterOffTopicChatter, forKey: Keys.filterOffTopicChatter) }
    }

    @Published public var enableGoogleDriveSync: Bool {
        didSet { defaults.set(enableGoogleDriveSync, forKey: Keys.enableGoogleDriveSync) }
    }

    @Published public var googleDriveClientID: String {
        didSet { defaults.set(googleDriveClientID, forKey: Keys.googleDriveClientID) }
    }

    @Published public var googleDriveClientSecret: String {
        didSet { defaults.set(googleDriveClientSecret, forKey: Keys.googleDriveClientSecret) }
    }

    @Published public var googleDriveRootFolderName: String {
        didSet { defaults.set(googleDriveRootFolderName, forKey: Keys.googleDriveRootFolderName) }
    }

    @Published public var googleDriveRootFolderID: String {
        didSet { defaults.set(googleDriveRootFolderID, forKey: Keys.googleDriveRootFolderID) }
    }

    @Published public var googleDriveUseFullScope: Bool {
        didSet { defaults.set(googleDriveUseFullScope, forKey: Keys.googleDriveUseFullScope) }
    }

    @Published public var googleDriveSyncDocx: Bool {
        didSet { defaults.set(googleDriveSyncDocx, forKey: Keys.googleDriveSyncDocx) }
    }

    @Published public var googleDriveSyncPdf: Bool {
        didSet { defaults.set(googleDriveSyncPdf, forKey: Keys.googleDriveSyncPdf) }
    }

    @Published public var googleDriveSyncMarkdown: Bool {
        didSet { defaults.set(googleDriveSyncMarkdown, forKey: Keys.googleDriveSyncMarkdown) }
    }

    @Published public var teleprompterScript: String {
        didSet { defaults.set(teleprompterScript, forKey: Keys.teleprompterScript) }
    }

    @Published public var teleprompterWPM: Int {
        didSet {
            let clamped = min(300, max(60, teleprompterWPM))
            if clamped != teleprompterWPM {
                teleprompterWPM = clamped
                return
            }
            defaults.set(teleprompterWPM, forKey: Keys.teleprompterWPM)
        }
    }

    @Published public var teleprompterFontSize: Double {
        didSet {
            let clamped = min(26.0, max(12.0, teleprompterFontSize))
            if abs(clamped - teleprompterFontSize) > 0.001 {
                teleprompterFontSize = clamped
                return
            }
            defaults.set(teleprompterFontSize, forKey: Keys.teleprompterFontSize)
        }
    }

    @Published public var teleprompterSpeechLocale: String {
        didSet { defaults.set(teleprompterSpeechLocale, forKey: Keys.teleprompterSpeechLocale) }
    }

    @Published public var teleprompterVoiceEngine: String {
        didSet { defaults.set(teleprompterVoiceEngine, forKey: Keys.teleprompterVoiceEngine) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedKey = defaults.string(forKey: Keys.apiKey) ?? ""
        if storedKey.isEmpty, let envKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !envKey.isEmpty {
            self.apiKey = envKey
        } else {
            self.apiKey = storedKey
        }

        let storedAppLanguage = defaults.string(forKey: Keys.appLanguageCode)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.appLanguageCode = storedAppLanguage.isEmpty ? AppLanguage.defaultCode : AppLanguage.from(code: storedAppLanguage).rawValue

        self.targetLanguageCode = defaults.string(forKey: Keys.targetLanguageCode) ?? "vi"
        let storedDomainID = defaults.string(forKey: Keys.translationDomainID)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.translationDomainID = storedDomainID.isEmpty ? TranslationDomain.defaultID : storedDomainID
        self.translateModel = defaults.string(forKey: Keys.translateModel) ?? "models/gemini-4-live-translate"
        self.summaryModel = defaults.string(forKey: Keys.summaryModel) ?? "models/gemini-4-live"
        let storedMinutesModel = defaults.string(forKey: Keys.minutesModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.minutesModel = storedMinutesModel.isEmpty ? "gemini-4-hydrogen" : storedMinutesModel

        let savedInterval = defaults.double(forKey: Keys.summaryIntervalSeconds)
        self.summaryIntervalSeconds = savedInterval > 0 ? savedInterval : 30.0

        self.glossaryContext = defaults.string(forKey: Keys.glossaryContext) ?? ""

        if defaults.object(forKey: Keys.enableSilenceGate) == nil {
            self.enableSilenceGate = true
        } else {
            self.enableSilenceGate = defaults.bool(forKey: Keys.enableSilenceGate)
        }

        self.captureMicrophone = defaults.bool(forKey: Keys.captureMicrophone)

        if defaults.object(forKey: Keys.fullModeAlwaysOnTop) == nil {
            self.fullModeAlwaysOnTop = false
        } else {
            self.fullModeAlwaysOnTop = defaults.bool(forKey: Keys.fullModeAlwaysOnTop)
        }

        if defaults.object(forKey: Keys.hideFromScreenShare) == nil {
            self.hideFromScreenShare = true
        } else {
            self.hideFromScreenShare = defaults.bool(forKey: Keys.hideFromScreenShare)
        }

        if defaults.object(forKey: Keys.miniShowEnglish) == nil {
            self.miniShowEnglish = true
        } else {
            self.miniShowEnglish = defaults.bool(forKey: Keys.miniShowEnglish)
        }

        let savedOpacity = defaults.double(forKey: Keys.miniOpacity)
        self.miniOpacity = savedOpacity >= 0.25 ? savedOpacity : 0.92

        let savedFullOpacity = defaults.double(forKey: Keys.fullModeOpacity)
        self.fullModeOpacity = savedFullOpacity >= 0.5 ? savedFullOpacity : 1.0

        if defaults.object(forKey: Keys.enableContextRefiner) == nil {
            self.enableContextRefiner = false
        } else {
            self.enableContextRefiner = defaults.bool(forKey: Keys.enableContextRefiner)
        }

        if defaults.object(forKey: Keys.enableLiveTranslation) == nil {
            self.enableLiveTranslation = true
        } else {
            self.enableLiveTranslation = defaults.bool(forKey: Keys.enableLiveTranslation)
        }

        if defaults.object(forKey: Keys.enableAutoSave) == nil {
            self.enableAutoSave = true
        } else {
            self.enableAutoSave = defaults.bool(forKey: Keys.enableAutoSave)
        }

        let storedAutoSaveDir = defaults.string(forKey: Keys.autoSaveDirectoryPath)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.autoSaveDirectoryPath = storedAutoSaveDir.isEmpty ? MeetingAutoSaveStore.defaultDirectoryPath : storedAutoSaveDir

        if defaults.object(forKey: Keys.enableSmoothStreaming) == nil {
            self.enableSmoothStreaming = true
        } else {
            self.enableSmoothStreaming = defaults.bool(forKey: Keys.enableSmoothStreaming)
        }

        self.filterOffTopicChatter = defaults.bool(forKey: Keys.filterOffTopicChatter)

        self.enableGoogleDriveSync = defaults.bool(forKey: Keys.enableGoogleDriveSync)
        self.googleDriveClientID = defaults.string(forKey: Keys.googleDriveClientID) ?? ""
        self.googleDriveClientSecret = defaults.string(forKey: Keys.googleDriveClientSecret) ?? ""
        let storedDriveRoot = defaults.string(forKey: Keys.googleDriveRootFolderName)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.googleDriveRootFolderName = storedDriveRoot.isEmpty ? "Summary" : storedDriveRoot
        self.googleDriveRootFolderID = defaults.string(forKey: Keys.googleDriveRootFolderID) ?? ""
        self.googleDriveUseFullScope = defaults.bool(forKey: Keys.googleDriveUseFullScope)

        if defaults.object(forKey: Keys.googleDriveSyncDocx) == nil {
            self.googleDriveSyncDocx = true
        } else {
            self.googleDriveSyncDocx = defaults.bool(forKey: Keys.googleDriveSyncDocx)
        }
        self.googleDriveSyncPdf = defaults.bool(forKey: Keys.googleDriveSyncPdf)
        self.googleDriveSyncMarkdown = defaults.bool(forKey: Keys.googleDriveSyncMarkdown)

        self.teleprompterScript = defaults.string(forKey: Keys.teleprompterScript) ?? ""
        let savedWPM = defaults.object(forKey: Keys.teleprompterWPM) != nil ? defaults.integer(forKey: Keys.teleprompterWPM) : 140
        self.teleprompterWPM = min(300, max(60, savedWPM))
        let savedTpFont = defaults.object(forKey: Keys.teleprompterFontSize) != nil ? defaults.double(forKey: Keys.teleprompterFontSize) : 16.0
        self.teleprompterFontSize = min(26.0, max(12.0, savedTpFont))
        let savedLocale = defaults.string(forKey: Keys.teleprompterSpeechLocale)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.teleprompterSpeechLocale = savedLocale.isEmpty ? "vi-VN" : savedLocale
        let savedVoiceEngine = defaults.string(forKey: Keys.teleprompterVoiceEngine)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.teleprompterVoiceEngine = savedVoiceEngine == "gemini" ? "gemini" : "apple"
    }

    public var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var appLanguage: AppLanguage {
        get { AppLanguage.from(code: appLanguageCode) }
        set { appLanguageCode = newValue.rawValue }
    }

    public var effectiveSummaryDomainID: String {
        enableLiveTranslation ? translationDomainID : TranslationDomain.defaultID
    }

    public var selectedGoogleDriveMinutesFormats: [GoogleDriveMinutesFormat] {
        var formats: [GoogleDriveMinutesFormat] = []
        if googleDriveSyncDocx { formats.append(.docx) }
        if googleDriveSyncPdf { formats.append(.pdf) }
        if googleDriveSyncMarkdown { formats.append(.markdown) }
        return formats.isEmpty ? [.docx] : formats
    }
}
