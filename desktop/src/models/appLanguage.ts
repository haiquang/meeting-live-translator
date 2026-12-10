import { LOCALIZATION_CATALOG } from './localizationCatalog';

export type AppLanguageCode = 'vi' | 'en' | 'zh-Hans' | 'ja' | 'ko' | 'fr' | 'es' | 'de' | 'system';
export type ConcreteAppLanguage = Exclude<AppLanguageCode, 'system'>;

export const APP_LANGUAGE_OPTIONS: AppLanguageCode[] = [
  'vi',
  'en',
  'zh-Hans',
  'ja',
  'ko',
  'fr',
  'es',
  'de',
  'system',
];

export function parseAppLanguage(code: string): AppLanguageCode {
  const trimmed = code.trim().toLowerCase();
  const match = APP_LANGUAGE_OPTIONS.find((opt) => opt.toLowerCase() === trimmed);
  return match ?? 'vi';
}

export function resolveConcreteLanguage(code: AppLanguageCode, navigatorLang?: string): ConcreteAppLanguage {
  if (code !== 'system') return code;
  const preferred = (
    navigatorLang ??
    (typeof navigator !== 'undefined' ? navigator.languages?.[0] ?? navigator.language : '')
  ).toLowerCase();

  if (preferred.startsWith('vi')) return 'vi';
  if (preferred.startsWith('zh')) return 'zh-Hans';
  if (preferred.startsWith('ja')) return 'ja';
  if (preferred.startsWith('ko')) return 'ko';
  if (preferred.startsWith('fr')) return 'fr';
  if (preferred.startsWith('es')) return 'es';
  if (preferred.startsWith('de')) return 'de';
  return 'en';
}

export function translateText(uiCode: AppLanguageCode, vi: string, en: string): string {
  const resolved = resolveConcreteLanguage(uiCode);
  if (resolved === 'vi') return vi;
  if (resolved === 'en') return en;
  const entry = LOCALIZATION_CATALOG[en];
  if (!entry) return en;
  switch (resolved) {
    case 'zh-Hans':
      return entry.zh;
    case 'ja':
      return entry.ja;
    case 'ko':
      return entry.ko;
    case 'fr':
      return entry.fr;
    case 'es':
      return entry.es;
    case 'de':
      return entry.de;
  }
}

export function formatLocalized(uiCode: AppLanguageCode, viTemplate: string, enTemplate: string, ...args: string[]): string {
  let out = translateText(uiCode, viTemplate, enTemplate);
  args.forEach((arg, idx) => {
    out = out.split(`{${idx}}`).join(arg);
  });
  return out;
}

export function appLanguageDisplayName(option: AppLanguageCode, currentUI: AppLanguageCode): string {
  switch (option) {
    case 'vi':
      return 'Tiếng Việt';
    case 'en':
      return 'English';
    case 'zh-Hans':
      return '中文 (简体)';
    case 'ja':
      return '日本語';
    case 'ko':
      return '한국어';
    case 'fr':
      return 'Français';
    case 'es':
      return 'Español';
    case 'de':
      return 'Deutsch';
    case 'system':
      return translateText(currentUI, 'Theo hệ thống', 'System Default');
  }
}

export function connectionStateLabel(state: { kind: string; message?: string }, uiCode: AppLanguageCode): string {
  switch (state.kind) {
    case 'disconnected':
      return translateText(uiCode, 'Chưa kết nối', 'Disconnected');
    case 'connecting':
      return translateText(uiCode, 'Đang kết nối...', 'Connecting...');
    case 'connected':
      return translateText(uiCode, 'Đang live', 'Live');
    case 'reconnecting':
      return translateText(uiCode, 'Đang kết nối lại...', 'Reconnecting...');
    case 'error':
      return formatLocalized(uiCode, 'Lỗi: {0}', 'Error: {0}', state.message ?? '');
    default:
      return '';
  }
}
