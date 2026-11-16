#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-}"
if [[ "$MODE" != "--confirm" && "$MODE" != "--archive-only" ]]; then
  echo "Usage: bash scripts/archive-testflight.sh --confirm|--archive-only" >&2
  exit 1
fi

PROJECT=Ooko.xcodeproj
SCHEME=Ooko
TEAM_ID=WZRRA4NFBY
BUILD_DIR=build/testflight
ARCHIVE="$BUILD_DIR/Ooko.xcarchive"
DIRTY_PATHS=(Ooko OokoTests Ooko.xcodeproj project.yml scripts docs CLAUDE.md README.md)

if [[ "${ALLOW_DIRTY_DEPLOY:-}" != "1" ]]; then
  dirty="$(git status --porcelain -- "${DIRTY_PATHS[@]}" 2>/dev/null || true)"
  if [[ -n "$dirty" ]]; then
    echo "✗ Uncommitted changes — commit first, or ALLOW_DIRTY_DEPLOY=1:" >&2
    echo "$dirty" | sed 's/^/    /' >&2
    exit 1
  fi
fi

read_env_from_file() {
  local name="$1" file="$2" val=""
  [[ -f "$file" ]] || { printf '%s' ""; return; }
  val="$(grep -E "^[[:space:]]*(export[[:space:]]+)?${name}[[:space:]]*=" "$file" \
         | tail -n1 | cut -d= -f2- \
         | sed -E 's/^[[:space:]]*//; s/[[:space:]]*$//; s/^"(.*)"$/\1/; s/^'\''(.*)'\''$/\1/' || true)"
  printf '%s' "$val"
}

read_env() {
  # Two statements: bash 3.2 (macOS) expands every word of one `local` line
  # before assigning, so `${!name}` on the same line never saw `name`.
  local name="$1"
  local val="${!name:-}"
  [[ -z "$val" ]] && val="$(read_env_from_file "$name" .env.local)"
  if [[ -z "$val" ]]; then
    case "$name" in
      OOKO_ASC_KEY_ID) val="$(read_env_from_file KONTEKS_ASC_KEY_ID .env.local)" ;;
      OOKO_ASC_ISSUER_ID) val="$(read_env_from_file KONTEKS_ASC_ISSUER_ID .env.local)" ;;
    esac
  fi
  if [[ -z "$val" && -f ../konteks-ios/.env.local ]]; then
    case "$name" in
      OOKO_ASC_KEY_ID) val="$(read_env_from_file KONTEKS_ASC_KEY_ID ../konteks-ios/.env.local)" ;;
      OOKO_ASC_ISSUER_ID) val="$(read_env_from_file KONTEKS_ASC_ISSUER_ID ../konteks-ios/.env.local)" ;;
    esac
  fi
  printf '%s' "$val"
}

KEY_ID="$(read_env OOKO_ASC_KEY_ID)"
ISSUER_ID="$(read_env OOKO_ASC_ISSUER_ID)"
KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8"

AUTH_ARGS=()
if [[ -n "$KEY_ID" && -n "$ISSUER_ID" && -f "$KEY_PATH" ]]; then
  AUTH_ARGS=(-allowProvisioningUpdates
             -authenticationKeyPath "$KEY_PATH"
             -authenticationKeyID "$KEY_ID"
             -authenticationKeyIssuerID "$ISSUER_ID")
elif [[ "$MODE" == "--confirm" ]]; then
  echo "✗ App Store Connect API key not configured." >&2
  echo "  See docs/TESTFLIGHT-RELEASE.md" >&2
  exit 1
else
  echo "! No ASC API key — archive will use local signing only."
fi

# Prefer the app target version from project.yml (pbxproj has project-level first).
BUILD_NUM="$(awk '/PRODUCT_BUNDLE_IDENTIFIER: com.gsv.ooko$/{in_app=1} in_app && /CURRENT_PROJECT_VERSION:/{gsub(/"/,"",$2); print $2; exit}' project.yml)"
MARKETING="$(awk '/PRODUCT_BUNDLE_IDENTIFIER: com.gsv.ooko$/{in_app=1} in_app && /MARKETING_VERSION:/{gsub(/"/,"",$2); print $2; exit}' project.yml)"
if [[ -z "$BUILD_NUM" ]]; then
  BUILD_NUM="$(grep -o 'CURRENT_PROJECT_VERSION = [^;]*' "$PROJECT/project.pbxproj" | tail -1 | cut -d' ' -f3)"
fi
if [[ -z "$MARKETING" ]]; then
  MARKETING="$(grep -o 'MARKETING_VERSION = [^;]*' "$PROJECT/project.pbxproj" | tail -1 | cut -d' ' -f3)"
fi
SHA="$(git rev-parse --short HEAD)"
echo "→ Ooko ${MARKETING} (${BUILD_NUM}) @ ${SHA} — mode: ${MODE#--}"

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

echo "→ Archiving (Release, generic iOS device)…"
xcodebuild archive \
  -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" \
  ${AUTH_ARGS[@]+"${AUTH_ARGS[@]}"} \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  -quiet
echo "✓ Archived → $ARCHIVE"

# Cloud API keys must never ship. sync-secrets.sh blanks them for Release
# builds; check both the generated source and the archived binary.
if grep -Eq 'APIKey: String = "[^"]+"' Ooko/Generated/Secrets.swift 2>/dev/null; then
  echo "✗ Ooko/Generated/Secrets.swift holds an API key after a Release build. Not uploading." >&2
  exit 1
fi
APP_BINARY="$ARCHIVE/Products/Applications/Ooko.app/Ooko"
for name in GEMINI_API_KEY OPENAI_API_KEY XAI_API_KEY; do
  secret="$(read_env_from_file "$name" .env.local)"
  if [[ -n "$secret" && -f "$APP_BINARY" ]] && grep -aqF -- "$secret" "$APP_BINARY"; then
    echo "✗ $name is inside the archived app binary. Not uploading." >&2
    exit 1
  fi
done
echo "✓ No API keys in the archive"

if [[ "$MODE" == "--archive-only" ]]; then
  echo "✓ Archive-only mode: stopping before export/upload."
  exit 0
fi

cat > "$BUILD_DIR/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>upload</string>
    <key>teamID</key><string>${TEAM_ID}</string>
    <key>signingStyle</key><string>automatic</string>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>uploadSymbols</key><true/>
    <key>iCloudContainerEnvironment</key><string>Production</string>
</dict>
</plist>
PLIST

echo "→ Exporting + uploading to App Store Connect…"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" \
  -exportPath "$BUILD_DIR/export" \
  "${AUTH_ARGS[@]}"

echo "✓ Uploaded Ooko ${MARKETING} (${BUILD_NUM})."
echo "  Apple processing takes ~5–15 min, then it appears in TestFlight."
echo "  Open on phone: https://testflight.apple.com/v1/app/6792411014"
