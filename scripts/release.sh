#!/usr/bin/env bash
#
# release.sh — produziert ein notarisiertes, EdDSA-signiertes DMG für die
# Verteilung außerhalb des App Stores, lädt es als GitHub-Release-Asset hoch
# und aktualisiert den via GitHub Pages gehosteten Sparkle-Appcast.
#
# Pipeline:
#   1) xcodebuild archive
#   2) xcodebuild -exportArchive (developer-id, hardened runtime)
#   3) Notarize .app (ZIP-Upload → notarytool wait → staple)
#   4) DMG aus stapled .app erzeugen (hdiutil)
#   5) DMG signieren (Developer ID Application)
#   6) Notarize DMG (notarytool wait → staple)
#   7) gh release create v<version>-<build> mit DMG als Asset
#   8) Sparkle generate_appcast (signiert mit EdDSA-Key aus Keychain,
#      --download-url-prefix zeigt auf den GitHub-Release-Asset-Pfad),
#      Ergebnis nach docs/appcast.xml committen + pushen.
#   9) spctl-Selbsttest für DMG und ausgepackte .app.
#
# Vor dem ersten Lauf siehe docs/DISTRIBUTION.md (Zertifikat, Notarytool-
# Profil, Sparkle-Keys, GitHub-Pages aktivieren, gh auth login).
#
# Läuft nur aus scripts/release-mac.sh, das DMG und App-Store-Fassung
# zusammen veröffentlicht. Direkt aufgerufen bricht es ab (Notfall:
# ALLOW_SINGLE_MAC_RELEASE=1). PREFLIGHT_ONLY=1 prüft nur die Voraussetzungen.

set -euo pipefail

# Wie in release-ios.sh und release-mas.sh: xcode-select zeigt auf diesem Mac
# auf die Command Line Tools, die kein xcodebuild haben. Ohne diese Zeile
# scheiterte das Archive (2026-11-29), und die Versionsabfrage unten lieferte
# vorher still leere Werte.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# ---------- Konfiguration -----------------------------------------------------

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_ROOT"

readonly PROJECT="SetCraft.xcodeproj"
readonly SCHEME="SetCraft"
readonly CONFIGURATION="Release"
readonly TEAM_ID="D75S77JA58"
readonly BUNDLE_ID="ch.buehler.beat.SetCraft"
readonly APP_NAME="SetCraft"

readonly BUILD_DIR="$PROJECT_ROOT/build/release"
readonly ARCHIVE_PATH="$BUILD_DIR/$APP_NAME.xcarchive"
readonly EXPORT_DIR="$BUILD_DIR/export"
readonly EXPORTED_APP="$EXPORT_DIR/$APP_NAME.app"
readonly DIST_DIR="$BUILD_DIR/dist"

readonly EXPORT_OPTIONS_PLIST="$PROJECT_ROOT/scripts/ExportOptions.plist"

# Notarytool-Keychain-Profil. Einmalig erzeugen mit:
#   xcrun notarytool store-credentials AC_SETCRAFT \
#     --apple-id <apple-id> --team-id D75S77JA58 \
#     --password <app-specific-password>
# Das alte AC_SETIFY-Profil funktioniert weiter, ist nur kosmetisch falsch
# beschriftet — als Fallback kann es per `NOTARY_PROFILE=AC_SETIFY ./release.sh`
# weiter benutzt werden.
readonly NOTARY_PROFILE="${NOTARY_PROFILE:-AC_SETCRAFT}"

# Sparkle. Wenn `generate_appcast` im PATH oder unter SPARKLE_BIN_DIR liegt,
# wird Schritt 7 ausgeführt. Andernfalls schlägt das Skript fehl, weil ohne
# Appcast kein Auto-Update funktioniert.
readonly SPARKLE_BIN_DIR="${SPARKLE_BIN_DIR:-}"

# GitHub-Repo, in dem das DMG als Release-Asset landet und an dessen
# Pages-Site `docs/appcast.xml` ausgeliefert wird.
readonly REPO_SLUG="${REPO_SLUG:-synapsetm/SetCraft}"

# Version aus dem Projekt ziehen, damit das DMG einen sprechenden Namen hat.
readonly MARKETING_VERSION="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" -showBuildSettings 2>/dev/null \
    | awk -F'= ' '/MARKETING_VERSION/ {print $2; exit}' | tr -d ' ')"
readonly BUILD_NUMBER="$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" -showBuildSettings 2>/dev/null \
    | awk -F'= ' '/CURRENT_PROJECT_VERSION/ {print $2; exit}' | tr -d ' ')"
readonly DMG_NAME="${APP_NAME}-${MARKETING_VERSION}-${BUILD_NUMBER}.dmg"
readonly DMG_PATH="$DIST_DIR/$DMG_NAME"
readonly RELEASE_TAG="v${MARKETING_VERSION}-${BUILD_NUMBER}"
readonly DOWNLOAD_URL_PREFIX="https://github.com/${REPO_SLUG}/releases/download/${RELEASE_TAG}/"
readonly APPCAST_PUBLISHED_PATH="$PROJECT_ROOT/docs/appcast.xml"

# ---------- Helpers -----------------------------------------------------------

log() { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
die() { printf '\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }

# Leere Werte hiessen: Release „v-" mit einem DMG „SetCraft--.dmg".
[ -n "$MARKETING_VERSION" ] && [ -n "$BUILD_NUMBER" ] \
    || die "Version oder Build-Nummer nicht lesbar – xcodebuild -showBuildSettings lieferte nichts (DEVELOPER_DIR?)."

# Mac-Releases laufen nur zusammen mit der App-Store-Fassung, über
# scripts/release-mac.sh, und beide Targets tragen dieselbe Version.
# shellcheck source=scripts/mac-release-lib.sh
source "$PROJECT_ROOT/scripts/mac-release-lib.sh"
mac_require_combined "./scripts/release.sh" || exit 1
mac_versions || exit 1
[ "$MAC_VERSION" = "$MARKETING_VERSION" ] && [ "$MAC_BUILD" = "$BUILD_NUMBER" ] \
    || die "Versionsabfrage uneinheitlich: $MARKETING_VERSION ($BUILD_NUMBER) gegen $MAC_VERSION ($MAC_BUILD)."

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "Benötigter Befehl nicht gefunden: $1"
}

# Waehlt die Developer-ID-Identity und gibt "<SHA-1>\t<Issuer>\t<Ablauf>" aus.
#
# Bis 2026-10-02 stand hier der Zertifikats-NAME, und `codesign` loeste ihn
# selbst auf. Das ging gut, solange es genau eines gab. Sobald ein zweites
# gleichnamiges dazukommt — und beim Wechsel der Sub-CA kommt genau das vor,
# alt und neu heissen identisch — bricht `codesign` mit "ambiguous (matches
# ... and ...)" ab. Und zwar in Schritt 5, also nach Archive, Notarisierung
# und Stapling der App. Darum jetzt ueber den SHA-1, bestimmt ueber das
# spaeteste Ablaufdatum.
resolve_devid_identity() {
    python3 - <<'PY'
import re, subprocess, sys
from datetime import datetime

def sh(*args):
    return subprocess.run(args, capture_output=True, text=True).stdout

# Nur Identities (Zertifikat PLUS privater Schluessel) kommen in Frage —
# ein Zertifikat ohne Schluessel kann nicht signieren.
usable = set(re.findall(r'\)\s+([0-9A-F]{40})\s+"Developer ID Application',
                        sh("security", "find-identity", "-v", "-p", "codesigning")))

candidates = []
raw = sh("security", "find-certificate", "-a", "-Z", "-p", "-c", "Developer ID Application")
for block in re.split(r"(?=SHA-1 hash: )", raw):
    h = re.search(r"SHA-1 hash: ([0-9A-F]{40})", block)
    pem = re.search(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", block, re.S)
    if not (h and pem) or h.group(1) not in usable:
        continue
    info = subprocess.run(["openssl", "x509", "-noout", "-enddate", "-issuer"],
                          input=pem.group(0), capture_output=True, text=True).stdout
    end = re.search(r"notAfter=(.+)", info)
    issuer = re.search(r"issuer=(.+)", info)
    if not (end and issuer):
        continue
    when = datetime.strptime(end.group(1).strip(), "%b %d %H:%M:%S %Y %Z")
    candidates.append((when, h.group(1), issuer.group(1).strip(), end.group(1).strip()))

if not candidates:
    sys.exit(1)
when, h, issuer, end = max(candidates)
print(f"{h}\t{issuer}\t{end}")
PY
}

# Prueft, mit welchem Zertifikat ein Artefakt wirklich signiert wurde. Der
# Export laeuft ueber `signingStyle: automatic`, Xcode waehlt das Zertifikat
# dort also selbst — ohne diese Kontrolle koennte die .app an einem anderen
# Zertifikat haengen als die DMG, und gemerkt haette es niemand.
assert_signed_with_expected() {
    local artifact="$1" label="$2"
    local tmp leaf actual
    tmp="$(mktemp -d)"
    codesign -d --extract-certificates="$tmp/cert" "$artifact" 2>/dev/null \
        || { rm -rf "$tmp"; die "$label: Signatur nicht lesbar."; }
    leaf="$tmp/cert0"
    [ -f "$leaf" ] || { rm -rf "$tmp"; die "$label: kein Signaturzertifikat gefunden."; }
    actual="$(openssl x509 -inform DER -in "$leaf" -noout -fingerprint -sha1 \
        | cut -d= -f2 | tr -d ':')"
    rm -rf "$tmp"
    [ "$actual" = "$DEVID_IDENTITY_SHA1" ] \
        || die "$label wurde mit einem anderen Zertifikat signiert als erwartet.
  erwartet: $DEVID_IDENTITY_SHA1
  benutzt:  $actual
  Bei 'signingStyle: automatic' trifft Xcode die Wahl selbst — liegt mehr als
  ein Developer-ID-Zertifikat im Keychain, kann es das falsche erwischen."
}

# ---------- Vorflug-Checks ----------------------------------------------------

log "Vorflug-Check"
require_cmd xcodebuild
require_cmd xcrun
require_cmd hdiutil
require_cmd codesign
require_cmd ditto
require_cmd git
require_cmd gh
require_cmd python3

DEVID_PICK="$(resolve_devid_identity)" \
    || die "Keine signierfaehige 'Developer ID Application'-Identity im Keychain (Zertifikat ohne privaten Schluessel zaehlt nicht). Siehe docs/DISTRIBUTION.md."
readonly DEVID_IDENTITY_SHA1="$(printf '%s' "$DEVID_PICK" | cut -f1)"
readonly DEVID_ISSUER="$(printf '%s' "$DEVID_PICK" | cut -f2)"
readonly DEVID_EXPIRY="$(printf '%s' "$DEVID_PICK" | cut -f3)"

# Die alte Sub-CA ("Developer ID Certification Authority", OU=Apple
# Certification Authority) laeuft am 2027-02-01 ab, und mit ihr jedes von ihr
# ausgestellte Zertifikat. Ausgestellt wird nur noch von OU=G2. Xcodes
# "Manage Certificates" hat am 2026-10-02 trotzdem noch eines von der alten
# ausgegeben — gemerkt haben wir das erst beim Nachrechnen des Ablaufdatums.
# Darum hier der Riegel: lieber jetzt abbrechen als nach der Notarisierung.
case "$DEVID_ISSUER" in
    *OU=G2*) : ;;
    *)
        if [ "${ALLOW_LEGACY_DEVID:-0}" = "1" ]; then
            log "WARNUNG: Signatur mit Zertifikat der ALTEN Sub-CA (ALLOW_LEGACY_DEVID=1). Laeuft am 2027-02-01 ab."
        else
            die "Das gewaehlte Developer-ID-Zertifikat stammt nicht von der G2-Sub-CA.
  Issuer:   $DEVID_ISSUER
  Ablauf:   $DEVID_EXPIRY
  Neues Zertifikat im Portal anlegen und dabei ausdruecklich 'G2 Sub-CA'
  waehlen (siehe docs/DISTRIBUTION.md). Bewusst uebergehen:
  ALLOW_LEGACY_DEVID=1 ./scripts/release.sh"
        fi
        ;;
esac
log "Signatur-Identity: $DEVID_IDENTITY_SHA1 (gueltig bis $DEVID_EXPIRY)"

# Sparkle-Placeholder dürfen nicht im Release stehen.
if grep -q "REPLACE_ME" SetCraft/Info.plist; then
    die "SetCraft/Info.plist enthält noch REPLACE_ME-Platzhalter (SUFeedURL / SUPublicEDKey). Siehe docs/DISTRIBUTION.md."
fi

if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    die "Notarytool-Profil '$NOTARY_PROFILE' nicht im Keychain. Anlegen mit 'xcrun notarytool store-credentials $NOTARY_PROFILE ...'."
fi

if ! gh auth status >/dev/null 2>&1; then
    die "GitHub CLI nicht eingeloggt. 'gh auth login' ausführen (Scope 'repo' nötig)."
fi

if ! gh repo view "$REPO_SLUG" >/dev/null 2>&1; then
    die "Kein Zugriff auf GitHub-Repo $REPO_SLUG. REPO_SLUG=eigen/repo ./scripts/release.sh nutzen oder Default anpassen."
fi

# Sparkle-CLI lokalisieren (zwingend erforderlich für signierten Appcast).
GENERATE_APPCAST=""
if [ -n "$SPARKLE_BIN_DIR" ] && [ -x "$SPARKLE_BIN_DIR/generate_appcast" ]; then
    GENERATE_APPCAST="$SPARKLE_BIN_DIR/generate_appcast"
elif command -v generate_appcast >/dev/null 2>&1; then
    GENERATE_APPCAST="$(command -v generate_appcast)"
else
    # Der bin-Ordner liegt unter .../artifacts/sparkle/Sparkle/bin. Hier stand
    # bis 2026-09-24 `-name 'Sparkle' -path '*/artifacts/*/bin'` — ein
    # Verzeichnis namens Sparkle, dessen Pfad auf bin endet, kann es nicht
    # geben, die Suche lief immer leer. Folge: SPARKLE_BIN_DIR musste bei
    # jedem Release von Hand gesetzt werden.
    AUTO_SPARKLE_BIN="$(find "$HOME/Library/Developer/Xcode/DerivedData" \
        -type d -name bin -path '*/artifacts/*/Sparkle/bin' 2>/dev/null | head -1)"
    if [ -n "$AUTO_SPARKLE_BIN" ] && [ -x "$AUTO_SPARKLE_BIN/generate_appcast" ]; then
        GENERATE_APPCAST="$AUTO_SPARKLE_BIN/generate_appcast"
    fi
fi
[ -n "$GENERATE_APPCAST" ] || die "Sparkles 'generate_appcast' nicht gefunden. SPARKLE_BIN_DIR=... oder einmal in Xcode 'Resolve Package Dependencies' ausführen."
readonly GENERATE_APPCAST

# GitHub-Release-Tag landet am Tip des aktuellen Branches. Damit der Tag am
# erwarteten Commit haengt, muessen lokale Commits gepusht sein und es darf
# kein detached HEAD vorliegen.
readonly CURRENT_BRANCH="$(git branch --show-current)"
[ -n "$CURRENT_BRANCH" ] || die "Detached HEAD — bitte auf einem Branch (z. B. main) releasen."

if git rev-parse --abbrev-ref --symbolic-full-name "@{u}" >/dev/null 2>&1; then
    AHEAD="$(git rev-list --count '@{u}..HEAD')"
    if [ "$AHEAD" -gt 0 ]; then
        die "$AHEAD lokale(r) Commit(s) noch nicht gepusht. Erst 'git push' ausfuehren, damit das GitHub-Release am richtigen Commit haengt."
    fi
fi

# Ungetrackte/ungespeicherte Aenderungen ausserhalb von docs/appcast.xml warnen,
# aber nicht blockieren — das Skript committet nur die Appcast-Datei selbst.
if [ -n "$(git status --porcelain | grep -v 'docs/appcast.xml' || true)" ]; then
    log "Hinweis: Working Copy hat unsaubere Aenderungen ausserhalb von docs/appcast.xml — die werden nicht committet."
fi

# Sicher gehen, dass der Release-Tag noch nicht existiert (sonst zeigt er auf
# einen alten Commit). Idempotenz via 'gh release upload --clobber' weiter unten.
if git rev-parse "refs/tags/$RELEASE_TAG" >/dev/null 2>&1; then
    die "Git-Tag $RELEASE_TAG existiert bereits lokal. Version anheben oder Tag entfernen."
fi

# Nur die Vorflug-Checks: release-mac.sh prüft so die DMG-Voraussetzungen
# (Zertifikat, Notarisierung, GitHub, Sparkle-CLI), bevor es etwas zu Apple
# hochlädt — sonst stünde ein Store-Upload ohne passendes DMG da.
if [ "${PREFLIGHT_ONLY:-0}" = "1" ]; then
    log "Vorflug ok (PREFLIGHT_ONLY=1) – nichts gebaut."
    exit 0
fi

# ---------- 0) Workspace säubern ---------------------------------------------

log "Workspace säubern"
rm -rf "$BUILD_DIR"
mkdir -p "$EXPORT_DIR" "$DIST_DIR"

# ---------- 1) Archive --------------------------------------------------------

log "Archive (xcodebuild archive)"
xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination 'generic/platform=macOS' \
    -archivePath "$ARCHIVE_PATH" \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_STYLE=Automatic \
    archive

# ---------- 1b) Lokalisierung pruefen -----------------------------------------

# Bewusst NACH dem Archive: das Skript liest die vom Compiler erzeugten
# .stringsdata, die es vorher gar nicht gibt. Und bewusst VOR dem Export —
# ein fehlender deutscher String soll auffliegen, bevor irgendetwas
# notarisiert oder veroeffentlicht wird.
if [ "${SKIP_L10N_CHECK:-0}" = "1" ]; then
    log "Lokalisierung: uebersprungen (SKIP_L10N_CHECK=1)"
else
    log "Lokalisierung pruefen"
    if ! python3 "$PROJECT_ROOT/scripts/check-localization.py" --target macos; then
        die "Lokalisierung unvollstaendig (s. o.). Beheben, oder mit SKIP_L10N_CHECK=1 bewusst uebergehen."
    fi
fi

# ---------- 2) Export ---------------------------------------------------------

log "Export (developer-id)"
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS_PLIST" \
    -exportPath "$EXPORT_DIR"

[ -d "$EXPORTED_APP" ] || die "Export hat kein .app erzeugt: $EXPORTED_APP"

# Vor der Notarisierung pruefen, nicht danach: ein Upload mit dem falschen
# Zertifikat kostet sonst eine Runde beim Notary-Service.
assert_signed_with_expected "$EXPORTED_APP" "Die exportierte .app"

# ---------- 3) .app notarisieren + stapeln ------------------------------------

log "ZIP für Notarytool-Upload erzeugen"
readonly APP_ZIP="$EXPORT_DIR/$APP_NAME.zip"
ditto -c -k --keepParent "$EXPORTED_APP" "$APP_ZIP"

log "Notarize .app (warten bis fertig)"
xcrun notarytool submit "$APP_ZIP" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait

log "Staple .app"
xcrun stapler staple "$EXPORTED_APP"
rm -f "$APP_ZIP"

# ---------- 4) DMG bauen ------------------------------------------------------

log "DMG bauen: $DMG_NAME"
readonly STAGING_DIR="$BUILD_DIR/dmg_staging"
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"
cp -R "$EXPORTED_APP" "$STAGING_DIR/"
# Drag-zu-Applications-Komfort-Symlink.
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    -fs HFS+ \
    "$DMG_PATH"
rm -rf "$STAGING_DIR"

# ---------- 5) DMG signieren --------------------------------------------------

log "DMG mit Developer ID signieren"
codesign --sign "$DEVID_IDENTITY_SHA1" --timestamp "$DMG_PATH"
assert_signed_with_expected "$DMG_PATH" "Die DMG"

# ---------- 6) DMG notarisieren + stapeln -------------------------------------

log "Notarize DMG (warten bis fertig)"
xcrun notarytool submit "$DMG_PATH" \
    --keychain-profile "$NOTARY_PROFILE" \
    --wait

log "Staple DMG"
xcrun stapler staple "$DMG_PATH"

# ---------- 7) GitHub-Release anlegen / DMG hochladen ------------------------

log "GitHub-Release $RELEASE_TAG vorbereiten ($REPO_SLUG)"
if gh release view "$RELEASE_TAG" --repo "$REPO_SLUG" >/dev/null 2>&1; then
    log "Release $RELEASE_TAG existiert — DMG ueberschreiben"
    gh release upload "$RELEASE_TAG" "$DMG_PATH" --repo "$REPO_SLUG" --clobber
else
    log "Release $RELEASE_TAG erstellen und DMG hochladen"
    gh release create "$RELEASE_TAG" "$DMG_PATH" \
        --repo "$REPO_SLUG" \
        --target "$CURRENT_BRANCH" \
        --title "SetCraft $MARKETING_VERSION" \
        --notes "SetCraft $MARKETING_VERSION (build $BUILD_NUMBER)"
fi

# ---------- 8) Sparkle-Appcast erzeugen + via Pages veröffentlichen ----------

log "Sparkle-Appcast erzeugen (Download-URL-Prefix: $DOWNLOAD_URL_PREFIX)"
# generate_appcast scannt $DIST_DIR (enthält nur die frische DMG), signiert mit
# EdDSA-Key aus dem Keychain, und schreibt $DIST_DIR/appcast.xml.
"$GENERATE_APPCAST" --download-url-prefix "$DOWNLOAD_URL_PREFIX" "$DIST_DIR"

[ -f "$DIST_DIR/appcast.xml" ] || die "generate_appcast hat keine appcast.xml erzeugt."

# Die App verlangt seit 2026-10-02 einen signierten Feed (`SURequireSignedFeed`
# in Info.plist). generate_appcast liest den Schalter aus dem Bundle im Archiv
# und haengt die Feed-Signatur als `<!-- sparkle-signatures:`-Block an. Fehlt
# der Block, wuerde jeder Update-Check der neuen Version fehlschlagen — und
# zwar erst beim Nutzer. Darum hier abbrechen, vor dem Push.
grep -q '<!-- sparkle-signatures:' "$DIST_DIR/appcast.xml" \
    || die "Appcast ist nicht signiert (kein sparkle-signatures-Block). Steht SURequireSignedFeed in SetCraft/Info.plist und ist der EdDSA-Private-Key im Keychain?"

log "Appcast nach docs/ kopieren und pushen"
mkdir -p "$(dirname "$APPCAST_PUBLISHED_PATH")"
cp "$DIST_DIR/appcast.xml" "$APPCAST_PUBLISHED_PATH"

git add "$APPCAST_PUBLISHED_PATH"
if git diff --cached --quiet -- "$APPCAST_PUBLISHED_PATH"; then
    log "docs/appcast.xml unveraendert — kein Commit noetig"
else
    git commit -m "release(${RELEASE_TAG}): appcast aktualisieren"
    git push origin HEAD
fi

# ---------- 9) Selbsttest -----------------------------------------------------

log "spctl-Selbsttest"
spctl --assess --type install --verbose=4 "$DMG_PATH" || true
spctl --assess --type execute --verbose=4 "$EXPORTED_APP" || true

log "Fertig"
printf '  Tag:     %s\n' "$RELEASE_TAG"
printf '  DMG:     %s\n' "$DMG_PATH"
printf '  Asset:   %s%s\n' "$DOWNLOAD_URL_PREFIX" "$DMG_NAME"
printf '  Appcast: %s\n' "$APPCAST_PUBLISHED_PATH"
printf '  Version: %s (%s)\n' "$MARKETING_VERSION" "$BUILD_NUMBER"
