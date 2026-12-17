export const MAX_TELEPROMPTER_IMPORT_BYTES = 2 * 1024 * 1024;

export function sanitizeImportedScriptText(raw: string): string {
  const withoutBOM = raw.startsWith('\uFEFF') ? raw.slice(1) : raw;
  return withoutBOM.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

export type TeleprompterTokenKind = 'word' | 'cue';

export interface TeleprompterToken {
  id: number;
  blockIndex: number;
  paragraphID: number;
  kind: TeleprompterTokenKind;
  displayText: string;
  normalizedExact: string;
  normalizedFolded: string;
  isSpeakable: boolean;
  pauseWeight: number;
  isBold: boolean;
  isItalic: boolean;
  isCode: boolean;
}

export type TeleprompterBlockKind =
  | { type: 'paragraph' }
  | { type: 'bullet'; marker: string }
  | { type: 'heading'; level: number; text: string }
  | { type: 'note'; text: string }
  | { type: 'divider' };

export interface TeleprompterBlock {
  id: number;
  kind: TeleprompterBlockKind;
  isNewParagraph: boolean;
  anchorTokenIndex: number;
  tokens: TeleprompterToken[];
}

export interface TeleprompterScript {
  rawText: string;
  tokens: TeleprompterToken[];
  blocks: TeleprompterBlock[];
  speakableCount: number;
}

type InlineSegment =
  | { type: 'cue'; text: string }
  | { type: 'spoken'; text: string; isBold: boolean; isItalic: boolean; isCode: boolean };

const CJK_RE = /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af\uff00-\uffef]/;
const SENTENCE_END_RE = /[.!?。！？]$/;
const CLAUSE_END_RE = /[,;:、，；：]$/;
const TRIM_EDGE_RE = /^[\p{P}\p{S}\s]+|[\p{P}\p{S}\s]+$/gu;
const FILLER_WORDS = new Set(['uh', 'um', 'erm', 'ah', 'oh', 'hmm', 'a', 'o', 'u', 'umh']);

export function normalizeTeleprompterWordExact(raw: string): string {
  return raw.replace(TRIM_EDGE_RE, '').toLowerCase();
}

export function normalizeTeleprompterWordFolded(exact: string): string {
  if (!exact) return '';
  return exact
    .replace(/[đĐ]/g, 'd')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase();
}

function splitLineIntoSurfaceTokens(line: string): string[] {
  const rough = line.split(/\s+/).filter(Boolean);
  const result: string[] = [];

  for (const piece of rough) {
    const chars = Array.from(piece);
    const hasCJK = chars.some((ch) => CJK_RE.test(ch));
    if (!hasCJK || chars.length <= 2) {
      result.push(piece);
      continue;
    }

    let i = 0;
    while (i < chars.length) {
      if (CJK_RE.test(chars[i])) {
        let end = i + 1;
        if (end < chars.length && CJK_RE.test(chars[end])) end += 1;
        while (end < chars.length && '、。！？；：，「」『』（）【】・…—,.!?;:'.includes(chars[end])) {
          end += 1;
        }
        result.push(chars.slice(i, end).join(''));
        i = end;
      } else {
        let end = i + 1;
        while (end < chars.length && !CJK_RE.test(chars[end])) {
          end += 1;
        }
        result.push(chars.slice(i, end).join(''));
        i = end;
      }
    }
  }
  return result;
}

const TRAILING_ATTACH_PUNCTUATION = new Set(Array.from('.,;:!?)]}"\'”’…%。，！？；：、」』）】'));

function shouldAttachToPreviousWord(unit: string): boolean {
  if (!unit) return false;
  return Array.from(unit).every((ch) => TRAILING_ATTACH_PUNCTUATION.has(ch));
}

function computePauseWeight(unit: string): number {
  if (SENTENCE_END_RE.test(unit)) return 1.75;
  if (CLAUSE_END_RE.test(unit)) return 1.35;
  return 1.0;
}

function isDividerLine(trimmed: string): boolean {
  const stripped = trimmed.replace(/\s+/g, '');
  if (stripped.length < 3) return false;
  const first = stripped[0];
  if (first !== '-' && first !== '*' && first !== '_') return false;
  for (let i = 1; i < stripped.length; i += 1) {
    if (stripped[i] !== first) return false;
  }
  return true;
}

function parseHeadingLine(trimmed: string): { level: number; text: string } | null {
  const match = /^(#{1,6})\s+(.+)$/.exec(trimmed);
  if (!match) return null;
  const level = match[1].length;
  const rawTitle = match[2].replace(/\s+#+$/, '').trim();
  if (!rawTitle) return null;

  let cleaned = '';
  for (const seg of parseInlineSegments(rawTitle)) {
    cleaned += seg.type === 'cue' ? (cleaned ? ` [${seg.text}]` : `[${seg.text}]`) : seg.text;
  }
  cleaned = cleaned.trim() || rawTitle;
  return { level, text: cleaned };
}

function parseBlockquoteLine(trimmed: string): string | null {
  if (!trimmed.startsWith('>')) return null;
  const body = trimmed.replace(/^[\s>]+/, '').trim();
  return body || null;
}

function parseStandaloneHTMLComment(trimmed: string): string | null {
  if (!trimmed.startsWith('<!--') || !trimmed.endsWith('-->')) return null;
  const inner = trimmed.slice(4, -3);
  if (inner.includes('-->')) return null;
  const clean = inner.trim();
  return clean || null;
}

function parseStandaloneBracketCue(trimmed: string): string | null {
  if (!trimmed.startsWith('[') || !trimmed.endsWith(']') || trimmed.length < 2) return null;
  const inner = trimmed.slice(1, -1);
  if (inner.includes(']') || inner.includes('](')) return null;
  const clean = inner.trim();
  return clean || null;
}

function parseSpokenLineKind(trimmed: string): { kind: TeleprompterBlockKind; body: string } {
  const unordered = /^[-*+•]\s+(.+)$/.exec(trimmed);
  if (unordered) {
    const body = unordered[1].trim();
    if (body) return { kind: { type: 'bullet', marker: '•' }, body };
  }
  const ordered = /^(\d{1,3}[.)])\s+(.+)$/.exec(trimmed);
  if (ordered) {
    const body = ordered[2].trim();
    if (body) return { kind: { type: 'bullet', marker: ordered[1] }, body };
  }
  return { kind: { type: 'paragraph' }, body: trimmed };
}

const WORD_CHAR_RE = /[\p{L}\p{N}]/u;

function parseInlineSegments(body: string): InlineSegment[] {
  const result: InlineSegment[] = [];
  let plain = '';
  let idx = 0;

  const flushPlain = () => {
    if (!plain) return;
    result.push({ type: 'spoken', text: plain, isBold: false, isItalic: false, isCode: false });
    plain = '';
  };

  while (idx < body.length) {
    const ch = body[idx];

    if (ch === '\\' && idx + 1 < body.length) {
      plain += body[idx + 1];
      idx += 2;
      continue;
    }

    if (body.startsWith('<!--', idx)) {
      const closeIdx = body.indexOf('-->', idx + 4);
      if (closeIdx !== -1) {
        flushPlain();
        const inner = body.slice(idx + 4, closeIdx).trim();
        if (inner) result.push({ type: 'cue', text: inner });
        idx = closeIdx + 3;
        continue;
      }
    }

    if (ch === '[') {
      const closeBracket = body.indexOf(']', idx + 1);
      if (closeBracket !== -1) {
        if (body[closeBracket + 1] === '(') {
          const closeParen = body.indexOf(')', closeBracket + 2);
          if (closeParen !== -1) {
            flushPlain();
            const label = body.slice(idx + 1, closeBracket);
            for (const s of parseInlineSegments(label)) {
              if (s.type === 'spoken') result.push(s);
            }
            idx = closeParen + 1;
            continue;
          }
        } else {
          const rawCue = body.slice(idx + 1, closeBracket).trim();
          if (rawCue && !rawCue.includes('[')) {
            flushPlain();
            result.push({ type: 'cue', text: rawCue });
            idx = closeBracket + 1;
            continue;
          }
        }
      }
    }

    if (ch === '`') {
      const closeTick = body.indexOf('`', idx + 1);
      if (closeTick !== -1) {
        const inner = body.slice(idx + 1, closeTick);
        if (inner) {
          flushPlain();
          result.push({ type: 'spoken', text: inner, isBold: false, isItalic: false, isCode: true });
          idx = closeTick + 1;
          continue;
        }
      }
    }

    if (body.startsWith('**', idx) || body.startsWith('__', idx)) {
      const marker = body.slice(idx, idx + 2);
      const closeIdx = body.indexOf(marker, idx + 2);
      if (closeIdx !== -1) {
        const inner = body.slice(idx + 2, closeIdx);
        if (inner.trim()) {
          flushPlain();
          if (marker === '__' && inner.startsWith('*') && inner.endsWith('*') && inner.length > 2) {
            result.push({
              type: 'spoken',
              text: inner.slice(1, -1),
              isBold: true,
              isItalic: true,
              isCode: false,
            });
          } else {
            result.push({ type: 'spoken', text: inner, isBold: true, isItalic: false, isCode: false });
          }
          idx = closeIdx + 2;
          continue;
        }
      }
    }

    if (ch === '*' || ch === '_') {
      const prevChar = idx > 0 ? body[idx - 1] : '';
      const nextChar = idx + 1 < body.length ? body[idx + 1] : '';
      const validOpener =
        ch === '_'
          ? (!prevChar || !WORD_CHAR_RE.test(prevChar)) && Boolean(nextChar) && !/\s/.test(nextChar)
          : Boolean(nextChar) && !/\s/.test(nextChar);

      if (validOpener) {
        let scan = idx + 1;
        let foundClose = -1;
        while (scan < body.length) {
          if (body[scan] === ch) {
            const beforeClose = body[scan - 1];
            const afterClose = scan + 1 < body.length ? body[scan + 1] : '';
            const validCloser =
              ch === '_'
                ? !/\s/.test(beforeClose) && (!afterClose || !WORD_CHAR_RE.test(afterClose))
                : !/\s/.test(beforeClose);
            if (validCloser) {
              foundClose = scan;
              break;
            }
          }
          scan += 1;
        }

        if (foundClose !== -1) {
          const inner = body.slice(idx + 1, foundClose);
          if (inner) {
            flushPlain();
            result.push({ type: 'spoken', text: inner, isBold: false, isItalic: true, isCode: false });
            idx = foundClose + 1;
            continue;
          }
        }
      }
    }

    plain += ch;
    idx += 1;
  }

  flushPlain();
  return result;
}

export function parseTeleprompterScript(text: string): TeleprompterScript {
  if (!text.trim()) {
    return { rawText: text, tokens: [], blocks: [], speakableCount: 0 };
  }

  const rawLines = text.split(/\r?\n/);
  const allTokens: TeleprompterToken[] = [];
  const blocks: TeleprompterBlock[] = [];
  let speakableCount = 0;
  let paragraphID = 0;

  for (const line of rawLines) {
    const trimmed = line.trim();
    if (!trimmed) continue;

    if (isDividerLine(trimmed)) {
      blocks.push({
        id: blocks.length,
        kind: { type: 'divider' },
        isNewParagraph: true,
        anchorTokenIndex: allTokens.length,
        tokens: [],
      });
      continue;
    }

    const heading = parseHeadingLine(trimmed);
    if (heading) {
      blocks.push({
        id: blocks.length,
        kind: { type: 'heading', level: heading.level, text: heading.text },
        isNewParagraph: true,
        anchorTokenIndex: allTokens.length,
        tokens: [],
      });
      continue;
    }

    const quoteNote = parseBlockquoteLine(trimmed);
    if (quoteNote) {
      blocks.push({
        id: blocks.length,
        kind: { type: 'note', text: quoteNote },
        isNewParagraph: true,
        anchorTokenIndex: allTokens.length,
        tokens: [],
      });
      continue;
    }

    const htmlNote = parseStandaloneHTMLComment(trimmed);
    if (htmlNote) {
      blocks.push({
        id: blocks.length,
        kind: { type: 'note', text: htmlNote },
        isNewParagraph: true,
        anchorTokenIndex: allTokens.length,
        tokens: [],
      });
      continue;
    }

    const bracketNote = parseStandaloneBracketCue(trimmed);
    if (bracketNote) {
      blocks.push({
        id: blocks.length,
        kind: { type: 'note', text: bracketNote },
        isNewParagraph: true,
        anchorTokenIndex: allTokens.length,
        tokens: [],
      });
      continue;
    }

    const { kind: lineKind, body: spokenBody } = parseSpokenLineKind(trimmed);
    const segments = parseInlineSegments(spokenBody);
    if (segments.length === 0) continue;

    paragraphID += 1;
    let currentBlockTokens: TeleprompterToken[] = [];
    let isFirstBlockOfParagraph = true;

    const appendTokenToBlocks = (token: TeleprompterToken, isSentenceBoundary: boolean) => {
      allTokens.push(token);
      currentBlockTokens.push(token);

      const shouldFlush =
        (currentBlockTokens.length >= 180 && isSentenceBoundary) ||
        currentBlockTokens.length >= 320;
      if (shouldFlush) {
        const blockKind: TeleprompterBlockKind =
          lineKind.type === 'bullet'
            ? { type: 'bullet', marker: isFirstBlockOfParagraph ? lineKind.marker : '' }
            : lineKind;
        blocks.push({
          id: blocks.length,
          kind: blockKind,
          isNewParagraph: isFirstBlockOfParagraph,
          anchorTokenIndex: currentBlockTokens[0]?.id ?? allTokens.length,
          tokens: currentBlockTokens,
        });
        currentBlockTokens = [];
        isFirstBlockOfParagraph = false;
      }
    };

    for (const seg of segments) {
      if (seg.type === 'cue') {
        const blockID = blocks.length;
        const token: TeleprompterToken = {
          id: allTokens.length,
          blockIndex: blockID,
          paragraphID,
          kind: 'cue',
          displayText: seg.text,
          normalizedExact: '',
          normalizedFolded: '',
          isSpeakable: false,
          pauseWeight: 0,
          isBold: false,
          isItalic: false,
          isCode: false,
        };
        appendTokenToBlocks(token, false);
      } else {
        const rawUnits = splitLineIntoSurfaceTokens(seg.text);
        for (const unit of rawUnits) {
          const exact = normalizeTeleprompterWordExact(unit);
          const folded = normalizeTeleprompterWordFolded(exact);
          const speakable = folded.length > 0;
          const weight = computePauseWeight(unit);

          // Attach trailing punctuation (e.g. comma/period right after **bold** or [link](url))
          // onto the preceding word token so no awkward space appears before punctuation.
          if (
            !speakable &&
            shouldAttachToPreviousWord(unit) &&
            allTokens.length > 0 &&
            currentBlockTokens.length > 0
          ) {
            const lastTok = allTokens[allTokens.length - 1];
            if (lastTok.paragraphID === paragraphID && lastTok.kind === 'word') {
              lastTok.displayText += unit;
              lastTok.pauseWeight = Math.max(lastTok.pauseWeight, weight);
              continue;
            }
          }

          const blockID = blocks.length;
          if (speakable) speakableCount += 1;

          const token: TeleprompterToken = {
            id: allTokens.length,
            blockIndex: blockID,
            paragraphID,
            kind: 'word',
            displayText: unit,
            normalizedExact: exact,
            normalizedFolded: folded,
            isSpeakable: speakable,
            pauseWeight: weight,
            isBold: seg.isBold,
            isItalic: seg.isItalic,
            isCode: seg.isCode,
          };
          appendTokenToBlocks(token, SENTENCE_END_RE.test(unit));
        }
      }
    }

    if (currentBlockTokens.length > 0) {
      const blockKind: TeleprompterBlockKind =
        lineKind.type === 'bullet'
          ? { type: 'bullet', marker: isFirstBlockOfParagraph ? lineKind.marker : '' }
          : lineKind;
      blocks.push({
        id: blocks.length,
        kind: blockKind,
        isNewParagraph: isFirstBlockOfParagraph,
        anchorTokenIndex: currentBlockTokens[0]?.id ?? allTokens.length,
        tokens: currentBlockTokens,
      });
    }
  }

  return { rawText: text, tokens: allTokens, blocks, speakableCount };
}

export function activeHeadingBlockID(
  script: TeleprompterScript,
  cursorIndex: number
): number | null {
  let latest: number | null = null;
  for (const block of script.blocks) {
    if (block.kind.type === 'heading' && block.anchorTokenIndex <= cursorIndex) {
      latest = block.id;
    }
  }
  return latest;
}

export function firstSpeakableIndex(script: TeleprompterScript, fromIndex: number): number {
  if (script.tokens.length === 0) return 0;
  const start = Math.max(0, Math.min(fromIndex, script.tokens.length));
  for (let i = start; i < script.tokens.length; i += 1) {
    if (script.tokens[i].isSpeakable) return i;
  }
  return script.tokens.length;
}

export function activeSentenceRange(
  script: TeleprompterScript,
  cursorIndex: number
): [number, number] | null {
  const { tokens } = script;
  if (tokens.length === 0) return null;
  const clamped = Math.max(0, Math.min(cursorIndex, tokens.length - 1));
  const targetParagraph = tokens[clamped].paragraphID;

  let start = clamped;
  while (start > 0) {
    const prev = tokens[start - 1];
    if (prev.paragraphID !== targetParagraph) break;
    if (prev.kind === 'word' && SENTENCE_END_RE.test(prev.displayText)) break;
    if (clamped - start >= 10) break;
    start -= 1;
  }

  let end = clamped;
  while (end < tokens.length - 1) {
    const next = tokens[end + 1];
    if (next.paragraphID !== targetParagraph) break;
    if (tokens[end].kind === 'word' && SENTENCE_END_RE.test(tokens[end].displayText)) break;
    if (end - clamped >= 12) break;
    end += 1;
  }

  return [start, end];
}

export function teleprompterProgress(script: TeleprompterScript, cursorIndex: number): number {
  if (script.speakableCount <= 0) return 0;
  const clamped = Math.max(0, Math.min(cursorIndex, script.tokens.length));
  let done = 0;
  for (let i = 0; i < clamped; i += 1) {
    if (script.tokens[i].isSpeakable) done += 1;
  }
  return Math.min(1, Math.max(0, done / script.speakableCount));
}

export function estimatedRemainingSeconds(
  script: TeleprompterScript,
  cursorIndex: number,
  wpm: number
): number {
  const clamped = Math.max(0, Math.min(cursorIndex, script.tokens.length));
  const safeWPM = Math.max(40, wpm);
  let remaining = 0;
  for (let i = clamped; i < script.tokens.length; i += 1) {
    if (script.tokens[i].isSpeakable) remaining += 1;
  }
  if (remaining <= 0) return 0;
  return Math.ceil((remaining / safeWPM) * 60);
}

interface SpokenWord {
  exact: string;
  folded: string;
}

function extractSpokenWords(text: string): SpokenWord[] {
  const rough = text.split(/\s+/).filter(Boolean);
  const out: SpokenWord[] = [];

  for (const piece of rough) {
    const chars = Array.from(piece);
    const hasCJK = chars.some((ch) => CJK_RE.test(ch));
    if (hasCJK && chars.length > 2) {
      let i = 0;
      while (i < chars.length) {
        if (CJK_RE.test(chars[i])) {
          const step = i + 1 < chars.length && CJK_RE.test(chars[i + 1]) ? 2 : 1;
          const exact = normalizeTeleprompterWordExact(chars.slice(i, i + step).join(''));
          const folded = normalizeTeleprompterWordFolded(exact);
          if (folded) out.push({ exact, folded });
          i += step;
        } else {
          let end = i + 1;
          while (end < chars.length && !CJK_RE.test(chars[end])) end += 1;
          const exact = normalizeTeleprompterWordExact(chars.slice(i, end).join(''));
          const folded = normalizeTeleprompterWordFolded(exact);
          if (folded && !FILLER_WORDS.has(folded)) out.push({ exact, folded });
          i = end;
        }
      }
    } else {
      const exact = normalizeTeleprompterWordExact(piece);
      const folded = normalizeTeleprompterWordFolded(exact);
      if (folded && !FILLER_WORDS.has(folded)) {
        out.push({ exact, folded });
      }
    }
  }
  return out;
}

function levenshtein(lhs: string, rhs: string): number {
  const a = Array.from(lhs);
  const b = Array.from(rhs);
  if (a.length === 0) return b.length;
  if (b.length === 0) return a.length;
  let prev = Array.from({ length: b.length + 1 }, (_, idx) => idx);
  let curr = new Array<number>(b.length + 1).fill(0);

  for (let i = 1; i <= a.length; i += 1) {
    curr[0] = i;
    for (let j = 1; j <= b.length; j += 1) {
      const cost = a[i - 1] === b[j - 1] ? 0 : 1;
      curr[j] = Math.min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost);
    }
    const tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[b.length];
}

function wordSimilarity(spoken: SpokenWord, token: TeleprompterToken): number {
  if (!token.isSpeakable || !spoken.folded) return 0;
  if (spoken.exact === token.normalizedExact) return 1.0;
  if (spoken.folded === token.normalizedFolded) return 0.94;

  const a = spoken.folded;
  const b = token.normalizedFolded;
  if (Math.min(a.length, b.length) >= 4 && (a.startsWith(b) || b.startsWith(a))) {
    return 0.82;
  }
  if (Math.min(a.length, b.length) < 4) return 0;
  const dist = levenshtein(a, b);
  const sim = 1 - dist / Math.max(a.length, b.length);
  return sim >= 0.72 ? 0.75 * sim : 0;
}

export class TeleprompterAligner {
  private script: TeleprompterScript;
  private cursor: number;
  private recentSpokenWords: SpokenWord[] = [];

  constructor(script: TeleprompterScript) {
    this.script = script;
    this.cursor = firstSpeakableIndex(script, 0);
  }

  get cursorIndex(): number {
    return this.cursor;
  }

  updateScript(newScript: TeleprompterScript, preserveCursor = true): void {
    this.script = newScript;
    if (preserveCursor) {
      this.cursor = firstSpeakableIndex(
        newScript,
        Math.min(this.cursor, newScript.tokens.length)
      );
    } else {
      this.cursor = firstSpeakableIndex(newScript, 0);
      this.recentSpokenWords = [];
    }
  }

  reset(): void {
    this.cursor = firstSpeakableIndex(this.script, 0);
    this.recentSpokenWords = [];
  }

  seek(index: number): void {
    const clamped = Math.max(0, Math.min(index, this.script.tokens.length));
    this.cursor = firstSpeakableIndex(this.script, clamped);
    this.recentSpokenWords = [];
  }

  advanceOneWord(): boolean {
    if (this.cursor >= this.script.tokens.length) return false;
    const current = firstSpeakableIndex(this.script, this.cursor);
    if (current >= this.script.tokens.length) {
      this.cursor = this.script.tokens.length;
      return false;
    }
    this.cursor = firstSpeakableIndex(this.script, current + 1);
    return this.cursor < this.script.tokens.length;
  }

  applySpokenText(text: string, isCumulativePartial = false): number {
    const extracted = extractSpokenWords(text);
    if (extracted.length === 0) return this.cursor;

    if (isCumulativePartial) {
      this.recentSpokenWords = extracted.slice(-18);
    } else {
      this.recentSpokenWords.push(...extracted);
      if (this.recentSpokenWords.length > 18) {
        this.recentSpokenWords = this.recentSpokenWords.slice(-18);
      }
    }

    const windowPositions = this.collectWindowSpeakablePositions(24);
    if (windowPositions.length === 0) return this.cursor;

    let bestScore = -Infinity;
    let bestEndPos: number | null = null;

    const tailCounts = [4, 3, 2, 1];
    for (let windowIdx = 0; windowIdx < windowPositions.length; windowIdx += 1) {
      const candidateTokenIdx = windowPositions[windowIdx];
      const jump = windowIdx;

      for (const tailLen of tailCounts) {
        if (this.recentSpokenWords.length < tailLen) continue;
        const spokenSlice = this.recentSpokenWords.slice(-tailLen);
        const lastSpoken = spokenSlice[tailLen - 1];
        const candidateToken = this.script.tokens[candidateTokenIdx];
        const anchorSim = wordSimilarity(lastSpoken, candidateToken);
        if (anchorSim < 0.72) continue;

        let totalSim = anchorSim;
        let matchCount = 1;
        let scanPosIdx = windowIdx - 1;
        let sIdx = tailLen - 2;

        while (sIdx >= 0 && scanPosIdx >= 0) {
          const sWord = spokenSlice[sIdx];
          let matchedHere = false;
          const minLookback = Math.max(0, scanPosIdx - 1);
          for (let lookback = scanPosIdx; lookback >= minLookback; lookback -= 1) {
            const sim = wordSimilarity(
              sWord,
              this.script.tokens[windowPositions[lookback]]
            );
            if (sim >= 0.72) {
              totalSim += sim;
              matchCount += 1;
              scanPosIdx = lookback - 1;
              matchedHere = true;
              break;
            }
          }
          if (!matchedHere) {
            scanPosIdx -= 1;
          }
          sIdx -= 1;
        }

        const avgSim = totalSim / matchCount;
        let valid = false;
        if (jump <= 2) {
          if (matchCount === 1) {
            valid = anchorSim >= 0.85 && (jump === 0 || lastSpoken.folded.length >= 3);
          } else {
            valid = avgSim >= 0.72;
          }
        } else if (jump <= 8) {
          valid = matchCount >= 2 && avgSim >= 0.75;
        } else {
          valid = matchCount >= 3 && avgSim >= 0.78;
        }
        if (!valid) continue;

        const score = matchCount * avgSim - 0.015 * jump;
        if (score > bestScore) {
          bestScore = score;
          bestEndPos = candidateTokenIdx;
        }
      }
    }

    if (bestEndPos !== null) {
      this.cursor = firstSpeakableIndex(this.script, bestEndPos + 1);
    }
    return this.cursor;
  }

  private collectWindowSpeakablePositions(maxLookahead: number): number[] {
    const positions: number[] = [];
    let i = firstSpeakableIndex(this.script, this.cursor);
    while (i < this.script.tokens.length && positions.length <= maxLookahead) {
      if (this.script.tokens[i].isSpeakable) {
        positions.push(i);
      }
      i += 1;
    }
    return positions;
  }
}
