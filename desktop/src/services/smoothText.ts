export interface SmoothRevealState {
  targetText: string;
  targetChars: string[];
  stepEndOffsets: number[];
  wordEndOffsets: number[];
  displayedCharCount: number;
  carryMs: number;
  observedMsPerChar: number | null;
  lastSyncAtMs: number | null;
}

const CJK_CHAR_RE = /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af\uff00-\uffef]/;
const CJK_TRAILING_PUNCT_RE = /^[、。！？；：，「」『』（）【】・…—]/;
const WHITESPACE_RE = /^\s/;

let cachedGraphemeSegmenter: Intl.Segmenter | null | undefined;

function getGraphemeSegmenter(): Intl.Segmenter | null {
  if (cachedGraphemeSegmenter !== undefined) return cachedGraphemeSegmenter;
  try {
    if (typeof Intl !== 'undefined' && typeof Intl.Segmenter === 'function') {
      cachedGraphemeSegmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
    } else {
      cachedGraphemeSegmenter = null;
    }
  } catch {
    cachedGraphemeSegmenter = null;
  }
  return cachedGraphemeSegmenter;
}

/**
 * Splits text into extended grapheme clusters so Vietnamese diacritics and emoji
 * are never torn apart during progressive reveal.
 */
export function splitGraphemes(text: string): string[] {
  if (!text) return [];
  const segmenter = getGraphemeSegmenter();
  if (segmenter) {
    const out: string[] = [];
    for (const part of segmenter.segment(text)) {
      out.push(part.segment);
    }
    return out;
  }
  return Array.from(text);
}

/**
 * Splits text into whole-word / CJK units (preserving word boundaries for Refiner prefix matching).
 */
export function tokenizeForSmoothReveal(text: string): string[] {
  if (!text) return [];
  const chars = splitGraphemes(text);
  const tokens: string[] = [];
  let i = 0;

  while (i < chars.length) {
    if (WHITESPACE_RE.test(chars[i])) {
      let wsEnd = i + 1;
      while (wsEnd < chars.length && WHITESPACE_RE.test(chars[wsEnd])) {
        wsEnd += 1;
      }
      const ws = chars.slice(i, wsEnd).join('');
      if (tokens.length > 0) {
        tokens[tokens.length - 1] += ws;
      } else {
        tokens.push(ws);
      }
      i = wsEnd;
      continue;
    }

    if (CJK_CHAR_RE.test(chars[i])) {
      let end = i + 1;
      if (end < chars.length && CJK_CHAR_RE.test(chars[end])) {
        end += 1;
      }
      while (end < chars.length && CJK_TRAILING_PUNCT_RE.test(chars[end])) {
        end += 1;
      }
      while (end < chars.length && WHITESPACE_RE.test(chars[end])) {
        end += 1;
      }
      tokens.push(chars.slice(i, end).join(''));
      i = end;
      continue;
    }

    let end = i + 1;
    while (
      end < chars.length &&
      !WHITESPACE_RE.test(chars[end]) &&
      !CJK_CHAR_RE.test(chars[end])
    ) {
      end += 1;
    }
    while (end < chars.length && WHITESPACE_RE.test(chars[end])) {
      end += 1;
    }
    tokens.push(chars.slice(i, end).join(''));
    i = end;
  }

  return tokens;
}

function buildTokenEndOffsets(tokens: string[]): number[] {
  const offsets: number[] = [];
  let cursor = 0;
  for (const tok of tokens) {
    cursor += splitGraphemes(tok).length;
    offsets.push(cursor);
  }
  return offsets;
}

/**
 * Groups each non-whitespace grapheme with any trailing whitespace so reveal frames
 * never stall on an invisible space step.
 */
export function buildGraphemeStepOffsets(graphemes: string[]): number[] {
  if (graphemes.length === 0) return [];
  const offsets: number[] = [];
  let i = 0;

  // Attach any leading whitespace at index 0 to the first visible grapheme
  while (i < graphemes.length && WHITESPACE_RE.test(graphemes[i])) {
    i += 1;
  }
  if (i >= graphemes.length) {
    return [graphemes.length];
  }

  while (i < graphemes.length) {
    let end = i + 1;
    while (end < graphemes.length && WHITESPACE_RE.test(graphemes[end])) {
      end += 1;
    }
    offsets.push(end);
    i = end;
  }
  return offsets;
}

export function getSmoothDisplayedText(state: SmoothRevealState): string {
  if (state.displayedCharCount >= state.targetChars.length) {
    return state.targetText;
  }
  if (state.displayedCharCount <= 0) return '';
  return state.targetChars.slice(0, state.displayedCharCount).join('');
}

export function isSmoothRevealCaughtUp(state: SmoothRevealState): boolean {
  return state.displayedCharCount >= state.targetChars.length;
}

/**
 * Adaptive Jitter-Buffer pacing in ms per grapheme step:
 * blends with the live observed Gemini arrival cadence (EMA) for small/medium backlogs
 * so characters glide continuously across chunk gaps while capping max catch-up lag.
 */
export function computeAdaptiveMsPerChar(
  backlog: number,
  isFinal: boolean,
  observedMsPerChar?: number | null
): number {
  if (backlog <= 0) return 0;
  if (isFinal) {
    return Math.min(24, Math.max(8, 360 / Math.max(1, backlog)));
  }

  let base: number;
  if (backlog <= 12) base = 52;
  else if (backlog <= 30) base = 40;
  else if (backlog <= 60) base = 28;
  else if (backlog <= 110) base = 19;
  else base = Math.max(8, 1500 / backlog);

  if (observedMsPerChar != null && Number.isFinite(observedMsPerChar)) {
    if (backlog <= 14) {
      return Math.max(base, Math.min(72, observedMsPerChar * 1.12));
    }
    if (backlog <= 35) {
      return 0.5 * base + 0.5 * observedMsPerChar;
    }
  }
  return base;
}

export function createSmoothRevealState(
  initialText = '',
  showImmediately = false
): SmoothRevealState {
  const targetChars = splitGraphemes(initialText);
  const stepEndOffsets = buildGraphemeStepOffsets(targetChars);
  const wordEndOffsets = buildTokenEndOffsets(tokenizeForSmoothReveal(initialText));
  return {
    targetText: initialText,
    targetChars,
    stepEndOffsets,
    wordEndOffsets,
    displayedCharCount: showImmediately ? targetChars.length : 0,
    carryMs: 0,
    observedMsPerChar: null,
    lastSyncAtMs: null,
  };
}

export function syncSmoothRevealTarget(
  state: SmoothRevealState,
  nextText: string,
  options?: { snap?: boolean; smoothReplace?: boolean; nowMs?: number }
): SmoothRevealState {
  if (nextText === state.targetText && !options?.snap) {
    return state;
  }

  const nextChars = splitGraphemes(nextText);
  const nextStepOffsets = buildGraphemeStepOffsets(nextChars);
  const nextWordOffsets = buildTokenEndOffsets(tokenizeForSmoothReveal(nextText));

  // Update arrival-cadence EMA on genuine streaming extensions
  let nextObserved = state.observedMsPerChar;
  const deltaChars = Math.max(0, nextChars.length - state.targetChars.length);
  if (
    !options?.snap &&
    deltaChars >= 4 &&
    state.lastSyncAtMs !== null &&
    options?.nowMs !== undefined
  ) {
    const dt = options.nowMs - state.lastSyncAtMs;
    if (dt >= 150 && dt <= 3500) {
      const sample = Math.max(14, Math.min(95, dt / deltaChars));
      nextObserved =
        nextObserved === null ? sample : nextObserved * 0.65 + sample * 0.35;
    }
  }
  const nextSyncAt = options?.nowMs ?? state.lastSyncAtMs;

  if (options?.snap) {
    return {
      targetText: nextText,
      targetChars: nextChars,
      stepEndOffsets: nextStepOffsets,
      wordEndOffsets: nextWordOffsets,
      displayedCharCount: nextChars.length,
      carryMs: 0,
      observedMsPerChar: nextObserved,
      lastSyncAtMs: nextSyncAt,
    };
  }

  if (state.displayedCharCount <= 0 || !state.targetText) {
    return {
      targetText: nextText,
      targetChars: nextChars,
      stepEndOffsets: nextStepOffsets,
      wordEndOffsets: nextWordOffsets,
      displayedCharCount: 0,
      // Pre-seed carry so first grapheme emits immediately at t=0 without a blank bullet flash
      carryMs: nextChars.length > 0 ? Math.max(state.carryMs, 80) : 0,
      observedMsPerChar: nextObserved,
      lastSyncAtMs: nextSyncAt,
    };
  }

  const prevDisplayedChars = state.targetChars.slice(0, state.displayedCharCount);
  const prevDisplayed = prevDisplayedChars.join('');
  const prevTrimmedLen = splitGraphemes(prevDisplayed.trimEnd()).length;

  const limit = Math.min(prevDisplayedChars.length, nextChars.length);
  let commonChars = 0;
  while (commonChars < limit && prevDisplayedChars[commonChars] === nextChars[commonChars]) {
    commonChars += 1;
  }

  // Handle prefix shrink cleanly (e.g. paragraph split trimmed the trailing remainder)
  if (commonChars === nextChars.length && nextChars.length < state.displayedCharCount) {
    return {
      targetText: nextText,
      targetChars: nextChars,
      stepEndOffsets: nextStepOffsets,
      wordEndOffsets: nextWordOffsets,
      displayedCharCount: nextChars.length,
      carryMs: 0,
      observedMsPerChar: nextObserved,
      lastSyncAtMs: nextSyncAt,
    };
  }

  // Keep streaming smoothly whenever already-displayed text remains intact at start of nextText
  const isExtension = commonChars >= prevTrimmedLen;
  if (!isExtension) {
    if (options?.smoothReplace) {
      let safeWordPrefixEnd = 0;
      for (const end of nextWordOffsets) {
        if (end <= commonChars) {
          safeWordPrefixEnd = end;
        } else {
          break;
        }
      }
      return {
        targetText: nextText,
        targetChars: nextChars,
        stepEndOffsets: nextStepOffsets,
        wordEndOffsets: nextWordOffsets,
        displayedCharCount: safeWordPrefixEnd,
        carryMs: safeWordPrefixEnd < nextChars.length ? 80 : 0,
        observedMsPerChar: nextObserved,
        lastSyncAtMs: nextSyncAt,
      };
    }

    return {
      targetText: nextText,
      targetChars: nextChars,
      stepEndOffsets: nextStepOffsets,
      wordEndOffsets: nextWordOffsets,
      displayedCharCount: nextChars.length,
      carryMs: 0,
      observedMsPerChar: nextObserved,
      lastSyncAtMs: nextSyncAt,
    };
  }

  return {
    targetText: nextText,
    targetChars: nextChars,
    stepEndOffsets: nextStepOffsets,
    wordEndOffsets: nextWordOffsets,
    displayedCharCount: commonChars,
    carryMs: state.carryMs,
    observedMsPerChar: nextObserved,
    lastSyncAtMs: nextSyncAt,
  };
}

function collectActionableBoundaries(
  targetChars: string[],
  stepEndOffsets: number[],
  displayedCharCount: number
): number[] {
  const actionable: number[] = [];
  let segStart = displayedCharCount;
  for (const end of stepEndOffsets) {
    if (end <= displayedCharCount) continue;
    const segment = targetChars.slice(segStart, end).join('');
    if (segment.trim().length > 0) {
      actionable.push(end);
      segStart = end;
    }
  }
  return actionable;
}

export function stepSmoothReveal(
  state: SmoothRevealState,
  deltaMs: number,
  isFinal: boolean
): {
  state: SmoothRevealState;
  settledText: string;
  newlyRevealed: string;
  isCaughtUp: boolean;
} {
  const totalChars = state.targetChars.length;
  if (state.displayedCharCount >= totalChars) {
    return {
      state: state.carryMs === 0 ? state : { ...state, carryMs: 0 },
      settledText: state.targetText,
      newlyRevealed: '',
      isCaughtUp: true,
    };
  }

  const actionableEnds = collectActionableBoundaries(
    state.targetChars,
    state.stepEndOffsets,
    state.displayedCharCount
  );

  // Only trailing whitespace remains: absorb immediately without burning a frame
  if (actionableEnds.length === 0) {
    const settled = getSmoothDisplayedText(state);
    const trailing = state.targetChars.slice(state.displayedCharCount).join('');
    return {
      state: {
        ...state,
        displayedCharCount: totalChars,
        carryMs: 0,
      },
      settledText: settled,
      newlyRevealed: trailing,
      isCaughtUp: true,
    };
  }

  const clampedDelta = Math.max(0, Math.min(100, deltaMs));
  const backlog = actionableEnds.length;
  const msPerChar = computeAdaptiveMsPerChar(backlog, isFinal, state.observedMsPerChar);
  const budget = state.carryMs + clampedDelta;
  const stepCount = msPerChar > 0 ? Math.floor(budget / msPerChar) : backlog;

  if (stepCount <= 0) {
    return {
      state: { ...state, carryMs: budget },
      settledText: getSmoothDisplayedText(state),
      newlyRevealed: '',
      isCaughtUp: false,
    };
  }

  const boundedSteps = Math.min(backlog, stepCount);
  const nextCharCount =
    boundedSteps >= backlog ? totalChars : actionableEnds[boundedSteps - 1];
  const nextCarry =
    nextCharCount >= totalChars ? 0 : Math.max(0, budget - boundedSteps * msPerChar);

  const settledText = getSmoothDisplayedText(state);
  const newlyRevealed = state.targetChars
    .slice(state.displayedCharCount, nextCharCount)
    .join('');

  return {
    state: {
      ...state,
      displayedCharCount: nextCharCount,
      carryMs: nextCarry,
    },
    settledText,
    newlyRevealed,
    isCaughtUp: nextCharCount >= totalChars,
  };
}

/**
 * Splits overly long live transcript paragraphs into readable 3-5 line chunks (~190 chars on sentence end,
 * or 340 chars on whitespace) to prevent 15+ line blocks from causing multi-line layout jumps.
 */
export function splitLongLiveTranscript(
  text: string
): { completed: string; remainder: string | null } | null {
  const chars = splitGraphemes(text);
  if (chars.length < 190) return null;

  for (let i = chars.length - 1; i >= 130; i -= 1) {
    if ('.!?。！？'.includes(chars[i])) {
      const atEnd = i === chars.length - 1;
      const followedBySpace = !atEnd && WHITESPACE_RE.test(chars[i + 1]);
      if (atEnd || followedBySpace) {
        const completed = chars.slice(0, i + 1).join('').trim();
        const remainder = chars.slice(i + 1).join('').trim();
        if (completed) {
          return { completed, remainder: remainder.length > 0 ? remainder : null };
        }
      }
    }
  }

  if (chars.length >= 340) {
    const startScan = Math.min(chars.length - 1, 300);
    for (let i = startScan; i >= 120; i -= 1) {
      if (WHITESPACE_RE.test(chars[i])) {
        const completed = chars.slice(0, i).join('').trim();
        const remainder = chars.slice(i + 1).join('').trim();
        if (completed && remainder) {
          return { completed, remainder };
        }
      }
    }
  }

  return null;
}
