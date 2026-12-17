import Foundation

public enum AppLocalizationCatalog {
    public struct LocalizedSet: Sendable {
        public let zh: String
        public let ja: String
        public let ko: String
        public let fr: String
        public let es: String
        public let de: String

        public init(zh: String, ja: String, ko: String, fr: String, es: String, de: String) {
            self.zh = zh
            self.ja = ja
            self.ko = ko
            self.fr = fr
            self.es = es
            self.de = de
        }
    }

    public static let supportedExtraLanguages: [AppLanguage] = [
        .chineseSimplified,
        .japanese,
        .korean,
        .french,
        .spanish,
        .german
    ]

    public static func translate(en: String, to language: AppLanguage) -> String? {
        guard let entry = entries[en] else { return nil }
        switch language.resolved {
        case .chineseSimplified: return entry.zh
        case .japanese: return entry.ja
        case .korean: return entry.ko
        case .french: return entry.fr
        case .spanish: return entry.es
        case .german: return entry.de
        case .vietnamese, .english, .system: return nil
        }
    }

    public static let entries: [String: LocalizedSet] = [
        // MARK: - Language & Core Controls
        "System Default (macOS)": LocalizedSet(
            zh: "跟随系统 (macOS)",
            ja: "システム設定 (macOS)",
            ko: "시스템 기본값 (macOS)",
            fr: "Système (macOS)",
            es: "Sistema (macOS)",
            de: "Systemstandard (macOS)"
        ),
        "Start": LocalizedSet(
            zh: "开始",
            ja: "開始",
            ko: "시작",
            fr: "Démarrer",
            es: "Iniciar",
            de: "Start"
        ),
        "Stop": LocalizedSet(
            zh: "停止",
            ja: "停止",
            ko: "중지",
            fr: "Arrêter",
            es: "Detener",
            de: "Stopp"
        ),
        "Audio source": LocalizedSet(
            zh: "音频源",
            ja: "音声ソース",
            ko: "오디오 소스",
            fr: "Source audio",
            es: "Fuente de audio",
            de: "Audioquelle"
        ),
        "All System Audio (All Apps)": LocalizedSet(
            zh: "全部系统音频 (All Apps)",
            ja: "システム全体 (All Apps)",
            ko: "시스템 전체 (All Apps)",
            fr: "Tout l'audio système",
            es: "Todo el audio del sistema",
            de: "Gesamtes Systemaudio"
        ),
        "Start capturing & translating live audio": LocalizedSet(
            zh: "开始录制并实时翻译",
            ja: "音声の取り込みとリアルタイム翻訳を開始",
            ko: "실시간 음성 캡처 및 번역 시작",
            fr: "Démarrer la capture et la traduction en direct",
            es: "Iniciar captura y traducción en vivo",
            de: "Audioaufnahme und Live-Übersetzung starten"
        ),
        "Stop the active session": LocalizedSet(
            zh: "停止当前会话",
            ja: "現在のセッションを停止",
            ko: "현재 세션 중지",
            fr: "Arrêter la session en cours",
            es: "Detener la sesión actual",
            de: "Aktive Sitzung stoppen"
        ),
        "Session elapsed time & audio input level": LocalizedSet(
            zh: "通话时长与输入音量",
            ja: "経過時間と音声入力レベル",
            ko: "진행 시간 및 오디오 입력 레벨",
            fr: "Durée et niveau d'entrée audio",
            es: "Duración y nivel de entrada de audio",
            de: "Sitzungsdauer & Eingangspegel"
        ),
        "Refresh open audio apps": LocalizedSet(
            zh: "刷新正在运行的音频应用",
            ja: "起動中のアプリ一覧を更新",
            ko: "실행 중인 앱 목록 새로고침",
            fr: "Actualiser les applications audio ouvertes",
            es: "Actualizar aplicaciones abiertas",
            de: "Geöffnete Audio-Apps aktualisieren"
        ),
        "Also capture your own voice via Microphone (off by default to preserve Bluetooth audio quality)": LocalizedSet(
            zh: "同时通过麦克风录制您的声音（默认关闭以保持蓝牙耳机音质）",
            ja: "マイクから自分の音声も収録（Bluetooth音質維持のため初期値はオフ）",
            ko: "마이크로 내 음성도 함께 캡처 (블루투스 음질 유지를 위해 기본 꺼짐)",
            fr: "Capturer aussi votre voix via le micro (désactivé par défaut pour préserver l'audio Bluetooth)",
            es: "Capturar también tu voz por micrófono (desactivado por defecto para cuidar la calidad Bluetooth)",
            de: "Auch eigene Stimme über Mikrofon aufnehmen (standardmäßig aus für Bluetooth-Qualität)"
        ),
        "Keep Full Mode window always on top (off by default for normal Cmd+Tab)": LocalizedSet(
            zh: "主窗口始终置顶（默认关闭以正常使用 Cmd+Tab）",
            ja: "フル画面ウィンドウを常に最前面に表示（Cmd+Tab優先のため初期値オフ）",
            ko: "전체 창 항상 위에 표시 (Cmd+Tab 전환을 위해 기본 꺼짐)",
            fr: "Garder la fenêtre principale toujours au premier plan (désactivé par défaut pour Cmd+Tab)",
            es: "Mantener la ventana principal siempre visible (desactivado por defecto para Cmd+Tab)",
            de: "Hauptfenster immer im Vordergrund halten (standardmäßig aus für normales Cmd+Tab)"
        ),
        "Hide this window when sharing your screen on Meet/Zoom (also hides from macOS screenshots)": LocalizedSet(
            zh: "在 Meet/Zoom 共享屏幕时隐藏此窗口（同时对 macOS 截图隐藏）",
            ja: "Meet/Zoomの画面共有時にこのウィンドウを隠す（スクショでも非表示）",
            ko: "Meet/Zoom 화면 공유 시 창 숨기기 (macOS 스크린샷에서도 숨김)",
            fr: "Masquer cette fenêtre lors du partage d'écran Meet/Zoom (et des captures macOS)",
            es: "Ocultar esta ventana al compartir pantalla en Meet/Zoom (también en capturas macOS)",
            de: "Fenster bei Meet/Zoom-Bildschirmfreigabe ausblenden (auch bei macOS-Screenshots)"
        ),
        "Hide from screen share (also hides from macOS screenshots)": LocalizedSet(
            zh: "共享屏幕时隐藏（同时对 macOS 截图隐藏）",
            ja: "画面共有から隠す（スクリーンショットでも非表示）",
            ko: "화면 공유에서 숨기기 (macOS 스크린샷에서도 숨김)",
            fr: "Masquer du partage d'écran (et des captures macOS)",
            es: "Ocultar de pantalla compartida (y capturas macOS)",
            de: "Bei Bildschirmfreigabe ausblenden (auch Screenshots)"
        ),
        "Switch to floating Mini Subtitle bar (⌘⇧M)": LocalizedSet(
            zh: "切换为悬浮迷你字幕条 (⌘⇧M)",
            ja: "フローティング字幕バーに切替 (⌘⇧M)",
            ko: "플로팅 미니 자막 막대로 전환 (⌘⇧M)",
            fr: "Passer en barre de sous-titres flottante (⌘⇧M)",
            es: "Cambiar a barra flotante Mini (⌘⇧M)",
            de: "Zur schwebenden Mini-Untertitelleiste wechseln (⌘⇧M)"
        ),
        "Expand to Full Mode (⌘⇧M)": LocalizedSet(
            zh: "展开为完整界面 (⌘⇧M)",
            ja: "フル表示に展開 (⌘⇧M)",
            ko: "전체 화면으로 확장 (⌘⇧M)",
            fr: "Agrandir en mode complet (⌘⇧M)",
            es: "Expandir a modo completo (⌘⇧M)",
            de: "Zum Vollmodus erweitern (⌘⇧M)"
        ),
        "Adjust window background opacity": LocalizedSet(
            zh: "调整窗口背景透明度",
            ja: "ウィンドウ背景の不透明度を調整",
            ko: "창 배경 투명도 조절",
            fr: "Régler l'opacité du fond de fenêtre",
            es: "Ajustar opacidad del fondo de la ventana",
            de: "Fenster-Hintergrunddeckkraft anpassen"
        ),
        "Window Background Opacity": LocalizedSet(
            zh: "窗口背景透明度",
            ja: "背景の不透明度",
            ko: "창 배경 불투명도",
            fr: "Opacité de l'arrière-plan",
            es: "Opacidad de fondo",
            de: "Hintergrunddeckkraft"
        ),
        "Main Window (Full Mode)": LocalizedSet(
            zh: "主窗口 (Full Mode)",
            ja: "メインウィンドウ (Full Mode)",
            ko: "기본 창 (Full Mode)",
            fr: "Fenêtre principale (Full)",
            es: "Ventana principal (Full)",
            de: "Hauptfenster (Vollmodus)"
        ),
        "Export session transcript & notes as Markdown (.md)": LocalizedSet(
            zh: "导出当前会话的转录和要点为 Markdown (.md)",
            ja: "セッションの文字起こしと要点を Markdown (.md) で書き出す",
            ko: "현재 세션 기록 및 요약을 Markdown (.md)으로 내보내기",
            fr: "Exporter la transcription et les notes en Markdown (.md)",
            es: "Exportar transcripción y notas en Markdown (.md)",
            de: "Transkript und Notizen als Markdown (.md) exportieren"
        ),
        "Clear current session": LocalizedSet(
            zh: "清空当前会话",
            ja: "現在のセッションをクリア",
            ko: "현재 세션 지우기",
            fr: "Effacer la session actuelle",
            es: "Borrar la sesión actual",
            de: "Aktuelle Sitzung leeren"
        ),
        "Open Settings (API Key, Language, Glossary & Appearance)": LocalizedSet(
            zh: "打开设置 (API Key、语言、词汇表与外观)",
            ja: "設定を開く (APIキー・言語・用語集・外観)",
            ko: "설정 열기 (API 키, 언어, 용어집 및 화면)",
            fr: "Paramètres (Clé API, Langue, Glossaire & Apparence)",
            es: "Ajustes (API Key, Idioma, Glosario y Apariencia)",
            de: "Einstellungen (API-Key, Sprache, Glossar & Design)"
        ),

        // MARK: - Banners & Status
        "Open Privacy Settings": LocalizedSet(
            zh: "打开隐私设置",
            ja: "プライバシー設定を開く",
            ko: "개인정보 보호 설정 열기",
            fr: "Ouvrir Confidentialité",
            es: "Abrir Privacidad",
            de: "Datenschutz öffnen"
        ),
        "Dismiss": LocalizedSet(
            zh: "关闭提示",
            ja: "閉じる",
            ko: "닫기",
            fr: "Fermer",
            es: "Cerrar",
            de: "Schließen"
        ),
        "View Minutes": LocalizedSet(
            zh: "查看纪要",
            ja: "議事録を見る",
            ko: "회의록 보기",
            fr: "Voir le compte rendu",
            es: "Ver acta",
            de: "Protokoll ansehen"
        ),
        "Disconnected": LocalizedSet(
            zh: "未连接",
            ja: "未接続",
            ko: "연결 안 됨",
            fr: "Déconnecté",
            es: "Desconectado",
            de: "Getrennt"
        ),
        "Connecting...": LocalizedSet(
            zh: "正在连接...",
            ja: "接続中...",
            ko: "연결 중...",
            fr: "Connexion...",
            es: "Conectando...",
            de: "Verbinden..."
        ),
        "Live": LocalizedSet(
            zh: "实时运行中",
            ja: "ライブ中",
            ko: "라이브 중",
            fr: "En direct",
            es: "En vivo",
            de: "Live"
        ),
        "Reconnecting...": LocalizedSet(
            zh: "正在重连...",
            ja: "再接続中...",
            ko: "재연결 중...",
            fr: "Reconnexion...",
            es: "Reconectando...",
            de: "Neuverbinden..."
        ),
        "Error: {0}": LocalizedSet(
            zh: "错误: {0}",
            ja: "エラー: {0}",
            ko: "오류: {0}",
            fr: "Erreur : {0}",
            es: "Error: {0}",
            de: "Fehler: {0}"
        ),
        "Missing API Key — Click to Configure": LocalizedSet(
            zh: "缺少 API Key — 点击设置",
            ja: "APIキー未設定 — クリックして設定",
            ko: "API 키 없음 — 클릭하여 설정",
            fr: "Clé API manquante — Cliquer pour configurer",
            es: "Falta API Key — Clic para configurar",
            de: "API-Key fehlt — Zum Einrichten klicken"
        ),
        "Saved {0}": LocalizedSet(
            zh: "已保存 {0}",
            ja: "保存済み {0}",
            ko: "저장됨 {0}",
            fr: "Enregistré {0}",
            es: "Guardado {0}",
            de: "Gespeichert {0}"
        ),
        "On": LocalizedSet(
            zh: "开",
            ja: "オン",
            ko: "켜짐",
            fr: "Activé",
            es: "Sí",
            de: "Ein"
        ),
        "Off": LocalizedSet(
            zh: "关",
            ja: "オフ",
            ko: "꺼짐",
            fr: "Arrêt",
            es: "No",
            de: "Aus"
        ),
        "Live translation off · Original transcript only (20K TPM)": LocalizedSet(
            zh: "实时翻译已关闭 · 仅记录原文转录 (20K TPM)",
            ja: "リアルタイム翻訳オフ · 原文文字起こしのみ (20K TPM)",
            ko: "실시간 번역 꺼짐 · 원문 전사만 기록 (20K TPM)",
            fr: "Traduction en direct coupée · Transcription originale seule (20K TPM)",
            es: "Traducción en vivo apagada · Solo transcripción original (20K TPM)",
            de: "Live-Übersetzung aus · Nur Originaltranskript (20K TPM)"
        ),
        "gemini-4-live (Notes) · Free Tier 65K TPM / Unlimited RPD": LocalizedSet(
            zh: "gemini-4-live (要点笔记) · 免费版 65K TPM / 无限 RPD",
            ja: "gemini-4-live (要点メモ) · 無料枠 65K TPM / 無制限 RPD",
            ko: "gemini-4-live (요점 노트) · 무료 티어 65K TPM / 무제한 RPD",
            fr: "gemini-4-live (Notes) · Offre gratuite 65K TPM / RPD illimité",
            es: "gemini-4-live (Notas) · Plan gratuito 65K TPM / RPD ilimitado",
            de: "gemini-4-live (Notizen) · Free Tier 65K TPM / Unbegrenzte RPD"
        ),
        "gemini-4-live (Translation Refiner) · Free Tier 65K TPM / Unlimited RPD": LocalizedSet(
            zh: "gemini-4-live (上下文润色) · 免费版 65K TPM / 无限 RPD",
            ja: "gemini-4-live (文脈補正) · 無料枠 65K TPM / 無制限 RPD",
            ko: "gemini-4-live (문맥 보정) · 무료 티어 65K TPM / 무제한 RPD",
            fr: "gemini-4-live (Affinage) · Offre gratuite 65K TPM / RPD illimité",
            es: "gemini-4-live (Refinador) · Plan gratuito 65K TPM / RPD ilimitado",
            de: "gemini-4-live (Verfeinerung) · Free Tier 65K TPM / Unbegrenzte RPD"
        ),

        // MARK: - 4-Pane Headers & Empty States
        "Original Transcript": LocalizedSet(
            zh: "原始转录",
            ja: "原文",
            ko: "원문",
            fr: "Original",
            es: "Original",
            de: "Original"
        ),
        "Live Translation": LocalizedSet(
            zh: "实时翻译",
            ja: "リアルタイム翻訳",
            ko: "실시간 번역",
            fr: "Traduction",
            es: "Traducción",
            de: "Übersetzung"
        ),
        "Key Notes": LocalizedSet(
            zh: "要点记录",
            ja: "要点メモ",
            ko: "핵심 메모",
            fr: "Points clés",
            es: "Puntos clave",
            de: "Kernpunkte"
        ),
        "Question Coach": LocalizedSet(
            zh: "提问助手",
            ja: "質問コーチ",
            ko: "질문 코치",
            fr: "Coach questions",
            es: "Asistente",
            de: "Fragen-Coach"
        ),
        "Auto-scroll": LocalizedSet(
            zh: "自动滚动",
            ja: "自動追従",
            ko: "자동 스크롤",
            fr: "Auto",
            es: "Auto",
            de: "Auto-Scroll"
        ),
        "Automatically scroll to latest line": LocalizedSet(
            zh: "自动滚动到最新一句",
            ja: "最新行へ自動スクロール",
            ko: "최신 줄로 자동 스크롤",
            fr: "Défiler automatiquement vers la dernière ligne",
            es: "Desplazar automáticamente a la última línea",
            de: "Automatisch zur neuesten Zeile scrollen"
        ),
        "Automatically scroll to latest note": LocalizedSet(
            zh: "自动滚动到最新笔记",
            ja: "最新メモへ自動スクロール",
            ko: "최신 노트로 자동 스크롤",
            fr: "Défiler automatiquement vers la dernière note",
            es: "Desplazar automáticamente a la última nota",
            de: "Automatisch zur neuesten Notiz scrollen"
        ),
        "No original transcript yet": LocalizedSet(
            zh: "暂无原始转录",
            ja: "原文の文字起こしはまだありません",
            ko: "아직 원문 기록이 없습니다",
            fr: "Aucune transcription originale",
            es: "Aún no hay transcripción original",
            de: "Noch kein Originaltranskript"
        ),
        "Click \"Start\" while Google Meet, Zoom, or your browser is playing audio.": LocalizedSet(
            zh: "在 Google Meet、Zoom 或浏览器播放音频时点击“开始”。",
            ja: "Google Meet、Zoom、ブラウザ等で音声再生中に「開始」をクリックしてください。",
            ko: "Google Meet, Zoom 또는 브라우저에서 오디오가 재생될 때 \"시작\"을 누르세요.",
            fr: "Cliquez sur \"Démarrer\" pendant que Google Meet, Zoom ou le navigateur diffuse de l'audio.",
            es: "Pulsa \"Iniciar\" mientras Google Meet, Zoom o el navegador reproduce audio.",
            de: "Klicken Sie auf „Start“, während Meet, Zoom oder Ihr Browser Audio abspielt."
        ),
        "Live {0} Translation": LocalizedSet(
            zh: "实时{0}翻译",
            ja: "リアルタイム {0} 翻訳",
            ko: "실시간 {0} 번역",
            fr: "Traduction {0} en direct",
            es: "Traducción al {0} en vivo",
            de: "Live-Übersetzung ({0})"
        ),
        "Translated sentences appear here in real time, synced with the original column on the left.": LocalizedSet(
            zh: "翻译后的句子将实时显示在此处，并与左侧原文同步。",
            ja: "翻訳文がここにリアルタイム表示され、左の原文列と同期します。",
            ko: "번역된 문장이 왼쪽 원문 열과 동기화되어 실시간 표시됩니다.",
            fr: "Les phrases traduites s'affichent ici en temps réel, synchronisées avec la colonne de gauche.",
            es: "Las frases traducidas aparecen aquí en tiempo real, sincronizadas con la columna izquierda.",
            de: "Übersetzte Sätze erscheinen hier in Echtzeit, synchron zur linken Spalte."
        ),
        "Select target translation language (default: Vietnamese)": LocalizedSet(
            zh: "选择目标翻译语言（默认：越南语）",
            ja: "翻訳先の言語を選択（初期値：ベトナム語）",
            ko: "번역 대상 언어 선택 (기본값: 베트남어)",
            fr: "Choisir la langue cible (par défaut : vietnamien)",
            es: "Elegir idioma de destino (por defecto: vietnamita)",
            de: "Zielsprache wählen (Standard: Vietnamesisch)"
        ),
        "Translation domain: {0} (click to search & switch)": LocalizedSet(
            zh: "翻译专业领域：{0}（点击搜索并切换）",
            ja: "翻訳専門分野：{0}（クリックで検索・切替）",
            ko: "번역 전문 분야: {0} (클릭하여 검색 및 전환)",
            fr: "Domaine de traduction : {0} (cliquer pour rechercher)",
            es: "Dominio de traducción: {0} (clic para buscar y cambiar)",
            de: "Fachgebiet: {0} (klicken zum Suchen & Wechseln)"
        ),
        "Toggle live translation. When off, only original transcript and original-based summaries run.": LocalizedSet(
            zh: "开启/关闭实时翻译。关闭后仅记录原文并直接基于原文生成摘要。",
            ja: "リアルタイム翻訳のオン/オフ。オフ時は原文のみ記録し原文から要約します。",
            ko: "실시간 번역 켜기/끄기. 끄면 원문만 기록하고 원문 기반으로 요약합니다.",
            fr: "Activer/couper la traduction en direct. Coupée, seule la transcription originale est résumée.",
            es: "Activar/desactivar traducción en vivo. Apagada, solo graba y resume el original.",
            de: "Live-Übersetzung umschalten. Aus: Nur Originaltranskript und Zusammenfassung davon."
        ),
        "Live translation is off — new speech is only recorded on the left & summarized directly.": LocalizedSet(
            zh: "实时翻译已关闭 — 新语音仅记录在左侧并直接生成要点。",
            ja: "リアルタイム翻訳オフ — 音声は左側のみ記録され直接要約されます。",
            ko: "실시간 번역 꺼짐 — 새 발화는 왼쪽에만 기록되고 직접 요약됩니다.",
            fr: "Traduction coupée — la suite est enregistrée à gauche et résumée directement.",
            es: "Traducción apagada — los nuevos diálogos solo se registran a la izquierda y se resumen.",
            de: "Live-Übersetzung aus — neue Sprache nur links erfasst und direkt zusammengefasst."
        ),
        "Live translation is off": LocalizedSet(
            zh: "实时翻译已关闭",
            ja: "リアルタイム翻訳はオフです",
            ko: "실시간 번역이 꺼져 있습니다",
            fr: "Traduction en direct désactivée",
            es: "La traducción en vivo está apagada",
            de: "Live-Übersetzung ist aus"
        ),
        "Recording original transcript only and summarizing directly from original speech.": LocalizedSet(
            zh: "当前仅记录原始转录，并直接从原始语音提取摘要。",
            ja: "原文のみを記録し、元の発話から直接要約しています。",
            ko: "원문 전사만 기록하고 원문 발화에서 직접 요약하고 있습니다.",
            fr: "Enregistrement de la transcription originale seule et résumé direct depuis l'original.",
            es: "Registrando solo transcripción original y resumiendo directamente desde el audio original.",
            de: "Es wird nur das Originaltranskript erfasst und direkt zusammengefasst."
        ),
        "Enable Live Translation": LocalizedSet(
            zh: "开启实时翻译",
            ja: "リアルタイム翻訳をオン",
            ko: "실시간 번역 켜기",
            fr: "Activer la traduction",
            es: "Activar traducción",
            de: "Live-Übersetzung aktivieren"
        ),
        "Enter Gemini API Key": LocalizedSet(
            zh: "输入 Gemini API Key",
            ja: "Gemini APIキーを入力",
            ko: "Gemini API 키 입력",
            fr: "Saisir la clé API Gemini",
            es: "Ingresar Gemini API Key",
            de: "Gemini API-Key eingeben"
        ),
        "Refined with meeting context": LocalizedSet(
            zh: "已结合会议上下文润色",
            ja: "会議の文脈で補正済み",
            ko: "회의 문맥으로 다듬어짐",
            fr: "Affiné avec le contexte de la réunion",
            es: "Refinado con el contexto de la reunión",
            de: "Mit Sitzungskontext verfeinert"
        ),
        "Draft": LocalizedSet(
            zh: "草稿",
            ja: "下書き",
            ko: "초안",
            fr: "Brouillon",
            es: "Borrador",
            de: "Entwurf"
        ),
        "Instant draft translation — refining...": LocalizedSet(
            zh: "即时初译 — 正在结合上下文优化...",
            ja: "即時下書き翻訳 — 文脈補正中...",
            ko: "즉시 초벌 번역 — 문맥 보정 중...",
            fr: "Traduction provisoire — affinage en cours...",
            es: "Traducción borrador instantánea — refinando...",
            de: "Sofort-Entwurf — wird verfeinert..."
        ),
        "Summarize": LocalizedSet(
            zh: "立即总结",
            ja: "今すぐ要約",
            ko: "지금 요약",
            fr: "Résumer",
            es: "Resumir",
            de: "Notizen"
        ),
        "Summarize recent key points right now": LocalizedSet(
            zh: "立即总结最近一段发言的要点",
            ja: "直近の発話内容を今すぐ要点まとめ",
            ko: "방금까지의 대화 핵심을 지금 바로 요약",
            fr: "Résumer les points clés récents maintenant",
            es: "Resumir puntos clave recientes ahora",
            de: "Aktuelle Kernpunkte sofort zusammenfassen"
        ),
        "Minutes": LocalizedSet(
            zh: "会议纪要",
            ja: "議事録",
            ko: "회의록",
            fr: "Compte rendu",
            es: "Acta",
            de: "Protokoll"
        ),
        "Generating...": LocalizedSet(
            zh: "生成中...",
            ja: "作成中...",
            ko: "생성 중...",
            fr: "Création...",
            es: "Generando...",
            de: "Erstellen..."
        ),
        "Generate Meeting Minutes (MoM) from current session or saved history": LocalizedSet(
            zh: "从当前会话或历史记录生成标准会议纪要 (MoM)",
            ja: "現在または履歴から議事録 (MoM) を作成",
            ko: "현재 세션 또는 저장된 기록에서 회의록(MoM) 생성",
            fr: "Générer le compte rendu (MoM) depuis cette session ou l'historique",
            es: "Generar acta de reunión (MoM) de la sesión actual o del historial",
            de: "Sitzungsprotokoll (MoM) aus aktueller Sitzung oder Verlauf erstellen"
        ),
        "Key bullet points every ~{0}s (±5–10s while speaking) will appear sequentially here...": LocalizedSet(
            zh: "每隔约 {0} 秒（连续发言时自动延展 ±5–10 秒）将在此按时间顺序记录核心要点...",
            ja: "約 {0} 秒ごと（発話中は ±5〜10 秒調整）に要点が順次ここへ記録されます...",
            ko: "약 {0}초마다(발화 중에는 ±5~10초 유연 조정) 핵심 요점이 순서대로 기록됩니다...",
            fr: "Les points clés toutes les ~{0} s (±5–10 s pendant la parole) apparaîtront ici dans l'ordre...",
            es: "Los puntos clave cada ~{0} s (±5–10 s al hablar) aparecerán aquí en orden...",
            de: "Kernpunkte alle ~{0} s (±5–10 s während des Sprechens) erscheinen hier fortlaufend..."
        ),
        "Stage Roll-ups ({0})": LocalizedSet(
            zh: "阶段汇总 ({0})",
            ja: "フェーズまとめ ({0})",
            ko: "구간 요약 ({0})",
            fr: "Bilans d'étape ({0})",
            es: "Resúmenes de etapa ({0})",
            de: "Etappen-Bilanz ({0})"
        ),
        "Collapse": LocalizedSet(
            zh: "收起",
            ja: "折りたたむ",
            ko: "접기",
            fr: "Réduire",
            es: "Contraer",
            de: "Einklappen"
        ),
        "Show earlier context": LocalizedSet(
            zh: "查看早期汇总",
            ja: "以前の文脈を表示",
            ko: "이전 맥락 보기",
            fr: "Voir le contexte précédent",
            es: "Ver contexto anterior",
            de: "Früheren Kontext zeigen"
        ),
        "Stage {0} · {1}": LocalizedSet(
            zh: "第 {0} 阶段 · {1}",
            ja: "第{0}区間 · {1}",
            ko: "{0}구간 · {1}",
            fr: "Étape {0} · {1}",
            es: "Etapa {0} · {1}",
            de: "Etappe {0} · {1}"
        ),
        "Extracting key points...": LocalizedSet(
            zh: "正在提炼要点...",
            ja: "要点を抽出中...",
            ko: "핵심 요점 추출 중...",
            fr: "Extraction des points clés...",
            es: "Extrayendo puntos clave...",
            de: "Kernpunkte werden extrahiert..."
        ),
        "ORIG": LocalizedSet(
            zh: "原文",
            ja: "原文",
            ko: "원어",
            fr: "ORIG",
            es: "ORIG",
            de: "ORIG"
        ),
        "Clear question chat history": LocalizedSet(
            zh: "清空提问历史",
            ja: "質問履歴をクリア",
            ko: "질문 대화 기록 지우기",
            fr: "Effacer l'historique des questions",
            es: "Borrar historial de preguntas",
            de: "Frageverlauf löschen"
        ),
        "Type what you want to ask (e.g., \"clarify site vs business partner\") and AI will draft natural spoken questions in the meeting's language.": LocalizedSet(
            zh: "输入您想询问的想法（如“确认 site 与 business partner 的区别”），AI 将根据会议语言生成地道口语提问。",
            ja: "聞きたい内容（例：「siteとbusiness partnerの違い」）を入力すると、AIが会議の言語で自然な質問文を作成します。",
            ko: "묻고 싶은 요점(예: \"site와 business partner 차이 질문\")을 입력하면 AI가 회의 언어로 자연스러운 구어체 질문을 만듭니다.",
            fr: "Saisissez votre idée (ex. « clarifier site vs business partner ») et l'IA rédigera des questions naturelles dans la langue de la réunion.",
            es: "Escribe tu duda (ej. «aclarar site vs business partner») y la IA redactará preguntas naturales en el idioma de la reunión.",
            de: "Geben Sie Ihre Frageidee ein (z. B. „Unterschied Site vs. Business Partner“) – die KI formuliert natürliche Fragen in der Meeting-Sprache."
        ),
        "Type question idea...": LocalizedSet(
            zh: "输入想问的问题...",
            ja: "聞きたい内容を入力...",
            ko: "질문할 아이디어 입력...",
            fr: "Idée de question...",
            es: "Escribe tu idea...",
            de: "Frageidee eingeben..."
        ),
        "Draft spoken question from meeting summary": LocalizedSet(
            zh: "根据要点生成口语化提问",
            ja: "要約から口頭質問を作成",
            ko: "요약 기반으로 구어체 질문 생성",
            fr: "Rédiger une question orale depuis le résumé",
            es: "Redactar pregunta hablada desde el resumen",
            de: "Gesprochene Frage aus Zusammenfassung erstellen"
        ),
        "Drafting question from context...": LocalizedSet(
            zh: "正在结合上下文生成提问...",
            ja: "文脈から質問を作成中...",
            ko: "문맥을 바탕으로 질문 생성 중...",
            fr: "Rédaction de la question...",
            es: "Redactando pregunta...",
            de: "Frage wird formuliert..."
        ),
        "Copy question": LocalizedSet(
            zh: "复制提问",
            ja: "質問をコピー",
            ko: "질문 복사",
            fr: "Copier la question",
            es: "Copiar pregunta",
            de: "Frage kopieren"
        ),

        // MARK: - Mini Mode
        "Show/hide original transcript row above": LocalizedSet(
            zh: "显示/隐藏上方原文转录栏",
            ja: "上段の原文表示を切り替え",
            ko: "위 원문 자막 줄 표시/숨기기",
            fr: "Afficher/masquer la ligne originale ci-dessus",
            es: "Mostrar/ocultar la fila original arriba",
            de: "Obere Originalzeile ein-/ausblenden"
        ),
        "Listening to meeting...": LocalizedSet(
            zh: "正在聆听会议...",
            ja: "会議音声を認識中...",
            ko: "회의 음성 듣는 중...",
            fr: "Écoute de la réunion...",
            es: "Escuchando la reunión...",
            de: "Meeting wird mitgehört..."
        ),
        "Press ▶ to start.": LocalizedSet(
            zh: "点击 ▶ 开始。",
            ja: "▶ を押して開始。",
            ko: "▶ 를 눌러 시작하세요.",
            fr: "Appuyez sur ▶ pour démarrer.",
            es: "Pulsa ▶ para iniciar.",
            de: "Zum Starten ▶ drücken."
        ),

        // MARK: - App Menu Commands
        "View Mode": LocalizedSet(
            zh: "视图模式",
            ja: "表示モード",
            ko: "보기 모드",
            fr: "Mode d'affichage",
            es: "Modo de vista",
            de: "Ansichtsmodus"
        ),
        "Toggle Full / Mini Subtitle": LocalizedSet(
            zh: "切换完整视图 / 迷你字幕",
            ja: "フル画面 / ミニ字幕を切り替え",
            ko: "전체 / 미니 자막 전환",
            fr: "Basculer Mode Complet / Mini",
            es: "Alternar Modo Completo / Mini",
            de: "Vollmodus / Mini-Untertitel umschalten"
        ),

        // MARK: - Settings View
        "Meeting Live Translator Settings": LocalizedSet(
            zh: "Meeting Live Translator 设置",
            ja: "Meeting Live Translator 設定",
            ko: "Meeting Live Translator 설정",
            fr: "Paramètres de Meeting Live Translator",
            es: "Ajustes de Meeting Live Translator",
            de: "Meeting Live Translator Einstellungen"
        ),
        "Done": LocalizedSet(
            zh: "完成",
            ja: "完了",
            ko: "완료",
            fr: "Terminé",
            es: "Listo",
            de: "Fertig"
        ),
        "General": LocalizedSet(
            zh: "常规",
            ja: "一般",
            ko: "일반",
            fr: "Général",
            es: "General",
            de: "Allgemein"
        ),
        "App Language": LocalizedSet(
            zh: "界面语言",
            ja: "アプリの言語",
            ko: "앱 언어",
            fr: "Langue de l'interface",
            es: "Idioma de la app",
            de: "App-Sprache"
        ),
        "Changes the app UI language immediately without restarting. Independent from Target Translation Language below.": LocalizedSet(
            zh: "立即切换整个应用界面的显示语言（无需重启）。与下方的“目标翻译语言”相互独立。",
            ja: "再起動なしでアプリUIの言語を即座に切り替えます。下の「翻訳先の言語」とは独立しています。",
            ko: "앱을 재시작하지 않고 인터페이스 언어를 즉시 변경합니다. 아래의 번역 대상 언어와는 별개입니다.",
            fr: "Change immédiatement la langue de l'interface sans redémarrer. Indépendant de la langue cible ci-dessous.",
            es: "Cambia el idioma de la interfaz al instante sin reiniciar. Independiente del idioma de traducción.",
            de: "Ändert die App-Sprache sofort ohne Neustart. Unabhängig von der Zielsprache unten."
        ),
        "Gemini API Key (Google AI Studio Free Tier)": LocalizedSet(
            zh: "Gemini API Key (Google AI Studio 免费版)",
            ja: "Gemini APIキー (Google AI Studio 無料枠)",
            ko: "Gemini API 키 (Google AI Studio 무료 티어)",
            fr: "Clé API Gemini (Offre gratuite Google AI Studio)",
            es: "Gemini API Key (Plan gratuito Google AI Studio)",
            de: "Gemini API-Key (Google AI Studio Free Tier)"
        ),
        "Hide": LocalizedSet(
            zh: "隐藏",
            ja: "隠す",
            ko: "숨기기",
            fr: "Masquer",
            es: "Ocultar",
            de: "Ausblenden"
        ),
        "Show": LocalizedSet(
            zh: "显示",
            ja: "表示",
            ko: "보기",
            fr: "Afficher",
            es: "Mostrar",
            de: "Anzeigen"
        ),
        "Get Free API Key at Google AI Studio": LocalizedSet(
            zh: "前往 Google AI Studio 获取免费 API Key",
            ja: "Google AI Studio で無料APIキーを取得",
            ko: "Google AI Studio에서 무료 API 키 받기",
            fr: "Obtenir une clé API gratuite sur Google AI Studio",
            es: "Obtener API Key gratuita en Google AI Studio",
            de: "Kostenlosen API-Key bei Google AI Studio holen"
        ),
        "Supports GEMINI_API_KEY env variable": LocalizedSet(
            zh: "支持环境变量 GEMINI_API_KEY",
            ja: "環境変数 GEMINI_API_KEY にも対応",
            ko: "GEMINI_API_KEY 환경 변수 지원",
            fr: "Prend en charge la variable GEMINI_API_KEY",
            es: "Admite la variable de entorno GEMINI_API_KEY",
            de: "Unterstützt Umgebungsvariable GEMINI_API_KEY"
        ),
        "Live Translation & Summary": LocalizedSet(
            zh: "实时翻译与摘要",
            ja: "リアルタイム翻訳と要約",
            ko: "실시간 번역 및 요약",
            fr: "Traduction en direct & Résumé",
            es: "Traducción en vivo y resumen",
            de: "Live-Übersetzung & Zusammenfassung"
        ),
        "Enable live translation (turn off to transcribe & summarize from original only)": LocalizedSet(
            zh: "开启实时翻译（关闭后仅保留原文并直接根据原文生成摘要）",
            ja: "リアルタイム翻訳を有効にする（オフ時は原文記録・原文要約のみ）",
            ko: "실시간 번역 켜기 (끄면 원문 전사 및 원문 기반 요약만 실행)",
            fr: "Activer la traduction en direct (sinon transcription et résumé sur l'original)",
            es: "Activar traducción en vivo (si se apaga, solo transcribe y resume el original)",
            de: "Live-Übersetzung aktivieren (aus = nur Originaltranskript & Zusammenfassung)"
        ),
        "Target Translation Language": LocalizedSet(
            zh: "目标翻译语言",
            ja: "翻訳先の言語",
            ko: "번역 대상 언어",
            fr: "Langue cible de traduction",
            es: "Idioma de traducción",
            de: "Zielsprache der Übersetzung"
        ),
        "Defaults to Vietnamese (vi). Can be switched live during a meeting.": LocalizedSet(
            zh: "默认为越南语 (vi)，可在会议进行中随时切换。",
            ja: "初期値はベトナム語 (vi)。会議中でも切り替え可能です。",
            ko: "기본값은 베트남어(vi)이며 회의 중에도 실시간 변경 가능합니다.",
            fr: "Par défaut vietnamien (vi). Modifiable à tout moment pendant la réunion.",
            es: "Por defecto vietnamita (vi). Se puede cambiar en plena reunión.",
            de: "Standard ist Vietnamesisch (vi). Kann auch während des Meetings gewechselt werden."
        ),
        "Translation Domain": LocalizedSet(
            zh: "翻译专业领域",
            ja: "翻訳の専門分野",
            ko: "번역 전문 분야",
            fr: "Domaine de traduction",
            es: "Dominio de traducción",
            de: "Übersetzungs-Fachgebiet"
        ),
        "Choose / Search...": LocalizedSet(
            zh: "选择 / 搜索...",
            ja: "選択 / 検索...",
            ko: "선택 / 검색...",
            fr: "Choisir / Chercher...",
            es: "Elegir / Buscar...",
            de: "Wählen / Suchen..."
        ),
        "Defaults to General. Search and switch domains live even mid-meeting.": LocalizedSet(
            zh: "默认为通用领域，支持在会议中随时搜索并切换。",
            ja: "初期値は標準。会議中でも検索して切り替え可能です。",
            ko: "기본값은 일반입니다. 회의 중에도 검색하여 전환할 수 있습니다.",
            fr: "Par défaut Général. Recherchez et changez de domaine même en réunion.",
            es: "Por defecto General. Busca y cambia de sector incluso en medio de la reunión.",
            de: "Standard ist Allgemein. Auch mitten im Meeting durchsuch- und wechselbar."
        ),
        "Key-point note interval (auto-pads ±5–10s if speaking):": LocalizedSet(
            zh: "要点笔记间隔（发言中自动延展 ±5–10 秒）：",
            ja: "要点メモ間隔（発話中は ±5〜10 秒自動延長）：",
            ko: "요점 노트 주기 (발화 중에는 ±5~10초 자동 조정):",
            fr: "Intervalle des points clés (marge ±5–10 s si parole en cours) :",
            es: "Intervalo de notas clave (ajusta ±5–10 s si están hablando):",
            de: "Intervall für Kernpunkte (±5–10 s bei laufender Sprache):"
        ),
        "{0} sec": LocalizedSet(
            zh: "{0} 秒",
            ja: "{0} 秒",
            ko: "{0}초",
            fr: "{0} s",
            es: "{0} s",
            de: "{0} Sek."
        ),
        "Silence Gate (saves 20K TPM quota)": LocalizedSet(
            zh: "静音过滤 (Silence Gate - 节省 20K TPM 配额)",
            ja: "無音ゲート (20K TPM 枠を節約)",
            ko: "무음 필터 (Silence Gate - 20K TPM 절약)",
            fr: "Filtre de silence (économise le quota 20K TPM)",
            es: "Puerta de silencio (ahorra cuota 20K TPM)",
            de: "Stille-Filter (spart 20K-TPM-Kontingent)"
        ),
        "Context-Aware Translation Refiner (2-pass - Free Tier)": LocalizedSet(
            zh: "上下文译文润色（两步翻译 - 免费版）",
            ja: "文脈ベースの翻訳補正（2段階翻訳・無料枠対応）",
            ko: "문맥 기반 번역 보정 (2단계 번역 - 무료 티어)",
            fr: "Affinage contextuel de traduction (2 passes - Offre gratuite)",
            es: "Refinador contextual (2 pasadas - Plan gratuito)",
            de: "Kontext-Verfeinerung (2-Pass - Free Tier)"
        ),
        "Shows instant draft translation (<2s), then refines with meeting context once a sentence finishes.": LocalizedSet(
            zh: "先在 2 秒内显示即时初译，句末结束后自动结合上下文重新润色。",
            ja: "まず2秒以内で即時下書きを表示し、文末ごとに文脈を踏まえて高精度に補正します。",
            ko: "2초 내로 즉시 초벌 번역을 보여준 뒤 문장이 끝나면 회의 맥락에 맞게 다듬습니다.",
            fr: "Affiche une traduction instantanée (<2 s), puis l'affine selon le contexte en fin de phrase.",
            es: "Muestra traducción preliminar (<2 s) y luego la pule con el contexto al terminar la frase.",
            de: "Zeigt Sofortübersetzung (<2 s) und verfeinert sie nach Satzende mit Meeting-Kontext."
        ),
        "Appearance & Transparency (Full & Mini PiP)": LocalizedSet(
            zh: "外观与透明度 (Full & Mini PiP)",
            ja: "表示と透明度 (Full & Mini PiP)",
            ko: "화면 및 투명도 (Full & Mini PiP)",
            fr: "Apparence & Transparence (Full & Mini PiP)",
            es: "Apariencia y transparencia (Full y Mini PiP)",
            de: "Design & Transparenz (Full & Mini PiP)"
        ),
        "Show original transcript row in Mini Mode": LocalizedSet(
            zh: "在 Mini 模式中显示原文栏",
            ja: "Miniモードで原文行を表示",
            ko: "Mini 모드에서 원문 줄 표시",
            fr: "Afficher la ligne originale en mode Mini",
            es: "Mostrar fila original en modo Mini",
            de: "Originalzeile im Mini-Modus anzeigen"
        ),
        "Main Window Opacity (Full Mode):": LocalizedSet(
            zh: "主窗口不透明度 (Full Mode)：",
            ja: "メインウィンドウの不透明度 (Full)：",
            ko: "기본 창 불투명도 (Full Mode):",
            fr: "Opacité fenêtre principale (Full) :",
            es: "Opacidad de ventana principal (Full):",
            de: "Deckkraft Hauptfenster (Vollmodus):"
        ),
        "Mini PiP Window Opacity:": LocalizedSet(
            zh: "Mini 悬浮窗不透明度：",
            ja: "Mini PiP 不透明度：",
            ko: "Mini PiP 창 불투명도:",
            fr: "Opacité de la fenêtre Mini PiP :",
            es: "Opacidad de ventana Mini PiP:",
            de: "Deckkraft Mini-PiP-Fenster:"
        ),
        "Auto-Save Sessions (.md)": LocalizedSet(
            zh: "自动保存会议记录 (.md)",
            ja: "議事ログの自動保存 (.md)",
            ko: "회의 기록 자동 저장 (.md)",
            fr: "Enregistrement automatique (.md)",
            es: "Guardado automático (.md)",
            de: "Sitzungen automatisch speichern (.md)"
        ),
        "Auto-save meeting transcripts & notes (.md)": LocalizedSet(
            zh: "自动保存转录与要点 Markdown (.md)",
            ja: "文字起こしと要点を Markdown (.md) で自動保存",
            ko: "회의 전사 및 요약을 Markdown (.md)으로 자동 저장",
            fr: "Sauvegarder automatiquement les transcriptions (.md)",
            es: "Guardar automáticamente transcripciones y notas (.md)",
            de: "Transkripte und Notizen automatisch speichern (.md)"
        ),
        "Auto-saves on every summary update, every 60s, on Stop, and before app quit.": LocalizedSet(
            zh: "每次更新摘要、每隔 60 秒、点击停止以及退出应用前自动保存。",
            ja: "要約更新時・60秒ごと・停止時・アプリ終了前に自動保存します。",
            ko: "요약 갱신 시, 60초마다, 중지 시 및 앱 종료 전에 자동 저장됩니다.",
            fr: "Sauvegarde à chaque résumé, toutes les 60 s, à l'arrêt et avant de quitter.",
            es: "Se guarda con cada resumen, cada 60 s, al detener y al salir de la app.",
            de: "Speichert nach jeder Zusammenfassung, alle 60 s, beim Stoppen und vor dem Beenden."
        ),
        "Save folder:": LocalizedSet(
            zh: "保存目录：",
            ja: "保存先フォルダ：",
            ko: "저장 폴더:",
            fr: "Dossier d'enregistrement :",
            es: "Carpeta de guardado:",
            de: "Speicherordner:"
        ),
        "Choose Folder...": LocalizedSet(
            zh: "选择文件夹...",
            ja: "フォルダを選択...",
            ko: "폴더 선택...",
            fr: "Choisir dossier...",
            es: "Elegir carpeta...",
            de: "Ordner wählen..."
        ),
        "Open Folder": LocalizedSet(
            zh: "打开文件夹",
            ja: "フォルダを開く",
            ko: "폴더 열기",
            fr: "Ouvrir le dossier",
            es: "Abrir carpeta",
            de: "Ordner öffnen"
        ),
        "Glossary / Meeting Context (Optional)": LocalizedSet(
            zh: "术语表 / 会议背景（可选）",
            ja: "用語集 / 会議コンテキスト（任意）",
            ko: "용어집 / 회의 배경 정보 (선택 사항)",
            fr: "Glossaire / Contexte de réunion (Optionnel)",
            es: "Glosario / Contexto de reunión (Opcional)",
            de: "Glossar / Meeting-Kontext (Optional)"
        ),
        "Paste project names, speakers, acronyms, or domain terms for higher accuracy:": LocalizedSet(
            zh: "粘贴项目名称、参会人、缩写或专业术语以提高准确度：",
            ja: "プロジェクト名、メンバー名、略語、専門用語を入力すると翻訳精度が向上します：",
            ko: "프로젝트명, 참석자, 약어 또는 전문 용어를 붙여넣으면 정확도가 높아집니다:",
            fr: "Collez noms de projets, participants, sigles ou termes métier pour plus de précision :",
            es: "Pega nombres de proyectos, participantes, siglas o términos técnicos para mayor precisión:",
            de: "Projektnamen, Namen, Kürzel oder Fachbegriffe für höhere Genauigkeit einfügen:"
        ),
        "AI Models": LocalizedSet(
            zh: "AI 模型",
            ja: "AI モデル",
            ko: "AI 모델",
            fr: "Modèles IA",
            es: "Modelos de IA",
            de: "KI-Modelle"
        ),
        "Translate Model": LocalizedSet(
            zh: "翻译模型",
            ja: "翻訳モデル",
            ko: "번역 모델",
            fr: "Modèle de traduction",
            es: "Modelo de traducción",
            de: "Übersetzungsmodell"
        ),
        "Summary & Refiner Model": LocalizedSet(
            zh: "摘要与润色模型",
            ja: "要約・補正モデル",
            ko: "요약 및 보정 모델",
            fr: "Modèle Résumé & Affinage",
            es: "Modelo Resumen y Refinador",
            de: "Zusammenfassungs-Modell"
        ),
        "Custom Model ID...": LocalizedSet(
            zh: "自定义模型 ID...",
            ja: "カスタムモデル ID...",
            ko: "사용자 지정 모델 ID...",
            fr: "ID de modèle personnalisé...",
            es: "ID de modelo personalizado...",
            de: "Eigene Modell-ID..."
        ),
        "Reset Defaults": LocalizedSet(
            zh: "恢复默认",
            ja: "初期設定に戻す",
            ko: "기본값 재설정",
            fr: "Réinitialiser",
            es: "Restablecer",
            de: "Zurücksetzen"
        ),
        "Advanced (Model IDs)": LocalizedSet(
            zh: "高级 (Model IDs)",
            ja: "詳細設定 (モデル ID)",
            ko: "고급 설정 (모델 ID)",
            fr: "Avancé (IDs des modèles)",
            es: "Avanzado (IDs de modelo)",
            de: "Erweitert (Modell-IDs)"
        ),
        "Minutes Model (MoM)": LocalizedSet(
            zh: "会议纪要模型 (MoM)",
            ja: "議事録モデル (MoM)",
            ko: "회의록 모델 (MoM)",
            fr: "Modèle Compte rendu (MoM)",
            es: "Modelo de Acta (MoM)",
            de: "Protokoll-Modell (MoM)"
        ),
        "Automatic retry & fallback: gemini-3.8-flash → gemma-4-31b-it": LocalizedSet(
            zh: "自动重试与备用切换：gemini-3.8-flash → gemma-4-31b-it",
            ja: "自動リトライ＆フォールバック：gemini-3.8-flash → gemma-4-31b-it",
            ko: "자동 재시도 및 대체 전환: gemini-3.8-flash → gemma-4-31b-it",
            fr: "Nouvel essai & secours auto : gemini-3.8-flash → gemma-4-31b-it",
            es: "Reintento y respaldo automático: gemini-3.8-flash → gemma-4-31b-it",
            de: "Automatischer Wiederholungsversuch & Fallback: gemini-3.8-flash → gemma-4-31b-it"
        ),
        "Privacy & Window Behavior Notes": LocalizedSet(
            zh: "隐私与窗口说明",
            ja: "プライバシーとウィンドウ動作",
            ko: "개인정보 및 창 동작 안내",
            fr: "Confidentialité et comportement des fenêtres",
            es: "Privacidad y comportamiento de la ventana",
            de: "Datenschutz & Fensterverhalten"
        ),
        "• On the Google AI Studio free tier, sent audio/transcript data may be used by Google to improve models. This app never writes raw audio to disk; it only saves Markdown transcripts/notes (.md) when Auto-save is enabled.\n• When \"Hide from screen share\" is enabled, the window is hidden from Meet/Zoom screen sharing and macOS screenshots.": LocalizedSet(
            zh: "• 在 Google AI Studio 免费版下，上传的音频/文本可能被 Google 用于改进模型。本应用不会将录音写入硬盘，仅在开启 Auto-save 时保存文字记录 (.md)。\n• 开启“共享屏幕时隐藏”后，窗口将同时对 Meet/Zoom 屏幕共享及 macOS 截图隐藏。",
            ja: "・Google AI Studio 無料枠では送信した音声・文字データがモデル改善に利用される場合があります。本アプリは音声ファイルをディスクに保存せず、自動保存有効時のみテキスト (.md) を保存します。\n・「画面共有から隠す」をオンにすると、Meet/Zoom 共有や macOS スクリーンショットから非表示になります。",
            ko: "• Google AI Studio 무료 등급에서는 전송된 오디오/텍스트가 모델 개선에 사용될 수 있습니다. 이 앱은 녹음 파일을 저장하지 않으며 자동 저장이 켜진 경우 텍스트 기록(.md)만 저장합니다.\n• \"화면 공유에서 숨기기\"를 켜면 Meet/Zoom 화면 공유와 macOS 스크린샷에서 창이 숨겨집니다.",
            fr: "• Avec l'offre gratuite Google AI Studio, les données envoyées peuvent servir à améliorer les modèles. L'app n'enregistre jamais d'audio sur disque, uniquement le texte (.md) si la sauvegarde auto est activée.\n• Lorsque \"Masquer du partage d'écran\" est activé, la fenêtre est invisible dans Meet/Zoom et les captures macOS.",
            es: "• En el plan gratuito de Google AI Studio, los datos enviados pueden ser usados por Google para mejorar sus modelos. La app no guarda audio en disco, solo texto (.md) si está activo el guardado automático.\n• Al activar \"Ocultar de pantalla compartida\", la ventana se oculta en Meet/Zoom y capturas de macOS.",
            de: "• Im kostenlosen Google AI Studio Tarif können gesendete Daten zur Modellverbesserung verwendet werden. Die App speichert kein Audio lokal, nur Markdown-Text (.md) bei aktivem Auto-Save.\n• Bei aktiviertem „Bei Bildschirmfreigabe ausblenden“ bleibt das Fenster in Meet/Zoom und macOS-Screenshots unsichtbar."
        ),

        // MARK: - Domain Picker Popover & Categories
        "Default": LocalizedSet(
            zh: "默认",
            ja: "標準",
            ko: "기본",
            fr: "Défaut",
            es: "Por defecto",
            de: "Standard"
        ),
        "Search domain (IT, finance, ERP, healthcare...)": LocalizedSet(
            zh: "搜索专业领域 (IT、金融、ERP、医疗...)",
            ja: "分野を検索 (IT、金融、ERP、医療...)",
            ko: "분야 검색 (IT, 금융, ERP, 의료...)",
            fr: "Rechercher un domaine (IT, finance, ERP, santé...)",
            es: "Buscar sector (TI, finanzas, ERP, salud...)",
            de: "Fachgebiet suchen (IT, Finanzen, ERP, Medizin...)"
        ),
        "Clear search query": LocalizedSet(
            zh: "清除搜索",
            ja: "検索をクリア",
            ko: "검색어 지우기",
            fr: "Effacer la recherche",
            es: "Borrar búsqueda",
            de: "Suche leeren"
        ),
        "No matching domain found": LocalizedSet(
            zh: "未找到匹配的专业领域",
            ja: "一致する分野が見つかりません",
            ko: "일치하는 전문 분야가 없습니다",
            fr: "Aucun domaine correspondant",
            es: "No se encontró ningún sector",
            de: "Kein passendes Fachgebiet gefunden"
        ),
        "Use General Mode": LocalizedSet(
            zh: "使用通用模式",
            ja: "標準モードを使用",
            ko: "일반 모드 사용",
            fr: "Mode Général",
            es: "Usar modo General",
            de: "Allgemeinmodus nutzen"
        ),
        "{0} matching domains": LocalizedSet(
            zh: "找到 {0} 个匹配领域",
            ja: "{0} 件の分野が一致",
            ko: "일치하는 분야 {0}개",
            fr: "{0} domaines correspondants",
            es: "{0} sectores coincidentes",
            de: "{0} passende Fachgebiete"
        ),
        "Technology & Engineering": LocalizedSet(
            zh: "技术与工程",
            ja: "テクノロジー・工学",
            ko: "기술 및 엔지니어링",
            fr: "Technologie & Ingénierie",
            es: "Tecnología e Ingeniería",
            de: "Technik & Engineering"
        ),
        "Business & Finance": LocalizedSet(
            zh: "商业与金融",
            ja: "ビジネス・金融",
            ko: "비즈니스 및 금융",
            fr: "Affaires & Finance",
            es: "Negocios y Finanzas",
            de: "Wirtschaft & Finanzen"
        ),
        "Operations & Supply Chain": LocalizedSet(
            zh: "运营与供应链",
            ja: "オペレーション・SCM",
            ko: "운영 및 공급망",
            fr: "Opérations & Logistique",
            es: "Operaciones y Logística",
            de: "Betrieb & Lieferkette"
        ),
        "Specialized & Services": LocalizedSet(
            zh: "专业服务行业",
            ja: "専門・サービス分野",
            ko: "전문 및 서비스",
            fr: "Secteurs spécialisés",
            es: "Sectores especializados",
            de: "Fachdienste & Branchen"
        ),

        // MARK: - Domain Names (26)
        "General (Default)": LocalizedSet(
            zh: "通用（默认）",
            ja: "一般（標準）",
            ko: "일반 (기본값)",
            fr: "Général (Défaut)",
            es: "General (Por defecto)",
            de: "Allgemein (Standard)"
        ),
        "Software Engineering & Information Technology": LocalizedSet(
            zh: "软件工程与信息技术",
            ja: "ソフトウェア開発・IT",
            ko: "소프트웨어 및 IT",
            fr: "Génie logiciel & Informatique",
            es: "Ingeniería de Software y TI",
            de: "Softwareentwicklung & IT"
        ),
        "IT / Dev": LocalizedSet(
            zh: "IT / 开发",
            ja: "IT / 開発",
            ko: "IT / 개발",
            fr: "IT / Dev",
            es: "TI / Dev",
            de: "IT / Dev"
        ),
        "Artificial Intelligence, Machine Learning & Data Analytics": LocalizedSet(
            zh: "人工智能、机器学习与数据分析",
            ja: "AI・機械学習・データ分析",
            ko: "AI·머신러닝·데이터 분석",
            fr: "IA, Machine Learning & Données",
            es: "IA, Machine Learning y Datos",
            de: "KI, Machine Learning & Daten"
        ),
        "AI & Data": LocalizedSet(
            zh: "AI 与数据",
            ja: "AI・データ",
            ko: "AI·데이터",
            fr: "IA & Data",
            es: "IA y Datos",
            de: "KI & Daten"
        ),
        "Cloud Computing, DevOps & SRE Infrastructure": LocalizedSet(
            zh: "云计算、DevOps 与 SRE 架构",
            ja: "クラウド・DevOps・SRE基盤",
            ko: "클라우드·DevOps·SRE 인프라",
            fr: "Cloud, DevOps & Infrastructure SRE",
            es: "Nube, DevOps e Infraestructura",
            de: "Cloud, DevOps & SRE"
        ),
        "Cloud / DevOps": LocalizedSet(
            zh: "云 / DevOps",
            ja: "Cloud / DevOps",
            ko: "클라우드",
            fr: "Cloud",
            es: "Cloud / DevOps",
            de: "Cloud / DevOps"
        ),
        "Cybersecurity & Information Security": LocalizedSet(
            zh: "网络安全与信息安全",
            ja: "サイバーセキュリティ・情報セキュリティ",
            ko: "사이버 보안 및 정보 보안",
            fr: "Cybersécurité & Sécurité SI",
            es: "Ciberseguridad",
            de: "Cybersicherheit & InfoSec"
        ),
        "Security": LocalizedSet(
            zh: "安全",
            ja: "セキュリティ",
            ko: "보안",
            fr: "Sécurité",
            es: "Seguridad",
            de: "Sicherheit"
        ),
        "Enterprise Resource Planning, SAP & Enterprise Systems": LocalizedSet(
            zh: "ERP、SAP 与企业管理系统",
            ja: "ERP・SAP・基幹システム",
            ko: "ERP·SAP 및 기업 시스템",
            fr: "ERP, SAP & Systèmes d'entreprise",
            es: "ERP, SAP y Sistemas",
            de: "ERP, SAP & Unternehmenssysteme"
        ),
        "ERP / SAP": LocalizedSet(
            zh: "ERP / SAP",
            ja: "ERP / SAP",
            ko: "ERP / SAP",
            fr: "ERP / SAP",
            es: "ERP / SAP",
            de: "ERP / SAP"
        ),
        "Product Management & UX/UI Design": LocalizedSet(
            zh: "产品管理与 UX/UI 设计",
            ja: "プロダクト管理・UX/UIデザイン",
            ko: "제품 관리 및 UX/UI 디자인",
            fr: "Produit & Design UX/UI",
            es: "Producto y Diseño UX/UI",
            de: "Produkt & UX/UI-Design"
        ),
        "Product / UX": LocalizedSet(
            zh: "产品 / UX",
            ja: "Product / UX",
            ko: "제품 / UX",
            fr: "Produit / UX",
            es: "Producto / UX",
            de: "Produkt / UX"
        ),
        "Telecommunications & Networking": LocalizedSet(
            zh: "电信与网络工程",
            ja: "電気通信・ネットワーク",
            ko: "통신 및 네트워크",
            fr: "Télécommunications & Réseaux",
            es: "Telecomunicaciones y Redes",
            de: "Telekommunikation & Netze"
        ),
        "Telecom": LocalizedSet(
            zh: "电信网络",
            ja: "通信",
            ko: "통신",
            fr: "Télécom",
            es: "Telecom",
            de: "Telekom"
        ),
        "Finance, Banking & Accounting": LocalizedSet(
            zh: "金融、银行与财务会计",
            ja: "金融・銀行・会計",
            ko: "금융·은행·회계",
            fr: "Finance, Banque & Comptabilité",
            es: "Finanzas, Banca y Contabilidad",
            de: "Finanzen, Banken & Buchhaltung"
        ),
        "Finance": LocalizedSet(
            zh: "金融财务",
            ja: "金融",
            ko: "금융",
            fr: "Finance",
            es: "Finanzas",
            de: "Finanzen"
        ),
        "Capital Markets, Venture Capital & Web3": LocalizedSet(
            zh: "资本市场、风险投资与 Web3",
            ja: "資本市場・VC・Web3",
            ko: "자본시장·벤처투자·Web3",
            fr: "Marchés, Capital-risque & Web3",
            es: "Capital de Riesgo y Web3",
            de: "Kapitalmärkte, VC & Web3"
        ),
        "VC / Web3": LocalizedSet(
            zh: "投资 / Web3",
            ja: "VC / Web3",
            ko: "투자 / Web3",
            fr: "VC / Web3",
            es: "VC / Web3",
            de: "VC / Web3"
        ),
        "Insurance, Underwriting & Risk Management": LocalizedSet(
            zh: "保险、核保与风险管理",
            ja: "保険・引受・リスク管理",
            ko: "보험·언더라이팅·리스크 관리",
            fr: "Assurance & Gestion des risques",
            es: "Seguros y Riesgos",
            de: "Versicherung & Risikomanagement"
        ),
        "Insurance": LocalizedSet(
            zh: "保险",
            ja: "保険",
            ko: "보험",
            fr: "Assurance",
            es: "Seguros",
            de: "Versicherung"
        ),
        "Marketing, Branding & Growth": LocalizedSet(
            zh: "市场营销、品牌与增长",
            ja: "マーケティング・ブランド・グロース",
            ko: "마케팅·브랜딩·그로스",
            fr: "Marketing, Marque & Croissance",
            es: "Marketing, Marca y Crecimiento",
            de: "Marketing, Marke & Wachstum"
        ),
        "Marketing": LocalizedSet(
            zh: "市场营销",
            ja: "マーケティング",
            ko: "마케팅",
            fr: "Marketing",
            es: "Marketing",
            de: "Marketing"
        ),
        "B2B Sales, Partnerships & Account Management": LocalizedSet(
            zh: "B2B 销售、合作与客户管理",
            ja: "B2B営業・パートナーシップ",
            ko: "B2B 영업 및 파트너십",
            fr: "Ventes B2B & Partenariats",
            es: "Ventas B2B y Alianzas",
            de: "B2B-Vertrieb & Partner"
        ),
        "B2B Sales": LocalizedSet(
            zh: "B2B 销售",
            ja: "B2B営業",
            ko: "B2B 영업",
            fr: "Ventes B2B",
            es: "Ventas B2B",
            de: "B2B-Vertrieb"
        ),
        "E-commerce & Omnichannel Retail": LocalizedSet(
            zh: "电子商务与全渠道零售",
            ja: "EC・オムニチャネル小売",
            ko: "이커머스 및 옴니채널 유통",
            fr: "E-commerce & Retail",
            es: "E-commerce y Retail",
            de: "E-Commerce & Handel"
        ),
        "E-commerce": LocalizedSet(
            zh: "电商零售",
            ja: "EC・小売",
            ko: "이커머스",
            fr: "E-commerce",
            es: "E-commerce",
            de: "E-Commerce"
        ),
        "Logistics, Freight & Supply Chain Management": LocalizedSet(
            zh: "物流、货运与供应链管理",
            ja: "物流・貨物・サプライチェーン",
            ko: "물류·운송·공급망 관리",
            fr: "Logistique, Fret & Supply Chain",
            es: "Logística y Cadena de Suministro",
            de: "Logistik, Fracht & Lieferkette"
        ),
        "Logistics": LocalizedSet(
            zh: "物流供应链",
            ja: "物流・SCM",
            ko: "물류·SCM",
            fr: "Logistique",
            es: "Logística",
            de: "Logistik"
        ),
        "Manufacturing, Industrial Operations & IoT": LocalizedSet(
            zh: "智能制造、工业运营与物联网",
            ja: "製造業・工場運営・IoT",
            ko: "제조·산업 운영 및 IoT",
            fr: "Industrie, Production & IoT",
            es: "Manufactura e IoT Industrial",
            de: "Fertigung, Industrie & IoT"
        ),
        "Manufacturing": LocalizedSet(
            zh: "工业制造",
            ja: "製造業",
            ko: "제조업",
            fr: "Industrie",
            es: "Manufactura",
            de: "Fertigung"
        ),
        "Automotive, Aviation & Mechanical Engineering": LocalizedSet(
            zh: "汽车、航空与机械工程",
            ja: "自動車・航空・機械工学",
            ko: "자동차·항공 및 기계공학",
            fr: "Automobile, Aéronautique & Mécanique",
            es: "Automoción, Aviación y Mecánica",
            de: "Automobil, Luftfahrt & Maschinenbau"
        ),
        "Auto / Aero": LocalizedSet(
            zh: "汽车 / 航空",
            ja: "自動車・航空",
            ko: "자동차·항공",
            fr: "Auto / Aéro",
            es: "Auto / Aero",
            de: "Auto / Luftfahrt"
        ),
        "Energy, Renewables & ESG Sustainability": LocalizedSet(
            zh: "能源、可再生能源与 ESG 可持续发展",
            ja: "エネルギー・再エネ・ESG",
            ko: "에너지·신재생 및 ESG",
            fr: "Énergie, Renouvelables & ESG",
            es: "Energía, Renovables y ESG",
            de: "Energie, Erneuerbare & ESG"
        ),
        "Energy / ESG": LocalizedSet(
            zh: "能源 / ESG",
            ja: "エネルギー",
            ko: "에너지·ESG",
            fr: "Énergie / ESG",
            es: "Energía / ESG",
            de: "Energie / ESG"
        ),
        "Legal, Contracts & Regulatory Compliance": LocalizedSet(
            zh: "法律、合同与合规监管",
            ja: "法務・契約・コンプライアンス",
            ko: "법무·계약 및 규정 준수",
            fr: "Juridique, Contrats & Conformité",
            es: "Legal, Contratos y Cumplimiento",
            de: "Recht, Verträge & Compliance"
        ),
        "Legal": LocalizedSet(
            zh: "法律合规",
            ja: "法務",
            ko: "법무",
            fr: "Juridique",
            es: "Legal",
            de: "Recht"
        ),
        "Healthcare, Clinical Medicine & Pharmaceuticals": LocalizedSet(
            zh: "医疗健康、临床医学与制药",
            ja: "医療・臨床医学・製薬",
            ko: "의료·임상 및 제약",
            fr: "Santé, Médecine & Pharmacie",
            es: "Salud, Medicina y Farmacia",
            de: "Gesundheit, Medizin & Pharma"
        ),
        "Healthcare": LocalizedSet(
            zh: "医疗健康",
            ja: "医療",
            ko: "의료",
            fr: "Santé",
            es: "Salud",
            de: "Gesundheit"
        ),
        "Construction, Architecture & Real Estate": LocalizedSet(
            zh: "建筑、设计与房地产",
            ja: "建設・建築・不動産",
            ko: "건설·건축 및 부동산",
            fr: "Construction, Architecture & Immobilier",
            es: "Construcción e Inmobiliaria",
            de: "Bau, Architektur & Immobilien"
        ),
        "Real Estate": LocalizedSet(
            zh: "建筑地产",
            ja: "建築・不動産",
            ko: "건설·부동산",
            fr: "Immobilier",
            es: "Inmobiliaria",
            de: "Immobilien"
        ),
        "Human Resources, Talent Acquisition & L&D": LocalizedSet(
            zh: "人力资源、招聘与培训发展",
            ja: "人事・採用・人材育成",
            ko: "인사·채용 및 교육개발",
            fr: "RH, Recrutement & Formation",
            es: "RR. HH., Talento y Formación",
            de: "HR, Recruiting & Weiterbildung"
        ),
        "HR / Talent": LocalizedSet(
            zh: "人力资源",
            ja: "人事・採用",
            ko: "인사·HR",
            fr: "RH / Talents",
            es: "RR. HH.",
            de: "HR / Talent"
        ),
        "Education, EdTech & Academic Research": LocalizedSet(
            zh: "教育、教育科技与学术研究",
            ja: "教育・EdTech・学術研究",
            ko: "교육·에듀테크 및 학술 연구",
            fr: "Éducation, EdTech & Recherche",
            es: "Educación, EdTech e Investigación",
            de: "Bildung, EdTech & Forschung"
        ),
        "Education": LocalizedSet(
            zh: "教育科研",
            ja: "教育",
            ko: "교육",
            fr: "Éducation",
            es: "Educación",
            de: "Bildung"
        ),
        "Gaming, Entertainment & Digital Media": LocalizedSet(
            zh: "游戏、娱乐与数字媒体",
            ja: "ゲーム・エンタメ・メディア",
            ko: "게임·엔터 및 디지털 미디어",
            fr: "Jeux vidéo, Divertissement & Médias",
            es: "Videojuegos y Medios Digitales",
            de: "Gaming, Medien & Entertainment"
        ),
        "Gaming / Media": LocalizedSet(
            zh: "游戏传媒",
            ja: "ゲーム・メディア",
            ko: "게임·미디어",
            fr: "Jeux / Médias",
            es: "Gaming / Medios",
            de: "Gaming / Medien"
        ),
        "Hospitality, Travel & Food & Beverage": LocalizedSet(
            zh: "酒店、旅游与餐饮",
            ja: "ホテル・観光・外食産業",
            ko: "호텔·여행 및 식음료",
            fr: "Hôtellerie, Tourisme & Restauration",
            es: "Hostelería, Turismo y Gastronomía",
            de: "Hotellerie, Tourismus & Gastronomie"
        ),
        "Hospitality": LocalizedSet(
            zh: "文旅餐饮",
            ja: "観光・飲食",
            ko: "관광·외식",
            fr: "Hôtellerie",
            es: "Turismo",
            de: "Tourismus"
        ),
        "Agriculture, AgTech & Food Processing": LocalizedSet(
            zh: "农业、农业科技与食品加工",
            ja: "農業・アグリテック・食品加工",
            ko: "농업·애그테크 및 식품 가공",
            fr: "Agriculture, AgTech & Agroalimentaire",
            es: "Agricultura, AgTech y Alimentación",
            de: "Landwirtschaft, AgTech & Lebensmittel"
        ),
        "Agriculture": LocalizedSet(
            zh: "农业食品",
            ja: "農業・食品",
            ko: "농업·식품",
            fr: "Agriculture",
            es: "Agricultura",
            de: "Landwirtschaft"
        ),

        // MARK: - Meeting Minutes Sheet & ViewModel Flows
        "Preview": LocalizedSet(
            zh: "预览",
            ja: "プレビュー",
            ko: "미리보기",
            fr: "Aperçu",
            es: "Vista previa",
            de: "Vorschau"
        ),
        "History · {0} · {1}": LocalizedSet(
            zh: "历史记录 · {0} · {1}",
            ja: "履歴 · {0} · {1}",
            ko: "기록 · {0} · {1}",
            fr: "Historique · {0} · {1}",
            es: "Historial · {0} · {1}",
            de: "Verlauf · {0} · {1}"
        ),
        "Current Session ({0} notes)": LocalizedSet(
            zh: "当前会话 ({0} 条笔记)",
            ja: "現在のセッション ({0} 件のメモ)",
            ko: "현재 세션 ({0}개 노트)",
            fr: "Session actuelle ({0} notes)",
            es: "Sesión actual ({0} notas)",
            de: "Aktuelle Sitzung ({0} Notizen)"
        ),
        "Current Session (Empty)": LocalizedSet(
            zh: "当前会话 (空)",
            ja: "現在のセッション (空)",
            ko: "현재 세션 (비어 있음)",
            fr: "Session actuelle (Vide)",
            es: "Sesión actual (Vacía)",
            de: "Aktuelle Sitzung (Leer)"
        ),
        "Meeting Minutes (MoM)": LocalizedSet(
            zh: "会议纪要 (MoM)",
            ja: "議事録 (MoM)",
            ko: "회의록 (MoM)",
            fr: "Compte rendu (MoM)",
            es: "Acta de reunión (MoM)",
            de: "Sitzungsprotokoll (MoM)"
        ),
        "View mode": LocalizedSet(
            zh: "显示模式",
            ja: "表示モード",
            ko: "보기 모드",
            fr: "Mode d'affichage",
            es: "Modo de vista",
            de: "Ansichtsmodus"
        ),
        "Close": LocalizedSet(
            zh: "关闭",
            ja: "閉じる",
            ko: "닫기",
            fr: "Fermer",
            es: "Cerrar",
            de: "Schließen"
        ),
        "Source:": LocalizedSet(
            zh: "数据源：",
            ja: "ソース：",
            ko: "데이터 소스:",
            fr: "Source :",
            es: "Fuente:",
            de: "Quelle:"
        ),
        "Current Session ({0} notes · {1} lines)": LocalizedSet(
            zh: "当前会话 ({0} 条笔记 · {1} 句)",
            ja: "現在のセッション ({0} メモ · {1} 文)",
            ko: "현재 세션 (노트 {0}개 · {1}문장)",
            fr: "Session actuelle ({0} notes · {1} lignes)",
            es: "Sesión actual ({0} notas · {1} líneas)",
            de: "Aktuelle Sitzung ({0} Notizen · {1} Zeilen)"
        ),
        "No history in Auto-Save folder yet": LocalizedSet(
            zh: "自动保存文件夹中暂无历史记录",
            ja: "自動保存フォルダに履歴がありません",
            ko: "자동 저장 폴더에 기록이 없습니다",
            fr: "Aucun historique dans le dossier de sauvegarde",
            es: "Aún no hay historial en la carpeta guardada",
            de: "Noch kein Verlauf im Auto-Save-Ordner"
        ),
        "Saved History ({0})": LocalizedSet(
            zh: "已保存历史 ({0})",
            ja: "保存済み履歴 ({0})",
            ko: "저장된 기록 ({0})",
            fr: "Historique enregistré ({0})",
            es: "Historial guardado ({0})",
            de: "Gespeicherter Verlauf ({0})"
        ),
        " · Has MoM": LocalizedSet(
            zh: " · 已有纪要",
            ja: " · 議事録あり",
            ko: " · 회의록 있음",
            fr: " · Compte rendu prêt",
            es: " · Con acta",
            de: " · Mit Protokoll"
        ),
        "{0} notes · {1} lines": LocalizedSet(
            zh: "{0} 条笔记 · {1} 句",
            ja: "{0} メモ · {1} 文",
            ko: "노트 {0}개 · {1}문장",
            fr: "{0} notes · {1} lignes",
            es: "{0} notas · {1} líneas",
            de: "{0} Notizen · {1} Zeilen"
        ),
        "Has MoM": LocalizedSet(
            zh: "已有纪要",
            ja: "議事録あり",
            ko: "회의록 있음",
            fr: "Déjà généré",
            es: "Ya generada",
            de: "Vorhanden"
        ),
        "Rescan saved meeting history folder": LocalizedSet(
            zh: "重新扫描会议历史文件夹",
            ja: "履歴フォルダを再スキャン",
            ko: "저장된 회의 기록 폴더 다시 스캔",
            fr: "Actualiser le dossier d'historique",
            es: "Volver a escanear carpeta de historial",
            de: "Verlaufsordner neu einlesen"
        ),
        "Choose .md...": LocalizedSet(
            zh: "选择 .md...",
            ja: ".mdを選択...",
            ko: ".md 선택...",
            fr: "Choisir .md...",
            es: "Elegir .md...",
            de: ".md wählen..."
        ),
        "Open a meeting .md history file from disk": LocalizedSet(
            zh: "从本地打开会议 .md 历史文件",
            ja: "ディスクから会議の .md 履歴ファイルを開く",
            ko: "디스크에서 회의 .md 기록 파일 열기",
            fr: "Ouvrir un fichier .md d'historique depuis le disque",
            es: "Abrir un archivo .md de historial desde el disco",
            de: "Verlaufsdatei (.md) von Festplatte öffnen"
        ),
        "Meeting Title / Topic (optional)": LocalizedSet(
            zh: "会议名称 / 主题（可选）",
            ja: "会議名 / 議題（任意）",
            ko: "회의 제목 / 주제 (선택)",
            fr: "Titre / Sujet de réunion (optionnel)",
            es: "Título / Tema de reunión (opcional)",
            de: "Meeting-Titel / Thema (optional)"
        ),
        "e.g. Q4 API Gateway Migration Sync": LocalizedSet(
            zh: "例：Q4 API 网关迁移进度评审",
            ja: "例：Q4 APIゲートウェイ移行レビュー",
            ko: "예: Q4 API 게이트웨이 마이그레이션 리뷰",
            fr: "ex. Revue migration API Gateway Q4",
            es: "ej. Revisión migración API Gateway Q4",
            de: "z. B. Q4 API-Gateway-Migration Sync"
        ),
        "Attendees (optional)": LocalizedSet(
            zh: "参会人员（可选）",
            ja: "参加者（任意）",
            ko: "참석자 (선택)",
            fr: "Participants (optionnel)",
            es: "Asistentes (opcional)",
            de: "Teilnehmer (optional)"
        ),
        "e.g. Quang, Mobile Team, Partner A": LocalizedSet(
            zh: "例：Quang、移动端团队、合作伙伴 A",
            ja: "例：Quang、モバイルチーム、Partner A",
            ko: "예: Quang, 모바일 팀, Partner A",
            fr: "ex. Quang, Équipe Mobile, Partenaire A",
            es: "ej. Quang, Equipo Móvil, Socio A",
            de: "z. B. Quang, Mobile-Team, Partner A"
        ),
        "Generate": LocalizedSet(
            zh: "生成纪要",
            ja: "議事録作成",
            ko: "회의록 생성",
            fr: "Générer",
            es: "Generar",
            de: "Erstellen"
        ),
        "Regenerate": LocalizedSet(
            zh: "重新生成",
            ja: "再生成",
            ko: "다시 생성",
            fr: "Regénérer",
            es: "Regenerar",
            de: "Neu erstellen"
        ),
        "Generating meeting minutes with {0}...": LocalizedSet(
            zh: "正在使用 {0} 生成会议纪要...",
            ja: "{0} で議事録を作成中...",
            ko: "{0}로 회의록을 생성하는 중...",
            fr: "Génération du compte rendu avec {0}...",
            es: "Generando acta de reunión con {0}...",
            de: "Erstelle Sitzungsprotokoll mit {0}..."
        ),
        "Auto retry & fallback: Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\nYou can close this sheet — the app will notify you as soon as it's ready.": LocalizedSet(
            zh: "自动重试与备用切换：Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B。\n您可以先关闭此窗口，完成后应用会自动发送通知。",
            ja: "自動リトライ＆切替：Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B。\nこの画面を閉じても、完了時に通知でお知らせします。",
            ko: "자동 재시도 및 전환: Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\n창을 닫으셔도 완료되면 알림으로 안내해 드립니다.",
            fr: "Nouvel essai & secours auto : Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\nVous pouvez fermer cette fenêtre — une notification vous avertira dès la fin.",
            es: "Reintento y respaldo automático: Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\nPuedes cerrar esta vista — te avisaremos en cuanto esté lista.",
            de: "Auto-Retry & Fallback: Gemini 4 Hydrogen → Gemini 3.8 Flash → Gemma 4 31B.\nSie können dieses Fenster schließen — eine Benachrichtigung erscheint bei Fertigstellung."
        ),
        "History from {0}": LocalizedSet(
            zh: "历史会话 {0}",
            ja: "履歴 {0}",
            ko: "회의 기록 {0}",
            fr: "Historique du {0}",
            es: "Historial del {0}",
            de: "Verlauf vom {0}"
        ),
        "Generate Minutes from History": LocalizedSet(
            zh: "从此历史生成纪要",
            ja: "この履歴から議事録を作成",
            ko: "이 기록에서 회의록 생성",
            fr: "Générer depuis cet historique",
            es: "Generar acta desde este historial",
            de: "Protokoll aus diesem Verlauf erstellen"
        ),
        "Generate Structured Meeting Minutes (MoM)": LocalizedSet(
            zh: "生成标准格式会议纪要 (MoM)",
            ja: "構造化議事録 (MoM) を作成",
            ko: "표준 형식 회의록(MoM) 생성",
            fr: "Générer un compte rendu structuré (MoM)",
            es: "Generar acta de reunión estructurada (MoM)",
            de: "Strukturiertes Sitzungsprotokoll (MoM) erstellen"
        ),
        "Uses {0} to synthesize key topics, decisions & action items into Word (.docx), PDF (.pdf), or Markdown (.md).": LocalizedSet(
            zh: "使用 {0} 按主题归纳结论与待办事项，支持导出为 Word (.docx)、PDF (.pdf) 或 Markdown (.md)。",
            ja: "{0} を使って議題・決定事項・アクション項目を整理し、Word (.docx) / PDF (.pdf) / Markdown (.md) に書き出します。",
            ko: "{0}를 사용하여 안건·결정사항·실행 항목을 정리하고 Word(.docx), PDF(.pdf), Markdown(.md)으로 내보냅니다.",
            fr: "Utilise {0} pour structurer décisions et actions vers Word (.docx), PDF (.pdf) ou Markdown (.md).",
            es: "Usa {0} para sintetizar temas, decisiones y tareas en Word (.docx), PDF (.pdf) o Markdown (.md).",
            de: "Nutzt {0}, um Themen, Beschlüsse und Aufgaben als Word (.docx), PDF (.pdf) oder Markdown (.md) auszugeben."
        ),
        "Current session is empty. Choose a past meeting from the Source dropdown above or open an .md file.": LocalizedSet(
            zh: "当前会话暂无内容。请从上方“数据源”下拉菜单选择历史记录，或打开 .md 文件。",
            ja: "現在のセッションは空です。上の「ソース」メニューから過去の履歴を選ぶか、.md ファイルを開いてください。",
            ko: "현재 세션이 비어 있습니다. 위 소스 메뉴에서 지난 기록을 선택하거나 .md 파일을 여세요.",
            fr: "La session actuelle est vide. Choisissez un historique ci-dessus ou ouvrez un fichier .md.",
            es: "La sesión actual está vacía. Elige una reunión pasada arriba o abre un archivo .md.",
            de: "Die aktuelle Sitzung ist leer. Wählen Sie oben einen Verlauf aus oder öffnen Sie eine .md-Datei."
        ),
        "Generate Now": LocalizedSet(
            zh: "立即生成",
            ja: "今すぐ作成",
            ko: "지금 생성",
            fr: "Générer maintenant",
            es: "Generar ahora",
            de: "Jetzt erstellen"
        ),
        "Choose .md File...": LocalizedSet(
            zh: "从本地选择 .md 文件...",
            ja: "PCから .md ファイルを選択...",
            ko: "컴퓨터에서 .md 파일 선택...",
            fr: "Choisir un fichier .md...",
            es: "Elegir archivo .md...",
            de: ".md-Datei wählen..."
        ),
        "Reveal in Finder: {0}": LocalizedSet(
            zh: "在访达中显示：{0}",
            ja: "Finder で表示：{0}",
            ko: "Finder에서 보기: {0}",
            fr: "Afficher dans le Finder : {0}",
            es: "Mostrar en Finder: {0}",
            de: "Im Finder zeigen: {0}"
        ),
        "Waiting for {0}...": LocalizedSet(
            zh: "正在等待 {0} 完成...",
            ja: "{0} の完了を待っています...",
            ko: "{0} 완료 대기 중...",
            fr: "En attente de {0}...",
            es: "Esperando a {0}...",
            de: "Warte auf {0}..."
        ),
        "Generated at {0}": LocalizedSet(
            zh: "生成于 {0}",
            ja: "作成時刻 {0}",
            ko: "생성 시간 {0}",
            fr: "Généré à {0}",
            es: "Generado a las {0}",
            de: "Erstellt um {0}"
        ),
        "Copied": LocalizedSet(
            zh: "已复制",
            ja: "コピー済み",
            ko: "복사됨",
            fr: "Copié",
            es: "Copiado",
            de: "Kopiert"
        ),
        "Copy": LocalizedSet(
            zh: "复制",
            ja: "コピー",
            ko: "복사",
            fr: "Copier",
            es: "Copiar",
            de: "Kopieren"
        ),
        "Meeting Minutes": LocalizedSet(
            zh: "会议纪要",
            ja: "議事録",
            ko: "회의록",
            fr: "Compte rendu de réunion",
            es: "Acta de reunión",
            de: "Sitzungsprotokoll"
        ),
        "Export error: {0}": LocalizedSet(
            zh: "导出错误：{0}",
            ja: "書き出しエラー：{0}",
            ko: "내보내기 오류: {0}",
            fr: "Erreur d'export : {0}",
            es: "Error de exportación: {0}",
            de: "Exportfehler: {0}"
        ),

        // MARK: - ViewModel Messages & Notifications
        "{0} The app will automatically reconnect when your display or Mac wakes up.": LocalizedSet(
            zh: "{0} 当屏幕亮起或 Mac 唤醒时，应用将自动重新连接。",
            ja: "{0} ディスプレイやMacの復帰時に自動で再接続します。",
            ko: "{0} 화면이나 Mac이 다시 켜지면 자동으로 재연결됩니다.",
            fr: "{0} L'app se reconnectera automatiquement au réveil de l'écran ou du Mac.",
            es: "{0} La app se reconectará automáticamente al activarse la pantalla o el Mac.",
            de: "{0} Die App verbindet sich automatisch neu, sobald Display oder Mac aufwachen."
        ),
        "Question Coach: {0}": LocalizedSet(
            zh: "提问助手：{0}",
            ja: "質問コーチ：{0}",
            ko: "질문 코치: {0}",
            fr: "Coach questions : {0}",
            es: "Asistente de preguntas: {0}",
            de: "Fragen-Coach: {0}"
        ),
        "Please enter your Gemini API Key in Settings before starting.": LocalizedSet(
            zh: "请在开始前先到“设置”中输入 Gemini API Key。",
            ja: "開始する前に「設定」で Gemini API キーを入力してください。",
            ko: "시작하기 전에 설정에서 Gemini API 키를 입력하세요.",
            fr: "Veuillez saisir votre clé API Gemini dans les Réglages avant de démarrer.",
            es: "Ingresa tu Gemini API Key en Ajustes antes de empezar.",
            de: "Bitte geben Sie vor dem Start Ihren Gemini API-Key in den Einstellungen ein."
        ),
        "Unable to auto-resume audio after sleep: {0}. Please press Start again.": LocalizedSet(
            zh: "睡眠唤醒后无法自动恢复录音：{0}。请重新点击“开始”。",
            ja: "スリープ復帰後の音声自動再開に失敗しました：{0}。「開始」をもう一度押してください。",
            ko: "절전 해제 후 오디오를 자동으로 재개할 수 없습니다: {0}. 시작을 다시 누르세요.",
            fr: "Impossible de reprendre l'audio après la veille : {0}. Cliquez sur Démarrer.",
            es: "No se pudo reanudar el audio tras el reposo: {0}. Pulsa Iniciar de nuevo.",
            de: "Audio nach Ruhezustand nicht fortsetzbar: {0}. Bitte erneut auf Start klicken."
        ),
        "Unable to capture system audio: {0}. Please grant Screen & System Audio Recording permission in System Settings > Privacy & Security.": LocalizedSet(
            zh: "无法捕获系统音频：{0}。请在“系统设置 > 隐私与安全性”中授予屏幕与系统音频录制权限。",
            ja: "システム音声を取得できません：{0}。「システム設定 > プライバシーとセキュリティ」で権限を許可してください。",
            ko: "시스템 오디오를 캡처할 수 없습니다: {0}. 시스템 설정 > 개인정보 보호 및 보안에서 권한을 허용하세요.",
            fr: "Impossible de capturer l'audio système : {0}. Autorisez l'accès dans Réglages Système > Confidentialité.",
            es: "No se puede capturar el audio del sistema: {0}. Concede permiso en Ajustes del Sistema > Privacidad.",
            de: "Systemaudio nicht erfassbar: {0}. Bitte Berechtigung unter Systemeinstellungen > Datenschutz erteilen."
        ),
        "Missing Gemini API Key.": LocalizedSet(
            zh: "缺少 Gemini API Key。",
            ja: "Gemini API キーがありません。",
            ko: "Gemini API 키가 없습니다.",
            fr: "Clé API Gemini manquante.",
            es: "Falta la Gemini API Key.",
            de: "Gemini API-Key fehlt."
        ),
        "Please enter your Gemini API Key in Settings before using Question Coach.": LocalizedSet(
            zh: "请先在“设置”中输入 Gemini API Key 再使用提问助手。",
            ja: "質問コーチを使う前に「設定」で Gemini API キーを入力してください。",
            ko: "질문 코치를 사용하기 전에 설정에서 Gemini API 키를 입력하세요.",
            fr: "Veuillez saisir votre clé API Gemini dans les Réglages avant d'utiliser Coach questions.",
            es: "Ingresa tu Gemini API Key en Ajustes antes de usar el Asistente.",
            de: "Bitte geben Sie vor Nutzung des Fragen-Coach Ihren Gemini API-Key ein."
        ),
        "Current Session": LocalizedSet(
            zh: "当前会话",
            ja: "現在のセッション",
            ko: "현재 세션",
            fr: "Session actuelle",
            es: "Sesión actual",
            de: "Aktuelle Sitzung"
        ),
        "History · {0}": LocalizedSet(
            zh: "历史 · {0}",
            ja: "履歴 · {0}",
            ko: "기록 · {0}",
            fr: "Historique · {0}",
            es: "Historial · {0}",
            de: "Verlauf · {0}"
        ),
        "Unable to read history file: {0}": LocalizedSet(
            zh: "无法读取历史文件：{0}",
            ja: "履歴ファイルを読み込めません：{0}",
            ko: "기록 파일을 읽을 수 없습니다: {0}",
            fr: "Impossible de lire le fichier d'historique : {0}",
            es: "No se pudo leer el archivo de historial: {0}",
            de: "Verlaufsdatei nicht lesbar: {0}"
        ),
        "Please enter your Gemini API Key in Settings before generating minutes.": LocalizedSet(
            zh: "请先在“设置”中输入 Gemini API Key 再生成会议纪要。",
            ja: "議事録を作成する前に「設定」で Gemini API キーを入力してください。",
            ko: "회의록을 생성하기 전에 설정에서 Gemini API 키를 입력하세요.",
            fr: "Veuillez saisir votre clé API Gemini avant de générer le compte rendu.",
            es: "Ingresa tu Gemini API Key en Ajustes antes de generar el acta.",
            de: "Bitte geben Sie Ihren Gemini API-Key ein, bevor Sie ein Protokoll erstellen."
        ),
        "No summary or transcript data available yet. Please select a session from history.": LocalizedSet(
            zh: "暂无摘要或转录数据，请从历史记录中选择一场会议。",
            ja: "要約または文字起こしデータがありません。履歴からセッションを選択してください。",
            ko: "아직 요약 또는 전사 데이터가 없습니다. 기록에서 세션을 선택해 주세요.",
            fr: "Aucune donnée disponible. Sélectionnez une session dans l'historique.",
            es: "Aún no hay resumen ni transcripción. Selecciona una sesión del historial.",
            de: "Keine Zusammenfassung oder Transkriptdaten vorhanden. Bitte Verlauf auswählen."
        ),
        "Reading history {0}...": LocalizedSet(
            zh: "正在读取历史 {0}...",
            ja: "履歴 {0} を読み込み中...",
            ko: "기록 {0} 읽는 중...",
            fr: "Lecture de l'historique {0}...",
            es: "Leyendo historial {0}...",
            de: "Lese Verlauf {0}..."
        ),
        "History file contains no usable summary or transcript content.": LocalizedSet(
            zh: "历史文件中不包含可用的摘要或转录内容。",
            ja: "履歴ファイルに利用可能な要約や文字起こしがありません。",
            ko: "기록 파일에 사용할 수 있는 요약이나 전사 내용이 없습니다.",
            fr: "Le fichier d'historique ne contient ni résumé ni transcription exploitable.",
            es: "El archivo de historial no contiene resumen ni transcripción utilizable.",
            de: "Die Verlaufsdatei enthält keine verwertbaren Zusammenfassungen oder Transkripte."
        ),
        "Generating minutes from history with {0}...": LocalizedSet(
            zh: "正在使用 {0} 根据历史生成纪要...",
            ja: "{0} で履歴から議事録を作成中...",
            ko: "{0}로 기록에서 회의록을 생성하는 중...",
            fr: "Génération du compte rendu depuis l'historique avec {0}...",
            es: "Generando acta desde el historial con {0}...",
            de: "Erstelle Protokoll aus Verlauf mit {0}..."
        ),
        "Minutes from history ({0}) ready via {1}.": LocalizedSet(
            zh: "已通过 {1} 根据历史 ({0}) 生成会议纪要。",
            ja: "{1} で履歴 ({0}) の議事録を作成しました。",
            ko: "{1}로 기록({0})의 회의록 생성을 완료했습니다.",
            fr: "Compte rendu de l'historique ({0}) prêt via {1}.",
            es: "Acta del historial ({0}) lista con {1}.",
            de: "Protokoll aus Verlauf ({0}) fertig via {1}."
        ),
        "Regenerated minutes from history {0} via {1}.": LocalizedSet(
            zh: "已使用 {1} 重新生成历史 {0} 的会议纪要。",
            ja: "{1} により履歴 {0} の議事録を再作成しました。",
            ko: "{1}로 기록 {0}의 회의록을 다시 생성했습니다.",
            fr: "Compte rendu régénéré depuis {0} via {1}.",
            es: "Acta regenerada del historial {0} con {1}.",
            de: "Protokoll aus Verlauf {0} neu erstellt via {1}."
        ),
        "Minutes \"{0}\" (from history) ready via {1}.": LocalizedSet(
            zh: "已使用 {1} 根据历史生成纪要“{0}”。",
            ja: "{1} により履歴の議事録「{0}」が完了しました。",
            ko: "{1}로 기록 기반 회의록 \"{0}\" 생성을 완료했습니다.",
            fr: "Compte rendu « {0} » (historique) prêt via {1}.",
            es: "Acta «{0}» (del historial) lista con {1}.",
            de: "Protokoll „{0}“ (Verlauf) fertig via {1}."
        ),
        "Meeting Minutes Ready": LocalizedSet(
            zh: "会议纪要已就绪",
            ja: "議事録が完成しました",
            ko: "회의록이 준비되었습니다",
            fr: "Compte rendu prêt",
            es: "Acta de reunión lista",
            de: "Sitzungsprotokoll fertig"
        ),
        "Generating minutes with {0}...": LocalizedSet(
            zh: "正在使用 {0} 生成会议纪要...",
            ja: "{0} で議事録を作成中...",
            ko: "{0}로 회의록을 생성하는 중...",
            fr: "Génération du compte rendu avec {0}...",
            es: "Generando acta con {0}...",
            de: "Erstelle Protokoll mit {0}..."
        ),
        "Meeting minutes ready via {0}.": LocalizedSet(
            zh: "会议纪要已通过 {0} 生成完成。",
            ja: "{0} で議事録が完成しました。",
            ko: "{0}로 회의록 생성이 완료되었습니다.",
            fr: "Compte rendu prêt via {0}.",
            es: "Acta de reunión lista con {0}.",
            de: "Sitzungsprotokoll fertig via {0}."
        ),
        "Synthesized via {0} (Word, PDF, Markdown export ready).": LocalizedSet(
            zh: "已由 {0} 完成汇总（支持导出 Word、PDF、Markdown）。",
            ja: "{0} で作成完了（Word・PDF・Markdown 書き出し対応）。",
            ko: "{0}로 정리 완료 (Word, PDF, Markdown 내보내기 지원).",
            fr: "Synthèse effectuée via {0} (export Word, PDF, Markdown prêt).",
            es: "Sintetizado con {0} (listo para Word, PDF y Markdown).",
            de: "Erstellt via {0} (Export als Word, PDF, Markdown bereit)."
        ),
        "Minutes \"{0}\" ready via {1}.": LocalizedSet(
            zh: "已使用 {1} 生成纪要“{0}”。",
            ja: "{1} により議事録「{0}」が完成しました。",
            ko: "{1}로 회의록 \"{0}\" 생성이 완료되었습니다.",
            fr: "Compte rendu « {0} » prêt via {1}.",
            es: "Acta «{0}» lista con {1}.",
            de: "Protokoll „{0}“ fertig via {1}."
        ),
        "Clear current session?": LocalizedSet(
            zh: "清空当前会话？",
            ja: "現在のセッションを消去しますか？",
            ko: "현재 세션을 지우시겠습니까?",
            fr: "Effacer la session en cours ?",
            es: "¿Borrar la sesión actual?",
            de: "Aktuelle Sitzung löschen?"
        ),
        "Clear Session": LocalizedSet(
            zh: "清空会话",
            ja: "セッションを消去",
            ko: "세션 지우기",
            fr: "Effacer la session",
            es: "Borrar sesión",
            de: "Sitzung löschen"
        ),
        "Cancel": LocalizedSet(
            zh: "取消",
            ja: "キャンセル",
            ko: "취소",
            fr: "Annuler",
            es: "Cancelar",
            de: "Abbrechen"
        ),
        "All transcript, translation, summary notes, and suggested questions currently on screen will be cleared. Auto-saved history (.md) files on disk will not be deleted.": LocalizedSet(
            zh: "屏幕上显示的所有转录、翻译、摘要笔记和提问建议都将被清空。本地磁盘上已自动保存的历史文件 (.md) 不会被删除。",
            ja: "画面上の文字起こし、翻訳、要約メモ、質問の提案がすべて消去されます。ディスクに自動保存された履歴ファイル（.md）は削除されません。",
            ko: "화면에 표시된 모든 받아쓰기, 번역, 요약 메모 및 질문 제안이 지워집니다. 디스크에 자동 저장된 기록(.md) 파일은 삭제되지 않습니다.",
            fr: "Toutes les transcriptions, traductions, notes de résumé et questions suggérées à l'écran seront effacées. Les fichiers d'historique (.md) enregistrés automatiquement ne seront pas supprimés.",
            es: "Se borrarán todas las transcripciones, traducciones, notas de resumen y preguntas sugeridas en pantalla. Los archivos de historial (.md) guardados automáticamente no se eliminarán.",
            de: "Alle angezeigten Transkripte, Übersetzungen, Zusammenfassungen und Fragevorschläge werden gelöscht. Automatisch gespeicherte Verlaufsdateien (.md) auf der Festplatte bleiben erhalten."
        ),
        "Translation": LocalizedSet(
            zh: "译文",
            ja: "翻訳",
            ko: "번역",
            fr: "Traduction",
            es: "Traducción",
            de: "Übersetzung"
        ),
        "Original": LocalizedSet(
            zh: "原文",
            ja: "原文",
            ko: "원문",
            fr: "Original",
            es: "Original",
            de: "Original"
        ),
        "Summary": LocalizedSet(
            zh: "摘要",
            ja: "要約",
            ko: "요약",
            fr: "Résumé",
            es: "Resumen",
            de: "Zusammenf."
        ),
        "No summary notes yet.": LocalizedSet(
            zh: "暂无摘要笔记。",
            ja: "要約メモはまだありません。",
            ko: "아직 요약 메모가 없습니다.",
            fr: "Aucune note de résumé pour le moment.",
            es: "Aún no hay notas de resumen.",
            de: "Noch keine Zusammenfassungen."
        ),
        "Cycle mini background opacity": LocalizedSet(
            zh: "快速切换迷你栏背景透明度",
            ja: "ミニバー背景の不透明度を切り替え",
            ko: "미니 바 배경 투명도 빠르게 전환",
            fr: "Changer l'opacité du fond Mini",
            es: "Cambiar opacidad del fondo Mini",
            de: "Mini-Hintergrundtransparenz durchschalten"
        ),
        "Smooth word-by-word text reveal (Adaptive)": LocalizedSet(
            zh: "逐词平滑显示字幕（自适应追赶）",
            ja: "単語ごとのスムーズ表示（自動追従）",
            ko: "단어별 부드러운 텍스트 표시 (자동 속도 조절)",
            fr: "Affichage fluide mot à mot (Adaptatif)",
            es: "Visualización fluida palabra por palabra (Adaptativa)",
            de: "Flüssige Wort-für-Wort-Anzeige (Adaptiv)"
        ),
        "Smooths out batch text from Gemini Live by revealing words progressively with adaptive catch-up.": LocalizedSet(
            zh: "通过按词渐进释放与自适应追赶，消除 Gemini Live 分批返回文字的卡顿感。",
            ja: "Gemini Live のバッチ出力を単語単位で滑らかに表示し、遅延時は自動で追いつきます。",
            ko: "Gemini Live의 일괄 텍스트를 단어별로 부드럽게 표시하며 지연 시 자동으로 따라잡습니다.",
            fr: "Lisse les lots de texte de Gemini Live en affichant les mots progressivement avec rattrapage adaptatif.",
            es: "Suaviza los bloques de texto de Gemini Live mostrando las palabras de forma progresiva y adaptativa.",
            de: "Glättet Textblöcke von Gemini Live durch fortschreitende Wort-für-Wort-Anzeige mit adaptivem Aufholen."
        ),
        "Display: Smooth": LocalizedSet(
            zh: "显示：平滑",
            ja: "表示: スムーズ",
            ko: "표시: 부드럽게",
            fr: "Affichage : Fluide",
            es: "Visualización: Fluida",
            de: "Anzeige: Sanft"
        ),
        "Display: Batch": LocalizedSet(
            zh: "显示：批次",
            ja: "表示: バッチ",
            ko: "표시: 배치",
            fr: "Affichage : Par bloc",
            es: "Visualización: Por bloques",
            de: "Anzeige: Stapel"
        ),
        "On: smooth adaptive text reveal · Off: classic batch display": LocalizedSet(
            zh: "开启：逐词平滑流畅显示 · 关闭：恢复传统按批次整段显示",
            ja: "オン：適応型スムーズ表示 · オフ：従来のバッチ表示",
            ko: "켜기: 부드러운 적응형 표시 · 끄기: 기존 배치 표시",
            fr: "Activé : affichage fluide adaptatif · Désactivé : affichage par bloc classique",
            es: "Activado: aparición fluida adaptativa · Desactivado: visualización clásica por bloques",
            de: "Ein: sanfte adaptive Einblendung · Aus: klassische Stapelanzeige"
        ),
        "Context": LocalizedSet(
            zh: "语境",
            ja: "文脈",
            ko: "맥락",
            fr: "Contexte",
            es: "Contexto",
            de: "Kontext"
        ),
        "Quickly add names, projects, or terms for accurate first-pass live translation": LocalizedSet(
            zh: "快速添加人名、项目与专业术语，让实时首轮翻译即刻准确",
            ja: "人名・プロジェクト・専門用語を素早く追加し、初回リアルタイム翻訳の精度を向上",
            ko: "인명, 프로젝트, 전문 용어를 빠르게 추가해 첫 실시간 번역부터 정확도 향상",
            fr: "Ajoutez rapidement noms, projets ou termes pour une traduction en direct précise dès le premier passage",
            es: "Añade nombres, proyectos o términos para mejorar la traducción en vivo desde el primer momento",
            de: "Namen, Projekte oder Fachbegriffe schnell hinzufügen für präzise Echtzeit-Übersetzung im ersten Durchgang"
        ),
        "Meeting Context & Keywords": LocalizedSet(
            zh: "会议语境与关键词",
            ja: "会議の文脈・キーワード",
            ko: "회의 맥락 및 키워드",
            fr: "Contexte et mots-clés de la réunion",
            es: "Contexto y palabras clave de la reunión",
            de: "Meeting-Kontext & Schlüsselwörter"
        ),
        "Add names, projects, or terms so live translation gets them right on the first pass.": LocalizedSet(
            zh: "输入人名、项目名称或术语，实时翻译即可从首轮开始准确识别。",
            ja: "人名・プロジェクト名・専門用語を入力すると、リアルタイム翻訳の初回精度が向上します。",
            ko: "참석자 이름, 프로젝트, 용어를 입력하면 실시간 번역이 첫 패스부터 정확히 번역합니다.",
            fr: "Ajoutez noms, projets ou termes pour que la traduction en direct soit exacte dès le premier jet.",
            es: "Introduce nombres, proyectos o términos para que la traducción en vivo acierte desde el primer instante.",
            de: "Namen, Projekte oder Fachbegriffe angeben, damit die Live-Übersetzung sofort präzise trifft."
        ),
        "e.g. EUDR meeting with Fabien, Isabelle; Upchain, pre-prod 2, test tenant": LocalizedSet(
            zh: "例如：EUDR 项目会议，参会 Fabien、Isabelle；系统 Upchain、pre-prod 2、test tenant",
            ja: "例：EUDR会議（Fabien、Isabelle参加）、Upchain、pre-prod 2、test tenant",
            ko: "예: EUDR 회의 (Fabien, Isabelle 참석); Upchain, pre-prod 2, test tenant",
            fr: "ex. Réunion EUDR avec Fabien, Isabelle ; Upchain, pre-prod 2, test tenant",
            es: "p. ej. Reunión EUDR con Fabien, Isabelle; Upchain, pre-prod 2, test tenant",
            de: "z. B. EUDR-Meeting mit Fabien, Isabelle; Upchain, pre-prod 2, test tenant"
        ),
        "Clear": LocalizedSet(
            zh: "清空",
            ja: "クリア",
            ko: "지우기",
            fr: "Effacer",
            es: "Limpiar",
            de: "Leeren"
        ),
        "Apply now": LocalizedSet(
            zh: "立即应用",
            ja: "今すぐ適用",
            ko: "지금 적용",
            fr: "Appliquer",
            es: "Aplicar ahora",
            de: "Jetzt anwenden"
        ),
        "Re-translate this line with full meeting context": LocalizedSet(
            zh: "结合完整会议语境重新精译这一句",
            ja: "会議全体の文脈を踏まえてこの行を再翻訳",
            ko: "전체 회의 맥락으로 이 문장을 다시 번역",
            fr: "Retraduire cette phrase avec le contexte complet de la réunion",
            es: "Volver a traducir esta línea con el contexto completo de la reunión",
            de: "Diese Zeile mit vollem Meeting-Kontext neu übersetzen"
        ),
        "Off by default to avoid distracting rewrites while reading. You can still click ✨ on any line to refine it on demand.": LocalizedSet(
            zh: "默认关闭以避免阅读时文字跳动改写。您仍可随时点击任意行上的 ✨ 按钮按需精译。",
            ja: "閲覧中の文字書き換えによる煩雑さを防ぐためデフォルトでオフです。各行の ✨ ボタンからいつでも手動精訳できます。",
            ko: "읽는 도중 문장이 바뀌어 산만해지지 않도록 기본값은 꺼짐입니다. 필요할 때 각 줄의 ✨ 버튼으로 언제든 다시 번역할 수 있습니다.",
            fr: "Désactivé par défaut pour éviter les réécritures distrayantes en cours de lecture. Vous pouvez toujours cliquer sur ✨ sur n'importe quelle ligne.",
            es: "Desactivado por defecto para evitar reescrituras que distraigan al leer. Aún puedes pulsar ✨ en cualquier línea bajo demanda.",
            de: "Standardmäßig deaktiviert, um störende Textänderungen beim Lesen zu vermeiden. Über ✨ an jeder Zeile jederzeit manuell verfeinern."
        ),
        "Please enter your Gemini API Key in Settings before refining.": LocalizedSet(
            zh: "请先在设置中输入 Gemini API Key，然后再进行上下文精译。",
            ja: "再翻訳する前に、設定で Gemini API Key を入力してください。",
            ko: "다시 번역하기 전에 설정에서 Gemini API Key를 먼저 입력해 주세요.",
            fr: "Veuillez saisir votre clé API Gemini dans les paramètres avant de retraduire.",
            es: "Introduce tu clave API de Gemini en Ajustes antes de volver a traducir.",
            de: "Bitte gib vor dem Verfeinern deinen Gemini-API-Schlüssel in den Einstellungen ein."
        ),
        "Pause": LocalizedSet(
            zh: "暂停",
            ja: "一時停止",
            ko: "일시 정지",
            fr: "Pause",
            es: "Pausar",
            de: "Pause"
        ),
        "Resume": LocalizedSet(
            zh: "继续",
            ja: "再開",
            ko: "재개",
            fr: "Reprendre",
            es: "Reanudar",
            de: "Fortsetzen"
        ),
        "Pause audio capture & summary (for breaks or off-the-record talk)": LocalizedSet(
            zh: "暂停录音与摘要（适合休息或私下交流时保持当前会话不断开）",
            ja: "音声の取り込みと要約を一時停止（休憩やオフレコ会話時にセッションを維持）",
            ko: "오디오 캡처 및 요약 일시 정지 (휴식 또는 비공개 대화 시 현재 세션 유지)",
            fr: "Mettre en pause la capture audio et le résumé (pauses ou échanges hors procès-verbal)",
            es: "Pausar captura de audio y resumen (para descansos o charlas fuera de acta)",
            de: "Audioaufnahme und Zusammenfassung pausieren (für Pausen oder Off-the-Record-Gespräche)"
        ),
        "Resume audio capture & summary in the current session": LocalizedSet(
            zh: "继续在当前会话中录音与摘要",
            ja: "現在のセッションで音声取り込みと要約を再開",
            ko: "현재 세션에서 오디오 캡처 및 요약 재개",
            fr: "Reprendre la capture audio et le résumé dans la session en cours",
            es: "Reanudar captura de audio y resumen en la sesión actual",
            de: "Audioaufnahme und Zusammenfassung in der aktuellen Sitzung fortsetzen"
        ),
        "Audio capture & summary paused (off-the-record / break) — Click \"Resume\" when back on topic.": LocalizedSet(
            zh: "已暂停录音与摘要（私聊 / 休息时间）— 回到会议主题时请点击\"继续\"。",
            ja: "音声取り込みと要約を一時停止中（私語・休憩）— 議論に戻る際は「再開」をクリックしてください。",
            ko: "오디오 캡처 및 요약 일시 정지됨 (사담 / 휴식) — 회의로 돌아올 때 \"재개\"를 누르세요.",
            fr: "Capture audio et résumé en pause (hors sujet / pause) — Cliquez sur « Reprendre » à la reprise.",
            es: "Captura de audio y resumen en pausa (charla privada / descanso) — Pulsa «Reanudar» al volver.",
            de: "Audioaufnahme und Zusammenfassung pausiert (Privatgespräch / Pause) — Klicken Sie auf „Fortsetzen“, sobald es weitergeht."
        ),
        "Paused...": LocalizedSet(
            zh: "已暂停...",
            ja: "一時停止中...",
            ko: "일시 정지됨...",
            fr: "En pause...",
            es: "En pausa...",
            de: "Pausiert..."
        ),
        "Delete this note (exclude from auto-save & meeting minutes)": LocalizedSet(
            zh: "删除此条摘要（不同步保存且不纳入会议纪要）",
            ja: "このメモを削除（自動保存および議事録から除外）",
            ko: "이 메모 삭제 (자동 저장 및 회의록에서 제외)",
            fr: "Supprimer cette note (exclure de la sauvegarde auto et du compte rendu)",
            es: "Eliminar esta nota (excluir del guardado automático y del acta)",
            de: "Diese Notiz löschen (von automatischer Speicherung und Protokoll ausschließen)"
        ),
        "Filter off-topic": LocalizedSet(
            zh: "过滤闲聊",
            ja: "雑談を除外",
            ko: "사담 필터",
            fr: "Filtrer hors-sujet",
            es: "Filtrar desvío",
            de: "Off-Topic filtern"
        ),
        "Toggle off-topic & small-talk filter for summaries and meeting minutes (off by default)": LocalizedSet(
            zh: "开启或关闭摘要与纪要的闲聊/跑题过滤（默认关闭）",
            ja: "要約・議事録の雑談および本題外フィルタを切り替え（デフォルトはオフ）",
            ko: "요약 및 회의록의 사담/주제 외 필터 전환 (기본값: 끔)",
            fr: "Activer/désactiver le filtre hors-sujet et bavardage pour les résumés et comptes rendus (désactivé par défaut)",
            es: "Activar o desactivar el filtro de charlas fuera de tema en resúmenes y actas (desactivado por defecto)",
            de: "Off-Topic- und Small-Talk-Filter für Zusammenfassungen und Protokolle umschalten (standardmäßig aus)"
        ),
        "Filter personal small talk & off-topic chatter in summaries & minutes": LocalizedSet(
            zh: "在摘要与会议纪要中过滤闲聊与无关话题",
            ja: "要約・議事録で個人的な雑談や無関係な会話を除外する",
            ko: "요약 및 회의록에서 사담과 주제 외 대화 필터링",
            fr: "Filtrer le bavardage personnel et le hors-sujet dans les résumés et comptes rendus",
            es: "Filtrar charlas personales y comentarios fuera de tema en resúmenes y actas",
            de: "Persönlichen Small Talk und Off-Topic-Gespräche in Zusammenfassungen und Protokollen filtern"
        ),
        "Off by default so normal conversations are always summarized. Turn on during work meetings to skip off-topic small talk, greetings, and mic/screen checks.": LocalizedSet(
            zh: "默认关闭以确保日常对话也能正常生成摘要。在正式工作会议中开启，可自动跳过寒暄、测麦与无关闲聊。",
            ja: "通常の会話も常に要約されるようデフォルトはオフです。業務会議中にオンにすると、雑談・挨拶・マイク確認をスキップします。",
            ko: "일상 대화도 항상 요약되도록 기본값은 꺼짐입니다. 업무 회의 중에 켜면 사담, 인사말, 마이크/화면 확인을 건너뜁니다.",
            fr: "Désactivé par défaut afin que toute conversation ordinaire soit toujours résumée. Activez-le en réunion professionnelle pour ignorer le hors-sujet, les salutations et les tests micro/écran.",
            es: "Desactivado por defecto para resumir siempre conversaciones normales. Actívalo en reuniones de trabajo para omitir charlas fuera de tema, saludos y pruebas de micro/pantalla.",
            de: "Standardmäßig deaktiviert, damit normale Gespräche immer zusammengefasst werden. In Arbeitsmeetings aktivieren, um Small Talk, Begrüßungen und Mikro-/Bildschirmtests zu überspringen."
        ),
        // MARK: - Google Drive Sync
        "Google Drive Sync": LocalizedSet(
            zh: "Google Drive 同步",
            ja: "Google ドライブ同期",
            ko: "Google 드라이브 동기화",
            fr: "Synchronisation Google Drive",
            es: "Sincronización con Google Drive",
            de: "Google Drive-Synchronisierung"
        ),
        "Auto-sync to Google Drive after generating Minutes": LocalizedSet(
            zh: "生成会议纪要后自动同步到 Google Drive",
            ja: "議事録の生成後に Google ドライブへ自動同期",
            ko: "회의록 생성 후 Google 드라이브에 자동 동기화",
            fr: "Synchroniser automatiquement vers Google Drive après la génération du compte rendu",
            es: "Sincronizar automáticamente con Google Drive tras generar el acta",
            de: "Nach Erstellung des Protokolls automatisch mit Google Drive synchronisieren"
        ),
        "Google Drive Connected": LocalizedSet(
            zh: "已连接 Google Drive",
            ja: "Google ドライブ接続済み",
            ko: "Google 드라이브 연결됨",
            fr: "Google Drive connecté",
            es: "Google Drive conectado",
            de: "Google Drive verbunden"
        ),
        "Connected: {0}": LocalizedSet(
            zh: "已连接: {0}",
            ja: "接続済み: {0}",
            ko: "연결됨: {0}",
            fr: "Connecté : {0}",
            es: "Conectado: {0}",
            de: "Verbunden: {0}"
        ),
        "Not connected to Google Drive": LocalizedSet(
            zh: "尚未连接 Google Drive",
            ja: "Google ドライブ未接続",
            ko: "Google 드라이브에 연결되지 않음",
            fr: "Non connecté à Google Drive",
            es: "No conectado a Google Drive",
            de: "Nicht mit Google Drive verbunden"
        ),
        "Disconnect": LocalizedSet(
            zh: "断开连接",
            ja: "接続解除",
            ko: "연결 해제",
            fr: "Déconnecter",
            es: "Desconectar",
            de: "Trennen"
        ),
        "Connect Google Drive": LocalizedSet(
            zh: "连接 Google Drive",
            ja: "Google ドライブに接続",
            ko: "Google 드라이브 연결",
            fr: "Connecter Google Drive",
            es: "Conectar Google Drive",
            de: "Google Drive verbinden"
        ),
        "OAuth Client ID (Desktop App)": LocalizedSet(
            zh: "OAuth 客户端 ID (桌面应用)",
            ja: "OAuth クライアント ID (デスクトップアプリ)",
            ko: "OAuth 클라이언트 ID (데스크톱 앱)",
            fr: "ID client OAuth (Application de bureau)",
            es: "ID de cliente OAuth (Aplicación de escritorio)",
            de: "OAuth-Client-ID (Desktop-App)"
        ),
        "OAuth Client Secret (optional)": LocalizedSet(
            zh: "OAuth 客户端密钥 (可选)",
            ja: "OAuth クライアント シークレット (任意)",
            ko: "OAuth 클라이언트 보안 비밀번호 (선택)",
            fr: "Secret client OAuth (facultatif)",
            es: "Secreto de cliente OAuth (opcional)",
            de: "OAuth-Client-Geheimnis (optional)"
        ),
        "Create OAuth Client ID at Google Cloud Console": LocalizedSet(
            zh: "在 Google Cloud Console 创建 OAuth 客户端 ID",
            ja: "Google Cloud Console で OAuth クライアント ID を作成",
            ko: "Google Cloud Console에서 OAuth 클라이언트 ID 만들기",
            fr: "Créer un ID client OAuth dans Google Cloud Console",
            es: "Crear ID de cliente OAuth en Google Cloud Console",
            de: "OAuth-Client-ID in der Google Cloud Console erstellen"
        ),
        "Root Drive Folder Name (default: Summary)": LocalizedSet(
            zh: "Drive 主文件夹名称 (默认: Summary)",
            ja: "Drive ルートフォルダ名 (既定: Summary)",
            ko: "Drive 기본 폴더 이름 (기본값: Summary)",
            fr: "Nom du dossier racine Drive (par défaut : Summary)",
            es: "Nombre de carpeta raíz en Drive (por defecto: Summary)",
            de: "Drive-Stammordnername (Standard: Summary)"
        ),
        "Drive Folder ID or URL (optional)": LocalizedSet(
            zh: "Drive 文件夹 ID 或链接 (可选)",
            ja: "Drive フォルダ ID または URL (任意)",
            ko: "Drive 폴더 ID 또는 URL (선택)",
            fr: "ID ou URL du dossier Drive (facultatif)",
            es: "ID o URL de carpeta de Drive (opcional)",
            de: "Drive-Ordner-ID oder URL (optional)"
        ),
        "Allow writing into existing folders (full drive scope)": LocalizedSet(
            zh: "允许写入已手动创建的文件夹 (完整 drive 权限)",
            ja: "既存フォルダへの書き込みを許可 (drive スコープ)",
            ko: "기존 폴더에 쓰기 허용 (전체 drive 권한)",
            fr: "Autoriser l'écriture dans les dossiers existants (portée drive)",
            es: "Permitir escribir en carpetas existentes (permiso drive)",
            de: "Schreiben in vorhandene Ordner erlauben (vollständiger drive-Scope)"
        ),
        "Defaults to minimal drive.file scope. Enable and reconnect to upload into pre-existing Drive folders.": LocalizedSet(
            zh: "默认使用最小权限 drive.file。若需上传到已手动创建的文件夹，请启用并重新连接。",
            ja: "既定では最小権限 drive.file を使用します。既存フォルダへ保存するには有効化して再接続してください。",
            ko: "기본적으로 최소 권한인 drive.file을 사용합니다. 기존 폴더에 업로드하려면 활성화 후 다시 연결하세요.",
            fr: "Utilise par défaut la portée minimale drive.file. Activez et reconnectez pour téléverser dans des dossiers Drive existants.",
            es: "Usa por defecto el alcance mínimo drive.file. Actívalo y vuelve a conectar para subir a carpetas existentes de Drive.",
            de: "Standardmäßig wird der minimale Scope drive.file verwendet. Zum Hochladen in vorhandene Ordner aktivieren und neu verbinden."
        ),
        "Synced Minutes Formats:": LocalizedSet(
            zh: "同步纪要格式：",
            ja: "同期する議事録形式:",
            ko: "동기화할 회의록 형식:",
            fr: "Formats de compte rendu synchronisés :",
            es: "Formatos de acta sincronizados:",
            de: "Synchronisierte Protokollformate:"
        ),
        "Transcript & Translation always sync as .md. Saved under <RootFolder>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Title>.": LocalizedSet(
            zh: "逐字稿与译文始终同步为 .md。保存路径: <主文件夹>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <标题>。",
            ja: "文字起こしと翻訳は常に .md で同期されます。保存先: <ルートフォルダ>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <タイトル>。",
            ko: "전사 및 번역본은 항상 .md로 동기화됩니다. 저장 위치: <기본폴더>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <제목>.",
            fr: "La transcription et la traduction sont toujours synchronisées en .md. Enregistré sous <DossierRacine>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Titre>.",
            es: "La transcripción y traducción siempre se sincronizan en .md. Guardado en <CarpetaRaíz>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Título>.",
            de: "Transkript & Übersetzung werden immer als .md synchronisiert. Gespeichert unter <Stammordner>/<YYYYMMDD>/<yyyyMMdd_HHmm> - <Titel>."
        ),
        "Open in Drive": LocalizedSet(
            zh: "在 Drive 中打开",
            ja: "Drive で開く",
            ko: "Drive에서 열기",
            fr: "Ouvrir dans Drive",
            es: "Abrir en Drive",
            de: "In Drive öffnen"
        ),
        "Syncing...": LocalizedSet(
            zh: "同步中...",
            ja: "同期中...",
            ko: "동기화 중...",
            fr: "Synchronisation...",
            es: "Sincronizando...",
            de: "Synchronisiere..."
        ),
        "Force Sync Drive": LocalizedSet(
            zh: "立即同步到 Drive",
            ja: "Drive に今すぐ同期",
            ko: "Drive에 지금 동기화",
            fr: "Synchroniser sur Drive",
            es: "Sincronizar a Drive",
            de: "Jetzt auf Drive sichern"
        ),
        "Please enter your Google OAuth Client ID before connecting.": LocalizedSet(
            zh: "连接前请输入 Google OAuth 客户端 ID。",
            ja: "接続前に Google OAuth クライアント ID を入力してください。",
            ko: "연결하기 전에 Google OAuth 클라이언트 ID를 입력하세요.",
            fr: "Veuillez saisir votre ID client OAuth Google avant de vous connecter.",
            es: "Introduce tu ID de cliente OAuth de Google antes de conectar.",
            de: "Bitte gib vor dem Verbinden deine Google OAuth-Client-ID ein."
        ),
        "Opening browser to authorize Google Drive...": LocalizedSet(
            zh: "正在打开浏览器进行 Google Drive 授权...",
            ja: "Google ドライブの認証のためブラウザを開いています...",
            ko: "Google 드라이브 승인을 위해 브라우저를 여는 중...",
            fr: "Ouverture du navigateur pour autoriser Google Drive...",
            es: "Abriendo el navegador para autorizar Google Drive...",
            de: "Browser wird zur Autorisierung von Google Drive geöffnet..."
        ),
        "Connected to Google Drive.": LocalizedSet(
            zh: "已成功连接到 Google Drive。",
            ja: "Google ドライブに接続しました。",
            ko: "Google 드라이브에 연결되었습니다.",
            fr: "Connecté à Google Drive.",
            es: "Conectado a Google Drive.",
            de: "Mit Google Drive verbunden."
        ),
        "No meeting minutes content available to sync to Google Drive.": LocalizedSet(
            zh: "暂无可同步到 Google Drive 的会议纪要内容。",
            ja: "Google ドライブへ同期する議事録の内容がありません。",
            ko: "Google 드라이브에 동기화할 회의록 내용이 없습니다.",
            fr: "Aucun contenu de compte rendu disponible pour synchroniser sur Google Drive.",
            es: "No hay contenido de acta disponible para sincronizar con Google Drive.",
            de: "Kein Protokollinhalt zum Synchronisieren mit Google Drive vorhanden."
        ),
        "Google Drive is not connected. Sign in from Settings first.": LocalizedSet(
            zh: "尚未连接 Google Drive。请先在设置中登录。",
            ja: "Google ドライブが未接続です。先に設定からログインしてください。",
            ko: "Google 드라이브가 연결되지 않았습니다. 먼저 설정에서 로그인하세요.",
            fr: "Google Drive n'est pas connecté. Connectez-vous d'abord dans les paramètres.",
            es: "Google Drive no está conectado. Inicia sesión primero en Configuración.",
            de: "Google Drive ist nicht verbunden. Melde dich zuerst in den Einstellungen an."
        ),
        "Syncing minutes and transcript to Google Drive...": LocalizedSet(
            zh: "正在将纪要和逐字稿同步到 Google Drive...",
            ja: "議事録と文字起こしを Google ドライブへ同期しています...",
            ko: "회의록과 전사본을 Google 드라이브에 동기화하는 중...",
            fr: "Synchronisation du compte rendu et de la transcription vers Google Drive...",
            es: "Sincronizando el acta y la transcripción con Google Drive...",
            de: "Protokoll und Transkript werden mit Google Drive synchronisiert..."
        ),
        "Synced {0} file(s) to {1}/{2}": LocalizedSet(
            zh: "已同步 {0} 个文件到 {1}/{2}",
            ja: "{0} 件のファイルを {1}/{2} に同期しました",
            ko: "{0}개 파일을 {1}/{2}에 동기화했습니다",
            fr: "{0} fichier(s) synchronisé(s) vers {1}/{2}",
            es: "{0} archivo(s) sincronizado(s) en {1}/{2}",
            de: "{0} Datei(en) nach {1}/{2} synchronisiert"
        ),
        // MARK: - Tabbed Settings UI
        "General & API": LocalizedSet(
            zh: "常规与 API",
            ja: "一般と API",
            ko: "일반 및 API",
            fr: "Général & API",
            es: "General y API",
            de: "Allgemein & API"
        ),
        "Translation & Summary": LocalizedSet(
            zh: "翻译与摘要",
            ja: "翻訳と要約",
            ko: "번역 및 요약",
            fr: "Traduction & Résumé",
            es: "Traducción y Resumen",
            de: "Übersetzung & Protokoll"
        ),
        "Storage & Drive": LocalizedSet(
            zh: "存储与 Drive",
            ja: "保存と Drive",
            ko: "저장 및 Drive",
            fr: "Stockage & Drive",
            es: "Almacenamiento y Drive",
            de: "Speicher & Drive"
        ),
        "Display": LocalizedSet(
            zh: "显示与外观",
            ja: "表示",
            ko: "화면 표시",
            fr: "Affichage",
            es: "Pantalla",
            de: "Darstellung"
        ),
        "Language, Gemini API key, and privacy behavior": LocalizedSet(
            zh: "界面语言、Gemini API 密钥及隐私说明",
            ja: "アプリ言語、Gemini API キー、プライバシー設定",
            ko: "앱 언어, Gemini API 키 및 개인정보 안내",
            fr: "Langue, clé API Gemini et confidentialité",
            es: "Idioma, clave API Gemini y privacidad",
            de: "Sprache, Gemini-API-Schlüssel und Datenschutz"
        ),
        "Live translation, domain context, summaries, and glossary": LocalizedSet(
            zh: "实时翻译、专业领域、阶段摘要与自定义术语表",
            ja: "リアルタイム翻訳、専門分野、要約、用語集",
            ko: "실시간 번역, 전문 분야, 요약 및 용어집",
            fr: "Traduction en direct, domaine, résumés et glossaire",
            es: "Traducción en vivo, dominio, resúmenes y glosario",
            de: "Live-Übersetzung, Fachgebiet, Zusammenfassung & Glossar"
        ),
        "Choose Gemini models for translation, summary, and minutes": LocalizedSet(
            zh: "为翻译、摘要和会议纪要选择 Gemini 模型",
            ja: "翻訳・要約・議事録に使用する Gemini モデルを選択",
            ko: "번역, 요약 및 회의록에 사용할 Gemini 모델 선택",
            fr: "Choisissez les modèles Gemini pour la traduction, le résumé et le compte rendu",
            es: "Elige los modelos Gemini para traducción, resumen y acta",
            de: "Gemini-Modelle für Übersetzung, Zusammenfassung und Protokoll wählen"
        ),
        "Local session auto-save and Google Drive sync": LocalizedSet(
            zh: "本地会话自动保存与 Google Drive 同步",
            ja: "ローカル自動保存と Google ドライブ同期",
            ko: "로컬 자동 저장 및 Google 드라이브 동기화",
            fr: "Sauvegarde locale automatique et synchronisation Google Drive",
            es: "Autoguardado local y sincronización con Google Drive",
            de: "Lokale Autospeicherung und Google Drive-Synchronisierung"
        ),
        "Transparency, screen-share privacy, and smooth text reveal": LocalizedSet(
            zh: "窗口透明度、屏幕共享隐藏与逐词平滑显示",
            ja: "透明度、画面共有プライバシー、スムーズ表示",
            ko: "투명도, 화면 공유 보호 및 부드러운 텍스트 표시",
            fr: "Transparence, confidentialité de partage d'écran et affichage fluide",
            es: "Transparencia, privacidad al compartir pantalla y texto fluido",
            de: "Transparenz, Bildschirmfreigabe-Schutz und flüssige Textausgabe"
        ),
        "Settings categories": LocalizedSet(
            zh: "设置分类",
            ja: "設定カテゴリ",
            ko: "설정 카테고리",
            fr: "Catégories de paramètres",
            es: "Categorías de configuración",
            de: "Einstellungskategorien"
        ),
        "Summaries & Filtering": LocalizedSet(
            zh: "摘要与过滤",
            ja: "要約とフィルタ",
            ko: "요약 및 필터링",
            fr: "Résumés & Filtrage",
            es: "Resúmenes y Filtrado",
            de: "Zusammenfassung & Filter"
        ),
        "Model Selection": LocalizedSet(
            zh: "模型选择",
            ja: "モデル選択",
            ko: "모델 선택",
            fr: "Sélection des modèles",
            es: "Selección de modelos",
            de: "Modellauswahl"
        ),
        "Local Auto-Save (.md)": LocalizedSet(
            zh: "本地自动保存 (.md)",
            ja: "ローカル自動保存 (.md)",
            ko: "로컬 자동 저장 (.md)",
            fr: "Sauvegarde locale (.md)",
            es: "Autoguardado local (.md)",
            de: "Lokale Autospeicherung (.md)"
        ),
        "Window & Screen Sharing": LocalizedSet(
            zh: "窗口与屏幕共享",
            ja: "ウィンドウと画面共有",
            ko: "창 및 화면 공유",
            fr: "Fenêtre & Partage d'écran",
            es: "Ventana y pantalla compartida",
            de: "Fenster & Bildschirmfreigabe"
        ),
        "Opacity & Transparency": LocalizedSet(
            zh: "透明度设置",
            ja: "不透明度設定",
            ko: "불투명도 설정",
            fr: "Opacité & Transparence",
            es: "Opacidad y Transparencia",
            de: "Deckkraft & Transparenz"
        ),
        "Audio & Privacy Notes": LocalizedSet(
            zh: "音频与隐私说明",
            ja: "音声とプライバシーに関する注意",
            ko: "오디오 및 개인정보 안내",
            fr: "Audio & Confidentialité",
            es: "Audio y Privacidad",
            de: "Audio- & Datenschutzhinweise"
        ),
        "Hide window during screen sharing": LocalizedSet(
            zh: "屏幕共享时隐藏窗口",
            ja: "画面共有中にウィンドウを隠す",
            ko: "화면 공유 중 창 숨기기",
            fr: "Masquer la fenêtre lors du partage d'écran",
            es: "Ocultar ventana al compartir pantalla",
            de: "Fenster bei Bildschirmfreigabe ausblenden"
        ),
        "Built-in Google Drive OAuth is ready — just click Connect above.": LocalizedSet(
            zh: "内置 Google Drive OAuth 已就绪 — 直接点击上方连接即可。",
            ja: "組み込み Google ドライブ OAuth の準備が完了しています — 上の「接続」をクリックしてください。",
            ko: "기본 내장 Google 드라이브 OAuth가 준비되었습니다 — 위의 연결 버튼을 클릭하세요.",
            fr: "OAuth Google Drive intégré prêt — cliquez simplement sur Connecter ci-dessus.",
            es: "OAuth de Google Drive integrado listo: haz clic en Conectar arriba.",
            de: "Integriertes Google Drive OAuth ist bereit — klicke oben einfach auf Verbinden."
        ),
        "Using your own Google Cloud OAuth Client credentials.": LocalizedSet(
            zh: "当前正在使用您自己的 Google Cloud OAuth 客户端凭据。",
            ja: "ご自身の Google Cloud OAuth クライアント認証情報を使用しています。",
            ko: "사용자 본인의 Google Cloud OAuth 클라이언트 자격 증명을 사용 중입니다.",
            fr: "Utilisation de vos propres identifiants client OAuth Google Cloud.",
            es: "Usando tus propias credenciales de cliente OAuth de Google Cloud.",
            de: "Verwendet deine eigenen Google Cloud OAuth-Client-Anmeldedaten."
        ),
        "Custom OAuth Client (Advanced)": LocalizedSet(
            zh: "自定义 OAuth 客户端 (高级)",
            ja: "カスタム OAuth クライアント (詳細設定)",
            ko: "사용자 지정 OAuth 클라이언트 (고급)",
            fr: "Client OAuth personnalisé (Avancé)",
            es: "Cliente OAuth personalizado (Avanzado)",
            de: "Eigener OAuth-Client (Erweitert)"
        ),
        // MARK: - Live Microphone Hot-Toggle
        "Toggle capturing your own voice via Microphone anytime (off by default to preserve Bluetooth audio quality)": LocalizedSet(
            zh: "随时开关麦克风以录入自己的声音（默认关闭以保持蓝牙耳机音质）",
            ja: "通話中でもいつでもマイク録音をオン/オフできます（Bluetooth 音質維持のため既定はオフ）",
            ko: "회의 중 언제든지 마이크 녹음을 켜거나 끌 수 있습니다 (블루투스 음질 유지를 위해 기본값 끔)",
            fr: "Activer/désactiver votre microphone à tout moment (désactivé par défaut pour préserver l'audio Bluetooth)",
            es: "Activa o desactiva tu micrófono en cualquier momento (desactivado por defecto para conservar el audio Bluetooth)",
            de: "Eigenes Mikrofon jederzeit ein-/ausschalten (standardmäßig aus für beste Bluetooth-Audioqualität)"
        ),
        "Toggle Microphone": LocalizedSet(
            zh: "开启 / 关闭麦克风",
            ja: "マイクのオン / オフ",
            ko: "마이크 켜기 / 끄기",
            fr: "Activer / Désactiver le micro",
            es: "Activar / Desactivar micrófono",
            de: "Mikrofon ein / aus"
        ),
        "Microphone permission denied. Enable it in System Settings > Privacy & Security > Microphone.": LocalizedSet(
            zh: "缺少麦克风权限。请在 系统设置 > 隐私与安全性 > 麦克风 中启用权限。",
            ja: "マイクの権限がありません。「システム設定 > プライバシーとセキュリティ > マイク」で許可してください。",
            ko: "마이크 권한이 거부되었습니다. 시스템 설정 > 개인정보 보호 및 보안 > 마이크에서 허용해 주세요.",
            fr: "Autorisation du microphone refusée. Activez-la dans Réglages Système > Confidentialité et sécurité > Microphone.",
            es: "Permiso de micrófono denegado. Actívalo en Ajustes del Sistema > Privacidad y seguridad > Micrófono.",
            de: "Mikrofonberechtigung verweigert. Aktiviere sie unter Systemeinstellungen > Datenschutz & Sicherheit > Mikrofon."
        ),
        "Unable to enable Microphone: {0}": LocalizedSet(
            zh: "无法开启麦克风：{0}",
            ja: "マイクを有効にできません：{0}",
            ko: "마이크를 켤 수 없습니다: {0}",
            fr: "Impossible d'activer le microphone : {0}",
            es: "No se pudo activar el micrófono: {0}",
            de: "Mikrofon konnte nicht aktiviert werden: {0}"
        ),
        // MARK: - Presentation Teleprompter
        "Questions": LocalizedSet(
            zh: "提问建议",
            ja: "質問ガイド",
            ko: "질문 도우미",
            fr: "Questions",
            es: "Preguntas",
            de: "Fragen"
        ),
        "Script": LocalizedSet(
            zh: "演讲提词",
            ja: "プレゼン原稿",
            ko: "발표 대본",
            fr: "Script",
            es: "Guion",
            de: "Skript"
        ),
        "Edit": LocalizedSet(
            zh: "编辑",
            ja: "編集",
            ko: "편집",
            fr: "Modifier",
            es: "Editar",
            de: "Bearbeiten"
        ),
        "Read": LocalizedSet(
            zh: "阅读",
            ja: "閲覧",
            ko: "읽기",
            fr: "Lire",
            es: "Leer",
            de: "Lesen"
        ),
        "Start Reading": LocalizedSet(
            zh: "开始阅读",
            ja: "読み上げ開始",
            ko: "읽기 시작",
            fr: "Commencer",
            es: "Empezar a leer",
            de: "Lesen starten"
        ),
        "Auto": LocalizedSet(
            zh: "自动",
            ja: "自動",
            ko: "자동",
            fr: "Auto",
            es: "Auto",
            de: "Auto"
        ),
        "Voice": LocalizedSet(
            zh: "语音",
            ja: "音声",
            ko: "음성",
            fr: "Voix",
            es: "Voz",
            de: "Stimme"
        ),
        "Reset": LocalizedSet(
            zh: "重置",
            ja: "リセット",
            ko: "초기화",
            fr: "Réinitialiser",
            es: "Restablecer",
            de: "Zurücksetzen"
        ),
        "Click any word to jump": LocalizedSet(
            zh: "点击任意词即可跳转到该位置",
            ja: "任意の単語をクリックしてその位置へ移動",
            ko: "아무 단어나 클릭하면 해당 위치로 이동합니다",
            fr: "Cliquez sur n'importe quel mot pour y accéder",
            es: "Haz clic en cualquier palabra para saltar allí",
            de: "Auf ein beliebiges Wort klicken, um dorthin zu springen"
        ),
        "Paste or type your presentation script here...": LocalizedSet(
            zh: "在此粘贴或输入演讲稿内容...",
            ja: "プレゼン原稿をここに貼り付けるか入力してください...",
            ko: "발표 대본을 여기에 붙여넣거나 입력하세요...",
            fr: "Collez ou saisissez votre texte de présentation ici...",
            es: "Pega o escribe aquí tu guion de presentación...",
            de: "Präsentationstext hier einfügen oder eingeben..."
        ),
        "Already-read text dims while the current phrase stays brightly highlighted.": LocalizedSet(
            zh: "已读文字会自动变暗，当前句与正在读的词保持高亮。",
            ja: "読み終えた文字は暗くなり、現在のフレーズが明るく強調表示されます。",
            ko: "이미 읽은 텍스트는 흐려지고 현재 읽는 구절이 밝게 강조됩니다.",
            fr: "Le texte déjà lu s'estompe tandis que le passage en cours reste mis en évidence.",
            es: "El texto ya leído se atenúa mientras la frase actual permanece destacada.",
            de: "Bereits gelesener Text wird abgedunkelt, während die aktuelle Stelle hell hervorgehoben bleibt."
        ),
        "No presentation script yet.": LocalizedSet(
            zh: "暂无演讲稿内容。",
            ja: "プレゼン原稿がまだありません。",
            ko: "아직 발표 대본이 없습니다.",
            fr: "Aucun script de présentation pour le moment.",
            es: "Aún no hay guion de presentación.",
            de: "Noch kein Präsentationsskript vorhanden."
        ),
        "Speech Recognition": LocalizedSet(
            zh: "语音识别",
            ja: "音声認識",
            ko: "음성 인식",
            fr: "Reconnaissance vocale",
            es: "Reconocimiento de voz",
            de: "Spracherkennung"
        ),
        "Language": LocalizedSet(
            zh: "语言",
            ja: "言語",
            ko: "언어",
            fr: "Langue",
            es: "Idioma",
            de: "Sprache"
        ),
        "Apple Speech (On-device)": LocalizedSet(
            zh: "Apple 语音识别 (本地)",
            ja: "Apple 音声認識 (オンデバイス)",
            ko: "Apple 음성 인식 (기기 내 처리)",
            fr: "Apple Speech (Sur l'appareil)",
            es: "Apple Speech (En el dispositivo)",
            de: "Apple Speech (Lokal)"
        ),
        "Gemini Live (Bilingual)": LocalizedSet(
            zh: "Gemini Live (双语混合)",
            ja: "Gemini Live (バイリンガル)",
            ko: "Gemini Live (이중 언어)",
            fr: "Gemini Live (Bilingue)",
            es: "Gemini Live (Bilingüe)",
            de: "Gemini Live (Zweisprachig)"
        ),
        "Listening...": LocalizedSet(
            zh: "正在聆听...",
            ja: "聞き取り中...",
            ko: "듣는 중...",
            fr: "Écoute en cours...",
            es: "Escuchando...",
            de: "Hört zu..."
        ),
        "Using meeting mic": LocalizedSet(
            zh: "正在复用会议麦克风",
            ja: "会議マイクを共有中",
            ko: "회의 마이크 공유 사용 중",
            fr: "Utilise le micro de la réunion",
            es: "Usando el micro de la reunión",
            de: "Nutzt das Meeting-Mikrofon"
        ),
        "Voice track requires microphone permission.": LocalizedSet(
            zh: "语音跟随需要麦克风权限。",
            ja: "音声追従にはマイクの権限が必要です。",
            ko: "음성 추적에는 마이크 권한이 필요합니다.",
            fr: "Le suivi vocal nécessite l'autorisation du microphone.",
            es: "El seguimiento por voz requiere permiso de micrófono.",
            de: "Die Sprachverfolgung erfordert Mikrofonberechtigung."
        ),
        "Voice track requires Speech Recognition permission in System Settings.": LocalizedSet(
            zh: "语音跟随需要在“系统设置”中开启“语音识别”权限。",
            ja: "音声追従にはシステム設定で音声認識の権限が必要です。",
            ko: "음성 추적에는 시스템 설정의 음성 인식 권한이 필요합니다.",
            fr: "Le suivi vocal nécessite l'autorisation de reconnaissance vocale dans les Réglages Système.",
            es: "El seguimiento por voz requiere permiso de reconocimiento de voz en Ajustes del Sistema.",
            de: "Die Sprachverfolgung erfordert die Spracherkennungsberechtigung in den Systemeinstellungen."
        ),
        "Gemini Live voice tracking requires a Gemini API Key in Settings.": LocalizedSet(
            zh: "Gemini Live 语音跟随需要在设置中配置 Gemini API Key。",
            ja: "Gemini Live 音声追従には設定で Gemini API Key が必要です。",
            ko: "Gemini Live 음성 추적은 설정에 Gemini API Key가 필요합니다.",
            fr: "Le suivi vocal Gemini Live nécessite une clé API Gemini dans les Paramètres.",
            es: "El seguimiento por voz de Gemini Live requiere una clave API de Gemini en Ajustes.",
            de: "Die Gemini-Live-Sprachverfolgung erfordert einen Gemini-API-Schlüssel in den Einstellungen."
        ),
        "Decrease font size": LocalizedSet(
            zh: "减小字号",
            ja: "文字サイズを小さくする",
            ko: "글자 크기 줄이기",
            fr: "Réduire la taille de police",
            es: "Reducir tamaño de fuente",
            de: "Schriftgröße verkleinern"
        ),
        "Increase font size": LocalizedSet(
            zh: "增大字号",
            ja: "文字サイズを大きくする",
            ko: "글자 크기 키우기",
            fr: "Augmenter la taille de police",
            es: "Aumentar tamaño de fuente",
            de: "Schriftgröße vergrößern"
        ),
        "Words per minute": LocalizedSet(
            zh: "每分钟字数 (WPM)",
            ja: "毎分単語数 (WPM)",
            ko: "분당 단어 수 (WPM)",
            fr: "Mots par minute",
            es: "Palabras por minuto",
            de: "Wörter pro Minute"
        ),
        "{0} words · ~{1}": LocalizedSet(
            zh: "{0} 词 · 约 {1}",
            ja: "{0} 語 · 約 {1}",
            ko: "{0}단어 · 약 {1}",
            fr: "{0} mots · ~{1}",
            es: "{0} palabras · ~{1}",
            de: "{0} Wörter · ~{1}"
        ),
        "Microphone is shared read-only cleanly with online meetings": LocalizedSet(
            zh: "麦克风以只读方式安全共享，不会干扰线上会议通话",
            ja: "マイクは読み取り専用で安全に共有され、オンライン会議に影響しません",
            ko: "마이크는 읽기 전용으로 안전하게 공유되어 온라인 회의에 영향을 주지 않습니다",
            fr: "Le microphone est partagé en lecture seule sans perturber les réunions en ligne",
            es: "El micrófono se comparte solo lectura sin afectar a las reuniones en línea",
            de: "Das Mikrofon wird schreibgeschützt geteilt und stört Online-Meetings nicht"
        ),
        "Markdown cues: # Slide headers, > Notes, and [inline cues] are skipped while reading; **bold** adds emphasis.": LocalizedSet(
            zh: "支持 Markdown：# 幻灯片标题、> 备注 与 [提示语] 阅读时自动跳过，**加粗** 用于强调。",
            ja: "Markdown対応：# スライド見出し、> メモ、[合図] は読み上げ時にスキップ、**太字** で強調できます。",
            ko: "Markdown 지원: # 슬라이드 제목, > 메모, [큐 노트]는 읽을 때 자동 건너뛰며 **굵게**로 강조합니다.",
            fr: "Markdown : # Titres de diapo, > Notes et [indications] sont ignorés à la lecture ; **gras** met en valeur.",
            es: "Markdown: # Títulos de diapositiva, > Notas y [indicaciones] se omiten al leer; **negrita** destaca.",
            de: "Markdown: # Folien-Titel, > Notizen und [Regiehinweise] werden übersprungen; **fett** hebt hervor."
        ),
        "Insert Sample": LocalizedSet(
            zh: "插入示例",
            ja: "サンプル挿入",
            ko: "샘플 삽입",
            fr: "Insérer un exemple",
            es: "Insertar ejemplo",
            de: "Beispiel einfügen"
        ),
        "Click to jump to this section": LocalizedSet(
            zh: "点击跳转到此部分",
            ja: "クリックしてこのセクションへ移動",
            ko: "클릭하여 이 섹션으로 이동",
            fr: "Cliquer pour aller à cette section",
            es: "Haz clic para saltar a esta sección",
            de: "Klicken, um zu diesem Abschnitt zu springen"
        ),
        "Import": LocalizedSet(
            zh: "导入文件",
            ja: "読み込む",
            ko: "가져오기",
            fr: "Importer",
            es: "Importar",
            de: "Importieren"
        ),
        "Import script from file (.md, .txt)": LocalizedSet(
            zh: "从文件导入演讲稿 (.md, .txt)",
            ja: "ファイルから原稿を読み込む (.md, .txt)",
            ko: "파일에서 대본 가져오기 (.md, .txt)",
            fr: "Importer un script depuis un fichier (.md, .txt)",
            es: "Importar guion desde archivo (.md, .txt)",
            de: "Skript aus Datei importieren (.md, .txt)"
        ),
        "The selected file is empty.": LocalizedSet(
            zh: "所选文件内容为空。",
            ja: "選択したファイルは空です。",
            ko: "선택한 파일이 비어 있습니다.",
            fr: "Le fichier sélectionné est vide.",
            es: "El archivo seleccionado está vacío.",
            de: "Die ausgewählte Datei ist leer."
        ),
        "File is too large (max 2 MB).": LocalizedSet(
            zh: "文件过大（最大 2 MB）。",
            ja: "ファイルサイズが大きすぎます（最大 2 MB）。",
            ko: "파일이 너무 큽니다 (최대 2 MB).",
            fr: "Le fichier est trop volumineux (max 2 Mo).",
            es: "El archivo es demasiado grande (máx. 2 MB).",
            de: "Datei ist zu groß (max. 2 MB)."
        ),
        "Unable to read the selected file.": LocalizedSet(
            zh: "无法读取所选文件。",
            ja: "選択したファイルを読み込めません。",
            ko: "선택한 파일을 읽을 수 없습니다.",
            fr: "Impossible de lire le fichier sélectionné.",
            es: "No se puede leer el archivo seleccionado.",
            de: "Ausgewählte Datei konnte nicht gelesen werden."
        ),
        "Open Settings": LocalizedSet(
            zh: "打开设置",
            ja: "設定を開く",
            ko: "설정 열기",
            fr: "Ouvrir les réglages",
            es: "Abrir ajustes",
            de: "Einstellungen öffnen"
        )
    ]
}
