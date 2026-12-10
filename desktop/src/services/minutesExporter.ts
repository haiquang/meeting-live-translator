import pdfMake from 'pdfmake/build/pdfmake';
import pdfFonts from 'pdfmake/build/vfs_fonts';
import type { Content, ContentText, TDocumentDefinitions, TableCell } from 'pdfmake/interfaces';

type InlineStyle = 'plain' | 'bold' | 'italic' | 'boldItalic' | 'code';

interface InlineRun {
  text: string;
  style: InlineStyle;
}

type DocumentBlock =
  | { kind: 'heading'; level: number; runs: InlineRun[] }
  | { kind: 'paragraph'; runs: InlineRun[] }
  | { kind: 'bullet'; level: number; runs: InlineRun[] }
  | { kind: 'quote'; runs: InlineRun[] }
  | { kind: 'table'; headers: string[]; rows: string[][]; columnRatios: number[] };

function isVietnameseDocument(markdown: string, title: string): boolean {
  return (
    title.toLowerCase().includes('biên bản') ||
    markdown.includes('# BIÊN BẢN CUỘC HỌP') ||
    markdown.includes('## I. Thông tin chung')
  );
}

function escapeXML(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function sanitizeXMLText(text: string): string {
  let out = '';
  for (const ch of text) {
    const code = ch.codePointAt(0) ?? 0;
    if (code === 0x09 || code === 0x0a || code === 0x0d || code >= 0x20) {
      out += ch;
    }
  }
  return out;
}

function computeColumnRatios(colCount: number): number[] {
  switch (colCount) {
    case 1:
      return [1.0];
    case 2:
      return [0.28, 0.72];
    case 3:
      return [0.28, 0.36, 0.36];
    case 4:
      return [0.08, 0.42, 0.24, 0.26];
    case 5:
      return [0.07, 0.35, 0.18, 0.14, 0.26];
    default:
      return Array.from({ length: colCount }, () => 1.0 / colCount);
  }
}

function isOpeningUnderscore(text: string, idx: number): boolean {
  if (idx === 0) return true;
  const prev = text[idx - 1];
  return /\s/.test(prev) || '(["\''.includes(prev);
}

function findClosingUnderscore(text: string, from: number): number {
  for (let i = from; i < text.length; i += 1) {
    if (text[i] === '_') {
      if (i + 1 === text.length) return i;
      const next = text[i + 1];
      if (/\s/.test(next) || '.,;:!?)]"\''.includes(next)) return i;
    }
  }
  return -1;
}

function parseInlineRuns(rawText: string): InlineRun[] {
  const cleaned = rawText.replace(/\\\|/g, '|');
  const runs: InlineRun[] = [];
  let buf = '';
  let i = 0;

  const flush = () => {
    if (buf) {
      runs.push({ text: buf, style: 'plain' });
      buf = '';
    }
  };

  while (i < cleaned.length) {
    if (cleaned[i] === '`') {
      const end = cleaned.indexOf('`', i + 1);
      if (end !== -1) {
        flush();
        const inner = cleaned.slice(i + 1, end);
        if (inner) runs.push({ text: inner, style: 'code' });
        i = end + 1;
        continue;
      }
    }

    if (cleaned.startsWith('***', i)) {
      const end = cleaned.indexOf('***', i + 3);
      if (end !== -1) {
        flush();
        const inner = cleaned.slice(i + 3, end);
        if (inner) runs.push({ text: inner, style: 'boldItalic' });
        i = end + 3;
        continue;
      }
    }

    if (cleaned.startsWith('**', i)) {
      const end = cleaned.indexOf('**', i + 2);
      if (end !== -1) {
        flush();
        const inner = cleaned.slice(i + 2, end);
        if (inner) runs.push({ text: inner, style: 'bold' });
        i = end + 2;
        continue;
      }
    }

    if (cleaned[i] === '_' && isOpeningUnderscore(cleaned, i)) {
      const end = findClosingUnderscore(cleaned, i + 1);
      if (end !== -1) {
        flush();
        const inner = cleaned.slice(i + 1, end);
        if (inner) runs.push({ text: inner, style: 'italic' });
        i = end + 1;
        continue;
      }
    }

    if (cleaned[i] === '*' && i + 1 < cleaned.length && cleaned[i + 1] !== ' ') {
      const end = cleaned.indexOf('*', i + 1);
      if (end !== -1) {
        flush();
        const inner = cleaned.slice(i + 1, end);
        if (inner) runs.push({ text: inner, style: 'italic' });
        i = end + 1;
        continue;
      }
    }

    buf += cleaned[i];
    i += 1;
  }

  flush();
  return runs;
}

function parseBulletLine(rawLine: string): { level: number; content: string } | null {
  let leading = 0;
  for (const ch of rawLine) {
    if (ch === ' ') leading += 1;
    else if (ch === '\t') leading += 4;
    else break;
  }
  const trimmed = rawLine.trim();
  const level = leading >= 2 ? 1 : 0;

  for (const prefix of ['- ', '• ', '* ']) {
    if (trimmed.startsWith(prefix)) {
      return { level, content: trimmed.slice(prefix.length).trim() };
    }
  }
  if (level === 1) {
    const m = trimmed.match(/^\d+[.)]\s+(.*)$/);
    if (m) return { level: 1, content: m[1].trim() };
  }
  return null;
}

function parseTable(rawLines: string[]): DocumentBlock | null {
  const parsedRows = rawLines.map((line) => {
    const cells = line.split('|').map((c) => c.trim());
    if (cells.length > 0 && cells[0] === '') cells.shift();
    if (cells.length > 0 && cells[cells.length - 1] === '') cells.pop();
    return cells;
  });
  if (parsedRows.length === 0) return null;

  const headers = parsedRows[0];
  const bodyRows: string[][] = [];
  for (let i = 1; i < parsedRows.length; i += 1) {
    const row = parsedRows[i];
    const isSep = row.every((c) => c.replace(/[-:]/g, '').trim() === '');
    if (!isSep) bodyRows.push(row);
  }
  const colCount = Math.max(1, headers.length, ...bodyRows.map((r) => r.length));
  return {
    kind: 'table',
    headers,
    rows: bodyRows,
    columnRatios: computeColumnRatios(colCount),
  };
}

function parseBlocks(markdown: string): DocumentBlock[] {
  const lines = markdown.split(/\r?\n/);
  const blocks: DocumentBlock[] = [];
  let idx = 0;

  while (idx < lines.length) {
    const raw = lines[idx];
    const trimmed = raw.trim();
    if (!trimmed) {
      idx += 1;
      continue;
    }

    if (trimmed.startsWith('### ')) {
      blocks.push({ kind: 'heading', level: 3, runs: parseInlineRuns(trimmed.slice(4)) });
      idx += 1;
    } else if (trimmed.startsWith('## ')) {
      blocks.push({ kind: 'heading', level: 2, runs: parseInlineRuns(trimmed.slice(3)) });
      idx += 1;
    } else if (trimmed.startsWith('# ')) {
      blocks.push({ kind: 'heading', level: 1, runs: parseInlineRuns(trimmed.slice(2)) });
      idx += 1;
    } else if (trimmed.startsWith('> ')) {
      blocks.push({ kind: 'quote', runs: parseInlineRuns(trimmed.slice(2)) });
      idx += 1;
    } else {
      const bullet = parseBulletLine(raw);
      if (bullet) {
        blocks.push({ kind: 'bullet', level: bullet.level, runs: parseInlineRuns(bullet.content) });
        idx += 1;
      } else if (trimmed.startsWith('|')) {
        const tableLines: string[] = [];
        while (idx < lines.length && lines[idx].trim().startsWith('|')) {
          tableLines.push(lines[idx].trim());
          idx += 1;
        }
        const table = parseTable(tableLines);
        if (table) blocks.push(table);
      } else {
        blocks.push({ kind: 'paragraph', runs: parseInlineRuns(trimmed) });
        idx += 1;
      }
    }
  }
  return blocks;
}

// MARK: - Pure TypeScript PKZIP Writer + ISO A4 OpenXML Word (.docx)

const CRC32_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let i = 0; i < 256; i += 1) {
    let c = i;
    for (let k = 0; k < 8; k += 1) {
      c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[i] = c >>> 0;
  }
  return table;
})();

function crc32(data: Uint8Array): number {
  let crc = 0xffffffff;
  for (let i = 0; i < data.length; i += 1) {
    crc = CRC32_TABLE[(crc ^ data[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function buildZipArchive(entries: Array<[string, string]>): Uint8Array {
  const encoder = new TextEncoder();
  const chunks: Uint8Array[] = [];
  const cdChunks: Uint8Array[] = [];
  let offset = 0;
  const utf8Flag = 0x0800;
  const dosDate = 0x5421;

  for (const [path, text] of entries) {
    const nameBytes = encoder.encode(path);
    const payload = encoder.encode(text);
    const sum = crc32(payload);

    const local = new Uint8Array(30 + nameBytes.length);
    const lv = new DataView(local.buffer);
    lv.setUint32(0, 0x04034b50, true);
    lv.setUint16(4, 20, true);
    lv.setUint16(6, utf8Flag, true);
    lv.setUint16(8, 0, true);
    lv.setUint16(10, 0, true);
    lv.setUint16(12, dosDate, true);
    lv.setUint32(14, sum, true);
    lv.setUint32(18, payload.length, true);
    lv.setUint32(22, payload.length, true);
    lv.setUint16(26, nameBytes.length, true);
    lv.setUint16(28, 0, true);
    local.set(nameBytes, 30);

    chunks.push(local, payload);

    const cd = new Uint8Array(46 + nameBytes.length);
    const cv = new DataView(cd.buffer);
    cv.setUint32(0, 0x02014b50, true);
    cv.setUint16(4, 20, true);
    cv.setUint16(6, 20, true);
    cv.setUint16(8, utf8Flag, true);
    cv.setUint16(10, 0, true);
    cv.setUint16(12, 0, true);
    cv.setUint16(14, dosDate, true);
    cv.setUint32(16, sum, true);
    cv.setUint32(20, payload.length, true);
    cv.setUint32(24, payload.length, true);
    cv.setUint16(28, nameBytes.length, true);
    cv.setUint16(30, 0, true);
    cv.setUint16(32, 0, true);
    cv.setUint16(34, 0, true);
    cv.setUint16(36, 0, true);
    cv.setUint32(38, 0, true);
    cv.setUint32(42, offset, true);
    cd.set(nameBytes, 46);
    cdChunks.push(cd);

    offset += local.length + payload.length;
  }

  const cdOffset = offset;
  let cdSize = 0;
  for (const c of cdChunks) cdSize += c.length;

  const eocd = new Uint8Array(22);
  const ev = new DataView(eocd.buffer);
  ev.setUint32(0, 0x06054b50, true);
  ev.setUint16(4, 0, true);
  ev.setUint16(6, 0, true);
  ev.setUint16(8, entries.length, true);
  ev.setUint16(10, entries.length, true);
  ev.setUint32(12, cdSize, true);
  ev.setUint32(16, cdOffset, true);
  ev.setUint16(20, 0, true);

  const totalLen = cdOffset + cdSize + eocd.length;
  const out = new Uint8Array(totalLen);
  let pos = 0;
  for (const c of chunks) {
    out.set(c, pos);
    pos += c.length;
  }
  for (const c of cdChunks) {
    out.set(c, pos);
    pos += c.length;
  }
  out.set(eocd, pos);
  return out;
}

function docxRunsXML(runs: InlineRun[], baseSizeHalfPts: number, baseBold: boolean, colorHex: string): string {
  if (runs.length === 0) return '<w:r><w:t></w:t></w:r>';
  return runs
    .map((run) => {
      const safeText = escapeXML(sanitizeXMLText(run.text));
      const isBold = baseBold || run.style === 'bold' || run.style === 'boldItalic';
      const isItalic = run.style === 'italic' || run.style === 'boldItalic';
      const isCode = run.style === 'code';
      const size = isCode ? Math.max(16, baseSizeHalfPts - 2) : baseSizeHalfPts;

      let rPr = '<w:rPr>';
      if (isCode) {
        rPr += '<w:rFonts w:ascii="Consolas" w:hAnsi="Consolas" w:cs="Courier New"/>';
        rPr += '<w:shd w:val="clear" w:color="auto" w:fill="F1F5F9"/>';
      }
      if (isBold) rPr += '<w:b/>';
      if (isItalic) rPr += '<w:i/>';
      rPr += `<w:color w:val="${colorHex}"/><w:sz w:val="${size}"/><w:szCs w:val="${size}"/></w:rPr>`;
      return `<w:r>${rPr}<w:t xml:space="preserve">${safeText}</w:t></w:r>`;
    })
    .join('');
}

export function exportDOCX(markdown: string, documentTitle = 'Biên bản cuộc họp'): Uint8Array {
  const blocks = parseBlocks(markdown);
  const isVI = isVietnameseDocument(markdown, documentTitle);
  const cleanTitle = documentTitle.trim() || (isVI ? 'Biên bản cuộc họp' : 'Meeting Minutes');
  const printableTwips = 9746;

  const bodyParts: string[] = [];
  for (const block of blocks) {
    if (block.kind === 'heading') {
      const size = block.level === 1 ? 31 : block.level === 2 ? 23 : 20;
      const color = block.level === 1 ? '0F172A' : block.level === 2 ? '0F766E' : '1E293B';
      const spaceBefore = block.level === 1 ? 0 : block.level === 2 ? 220 : 150;
      const spaceAfter = block.level === 1 ? 140 : block.level === 2 ? 80 : 60;
      const bottomBorder =
        block.level === 1
          ? '<w:pBdr><w:bottom w:val="single" w:sz="12" w:space="6" w:color="0F766E"/></w:pBdr>'
          : '';
      const pPr = `<w:pPr><w:keepNext/>${bottomBorder}<w:spacing w:before="${spaceBefore}" w:after="${spaceAfter}" w:line="264" w:lineRule="auto"/></w:pPr>`;
      bodyParts.push(`<w:p>${pPr}${docxRunsXML(block.runs, size, true, color)}</w:p>`);
    } else if (block.kind === 'paragraph') {
      const pPr = '<w:pPr><w:spacing w:before="20" w:after="100" w:line="276" w:lineRule="auto"/></w:pPr>';
      bodyParts.push(`<w:p>${pPr}${docxRunsXML(block.runs, 20, false, '1F2937')}</w:p>`);
    } else if (block.kind === 'bullet') {
      const left = block.level === 0 ? 360 : 680;
      const bulletChar = block.level === 0 ? '• ' : '◦ ';
      const bulletColor = block.level === 0 ? '0F766E' : '64748B';
      const pPr = `<w:pPr><w:ind w:left="${left}" w:hanging="200"/><w:spacing w:before="0" w:after="60" w:line="268" w:lineRule="auto"/></w:pPr>`;
      const bulletRun = `<w:r><w:rPr><w:b/><w:color w:val="${bulletColor}"/><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr><w:t xml:space="preserve">${bulletChar}</w:t></w:r>`;
      bodyParts.push(`<w:p>${pPr}${bulletRun}${docxRunsXML(block.runs, 20, false, '1F2937')}</w:p>`);
    } else if (block.kind === 'quote') {
      const pPr = `<w:pPr><w:pBdr><w:left w:val="single" w:sz="24" w:space="10" w:color="0F766E"/></w:pBdr><w:shd w:val="clear" w:color="auto" w:fill="F0FDF9"/><w:ind w:left="140" w:right="120"/><w:spacing w:before="80" w:after="110" w:line="272" w:lineRule="auto"/></w:pPr>`;
      bodyParts.push(`<w:p>${pPr}${docxRunsXML(block.runs, 20, false, '0F172A')}</w:p>`);
    } else if (block.kind === 'table') {
      const colCount = Math.max(1, block.columnRatios.length);
      const colTwips = block.columnRatios.map((r) => Math.max(420, Math.round(printableTwips * r)));
      const diff = printableTwips - colTwips.reduce((a, b) => a + b, 0);
      colTwips[colTwips.length - 1] += diff;

      const gridXML = colTwips.map((w) => `<w:gridCol w:w="${w}"/>`).join('');
      const tblPr = `<w:tblPr><w:tblW w:w="${printableTwips}" w:type="dxa"/><w:tblLayout w:type="fixed"/><w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/><w:left w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/><w:bottom w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/><w:right w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/><w:insideH w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="CBD5E1"/></w:tblBorders><w:tblCellMar><w:top w:w="80" w:type="dxa"/><w:left w:w="110" w:type="dxa"/><w:bottom w:w="80" w:type="dxa"/><w:right w:w="110" w:type="dxa"/></w:tblCellMar></w:tblPr>`;

      const makeRow = (cells: string[], isHeader: boolean, fillHex?: string): string => {
        const trPr = isHeader
          ? '<w:trPr><w:tblHeader/><w:cantSplit/></w:trPr>'
          : '<w:trPr><w:cantSplit/></w:trPr>';
        const tds: string[] = [];
        for (let c = 0; c < colCount; c += 1) {
          const runs = parseInlineRuns(cells[c] ?? '');
          const shd = fillHex ? `<w:shd w:val="clear" w:color="auto" w:fill="${fillHex}"/>` : '';
          const tcPr = `<w:tcPr><w:tcW w:w="${colTwips[c]}" w:type="dxa"/>${shd}<w:vAlign w:val="top"/></w:tcPr>`;
          const pPr = '<w:pPr><w:spacing w:before="0" w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>';
          tds.push(`<w:tc>${tcPr}<w:p>${pPr}${docxRunsXML(runs, 18, isHeader, isHeader ? '0F172A' : '1F2937')}</w:p></w:tc>`);
        }
        return `<w:tr>${trPr}${tds.join('')}</w:tr>`;
      };

      const rowsXML = [makeRow(block.headers, true, 'EEF4F5')];
      block.rows.forEach((row, rIdx) => {
        rowsXML.push(makeRow(row, false, rIdx % 2 === 1 ? 'F8FAFC' : undefined));
      });
      bodyParts.push(`<w:tbl>${tblPr}<w:tblGrid>${gridXML}</w:tblGrid>${rowsXML.join('')}</w:tbl>`);
      bodyParts.push('<w:p><w:pPr><w:spacing w:before="0" w:after="80"/></w:pPr></w:p>');
    }
  }

  const contentTypesXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
  <Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>
</Types>`;

  const rootRelsXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`;

  const docRelsXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>
</Relationships>`;

  const stylesXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Arial"/><w:color w:val="1F2937"/><w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr></w:rPrDefault>
    <w:pPrDefault><w:pPr><w:spacing w:after="100" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
</w:styles>`;

  const pageLabel = isVI ? 'Trang ' : 'Page ';
  const footerXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:ftr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:p>
    <w:pPr>
      <w:pBdr><w:top w:val="single" w:sz="4" w:space="6" w:color="E2E8F0"/></w:pBdr>
      <w:tabs><w:tab w:val="right" w:pos="9746"/></w:tabs>
      <w:spacing w:before="40" w:after="0"/>
    </w:pPr>
    <w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t xml:space="preserve">${escapeXML(cleanTitle)}</w:t></w:r>
    <w:r><w:tab/></w:r>
    <w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t xml:space="preserve">${pageLabel}</w:t></w:r>
    <w:fldSimple w:instr="PAGE"><w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple>
    <w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t xml:space="preserve"> / </w:t></w:r>
    <w:fldSimple w:instr="NUMPAGES"><w:r><w:rPr><w:color w:val="64748B"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple>
  </w:p>
</w:ftr>`;

  const documentXML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <w:body>
    ${bodyParts.join('\n')}
    <w:sectPr>
      <w:footerReference w:type="default" r:id="rId2"/>
      <w:pgSz w:w="11906" w:h="16838"/>
      <w:pgMar w:top="1080" w:right="1080" w:bottom="1080" w:left="1080" w:header="540" w:footer="540" w:gutter="0"/>
    </w:sectPr>
  </w:body>
</w:document>`;

  return buildZipArchive([
    ['[Content_Types].xml', contentTypesXML],
    ['_rels/.rels', rootRelsXML],
    ['word/_rels/document.xml.rels', docRelsXML],
    ['word/styles.xml', stylesXML],
    ['word/footer1.xml', footerXML],
    ['word/document.xml', documentXML],
  ]);
}

// MARK: - Paginated ISO A4 PDF Generator via pdfmake

function runsToPdfMake(runs: InlineRun[], baseColor: string, fontSize: number, baseBold = false): ContentText {
  if (runs.length === 0) return { text: ' ', fontSize, color: baseColor };
  return {
    text: runs.map((r) => ({
      text: r.text,
      bold: baseBold || r.style === 'bold' || r.style === 'boldItalic',
      italics: r.style === 'italic' || r.style === 'boldItalic',
      background: r.style === 'code' ? '#F1F5F9' : undefined,
      fontSize: r.style === 'code' ? Math.max(7.5, fontSize - 0.8) : fontSize,
      color: baseColor,
    })),
    lineHeight: 1.38,
  };
}

function resolveVfsFonts(): Record<string, string> {
  const raw = pdfFonts as unknown as Record<string, unknown>;
  if (raw && typeof raw === 'object') {
    if (raw.pdfMake && typeof raw.pdfMake === 'object' && (raw.pdfMake as Record<string, unknown>).vfs) {
      return (raw.pdfMake as Record<string, Record<string, string>>).vfs;
    }
    if (raw.vfs && typeof raw.vfs === 'object') {
      return raw.vfs as Record<string, string>;
    }
    if ('Roboto-Regular.ttf' in raw) {
      return raw as Record<string, string>;
    }
  }
  return {};
}

export async function exportPDF(markdown: string, documentTitle = 'Biên bản cuộc họp'): Promise<Uint8Array> {
  const blocks = parseBlocks(markdown);
  const isVI = isVietnameseDocument(markdown, documentTitle);
  const cleanTitle = documentTitle.trim() || (isVI ? 'Biên bản cuộc họp' : 'Meeting Minutes');

  const content: Content[] = [];
  for (let i = 0; i < blocks.length; i += 1) {
    const block = blocks[i];
    if (block.kind === 'heading') {
      const isFirst = i === 0;
      const fontSize = block.level === 1 ? 15.5 : block.level === 2 ? 11.5 : 10.2;
      const color = block.level === 1 ? '#0F172A' : block.level === 2 ? '#0F766E' : '#1E293B';
      const marginTop = isFirst ? 0 : block.level === 2 ? 12 : 8;
      content.push({
        ...runsToPdfMake(block.runs, color, fontSize, true),
        margin: [0, marginTop, 0, block.level === 1 ? 4 : 4],
      });
      if (block.level === 1) {
        content.push({
          canvas: [{ type: 'line', x1: 0, y1: 0, x2: 495, y2: 0, lineWidth: 1.5, lineColor: '#0F766E' }],
          margin: [0, 0, 0, 8],
        });
      }
    } else if (block.kind === 'paragraph') {
      content.push({
        ...runsToPdfMake(block.runs, '#1F2937', 9.6),
        margin: [0, 1, 0, 5],
      });
    } else if (block.kind === 'bullet') {
      const glyph = block.level === 0 ? '•' : '◦';
      const leftMargin = block.level === 0 ? 4 : 16;
      content.push({
        columns: [
          {
            width: 11,
            text: glyph,
            color: block.level === 0 ? '#0F766E' : '#64748B',
            bold: true,
            fontSize: 9.5,
          },
          {
            width: '*',
            ...runsToPdfMake(block.runs, '#1F2937', 9.5),
          },
        ],
        margin: [leftMargin, 1, 0, 3],
      });
    } else if (block.kind === 'quote') {
      content.push({
        table: {
          widths: ['*'],
          body: [
            [
              {
                ...runsToPdfMake(block.runs, '#0F172A', 9.5),
                fillColor: '#F0FDF9',
                margin: [10, 7, 10, 7],
              },
            ],
          ],
        },
        layout: {
          hLineWidth: () => 0,
          vLineWidth: (col: number) => (col === 0 ? 3 : 0),
          vLineColor: () => '#0F766E',
        },
        margin: [0, 4, 0, 6],
      });
    } else if (block.kind === 'table') {
      const colCount = Math.max(1, block.columnRatios.length);
      const widths = block.columnRatios.map((r) => `${(r * 100).toFixed(1)}%`);
      const headerRow: TableCell[] = Array.from({ length: colCount }, (_, c) => ({
        ...runsToPdfMake(parseInlineRuns(block.headers[c] ?? ''), '#0F172A', 8.8, true),
        fillColor: '#EEF4F5',
      }));
      const bodyRows: TableCell[][] = block.rows.map((row, rIdx) =>
        Array.from({ length: colCount }, (_, c) => ({
          ...runsToPdfMake(parseInlineRuns(row[c] ?? ''), '#1F2937', 8.8, false),
          fillColor: rIdx % 2 === 1 ? '#F8FAFC' : '#FFFFFF',
        }))
      );

      content.push({
        table: {
          headerRows: 1,
          dontBreakRows: true,
          widths,
          body: [headerRow, ...bodyRows],
        },
        layout: {
          hLineWidth: () => 0.6,
          vLineWidth: () => 0.6,
          hLineColor: () => '#CBD5E1',
          vLineColor: () => '#CBD5E1',
          paddingLeft: () => 6,
          paddingRight: () => 6,
          paddingTop: () => 4.5,
          paddingBottom: () => 4.5,
        },
        margin: [0, 4, 0, 8],
      });
    }
  }

  const docDefinition: TDocumentDefinitions = {
    pageSize: 'A4',
    pageMargins: [50, 50, 50, 56],
    defaultStyle: {
      font: 'Roboto',
      fontSize: 9.6,
      color: '#1F2937',
    },
    info: {
      title: cleanTitle,
      creator: 'Meeting Live Translator',
    },
    footer: (currentPage: number, pageCount: number) => ({
      stack: [
        {
          canvas: [{ type: 'line', x1: 50, y1: 0, x2: 545, y2: 0, lineWidth: 0.6, lineColor: '#E2E8F0' }],
          margin: [0, 0, 0, 5],
        },
        {
          columns: [
            { text: cleanTitle, fontSize: 8.2, color: '#64748B', margin: [50, 0, 0, 0] },
            {
              text: isVI ? `Trang ${currentPage} / ${pageCount}` : `Page ${currentPage} / ${pageCount}`,
              fontSize: 8.2,
              bold: true,
              color: '#64748B',
              alignment: 'right',
              margin: [0, 0, 50, 0],
            },
          ],
        },
      ],
    }),
    content,
  };

  const vfs = resolveVfsFonts();
  const pdfMakeAny = pdfMake as unknown as {
    addVirtualFileSystem?: (v: Record<string, string>) => void;
    vfs?: Record<string, string>;
    createPdf: (
      def: TDocumentDefinitions,
      tableLayouts?: unknown,
      fonts?: unknown,
      vfsArg?: Record<string, string>
    ) => { getBuffer: (cb: (buf: Uint8Array) => void) => void };
  };
  if (typeof pdfMakeAny.addVirtualFileSystem === 'function') {
    pdfMakeAny.addVirtualFileSystem(vfs);
  } else {
    pdfMakeAny.vfs = vfs;
  }

  return await new Promise<Uint8Array>((resolve, reject) => {
    try {
      const doc = pdfMakeAny.createPdf(docDefinition, undefined, undefined, vfs);
      doc.getBuffer((buffer: Uint8Array) => {
        resolve(new Uint8Array(buffer));
      });
    } catch (err) {
      reject(err instanceof Error ? err : new Error(String(err)));
    }
  });
}
