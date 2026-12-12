import {
  DEFAULT_MINUTES_FALLBACK_MODELS,
  DEFAULT_MINUTES_MODEL,
  minutesModelDisplayName,
} from '../models/modelCatalog';
import { MeetingMinutesMetadata } from '../models/types';
import {
  buildMeetingMinutesGenerateContentBody,
  geminiGenerateContentURL,
  normalizedModelName,
  parseGenerateContentResponse,
} from './geminiProtocol';

export interface MinutesGenerationResult {
  text: string;
  usedModel: string;
  attemptCount: number;
}

class HTTPApiError extends Error {
  readonly statusCode: number;
  constructor(statusCode: number, message: string) {
    super(message);
    this.statusCode = statusCode;
  }
}

export function buildMinutesModelChain(
  primaryModel: string,
  fallbackModels: string[] = DEFAULT_MINUTES_FALLBACK_MODELS
): string[] {
  const cleanPrimary = primaryModel.trim() || DEFAULT_MINUTES_MODEL;
  const raw = [cleanPrimary, ...fallbackModels];
  const seen = new Set<string>();
  const ordered: string[] = [];
  for (const item of raw) {
    const trimmed = item.trim();
    if (!trimmed) continue;
    const key = normalizedModelName(trimmed).toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      ordered.push(trimmed);
    }
  }
  return ordered;
}

function shouldAbortImmediately(err: unknown): boolean {
  if (err instanceof HTTPApiError) {
    return err.statusCode === 401 || err.statusCode === 403;
  }
  const msg = (err instanceof Error ? err.message : String(err)).toLowerCase();
  return msg.includes('api key not valid') || msg.includes('permission_denied') || msg.includes('unauthorized');
}

function shouldRetrySameModel(err: unknown): boolean {
  if (err instanceof HTTPApiError) {
    if (err.statusCode === 429 || err.statusCode === 404 || err.statusCode === 400) {
      return false;
    }
    return err.statusCode >= 500 || err.statusCode === 408;
  }
  const msg = (err instanceof Error ? err.message : String(err)).toLowerCase();
  if (msg.includes('429') || msg.includes('quota') || msg.includes('rate limit') || msg.includes('not found')) {
    return false;
  }
  return true;
}

export async function executeWithRetryAndFallback(params: {
  models: string[];
  maxAttemptsPerModel?: number;
  retryDelayMs?: number;
  signal?: AbortSignal;
  onStatus?: (status: string) => void;
  operation: (modelID: string) => Promise<string>;
}): Promise<MinutesGenerationResult> {
  const maxAttempts = params.maxAttemptsPerModel ?? 2;
  const retryDelay = params.retryDelayMs ?? 1500;
  let totalAttempts = 0;
  let lastError: Error = new Error('Không thể tạo biên bản cuộc họp.');

  for (let mIdx = 0; mIdx < params.models.length; mIdx += 1) {
    const modelID = params.models[mIdx];
    const displayName = minutesModelDisplayName(modelID);
    const hasNext = mIdx + 1 < params.models.length;
    const nextName = hasNext ? minutesModelDisplayName(params.models[mIdx + 1]) : null;

    for (let attempt = 1; attempt <= maxAttempts; attempt += 1) {
      if (params.signal?.aborted) {
        throw new DOMException('Aborted', 'AbortError');
      }
      totalAttempts += 1;
      params.onStatus?.(
        attempt === 1
          ? `Đang tạo biên bản bằng ${displayName}...`
          : `Đang thử lại ${displayName} (lần ${attempt}/${maxAttempts})...`
      );

      try {
        const text = await params.operation(modelID);
        return { text, usedModel: modelID, attemptCount: totalAttempts };
      } catch (err) {
        if (err instanceof DOMException && err.name === 'AbortError') {
          throw err;
        }
        lastError = err instanceof Error ? err : new Error(String(err));
        if (shouldAbortImmediately(err)) {
          throw lastError;
        }
        if (attempt < maxAttempts && shouldRetrySameModel(err)) {
          await new Promise<void>((resolve, reject) => {
            const t = setTimeout(resolve, retryDelay);
            params.signal?.addEventListener(
              'abort',
              () => {
                clearTimeout(t);
                reject(new DOMException('Aborted', 'AbortError'));
              },
              { once: true }
            );
          });
          continue;
        }
        if (nextName) {
          params.onStatus?.(`${displayName} không khả dụng — đang chuyển sang ${nextName}...`);
        }
        break;
      }
    }
  }

  throw lastError;
}

export class GeminiMinutesClient {
  private controller: AbortController | null = null;

  cancel(): void {
    this.controller?.abort();
    this.controller = null;
  }

  async generateMinutes(params: {
    apiKey: string;
    model: string;
    fallbackModels?: string[];
    targetLanguageCode: string;
    translationDomainID: string;
    stageSummariesText: string[];
    recentSummaryNotesText: string[];
    fallbackTranscriptLines: string[];
    questionHistoryText: string[];
    metadata: MeetingMinutesMetadata;
    glossary: string;
    filterOffTopicChatter?: boolean;
    onStatusUpdate?: (status: string) => void;
  }): Promise<MinutesGenerationResult> {
    this.cancel();
    const controller = new AbortController();
    this.controller = controller;

    const chain = buildMinutesModelChain(params.model, params.fallbackModels);
    return await executeWithRetryAndFallback({
      models: chain,
      maxAttemptsPerModel: 2,
      retryDelayMs: 1500,
      signal: controller.signal,
      onStatus: params.onStatusUpdate,
      operation: async (modelID) => {
        const url = geminiGenerateContentURL(modelID);
        const body = buildMeetingMinutesGenerateContentBody({
          model: modelID,
          targetLanguageCode: params.targetLanguageCode,
          translationDomainID: params.translationDomainID,
          stageSummariesText: params.stageSummariesText,
          recentSummaryNotesText: params.recentSummaryNotesText,
          fallbackTranscriptLines: params.fallbackTranscriptLines,
          questionHistoryText: params.questionHistoryText,
          metadata: params.metadata,
          glossary: params.glossary,
          filterOffTopicChatter: params.filterOffTopicChatter,
        });

        const res = await fetch(url, {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': params.apiKey,
          },
          body,
          signal: controller.signal,
        });

        const rawText = await res.text();
        if (res.status < 200 || res.status >= 300) {
          let errMsg = `HTTP ${res.status}`;
          try {
            const parsedErr = JSON.parse(rawText) as { error?: { message?: string } };
            if (parsedErr.error?.message) errMsg = `HTTP ${res.status}: ${parsedErr.error.message}`;
          } catch {
            if (rawText.trim()) errMsg = `HTTP ${res.status}: ${rawText.slice(0, 200)}`;
          }
          throw new HTTPApiError(res.status, errMsg);
        }

        return parseGenerateContentResponse(rawText);
      },
    });
  }
}
