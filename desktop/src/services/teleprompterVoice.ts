import { LiveTranslateClient } from './liveClients';

const TARGET_SAMPLE_RATE = 16000;
const CHUNK_SAMPLES = 1600; // 100ms at 16kHz
const RMS_THRESHOLD = 0.004;
const HANGOVER_CHUNKS = 15;

function downsampleTo16kMonoInt16(input: Float32Array, sourceRate: number): Int16Array {
  if (Math.abs(sourceRate - TARGET_SAMPLE_RATE) < 1) {
    const out = new Int16Array(input.length);
    for (let i = 0; i < input.length; i += 1) {
      const clamped = Math.max(-1, Math.min(1, input[i]));
      out[i] = Math.round(clamped * 32767);
    }
    return out;
  }

  const ratio = sourceRate / TARGET_SAMPLE_RATE;
  const outCount = Math.max(1, Math.floor(input.length / ratio));
  const out = new Int16Array(outCount);

  if (sourceRate > TARGET_SAMPLE_RATE) {
    for (let i = 0; i < outCount; i += 1) {
      const startIdx = Math.min(Math.floor(i * ratio), input.length - 1);
      const endIdx = Math.max(startIdx + 1, Math.min(Math.ceil((i + 1) * ratio), input.length));
      let sum = 0;
      for (let j = startIdx; j < endIdx; j += 1) sum += input[j];
      const clamped = Math.max(-1, Math.min(1, sum / (endIdx - startIdx)));
      out[i] = Math.round(clamped * 32767);
    }
  } else {
    for (let i = 0; i < outCount; i += 1) {
      const pos = i * ratio;
      const i0 = Math.min(Math.floor(pos), input.length - 1);
      const i1 = Math.min(i0 + 1, input.length - 1);
      const frac = pos - i0;
      const val = input[i0] * (1 - frac) + input[i1] * frac;
      const clamped = Math.max(-1, Math.min(1, val));
      out[i] = Math.round(clamped * 32767);
    }
  }
  return out;
}

function int16ToBase64(samples: Int16Array): string {
  const bytes = new Uint8Array(samples.buffer, samples.byteOffset, samples.byteLength);
  let binary = '';
  for (let i = 0; i < bytes.length; i += 1) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary);
}

/**
 * Passive microphone-only tracker for Windows & Ubuntu using Gemini Live
 * (inputAudioTranscription only). Explicitly disables browser AEC/AGC/NS so
 * Zoom / Meet / Teams mic gain and device ownership remain untouched.
 */
export class DesktopTeleprompterVoiceTracker {
  onTranscript?: (chunk: string) => void;
  onAudioActivity?: (rms: number) => void;
  onError?: (message: string | null) => void;
  onRunningChange?: (running: boolean) => void;

  private isActive = false;
  private mediaStream: MediaStream | null = null;
  private audioCtx: AudioContext | null = null;
  private sourceNode: MediaStreamAudioSourceNode | null = null;
  private processorNode: ScriptProcessorNode | null = null;
  private translateClient: LiveTranslateClient | null = null;
  private sampleBuffer: number[] = [];
  private remainingHangover = 0;
  private lastActivityEmitMs = 0;

  async start(params: {
    apiKey: string;
    translateModel: string;
    targetLanguageCode?: string;
  }): Promise<boolean> {
    this.teardown(false);

    const key = params.apiKey.trim();
    if (!key) {
      this.onError?.('MISSING_API_KEY');
      return false;
    }

    if (typeof navigator === 'undefined' || !navigator.mediaDevices?.getUserMedia) {
      this.onError?.('MIC_UNAVAILABLE');
      return false;
    }

    let stream: MediaStream;
    try {
      stream = await navigator.mediaDevices.getUserMedia({
        audio: {
          echoCancellation: false,
          noiseSuppression: false,
          autoGainControl: false,
          channelCount: 1,
        },
        video: false,
      });
    } catch (err) {
      this.onError?.(err instanceof Error ? err.message : 'MIC_PERMISSION_DENIED');
      return false;
    }

    this.mediaStream = stream;
    this.isActive = true;
    this.sampleBuffer = [];
    this.remainingHangover = 0;
    this.onError?.(null);

    const client = new LiveTranslateClient();
    client.onInputTranscript = (chunk) => {
      if (this.isActive) this.onTranscript?.(chunk);
    };
    client.onStateChange = (state) => {
      if (!this.isActive) return;
      if (state.kind === 'error') {
        this.onError?.(state.message);
      }
    };
    client.connect({
      apiKey: key,
      model: params.translateModel,
      targetLanguageCode: params.targetLanguageCode || 'vi',
      glossary: '',
      enableTranslationOutput: false,
    });
    this.translateClient = client;

    try {
      const ctx = new AudioContext();
      this.audioCtx = ctx;
      const src = ctx.createMediaStreamSource(stream);
      this.sourceNode = src;
      const proc = ctx.createScriptProcessor(4096, 1, 1);
      this.processorNode = proc;

      proc.onaudioprocess = (ev) => {
        if (!this.isActive) return;
        const ch0 = ev.inputBuffer.getChannelData(0);
        if (!ch0 || ch0.length === 0) return;

        const pcm16 = downsampleTo16kMonoInt16(ch0, ctx.sampleRate);
        let sumSq = 0;
        for (let i = 0; i < pcm16.length; i += 1) {
          const norm = pcm16[i] / 32768;
          sumSq += norm * norm;
          this.sampleBuffer.push(pcm16[i]);
        }
        const rms = Math.sqrt(sumSq / Math.max(1, pcm16.length));
        const now = performance.now();
        if (now - this.lastActivityEmitMs >= 80) {
          this.lastActivityEmitMs = now;
          this.onAudioActivity?.(rms);
        }

        while (this.sampleBuffer.length >= CHUNK_SAMPLES) {
          const slice = Int16Array.from(this.sampleBuffer.splice(0, CHUNK_SAMPLES));
          let cSum = 0;
          for (let i = 0; i < slice.length; i += 1) {
            const n = slice[i] / 32768;
            cSum += n * n;
          }
          const chunkRMS = Math.sqrt(cSum / slice.length);
          if (chunkRMS >= RMS_THRESHOLD) {
            this.remainingHangover = HANGOVER_CHUNKS;
            this.translateClient?.sendAudioChunk(int16ToBase64(slice));
          } else if (this.remainingHangover > 0) {
            this.remainingHangover -= 1;
            this.translateClient?.sendAudioChunk(int16ToBase64(slice));
          }
        }
      };

      src.connect(proc);
      proc.connect(ctx.destination);
    } catch (err) {
      this.onError?.(err instanceof Error ? err.message : String(err));
      this.teardown(true);
      return false;
    }

    this.onRunningChange?.(true);
    return true;
  }

  stop(): void {
    this.teardown(true);
  }

  private teardown(notifyStopped: boolean): void {
    const wasActive = this.isActive;
    this.isActive = false;
    this.sampleBuffer = [];
    this.remainingHangover = 0;

    if (this.processorNode) {
      try {
        this.processorNode.onaudioprocess = null;
        this.processorNode.disconnect();
      } catch {
        // ignore
      }
      this.processorNode = null;
    }
    if (this.sourceNode) {
      try {
        this.sourceNode.disconnect();
      } catch {
        // ignore
      }
      this.sourceNode = null;
    }
    if (this.audioCtx) {
      try {
        void this.audioCtx.close();
      } catch {
        // ignore
      }
      this.audioCtx = null;
    }
    if (this.mediaStream) {
      for (const track of this.mediaStream.getTracks()) {
        try {
          track.stop();
        } catch {
          // ignore
        }
      }
      this.mediaStream = null;
    }
    if (this.translateClient) {
      this.translateClient.disconnect();
      this.translateClient = null;
    }

    this.onAudioActivity?.(0);
    if (notifyStopped && wasActive) {
      this.onRunningChange?.(false);
    }
  }
}
