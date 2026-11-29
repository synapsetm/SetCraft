#!/usr/bin/env bash
#
# release-mas.sh — baut die Mac-App-Store-Fassung «SetCraft DJ» (Target ohne
# Sparkle, Bundle-ID der iPhone-App) als Release-Archive, exportiert ein
# signiertes .pkg, prueft es und laedt es an App Store Connect (TestFlight
# fuer Mac). Eingereicht wird danach von Hand in App Store Connect.
#
# Laeuft nur aus scripts/release-mac.sh, das DMG und App-Store-Fassung mit
# derselben Version zusammen veroeffentlicht. Direkt aufgerufen bricht der
# Upload ab (Notfall: ALLOW_SINGLE_MAC_RELEASE=1); UPLOAD=0 geht immer, das
# baut und prueft nur lokal.
#
# Vor dem ersten Lauf:
#   - App «SetCraft DJ» in App Store Connect hat die Plattform macOS
#   - scripts/asc-setup-signing-mac.sh (Installer-Zertifikat + Profil)
#   - API-Key wie bei release-ios.sh (~/.appstoreconnect/setcraft.env)
#
# Usage:
#   ./scripts/release-mac.sh                  # so wird veroeffentlicht
#   UPLOAD=0 ./scripts/release-mas.sh         # nur .pkg bauen und lokal pruefen
#
# Version und Build-Nummer kommen immer aus dem Projekt und muessen in beiden
# Mac-Targets gleich sein (scripts/bump-mac-build.sh setzt sie zusammen).

set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_ROOT"

readonly PROJECT="SetCraft.xcodeproj"
readonly SCHEME="SetCraft DJ"
readonly CONFIGURATION="Release"
readonly BUNDLE_ID="ch.buehler.beat.SetCraft.iOS"

readonly BUILD_DIR="$PROJECT_ROOT/build/mas"
readonly ARCHIVE_PATH="$BUILD_DIR/SetCraft-DJ.xcarchive"
readonly EXPORT_DIR="$BUILD_DIR/export"
readonly EXPORT_OPTIONS_PLIST="$PROJECT_ROOT/scripts/ExportOptions-MAS.plist"
readonly UPLOAD="${UPLOAD:-1}"

log()  { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }

# ---------- Auth ------------------------------------------------------------

readonly ASC_ENV_FILE="$HOME/.appstoreconnect/setcraft.env"
if [ -f "$ASC_ENV_FILE" ]; then
    # shellcheck disable=SC1090
    source "$ASC_ENV_FILE"
fi

: "${ASC_API_KEY_ID:?ENV ASC_API_KEY_ID fehlt — z. B. ASC_API_KEY_ID=ABC123...}"
: "${ASC_API_ISSUER_ID:?ENV ASC_API_ISSUER_ID fehlt — UUID aus App Store Connect}"

readonly KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_API_KEY_ID}.p8"
[ -f "$KEY_PATH" ] || fail "API-Key nicht gefunden: $KEY_PATH"

# ---------- Versionen ------------------------------------------------------

# Beide Mac-Targets muessen dieselbe Version tragen, und hochgeladen wird nur
# im Verbund mit dem DMG (scripts/mac-release-lib.sh).
# shellcheck source=scripts/mac-release-lib.sh
source "$PROJECT_ROOT/scripts/mac-release-lib.sh"
if [ "$UPLOAD" = "1" ]; then
    mac_require_combined "./scripts/release-mas.sh" || exit 1
fi
mac_versions || exit 1
readonly MARKETING_VERSION="$MAC_VERSION"
readonly BUILD_NUMBER="$MAC_BUILD"

log "Version: $MARKETING_VERSION (build $BUILD_NUMBER)"
log "Bundle:  $BUNDLE_ID"

# ---------- 1) Archive -----------------------------------------------------

log "Archive bauen …"
rm -rf "$ARCHIVE_PATH"
mkdir -p "$BUILD_DIR"

xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE_PATH" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    archive

# ---------- 1b) Lokalisierung pruefen ---------------------------------------

# Wie in release-ios.sh: nach dem Archive (erst dann gibt es die .stringsdata),
# vor dem Export (bevor eine Build-Nummer bei App Store Connect verbrannt ist).
if [ "${SKIP_L10N_CHECK:-0}" = "1" ]; then
    log "Lokalisierung: uebersprungen (SKIP_L10N_CHECK=1)"
else
    log "Lokalisierung pruefen"
    python3 "$PROJECT_ROOT/scripts/check-localization.py" --target mas \
        || fail "Lokalisierung unvollstaendig (s. o.). Beheben, oder mit SKIP_L10N_CHECK=1 bewusst uebergehen."
fi

# ---------- 2) Export .pkg -------------------------------------------------

log ".pkg exportieren …"
rm -rf "$EXPORT_DIR"

xcodebuild \
    -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS_PLIST" \
    -exportPath "$EXPORT_DIR" \
    -authenticationKeyPath "$KEY_PATH" \
    -authenticationKeyID "$ASC_API_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_API_ISSUER_ID"

PKG_PATH="$(find "$EXPORT_DIR" -maxdepth 1 -name '*.pkg' | head -1)"
[ -n "$PKG_PATH" ] || fail "kein .pkg gefunden in $EXPORT_DIR"
log "Paket: $PKG_PATH"

# ---------- 3) Lokal pruefen ---------------------------------------------

# Was App Review oder der Upload sonst erst nach Minuten meldet: falsche
# Signatur, Sparkle im Bundle, Debug-Berechtigung, Bundle-ID, Version.
# Ausgaben erst einsammeln, dann durchsuchen: `cmd | grep -q` kann unter
# pipefail faelschlich scheitern, wenn grep vor dem Ende der Ausgabe aussteigt.
log "Paket pruefen"
signature="$(pkgutil --check-signature "$PKG_PATH")" || fail "Paket ist nicht signiert."
grep -q "3rd Party Mac Developer Installer\|Mac Installer Distribution" <<<"$signature" \
    || fail "Paket ist nicht mit dem Installer-Zertifikat signiert."

expanded="$(mktemp -d -t setcraft-mas-pkg)"
trap 'rm -rf "$expanded"' EXIT
pkgutil --expand-full "$PKG_PATH" "$expanded/pkg" >/dev/null
APP="$(find "$expanded/pkg" -maxdepth 5 -name '*.app' -type d -prune | head -1)"
[ -n "$APP" ] || fail "keine App im Paket gefunden."

plist="$APP/Contents/Info.plist"
got_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")"
got_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
got_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
[ "$got_id" = "$BUNDLE_ID" ] || fail "Bundle-ID ist $got_id, erwartet $BUNDLE_ID."
[ "$got_build" = "$BUILD_NUMBER" ] || fail "Build ist $got_build, erwartet $BUILD_NUMBER."
/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$plist" >/dev/null 2>&1 \
    && fail "Sparkle-Konfiguration (SUFeedURL) im Store-Bundle."
[ -e "$APP/Contents/Frameworks/Sparkle.framework" ] && fail "Sparkle.framework im Store-Bundle."
binary="$APP/Contents/MacOS/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist")"
linked="$(otool -L "$binary")"
grep -qi sparkle <<<"$linked" && fail "Binary linkt Sparkle."

codesign --verify --deep --strict "$APP" || fail "Signatur der App ungueltig."
authority="$(codesign -dvv "$APP" 2>&1)"
grep -q "Authority=Apple Distribution" <<<"$authority" \
    || fail "App ist nicht mit „Apple Distribution\" signiert."
entitlements="$(codesign -d --entitlements :- "$APP" 2>/dev/null)"
grep -q "com.apple.security.app-sandbox" <<<"$entitlements" || fail "Sandbox-Berechtigung fehlt."
grep -q "com.apple.application-identifier" <<<"$entitlements" || fail "application-identifier fehlt (Profil nicht eingebettet?)."
grep -q "get-task-allow" <<<"$entitlements" && fail "Debug-Berechtigung get-task-allow im Store-Build."
grep -q "temporary-exception" <<<"$entitlements" && fail "Temporaere Sandbox-Ausnahme im Store-Build."
[ -f "$APP/Contents/Resources/PrivacyInfo.xcprivacy" ] || fail "PrivacyInfo.xcprivacy fehlt."

echo "   $got_id $got_version ($got_build): signiert, Sandbox ohne Ausnahmen, ohne Sparkle."

if [ "$UPLOAD" != "1" ]; then
    printf '\n✔ Paket gebaut und geprueft, Upload uebersprungen (UPLOAD=0):\n   %s\n' "$PKG_PATH"
    exit 0
fi

# ---------- 4) Upload an App Store Connect --------------------------------

# Erst validieren: meldet Fehler, ohne die Build-Nummer zu verbrauchen.
log "Bei App Store Connect validieren …"
xcrun altool --validate-app -f "$PKG_PATH" -t macos \
    --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID"

log "Upload an App Store Connect …"
xcrun altool --upload-app -f "$PKG_PATH" -t macos \
    --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID"

# Marke fuer release-mac.sh: Apple listet den Build erst nach ein paar
# Minuten. Ohne Marke hielte ein zweiter Lauf in dieser Zeit den Upload fuer
# offen und versuchte ihn erneut.
date '+%Y-%m-%d %H:%M:%S' > "$BUILD_DIR/uploaded-$MARKETING_VERSION-$BUILD_NUMBER"

cat <<EOF

✔ Upload abgeschlossen.

Naechste Schritte:
  1. Processing dauert ~5–15 Minuten. Status: scripts/asc-status.sh
  2. TestFlight → macOS: Build intern testen (TestFlight-App auf dem Mac)
  3. App Store → macOS-Version: Build waehlen, Texte und Screenshots
     (docs/appstore/metadata-mac.md), zur Pruefung einreichen

Build: $MARKETING_VERSION ($BUILD_NUMBER)
EOF
