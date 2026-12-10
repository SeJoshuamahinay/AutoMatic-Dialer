#!/usr/bin/env bash
# ──────────────────────────────────────────────────────────────────────────────
# Lenderly Dialer — interactive release build script
#
# Usage:
#   bash scripts/build.sh [env]
#
# Arguments:
#   env  — Target environment: local | dev | prod  (default: prod)
#
# Prompts for bump type (major / minor / bug), then:
#   1. Bumps pubspec.yaml version
#   2. Runs flutter build apk --release
#   3. Copies APK to build/.../lenderly-dialer-vX.Y.Z-YYYYMMDD.apk
# ──────────────────────────────────────────────────────────────────────────────
set -euo pipefail

# Fail before bumping, so a missing SDK never leaves pubspec.yaml half-released.
command -v flutter >/dev/null || { echo "✖ flutter not found on PATH. Add <flutter-sdk>/bin to PATH and retry."; exit 1; }

# ── Platform helpers (Git Bash / macOS / Linux) ────────────────────────────────
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) IS_WINDOWS=1 ;;
  *)                    IS_WINDOWS=0 ;;
esac

open_url() {
  if [[ "$IS_WINDOWS" == 1 ]]; then
    rundll32.exe url.dll,FileProtocolHandler "$1"
  else
    open "$1"
  fi
}

copy_to_clipboard() {
  if [[ "$IS_WINDOWS" == 1 ]]; then
    clip
  else
    pbcopy
  fi
}

# Prefer a real Python 3; skip the Microsoft Store stub in WindowsApps.
PYTHON_BIN=""
for candidate in python3 python; do
  candidate_path=$(command -v "$candidate" 2>/dev/null) || continue
  case "$candidate_path" in */WindowsApps/*) continue ;; esac
  if "$candidate" -c 'import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)' >/dev/null 2>&1; then
    PYTHON_BIN="$candidate"
    break
  fi
done

# ── Config ─────────────────────────────────────────────────────────────────────
ENV="${1:-prod}"
PUBSPEC="pubspec.yaml"
APK_SRC="build/app/outputs/flutter-apk/app-release.apk"
APK_DIR="build/app/outputs/flutter-apk"

# ── Read current version ────────────────────────────────────────────────────────
CURRENT_LINE=$(grep '^version:' "$PUBSPEC")
VERSION_FULL=$(echo "$CURRENT_LINE" | sed 's/version: //')          # e.g. 2.0.0+5
CURRENT=$(echo "$VERSION_FULL" | sed 's/+.*//')                      # e.g. 2.0.0
BUILD_NUM=$(echo "$VERSION_FULL" | sed 's/.*+//')                    # e.g. 5

IFS='.' read -r MAJOR MINOR PATCH <<< "$CURRENT"

echo ""
echo "╔══════════════════════════════════════╗"
echo "║   Lenderly Dialer — Release Build    ║"
echo "╚══════════════════════════════════════╝"
echo ""
echo "  Current version : $CURRENT  (build #$BUILD_NUM)"
echo "  Environment     : $ENV"
echo ""

# ── Ask bump type ───────────────────────────────────────────────────────────────
echo "  Bump type?"
echo "    1) major  — breaking change  (e.g. $((MAJOR+1)).0.0)"
echo "    2) minor  — new feature      (e.g. $MAJOR.$((MINOR+1)).0)"
echo "    3) bug    — patch fix        (e.g. $MAJOR.$MINOR.$((PATCH+1)))"
echo ""
read -rp "  Enter 1, 2 or 3: " CHOICE

case "$CHOICE" in
  1) MAJOR=$((MAJOR+1)); MINOR=0; PATCH=0 ;;
  2) MINOR=$((MINOR+1)); PATCH=0 ;;
  3) PATCH=$((PATCH+1)) ;;
  *)
    echo "❌  Invalid choice. Aborting."
    exit 1
    ;;
esac

NEW_VER="$MAJOR.$MINOR.$PATCH"
NEW_BUILD=$((BUILD_NUM+1))

echo ""
echo "  New version : $NEW_VER  (build #$NEW_BUILD)"
echo ""
read -rp "  Proceed? [y/N] " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
  echo "  Aborted."
  exit 0
fi

# ── Bump pubspec.yaml ────────────────────────────────────────────────────────────
echo ""
echo "▶ Bumping pubspec.yaml …"
sed -i.bak "s/^version: .*/version: $NEW_VER+$NEW_BUILD/" "$PUBSPEC" && rm -f "$PUBSPEC.bak"  # -i.bak works on GNU and BSD sed
echo "  ✔ version: $NEW_VER+$NEW_BUILD"

# ── Flutter build ────────────────────────────────────────────────────────────────
echo ""
echo "▶ Building release APK  (ENV=$ENV, APP_VERSION=$NEW_VER) …"
cp "$PUBSPEC" "$PUBSPEC.pre-build"
if ! flutter build apk --release \
  --dart-define=ENVIRONMENT="$ENV" \
  --dart-define=APP_VERSION="$NEW_VER"; then
  mv -f "$PUBSPEC.pre-build" "$PUBSPEC"
  echo ""
  echo "✖  Build failed — pubspec.yaml restored to $CURRENT+$BUILD_NUM"
  exit 1
fi
rm -f "$PUBSPEC.pre-build"

# ── Rename APK ───────────────────────────────────────────────────────────────────
DATE=$(date +%Y%m%d)
APK_DEST="$APK_DIR/lenderly-dialer-v${NEW_VER}-${DATE}.apk"

cp "$APK_SRC" "$APK_DEST"

# ── Upload to SharePoint ─────────────────────────────────────────────────────
SHAREPOINT_DEST="lenderly:Infrastructure/APK FOLDER/version $NEW_VER"
echo ""
echo "▶ Uploading to SharePoint …"
SHARE_LINK=""
if ! command -v rclone >/dev/null 2>&1; then
  UPLOAD_STATUS="⚠  rclone not installed (APK saved locally)"
  echo "  ⚠  rclone not found on PATH — skipping upload."
elif rclone copy "$APK_DEST" "$SHAREPOINT_DEST" --progress; then
  UPLOAD_STATUS="✔ Uploaded to SharePoint"
  echo ""
  echo "▶ Generating shareable link …"
  APK_NAME=$(basename "$APK_DEST")
  LINK_ERR=$(mktemp)
  SHARE_LINK=$(rclone link "$SHAREPOINT_DEST/$APK_NAME" --onedrive-link-scope organization 2>"$LINK_ERR" || echo "")
  if [[ -n "$SHARE_LINK" ]]; then
    echo "  ✔ $SHARE_LINK"
  else
    echo "  ⚠  Could not generate link:"
    cat "$LINK_ERR"
  fi
  rm -f "$LINK_ERR"
else
  UPLOAD_STATUS="⚠  SharePoint upload failed (APK saved locally)"
fi

# ── Send release email (reusable) ───────────────────────────────────────────
_send_release_email() {
  local ver="$1" link="$2"
  local subject="New Update Available: Dialer v${ver}"
  local body
body="Hi Team,

A new update for the Dialer (v${ver}) is now available!

What's New:
- Performance Optimization: Compressed and optimized for a much lighter, faster experience.
- UI Updates: Minor user interface tweaks for smoother navigation.

How to Download & Log In:
1. Download: Please use Outlook to access and click the download link below.
2. Login: Once installed, use your Symphony account credentials to log in to the app.

Please click the link below to download version ${ver} as soon as possible to ensure everything runs smoothly and to avoid any work disruptions.

Download: ${link}

Let us know if you run into any issues!
Email us for support and questions to it@lenderly.ph

Best Regards,
Joshua Mahinay
Full Stack Software Engineer

WhatsApp: +639669426920
Email: jMahinay@lenderly.ph"
  local mailto_url
  if [[ -z "$PYTHON_BIN" ]]; then
    echo "  ⚠  Python 3 not found — open the email manually for v${ver}:"
    echo "     $link"
    return 0
  fi
  mailto_url=$("$PYTHON_BIN" -c "
import urllib.parse, sys
print('mailto:FieldCollector@lenderly.ph,Payments@lenderly.ph?cc=management@lenderly.ph&subject=' +
      urllib.parse.quote(sys.argv[1]) + '&body=' + urllib.parse.quote(sys.argv[2]))
" "$subject" "$body")
  echo ""
  echo "▶ Opening Outlook with pre-filled email …"
  open_url "$mailto_url"
  echo "  ✔ Outlook opened — review and hit Send"
}

# ── Prompt to send / redo email ──────────────────────────────────────────────
if [[ -n "$SHARE_LINK" ]]; then
  while true; do
    echo ""
    read -rp "  Send release email? [Y/n] " SEND_EMAIL
    [[ "$SEND_EMAIL" =~ ^[Nn]$ ]] && break
    _send_release_email "$NEW_VER" "$SHARE_LINK"
    echo ""
    read -rp "  Redo / resend email? [y/N] " REDO_EMAIL
    [[ ! "$REDO_EMAIL" =~ ^[Yy]$ ]] && break
  done
fi

# ── Artisan commands ────────────────────────────────────────────────────────
if [[ -n "$SHARE_LINK" ]]; then
  echo ""
  echo "╔══════════════════════════════════════════════════════════════════════╗"
  echo "║  Run these on SSH via php artisan tinker                             ║"
  echo "╠══════════════════════════════════════════════════════════════════════╣"
  echo "║                                                                      ║"
  echo "║  php artisan tinker --execute=\"App\Models\Setting::setValue(         ║"
  echo "║    'lenderly_dialer_min_version', '$NEW_VER'                         ║"
  echo "║  );\"                                                                 ║"
  echo "║                                                                      ║"
  echo "║  php artisan tinker --execute=\"App\Models\Setting::setValue(         ║"
  echo "║    'lenderly_dialer_update_url', '$SHARE_LINK'                       ║"
  echo "║  );\"                                                                 ║"
  echo "║                                                                      ║"
  echo "╚══════════════════════════════════════════════════════════════════════╝"
  echo "  ✔  Commands copied to clipboard — paste into your SSH terminal."
fi

# ── Copy tinker commands to clipboard ─────────────────────────────────
if [[ -n "$SHARE_LINK" ]]; then
  copy_to_clipboard <<TINKER
cd site/wwwroot/ && php artisan tinker --execute="App\Models\Setting::setValue('lenderly_dialer_min_version', '$NEW_VER');"
cd site/wwwroot/ && php artisan tinker --execute="App\Models\Setting::setValue('lenderly_dialer_update_url', '$SHARE_LINK');"
TINKER
fi

echo ""
echo "╔══════════════════════════════════════════════════════════════╗"
echo "║  ✔  Build complete                                           ║"
echo "╠══════════════════════════════════════════════════════════════╣"
printf "║  Version  : %-49s║\n" "$NEW_VER  (build #$NEW_BUILD)"
printf "║  APK      : %-49s║\n" "$(basename "$APK_DEST")"
printf "║  Upload   : %-49s║\n" "$UPLOAD_STATUS"
echo "╚══════════════════════════════════════════════════════════════╝"
echo ""
