#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="MeetingLiveTranslator"
BUNDLE_ID="com.quangnguyen.meeting-live-translator"
APP_VERSION="${APP_VERSION:-0.3.8}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

OPEN_AFTER_BUILD=true
for arg in "$@"; do
  if [[ "$arg" == "--no-open" ]]; then
    OPEN_AFTER_BUILD=false
  fi
done

echo "==> Building $APP_NAME (release)..."
swift build -c release

echo "==> Closing running $APP_NAME instance (if any)..."
pkill -x "$APP_NAME" >/dev/null 2>&1 || true
sleep 0.3

BIN_PATH="$ROOT_DIR/.build/release/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: built binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$ROOT_DIR/Assets/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

if [[ -f "$ROOT_DIR/.env.local" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* || "$line" != *=* ]] && continue
    key="${line%%=*}"
    val="${line#*=}"
    key="${key#"${key%%[![:space:]]*}"}"
    key="${key%"${key##*[![:space:]]}"}"
    val="${val#"${val%%[![:space:]]*}"}"
    val="${val%"${val##*[![:space:]]}"}"
    if [[ "$val" =~ ^\"(.*)\"$ || "$val" =~ ^\'(.*)\'$ ]]; then
      val="${BASH_REMATCH[1]}"
    fi
    if [[ "$key" == "GOOGLE_DRIVE_CLIENT_ID" && -z "${GOOGLE_DRIVE_CLIENT_ID:-}" ]]; then
      export GOOGLE_DRIVE_CLIENT_ID="$val"
    elif [[ "$key" == "GOOGLE_DRIVE_CLIENT_SECRET" && -z "${GOOGLE_DRIVE_CLIENT_SECRET:-}" ]]; then
      export GOOGLE_DRIVE_CLIENT_SECRET="$val"
    fi
  done < "$ROOT_DIR/.env.local"
fi

PLIST_DRIVE_ENTRIES=""
if [[ -n "${GOOGLE_DRIVE_CLIENT_ID:-}" ]]; then
  ESCAPED_ID="$(python3 -c 'import sys, xml.sax.saxutils as u; print(u.escape(sys.argv[1]))' "$GOOGLE_DRIVE_CLIENT_ID")"
  ESCAPED_SECRET="$(python3 -c 'import sys, xml.sax.saxutils as u; print(u.escape(sys.argv[1]))' "${GOOGLE_DRIVE_CLIENT_SECRET:-}")"
  PLIST_DRIVE_ENTRIES="$(cat << DRIVE_EOF
    <key>MLTGoogleDriveClientID</key>
    <string>${ESCAPED_ID}</string>
    <key>MLTGoogleDriveClientSecret</key>
    <string>${ESCAPED_SECRET}</string>
DRIVE_EOF
)"
fi

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>vi</string>
    <key>CFBundleExecutable</key>
    <string>MeetingLiveTranslator</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.quangnguyen.meeting-live-translator</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Meeting Live Translator</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Ứng dụng cần quyền thu âm thanh hệ thống từ cuộc họp (Google Meet, Zoom, Teams...) để tạo transcript và dịch trực tiếp.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Ứng dụng sử dụng Microphone (khi bạn bật tùy chọn + Mic) để ghi lại giọng nói của bạn trong cuộc họp.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Ứng dụng sử dụng nhận dạng giọng nói cục bộ (on-device) cho chế độ đọc thuyết trình để tự động đánh dấu chữ theo nhịp đọc của bạn.</string>
${PLIST_DRIVE_ENTRIES}
</dict>
</plist>
EOF

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_BUNDLE"
touch "$APP_BUNDLE"

echo "==> Resetting stale ScreenCapture TCC permission..."
tccutil reset ScreenCapture "$BUNDLE_ID" >/dev/null 2>&1 || true

echo "==> Done: $APP_BUNDLE"
if [[ "$OPEN_AFTER_BUILD" == true ]]; then
  echo "==> Launching $APP_NAME..."
  open "$APP_BUNDLE"
fi
