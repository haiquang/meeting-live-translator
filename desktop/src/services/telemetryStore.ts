import { useSyncExternalStore } from 'react';

type Listener = () => void;

class TelemetryStore {
  private audioLevel = 0;
  private elapsedSeconds = 0;
  private audioListeners = new Set<Listener>();
  private elapsedListeners = new Set<Listener>();

  subscribeAudioLevel = (listener: Listener): (() => void) => {
    this.audioListeners.add(listener);
    return () => {
      this.audioListeners.delete(listener);
    };
  };

  getAudioLevel = (): number => this.audioLevel;

  setAudioLevel(level: number): void {
    const clamped = Math.max(0, Math.min(1, Number.isFinite(level) ? level : 0));
    if (Math.abs(clamped - this.audioLevel) < 0.005) return;
    this.audioLevel = clamped;
    this.audioListeners.forEach((l) => l());
  }

  subscribeElapsedSeconds = (listener: Listener): (() => void) => {
    this.elapsedListeners.add(listener);
    return () => {
      this.elapsedListeners.delete(listener);
    };
  };

  getElapsedSeconds = (): number => this.elapsedSeconds;

  setElapsedSeconds(seconds: number): void {
    const normalized = Math.max(0, Math.floor(seconds));
    if (normalized === this.elapsedSeconds) return;
    this.elapsedSeconds = normalized;
    this.elapsedListeners.forEach((l) => l());
  }
}

export const telemetryStore = new TelemetryStore();

export function useAudioLevel(): number {
  return useSyncExternalStore(
    telemetryStore.subscribeAudioLevel,
    telemetryStore.getAudioLevel,
    telemetryStore.getAudioLevel
  );
}

export function useElapsedSeconds(): number {
  return useSyncExternalStore(
    telemetryStore.subscribeElapsedSeconds,
    telemetryStore.getElapsedSeconds,
    telemetryStore.getElapsedSeconds
  );
}
