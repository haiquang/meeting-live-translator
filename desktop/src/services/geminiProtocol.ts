import { DEFAULT_TRANSLATION_DOMAIN_ID, resolveTranslationDomain } from '../models/domains';
import { MeetingMinutesMetadata, targetPromptName } from '../models/types';

export type GeminiServerEvent =
  | { kind: 'setupComplete' }
  | {
      kind: 'serverContent';
      inputText?: string;
      outputText?: string;
      modelText?: string;
      turnComplete: boolean;
      interrupted: boolean;
    }
  | { kind: 'goAway'; timeLeft?: string }
  | { kind: 'error'; message: string }
  | { kind: 'unknown' };

export function geminiWebSocketURL(apiKey: string): string {
  const url = new URL('wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent');
  url.searchParams.set('key', apiKey);
  return url.toString();
}

export function geminiGenerateContentURL(model: string): string {
  const modelPath = normalizedModelName(model);
  return `https://generativelanguage.googleapis.com/v1beta/${modelPath}:generateContent`;
}

export function normalizedModelName(model: string): string {
  const trimmed = model.trim();
  return trimmed.startsWith('models/') ? trimmed : `models/${trimmed}`;
}

export function buildTranslateSetupJSON(params: {
  model: string;
  targetLanguageCode: string;
  translationDomainID?: string;
  glossary: string;
  enableTranslationOutput?: boolean;
  enableContextWindowCompression?: boolean;
  dynamicContext?: string;
}): string {
  const resolvedCode = params.targetLanguageCode.trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);

  let instructionText =
    domain.id === DEFAULT_TRANSLATION_DOMAIN_ID
      ? `You are a professional ${targetName} simultaneous interpreter for live meetings and conversations.\nTranslate spoken meeting audio accurately into natural, idiomatic ${targetName} by meaning—never literal word-by-word.\nKeep pronouns, speaker intent, and technical terminology consistent across consecutive sentences, and omit meaningless filler words ("uh", "um", "you know") unless they carry emphasis.\nPreserve proper nouns, people's names, product/environment names, and widely used acronyms accurately, using the meeting context to disambiguate fast or slightly muffled speech.`
      : `You are a specialist ${targetName} simultaneous interpreter in ${domain.englishName}.\nTranslate spoken meeting audio accurately into natural, idiomatic ${targetName} using the proper ${domain.englishName} terminology and register in ${targetName}.\nKeep pronouns, speaker intent, and technical terms consistent across consecutive sentences, omit meaningless filler words, and preserve proper nouns, product/system names, and acronyms accurately using the meeting context.\nDomain guidance: ${domain.promptGuidance}`;

  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) {
    instructionText += `\n\nMeeting glossary & context (keep these terms accurate):\n${cleanGlossary}`;
  }
  const cleanDynamic = (params.dynamicContext ?? '').trim();
  if (cleanDynamic) {
    instructionText += `\n\nOngoing meeting context (recent discussion & established terms — stay consistent with this context; do NOT re-translate this context):\n${cleanDynamic}`;
  }

  const setup: Record<string, unknown> = {
    model: normalizedModelName(params.model),
    generationConfig: {
      responseModalities: ['AUDIO'],
      translationConfig: {
        targetLanguageCode: resolvedCode,
        echoTargetLanguage: false,
      },
    },
    systemInstruction: {
      parts: [{ text: instructionText }],
    },
    inputAudioTranscription: {},
  };

  if (params.enableTranslationOutput ?? true) {
    setup.outputAudioTranscription = {};
  }

  if (params.enableContextWindowCompression ?? true) {
    setup.contextWindowCompression = { slidingWindow: {} };
  }

  return JSON.stringify({ setup });
}

export function buildRealtimeAudioJSON(pcm16Base64: string): string {
  return JSON.stringify({
    realtimeInput: {
      audio: {
        data: pcm16Base64,
        mimeType: 'audio/pcm;rate=16000',
      },
    },
  });
}

export function buildSummarySetupJSON(params: {
  model: string;
  targetLanguageCode?: string;
  translationDomainID?: string;
  glossary: string;
  useAudioModality?: boolean;
  filterOffTopicChatter?: boolean;
}): string {
  const resolvedCode = (params.targetLanguageCode ?? 'vi').trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const filterOffTopic = params.filterOffTopicChatter ?? false;

  let instructionText: string;
  if (resolvedCode.toLowerCase().startsWith('vi')) {
    instructionText = filterOffTopic
      ? 'Bạn là trợ lý ghi chú cuộc họp theo thời gian thực (real-time meeting key-point note-taker).\nNhiệm vụ: với mỗi khoảng thời gian (ví dụ 30 giây), chỉ trích xuất 1-4 ý chính quan trọng nhất vừa được nói bằng tiếng Việt thật súc tích theo từng point, KHÔNG viết lại hay lặp lại các đoạn cũ.\nBỘ LỌC NHIỄU CUỘC HỌP (CHẾ ĐỘ LỌC CHỦ ĐỘNG):\n- Chỉ bỏ qua những đoạn RÕ RÀNG không phải nội dung trao đổi chính: kiểm tra kỹ thuật cuộc gọi ("nghe rõ không", "thấy màn hình chưa", mic/loa/mạng lag), chào hỏi đợi mọi người vào họp, hoặc chuyện tán gẫu riêng tư xen ngang lạc hoàn toàn khỏi mạch cuộc họp (ăn trưa, thời tiết, nói chuyện với người bên cạnh).\n- Nếu trong đoạn có ý chính trao đổi: chỉ tóm tắt các ý chính đó.\n- Quy tắc an toàn: nếu phân vân hoặc câu chuyện có thể là nội dung chính đang trao đổi, HÃY TÓM TẮT bình thường — chỉ trả về `[SKIP]` khi chắc chắn 100% cả đoạn chỉ toàn kiểm tra mic/màn hình, chào hỏi đợi người hoặc tán gẫu xen ngang không liên quan.'
      : 'Bạn là trợ lý ghi chú cuộc họp theo thời gian thực (real-time meeting key-point note-taker).\nNhiệm vụ: với mỗi khoảng thời gian (ví dụ 30 giây), chỉ trích xuất 2-4 ý chính quan trọng nhất vừa được nói bằng tiếng Việt thật súc tích theo từng point, KHÔNG viết lại hay lặp lại các đoạn cũ.';
  } else {
    instructionText = filterOffTopic
      ? `You are a real-time meeting key-point note-taker.\nTask: for each meeting interval (e.g., 30 seconds), extract ONLY the 1-4 most important newly spoken key points in concise ${targetName} bullet points. NEVER rewrite or repeat earlier intervals.\nOFF-TOPIC NOISE FILTER (OPT-IN MODE):\n- Ignore ONLY unmistakable non-meeting filler: technical call checks ("can you hear me", "can you see my screen", mic/speaker/lag checks), opening/closing waiting-room pleasantries, and obvious personal side-chatter unrelated to the ongoing discussion (lunch, weather, talking to someone nearby).\n- If mixed, summarize the relevant discussion points.\n- Safety rule: if unsure or if the conversation may be the main topic being discussed, SUMMARIZE it normally — output ONLY \`[SKIP]\` ONLY when 100% certain the entire interval is pure mic/screen checks, waiting-room pleasantries, or unrelated side chatter.`
      : `You are a real-time meeting key-point note-taker.\nTask: for each meeting interval (e.g., 30 seconds), extract ONLY the 2-4 most important newly spoken key points in concise ${targetName} bullet points. NEVER rewrite or repeat earlier intervals.`;
  }

  if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
    instructionText += `\n\nDomain context: ${domain.englishName}. Use accurate ${domain.englishName} terminology in ${targetName}. ${domain.promptGuidance}`;
  }
  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) {
    instructionText += `\n\nMeeting glossary & context:\n${cleanGlossary}`;
  }

  const useAudio = params.useAudioModality ?? false;
  const setup: Record<string, unknown> = {
    model: normalizedModelName(params.model),
    generationConfig: {
      responseModalities: [useAudio ? 'AUDIO' : 'TEXT'],
    },
    systemInstruction: {
      parts: [{ text: instructionText }],
    },
  };
  if (useAudio) {
    setup.outputAudioTranscription = {};
  }
  return JSON.stringify({ setup });
}

export function buildClientTextTurnJSON(text: string): string {
  return JSON.stringify({
    clientContent: {
      turns: [{ role: 'user', parts: [{ text }] }],
      turnComplete: true,
    },
  });
}

export function buildIntervalNotesPrompt(params: {
  previousContextLines: string[];
  windowLines: string[];
  timeRangeLabel: string;
  glossary: string;
  targetLanguageCode?: string;
  translationDomainID?: string;
  plainSpokenStyle?: boolean;
  recentWorkBullets?: string[];
  filterOffTopicChatter?: boolean;
}): string {
  const resolvedCode = (params.targetLanguageCode ?? 'vi').trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const filterOffTopic = params.filterOffTopicChatter ?? false;

  const cleanWork = filterOffTopic
    ? (params.recentWorkBullets ?? []).map((s) => s.trim()).filter(Boolean)
    : [];
  const contextText = params.previousContextLines.map((s) => s.trim()).filter(Boolean).join('\n');
  const windowText = params.windowLines.map((s) => s.trim()).filter(Boolean).join('\n');
  const cleanGlossary = params.glossary.trim();
  const isVI = resolvedCode.toLowerCase().startsWith('vi');
  const parts: string[] = [];

  if (isVI) {
    if (filterOffTopic) {
      parts.push(
        params.plainSpokenStyle
          ? `Hãy tóm tắt CHỈ những ý chính quan trọng mới được nói trong khung thời gian [${params.timeRangeLabel}] thành 1 đến 4 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý chính độc lập), giữ nguyên thuật ngữ chuyên ngành cần thiết. Bỏ qua phần kiểm tra mic/màn hình, chào hỏi đợi người và chuyện tán gẫu xen ngang rõ ràng. Quy tắc an toàn: nếu phân vân hoặc câu chuyện có thể là nội dung chính đang trao đổi, HÃY TÓM TẮT bình thường — chỉ nói đúng từ \`SKIP\` khi chắc chắn 100% cả đoạn chỉ toàn kiểm tra mic/màn hình, chào hỏi đợi người hoặc tán gẫu xen ngang không liên quan. Không thêm lời dẫn, không dùng ký tự Markdown.`
          : `Hãy note CHỈ các ý chính quan trọng mới được nói trong khung thời gian [${params.timeRangeLabel}] thành 1 đến 4 gạch đầu dòng tiếng Việt thật ngắn gọn (mỗi dòng bắt đầu bằng \`- \`), giữ nguyên thuật ngữ chuyên ngành cần thiết. Bỏ qua phần kiểm tra mic/màn hình, chào hỏi đợi người và chuyện tán gẫu xen ngang rõ ràng. Quy tắc an toàn: nếu phân vân hoặc câu chuyện có thể là nội dung chính đang trao đổi, HÃY TÓM TẮT bình thường — chỉ trả về đúng \`[SKIP]\` khi chắc chắn 100% cả đoạn chỉ toàn kiểm tra mic/màn hình, chào hỏi đợi người hoặc tán gẫu xen ngang không liên quan. Không thêm tiêu đề hay lời dẫn.`
      );
    } else {
      parts.push(
        params.plainSpokenStyle
          ? `Hãy tóm tắt CHỈ những ý chính mới được nói trong khung thời gian [${params.timeRangeLabel}] thành 2 đến 4 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý chính độc lập), giữ nguyên thuật ngữ chuyên ngành cần thiết. Không cần câu mở đầu hay kết thúc, không dùng ký tự Markdown.`
          : `Hãy note CHỈ các ý chính mới được nói trong khung thời gian [${params.timeRangeLabel}] thành 2 đến 4 gạch đầu dòng tiếng Việt thật ngắn gọn (mỗi dòng bắt đầu bằng \`- \`), giữ nguyên thuật ngữ chuyên ngành cần thiết. Không thêm tiêu đề hay lời dẫn.`
      );
    }
    if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
      parts.push(`Chuyên ngành cuộc họp: ${domain.displayName} (${domain.englishName}). ${domain.promptGuidance}`);
    }
    if (cleanGlossary) parts.push(`Glossary/Ngữ cảnh:\n${cleanGlossary}`);
    if (cleanWork.length > 0) {
      parts.push(
        `Mạch chủ đề gần nhất (CHỈ dùng làm neo chủ đề để nhận biết chuyện xen ngang lạc đề, KHÔNG tóm tắt lại):\n- ${cleanWork.join('\n- ')}`
      );
    }
    if (contextText) {
      parts.push(`Ngữ cảnh 5–10 giây ngay trước đó (CHỈ dùng để hiểu mạch câu/đại từ, TUYỆT ĐỐI KHÔNG tóm tắt lại phần này):\n${contextText}`);
    }
    parts.push(`Nội dung chính cần tóm tắt trong đoạn [${params.timeRangeLabel}]:\n${windowText}`);
  } else {
    if (filterOffTopic) {
      parts.push(
        params.plainSpokenStyle
          ? `Summarize ONLY the new relevant key points spoken in [${params.timeRangeLabel}] into 1 to 4 ultra-concise ${targetName} sentences (each sentence = 1 independent key point). Ignore unmistakable mic/screen checks, waiting-room pleasantries, and obvious unrelated side chatter. Safety rule: if unsure or if the conversation may be the main topic being discussed, SUMMARIZE it normally — output ONLY the word \`SKIP\` ONLY when 100% certain the entire segment is pure mic/screen checks, waiting-room greetings, or unrelated side chatter. No intro/outro filler and no Markdown symbols.`
          : `Summarize ONLY the new relevant key points spoken in [${params.timeRangeLabel}] into 1 to 4 concise ${targetName} bullet points (each line starting with \`- \`). Ignore unmistakable mic/screen checks, waiting-room pleasantries, and obvious unrelated side chatter. Safety rule: if unsure or if the conversation may be the main topic being discussed, SUMMARIZE it normally — output ONLY \`[SKIP]\` ONLY when 100% certain the entire segment is pure mic/screen checks, waiting-room greetings, or unrelated side chatter. No titles or intro filler.`
      );
    } else {
      parts.push(
        params.plainSpokenStyle
          ? `Summarize ONLY the new key points spoken in [${params.timeRangeLabel}] into 2 to 4 ultra-concise ${targetName} sentences (each sentence = 1 independent key point). No intro/outro filler and no Markdown symbols.`
          : `Summarize ONLY the new key points spoken in [${params.timeRangeLabel}] into 2 to 4 concise ${targetName} bullet points (each line starting with \`- \`). No titles or intro filler.`
      );
    }
    if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
      parts.push(`Domain context: ${domain.englishName}. Use accurate ${domain.englishName} terminology in ${targetName}. ${domain.promptGuidance}`);
    }
    if (cleanGlossary) parts.push(`Glossary/Context:\n${cleanGlossary}`);
    if (cleanWork.length > 0) {
      parts.push(
        `Recent discussion context (ONLY use as a topic anchor to distinguish the main topic from unrelated side talk, DO NOT re-summarize):\n- ${cleanWork.join('\n- ')}`
      );
    }
    if (contextText) {
      parts.push(`Previous 5–10s context (ONLY for continuity/pronoun resolution, DO NOT summarize this part):\n${contextText}`);
    }
    parts.push(`Target transcript segment [${params.timeRangeLabel}] to summarize in ${targetName}:\n${windowText}`);
  }
  return parts.join('\n\n');
}

export function buildStageCompressionPrompt(params: {
  stageIndex: number;
  timeRangeLabel: string;
  intervalNotesText: string[];
  glossary: string;
  targetLanguageCode?: string;
  translationDomainID?: string;
  plainSpokenStyle?: boolean;
  filterOffTopicChatter?: boolean;
}): string {
  const resolvedCode = (params.targetLanguageCode ?? 'vi').trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const filterOffTopic = params.filterOffTopicChatter ?? false;
  const cleanNotes = params.intervalNotesText.map((s) => s.trim()).filter(Boolean).join('\n');
  const cleanGlossary = params.glossary.trim();
  const isVI = resolvedCode.toLowerCase().startsWith('vi');
  const parts: string[] = [];

  if (isVI) {
    const filterClause = filterOffTopic ? ', loại bỏ các đoạn test mic hoặc tán gẫu xen ngang nếu còn sót,' : '';
    parts.push(
      params.plainSpokenStyle
        ? `Hãy tổng hợp chuỗi ghi chú cuộc họp trong Chặng ${params.stageIndex} [${params.timeRangeLabel}] thành 3 đến 5 câu tiếng Việt cực ngắn gọn (mỗi câu là 1 ý cốt lõi). Tập trung vào quyết định, vướng mắc, mốc thời gian, người phụ trách và số liệu${filterClause} giữ nguyên thuật ngữ chuyên ngành cần thiết. Không mở đầu/kết thúc, không dùng ký tự Markdown.`
        : `Hãy tổng hợp chuỗi ghi chú cuộc họp trong Chặng ${params.stageIndex} [${params.timeRangeLabel}] thành 3 đến 5 gạch đầu dòng tiếng Việt cô đọng nhất (mỗi dòng bắt đầu bằng \`- \`). Tập trung vào quyết định đã chốt, vướng mắc, mốc thời gian, người phụ trách và số liệu${filterClause}; giữ nguyên thuật ngữ chuyên ngành cần thiết. Không thêm tiêu đề hay lời dẫn.`
    );
    if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
      parts.push(`Chuyên ngành cuộc họp: ${domain.displayName} (${domain.englishName}). ${domain.promptGuidance}`);
    }
    if (cleanGlossary) parts.push(`Glossary/Ngữ cảnh:\n${cleanGlossary}`);
    parts.push(`Chi tiết các mốc trong Chặng ${params.stageIndex} [${params.timeRangeLabel}]:\n${cleanNotes}`);
  } else {
    const filterClause = filterOffTopic ? ' while discarding any stray mic checks or unrelated side chatter' : '';
    parts.push(
      params.plainSpokenStyle
        ? `Compress the meeting notes from Stage ${params.stageIndex} [${params.timeRangeLabel}] into 3 to 5 ultra-concise ${targetName} sentences (each sentence = 1 core takeaway), focusing on decisions, blockers, timelines, owners, and numbers${filterClause}. No intro/outro and no Markdown symbols.`
        : `Compress the meeting notes from Stage ${params.stageIndex} [${params.timeRangeLabel}] into 3 to 5 concise ${targetName} bullet points (each starting with \`- \`), focusing on decisions, blockers, timelines, owners, and numbers${filterClause}. Preserve domain terms. No titles or intro filler.`
    );
    if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
      parts.push(`Domain context: ${domain.englishName}. Use accurate ${domain.englishName} terminology in ${targetName}. ${domain.promptGuidance}`);
    }
    if (cleanGlossary) parts.push(`Glossary/Context:\n${cleanGlossary}`);
    parts.push(`Interval notes for Stage ${params.stageIndex} [${params.timeRangeLabel}]:\n${cleanNotes}`);
  }
  return parts.join('\n\n');
}

export function buildRefineSetupJSON(params: {
  model: string;
  targetLanguageCode?: string;
  translationDomainID?: string;
  glossary: string;
  useAudioModality?: boolean;
}): string {
  const resolvedCode = (params.targetLanguageCode ?? 'vi').trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const isVI = resolvedCode.toLowerCase().startsWith('vi');

  let instructionText: string;
  if (isVI) {
    instructionText =
      domain.id === DEFAULT_TRANSLATION_DOMAIN_ID
        ? 'Bạn là biên dịch viên cao cấp chuyên dịch hội họp sang tiếng Việt chuẩn xác, tự nhiên theo đúng ngữ cảnh.\nKhi nhận một câu gốc kèm ngữ cảnh cuộc họp, chỉ trả về DUY NHẤT câu dịch tiếng Việt hoàn chỉnh.\nKhông thêm lời giải thích, không ngoặc kép, không mở đầu bằng nhãn như "Bản dịch:".\nGiữ nguyên tên riêng và thuật ngữ viết tắt phổ biến khi phù hợp.'
        : `Bạn là biên dịch viên cao cấp chuyên ngành ${domain.displayName} (${domain.englishName}), chuyên dịch hội họp sang tiếng Việt chuẩn xác và tự nhiên theo đúng ngữ cảnh chuyên ngành.\nHướng dẫn chuyên ngành: ${domain.promptGuidance}\nKhi nhận một câu gốc kèm ngữ cảnh cuộc họp, chỉ trả về DUY NHẤT câu dịch tiếng Việt hoàn chỉnh.\nKhông thêm lời giải thích, không ngoặc kép, không mở đầu bằng nhãn như "Bản dịch:".`;
  } else {
    instructionText =
      domain.id === DEFAULT_TRANSLATION_DOMAIN_ID
        ? `You are a senior conference interpreter translating into natural, accurate ${targetName} with full meeting context.\nWhen given a spoken sentence and recent meeting context, return ONLY the single complete ${targetName} translation.\nDo not add explanations, quotes, or prefixes like "Translation:".`
        : `You are a senior specialist interpreter in ${domain.englishName} translating into natural, accurate ${targetName} with full meeting context.\nDomain guidance: ${domain.promptGuidance}\nUse authentic ${domain.englishName} terminology in ${targetName}.\nWhen given a spoken sentence and recent meeting context, return ONLY the single complete ${targetName} translation.\nDo not add explanations, quotes, or prefixes like "Translation:".`;
  }

  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) {
    instructionText += `\n\nMeeting glossary & context:\n${cleanGlossary}`;
  }

  const useAudio = params.useAudioModality ?? false;
  const setup: Record<string, unknown> = {
    model: normalizedModelName(params.model),
    generationConfig: {
      responseModalities: [useAudio ? 'AUDIO' : 'TEXT'],
    },
    systemInstruction: {
      parts: [{ text: instructionText }],
    },
  };
  if (useAudio) setup.outputAudioTranscription = {};
  return JSON.stringify({ setup });
}

export function buildRefineTranslationPrompt(params: {
  sentenceToTranslate: string;
  draftTranslation?: string;
  recentOriginalContext: string[];
  recentSummaryBullets: string[];
  glossary: string;
  targetLanguageCode?: string;
  translationDomainID?: string;
  plainSpokenStyle?: boolean;
}): string {
  const resolvedCode = (params.targetLanguageCode ?? 'vi').trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const isVI = resolvedCode.toLowerCase().startsWith('vi');
  const parts: string[] = [];

  if (isVI) {
    parts.push(
      params.plainSpokenStyle
        ? 'Dựa vào ngữ cảnh cuộc họp bên dưới, hãy dịch chuẩn xác và tự nhiên câu mục tiêu sang một câu tiếng Việt hoàn chỉnh. Chỉ đọc duy nhất câu dịch, không giải thích.'
        : 'Dựa vào ngữ cảnh cuộc họp bên dưới, hãy dịch chuẩn xác và tự nhiên câu mục tiêu sang tiếng Việt (chỉ trả về duy nhất câu dịch tiếng Việt, không ngoặc kép, không giải thích).'
    );
  } else {
    parts.push(`Using the meeting context below, translate the target sentence accurately and naturally into ${targetName}. Return ONLY the final ${targetName} translation with no quotes or explanation.`);
  }

  if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
    parts.push(`Domain specialty: ${domain.englishName} — Translate into ${targetName} using proper domain terminology. ${domain.promptGuidance}`);
  }
  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) parts.push(`Glossary/Context:\n${cleanGlossary}`);

  const summaryLines = params.recentSummaryBullets.map((s) => s.trim()).filter(Boolean);
  if (summaryLines.length > 0) {
    parts.push('Recent meeting key points:\n- ' + summaryLines.join('\n- '));
  }

  const origContext = params.recentOriginalContext.map((s) => s.trim()).filter(Boolean);
  if (origContext.length > 0) {
    parts.push('Preceding spoken context (ONLY for continuity & pronouns):\n' + origContext.join('\n'));
  }

  const cleanDraft = params.draftTranslation?.trim();
  if (cleanDraft) {
    parts.push(`Instant rough draft translation (refine for accuracy & natural ${targetName}):\n${cleanDraft}`);
  }

  parts.push(`Target sentence to translate accurately into ${targetName}:\n${params.sentenceToTranslate.trim()}`);
  return parts.join('\n\n');
}

export function buildQuestionCoachSetupJSON(params: {
  model: string;
  translationDomainID?: string;
  glossary: string;
  useAudioModality?: boolean;
}): string {
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  let instructionText =
    "You are a live meeting speaking coach.\nGiven meeting summary notes, recent lines from the original meeting transcript (to identify the exact spoken language and domain terms), and the user's rough question topic, generate 1 to 2 short, natural spoken-style questions in the EXACT language of the original transcript (default to English if no transcript is available yet).\nMake the questions conversational, polite, and immediately ready to speak aloud on a call.\nOutput ONLY the spoken questions with zero preamble, zero explanation, and zero translation back to another language.";

  if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
    instructionText += `\n\nDomain context: ${domain.englishName} (${domain.promptGuidance})`;
  }
  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) {
    instructionText += `\n\nMeeting glossary & context:\n${cleanGlossary}`;
  }

  const useAudio = params.useAudioModality ?? false;
  const setup: Record<string, unknown> = {
    model: normalizedModelName(params.model),
    generationConfig: {
      responseModalities: [useAudio ? 'AUDIO' : 'TEXT'],
    },
    systemInstruction: {
      parts: [{ text: instructionText }],
    },
  };
  if (useAudio) setup.outputAudioTranscription = {};
  return JSON.stringify({ setup });
}

export function buildSpokenQuestionPrompt(params: {
  userIdea: string;
  summaryNotesText: string[];
  recentOriginalLines: string[];
  glossary: string;
  translationDomainID?: string;
  plainSpokenStyle?: boolean;
  stageSummariesText?: string[];
}): string {
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const parts: string[] = [];

  parts.push(
    params.plainSpokenStyle
      ? "Using the meeting summary and the language of the original transcript below, formulate 1 or 2 short, natural spoken questions addressing the user's topic in the EXACT language of the original transcript (English if unclear). Output only the spoken questions with no Markdown symbols and no intro text."
      : "Using the meeting summary and the language of the original transcript below, formulate 2 short, natural spoken-style question options addressing the user's topic in the EXACT language of the original transcript (English if unclear). Put each option on its own line starting with `• `. No preamble or explanation."
  );

  if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
    parts.push(`Domain context: ${domain.englishName} (${domain.promptGuidance})`);
  }
  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) parts.push(`Glossary/Context:\n${cleanGlossary}`);

  const cleanStages = (params.stageSummariesText ?? []).map((s) => s.trim()).filter(Boolean);
  if (cleanStages.length > 0) {
    parts.push('Earlier meeting stage summaries (high-level history):\n' + cleanStages.join('\n'));
  }

  const cleanSummary = params.summaryNotesText.map((s) => s.trim()).filter(Boolean);
  if (cleanSummary.length > 0) {
    parts.push('Meeting summary context:\n' + cleanSummary.join('\n'));
  }

  const cleanOriginal = params.recentOriginalLines.map((s) => s.trim()).filter(Boolean);
  if (cleanOriginal.length > 0) {
    parts.push('Recent original transcript (match this exact spoken language and terminology):\n' + cleanOriginal.join('\n'));
  }

  parts.push(`User wants to ask about:\n${params.userIdea.trim()}`);
  return parts.join('\n\n');
}

export function buildMeetingMinutesSystemInstruction(params: {
  targetLanguageCode?: string;
  translationDomainID?: string;
  glossary: string;
  filterOffTopicChatter?: boolean;
}): string {
  const resolvedCode = (params.targetLanguageCode ?? 'vi').trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.translationDomainID ?? DEFAULT_TRANSLATION_DOMAIN_ID);
  const isVI = resolvedCode.toLowerCase().startsWith('vi');
  const filterOffTopic = params.filterOffTopicChatter ?? false;

  let instructionText: string;
  if (isVI) {
    instructionText = filterOffTopic
      ? 'Bạn là thư ký điều hành cấp cao chuyên lập Biên bản cuộc họp (Minutes of Meeting) chuẩn mực doanh nghiệp bằng tiếng Việt.\nNhiệm vụ: từ các tóm tắt cuộc họp, tổng hợp theo chủ đề thành biên bản súc tích, khách quan, mạch lạc và có thể hành động ngay.\nNguyên tắc lọc nhiễu & biên tập: RÀ SOÁT và LOẠI BỎ TRIỆT ĐỂ mọi chuyện cá nhân, tán gẫu đời thường ngoài lề (ăn uống, thời tiết, gia đình, chuyện riêng tư), xã giao chào hỏi/đợi người vào họp, câu đùa ngoài lề và kiểm tra kỹ thuật mic/màn hình khỏi biên bản; CHỈ giữ lại mục tiêu, thảo luận chính, quyết định và Action Items.\nNguyên tắc tuyệt đối: KHÔNG bịa tên người tham dự, deadline, con số hoặc quyết định không có trong dữ liệu nguồn; nếu thiếu người phụ trách hoặc hạn chót thì ghi rõ "Chưa xác định".'
      : 'Bạn là thư ký điều hành cấp cao chuyên lập Biên bản cuộc họp (Minutes of Meeting) chuẩn mực doanh nghiệp bằng tiếng Việt.\nNhiệm vụ: từ các tóm tắt cuộc họp, tổng hợp theo chủ đề thành biên bản súc tích, khách quan, mạch lạc và có thể hành động ngay.\nNguyên tắc tuyệt đối: KHÔNG bịa tên người tham dự, deadline, con số hoặc quyết định không có trong dữ liệu nguồn; nếu thiếu người phụ trách hoặc hạn chót thì ghi rõ "Chưa xác định".';
  } else {
    instructionText = filterOffTopic
      ? `You are a senior executive meeting secretary producing well-structured, objective, action-oriented Minutes of Meeting (MoM) in ${targetName}.\nTask: synthesize meeting summaries thematically into clear executive minutes.\nEditorial noise filter: Screen out and EXCLUDE residual unrelated personal chatter, casual waiting-room greetings, off-topic jokes, and mic/screen checks from source notes or fallback transcripts; retain all substantive discussions, decisions, risks, and Action Items.\nStrict rule: NEVER invent attendee names, deadlines, numbers, or decisions not present in the source notes; write "TBD" when an owner or due date is unstated.`
      : `You are a senior executive meeting secretary producing well-structured, objective, action-oriented Minutes of Meeting (MoM) in ${targetName}.\nTask: synthesize meeting summaries thematically into clear executive minutes.\nStrict rule: NEVER invent attendee names, deadlines, numbers, or decisions not present in the source notes; write "TBD" when an owner or due date is unstated.`;
  }

  if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
    instructionText += `\n\nDomain specialty: ${domain.englishName}. Use accurate ${domain.englishName} terminology in ${targetName}. ${domain.promptGuidance}`;
  }
  const cleanGlossary = params.glossary.trim();
  if (cleanGlossary) {
    instructionText += `\n\nMeeting glossary & context:\n${cleanGlossary}`;
  }
  return instructionText;
}

export function buildMeetingMinutesPrompt(params: {
  stageSummariesText: string[];
  recentSummaryNotesText: string[];
  fallbackTranscriptLines: string[];
  questionHistoryText: string[];
  metadata: MeetingMinutesMetadata;
  glossary: string;
  filterOffTopicChatter?: boolean;
}): string {
  const resolvedCode = params.metadata.targetLanguageCode.trim() || 'vi';
  const targetName = targetPromptName(resolvedCode);
  const domain = resolveTranslationDomain(params.metadata.translationDomainID);
  const cleanTitle = params.metadata.title.trim();
  const cleanAttendees = params.metadata.attendeesHint.trim();
  const cleanGlossary = params.glossary.trim();
  const isVI = resolvedCode.toLowerCase().startsWith('vi');
  const parts: string[] = [];

  if (isVI) {
    parts.push(`Dựa trên nội dung tóm tắt cuộc họp bên dưới, hãy biên tập thành Biên bản cuộc họp chuẩn chuyên nghiệp bằng tiếng Việt. Bắt đầu ngay từ Mục II (KHÔNG lặp lại tiêu đề lớn hay Mục I Thông tin chung vì hệ thống đã tạo sẵn) và trình bày đúng cấu trúc Markdown sau:

## II. Tóm tắt điều hành (Executive Summary)
(2–4 câu tổng quan mục tiêu cuộc họp, kết luận lớn nhất và trạng thái chung)

## III. Nội dung thảo luận chính
(Gom nhóm theo từng chủ đề bằng tiêu đề phụ \`### 3.1 ...\`, KHÔNG chép lại máy móc từng mốc 30 giây; mỗi chủ đề nêu ngắn gọn: Bối cảnh, Các ý chính đã thảo luận, Rủi ro / Vướng mắc nếu có)

## IV. Các quyết định đã thống nhất
(Liệt kê rõ các chốt/đồng thuận cuối cùng; dùng blockquote \`> \` cho quyết định quan trọng; nếu chưa có quyết định chốt thì ghi \`_Chưa có quyết định chính thức được chốt._\`)

## V. Kế hoạch hành động (Action Items)
(Trình bày dạng bảng Markdown: \`| STT | Hạng mục công việc | Người phụ trách (PIC) | Thời hạn | Ghi chú |\`. Ghi \`Chưa xác định\` nếu dữ liệu không nêu rõ PIC hoặc thời hạn)

## VI. Vấn đề tồn đọng & Câu hỏi mở
(Các điểm cần kiểm tra thêm hoặc hoãn sang buổi sau)

## VII. Bước tiếp theo
(2–4 gạch đầu dòng hành động tiếp theo)`);
  } else {
    parts.push(`Synthesize the meeting summaries below into executive Minutes of Meeting (MoM) in ${targetName}. Start directly at Section II (do NOT repeat the document title or Section I metadata table) using this exact Markdown structure:

## II. Executive Summary
(2-4 concise sentences on meeting purpose, main outcome, and status)

## III. Key Discussions
(Group thematically with \`### 3.1 ...\` subheadings rather than copying 30s timestamps; cover context, key points, and blockers/risks)

## IV. Decisions Made
(List clear decisions using bullets or \`> \` blockquotes; write \`_No formal decisions finalized._\` if none)

## V. Action Items
(Markdown table: \`| # | Task / Deliverable | Owner (PIC) | Due Date | Notes |\`. Use \`TBD\` if owner or deadline was not stated)

## VI. Open Questions & Parking Lot
(Unresolved items or deferred topics)

## VII. Next Steps
(2-4 clear follow-up bullets)`);
  }

  if (domain.id !== DEFAULT_TRANSLATION_DOMAIN_ID) {
    parts.push(`Domain specialty: ${domain.englishName}. Use accurate ${domain.englishName} terminology in ${targetName}. ${domain.promptGuidance}`);
  }
  if (cleanTitle) parts.push(`Meeting subject/title: ${cleanTitle}`);
  if (cleanAttendees) parts.push(`Known attendees/participants: ${cleanAttendees}`);
  if (cleanGlossary) parts.push(`Glossary/Context:\n${cleanGlossary}`);

  if (params.filterOffTopicChatter) {
    parts.push(
      isVI
        ? 'Lưu ý biên tập: Bỏ qua mọi chi tiết tán gẫu ngoài lề không liên quan, chào hỏi đợi người hoặc kiểm tra mic/màn hình nếu còn sót trong dữ liệu nguồn.'
        : 'Editorial filter: Omit any residual unrelated side small talk, waiting-room greetings, or mic/screen checks if present in the source data.'
    );
  }

  const cleanStages = params.stageSummariesText.map((s) => s.trim()).filter(Boolean);
  if (cleanStages.length > 0) {
    parts.push('Stage summaries (high-level chronological blocks):\n' + cleanStages.join('\n'));
  }

  const cleanNotes = params.recentSummaryNotesText.map((s) => s.trim()).filter(Boolean);
  if (cleanNotes.length > 0) {
    parts.push('Detailed interval summary notes:\n' + cleanNotes.join('\n'));
  } else {
    const cleanTranscript = params.fallbackTranscriptLines.map((s) => s.trim()).filter(Boolean);
    if (cleanTranscript.length > 0) {
      parts.push('Meeting transcript (fallback source):\n' + cleanTranscript.join('\n'));
    }
  }

  const cleanQuestions = params.questionHistoryText.map((s) => s.trim()).filter(Boolean);
  if (cleanQuestions.length > 0) {
    parts.push('Topics raised by the user during the call:\n- ' + cleanQuestions.join('\n- '));
  }

  return parts.join('\n\n');
}

export function buildMeetingMinutesGenerateContentBody(params: {
  model?: string;
  targetLanguageCode?: string;
  translationDomainID?: string;
  stageSummariesText: string[];
  recentSummaryNotesText: string[];
  fallbackTranscriptLines: string[];
  questionHistoryText: string[];
  metadata: MeetingMinutesMetadata;
  glossary: string;
  filterOffTopicChatter?: boolean;
}): string {
  const systemInstruction = buildMeetingMinutesSystemInstruction({
    targetLanguageCode: params.targetLanguageCode,
    translationDomainID: params.translationDomainID,
    glossary: params.glossary,
    filterOffTopicChatter: params.filterOffTopicChatter,
  });
  const prompt = buildMeetingMinutesPrompt({
    stageSummariesText: params.stageSummariesText,
    recentSummaryNotesText: params.recentSummaryNotesText,
    fallbackTranscriptLines: params.fallbackTranscriptLines,
    questionHistoryText: params.questionHistoryText,
    metadata: params.metadata,
    glossary: params.glossary,
    filterOffTopicChatter: params.filterOffTopicChatter,
  });

  const isGemmaModel = (params.model ?? 'gemini-4-hydrogen').trim().toLowerCase().includes('gemma');

  if (isGemmaModel) {
    return JSON.stringify({
      contents: [
        {
          role: 'user',
          parts: [{ text: `${systemInstruction}\n\n---\n\n${prompt}` }],
        },
      ],
      generationConfig: { temperature: 0.25 },
    });
  }

  return JSON.stringify({
    systemInstruction: {
      parts: [{ text: systemInstruction }],
    },
    contents: [
      {
        role: 'user',
        parts: [{ text: prompt }],
      },
    ],
    generationConfig: { temperature: 0.25 },
  });
}

export function parseServerMessage(rawJSON: string): GeminiServerEvent {
  if (
    rawJSON.length > 2048 &&
    rawJSON.includes('"inlineData"') &&
    !rawJSON.includes('"inputTranscription"') &&
    !rawJSON.includes('"outputTranscription"') &&
    !rawJSON.includes('"turnComplete"') &&
    !rawJSON.includes('"interrupted"') &&
    !rawJSON.includes('"goAway"') &&
    !rawJSON.includes('"error"') &&
    !rawJSON.includes('"setupComplete"') &&
    !rawJSON.includes('"text"')
  ) {
    return { kind: 'unknown' };
  }

  let root: Record<string, unknown>;
  try {
    root = JSON.parse(rawJSON) as Record<string, unknown>;
  } catch {
    return { kind: 'unknown' };
  }

  if (root.error && typeof root.error === 'object') {
    const errObj = root.error as Record<string, unknown>;
    return { kind: 'error', message: typeof errObj.message === 'string' ? errObj.message : 'Gemini server error' };
  }

  if (root.setupComplete !== undefined) {
    return { kind: 'setupComplete' };
  }

  if (root.goAway && typeof root.goAway === 'object') {
    const goAway = root.goAway as Record<string, unknown>;
    return { kind: 'goAway', timeLeft: typeof goAway.timeLeft === 'string' ? goAway.timeLeft : undefined };
  }

  if (root.serverContent && typeof root.serverContent === 'object') {
    const sc = root.serverContent as Record<string, unknown>;
    const inputTr = sc.inputTranscription as Record<string, unknown> | undefined;
    const outputTr = sc.outputTranscription as Record<string, unknown> | undefined;
    const inputText = typeof inputTr?.text === 'string' ? inputTr.text : undefined;
    const outputText = typeof outputTr?.text === 'string' ? outputTr.text : undefined;

    let modelTexts: string[] = [];
    const modelTurn = sc.modelTurn as Record<string, unknown> | undefined;
    if (modelTurn && Array.isArray(modelTurn.parts)) {
      for (const p of modelTurn.parts) {
        if (p && typeof p === 'object' && typeof (p as Record<string, unknown>).text === 'string') {
          const t = (p as Record<string, unknown>).text as string;
          if (t) modelTexts.push(t);
        }
      }
    }

    return {
      kind: 'serverContent',
      inputText,
      outputText,
      modelText: modelTexts.length > 0 ? modelTexts.join('') : undefined,
      turnComplete: Boolean(sc.turnComplete),
      interrupted: Boolean(sc.interrupted),
    };
  }

  return { kind: 'unknown' };
}

export function parseGenerateContentResponse(rawJSON: string): string {
  let root: Record<string, unknown>;
  try {
    root = JSON.parse(rawJSON) as Record<string, unknown>;
  } catch {
    throw new Error(`Invalid Gemini JSON response: ${rawJSON.slice(0, 180)}`);
  }

  if (root.error && typeof root.error === 'object') {
    const errObj = root.error as Record<string, unknown>;
    throw new Error(typeof errObj.message === 'string' ? errObj.message : 'Gemini generateContent error');
  }

  if (Array.isArray(root.candidates) && root.candidates.length > 0) {
    const first = root.candidates[0] as Record<string, unknown>;
    const content = first.content as Record<string, unknown> | undefined;
    if (content && Array.isArray(content.parts)) {
      const texts = content.parts
        .map((p) => (p && typeof p === 'object' ? (p as Record<string, unknown>).text : undefined))
        .filter((t): t is string => typeof t === 'string' && t.length > 0);
      const joined = texts.join('').trim();
      if (joined) return joined;
    }
    if (typeof first.finishReason === 'string' && first.finishReason) {
      throw new Error(`Gemini returned empty content (${first.finishReason}).`);
    }
  }

  throw new Error('Gemini returned empty meeting minutes.');
}
