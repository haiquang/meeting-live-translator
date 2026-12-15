import { DEFAULT_TRANSLATION_DOMAIN_ID } from '../models/domains';
import { ConnectionState } from '../models/types';
import {
  buildClientTextTurnJSON,
  buildIntervalNotesPrompt,
  buildQuestionCoachSetupJSON,
  buildSpokenQuestionPrompt,
  buildRealtimeAudioJSON,
  buildRefineSetupJSON,
  buildRefineTranslationPrompt,
  buildStageCompressionPrompt,
  buildSummarySetupJSON,
  buildTranslateSetupJSON,
  geminiWebSocketURL,
  parseServerMessage,
} from './geminiProtocol';

async function decodeWsData(data: unknown): Promise<string | null> {
  if (typeof data === 'string') return data;
  if (typeof Blob !== 'undefined' && data instanceof Blob) {
    return await data.text();
  }
  if (data instanceof ArrayBuffer) {
    return new TextDecoder().decode(data);
  }
  return null;
}

export class ReconnectAudioBuffer {
  private readonly maxChunks: number;
  private chunks: string[] = [];

  constructor(maxChunks = 30) {
    this.maxChunks = Math.max(1, maxChunks);
  }

  append(chunkBase64: string): void {
    this.chunks.push(chunkBase64);
    if (this.chunks.length > this.maxChunks) {
      this.chunks.splice(0, this.chunks.length - this.maxChunks);
    }
  }

  drainAll(): string[] {
    const drained = this.chunks;
    this.chunks = [];
    return drained;
  }

  clear(): void {
    this.chunks = [];
  }

  get count(): number {
    return this.chunks.length;
  }
}

export class LiveTranslateClient {
  onStateChange?: (state: ConnectionState) => void;
  onInputTranscript?: (text: string) => void;
  onOutputTranslation?: (text: string) => void;
  onTurnComplete?: () => void;

  private ws: WebSocket | null = null;
  private isSetupComplete = false;
  private isConnecting = false;
  private shouldReconnect = false;
  private useContextWindowCompression = true;
  private retryAttempt = 0;
  private readonly maxRetries = 6;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private audioBuffer = new ReconnectAudioBuffer(30);

  private readonly softRotationMs: number;
  private readonly hardRotationMs: number;
  private readonly maxBufferedBytes: number;
  private readonly maxConsecutiveDroppedChunks = 25;
  private readonly initialContextWarmupMs = 90_000;
  private sessionOpenedAtMs: number | null = null;
  private consecutiveDroppedChunks = 0;

  private apiKey = '';
  private model = 'models/gemini-4-live-translate';
  private targetLanguageCode = 'vi';
  private translationDomainID = DEFAULT_TRANSLATION_DOMAIN_ID;
  private glossary = '';
  private dynamicContext = '';
  private hasAppliedInitialDynamicContext = false;
  private pendingContextRotation = false;
  private enableTranslationOutput = true;

  constructor(options?: {
    softRotationMs?: number;
    hardRotationMs?: number;
    maxBufferedBytes?: number;
  }) {
    this.softRotationMs = Math.max(30_000, options?.softRotationMs ?? 360_000);
    this.hardRotationMs = Math.max(this.softRotationMs + 15_000, options?.hardRotationMs ?? 450_000);
    this.maxBufferedBytes = Math.max(1024, options?.maxBufferedBytes ?? 64 * 1024);
  }

  get isTranslationOutputEnabled(): boolean {
    return this.enableTranslationOutput;
  }

  connect(params: {
    apiKey: string;
    model: string;
    targetLanguageCode: string;
    translationDomainID?: string;
    glossary: string;
    enableTranslationOutput?: boolean;
    dynamicContext?: string;
  }): void {
    this.apiKey = params.apiKey;
    this.model = params.model;
    this.targetLanguageCode = params.targetLanguageCode;
    this.translationDomainID = params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    this.glossary = params.glossary;
    this.dynamicContext = (params.dynamicContext ?? '').trim();
    this.hasAppliedInitialDynamicContext = this.dynamicContext.length > 0;
    this.pendingContextRotation = false;
    this.enableTranslationOutput = params.enableTranslationOutput ?? true;
    this.shouldReconnect = true;
    this.useContextWindowCompression = true;
    this.retryAttempt = 0;
    this.sessionOpenedAtMs = null;
    this.consecutiveDroppedChunks = 0;
    this.audioBuffer.clear();
    this.openSocket();
  }

  updateDynamicContext(context: string): void {
    const trimmed = context.trim();
    this.dynamicContext = trimmed;
    if (trimmed.length > 0 && !this.hasAppliedInitialDynamicContext) {
      this.pendingContextRotation = true;
    }
  }

  updateGlossary(newGlossary: string, applyImmediately = true): void {
    this.glossary = newGlossary;
    if (applyImmediately && this.shouldReconnect && this.isSetupComplete) {
      this.rotateSession();
    }
  }

  disconnect(): void {
    this.shouldReconnect = false;
    this.clearReconnectTimer();
    this.sessionOpenedAtMs = null;
    this.consecutiveDroppedChunks = 0;
    this.audioBuffer.clear();
    this.closeSocket();
    this.onStateChange?.({ kind: 'disconnected' });
  }

  resetTransport(): void {
    this.clearReconnectTimer();
    this.closeSocket();
    if (!this.shouldReconnect) {
      this.onStateChange?.({ kind: 'disconnected' });
    }
  }

  reconnectNowIfNeeded(): void {
    if (!this.shouldReconnect || !this.apiKey) return;
    if (this.ws && this.isSetupComplete && this.ws.readyState === WebSocket.OPEN) return;
    this.clearReconnectTimer();
    this.retryAttempt = 0;
    this.openSocket();
  }

  sendAudioChunk(pcm16Base64: string): void {
    if (!this.shouldReconnect) return;
    if (!this.ws || !this.isSetupComplete || this.ws.readyState !== WebSocket.OPEN) {
      this.audioBuffer.append(pcm16Base64);
      return;
    }
    if (this.shouldRotateSession(false)) {
      this.audioBuffer.append(pcm16Base64);
      this.rotateSession();
      return;
    }
    if ((this.ws.bufferedAmount ?? 0) > this.maxBufferedBytes) {
      this.consecutiveDroppedChunks += 1;
      if (this.consecutiveDroppedChunks >= this.maxConsecutiveDroppedChunks) {
        this.audioBuffer.append(pcm16Base64);
        this.rotateSession();
      }
      return;
    }
    this.consecutiveDroppedChunks = 0;
    try {
      this.ws.send(buildRealtimeAudioJSON(pcm16Base64));
    } catch {
      this.audioBuffer.append(pcm16Base64);
    }
  }

  private shouldRotateSession(atTurnComplete: boolean): boolean {
    if (!this.isSetupComplete || this.sessionOpenedAtMs === null) return false;
    const ageMs = Date.now() - this.sessionOpenedAtMs;
    if (
      atTurnComplete &&
      this.pendingContextRotation &&
      this.dynamicContext.length > 0 &&
      ageMs >= this.initialContextWarmupMs
    ) {
      return true;
    }
    return ageMs >= (atTurnComplete ? this.softRotationMs : this.hardRotationMs);
  }

  private rotateSession(): void {
    if (!this.shouldReconnect || !this.apiKey) return;
    this.clearReconnectTimer();
    this.retryAttempt = 0;
    this.consecutiveDroppedChunks = 0;
    this.pendingContextRotation = false;
    if (this.dynamicContext.length > 0) {
      this.hasAppliedInitialDynamicContext = true;
    }
    this.sessionOpenedAtMs = null;
    this.closeSocket();
    this.onStateChange?.({ kind: 'reconnecting' });
    this.openSocket();
  }

  private clearReconnectTimer(): void {
    if (this.reconnectTimer !== null) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
  }

  private closeSocket(): void {
    this.isSetupComplete = false;
    this.isConnecting = false;
    this.sessionOpenedAtMs = null;
    this.consecutiveDroppedChunks = 0;
    if (this.ws) {
      try {
        this.ws.onopen = null;
        this.ws.onmessage = null;
        this.ws.onerror = null;
        this.ws.onclose = null;
        this.ws.close(1000);
      } catch {
        // ignore
      }
      this.ws = null;
    }
  }

  private openSocket(): void {
    if (!this.shouldReconnect || !this.apiKey || this.isConnecting) return;
    this.closeSocket();
    this.isConnecting = true;
    this.onStateChange?.({ kind: this.retryAttempt > 0 ? 'reconnecting' : 'connecting' });

    const socket = new WebSocket(geminiWebSocketURL(this.apiKey));
    this.ws = socket;

    socket.onopen = () => {
      if (this.ws !== socket) return;
      this.isConnecting = false;
      try {
        const setup = buildTranslateSetupJSON({
          model: this.model,
          targetLanguageCode: this.targetLanguageCode,
          translationDomainID: this.translationDomainID,
          glossary: this.glossary,
          enableTranslationOutput: this.enableTranslationOutput,
          enableContextWindowCompression: this.useContextWindowCompression,
          dynamicContext: this.dynamicContext,
        });
        if (this.dynamicContext.length > 0) {
          this.hasAppliedInitialDynamicContext = true;
          this.pendingContextRotation = false;
        }
        socket.send(setup);
      } catch (err) {
        this.handleFailure(err instanceof Error ? err.message : 'Setup send error');
      }
    };

    socket.onmessage = async (event) => {
      if (this.ws !== socket) return;
      const text = await decodeWsData(event.data);
      if (!text) return;
      const parsed = parseServerMessage(text);
      switch (parsed.kind) {
        case 'setupComplete':
          this.isSetupComplete = true;
          this.sessionOpenedAtMs = Date.now();
          this.retryAttempt = 0;
          this.consecutiveDroppedChunks = 0;
          this.onStateChange?.({ kind: 'connected' });
          for (const buffered of this.audioBuffer.drainAll()) {
            try {
              socket.send(buildRealtimeAudioJSON(buffered));
            } catch {
              break;
            }
          }
          break;
        case 'serverContent':
          if (parsed.inputText) this.onInputTranscript?.(parsed.inputText);
          if (parsed.outputText) this.onOutputTranslation?.(parsed.outputText);
          if (parsed.turnComplete) {
            this.onTurnComplete?.();
            if (this.shouldRotateSession(true)) {
              this.rotateSession();
            }
          }
          break;
        case 'goAway':
          this.isSetupComplete = false;
          this.onStateChange?.({ kind: 'reconnecting' });
          this.scheduleReconnect(200);
          break;
        case 'error':
          if (
            !this.isSetupComplete &&
            this.useContextWindowCompression &&
            /invalid|unknown|contextwindowcompression/i.test(parsed.message)
          ) {
            this.useContextWindowCompression = false;
            this.closeSocket();
            this.onStateChange?.({ kind: 'reconnecting' });
            this.scheduleReconnect(150);
            return;
          }
          this.handleFailure(parsed.message);
          break;
      }
    };

    socket.onerror = () => {
      if (this.ws !== socket) return;
      // Wait for onclose if socket is closing with code 1007 before failing
      if (socket.readyState === WebSocket.CLOSING || socket.readyState === WebSocket.CLOSED) return;
      this.handleFailure('Translate WebSocket connection error');
    };

    socket.onclose = (ev) => {
      if (this.ws !== socket) return;
      const wasSetupComplete = this.isSetupComplete;
      this.isSetupComplete = false;
      this.isConnecting = false;
      this.sessionOpenedAtMs = null;
      this.ws = null;
      if (!this.shouldReconnect) return;

      if (
        !wasSetupComplete &&
        this.useContextWindowCompression &&
        (ev.code === 1007 || /invalid|unknown|contextwindowcompression/i.test(ev.reason || ''))
      ) {
        this.useContextWindowCompression = false;
        this.onStateChange?.({ kind: 'reconnecting' });
        this.scheduleReconnect(150);
        return;
      }

      this.handleFailure(ev.reason || `WebSocket closed (${ev.code})`);
    };
  }

  private handleFailure(reason: string): void {
    this.closeSocket();
    if (!this.shouldReconnect) return;
    if (this.retryAttempt >= this.maxRetries) {
      this.shouldReconnect = false;
      this.onStateChange?.({ kind: 'error', message: reason });
      return;
    }
    this.retryAttempt += 1;
    const delayMs = Math.min(8000, Math.round(500 * Math.pow(1.6, this.retryAttempt - 1)));
    this.onStateChange?.({ kind: 'reconnecting' });
    this.scheduleReconnect(delayMs);
  }

  private scheduleReconnect(delayMs: number): void {
    this.clearReconnectTimer();
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      if (this.shouldReconnect) {
        this.openSocket();
      }
    }, delayMs);
  }
}

type SummaryPendingRequest =
  | { kind: 'interval'; timeRangeLabel: string; previousContextLines: string[]; windowLines: string[]; recentWorkBullets?: string[] }
  | { kind: 'stage'; stageIndex: number; timeRangeLabel: string; intervalNotesText: string[] };

export class LiveSummaryClient {
  onStateChange?: (state: ConnectionState) => void;
  onSummaryDelta?: (partial: string) => void;
  onSummaryComplete?: (finalText: string) => void;
  onSummaryError?: (message: string) => void;
  onStageSummaryComplete?: (finalText: string) => void;
  onStageSummaryError?: (message: string) => void;

  private ws: WebSocket | null = null;
  private isSetupComplete = false;
  private isActiveSession = false;
  private useAudioFallback = false;
  private retryAttempt = 0;
  private readonly maxRetries = 3;
  private completedTurnsInSession = 0;
  private readonly maxTurnsPerSession = 8;

  private apiKey = '';
  private model = 'models/gemini-4-live';
  private targetLanguageCode = 'vi';
  private translationDomainID = DEFAULT_TRANSLATION_DOMAIN_ID;
  private glossary = '';
  private filterOffTopicChatter = false;

  private pendingRequest: SummaryPendingRequest | null = null;
  private activeRequestIsStage = false;
  private currentBuffer = '';
  private timeoutId: ReturnType<typeof setTimeout> | null = null;

  connect(params: {
    apiKey: string;
    model: string;
    targetLanguageCode?: string;
    translationDomainID?: string;
    glossary: string;
    filterOffTopicChatter?: boolean;
  }): void {
    this.apiKey = params.apiKey;
    this.model = params.model;
    this.targetLanguageCode = params.targetLanguageCode ?? 'vi';
    this.translationDomainID = params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    this.glossary = params.glossary;
    this.filterOffTopicChatter = params.filterOffTopicChatter ?? false;
    this.isActiveSession = true;
    this.retryAttempt = 0;
    this.openSocket();
  }

  disconnect(): void {
    this.isActiveSession = false;
    this.clearTimeoutTimer();
    this.pendingRequest = null;
    this.currentBuffer = '';
    this.closeSocket();
    this.onStateChange?.({ kind: 'disconnected' });
  }

  resetTransport(): void {
    this.clearTimeoutTimer();
    this.retryAttempt = 0;
    this.closeSocket();
    if (!this.isActiveSession) {
      this.onStateChange?.({ kind: 'disconnected' });
    }
  }

  requestIntervalSummary(params: {
    apiKey: string;
    model: string;
    targetLanguageCode?: string;
    translationDomainID?: string;
    timeRangeLabel: string;
    previousContextLines: string[];
    windowLines: string[];
    glossary: string;
    recentWorkBullets?: string[];
    filterOffTopicChatter?: boolean;
  }): void {
    this.apiKey = params.apiKey;
    this.model = params.model;
    this.targetLanguageCode = params.targetLanguageCode ?? 'vi';
    this.translationDomainID = params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    this.glossary = params.glossary;
    if (params.filterOffTopicChatter !== undefined) {
      this.filterOffTopicChatter = params.filterOffTopicChatter;
    }
    this.isActiveSession = true;
    this.retryAttempt = 0;
    this.activeRequestIsStage = false;
    this.pendingRequest = {
      kind: 'interval',
      timeRangeLabel: params.timeRangeLabel,
      previousContextLines: params.previousContextLines,
      windowLines: params.windowLines,
      recentWorkBullets: params.recentWorkBullets,
    };
    this.dispatchOrConnect();
  }

  requestStageSummary(params: {
    apiKey: string;
    model: string;
    targetLanguageCode?: string;
    translationDomainID?: string;
    stageIndex: number;
    timeRangeLabel: string;
    intervalNotesText: string[];
    glossary: string;
    filterOffTopicChatter?: boolean;
  }): void {
    this.apiKey = params.apiKey;
    this.model = params.model;
    this.targetLanguageCode = params.targetLanguageCode ?? 'vi';
    this.translationDomainID = params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    this.glossary = params.glossary;
    if (params.filterOffTopicChatter !== undefined) {
      this.filterOffTopicChatter = params.filterOffTopicChatter;
    }
    this.isActiveSession = true;
    this.retryAttempt = 0;
    this.activeRequestIsStage = true;
    this.pendingRequest = {
      kind: 'stage',
      stageIndex: params.stageIndex,
      timeRangeLabel: params.timeRangeLabel,
      intervalNotesText: params.intervalNotesText,
    };
    this.dispatchOrConnect();
  }

  private dispatchOrConnect(): void {
    if (this.completedTurnsInSession >= this.maxTurnsPerSession) {
      this.closeSocket();
    }
    if (this.ws && this.isSetupComplete && this.ws.readyState === WebSocket.OPEN) {
      this.sendPendingRequest(this.ws);
    } else if (
      this.ws &&
      !this.isSetupComplete &&
      (this.ws.readyState === 0 || this.ws.readyState === 1)
    ) {
      // Handshake in progress: setupComplete will flush this.pendingRequest
    } else {
      this.openSocket();
    }
  }

  private clearTimeoutTimer(): void {
    if (this.timeoutId !== null) {
      clearTimeout(this.timeoutId);
      this.timeoutId = null;
    }
  }

  private closeSocket(): void {
    this.isSetupComplete = false;
    this.completedTurnsInSession = 0;
    if (this.ws) {
      try {
        this.ws.onopen = null;
        this.ws.onmessage = null;
        this.ws.onerror = null;
        this.ws.onclose = null;
        this.ws.close(1000);
      } catch {
        // ignore
      }
      this.ws = null;
    }
  }

  private openSocket(): void {
    if (!this.isActiveSession || !this.apiKey) return;
    this.closeSocket();
    this.onStateChange?.({ kind: 'connecting' });
    const socket = new WebSocket(geminiWebSocketURL(this.apiKey));
    this.ws = socket;

    socket.onopen = () => {
      if (this.ws !== socket) return;
      try {
        socket.send(
          buildSummarySetupJSON({
            model: this.model,
            targetLanguageCode: this.targetLanguageCode,
            translationDomainID: this.translationDomainID,
            glossary: this.glossary,
            useAudioModality: this.useAudioFallback,
            filterOffTopicChatter: this.filterOffTopicChatter,
          })
        );
      } catch (err) {
        this.handleError(err instanceof Error ? err.message : 'Summary setup failed');
      }
    };

    socket.onmessage = async (event) => {
      if (this.ws !== socket) return;
      const raw = await decodeWsData(event.data);
      if (!raw) return;
      const parsed = parseServerMessage(raw);
      switch (parsed.kind) {
        case 'setupComplete':
          this.isSetupComplete = true;
          this.retryAttempt = 0;
          this.onStateChange?.({ kind: 'connected' });
          if (this.pendingRequest) {
            this.sendPendingRequest(socket);
          }
          break;
        case 'serverContent': {
          const piece =
            (parsed.modelText && parsed.modelText.length > 0 ? parsed.modelText : undefined) ??
            parsed.outputText;
          if (piece) {
            this.currentBuffer += piece;
            if (!this.activeRequestIsStage) {
              this.onSummaryDelta?.(this.currentBuffer.trim());
            }
          }
          if (parsed.turnComplete) {
            this.clearTimeoutTimer();
            const finalText = this.currentBuffer.trim();
            this.currentBuffer = '';
            this.completedTurnsInSession += 1;
            const wasStage = this.activeRequestIsStage;
            this.pendingRequest = null;
            this.activeRequestIsStage = false;
            if (wasStage) {
              this.onStageSummaryComplete?.(finalText);
            } else {
              this.onSummaryComplete?.(finalText);
            }
            if (this.completedTurnsInSession >= this.maxTurnsPerSession) {
              this.closeSocket();
            }
          }
          break;
        }
        case 'goAway':
          this.closeSocket();
          if (this.pendingRequest && this.isActiveSession) {
            this.openSocket();
          }
          break;
        case 'error':
          if (!this.useAudioFallback && parsed.message.toLowerCase().includes('modality')) {
            this.useAudioFallback = true;
            this.openSocket();
          } else {
            this.handleError(parsed.message);
          }
          break;
      }
    };

    socket.onerror = () => {
      // Wait for socket.onclose to inspect close code & fallback state
    };

    socket.onclose = (ev) => {
      if (this.ws !== socket) return;
      const closedBeforeSetup = !this.isSetupComplete;
      const hadPending = this.pendingRequest !== null;
      this.closeSocket();
      if (!this.isActiveSession) {
        this.onStateChange?.({ kind: 'disconnected' });
        return;
      }
      if (closedBeforeSetup && !this.useAudioFallback) {
        this.useAudioFallback = true;
        this.onStateChange?.({ kind: 'reconnecting' });
        setTimeout(() => {
          if (this.isActiveSession) {
            this.openSocket();
          }
        }, 250);
        return;
      }
      if (hadPending) {
        this.handleError(ev.reason || `Summary WebSocket closed (${ev.code})`);
      } else {
        this.onStateChange?.({ kind: 'disconnected' });
      }
    };
  }

  private sendPendingRequest(socket: WebSocket): void {
    const req = this.pendingRequest;
    if (!req) return;
    this.currentBuffer = '';
    const prompt =
      req.kind === 'interval'
        ? buildIntervalNotesPrompt({
            previousContextLines: req.previousContextLines,
            windowLines: req.windowLines,
            timeRangeLabel: req.timeRangeLabel,
            glossary: this.glossary,
            targetLanguageCode: this.targetLanguageCode,
            translationDomainID: this.translationDomainID,
            plainSpokenStyle: this.useAudioFallback,
            recentWorkBullets: req.recentWorkBullets,
            filterOffTopicChatter: this.filterOffTopicChatter,
          })
        : buildStageCompressionPrompt({
            stageIndex: req.stageIndex,
            timeRangeLabel: req.timeRangeLabel,
            intervalNotesText: req.intervalNotesText,
            glossary: this.glossary,
            targetLanguageCode: this.targetLanguageCode,
            translationDomainID: this.translationDomainID,
            plainSpokenStyle: this.useAudioFallback,
            filterOffTopicChatter: this.filterOffTopicChatter,
          });

    this.clearTimeoutTimer();
    this.timeoutId = setTimeout(() => {
      this.handleError('Summary request timed out');
    }, 35_000);

    try {
      socket.send(buildClientTextTurnJSON(prompt));
    } catch (err) {
      this.handleError(err instanceof Error ? err.message : 'Send failed');
    }
  }

  private handleError(message: string): void {
    this.clearTimeoutTimer();
    this.closeSocket();
    if (this.isActiveSession && this.pendingRequest && this.retryAttempt < this.maxRetries) {
      this.retryAttempt += 1;
      setTimeout(() => {
        if (this.isActiveSession && this.pendingRequest) {
          this.openSocket();
        }
      }, 600);
      return;
    }
    const wasStage = this.activeRequestIsStage;
    this.pendingRequest = null;
    this.activeRequestIsStage = false;
    this.currentBuffer = '';
    if (wasStage) {
      this.onStageSummaryError?.(message);
    } else {
      this.onSummaryError?.(message);
    }
  }
}

export interface RefineTranslationRequest {
  viEntryID: string;
  sentence: string;
  draftTranslation?: string;
  recentOriginal: string[];
  summaryBullets: string[];
}

export class LiveTranslationRefinerClient {
  onStateChange?: (state: ConnectionState) => void;
  onRefinedTranslation?: (viEntryID: string, refinedText: string) => void;
  onRefineFailed?: (viEntryID: string) => void;

  private ws: WebSocket | null = null;
  private isSetupComplete = false;
  private shouldStayConnected = false;
  private useAudioFallback = false;
  private retryAttempt = 0;
  private readonly maxRetries = 4;
  private readonly maxQueueDepth = 4;
  private completedTurnsInSession = 0;
  private readonly maxTurnsPerSession = 10;

  private apiKey = '';
  private model = 'models/gemini-4-live';
  private targetLanguageCode = 'vi';
  private translationDomainID = DEFAULT_TRANSLATION_DOMAIN_ID;
  private glossary = '';

  private pendingQueue: RefineTranslationRequest[] = [];
  private activeRequest: RefineTranslationRequest | null = null;
  private currentBuffer = '';
  private timeoutId: ReturnType<typeof setTimeout> | null = null;

  connect(params: {
    apiKey: string;
    model: string;
    targetLanguageCode?: string;
    translationDomainID?: string;
    glossary: string;
  }): void {
    this.apiKey = params.apiKey;
    this.model = params.model;
    this.targetLanguageCode = params.targetLanguageCode ?? 'vi';
    this.translationDomainID = params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    this.glossary = params.glossary;
    this.shouldStayConnected = true;
    this.retryAttempt = 0;
    this.openSocket();
  }

  disconnect(): void {
    const failedIDs: string[] = [];
    if (this.activeRequest) failedIDs.push(this.activeRequest.viEntryID);
    for (const q of this.pendingQueue) failedIDs.push(q.viEntryID);

    this.shouldStayConnected = false;
    this.clearTimeoutTimer();
    this.pendingQueue = [];
    this.activeRequest = null;
    this.currentBuffer = '';
    this.closeSocket();
    this.onStateChange?.({ kind: 'disconnected' });
    for (const id of failedIDs) {
      this.onRefineFailed?.(id);
    }
  }

  resetTransport(): void {
    this.clearTimeoutTimer();
    this.retryAttempt = 0;
    this.closeSocket();
    if (!this.shouldStayConnected) {
      this.onStateChange?.({ kind: 'disconnected' });
    }
  }

  reconnectNowIfNeeded(): void {
    if (!this.shouldStayConnected || !this.apiKey) return;
    if (this.ws && this.isSetupComplete && this.ws.readyState === WebSocket.OPEN) return;
    this.retryAttempt = 0;
    this.openSocket();
  }

  enqueue(req: RefineTranslationRequest): void {
    if (!this.shouldStayConnected) return;
    const existingIdx = this.pendingQueue.findIndex((q) => q.viEntryID === req.viEntryID);
    if (existingIdx >= 0) {
      this.pendingQueue[existingIdx] = req;
    } else {
      this.pendingQueue.push(req);
      if (this.pendingQueue.length > this.maxQueueDepth) {
        const dropped = this.pendingQueue.splice(0, this.pendingQueue.length - this.maxQueueDepth);
        for (const item of dropped) {
          this.onRefineFailed?.(item.viEntryID);
        }
      }
    }
    this.processNextIfIdle();
  }

  enqueueOnDemand(
    config: {
      apiKey: string;
      model: string;
      targetLanguageCode?: string;
      translationDomainID?: string;
      glossary: string;
    },
    req: RefineTranslationRequest
  ): void {
    const nextLang = config.targetLanguageCode ?? 'vi';
    const nextDomain = config.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    const configChanged =
      this.apiKey !== config.apiKey ||
      this.model !== config.model ||
      this.targetLanguageCode !== nextLang ||
      this.translationDomainID !== nextDomain ||
      this.glossary !== config.glossary;

    this.apiKey = config.apiKey;
    this.model = config.model;
    this.targetLanguageCode = nextLang;
    this.translationDomainID = nextDomain;
    this.glossary = config.glossary;
    this.shouldStayConnected = true;
    this.retryAttempt = 0;

    if (configChanged && this.ws && !this.activeRequest) {
      this.closeSocket();
    }
    this.enqueue(req);
  }

  private clearTimeoutTimer(): void {
    if (this.timeoutId !== null) {
      clearTimeout(this.timeoutId);
      this.timeoutId = null;
    }
  }

  private closeSocket(): void {
    this.isSetupComplete = false;
    this.completedTurnsInSession = 0;
    if (this.ws) {
      try {
        this.ws.onopen = null;
        this.ws.onmessage = null;
        this.ws.onerror = null;
        this.ws.onclose = null;
        this.ws.close(1000);
      } catch {
        // ignore
      }
      this.ws = null;
    }
  }

  private openSocket(): void {
    if (!this.shouldStayConnected || !this.apiKey) return;
    this.closeSocket();
    this.onStateChange?.({ kind: 'connecting' });
    const socket = new WebSocket(geminiWebSocketURL(this.apiKey));
    this.ws = socket;

    socket.onopen = () => {
      if (this.ws !== socket) return;
      try {
        socket.send(
          buildRefineSetupJSON({
            model: this.model,
            targetLanguageCode: this.targetLanguageCode,
            translationDomainID: this.translationDomainID,
            glossary: this.glossary,
            useAudioModality: this.useAudioFallback,
          })
        );
      } catch {
        this.closeSocket();
      }
    };

    socket.onmessage = async (event) => {
      if (this.ws !== socket) return;
      const raw = await decodeWsData(event.data);
      if (!raw) return;
      const parsed = parseServerMessage(raw);
      switch (parsed.kind) {
        case 'setupComplete':
          this.isSetupComplete = true;
          this.retryAttempt = 0;
          this.onStateChange?.({ kind: 'connected' });
          this.processNextIfIdle();
          break;
        case 'serverContent': {
          const piece =
            (parsed.modelText && parsed.modelText.length > 0 ? parsed.modelText : undefined) ??
            parsed.outputText;
          if (piece) this.currentBuffer += piece;
          if (parsed.turnComplete) {
            this.clearTimeoutTimer();
            const finished = this.activeRequest;
            const refined = this.currentBuffer.trim();
            this.activeRequest = null;
            this.currentBuffer = '';
            this.completedTurnsInSession += 1;
            if (finished && refined) {
              this.onRefinedTranslation?.(finished.viEntryID, refined);
            }
            if (this.completedTurnsInSession >= this.maxTurnsPerSession) {
              this.closeSocket();
              if (this.pendingQueue.length > 0 && this.shouldStayConnected) {
                this.openSocket();
              }
            } else {
              this.processNextIfIdle();
            }
          }
          break;
        }
        case 'goAway':
          if (this.activeRequest) {
            this.pendingQueue.unshift(this.activeRequest);
            this.activeRequest = null;
          }
          this.closeSocket();
          if (this.shouldStayConnected) this.openSocket();
          break;
        case 'error':
          if (!this.useAudioFallback && parsed.message.toLowerCase().includes('modality')) {
            this.useAudioFallback = true;
            this.openSocket();
          } else {
            this.handleDrop();
          }
          break;
      }
    };

    socket.onerror = () => {
      // Wait for socket.onclose so closedBeforeSetup triggers AUDIO fallback cleanly
    };

    socket.onclose = () => {
      if (this.ws !== socket) return;
      const closedBeforeSetup = !this.isSetupComplete;
      if (closedBeforeSetup && !this.useAudioFallback && this.shouldStayConnected) {
        this.closeSocket();
        this.useAudioFallback = true;
        this.onStateChange?.({ kind: 'reconnecting' });
        setTimeout(() => {
          if (this.shouldStayConnected) {
            this.openSocket();
          }
        }, 250);
        return;
      }
      this.handleDrop();
    };
  }

  private handleDrop(): void {
    this.clearTimeoutTimer();
    if (this.activeRequest) {
      this.pendingQueue.unshift(this.activeRequest);
      this.activeRequest = null;
    }
    this.currentBuffer = '';
    this.closeSocket();
    if (!this.shouldStayConnected || this.pendingQueue.length === 0) return;
    if (this.retryAttempt >= this.maxRetries) {
      const dropped = this.pendingQueue.splice(0);
      for (const item of dropped) {
        this.onRefineFailed?.(item.viEntryID);
      }
      return;
    }
    this.retryAttempt += 1;
    setTimeout(() => {
      if (this.shouldStayConnected && this.pendingQueue.length > 0) {
        this.openSocket();
      }
    }, 800);
  }

  private processNextIfIdle(): void {
    if (this.activeRequest || this.pendingQueue.length === 0 || !this.shouldStayConnected) return;
    if (this.completedTurnsInSession >= this.maxTurnsPerSession) {
      this.closeSocket();
    }
    if (this.ws && !this.isSetupComplete && (this.ws.readyState === 0 || this.ws.readyState === 1)) {
      return;
    }
    if (!this.ws || !this.isSetupComplete || this.ws.readyState !== WebSocket.OPEN) {
      this.openSocket();
      return;
    }
    const next = this.pendingQueue.shift()!;
    this.activeRequest = next;
    this.currentBuffer = '';
    const prompt = buildRefineTranslationPrompt({
      sentenceToTranslate: next.sentence,
      draftTranslation: next.draftTranslation,
      recentOriginalContext: next.recentOriginal,
      recentSummaryBullets: next.summaryBullets,
      glossary: this.glossary,
      targetLanguageCode: this.targetLanguageCode,
      translationDomainID: this.translationDomainID,
      plainSpokenStyle: this.useAudioFallback,
    });

    this.clearTimeoutTimer();
    this.timeoutId = setTimeout(() => {
      const timedOutID = this.activeRequest?.viEntryID;
      this.activeRequest = null;
      this.currentBuffer = '';
      if (timedOutID) {
        this.onRefineFailed?.(timedOutID);
      }
      this.processNextIfIdle();
    }, 18_000);

    try {
      this.ws.send(buildClientTextTurnJSON(prompt));
    } catch {
      this.handleDrop();
    }
  }
}

export class LiveQuestionCoachClient {
  onDelta?: (partial: string) => void;
  onComplete?: (finalText: string) => void;
  onError?: (message: string) => void;

  private ws: WebSocket | null = null;
  private isSetupComplete = false;
  private useAudioFallback = false;
  private completedTurnsInSession = 0;
  private readonly maxTurnsPerSession = 4;

  private apiKey = '';
  private model = 'models/gemini-4-live';
  private translationDomainID = DEFAULT_TRANSLATION_DOMAIN_ID;
  private glossary = '';

  private pendingPrompt: string | null = null;
  private lastRequestParams: {
    userIdea: string;
    stageSummariesText: string[];
    summaryNotesText: string[];
    recentOriginalLines: string[];
    glossary: string;
  } | null = null;
  private currentBuffer = '';
  private timeoutId: ReturnType<typeof setTimeout> | null = null;

  disconnect(): void {
    this.clearTimeoutTimer();
    this.pendingPrompt = null;
    this.lastRequestParams = null;
    this.currentBuffer = '';
    this.closeSocket();
  }

  resetTransport(): void {
    this.clearTimeoutTimer();
    this.closeSocket();
  }

  generateQuestion(params: {
    apiKey: string;
    model: string;
    userIdea: string;
    translationDomainID?: string;
    stageSummariesText: string[];
    summaryNotesText: string[];
    recentOriginalLines: string[];
    glossary: string;
  }): void {
    this.apiKey = params.apiKey;
    this.model = params.model;
    this.translationDomainID = params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID;
    this.glossary = params.glossary;
    this.lastRequestParams = {
      userIdea: params.userIdea,
      stageSummariesText: params.stageSummariesText,
      summaryNotesText: params.summaryNotesText,
      recentOriginalLines: params.recentOriginalLines,
      glossary: params.glossary,
    };
    this.pendingPrompt = buildSpokenQuestionPrompt({
      userIdea: params.userIdea,
      summaryNotesText: params.summaryNotesText,
      recentOriginalLines: params.recentOriginalLines,
      glossary: params.glossary,
      translationDomainID: this.translationDomainID,
      plainSpokenStyle: this.useAudioFallback,
      stageSummariesText: params.stageSummariesText,
    });
    this.currentBuffer = '';

    if (this.completedTurnsInSession >= this.maxTurnsPerSession) {
      this.closeSocket();
    }
    if (this.ws && this.isSetupComplete && this.ws.readyState === WebSocket.OPEN) {
      this.sendPending(this.ws);
    } else {
      this.openSocket();
    }
  }

  private clearTimeoutTimer(): void {
    if (this.timeoutId !== null) {
      clearTimeout(this.timeoutId);
      this.timeoutId = null;
    }
  }

  private closeSocket(): void {
    this.isSetupComplete = false;
    this.completedTurnsInSession = 0;
    if (this.ws) {
      try {
        this.ws.onopen = null;
        this.ws.onmessage = null;
        this.ws.onerror = null;
        this.ws.onclose = null;
        this.ws.close(1000);
      } catch {
        // ignore
      }
      this.ws = null;
    }
  }

  private openSocket(): void {
    this.closeSocket();
    const socket = new WebSocket(geminiWebSocketURL(this.apiKey));
    this.ws = socket;

    socket.onopen = () => {
      if (this.ws !== socket) return;
      try {
        socket.send(
          buildQuestionCoachSetupJSON({
            model: this.model,
            translationDomainID: this.translationDomainID,
            glossary: this.glossary,
            useAudioModality: this.useAudioFallback,
          })
        );
      } catch (err) {
        this.fail(err instanceof Error ? err.message : 'Question coach setup error');
      }
    };

    socket.onmessage = async (event) => {
      if (this.ws !== socket) return;
      const raw = await decodeWsData(event.data);
      if (!raw) return;
      const parsed = parseServerMessage(raw);
      switch (parsed.kind) {
        case 'setupComplete':
          this.isSetupComplete = true;
          this.sendPending(socket);
          break;
        case 'serverContent': {
          const piece =
            (parsed.modelText && parsed.modelText.length > 0 ? parsed.modelText : undefined) ??
            parsed.outputText;
          if (piece) {
            this.currentBuffer += piece;
            this.onDelta?.(this.currentBuffer.trim());
          }
          if (parsed.turnComplete) {
            this.clearTimeoutTimer();
            const finalText = this.currentBuffer.trim();
            this.currentBuffer = '';
            this.pendingPrompt = null;
            this.lastRequestParams = null;
            this.completedTurnsInSession += 1;
            this.onComplete?.(finalText);
          }
          break;
        }
        case 'error':
          if (!this.useAudioFallback && parsed.message.toLowerCase().includes('modality')) {
            this.useAudioFallback = true;
            this.openSocket();
          } else {
            this.fail(parsed.message);
          }
          break;
      }
    };

    socket.onerror = () => {
      // Wait for socket.onclose so closedBeforeSetup triggers AUDIO fallback cleanly
    };

    socket.onclose = (ev) => {
      if (this.ws !== socket) return;
      const closedBeforeSetup = !this.isSetupComplete;
      this.closeSocket();
      if (closedBeforeSetup && !this.useAudioFallback && this.lastRequestParams) {
        this.useAudioFallback = true;
        setTimeout(() => {
          if (this.lastRequestParams) {
            this.openSocket();
          }
        }, 200);
        return;
      }
      if (this.lastRequestParams) {
        this.fail(ev.reason || `Question Coach WebSocket closed (${ev.code})`);
      }
    };
  }

  private sendPending(socket: WebSocket): void {
    const prompt = this.lastRequestParams
      ? buildSpokenQuestionPrompt({
          userIdea: this.lastRequestParams.userIdea,
          summaryNotesText: this.lastRequestParams.summaryNotesText,
          recentOriginalLines: this.lastRequestParams.recentOriginalLines,
          glossary: this.lastRequestParams.glossary,
          translationDomainID: this.translationDomainID,
          plainSpokenStyle: this.useAudioFallback,
          stageSummariesText: this.lastRequestParams.stageSummariesText,
        })
      : this.pendingPrompt;
    if (!prompt) return;
    this.pendingPrompt = prompt;
    this.clearTimeoutTimer();
    this.timeoutId = setTimeout(() => {
      this.fail('Question Coach request timed out');
    }, 25_000);
    try {
      socket.send(buildClientTextTurnJSON(prompt));
    } catch (err) {
      this.fail(err instanceof Error ? err.message : 'Failed to send question');
    }
  }

  private fail(message: string): void {
    this.clearTimeoutTimer();
    this.pendingPrompt = null;
    this.lastRequestParams = null;
    this.currentBuffer = '';
    this.closeSocket();
    this.onError?.(message);
  }
}
