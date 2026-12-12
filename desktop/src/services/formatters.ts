import {
  DEFAULT_TRANSLATION_DOMAIN_ID,
  domainLocalizedDisplayName,
  resolveDomainIDByName,
  resolveTranslationDomain,
} from '../models/domains';
import {
  MeetingMinutesMetadata,
  ParsedSavedMeeting,
  QuestionChatMessage,
  SavedMeetingSession,
  StageSummary,
  SummaryNote,
  TranscriptEntry,
  targetDisplayName,
} from '../models/types';

export function formatElapsedSeconds(totalSeconds: number): string {
  const clamped = Math.max(0, Math.floor(totalSeconds));
  if (clamped >= 3600) {
    const hours = Math.floor(clamped / 3600);
    const mins = Math.floor((clamped % 3600) / 60);
    const secs = clamped % 60;
    return `${hours}:${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
  }
  const mins = Math.floor(clamped / 60);
  const secs = clamped % 60;
  return `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}`;
}

export function formatTimeRange(startSec: number, endSec: number): string {
  return `${formatElapsedSeconds(startSec)} – ${formatElapsedSeconds(endSec)}`;
}

export function formatClockHMS(ms: number): string {
  const d = new Date(ms);
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}:${String(d.getSeconds()).padStart(2, '0')}`;
}

export function formatDateTimeFull(ms: number): string {
  const d = new Date(ms);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day} ${formatClockHMS(ms)}`;
}

export function formatDateShort(ms: number): string {
  const d = new Date(ms);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  return `${y}-${m}-${day} ${hh}:${mm}`;
}

export function formatFileStamp(ms: number): string {
  const d = new Date(ms);
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  const hh = String(d.getHours()).padStart(2, '0');
  const mm = String(d.getMinutes()).padStart(2, '0');
  const ss = String(d.getSeconds()).padStart(2, '0');
  return `${y}-${m}-${day}_${hh}-${mm}-${ss}`;
}

export function formatByteSize(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const kb = bytes / 1024;
  if (kb < 1024) return `${kb.toFixed(1)} KB`;
  return `${(kb / 1024).toFixed(1)} MB`;
}

export const SummaryBulletParser = {
  leadingHeaders: new Set([
    'tóm tắt',
    'tóm tắt:',
    'ý chính',
    'ý chính:',
    'các ý chính',
    'các ý chính:',
    'ghi chú',
    'ghi chú:',
    'key points',
    'key points:',
  ]),

  skipTokens: new Set([
    'skip',
    'bỏ qua',
    'bo qua',
    'none',
    'no_relevant_content',
    'no relevant content',
    'không có nội dung công việc',
    'khong co noi dung cong viec',
  ]),

  streamingBracketSkipPrefixes: [
    '[SKIP]',
    '[BỎ QUA]',
    '[BO QUA]',
    '[NO_RELEVANT_CONTENT]',
  ],

  normalizeSkipCandidate(raw: string): string {
    let text = raw.trim();
    const stripped = stripBulletPrefix(text);
    if (stripped !== null) {
      text = stripped;
    }
    text = text.replace(/^[\[\]()'".,!?;:\s]+|[\[\]()'".,!?;:\s]+$/g, '');
    return text.replace(/\s+/g, ' ').trim().toLowerCase();
  },

  isSkippedInterval(raw: string): boolean {
    const trimmed = raw.trim();
    if (!trimmed) return false;
    if (this.skipTokens.has(this.normalizeSkipCandidate(trimmed))) return true;

    const lines = trimmed
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => Boolean(l) && !this.leadingHeaders.has(l.toLowerCase()));

    if (lines.length === 0) return false;
    return lines.every((line) => this.skipTokens.has(this.normalizeSkipCandidate(line)));
  },

  isStreamingSkipPrefix(raw: string): boolean {
    const trimmed = raw.trim();
    if (!trimmed) return false;
    if (this.isSkippedInterval(trimmed)) return true;

    const upper = trimmed.toUpperCase();
    if (upper.startsWith('[')) {
      return this.streamingBracketSkipPrefixes.some((token) => token.startsWith(upper));
    }
    return false;
  },

  parseBullets(raw: string): string[] {
    const trimmed = raw.trim();
    if (!trimmed || this.isSkippedInterval(trimmed)) return [];

    const lines = trimmed
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);

    const explicit: string[] = [];
    const nonBullets: string[] = [];

    for (const line of lines) {
      if (
        this.leadingHeaders.has(line.toLowerCase()) ||
        this.skipTokens.has(this.normalizeSkipCandidate(line))
      ) {
        continue;
      }
      const stripped = stripBulletPrefix(line);
      if (stripped !== null) {
        if (stripped && !this.skipTokens.has(this.normalizeSkipCandidate(stripped))) {
          explicit.push(stripped);
        }
      } else {
        nonBullets.push(line);
      }
    }

    if (explicit.length > 0) return explicit;
    const joined = nonBullets.join(' ').trim();
    if (!joined) return [];
    const sentences = joined
      .split(/(?<=[.!?。])\s+/)
      .map((s) => s.trim())
      .filter(Boolean);
    const candidates = sentences.length > 0 ? sentences : [joined];
    return candidates.filter((s) => !this.skipTokens.has(this.normalizeSkipCandidate(s)));
  },
};

function stripBulletPrefix(line: string): string | null {
  for (const prefix of ['- ', '• ', '* ', '– ', '— ']) {
    if (line.startsWith(prefix)) {
      return line.slice(prefix.length).trim();
    }
  }
  const m = line.match(/^\d+[.)]\s+(.*)$/);
  return m ? m[1].trim() : null;
}

export const MeetingExportFormatter = {
  markdown(params: {
    en: TranscriptEntry[];
    vi: TranscriptEntry[];
    summaryNotes: SummaryNote[];
    startedAtMs?: number;
    targetLanguageCode?: string;
    translationDomainID?: string;
    stageSummaries?: StageSummary[];
    questionMessages?: QuestionChatMessage[];
  }): string {
    const targetCode = params.targetLanguageCode ?? 'vi';
    const targetName = targetDisplayName(targetCode, true);
    const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
    const stages = params.stageSummaries ?? [];
    const questions = params.questionMessages ?? [];

    const lines: string[] = [];
    lines.push('# Meeting Live Transcript & Key Points');
    if (params.startedAtMs) {
      lines.push(`- **Bắt đầu:** ${formatDateTimeFull(params.startedAtMs)}`);
    }
    lines.push(`- **Ngôn ngữ dịch:** ${targetName} (\`${targetCode}\`)`);
    lines.push(`- **Chuyên ngành dịch:** ${domain.displayName}`);
    lines.push(`- **Xuất lúc:** ${formatDateTimeFull(Date.now())}`);
    lines.push('');

    if (stages.length > 0) {
      lines.push(`## Tổng kết theo chặng (${targetName})`);
      for (const st of stages) {
        lines.push(`### Chặng ${st.stageIndex} [${formatTimeRange(st.elapsedStart, st.elapsedEnd)}]`);
        const bullets = st.bullets.length > 0 ? st.bullets : SummaryBulletParser.parseBullets(st.rawText);
        if (bullets.length === 0) {
          lines.push('- _Chưa có nội dung._');
        } else {
          for (const b of bullets) lines.push(`- ${b}`);
        }
        lines.push('');
      }
    }

    lines.push(`## Ghi chú ý chính theo từng khoảng thời gian (${targetName})`);
    if (params.summaryNotes.length === 0) {
      lines.push('_Chưa có ghi chú._');
    } else {
      for (const note of params.summaryNotes) {
        lines.push(`### [${formatTimeRange(note.elapsedStart, note.elapsedEnd)}]`);
        const bullets = note.bullets.length > 0 ? note.bullets : SummaryBulletParser.parseBullets(note.rawText);
        if (bullets.length === 0) {
          lines.push('- _Đang tổng hợp..._');
        } else {
          for (const b of bullets) lines.push(`- ${b}`);
        }
        lines.push('');
      }
    }
    lines.push('');

    lines.push(`## Dịch Live (${targetName})`);
    if (params.vi.length === 0) {
      lines.push('_Chưa có nội dung._');
    } else {
      for (const entry of params.vi) {
        lines.push(`- **[${formatClockHMS(entry.timestampMs)}]** ${entry.text}`);
      }
    }
    lines.push('');

    lines.push('## Transcript Gốc (Original)');
    if (params.en.length === 0) {
      lines.push('_No transcript recorded._');
    } else {
      for (const entry of params.en) {
        lines.push(`- **[${formatClockHMS(entry.timestampMs)}]** ${entry.text}`);
      }
    }
    lines.push('');

    if (questions.length > 0) {
      lines.push('## Gợi ý câu hỏi đã tạo');
      for (const msg of questions) {
        const roleLabel = msg.role === 'user' ? 'Ý muốn hỏi' : 'Câu hỏi gợi ý';
        lines.push(`- **[${formatClockHMS(msg.timestampMs)}] ${roleLabel}:** ${msg.text}`);
      }
      lines.push('');
    }

    return lines.join('\n');
  },
};

function escapeTableCell(text: string): string {
  return text.replace(/\|/g, '\\|').replace(/\r?\n/g, ' ');
}

export const MeetingMinutesFormatter = {
  buildMetadataSection(metadata: MeetingMinutesMetadata): string {
    const isVI = metadata.targetLanguageCode.trim().toLowerCase().startsWith('vi');
    const domain = resolveTranslationDomain(metadata.translationDomainID);
    const targetName = targetDisplayName(metadata.targetLanguageCode, isVI);
    const cleanTitle = metadata.title.trim();
    const cleanAttendees = metadata.attendeesHint.trim();
    const startMs = metadata.startedAtMs ?? metadata.endedAtMs - Math.max(0, metadata.durationSeconds) * 1000;

    const startD = new Date(startMs);
    const endD = new Date(metadata.endedAtMs);
    const dateStr = `${startD.getFullYear()}-${String(startD.getMonth() + 1).padStart(2, '0')}-${String(startD.getDate()).padStart(2, '0')}`;
    const timeWindow = `${String(startD.getHours()).padStart(2, '0')}:${String(startD.getMinutes()).padStart(2, '0')} – ${String(endD.getHours()).padStart(2, '0')}:${String(endD.getMinutes()).padStart(2, '0')}`;
    const durationStr = formatElapsedSeconds(metadata.durationSeconds);
    const cleanSource = metadata.sourceName.trim() || (isVI ? 'Họp trực tuyến' : 'Online Meeting');

    const lines: string[] = [];
    if (isVI) {
      lines.push('# BIÊN BẢN CUỘC HỌP');
      if (cleanTitle) lines.push(`**Chủ đề:** ${cleanTitle}`);
      lines.push('');
      lines.push('## I. Thông tin chung');
      lines.push('| Mục | Chi tiết |');
      lines.push('| :--- | :--- |');
      lines.push(`| **Ngày họp** | ${dateStr} |`);
      lines.push(`| **Thời gian** | ${timeWindow} (\`${durationStr}\`) |`);
      lines.push(`| **Hình thức / Nguồn** | Trực tuyến (${escapeTableCell(cleanSource)}) |`);
      lines.push(`| **Ngôn ngữ biên bản** | ${targetName} |`);
      if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
        lines.push(`| **Chuyên ngành** | ${escapeTableCell(domain.displayName)} |`);
      }
      lines.push(`| **Thành phần tham dự** | ${cleanAttendees ? escapeTableCell(cleanAttendees) : '_Cần bổ sung_'} |`);
    } else {
      lines.push('# MINUTES OF MEETING');
      if (cleanTitle) lines.push(`**Subject:** ${cleanTitle}`);
      lines.push('');
      lines.push('## I. Meeting Metadata');
      lines.push('| Field | Details |');
      lines.push('| :--- | :--- |');
      lines.push(`| **Date** | ${dateStr} |`);
      lines.push(`| **Time** | ${timeWindow} (\`${durationStr}\`) |`);
      lines.push(`| **Source / Platform** | Online (${escapeTableCell(cleanSource)}) |`);
      lines.push(`| **Language** | ${targetName} |`);
      if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
        lines.push(`| **Domain** | ${escapeTableCell(domain.englishName)} |`);
      }
      lines.push(`| **Attendees** | ${cleanAttendees ? escapeTableCell(cleanAttendees) : '_TBD_'} |`);
    }
    return lines.join('\n');
  },

  cleanAIBody(raw: string): string {
    let text = raw.trim();
    if (!text) return '';

    if (text.startsWith('```')) {
      const lines = text.split(/\r?\n/);
      if (lines[0]?.trim().startsWith('```')) lines.shift();
      if (lines[lines.length - 1]?.trim() === '```') lines.pop();
      text = lines.join('\n').trim();
    }

    const sec2Match = text.match(/^##\s*(II\.|2\.)/m);
    if (sec2Match && sec2Match.index !== undefined) {
      const prefix = text.slice(0, sec2Match.index).trim();
      if (
        prefix.startsWith('#') ||
        prefix.includes('| :---') ||
        prefix.toLowerCase().includes('thông tin chung') ||
        prefix.toLowerCase().includes('meeting metadata')
      ) {
        text = text.slice(sec2Match.index).trim();
      }
    }
    return text;
  },

  assemble(metadata: MeetingMinutesMetadata, aiBody: string): string {
    const header = this.buildMetadataSection(metadata);
    const cleaned = this.cleanAIBody(aiBody);
    return cleaned ? `${header}\n\n${cleaned}\n` : header;
  },
};

export const MeetingHistoryParser = {
  parseTimestampSeconds(label: string): number | null {
    const parts = label
      .trim()
      .split(':')
      .map((p) => Number.parseInt(p.trim(), 10));
    if (parts.some((n) => Number.isNaN(n))) return null;
    if (parts.length === 2) return parts[0] * 60 + parts[1];
    if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
    return null;
  },

  parseDateTimeHeader(raw: string): number | null {
    const m = raw.trim().match(/^(\d{4})-(\d{2})-(\d{2})\s+(\d{2}):(\d{2}):(\d{2})$/);
    if (!m) return null;
    return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6])).getTime();
  },

  parseFileNameDate(fileName: string): number | null {
    const m = fileName.match(/^meeting-(\d{4})-(\d{2})-(\d{2})_(\d{2})-(\d{2})-(\d{2})\.md$/i);
    if (!m) return null;
    return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6])).getTime();
  },

  parseMarkdown(markdown: string, filePath: string, fallbackModifiedAtMs = Date.now()): ParsedSavedMeeting {
    const fileName = filePath.split(/[/\\]/).pop() ?? filePath;
    const lines = markdown.split(/\r?\n/);

    let startedAtMs: number | null = this.parseFileNameDate(fileName);
    let exportedAtMs: number | null = null;
    let targetLanguageCode = 'vi';
    let translationDomainID = DEFAULT_TRANSLATION_DOMAIN_ID;

    type Section = 'none' | 'stages' | 'notes' | 'translated' | 'original' | 'questions';
    let section: Section = 'none';

    const stageEntries: string[] = [];
    const noteEntries: string[] = [];
    const originalLines: string[] = [];
    const translatedLines: string[] = [];
    const questionTopics: string[] = [];
    const externalLines: string[] = [];

    let currentHeader: string | null = null;
    let currentBullets: string[] = [];
    let maxRangeEndSeconds = 0;

    const isPlaceholder = (t: string): boolean => {
      const l = t.trim().toLowerCase();
      return (
        l === '_chưa có ghi chú._' ||
        l === '_chưa có nội dung._' ||
        l === '_đang tổng hợp..._' ||
        l === '_no transcript recorded._'
      );
    };

    const cleanTranscript = (line: string): string => {
      let s = line.trim();
      const b = stripBulletPrefix(s);
      if (b !== null) s = b;
      s = s.replace(/^\*\*\[[^\]]+\]\*\*\s*/, '').replace(/^\[[^\]]+\]\s*/, '');
      return s.trim();
    };

    const flushGroup = () => {
      if (currentHeader) {
        const valid = currentBullets.map((b) => b.trim()).filter((b) => b && !isPlaceholder(b));
        if (valid.length > 0) {
          const joined = `[${currentHeader}] ${valid.join('; ')}`;
          if (section === 'stages') stageEntries.push(joined);
          else if (section === 'notes') noteEntries.push(joined);
        }
      }
      currentHeader = null;
      currentBullets = [];
    };

    for (const rawLine of lines) {
      const trimmed = rawLine.trim();
      if (trimmed.startsWith('## ')) {
        flushGroup();
        const heading = trimmed.slice(3).toLowerCase();
        if (heading.includes('tổng kết theo chặng')) section = 'stages';
        else if (heading.includes('ghi chú ý chính')) section = 'notes';
        else if (heading.includes('dịch live')) section = 'translated';
        else if (heading.includes('transcript gốc')) section = 'original';
        else if (heading.includes('gợi ý câu hỏi')) section = 'questions';
        else section = 'none';
        continue;
      }

      if (trimmed.startsWith('# ')) continue;

      if (section === 'none') {
        if (trimmed.startsWith('- **Bắt đầu:**')) {
          const parsed = this.parseDateTimeHeader(trimmed.slice('- **Bắt đầu:**'.length));
          if (parsed !== null) startedAtMs = parsed;
          continue;
        }
        if (trimmed.startsWith('- **Xuất lúc:**')) {
          const parsed = this.parseDateTimeHeader(trimmed.slice('- **Xuất lúc:**'.length));
          if (parsed !== null) exportedAtMs = parsed;
          continue;
        }
        if (trimmed.startsWith('- **Ngôn ngữ dịch:**')) {
          const m = trimmed.match(/`([^`]+)`/);
          if (m) targetLanguageCode = m[1].trim();
          continue;
        }
        if (trimmed.startsWith('- **Chuyên ngành dịch:**')) {
          translationDomainID = resolveDomainIDByName(trimmed.slice('- **Chuyên ngành dịch:**'.length));
          continue;
        }
        if (trimmed && !isPlaceholder(trimmed)) {
          externalLines.push(cleanTranscript(trimmed));
        }
        continue;
      }

      if ((section === 'stages' || section === 'notes') && trimmed.startsWith('### ')) {
        flushGroup();
        const heading = trimmed.slice(4).trim();
        const bracketMatch = heading.match(/^(.*?)\[([^\]]+)\]/);
        if (section === 'stages' && bracketMatch) {
          const prefix = bracketMatch[1].trim();
          const rangePart = bracketMatch[2].trim();
          currentHeader = prefix ? `${prefix} · ${rangePart}` : rangePart;
        } else if (heading.startsWith('[') && heading.endsWith(']')) {
          currentHeader = heading.slice(1, -1).trim();
        } else {
          currentHeader = heading;
        }

        if (bracketMatch) {
          const rangeNorm = bracketMatch[2].replace(/[–—]/g, '-');
          const parts = rangeNorm.split('-').map((p) => p.trim());
          const lastSec = parts.length > 0 ? this.parseTimestampSeconds(parts[parts.length - 1]) : null;
          if (lastSec !== null) maxRangeEndSeconds = Math.max(maxRangeEndSeconds, lastSec);
        }
        continue;
      }

      if (!trimmed) continue;

      if (section === 'stages' || section === 'notes') {
        const b = stripBulletPrefix(trimmed);
        if (b !== null && !isPlaceholder(b)) currentBullets.push(b);
      } else if (section === 'original') {
        if (!isPlaceholder(trimmed)) {
          const cleaned = cleanTranscript(trimmed);
          if (cleaned) originalLines.push(cleaned);
        }
      } else if (section === 'translated') {
        if (!isPlaceholder(trimmed)) {
          const cleaned = cleanTranscript(trimmed);
          if (cleaned) translatedLines.push(cleaned);
        }
      } else if (section === 'questions') {
        const qm = trimmed.match(/Ý muốn hỏi:\*\*\s*(.+)$/);
        if (qm && qm[1].trim()) {
          questionTopics.push(qm[1].trim());
        }
      }
    }

    flushGroup();

    const resolvedStart = startedAtMs ?? exportedAtMs ?? fallbackModifiedAtMs;
    let resolvedEnd: number;
    if (exportedAtMs !== null && exportedAtMs >= resolvedStart) {
      resolvedEnd = exportedAtMs;
    } else if (maxRangeEndSeconds > 0) {
      resolvedEnd = resolvedStart + maxRangeEndSeconds * 1000;
    } else {
      resolvedEnd = Math.max(resolvedStart, fallbackModifiedAtMs);
    }

    const durationSeconds =
      maxRangeEndSeconds > 0 ? maxRangeEndSeconds : Math.max(0, Math.floor((resolvedEnd - resolvedStart) / 1000));

    let fallbackTranscriptLines: string[] = [];
    if (originalLines.length > 0) fallbackTranscriptLines = originalLines;
    else if (translatedLines.length > 0) fallbackTranscriptLines = translatedLines;
    else if (stageEntries.length === 0 && noteEntries.length === 0) fallbackTranscriptLines = externalLines.filter(Boolean);

    return {
      filePath,
      startedAtMs: resolvedStart,
      endedAtMs: resolvedEnd,
      durationSeconds,
      targetLanguageCode,
      translationDomainID,
      stageSummariesText: stageEntries,
      summaryNotesText: noteEntries,
      fallbackTranscriptLines,
      questionTopics,
      hasUsableContent:
        stageEntries.length > 0 || noteEntries.length > 0 || fallbackTranscriptLines.length > 0,
    };
  },

  inspectSession(params: {
    filePath: string;
    fileName: string;
    content: string;
    fileSizeBytes: number;
    modifiedAtMs: number;
    existingMinutesPath?: string;
  }): SavedMeetingSession {
    const parsed = this.parseMarkdown(params.content, params.filePath, params.modifiedAtMs);
    const domain = resolveTranslationDomain(parsed.translationDomainID);
    const rawPreview = (
      parsed.summaryNotesText[0] ??
      parsed.stageSummariesText[0] ??
      parsed.fallbackTranscriptLines[0] ??
      ''
    )
      .replace(/^\[[^\]]+\]\s*/, '')
      .trim();

    const previewText =
      !rawPreview
        ? '(Không có nội dung xem trước)'
        : rawPreview.length > 90
        ? rawPreview.slice(0, 87) + '...'
        : rawPreview;

    return {
      id: params.filePath,
      filePath: params.filePath,
      fileName: params.fileName,
      startedAtMs: parsed.startedAtMs,
      modifiedAtMs: params.modifiedAtMs,
      fileSizeBytes: params.fileSizeBytes,
      targetLanguageCode: parsed.targetLanguageCode,
      domainDisplayName: domainLocalizedDisplayName(domain, 'vi'),
      previewText,
      summaryCount: parsed.stageSummariesText.length + parsed.summaryNotesText.length,
      transcriptCount: parsed.fallbackTranscriptLines.length,
      existingMinutesPath: params.existingMinutesPath,
      formattedDateLabel: formatDateShort(parsed.startedAtMs),
      formattedSizeLabel: formatByteSize(params.fileSizeBytes),
    };
  },
};
