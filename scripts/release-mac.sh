#!/usr/bin/env bash
#
# release-mac.sh — veröffentlicht BEIDE Mac-Fassungen, mit derselben Version
# und Build-Nummer, aus demselben Commit. Der einzige Weg für Mac-Releases:
# release.sh und release-mas.sh laufen nur von hier aus.
#
#   1. App Store («SetCraft DJ»): scripts/release-mas.sh — Archive, Prüfung,
#      Validierung bei Apple, Upload. Zuerst, weil Apples Validierung die
#      strengere Hürde ist: scheitert sie, ist noch nichts veröffentlicht.
#   2. DMG («SetCraft»): scripts/release.sh — Archive, Notarisierung,
#      GitHub-Release, Sparkle-Feed. Ab hier haben DMG-Nutzer das Update.
#
# Vorher prüft es, was beide Kanäle brauchen (inklusive DMG-Vorflug), damit
# kein Store-Upload ohne passendes DMG dasteht.
#
# Wiederholbar: Was für diese Build-Nummer schon erledigt ist, wird
# übersprungen — ein zweiter Lauf holt nach, was beim ersten scheiterte.
#   App Store erledigt: App Store Connect kennt den macOS-Build, oder die
#                       Upload-Marke aus release-mas.sh liegt vor (Apple listet
#                       frische Builds erst nach ein paar Minuten).
#   DMG erledigt:       GitHub-Release v<Version>-<Build> existiert und der
#                       Sparkle-Feed führt den Build.
#
# Einreichen bleibt Handarbeit in App Store Connect (Build wählen, «Submit»).
#
# Usage:
#   ./scripts/bump-mac-build.sh, committen, pushen     # vorher, einmal je Release
#   ./scripts/release-mac.sh                            # was für diese Nummer fehlt
#   ./scripts/release-mac.sh --check                    # nur den Stand zeigen

set -euo pipefail

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

readonly PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_ROOT"

readonly REPO_SLUG="${REPO_SLUG:-synapsetm/SetCraft}"
readonly MAS_BUNDLE_ID="ch.buehler.beat.SetCraft.iOS"
readonly APPCAST="$PROJECT_ROOT/docs/appcast.xml"

check_only=0
case "${1:-}" in
    "") ;;
    --check) check_only=1 ;;
    -h|--help) sed -n '3,30p' "$0"; exit 0 ;;
    *) printf 'Unbekannte Option: %s\n' "$1" >&2; exit 2 ;;
esac

log() { printf '\n\033[1;34m▶ %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }

# shellcheck source=scripts/mac-release-lib.sh
source "$PROJECT_ROOT/scripts/mac-release-lib.sh"
# shellcheck source=scripts/asc-auth.sh
source "$PROJECT_ROOT/scripts/asc-auth.sh"

# ---------- Version -----------------------------------------------------------

mac_versions || exit 1
readonly VERSION="$MAC_VERSION" BUILD="$MAC_BUILD"
readonly TAG="v$VERSION-$BUILD"
log "Mac $VERSION ($BUILD) — beide Targets einheitlich"

# ---------- Stand je Kanal ----------------------------------------------------

# App Store: Zustand des macOS-Builds mit dieser Nummer und die höchste
# Nummer, die App Store Connect für macOS schon kennt.
app_id="$(asc_api "/v1/apps?filter%5BbundleId%5D=$MAS_BUNDLE_ID" | jq -r '.data[0].id // empty')"
[ -n "$app_id" ] || die "App «$MAS_BUNDLE_ID» bei App Store Connect nicht gefunden."
mac_builds="$(asc_api "/v1/builds?filter%5Bapp%5D=$app_id&filter%5BpreReleaseVersion.platform%5D=MAC_OS&limit=200&fields%5Bbuilds%5D=version,processingState")" \
    || die "Abfrage der macOS-Builds fehlgeschlagen."
mas_state="$(jq -r --arg b "$BUILD" \
    '[.data[] | select(.attributes.version == $b)][0].attributes.processingState // empty' <<<"$mac_builds")"
mas_highest="$(jq -r '[.data[].attributes.version | tonumber] | max // 0' <<<"$mac_builds")"
readonly MAS_MARKER="$PROJECT_ROOT/build/mas/uploaded-$VERSION-$BUILD"

# DMG: GitHub-Release und Eintrag im Sparkle-Feed.
dmg_release=0
gh release view "$TAG" --repo "$REPO_SLUG" >/dev/null 2>&1 && dmg_release=1
dmg_feed=0
grep -q "<sparkle:version>$BUILD</sparkle:version>" "$APPCAST" && dmg_feed=1
feed_highest="$(grep -o '<sparkle:version>[0-9]*' "$APPCAST" | grep -o '[0-9]*$' | sort -n | tail -1 || true)"
feed_highest="${feed_highest:-0}"

case "$mas_state" in
    INVALID|FAILED)
        die "Apple hat den macOS-Build $BUILD verworfen ($mas_state). Neue Nummer für beide:
   scripts/bump-mac-build.sh, committen, pushen, dann erneut." ;;
esac
mas_done=0
if [ -n "$mas_state" ] || [ -f "$MAS_MARKER" ]; then mas_done=1; fi
dmg_done=0
if [ "$dmg_release" = 1 ] && [ "$dmg_feed" = 1 ]; then dmg_done=1; fi

done_or_open() { if [ "$1" = 1 ]; then printf 'erledigt'; else printf 'offen'; fi; }
printf '   App Store («SetCraft DJ»): %s%s\n' "$(done_or_open "$mas_done")" "${mas_state:+ ($mas_state)}"
printf '   DMG («SetCraft»):          %s%s\n' "$(done_or_open "$dmg_done")" \
    "$([ "$dmg_release" = 1 ] && printf ' (%s)' "$TAG")"

# Nummern steigen nur. Kleiner als schon Ausgeliefertes hiesse: Ein Kanal
# bekäme eine alte Nummer mit neuem Code.
[ "$BUILD" -ge "$mas_highest" ] \
    || die "Build $BUILD ist kleiner als der höchste macOS-Build bei App Store Connect ($mas_highest). scripts/bump-mac-build.sh"
[ "$BUILD" -ge "$feed_highest" ] \
    || die "Build $BUILD ist kleiner als der höchste im Sparkle-Feed ($feed_highest). scripts/bump-mac-build.sh"

# Halbe DMG-Releases nicht überfahren, sondern benennen.
if [ "$dmg_release" = 1 ] && [ "$dmg_feed" = 0 ]; then
    die "GitHub-Release $TAG existiert, der Sparkle-Feed führt Build $BUILD aber nicht.
   Feed von Hand nachholen (docs/DISTRIBUTION.md §9, generate_appcast), dann erneut."
fi
if [ "$dmg_release" = 0 ] && [ "$dmg_feed" = 1 ]; then
    die "Der Sparkle-Feed führt Build $BUILD, das GitHub-Release $TAG fehlt aber – der Feed zeigt ins Leere."
fi

if [ "$check_only" = 1 ]; then
    exit 0
fi
if [ "$mas_done" = 1 ] && [ "$dmg_done" = 1 ]; then
    log "Nichts zu tun — $VERSION ($BUILD) ist in beiden Kanälen. Für ein neues Release zuerst scripts/bump-mac-build.sh."
    exit 0
fi

# ---------- Vorflug -----------------------------------------------------------

# Beide Fassungen sollen genau den gepushten Stand zeigen. release.sh prüft
# das auch, aber erst nach dem Store-Upload — zu spät.
log "Vorflug"
branch="$(git branch --show-current)"
[ -n "$branch" ] || die "Detached HEAD — bitte auf einem Branch releasen."
[ -z "$(git status --porcelain)" ] \
    || die "Ungesicherte Änderungen im Arbeitsbaum — erst committen und pushen."
git fetch -q origin "$branch" || die "git fetch fehlgeschlagen."
[ "$(git rev-list --count "origin/$branch..HEAD")" = 0 ] || die "Lokale Commits nicht gepusht — erst git push."
[ "$(git rev-list --count "HEAD..origin/$branch")" = 0 ] || die "origin/$branch ist weiter als der lokale Stand — erst git pull."
echo "   Arbeitsbaum sauber, $branch gepusht ($(git rev-parse --short HEAD))."

if [ "$dmg_done" = 0 ]; then
    SETCRAFT_MAC_RELEASE=combined PREFLIGHT_ONLY=1 ./scripts/release.sh \
        || die "DMG-Vorflug gescheitert (s. o.) — nichts hochgeladen."
fi

# ---------- 1) App Store ------------------------------------------------------

if [ "$mas_done" = 0 ]; then
    log "1/2 App Store: scripts/release-mas.sh"
    SETCRAFT_MAC_RELEASE=combined ./scripts/release-mas.sh \
        || die "App-Store-Teil gescheitert (s. o.). Das DMG ist noch nicht veröffentlicht;
   nach der Korrektur erneut ./scripts/release-mac.sh."
else
    log "1/2 App Store: Build $BUILD schon hochgeladen — übersprungen"
fi

# ---------- 2) DMG ------------------------------------------------------------

if [ "$dmg_done" = 0 ]; then
    log "2/2 DMG: scripts/release.sh"
    SETCRAFT_MAC_RELEASE=combined ./scripts/release.sh \
        || die "DMG-Teil gescheitert (s. o.). Der Store-Build ist hochgeladen;
   erneut ./scripts/release-mac.sh holt das DMG nach."
else
    log "2/2 DMG: $TAG schon veröffentlicht — übersprungen"
fi

cat <<EOF

✔ Mac $VERSION ($BUILD) in beiden Kanälen:
   DMG:       $TAG veröffentlicht, Sparkle-Feed aktualisiert
   App Store: Build $BUILD hochgeladen — Verarbeitung: scripts/asc-status.sh

Noch von Hand:
   1. App Store Connect → macOS-Version → Build $BUILD wählen → zur Prüfung
      einreichen (Texte: docs/appstore/metadata-mac.md)
   2. STATUS.md und docs/DISTRIBUTION.md nachführen
EOF
