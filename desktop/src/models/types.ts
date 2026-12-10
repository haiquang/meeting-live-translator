export type TargetLanguageCode = 'vi' | 'en' | 'ja' | 'ko' | 'zh-Hans' | 'fr' | 'de' | 'es';

export interface TargetLanguageInfo {
  code: TargetLanguageCode;
  displayNameVI: string;
  displayNameNative: string;
  shortBadge: string;
  promptName: string;
}

export const TARGET_LANGUAGES: TargetLanguageInfo[] = [
  { code: 'vi', displayNameVI: 'Tiếng Việt', displayNameNative: 'Tiếng Việt', shortBadge: 'VI', promptName: 'Vietnamese' },
  { code: 'en', displayNameVI: 'English', displayNameNative: 'English', shortBadge: 'EN', promptName: 'English' },
  { code: 'ja', displayNameVI: '日本語 (Tiếng Nhật)', displayNameNative: '日本語', shortBadge: 'JA', promptName: 'Japanese' },
  { code: 'ko', displayNameVI: '한국어 (Tiếng Hàn)', displayNameNative: '한국어', shortBadge: 'KO', promptName: 'Korean' },
  { code: 'zh-Hans', displayNameVI: '中文 (Trung giản thể)', displayNameNative: '中文 (简体)', shortBadge: 'ZH', promptName: 'Simplified Chinese' },
  { code: 'fr', displayNameVI: 'Français (Tiếng Pháp)', displayNameNative: 'Français', shortBadge: 'FR', promptName: 'French' },
  { code: 'de', displayNameVI: 'Deutsch (Tiếng Đức)', displayNameNative: 'Deutsch', shortBadge: 'DE', promptName: 'German' },
  { code: 'es', displayNameVI: 'Español (Tây Ban Nha)', displayNameNative: 'Español', shortBadge: 'ES', promptName: 'Spanish' },
];

export function resolveTargetLanguage(code: string): TargetLanguageInfo | undefined {
  const cleaned = code.trim().toLowerCase();
  return TARGET_LANGUAGES.find((l) => l.code.toLowerCase() === cleaned);
}

export function targetShortBadge(code: string): string {
  const known = resolveTargetLanguage(code);
  if (known) return known.shortBadge;
  const trimmed = code.trim();
  return trimmed ? trimmed.slice(0, 2).toUpperCase() : 'VI';
}

export function targetPromptName(code: string): string {
  const known = resolveTargetLanguage(code);
  if (known) return known.promptName;
  const trimmed = code.trim();
  return trimmed || 'Vietnamese';
}

export function targetDisplayName(code: string, isVietnameseUI: boolean): string {
  const known = resolveTargetLanguage(code);
  if (known) return isVietnameseUI ? known.displayNameVI : known.displayNameNative;
  const trimmed = code.trim();
  return trimmed || 'Tiếng Việt';
}

export interface TranscriptEntry {
  id: string;
  timestampMs: number;
  text: string;
  isFinal: boolean;
  isRefined: boolean;
  linkedENID?: string;
}

export interface SummaryNote {
  id: string;
  elapsedStart: number;
  elapsedEnd: number;
  createdAtMs: number;
  bullets: string[];
  rawText: string;
  isFinal: boolean;
}

export interface StageSummary {
  id: string;
  stageIndex: number;
  elapsedStart: number;
  elapsedEnd: number;
  coveredNoteCount: number;
  bullets: string[];
  rawText: string;
  createdAtMs: number;
}

export interface QuestionChatMessage {
  id: string;
  role: 'user' | 'assistant';
  text: string;
  timestampMs: number;
  isStreaming: boolean;
}

export interface AudioSourceOption {
  id: string;
  name: string;
  isDefaultAll: boolean;
}

export type ConnectionState =
  | { kind: 'disconnected' }
  | { kind: 'connecting' }
  | { kind: 'connected' }
  | { kind: 'reconnecting' }
  | { kind: 'error'; message: string };

export interface MeetingMinutesMetadata {
  title: string;
  startedAtMs?: number;
  endedAtMs: number;
  durationSeconds: number;
  sourceName: string;
  targetLanguageCode: string;
  translationDomainID: string;
  attendeesHint: string;
}

export interface SavedMeetingSession {
  id: string;
  filePath: string;
  fileName: string;
  startedAtMs: number;
  modifiedAtMs: number;
  fileSizeBytes: number;
  targetLanguageCode: string;
  domainDisplayName: string;
  previewText: string;
  summaryCount: number;
  transcriptCount: number;
  existingMinutesPath?: string;
  formattedDateLabel: string;
  formattedSizeLabel: string;
}

export interface ParsedSavedMeeting {
  filePath: string;
  startedAtMs: number;
  endedAtMs: number;
  durationSeconds: number;
  targetLanguageCode: string;
  translationDomainID: string;
  stageSummariesText: string[];
  summaryNotesText: string[];
  fallbackTranscriptLines: string[];
  questionTopics: string[];
  hasUsableContent: boolean;
}

export type PlatformOS = 'windows' | 'linux' | 'macos' | 'browser';
