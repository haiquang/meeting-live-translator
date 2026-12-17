import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  APP_LANGUAGE_OPTIONS,
  appLanguageDisplayName,
  formatLocalized,
  parseAppLanguage,
  resolveConcreteLanguage,
  translateText,
} from '../models/appLanguage';
import {
  DEFAULT_TRANSLATION_DOMAIN_ID,
  resolveTranslationDomain,
  searchTranslationDomains,
  TRANSLATION_DOMAINS,
} from '../models/domains';
import { LOCALIZATION_CATALOG } from '../models/localizationCatalog';
import { createDefaultSettings, effectiveSummaryDomainID } from '../models/settings';
import {
  isExpandedMiniTab,
  MINI_COMPACT_HEIGHT,
  MINI_DEFAULT_WIDTH,
  MINI_EXPANDED_HEIGHT,
  MINI_MIN_WIDTH,
  resolveMiniTargetDimensions,
} from '../services/miniLayout';
import {
  activeHeadingBlockID,
  activeSentenceRange,
  estimatedRemainingSeconds,
  parseTeleprompterScript,
  sanitizeImportedScriptText,
  TeleprompterAligner,
  teleprompterProgress,
} from '../services/teleprompter';
import {
  DEFAULT_MINUTES_MODEL,
  DEFAULT_SUMMARY_MODEL,
  DEFAULT_TRANSLATE_MODEL,
  matchingPresetModelID,
  MINUTES_MODELS,
  SUMMARY_MODELS,
  TRANSLATE_MODELS,
} from '../models/modelCatalog';
import {
  MeetingExportFormatter,
  MeetingHistoryParser,
  MeetingMinutesFormatter,
  SummaryBulletParser,
} from '../services/formatters';
import { buildMinutesModelChain, executeWithRetryAndFallback } from '../services/geminiMinutesClient';
import {
  GoogleDriveFileNaming,
  GoogleDriveOAuthConfig,
  isTokenExpiredOrExpiringSoon,
  selectedGoogleDriveMinutesFormats,
} from '../services/googleDriveClient';
import {
  buildIntervalNotesPrompt,
  buildMeetingMinutesGenerateContentBody,
  buildSpokenQuestionPrompt,
  buildSummarySetupJSON,
  buildTranslateSetupJSON,
  geminiGenerateContentURL,
  geminiWebSocketURL,
  parseGenerateContentResponse,
  parseServerMessage,
} from '../services/geminiProtocol';
import {
  LiveQuestionCoachClient,
  LiveSummaryClient,
  LiveTranslateClient,
  LiveTranslationRefinerClient,
  ReconnectAudioBuffer,
} from '../services/liveClients';
import { exportDOCX, exportPDF } from '../services/minutesExporter';
import {
  buildGraphemeStepOffsets,
  computeAdaptiveMsPerChar,
  createSmoothRevealState,
  getSmoothDisplayedText,
  isSmoothRevealCaughtUp,
  splitGraphemes,
  splitLongLiveTranscript,
  stepSmoothReveal,
  syncSmoothRevealTarget,
  tokenizeForSmoothReveal,
} from '../services/smoothText';
import { telemetryStore } from '../services/telemetryStore';

describe('geminiProtocol', () => {
  it('builds WebSocket and REST URLs cleanly', () => {
    expect(geminiWebSocketURL('abc+123')).toContain('BidiGenerateContent?key=abc%2B123');
    expect(geminiGenerateContentURL('models/gemini-4-hydrogen')).toBe(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen:generateContent'
    );
  });

  it('builds translate setup payload with domain & glossary and respects enableTranslationOutput=false', () => {
    const withTranslation = JSON.parse(
      buildTranslateSetupJSON({
        model: 'models/gemini-4-live-translate',
        targetLanguageCode: 'vi',
        translationDomainID: 'software_it',
        glossary: 'OKR = Mục tiêu & Kết quả',
        enableTranslationOutput: true,
        dynamicContext: '- Discussing Upchain pre-prod 2 migration with Fabien.',
      })
    );
    const instrOn = withTranslation.setup.systemInstruction.parts[0].text as string;
    expect(withTranslation.setup.outputAudioTranscription).toEqual({});
    expect(withTranslation.setup.contextWindowCompression).toEqual({ slidingWindow: {} });
    expect(instrOn).toContain('Software Engineering');
    expect(instrOn).toContain('OKR = Mục tiêu & Kết quả');
    expect(instrOn).toContain('Ongoing meeting context');
    expect(instrOn).toContain('Upchain pre-prod 2');

    const transcriptOnly = JSON.parse(
      buildTranslateSetupJSON({
        model: 'models/gemini-4-live-translate',
        targetLanguageCode: 'vi',
        glossary: '',
        enableTranslationOutput: false,
        enableContextWindowCompression: false,
      })
    );
    expect(transcriptOnly.setup.outputAudioTranscription).toBeUndefined();
    expect(transcriptOnly.setup.contextWindowCompression).toBeUndefined();

    // Fast-path skips large pure inlineData audio frames without JSON parse overhead, while preserving mixed frames
    const largeAudio = 'A'.repeat(4096);
    expect(
      parseServerMessage(
        JSON.stringify({
          serverContent: {
            modelTurn: {
              parts: [{ inlineData: { mimeType: 'audio/pcm;rate=24000', data: largeAudio } }],
            },
          },
        })
      )
    ).toEqual({ kind: 'unknown' });
    expect(
      parseServerMessage(
        JSON.stringify({
          serverContent: {
            modelTurn: {
              parts: [{ inlineData: { mimeType: 'audio/pcm;rate=24000', data: largeAudio } }],
            },
            outputTranscription: { text: 'Xin chào' },
            turnComplete: true,
          },
        })
      )
    ).toEqual({
      kind: 'serverContent',
      inputText: undefined,
      outputText: 'Xin chào',
      modelText: undefined,
      turnComplete: true,
      interrupted: false,
    });
  });

  it('builds summary setup, interval prompts, question coach prompt, and minutes body', () => {
    const sumSetup = JSON.parse(
      buildSummarySetupJSON({
        model: 'models/gemini-4-live',
        targetLanguageCode: 'ja',
        glossary: '',
        useAudioModality: false,
      })
    );
    expect(sumSetup.setup.generationConfig.responseModalities).toEqual(['TEXT']);

    const intervalPrompt = buildIntervalNotesPrompt({
      previousContextLines: ['Before window sentence'],
      windowLines: ['We finalized the migration cutoff at 10 PM UTC.'],
      timeRangeLabel: '00:30 – 01:00',
      glossary: '',
      targetLanguageCode: 'vi',
      translationDomainID: 'software_it',
    });
    expect(intervalPrompt).toContain('[00:30 – 01:00]');
    expect(intervalPrompt).toContain('Before window sentence');

    const questionPrompt = buildSpokenQuestionPrompt({
      userIdea: 'Ask about rollback window',
      summaryNotesText: ['[00:00 – 00:30] Migration set for Thursday'],
      recentOriginalLines: ['Schema validation ends Thursday afternoon.'],
      glossary: '',
    });
    expect(questionPrompt).toContain('Ask about rollback window');

    const body = JSON.parse(
      buildMeetingMinutesGenerateContentBody({
        model: 'gemini-4-hydrogen',
        targetLanguageCode: 'vi',
        translationDomainID: 'software_it',
        stageSummariesText: ['Chặng 1: Chốt phạm vi API'],
        recentSummaryNotesText: ['[00:30 – 01:00] Xác nhận timeline'],
        fallbackTranscriptLines: [],
        questionHistoryText: ['Hỏi rủi ro rollback'],
        metadata: {
          title: 'Architecture Sync',
          attendeesHint: 'Minh, Lan',
          endedAtMs: Date.now(),
          durationSeconds: 180,
          sourceName: 'WASAPI Loopback',
          targetLanguageCode: 'vi',
          translationDomainID: 'software_it',
        },
        glossary: 'SLA',
      })
    );
    expect(body.generationConfig.temperature).toBe(0.25);
    expect(body.contents[0].parts[0].text).toContain('Architecture Sync');
  });

  it('parses Gemini server messages and generateContent responses', () => {
    expect(parseServerMessage('{"setupComplete":{}}')).toEqual({ kind: 'setupComplete' });
    expect(parseServerMessage('{"goAway":{"timeLeft":"10s"}}')).toEqual({
      kind: 'goAway',
      timeLeft: '10s',
    });
    expect(parseServerMessage('{"error":{"message":"Quota exceeded"}}')).toEqual({
      kind: 'error',
      message: 'Quota exceeded',
    });
    expect(
      parseServerMessage(
        JSON.stringify({
          serverContent: {
            inputTranscription: { text: 'Hello team' },
            outputTranscription: { text: 'Xin chào cả nhóm' },
            modelTurn: { parts: [{ text: '- Chào hỏi' }] },
            turnComplete: true,
          },
        })
      )
    ).toEqual({
      kind: 'serverContent',
      inputText: 'Hello team',
      outputText: 'Xin chào cả nhóm',
      modelText: '- Chào hỏi',
      turnComplete: true,
      interrupted: false,
    });

    const okResp = parseGenerateContentResponse(
      JSON.stringify({
        candidates: [{ content: { parts: [{ text: '## II. Nội dung chính\n- OK' }] } }],
      })
    );
    expect(okResp).toContain('## II. Nội dung chính');
  });
});

describe('ReconnectAudioBuffer', () => {
  it('bounds retained chunks and drains in order', () => {
    const buf = new ReconnectAudioBuffer(3);
    buf.append('a');
    buf.append('b');
    buf.append('c');
    buf.append('d');
    expect(buf.count).toBe(3);
    expect(buf.drainAll()).toEqual(['b', 'c', 'd']);
    expect(buf.count).toBe(0);
  });
});

describe('SummaryBulletParser', () => {
  it('parses bullet lists, strips headers, and falls back to sentence splitting', () => {
    expect(
      SummaryBulletParser.parseBullets('Tóm tắt:\n- Chốt ngân sách\n• Xác nhận KPI\n3. Giao deadline')
    ).toEqual(['Chốt ngân sách', 'Xác nhận KPI', 'Giao deadline']);

    expect(
      SummaryBulletParser.parseBullets('Team approved Q3 scope. Release moves to Friday.')
    ).toEqual(['Team approved Q3 scope.', 'Release moves to Friday.']);
  });
});

describe('TranslationDomain catalog', () => {
  it('exposes 26 domains and searches VI/EN/abbreviation keywords', () => {
    expect(TRANSLATION_DOMAINS).toHaveLength(26);
    expect(resolveTranslationDomain('unknown-id').id).toBe(DEFAULT_TRANSLATION_DOMAIN_ID);

    const sap = searchTranslationDomains('SAP');
    expect(sap.some((d) => d.id === 'erp_sap')).toBe(true);

    const healthcare = searchTranslationDomains('y tế');
    expect(healthcare.some((d) => d.id === 'medical_healthcare')).toBe(true);
  });

  it('uses general domain for summary when live translation is disabled', () => {
    expect(
      effectiveSummaryDomainID({
        enableLiveTranslation: true,
        translationDomainID: 'software_it',
      })
    ).toBe('software_it');

    const offDomain = effectiveSummaryDomainID({
      enableLiveTranslation: false,
      translationDomainID: 'software_it',
    });
    expect(offDomain).toBe(DEFAULT_TRANSLATION_DOMAIN_ID);

    const prompt = buildIntervalNotesPrompt({
      previousContextLines: [],
      windowLines: ['We need to verify the release gate before Friday.'],
      timeRangeLabel: '00:00 – 00:30',
      glossary: '',
      targetLanguageCode: 'vi',
      translationDomainID: offDomain,
    });
    expect(prompt).not.toContain('Software Engineering');
  });
});

describe('AppLanguage & LOCALIZATION_CATALOG', () => {
  it('supports 8 concrete languages + system and has 100% populated catalog entries', () => {
    expect(APP_LANGUAGE_OPTIONS).toHaveLength(9);
    expect(parseAppLanguage('ja')).toBe('ja');
    expect(resolveConcreteLanguage('system', 'ko-KR')).toBe('ko');
    expect(resolveConcreteLanguage('system', 'zh-CN')).toBe('zh-Hans');
    expect(appLanguageDisplayName('system', 'vi')).toContain('Theo hệ thống');

    const keys = Object.keys(LOCALIZATION_CATALOG);
    expect(keys.length).toBeGreaterThanOrEqual(340);

    for (const key of keys) {
      const entry = LOCALIZATION_CATALOG[key];
      for (const field of ['zh', 'ja', 'ko', 'fr', 'es', 'de'] as const) {
        expect(entry[field].trim().length, `Missing ${field} for "${key}"`).toBeGreaterThan(0);
        if (key.includes('{0}')) {
          expect(entry[field], `Missing {0} placeholder in ${field} for "${key}"`).toContain('{0}');
        }
      }
    }

    expect(translateText('ja', 'Bắt đầu', 'Start')).toBe('開始');
    expect(formatLocalized('de', 'Hoàn tất bằng {0}.', 'Completed with {0}.', 'Gemini 4')).toBe(
      'Mit Gemini 4 abgeschlossen.'
    );
  });
});

describe('GeminiModelCatalog & Minutes fallback chain', () => {
  it('provides expected defaults and fallback order', () => {
    expect(DEFAULT_TRANSLATE_MODEL).toBe('models/gemini-4-live-translate');
    expect(DEFAULT_SUMMARY_MODEL).toBe('models/gemini-4-live');
    expect(DEFAULT_MINUTES_MODEL).toBe('gemini-4-hydrogen');
    expect(TRANSLATE_MODELS.length).toBeGreaterThanOrEqual(4);
    expect(SUMMARY_MODELS.length).toBeGreaterThanOrEqual(4);
    expect(MINUTES_MODELS.length).toBeGreaterThanOrEqual(5);

    expect(matchingPresetModelID('gemini-4-live-translate', TRANSLATE_MODELS)).toBe(
      'models/gemini-4-live-translate'
    );

    const chain = buildMinutesModelChain('gemini-4-hydrogen');
    expect(chain).toEqual(['gemini-4-hydrogen', 'gemini-3.8-flash', 'gemma-4-31b-it']);
  });

  it('retries and falls back cleanly on transient error', async () => {
    const calls: string[] = [];
    const res = await executeWithRetryAndFallback({
      models: ['gemini-4-hydrogen', 'gemini-3.8-flash'],
      maxAttemptsPerModel: 2,
      retryDelayMs: 5,
      operation: async (model) => {
        calls.push(model);
        if (model === 'gemini-4-hydrogen') {
          throw new Error('HTTP 503 temporary unavailable');
        }
        return '## II. Nội dung chính\n- OK';
      },
    });
    expect(calls).toEqual(['gemini-4-hydrogen', 'gemini-4-hydrogen', 'gemini-3.8-flash']);
    expect(res.usedModel).toBe('gemini-3.8-flash');
    expect(res.attemptCount).toBe(3);
  });
});

describe('MeetingExportFormatter, MeetingHistoryParser & MeetingMinutesFormatter', () => {
  it('round-trips session markdown through MeetingHistoryParser and strips duplicate header in minutes', () => {
    const startedAtMs = new Date(2026, 11, 10, 9, 45, 0).getTime();
    const md = MeetingExportFormatter.markdown({
      startedAtMs,
      targetLanguageCode: 'vi',
      translationDomainID: 'software_it',
      stageSummaries: [
        {
          id: 'st1',
          stageIndex: 1,
          elapsedStart: 0,
          elapsedEnd: 360,
          coveredNoteCount: 12,
          bullets: ['Chốt kiến trúc Tauri v2 + React'],
          rawText: '',
          createdAtMs: startedAtMs + 360_000,
        },
      ],
      summaryNotes: [
        {
          id: 'n1',
          elapsedStart: 360,
          elapsedEnd: 390,
          createdAtMs: startedAtMs + 390_000,
          bullets: ['Thống nhất WASAPI loopback trên Windows'],
          rawText: '',
          isFinal: true,
        },
      ],
      en: [
        {
          id: 'e1',
          timestampMs: startedAtMs + 10_000,
          text: 'We should support Windows WASAPI and Ubuntu PipeWire.',
          isFinal: true,
          isRefined: false,
        },
      ],
      vi: [
        {
          id: 'v1',
          timestampMs: startedAtMs + 10_000,
          text: 'Chúng ta cần hỗ trợ Windows WASAPI và Ubuntu PipeWire.',
          isFinal: true,
          isRefined: true,
        },
      ],
      questionMessages: [
        {
          id: 'q1',
          role: 'user',
          text: 'Hỏi về PipeWire trên Ubuntu 24.04',
          timestampMs: startedAtMs + 20_000,
          isStreaming: false,
        },
      ],
    });

    const parsed = MeetingHistoryParser.parseMarkdown(md, '/tmp/meeting-2026-12-10_09-45-00.md');
    expect(parsed.hasUsableContent).toBe(true);
    expect(parsed.translationDomainID).toBe('software_it');
    expect(parsed.stageSummariesText[0]).toContain('Chốt kiến trúc Tauri v2');
    expect(parsed.summaryNotesText[0]).toContain('Thống nhất WASAPI');
    expect(parsed.fallbackTranscriptLines[0]).toContain('Windows WASAPI');
    expect(parsed.questionTopics).toEqual(['Hỏi về PipeWire trên Ubuntu 24.04']);

    const inspected = MeetingHistoryParser.inspectSession({
      filePath: '/tmp/meeting-2026-12-10_09-45-00.md',
      fileName: 'meeting-2026-12-10_09-45-00.md',
      content: md,
      fileSizeBytes: md.length,
      modifiedAtMs: startedAtMs + 400_000,
    });
    expect(inspected.summaryCount).toBe(2);

    const assembled = MeetingMinutesFormatter.assemble(
      {
        title: 'Desktop Port Kickoff',
        attendeesHint: 'Quang, Team',
        startedAtMs,
        endedAtMs: startedAtMs + 400_000,
        durationSeconds: 400,
        sourceName: 'WASAPI Loopback',
        targetLanguageCode: 'vi',
        translationDomainID: 'it-software',
      },
      '```markdown\n# BIÊN BẢN\n## I. Thông tin chung\n| A | B |\n| :--- | :--- |\n\n## II. Mục tiêu\n- Phát hành bản Windows & Ubuntu.\n```'
    );
    expect(assembled).toContain('# BIÊN BẢN CUỘC HỌP');
    expect(assembled).toContain('**Chủ đề:** Desktop Port Kickoff');
    expect(assembled).toContain('## II. Mục tiêu');
    expect(assembled.match(/## I\. Thông tin chung/g)?.length).toBe(1);
  });
});

describe('DOCX & PDF A4 Exporters', () => {
  const sampleMinutes = `# BIÊN BẢN CUỘC HỌP
**Chủ đề:** Triển khai Meeting Live Translator đa nền tảng

## I. Thông tin chung
| Mục | Chi tiết |
| :--- | :--- |
| **Ngày họp** | 2026-12-10 |
| **Thành phần tham dự** | Quang, Nhóm Kỹ thuật |

## II. Hành động tiếp theo (Action Items)
| STT | Đầu việc | Người phụ trách | Thời hạn | Ghi chú |
| :---: | :--- | :--- | :--- | :--- |
| 1 | Hoàn thiện WASAPI Loopback trên Windows | Team Desktop | 2026-12-12 | Đã kiểm tra UTF-8 tiếng Việt |

> Ghi chú: Tập trung chất lượng âm thanh 16kHz Mono PCM16.
`;

  it('generates a valid A4 OOXML DOCX archive with fixed table layout', () => {
    const bytes = exportDOCX(sampleMinutes, 'Biên bản cuộc họp');
    expect(bytes.length).toBeGreaterThan(1500);
    // PK\x03\x04 local file header signature
    expect(bytes[0]).toBe(0x50);
    expect(bytes[1]).toBe(0x4b);
    expect(bytes[2]).toBe(0x03);
    expect(bytes[3]).toBe(0x04);

    const decodedText = new TextDecoder().decode(bytes);
    expect(decodedText).toContain('word/document.xml');
    expect(decodedText).toContain('<w:pgSz w:w="11906" w:h="16838"/>');
    expect(decodedText).toContain('<w:tblLayout w:type="fixed"/>');
    expect(decodedText).toContain('Triển khai Meeting Live Translator đa nền tảng');

    const tmpDocx = path.join(os.tmpdir(), `mlt-verify-${Date.now()}.docx`);
    try {
      fs.writeFileSync(tmpDocx, bytes);
      execFileSync('python3', ['-m', 'zipfile', '-t', tmpDocx], { stdio: 'pipe' });
    } finally {
      if (fs.existsSync(tmpDocx)) fs.unlinkSync(tmpDocx);
    }
  });

  it('generates a valid A4 PDF document via pdfmake', async () => {
    const bytes = await exportPDF(sampleMinutes, 'Biên bản cuộc họp');
    expect(bytes.length).toBeGreaterThan(1500);
    const header = new TextDecoder().decode(bytes.slice(0, 8));
    expect(header.startsWith('%PDF-')).toBe(true);
  });
});

describe('LiveSummaryClient, Refiner & QuestionCoach AUDIO modality fallback', () => {
  class MockWebSocket {
    static OPEN = 1;
    static instances: MockWebSocket[] = [];
    readyState = 1;
    sent: string[] = [];
    onopen: (() => void) | null = null;
    onmessage: ((ev: { data: string }) => void) | null = null;
    onerror: (() => void) | null = null;
    onclose: ((ev: { code: number; reason: string }) => void) | null = null;

    constructor(public url: string) {
      MockWebSocket.instances.push(this);
      queueMicrotask(() => {
        this.onopen?.();
      });
    }

    send(data: string): void {
      this.sent.push(data);
      const parsed = JSON.parse(data) as {
        setup?: { generationConfig?: { responseModalities?: string[] } };
        clientContent?: unknown;
      };
      if (parsed.setup) {
        const mod = parsed.setup.generationConfig?.responseModalities?.[0];
        if (mod === 'TEXT') {
          queueMicrotask(() => {
            this.onerror?.();
            this.onclose?.({ code: 1007, reason: 'TEXT modality not supported' });
          });
        } else {
          queueMicrotask(() => {
            this.onmessage?.({ data: JSON.stringify({ setupComplete: {} }) });
          });
        }
      } else if (parsed.clientContent) {
        queueMicrotask(() => {
          this.onmessage?.({
            data: JSON.stringify({
              serverContent: {
                outputTranscription: { text: '- Kết quả Audio Fallback thành công' },
                turnComplete: true,
              },
            }),
          });
        });
      }
    }

    close(_code?: number): void {
      this.readyState = 3;
    }
  }

  it('LiveSummaryClient falls back from TEXT to AUDIO on 1007 close before setupComplete', async () => {
    const origWS = globalThis.WebSocket;
    MockWebSocket.instances = [];
    (globalThis as unknown as { WebSocket: unknown }).WebSocket = MockWebSocket;
    try {
      const client = new LiveSummaryClient();
      const result = await new Promise<string>((resolve, reject) => {
        client.onSummaryComplete = resolve;
        client.onSummaryError = (m) => reject(new Error(m));
        client.requestIntervalSummary({
          apiKey: 'test-key',
          model: 'models/gemini-4-live',
          timeRangeLabel: '00:00 – 00:30',
          previousContextLines: [],
          windowLines: ['Confirm rollout plan'],
          glossary: '',
        });
      });

      expect(result).toContain('Kết quả Audio Fallback thành công');
      expect(MockWebSocket.instances).toHaveLength(2);
      const secondSetup = JSON.parse(MockWebSocket.instances[1].sent[0]);
      expect(secondSetup.setup.generationConfig.responseModalities).toEqual(['AUDIO']);
      expect(secondSetup.setup.outputAudioTranscription).toEqual({});
      client.disconnect();
    } finally {
      (globalThis as unknown as { WebSocket: unknown }).WebSocket = origWS;
    }
  });

  it('LiveTranslationRefinerClient falls back from TEXT to AUDIO on 1007 close before setupComplete', async () => {
    const origWS = globalThis.WebSocket;
    MockWebSocket.instances = [];
    (globalThis as unknown as { WebSocket: unknown }).WebSocket = MockWebSocket;
    try {
      const client = new LiveTranslationRefinerClient();
      const refined = await new Promise<{ id: string; text: string }>((resolve) => {
        client.onRefinedTranslation = (id, text) => resolve({ id, text });
        client.connect({
          apiKey: 'test-key',
          model: 'models/gemini-4-live',
          glossary: '',
        });
        client.enqueue({
          viEntryID: 'vi-1',
          sentence: 'Let us confirm the cutover date.',
          recentOriginal: [],
          summaryBullets: [],
        });
      });

      expect(refined.id).toBe('vi-1');
      expect(refined.text).toContain('Kết quả Audio Fallback thành công');
      expect(MockWebSocket.instances).toHaveLength(2);
      client.disconnect();
    } finally {
      (globalThis as unknown as { WebSocket: unknown }).WebSocket = origWS;
    }
  });

  it('LiveQuestionCoachClient falls back from TEXT to AUDIO on 1007 close before setupComplete', async () => {
    const origWS = globalThis.WebSocket;
    MockWebSocket.instances = [];
    (globalThis as unknown as { WebSocket: unknown }).WebSocket = MockWebSocket;
    try {
      const client = new LiveQuestionCoachClient();
      const answer = await new Promise<string>((resolve, reject) => {
        client.onComplete = resolve;
        client.onError = (m) => reject(new Error(m));
        client.generateQuestion({
          apiKey: 'test-key',
          model: 'models/gemini-4-live',
          userIdea: 'Hỏi về timeline',
          stageSummariesText: [],
          summaryNotesText: ['[00:00 – 00:30] Cutover ngày mai'],
          recentOriginalLines: ['Cutover is tomorrow'],
          glossary: '',
        });
      });

      expect(answer).toContain('Kết quả Audio Fallback thành công');
      expect(MockWebSocket.instances).toHaveLength(2);
      client.disconnect();
    } finally {
      (globalThis as unknown as { WebSocket: unknown }).WebSocket = origWS;
    }
  });

  it('LiveTranslateClient falls back when contextWindowCompression is rejected (1007) and guards send backpressure', async () => {
    class TranslateMockWebSocket {
      static instances: TranslateMockWebSocket[] = [];
      static OPEN = 1;
      readyState = 1;
      bufferedAmount = 0;
      sent: string[] = [];
      onopen: (() => void) | null = null;
      onmessage: ((ev: { data: string }) => void) | null = null;
      onerror: (() => void) | null = null;
      onclose: ((ev: { code: number; reason: string }) => void) | null = null;

      constructor(_url: string) {
        TranslateMockWebSocket.instances.push(this);
        queueMicrotask(() => {
          this.onopen?.();
        });
      }

      send(data: string): void {
        this.sent.push(data);
        const parsed = JSON.parse(data) as {
          setup?: { contextWindowCompression?: unknown };
        };
        if (parsed.setup) {
          if (parsed.setup.contextWindowCompression) {
            queueMicrotask(() => {
              this.onclose?.({ code: 1007, reason: 'Invalid contextWindowCompression field' });
            });
          } else {
            queueMicrotask(() => {
              this.onmessage?.({ data: JSON.stringify({ setupComplete: {} }) });
            });
          }
        }
      }

      close(_code?: number): void {
        this.readyState = 3;
      }
    }

    const origWS = globalThis.WebSocket;
    TranslateMockWebSocket.instances = [];
    (globalThis as unknown as { WebSocket: unknown }).WebSocket = TranslateMockWebSocket;
    try {
      const client = new LiveTranslateClient({ maxBufferedBytes: 1024 });
      await new Promise<void>((resolve) => {
        client.onStateChange = (state) => {
          if (state.kind === 'connected') resolve();
        };
        client.connect({
          apiKey: 'test-key',
          model: 'models/gemini-4-live-translate',
          targetLanguageCode: 'vi',
          glossary: '',
        });
      });

      expect(TranslateMockWebSocket.instances).toHaveLength(2);
      const firstSetup = JSON.parse(TranslateMockWebSocket.instances[0].sent[0]);
      const secondSetup = JSON.parse(TranslateMockWebSocket.instances[1].sent[0]);
      expect(firstSetup.setup.contextWindowCompression).toEqual({ slidingWindow: {} });
      expect(secondSetup.setup.contextWindowCompression).toBeUndefined();

      const activeSocket = TranslateMockWebSocket.instances[1];
      activeSocket.bufferedAmount = 0;
      client.sendAudioChunk('AQID');
      expect(activeSocket.sent).toHaveLength(2);

      // When bufferedAmount exceeds maxBufferedBytes, stale frames are dropped instead of piling up
      activeSocket.bufferedAmount = 4096;
      client.sendAudioChunk('BAUG');
      expect(activeSocket.sent).toHaveLength(2);

      client.disconnect();
    } finally {
      (globalThis as unknown as { WebSocket: unknown }).WebSocket = origWS;
    }
  });

  it('LiveTranslateClient carries dynamicContext across glossary rotations and Refiner enqueueOnDemand works standalone', async () => {
    class ContextMockWebSocket {
      static instances: ContextMockWebSocket[] = [];
      static OPEN = 1;
      readyState = 1;
      bufferedAmount = 0;
      sent: string[] = [];
      onopen: (() => void) | null = null;
      onmessage: ((ev: { data: string }) => void) | null = null;
      onerror: (() => void) | null = null;
      onclose: ((ev: { code: number; reason: string }) => void) | null = null;

      constructor(_url: string) {
        ContextMockWebSocket.instances.push(this);
        queueMicrotask(() => {
          this.onopen?.();
        });
      }

      send(data: string): void {
        this.sent.push(data);
        const parsed = JSON.parse(data) as { setup?: unknown; clientContent?: unknown };
        if (parsed.setup) {
          queueMicrotask(() => {
            this.onmessage?.({ data: JSON.stringify({ setupComplete: {} }) });
          });
        } else if (parsed.clientContent) {
          queueMicrotask(() => {
            this.onmessage?.({
              data: JSON.stringify({
                serverContent: {
                  modelTurn: { parts: [{ text: 'Bản dịch đã chuẩn hóa theo Upchain pre-prod 2' }] },
                  turnComplete: true,
                },
              }),
            });
          });
        }
      }

      close(_code?: number): void {
        this.readyState = 3;
      }
    }

    const origWS = globalThis.WebSocket;
    ContextMockWebSocket.instances = [];
    (globalThis as unknown as { WebSocket: unknown }).WebSocket = ContextMockWebSocket;
    try {
      const translate = new LiveTranslateClient();
      await new Promise<void>((resolve) => {
        translate.onStateChange = (s) => {
          if (s.kind === 'connected') resolve();
        };
        translate.connect({
          apiKey: 'test-key',
          model: 'models/gemini-4-live-translate',
          targetLanguageCode: 'vi',
          glossary: 'Upchain',
        });
      });

      translate.updateDynamicContext('- Reviewing EUDR test tenant access.');
      await new Promise<void>((resolve) => {
        translate.onStateChange = (s) => {
          if (s.kind === 'connected') resolve();
        };
        translate.updateGlossary('Upchain, pre-prod 2, Fabien', true);
      });

      expect(ContextMockWebSocket.instances).toHaveLength(2);
      const rotatedSetup = JSON.parse(ContextMockWebSocket.instances[1].sent[0]);
      const rotatedPrompt = rotatedSetup.setup.systemInstruction.parts[0].text as string;
      expect(rotatedPrompt).toContain('Upchain, pre-prod 2, Fabien');
      expect(rotatedPrompt).toContain('Ongoing meeting context');
      expect(rotatedPrompt).toContain('EUDR test tenant access');
      translate.disconnect();

      const refiner = new LiveTranslationRefinerClient();
      const refined = await new Promise<{ id: string; text: string }>((resolve) => {
        refiner.onRefinedTranslation = (id, text) => resolve({ id, text });
        refiner.enqueueOnDemand(
          {
            apiKey: 'test-key',
            model: 'models/gemini-4-live',
            targetLanguageCode: 'vi',
            glossary: 'Upchain',
          },
          {
            viEntryID: 'vi-on-demand',
            sentence: 'Use pre-prod 2 in Upchain.',
            draftTranslation: 'Dùng pre-prod 2 ở option.',
            recentOriginal: [],
            summaryBullets: ['Upchain test setup'],
          }
        );
      });
      expect(refined.id).toBe('vi-on-demand');
      expect(refined.text).toContain('Upchain pre-prod 2');
      refiner.disconnect();
    } finally {
      (globalThis as unknown as { WebSocket: unknown }).WebSocket = origWS;
    }
  });
});

describe('SmoothText Pacer, TelemetryStore & Settings', () => {
  it('preserves Vietnamese diacritic grapheme clusters and attaches trailing whitespace', () => {
    const graphemes = splitGraphemes('Và phong tiếng Việt mượt');
    const offsets = buildGraphemeStepOffsets(graphemes);
    const steps: string[] = [];
    let prev = 0;
    for (const end of offsets) {
      steps.push(graphemes.slice(prev, end).join(''));
      prev = end;
    }
    expect(steps.slice(0, 4)).toEqual(['V', 'à ', 'p', 'h']);
    expect(steps.join('')).toBe('Và phong tiếng Việt mượt');

    // Word tokenizer remains intact for Refiner word-prefix matching and CJK
    const viTokens = tokenizeForSmoothReveal('Xin chào, hệ thống hoạt động tốt!');
    expect(viTokens).toEqual(['Xin ', 'chào, ', 'hệ ', 'thống ', 'hoạt ', 'động ', 'tốt!']);
    const cjkTokens = tokenizeForSmoothReveal('今日は会議を始めます。');
    expect(cjkTokens.length).toBeGreaterThanOrEqual(4);
    expect(cjkTokens.join('')).toBe('今日は会議を始めます。');
  });

  it('scales adaptive ms/char curve, blends EMA arrival rate, and flushes on final', () => {
    expect(computeAdaptiveMsPerChar(6, false, null)).toBe(52);
    expect(computeAdaptiveMsPerChar(20, false, null)).toBe(40);
    expect(computeAdaptiveMsPerChar(45, false, null)).toBe(28);
    expect(computeAdaptiveMsPerChar(85, false, null)).toBe(19);
    expect(computeAdaptiveMsPerChar(20, true, null)).toBeLessThanOrEqual(24);
    expect(computeAdaptiveMsPerChar(180, false, null) * 180).toBeLessThanOrEqual(1600);

    // EMA blending keeps pace smooth across slow speech (~55ms/char)
    const emaBlended = computeAdaptiveMsPerChar(10, false, 55);
    expect(emaBlended).toBeGreaterThan(52);
    expect(emaBlended).toBeLessThanOrEqual(72);
  });

  it('emits first grapheme at t=0, tracks EMA, never snaps across chunks, and handles smoothReplace/split', () => {
    let state = createSmoothRevealState('', false);
    state = syncSmoothRevealTarget(state, 'Một hai ba bốn', { nowMs: 1000 });
    expect(getSmoothDisplayedText(state)).toBe('');

    // Pre-seeded carry allows first grapheme to appear immediately at t=0 (16ms tick)
    const tick0 = stepSmoothReveal(state, 16, false);
    state = tick0.state;
    expect(tick0.newlyRevealed).toBe('M');
    expect(tick0.isCaughtUp).toBe(false);

    // Extend while streaming with nowMs: updates EMA and preserves displayed offset
    state = syncSmoothRevealTarget(state, 'Một hai ba bốn năm sáu', { nowMs: 1600 });
    expect(getSmoothDisplayedText(state)).toBe('M');
    expect(state.observedMsPerChar).not.toBeNull();

    // Drain remaining graphemes under final flush
    for (let i = 0; i < 40 && !isSmoothRevealCaughtUp(state); i += 1) {
      state = stepSmoothReveal(state, 50, true).state;
    }
    expect(isSmoothRevealCaughtUp(state)).toBe(true);
    expect(getSmoothDisplayedText(state)).toBe('Một hai ba bốn năm sáu');

    // Regression: append new chunk after catching up MUST NOT snap
    let multi = createSmoothRevealState('', false);
    multi = syncSmoothRevealTarget(multi, 'Xin chào', { nowMs: 2000 });
    for (let i = 0; i < 15 && !isSmoothRevealCaughtUp(multi); i += 1) {
      multi = stepSmoothReveal(multi, 50, true).state;
    }
    expect(isSmoothRevealCaughtUp(multi)).toBe(true);
    expect(getSmoothDisplayedText(multi)).toBe('Xin chào');

    multi = syncSmoothRevealTarget(multi, 'Xin chào các bạn hôm nay', { nowMs: 2600 });
    expect(isSmoothRevealCaughtUp(multi)).toBe(false);
    expect(getSmoothDisplayedText(multi)).toBe('Xin chào');

    const nextTick = stepSmoothReveal(multi, 60, false);
    multi = nextTick.state;
    expect(nextTick.newlyRevealed).toBe(' c');
    expect(getSmoothDisplayedText(multi)).toBe('Xin chào c');
    expect(isSmoothRevealCaughtUp(multi)).toBe(false);

    // Prefix shrink (after paragraph split) clamps cleanly without re-typing
    const shrunk = syncSmoothRevealTarget(
      createSmoothRevealState('Đoạn một kết thúc. Đoạn hai mới', true),
      'Đoạn một kết thúc.'
    );
    expect(isSmoothRevealCaughtUp(shrunk)).toBe(true);
    expect(getSmoothDisplayedText(shrunk)).toBe('Đoạn một kết thúc.');

    // smoothReplace preserves shared leading words and glides refined tail grapheme-by-grapheme
    let refined = createSmoothRevealState('Chúng ta cần check site', true);
    refined = syncSmoothRevealTarget(refined, 'Chúng ta cần kiểm tra địa điểm', {
      smoothReplace: true,
    });
    expect(isSmoothRevealCaughtUp(refined)).toBe(false);
    expect(getSmoothDisplayedText(refined)).toBe('Chúng ta cần ');
    const refTick = stepSmoothReveal(refined, 16, false);
    expect(refTick.newlyRevealed).toBe('ki');
    expect(refTick.isCaughtUp).toBe(false);

    // Placeholder replacement starts fresh from "" when zero leading words match
    let placeholder = createSmoothRevealState('Đang dịch chuẩn theo ngữ cảnh...', true);
    placeholder = syncSmoothRevealTarget(placeholder, 'Tôi đồng ý với kế hoạch này.', {
      smoothReplace: true,
    });
    expect(isSmoothRevealCaughtUp(placeholder)).toBe(false);
    expect(getSmoothDisplayedText(placeholder)).toBe('');
  });

  it('splits long live transcript paragraphs cleanly at sentence boundaries or whitespace', () => {
    expect(splitLongLiveTranscript('Câu ngắn dưới ngưỡng.')).toBeNull();

    const twoSentences =
      'Chúng ta đang xem xét lại toàn bộ phần đèn LED mới trên mẫu xe CX5 thế hệ năm nay với nhiều chi tiết thiết kế thể thao rất nổi bật và sắc nét hơn hẳn đời trước đó rất nhiều. Ngoài ra cụm đèn sau cũng đang kéo dài thêm';
    const sentenceSplit = splitLongLiveTranscript(twoSentences);
    expect(sentenceSplit).not.toBeNull();
    expect(sentenceSplit?.completed.endsWith('rất nhiều.')).toBe(true);
    expect(sentenceSplit?.remainder).toBe('Ngoài ra cụm đèn sau cũng đang kéo dài thêm');

    const runOn = Array.from({ length: 70 }, (_, i) => `word${i}`).join(' ');
    const hardSplit = splitLongLiveTranscript(runOn);
    expect(hardSplit).not.toBeNull();
    expect(hardSplit!.completed.length).toBeLessThanOrEqual(305);
    expect(hardSplit!.remainder).toBeTruthy();
  });

  it('notifies telemetry subscribers independently for audioLevel and elapsedSeconds', () => {
    let audioCalls = 0;
    let elapsedCalls = 0;
    const unsubAudio = telemetryStore.subscribeAudioLevel(() => {
      audioCalls += 1;
    });
    const unsubElapsed = telemetryStore.subscribeElapsedSeconds(() => {
      elapsedCalls += 1;
    });

    try {
      telemetryStore.setAudioLevel(0.12);
      telemetryStore.setAudioLevel(0.45);
      expect(audioCalls).toBe(2);
      expect(elapsedCalls).toBe(0);
      expect(telemetryStore.getAudioLevel()).toBeCloseTo(0.45, 3);

      telemetryStore.setElapsedSeconds(15);
      expect(elapsedCalls).toBe(1);
      expect(audioCalls).toBe(2);
      expect(telemetryStore.getElapsedSeconds()).toBe(15);
    } finally {
      unsubAudio();
      unsubElapsed();
      telemetryStore.setAudioLevel(0);
      telemetryStore.setElapsedSeconds(0);
    }
  });

  it('defaults enableSmoothStreaming to true, filterOffTopicChatter to false, and enableContextRefiner to false', () => {
    const defaults = createDefaultSettings();
    expect(defaults.enableSmoothStreaming).toBe(true);
    expect(defaults.filterOffTopicChatter).toBe(false);
    expect(defaults.enableContextRefiner).toBe(false);
  });

  it('detects [SKIP] sentinels and gates off-topic noise filtering behind filterOffTopicChatter', () => {
    expect(SummaryBulletParser.isSkippedInterval('[SKIP]')).toBe(true);
    expect(SummaryBulletParser.isSkippedInterval('SKIP.')).toBe(true);
    expect(SummaryBulletParser.isSkippedInterval('- [SKIP]')).toBe(true);
    expect(SummaryBulletParser.isSkippedInterval('[BỎ QUA]')).toBe(true);
    expect(SummaryBulletParser.isSkippedInterval('NO_RELEVANT_CONTENT')).toBe(true);
    expect(SummaryBulletParser.isSkippedInterval('- Chốt kế hoạch Q4')).toBe(false);
    expect(SummaryBulletParser.isSkippedInterval('')).toBe(false);

    expect(SummaryBulletParser.isStreamingSkipPrefix('[SK')).toBe(true);
    expect(SummaryBulletParser.isStreamingSkipPrefix('[BỎ')).toBe(true);
    expect(SummaryBulletParser.isStreamingSkipPrefix('- Chốt')).toBe(false);

    expect(SummaryBulletParser.parseBullets('[SKIP]')).toEqual([]);
    expect(SummaryBulletParser.parseBullets('- [SKIP]\n- Chốt migration SLA')).toEqual([
      'Chốt migration SLA',
    ]);

    const defaultSetup = JSON.parse(
      buildSummarySetupJSON({
        model: 'models/gemini-4-live',
        targetLanguageCode: 'vi',
        glossary: '',
      })
    );
    expect(defaultSetup.setup.systemInstruction.parts[0].text).not.toContain('[SKIP]');

    const defaultPrompt = buildIntervalNotesPrompt({
      previousContextLines: [],
      windowLines: ['How was dinner? Let us chat about travel plans.'],
      timeRangeLabel: '00:30 – 01:00',
      glossary: '',
      targetLanguageCode: 'en',
      recentWorkBullets: ['Staging cluster migration agreed'],
    });
    expect(defaultPrompt).not.toContain('[SKIP]');
    expect(defaultPrompt).not.toContain('topic anchor');

    const defaultMinutesBody = JSON.parse(
      buildMeetingMinutesGenerateContentBody({
        model: 'gemini-4-hydrogen',
        targetLanguageCode: 'vi',
        stageSummariesText: [],
        recentSummaryNotesText: ['[00:00 – 00:30] Chốt schema API'],
        fallbackTranscriptLines: [],
        questionHistoryText: [],
        metadata: {
          title: 'Weekly Sync',
          attendeesHint: '',
          endedAtMs: Date.now(),
          durationSeconds: 30,
          sourceName: 'System Audio',
          targetLanguageCode: 'vi',
          translationDomainID: 'general',
        },
        glossary: '',
      })
    );
    expect(defaultMinutesBody.systemInstruction.parts[0].text).not.toContain('LOẠI BỎ TRIỆT ĐỂ');

    const filteredSetup = JSON.parse(
      buildSummarySetupJSON({
        model: 'models/gemini-4-live',
        targetLanguageCode: 'vi',
        glossary: '',
        filterOffTopicChatter: true,
      })
    );
    expect(filteredSetup.setup.systemInstruction.parts[0].text).toContain('[SKIP]');
    expect(filteredSetup.setup.systemInstruction.parts[0].text).toContain('Quy tắc an toàn');

    const filteredPrompt = buildIntervalNotesPrompt({
      previousContextLines: [],
      windowLines: ['How was lunch? Let us confirm the API freeze date.'],
      timeRangeLabel: '01:00 – 01:30',
      glossary: '',
      targetLanguageCode: 'en',
      recentWorkBullets: ['Staging cluster migration agreed'],
      filterOffTopicChatter: true,
    });
    expect(filteredPrompt).toContain('Staging cluster migration agreed');
    expect(filteredPrompt).toContain('topic anchor');
    expect(filteredPrompt).toContain('[SKIP]');
    expect(filteredPrompt).toContain('Safety rule');

    const filteredMinutesBody = JSON.parse(
      buildMeetingMinutesGenerateContentBody({
        model: 'gemini-4-hydrogen',
        targetLanguageCode: 'vi',
        stageSummariesText: [],
        recentSummaryNotesText: ['[00:00 – 00:30] Chốt schema API'],
        fallbackTranscriptLines: [],
        questionHistoryText: [],
        metadata: {
          title: 'Weekly Sync',
          attendeesHint: '',
          endedAtMs: Date.now(),
          durationSeconds: 30,
          sourceName: 'System Audio',
          targetLanguageCode: 'vi',
          translationDomainID: 'general',
        },
        glossary: '',
        filterOffTopicChatter: true,
      })
    );
    expect(filteredMinutesBody.systemInstruction.parts[0].text).toContain('LOẠI BỎ TRIỆT ĐỂ');
  });

  it('provides safe Google Drive sync defaults, naming, folder extraction, and multipart helpers', () => {
    const defaults = createDefaultSettings('/tmp/Sessions');
    expect(defaults.enableGoogleDriveSync).toBe(false);
    expect(defaults.googleDriveRootFolderName).toBe('Summary');
    expect(defaults.googleDriveRootFolderID).toBe('');
    expect(defaults.googleDriveUseFullScope).toBe(false);
    expect(defaults.googleDriveSyncDocx).toBe(true);
    expect(defaults.googleDriveSyncPdf).toBe(false);
    expect(defaults.googleDriveSyncMarkdown).toBe(false);
    expect(selectedGoogleDriveMinutesFormats(defaults)).toEqual(['docx']);
    expect(
      selectedGoogleDriveMinutesFormats({
        googleDriveSyncDocx: false,
        googleDriveSyncPdf: false,
        googleDriveSyncMarkdown: false,
      })
    ).toEqual(['docx']);

    expect(GoogleDriveFileNaming.extractFolderID('  ')).toBeNull();
    expect(GoogleDriveFileNaming.extractFolderID('1AbCDefGhIJkLmNoPqRsTuVwXyZ_123')).toBe(
      '1AbCDefGhIJkLmNoPqRsTuVwXyZ_123'
    );
    expect(
      GoogleDriveFileNaming.extractFolderID(
        'https://drive.google.com/drive/folders/1AbCDefGhIJkLmNoPqRsTuVwXyZ_123?usp=sharing'
      )
    ).toBe('1AbCDefGhIJkLmNoPqRsTuVwXyZ_123');
    expect(
      GoogleDriveFileNaming.extractFolderID(
        'https://drive.google.com/drive/u/0/folders/1XyZ_9876543210abcd'
      )
    ).toBe('1XyZ_9876543210abcd');

    const dtMs = new Date(2026, 11, 12, 9, 45, 0).getTime();
    expect(GoogleDriveFileNaming.dailyFolderName(dtMs)).toBe('20261212');
    expect(GoogleDriveFileNaming.dateTimePrefix(dtMs)).toBe('20261212_0945');

    const mdWithSubject = '# BIÊN BẢN CUỘC HỌP\n**Chủ đề:** Họp chốt tiến độ API Q4 / Staging\n';
    expect(GoogleDriveFileNaming.resolveMeetingTitle(null, mdWithSubject, true)).toBe(
      'Họp chốt tiến độ API Q4 Staging'
    );
    expect(GoogleDriveFileNaming.resolveMeetingTitle('Sprint 12: Review?', mdWithSubject, true)).toBe(
      'Sprint 12 Review'
    );
    expect(
      GoogleDriveFileNaming.resolveMeetingTitle('', '# BIÊN BẢN CUỘC HỌP\n## I. Thông tin chung', true)
    ).toBe('Cuộc họp');

    expect(GoogleDriveFileNaming.transcriptFileName(dtMs, 'Họp chốt API Q4', true)).toBe(
      '20261212_0945 - Họp chốt API Q4 - Transcript & Dịch.md'
    );
    expect(GoogleDriveFileNaming.minutesFileName(dtMs, 'Họp chốt API Q4', 'docx', true)).toBe(
      '20261212_0945 - Họp chốt API Q4 - Biên bản.docx'
    );
    expect(GoogleDriveFileNaming.minutesFileName(dtMs, 'API Kickoff', 'pdf', false)).toBe(
      '20261212_0945 - API Kickoff - Minutes.pdf'
    );

    expect(GoogleDriveFileNaming.escapeDriveQueryLiteral("Q4 'Sync' \\ test")).toBe(
      "Q4 \\'Sync\\' \\\\ test"
    );

    const body = GoogleDriveFileNaming.buildMultipartUploadBody(
      '{"name":"a.md"}',
      'text/markdown',
      new TextEncoder().encode('hello'),
      'B123'
    );
    const decoded = new TextDecoder().decode(body);
    expect(decoded).toContain('--B123\r\nContent-Type: application/json');
    expect(decoded).toContain('hello\r\n--B123--');

    expect(
      isTokenExpiredOrExpiringSoon(
        { accessToken: 'tok', refreshToken: 'ref', expiresAtMs: 100_000, grantedScope: '' },
        50_000
      )
    ).toBe(true);
    expect(
      isTokenExpiredOrExpiringSoon(
        { accessToken: 'tok', refreshToken: 'ref', expiresAtMs: 200_000, grantedScope: '' },
        50_000
      )
    ).toBe(false);

    const builtInResolved = GoogleDriveOAuthConfig.resolve(
      {
        googleDriveClientID: '   ',
        googleDriveClientSecret: '',
        googleDriveUseFullScope: true,
      },
      { clientID: 'builtin-id', clientSecret: 'builtin-sec' }
    );
    expect(builtInResolved).toEqual({
      clientID: 'builtin-id',
      clientSecret: 'builtin-sec',
      isCustom: false,
      useFullScope: false,
    });

    const customResolved = GoogleDriveOAuthConfig.resolve(
      {
        googleDriveClientID: 'custom-id',
        googleDriveClientSecret: 'custom-sec',
        googleDriveUseFullScope: true,
      },
      { clientID: 'builtin-id', clientSecret: 'builtin-sec' }
    );
    expect(customResolved).toEqual({
      clientID: 'custom-id',
      clientSecret: 'custom-sec',
      isCustom: true,
      useFullScope: true,
    });
  });

  it('parses teleprompter scripts with Vietnamese đ folding, CJK splitting, and monotonic anti-jump alignment', () => {
    const dScript = parseTeleprompterScript('Đường đi đúng đắn.');
    expect(dScript.tokens.map((tok) => tok.normalizedFolded)).toEqual([
      'duong',
      'di',
      'dung',
      'dan',
    ]);
    expect(dScript.tokens[3].pauseWeight).toBe(1.75);

    const cjkScript = parseTeleprompterScript('今日はプレゼンです。');
    expect(cjkScript.speakableCount).toBeGreaterThan(3);

    const text =
      'Xin chào mọi người, hôm nay chúng ta cùng tổng kết tiến độ triển khai hệ thống thanh toán mới cho quý bốn.';
    const script = parseTeleprompterScript(text);
    const aligner = new TeleprompterAligner(script);

    expect(aligner.applySpokenText('xin chào mọi người', true)).toBe(4);
    // Single-word hallucination far ahead should not falsely jump
    expect(aligner.applySpokenText('mới', false)).toBe(4);
    // Deliberate 3-word skip catches up
    expect(aligner.applySpokenText('tổng kết tiến độ', false)).toBeGreaterThanOrEqual(11);

    aligner.seek(2);
    expect(aligner.cursorIndex).toBe(2);
    const range = activeSentenceRange(script, 2);
    expect(range).not.toBeNull();
    expect(teleprompterProgress(script, 0)).toBe(0);
    expect(estimatedRemainingSeconds(script, 0, 140)).toBeGreaterThan(0);

    aligner.reset();
    expect(aligner.cursorIndex).toBe(0);

    const defaults = createDefaultSettings();
    expect(defaults.teleprompterScript).toBe('');
    expect(defaults.teleprompterWPM).toBe(140);
    expect(defaults.teleprompterFontSize).toBe(16);
  });

  it('parses markdown slide headings, non-spoken notes, inline cues, and emphasis cleanly', () => {
    const md = [
      '# Slide 1: **Intro**',
      '> Pause 2 seconds and smile',
      '[Slide 1 cue]',
      '<!-- Hidden HTML reminder -->',
      '---',
      'Hello **world**, welcome to *our* `v2` [click next slide] demo with [API docs](https://example.com).',
      '# Slide 2: Metrics',
      '- Latency dropped by **18%**',
      '1. Deployed cleanly',
    ].join('\n');

    const script = parseTeleprompterScript(md);
    const headings = script.blocks.filter((b) => b.kind.type === 'heading');
    expect(headings).toHaveLength(2);
    expect(headings[0].kind).toEqual({ type: 'heading', level: 1, text: 'Slide 1: Intro' });

    const notes = script.blocks.filter((b) => b.kind.type === 'note');
    expect(notes).toHaveLength(3);
    expect(script.blocks.some((b) => b.kind.type === 'divider')).toBe(true);

    const bullets = script.blocks.filter((b) => b.kind.type === 'bullet');
    expect(bullets).toHaveLength(2);

    const inlineCues = script.tokens.filter((tok) => tok.kind === 'cue');
    expect(inlineCues).toHaveLength(1);
    expect(inlineCues[0].displayText).toBe('click next slide');
    expect(inlineCues[0].isSpeakable).toBe(false);

    expect(script.tokens.some((t) => t.displayText === 'API' && t.isSpeakable)).toBe(true);
    expect(script.tokens.some((t) => t.displayText === 'docs.' && t.isSpeakable)).toBe(true);
    expect(script.tokens.some((t) => t.displayText.includes('example.com'))).toBe(false);
    expect(script.tokens.some((t) => t.normalizedFolded === 'world' && t.isBold)).toBe(true);
    expect(script.tokens.some((t) => t.normalizedFolded === 'our' && t.isItalic)).toBe(true);
    expect(script.tokens.some((t) => t.normalizedFolded === 'v2' && t.isCode)).toBe(true);

    const aligner = new TeleprompterAligner(script);
    expect(activeHeadingBlockID(script, aligner.cursorIndex)).toBe(headings[0].id);

    // Seeking onto an inline cue skips immediately to the next spoken word
    aligner.seek(inlineCues[0].id);
    expect(aligner.cursorIndex).toBeGreaterThan(inlineCues[0].id);
    expect(script.tokens[aligner.cursorIndex].isSpeakable).toBe(true);

    // Seeking onto Slide 2 heading activates Slide 2 banner and jumps to "Latency"
    aligner.seek(headings[1].anchorTokenIndex);
    expect(activeHeadingBlockID(script, aligner.cursorIndex)).toBe(headings[1].id);
    expect(script.tokens[aligner.cursorIndex].normalizedFolded).toBe('latency');

    const cleanedImport = sanitizeImportedScriptText('\uFEFF# Slide 1\r\nHello **world**.');
    expect(cleanedImport).toBe('# Slide 1\nHello **world**.');
    const importedParsed = parseTeleprompterScript(cleanedImport);
    expect(importedParsed.blocks[0].kind).toEqual({ type: 'heading', level: 1, text: 'Slide 1' });
  });

  it('computes Mini tab expansion state and clamped window dimensions', () => {
    expect(isExpandedMiniTab('translation')).toBe(false);
    expect(isExpandedMiniTab('original')).toBe(false);
    expect(isExpandedMiniTab('summary')).toBe(false);
    expect(isExpandedMiniTab('questions')).toBe(true);
    expect(isExpandedMiniTab('teleprompter')).toBe(true);

    expect(resolveMiniTargetDimensions(false)).toEqual({
      width: MINI_DEFAULT_WIDTH,
      height: MINI_COMPACT_HEIGHT,
    });
    expect(resolveMiniTargetDimensions(true)).toEqual({
      width: MINI_DEFAULT_WIDTH,
      height: MINI_EXPANDED_HEIGHT,
    });

    // Preserves custom width (clamped >= MINI_MIN_WIDTH) and saved heights
    expect(resolveMiniTargetDimensions(true, 420, 92, 310)).toEqual({
      width: MINI_MIN_WIDTH,
      height: 310,
    });
    expect(resolveMiniTargetDimensions(false, 860, 92, 310)).toEqual({
      width: 860,
      height: 92,
    });
    // Clamps out-of-range saved heights safely
    expect(resolveMiniTargetDimensions(true, 800, 92, 999)).toEqual({
      width: 800,
      height: 640,
    });
    expect(resolveMiniTargetDimensions(false, 800, 40, 310)).toEqual({
      width: 800,
      height: 70,
    });
  });

  it('keeps long Vietnamese paragraphs in one block without mid-sentence split and preserves standalone em-dash', () => {
    const paragraph =
      'Nhờ vậy, mọi hướng dẫn hôm nay đều bám sát thực tế vận hành tại nhà máy — từ lúc đăng ký trên `Optchain`, chuẩn hoá dữ liệu chất lượng và truy xuất nguồn gốc cho đến báo cáo và hỗ trợ áp dụng. Bây giờ, chúng ta cùng điểm qua các mốc thời gian quan trọng.';
    const script = parseTeleprompterScript(paragraph);

    expect(script.tokens.length).toBeGreaterThan(45);
    expect(script.blocks).toHaveLength(1);

    expect(script.tokens.some((tok) => tok.displayText === 'máy' && tok.isSpeakable)).toBe(true);
    expect(script.tokens.some((tok) => tok.displayText === 'máy—')).toBe(false);
    const dashIndex = script.tokens.findIndex((tok) => tok.displayText === '—');
    expect(dashIndex).toBeGreaterThan(0);
    expect(script.tokens[dashIndex].isSpeakable).toBe(false);

    expect(
      script.tokens.some((tok) => tok.displayText === 'Optchain,' && tok.isCode && tok.isSpeakable)
    ).toBe(true);

    const aligner = new TeleprompterAligner(script);
    aligner.seek(dashIndex - 1);
    expect(script.tokens[aligner.cursorIndex].displayText).toBe('máy');
    expect(aligner.advanceOneWord()).toBe(true);
    expect(script.tokens[aligner.cursorIndex].displayText).toBe('từ');
  });
});
