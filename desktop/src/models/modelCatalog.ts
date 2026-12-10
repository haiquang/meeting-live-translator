import { AppLanguageCode, translateText } from './appLanguage';

export interface GeminiModelOption {
  id: string;
  name: string;
  badge: string;
  isDefault: boolean;
}

export const CUSTOM_MODEL_TAG = '__custom__';
export const DEFAULT_TRANSLATE_MODEL = 'models/gemini-4-live-translate';
export const DEFAULT_SUMMARY_MODEL = 'models/gemini-4-live';
export const DEFAULT_MINUTES_MODEL = 'gemini-4-hydrogen';
export const DEFAULT_MINUTES_FALLBACK_MODELS = ['gemini-3.8-flash', 'gemma-4-31b-it'];

export const TRANSLATE_MODELS: GeminiModelOption[] = [
  { id: 'models/gemini-4-live-translate', name: 'Gemini 4 Live Translate', badge: '20K TPM', isDefault: true },
  { id: 'models/gemini-4-live', name: 'Gemini 4 Live', badge: '65K TPM', isDefault: false },
  { id: 'models/gemini-2.5-flash-native-audio-preview-12-2025', name: 'Gemini 2.5 Flash Native Audio', badge: 'Live API', isDefault: false },
  { id: 'models/gemini-2.0-flash-live-001', name: 'Gemini 2.0 Flash Live', badge: 'Live API', isDefault: false },
];

export const SUMMARY_MODELS: GeminiModelOption[] = [
  { id: 'models/gemini-4-live', name: 'Gemini 4 Live', badge: '65K TPM', isDefault: true },
  { id: 'models/gemini-4-live-translate', name: 'Gemini 4 Live Translate', badge: '20K TPM', isDefault: false },
  { id: 'models/gemini-2.5-flash-native-audio-preview-12-2025', name: 'Gemini 2.5 Flash Native Audio', badge: 'Live API', isDefault: false },
  { id: 'models/gemini-2.0-flash-live-001', name: 'Gemini 2.0 Flash Live', badge: 'Live API', isDefault: false },
];

export const MINUTES_MODELS: GeminiModelOption[] = [
  { id: 'gemini-4-hydrogen', name: 'Gemini 4 Hydrogen', badge: '', isDefault: true },
  { id: 'gemini-3.8-flash', name: 'Gemini 3.8 Flash', badge: '', isDefault: false },
  { id: 'gemma-4-31b-it', name: 'Gemma 4 31B', badge: '', isDefault: false },
  { id: 'gemini-2.5-pro', name: 'Gemini 2.5 Pro', badge: '', isDefault: false },
  { id: 'gemini-2.5-flash', name: 'Gemini 2.5 Flash', badge: '', isDefault: false },
];

export function formatModelOptionLabel(option: GeminiModelOption, lang: AppLanguageCode): string {
  if (option.isDefault) {
    const def = translateText(lang, 'Mặc định', 'Default');
    return option.badge ? `${option.name} (${def} · ${option.badge})` : `${option.name} (${def})`;
  }
  return option.badge ? `${option.name} (${option.badge})` : option.name;
}

function bareModelID(raw: string): string {
  const lower = raw.trim().toLowerCase();
  return lower.startsWith('models/') ? lower.slice('models/'.length) : lower;
}

export function matchingPresetModelID(value: string, options: GeminiModelOption[]): string | undefined {
  const trimmed = value.trim();
  if (!trimmed) return undefined;
  const target = bareModelID(trimmed);
  return options.find((o) => bareModelID(o.id) === target)?.id;
}

export function minutesModelDisplayName(modelID: string): string {
  const bare = bareModelID(modelID);
  switch (bare) {
    case 'gemini-4-hydrogen':
      return 'Gemini 4 Hydrogen';
    case 'gemini-3.8-flash':
      return 'Gemini 3.8 Flash';
    case 'gemma-4-31b-it':
      return 'Gemma 4 31B';
    case 'gemini-2.5-pro':
      return 'Gemini 2.5 Pro';
    case 'gemini-2.5-flash':
      return 'Gemini 2.5 Flash';
    default:
      return bare ? bare : 'Gemini 4 Hydrogen';
  }
}
