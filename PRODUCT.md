# Product Context — Meeting Live Translator

- **Purpose:** Native macOS live meeting interpreter & context summarizer for any online meeting software (Google Meet, Zoom, Microsoft Teams, Slack, Discord, browser audio).
- **Primary Surface Mode:** `Operate` (real-time work utility used concurrently during live meetings).
- **Architecture:**
  - macOS audio capture via `ScreenCaptureKit` (system audio or per-app) + optional `AVAudioEngine` microphone, converted to `16kHz` mono `Int16` PCM with RMS Silence Gate.
  - WebSocket 1 (`models/gemini-4-live-translate`, Google AI Studio Free Tier: `20K TPM`, `Unlimited RPD`): streams audio and emits `inputAudioTranscription` (EN) + `outputAudioTranscription` (VI).
  - WebSocket 2 (`models/gemini-4-live`, `TEXT` modality, Google AI Studio Free Tier: `65K TPM`, `Unlimited RPD`): periodic rolling summary in Vietnamese.
- **Display Modes:**
  - **Full Mode** (default `920×620` min, `1120×740` default): Dual-track EN/VI transcript + bottom Vietnamese context summary. Unpinned by default so `Cmd+Tab` works naturally.
  - **Mini PiP Mode** (`⌘⇧M`, `500×115` min): Compact translucent floating subtitle bar pinned above meeting windows.
  - **Screen-Share Privacy:** Optional `NSWindow.sharingType = .none` hides the window during screen sharing (and macOS screenshots).
