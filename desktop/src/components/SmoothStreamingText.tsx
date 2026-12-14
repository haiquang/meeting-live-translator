import React, { useEffect, useRef, useState } from 'react';
import {
  createSmoothRevealState,
  getSmoothDisplayedText,
  isSmoothRevealCaughtUp,
  SmoothRevealState,
  stepSmoothReveal,
  syncSmoothRevealTarget,
} from '../services/smoothText';

interface Burst {
  id: number;
  text: string;
  createdAt: number;
}

interface Props {
  entryId: string;
  text: string;
  isFinal: boolean;
  isRefined?: boolean;
  enabled: boolean;
  className?: string;
  onRevealProgress?: () => void;
}

const BURST_SETTLE_MS = 250;
const MAX_ACTIVE_BURSTS = 14;

export const SmoothStreamingText: React.FC<Props> = React.memo(
  ({ entryId, text, isFinal, isRefined = false, enabled, className, onRevealProgress }) => {
    const initialFinalRef = useRef<boolean>(isFinal);
    const prevEntryIdRef = useRef<string>(entryId);
    const prevIsRefinedRef = useRef<boolean>(isRefined);

    // If entry changed, re-evaluate whether the new entry started out already finalized.
    if (prevEntryIdRef.current !== entryId) {
      prevEntryIdRef.current = entryId;
      initialFinalRef.current = isFinal;
      prevIsRefinedRef.current = isRefined;
    }

    const initialImmediate = !enabled || initialFinalRef.current;

    const revealRef = useRef<SmoothRevealState>(
      createSmoothRevealState(text, initialImmediate)
    );
    const burstsRef = useRef<Burst[]>([]);
    const nextBurstIdRef = useRef(1);

    const [renderSnapshot, setRenderSnapshot] = useState<{
      settled: string;
      bursts: Burst[];
      refinedSettle: boolean;
    }>(() => ({
      settled: initialImmediate ? text : '',
      bursts: [],
      refinedSettle: false,
    }));

    const onRevealProgressRef = useRef(onRevealProgress);
    onRevealProgressRef.current = onRevealProgress;

    const rafIdRef = useRef<number | null>(null);
    const isFinalRef = useRef(isFinal);
    isFinalRef.current = isFinal;
    const prevEffectEntryIdRef = useRef<string>(entryId);

    const settleTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

    // Reset state when entryId switches or smoothing is toggled
    useEffect(() => {
      const entrySwitched = prevEffectEntryIdRef.current !== entryId;
      prevEffectEntryIdRef.current = entryId;

      if (rafIdRef.current !== null) {
        cancelAnimationFrame(rafIdRef.current);
        rafIdRef.current = null;
      }
      if (settleTimerRef.current !== null) {
        clearTimeout(settleTimerRef.current);
        settleTimerRef.current = null;
      }

      if (!enabled || initialFinalRef.current || !entrySwitched) {
        revealRef.current = createSmoothRevealState(text, true);
        burstsRef.current = [];
        setRenderSnapshot({ settled: text, bursts: [], refinedSettle: false });
        return;
      }

      // Reset for a fresh streaming entry on entryId change
      revealRef.current = createSmoothRevealState('', false);
      burstsRef.current = [];
      setRenderSnapshot({ settled: '', bursts: [], refinedSettle: false });
    }, [entryId, enabled]);

    // Sync new target text & drive self-stopping RAF reveal loop
    useEffect(() => {
      if (!enabled) {
        revealRef.current = createSmoothRevealState(text, true);
        burstsRef.current = [];
        setRenderSnapshot((prev) =>
          prev.settled === text && prev.bursts.length === 0
            ? prev
            : { settled: text, bursts: [], refinedSettle: false }
        );
        return;
      }

      const refinedJustCompleted = isRefined && !prevIsRefinedRef.current;
      prevIsRefinedRef.current = isRefined;

      const beforeTarget = revealRef.current.targetText;
      const beforeDisplayed = revealRef.current.displayedCharCount;
      let synced = syncSmoothRevealTarget(revealRef.current, text, {
        smoothReplace: true,
        nowMs: performance.now(),
      });
      revealRef.current = synced;

      if (refinedJustCompleted) {
        setRenderSnapshot((cur) =>
          cur.refinedSettle ? cur : { ...cur, refinedSettle: true }
        );
        if (settleTimerRef.current !== null) clearTimeout(settleTimerRef.current);
        settleTimerRef.current = setTimeout(() => {
          settleTimerRef.current = null;
          setRenderSnapshot((cur) =>
            cur.refinedSettle ? { ...cur, refinedSettle: false } : cur
          );
        }, 240);
      }

      // If already caught up and target changed cleanly (e.g. paragraph split trim or whitespace)
      if (isSmoothRevealCaughtUp(synced) && synced.targetText !== beforeTarget) {
        burstsRef.current = [];
        setRenderSnapshot((cur) => ({
          settled: synced.targetText,
          bursts: [],
          refinedSettle: cur.refinedSettle || refinedJustCompleted,
        }));
        return;
      }

      if (isSmoothRevealCaughtUp(synced) && burstsRef.current.length === 0) {
        return;
      }

      // Emit first grapheme immediately at t=0 so Summary/Transcript rows never show a blank dot
      if (beforeDisplayed === 0 && !isSmoothRevealCaughtUp(synced) && !initialFinalRef.current) {
        const nowImmediate = performance.now();
        const initialStep = stepSmoothReveal(synced, 16, isFinalRef.current);
        revealRef.current = initialStep.state;
        synced = initialStep.state;
        if (initialStep.newlyRevealed) {
          burstsRef.current.push({
            id: nextBurstIdRef.current++,
            text: initialStep.newlyRevealed,
            createdAt: nowImmediate,
          });
          setRenderSnapshot((cur) => ({
            settled: initialStep.settledText,
            bursts: [...burstsRef.current],
            refinedSettle: cur.refinedSettle,
          }));
          onRevealProgressRef.current?.();
        }
        if (initialStep.isCaughtUp && burstsRef.current.length === 0) {
          return;
        }
      }

      if (rafIdRef.current !== null) return;

      let lastTs = performance.now();

      const tick = (now: number) => {
        const dt = now - lastTs;
        lastTs = now;

        const step = stepSmoothReveal(revealRef.current, dt, isFinalRef.current);
        revealRef.current = step.state;

        // Expire settled bursts into plain settledText
        let burstsChanged = false;
        while (
          burstsRef.current.length > 0 &&
          (now - burstsRef.current[0].createdAt >= BURST_SETTLE_MS ||
            burstsRef.current.length >= MAX_ACTIVE_BURSTS)
        ) {
          burstsRef.current.shift();
          burstsChanged = true;
        }

        if (step.newlyRevealed) {
          burstsRef.current.push({
            id: nextBurstIdRef.current++,
            text: step.newlyRevealed,
            createdAt: now,
          });
          burstsChanged = true;
          onRevealProgressRef.current?.();
        }

        if (burstsChanged) {
          const activeLen = burstsRef.current.reduce((acc, b) => acc + b.text.length, 0);
          const displayedFull = getSmoothDisplayedText(step.state);
          const settled = displayedFull.slice(0, Math.max(0, displayedFull.length - activeLen));
          setRenderSnapshot((cur) => ({
            settled,
            bursts: [...burstsRef.current],
            refinedSettle: cur.refinedSettle,
          }));
        }

        if (step.isCaughtUp && burstsRef.current.length === 0) {
          rafIdRef.current = null;
          return;
        }

        rafIdRef.current = requestAnimationFrame(tick);
      };

      rafIdRef.current = requestAnimationFrame(tick);
    }, [text, isFinal, isRefined, enabled]);

    useEffect(() => {
      return () => {
        if (rafIdRef.current !== null) {
          cancelAnimationFrame(rafIdRef.current);
          rafIdRef.current = null;
        }
        if (settleTimerRef.current !== null) {
          clearTimeout(settleTimerRef.current);
          settleTimerRef.current = null;
        }
      };
    }, []);

    const combinedClass = [
      className,
      enabled && renderSnapshot.refinedSettle ? 'text-refined-settle' : '',
    ]
      .filter(Boolean)
      .join(' ');

    if (!enabled || renderSnapshot.bursts.length === 0) {
      return (
        <span className={combinedClass || undefined}>
          {!enabled ? text : renderSnapshot.settled}
        </span>
      );
    }

    return (
      <span className={combinedClass || undefined}>
        {renderSnapshot.settled}
        {renderSnapshot.bursts.map((burst) => (
          <span key={burst.id} className="word-fade-in">
            {burst.text}
          </span>
        ))}
      </span>
    );
  }
);

SmoothStreamingText.displayName = 'SmoothStreamingText';
