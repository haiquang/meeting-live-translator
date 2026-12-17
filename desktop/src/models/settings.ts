import { AppLanguageCode, parseAppLanguage } from './appLanguage';
import { DEFAULT_TRANSLATION_DOMAIN_ID } from './domains';
import {
  DEFAULT_MINUTES_MODEL,
  DEFAULT_SUMMARY_MODEL,
  DEFAULT_TRANSLATE_MODEL,
} from './modelCatalog';

export interface AppSettings {
  apiKey: string;
  appLanguageCode: AppLanguageCode;
  targetLanguageCode: string;
  translationDomainID: string;
  translateModel: string;
  summaryModel: string;
  minutesModel: string;
  summaryIntervalSeconds: number;
  glossaryContext: string;
  enableSilenceGate: boolean;
  captureMicrophone: boolean;
  fullModeAlwaysOnTop: boolean;
  hideFromScreenShare: boolean;
  miniShowEnglish: boolean;
  miniOpacity: number;
  fullModeOpacity: number;
  enableContextRefiner: boolean;
  enableLiveTranslation: boolean;
  enableAutoSave: boolean;
  autoSaveDirectoryPath: string;
  enableSmoothStreaming: boolean;
  filterOffTopicChatter: boolean;
  enableGoogleDriveSync: boolean;
  googleDriveClientID: string;
  googleDriveClientSecret: string;
  googleDriveRootFolderName: string;
  googleDriveRootFolderID: string;
  googleDriveUseFullScope: boolean;
  googleDriveSyncDocx: boolean;
  googleDriveSyncPdf: boolean;
  googleDriveSyncMarkdown: boolean;
  teleprompterScript: string;
  teleprompterWPM: number;
  teleprompterFontSize: number;
}

const STORAGE_KEY = 'mlt.desktop.settings.v1';

export function createDefaultSettings(defaultSaveDir = ''): AppSettings {
  return {
    apiKey: '',
    appLanguageCode: 'vi',
    targetLanguageCode: 'vi',
    translationDomainID: DEFAULT_TRANSLATION_DOMAIN_ID,
    translateModel: DEFAULT_TRANSLATE_MODEL,
    summaryModel: DEFAULT_SUMMARY_MODEL,
    minutesModel: DEFAULT_MINUTES_MODEL,
    summaryIntervalSeconds: 30,
    glossaryContext: '',
    enableSilenceGate: true,
    captureMicrophone: false,
    fullModeAlwaysOnTop: false,
    hideFromScreenShare: true,
    miniShowEnglish: true,
    miniOpacity: 0.92,
    fullModeOpacity: 1.0,
    enableContextRefiner: false,
    enableLiveTranslation: true,
    enableAutoSave: true,
    autoSaveDirectoryPath: defaultSaveDir,
    enableSmoothStreaming: true,
    filterOffTopicChatter: false,
    enableGoogleDriveSync: false,
    googleDriveClientID: '',
    googleDriveClientSecret: '',
    googleDriveRootFolderName: 'Summary',
    googleDriveRootFolderID: '',
    googleDriveUseFullScope: false,
    googleDriveSyncDocx: true,
    googleDriveSyncPdf: false,
    googleDriveSyncMarkdown: false,
    teleprompterScript: '',
    teleprompterWPM: 140,
    teleprompterFontSize: 16,
  };
}

export function loadSettings(defaultSaveDir = ''): AppSettings {
  const base = createDefaultSettings(defaultSaveDir);
  try {
    if (typeof localStorage === 'undefined') return base;
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return base;
    const parsed = JSON.parse(raw) as Partial<AppSettings>;
    return {
      ...base,
      ...parsed,
      appLanguageCode: parsed.appLanguageCode ? parseAppLanguage(parsed.appLanguageCode) : base.appLanguageCode,
      translationDomainID: parsed.translationDomainID?.trim() || base.translationDomainID,
      translateModel: parsed.translateModel?.trim() || base.translateModel,
      summaryModel: parsed.summaryModel?.trim() || base.summaryModel,
      minutesModel: parsed.minutesModel?.trim() || base.minutesModel,
      autoSaveDirectoryPath: parsed.autoSaveDirectoryPath?.trim() || defaultSaveDir,
      enableSmoothStreaming: parsed.enableSmoothStreaming ?? base.enableSmoothStreaming,
      filterOffTopicChatter: parsed.filterOffTopicChatter ?? base.filterOffTopicChatter,
      enableGoogleDriveSync: parsed.enableGoogleDriveSync ?? base.enableGoogleDriveSync,
      googleDriveClientID: parsed.googleDriveClientID ?? base.googleDriveClientID,
      googleDriveClientSecret: parsed.googleDriveClientSecret ?? base.googleDriveClientSecret,
      googleDriveRootFolderName: parsed.googleDriveRootFolderName?.trim() || base.googleDriveRootFolderName,
      googleDriveRootFolderID: parsed.googleDriveRootFolderID ?? base.googleDriveRootFolderID,
      googleDriveUseFullScope: parsed.googleDriveUseFullScope ?? base.googleDriveUseFullScope,
      googleDriveSyncDocx: parsed.googleDriveSyncDocx ?? base.googleDriveSyncDocx,
      googleDriveSyncPdf: parsed.googleDriveSyncPdf ?? base.googleDriveSyncPdf,
      googleDriveSyncMarkdown: parsed.googleDriveSyncMarkdown ?? base.googleDriveSyncMarkdown,
      teleprompterScript: typeof parsed.teleprompterScript === 'string' ? parsed.teleprompterScript : base.teleprompterScript,
      teleprompterWPM:
        typeof parsed.teleprompterWPM === 'number'
          ? Math.min(300, Math.max(60, Math.round(parsed.teleprompterWPM)))
          : base.teleprompterWPM,
      teleprompterFontSize:
        typeof parsed.teleprompterFontSize === 'number'
          ? Math.min(26, Math.max(12, parsed.teleprompterFontSize))
          : base.teleprompterFontSize,
    };
  } catch {
    return base;
  }
}

export function saveSettings(settings: AppSettings): void {
  try {
    if (typeof localStorage === 'undefined') return;
    localStorage.setItem(STORAGE_KEY, JSON.stringify(settings));
  } catch {
    // ignore storage errors
  }
}

export function effectiveSummaryDomainID(
  settings: Pick<AppSettings, 'enableLiveTranslation' | 'translationDomainID'>
): string {
  return settings.enableLiveTranslation
    ? settings.translationDomainID
    : DEFAULT_TRANSLATION_DOMAIN_ID;
}
