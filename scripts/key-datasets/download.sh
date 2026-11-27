#!/bin/bash
# Lädt die Referenzdatensätze für die Key-Erkennung (docs/design/KEY-spec.md §6).
#
#   GiantSteps Key      (Test)  – Annotationen aus GitHub, 604 MP3s vom JKU-Backup
#                                 bzw. Beatport, per MD5 geprüft.
#   GiantSteps+         (Test-Labels) – Zenodo-Record 1095691: revidierte Annotationen
#                                 derselben Tracks mit Konfidenz; audio.zip dient als
#                                 Ersatz für GiantSteps-Key-Dateien, die nicht mehr
#                                 ladbar sind.
#   GiantSteps MTG Key  (Train) – 1486 MP3s, disjunkt zu GiantSteps Key.
#
# Ziel: TestData/KeyDatasets/ (in .gitignore). Audio nie committen, nicht
# weitergeben – es sind Beatport-Previews.
#
# Aufruf:  ./scripts/key-datasets/download.sh [Zielordner]
# Mehrfach aufrufbar: Vorhandene, korrekte Dateien werden übersprungen.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="${1:-$ROOT/TestData/KeyDatasets}"
JOBS="${JOBS:-2}"   # JKU sperrt bei zu vielen gleichzeitigen Downloads

GS_REPO="https://github.com/GiantSteps/giantsteps-key-dataset.git"
GS_BASEURL="https://www.cp.jku.at/datasets/giantsteps/backup/"
GS_BACKUPURL="https://geo-samples.beatport.com/lofi/"
MTG_REPO="https://github.com/GiantSteps/giantsteps-mtg-key-dataset.git"
MTG_BASEURL="https://www.cp.jku.at/datasets/giantsteps/mtg_key_backup/"   # Beatport liefert viele nur noch als 404
MTG_BACKUPURL="https://geo-samples.beatport.com/lofi/"
ZENODO="https://zenodo.org/records/1095691/files"

mkdir -p "$DEST"

md5_of() {
    if command -v md5 >/dev/null; then md5 -q "$1"; else md5sum "$1" | awk '{print $1}'; fi
}
export -f md5_of

# --- GiantSteps Key ---------------------------------------------------------

GS="$DEST/giantsteps-key"
if [ ! -d "$GS/repo/.git" ]; then
    echo "== GiantSteps Key: Annotationen klonen"
    git clone --quiet --depth 1 "$GS_REPO" "$GS/repo"
fi
mkdir -p "$GS/audio"

fetch_one() {
    local md5file="$1" audio="$2" base="$3" backup="$4"
    local name expected
    name="$(basename "$md5file" .md5).mp3"
    expected="$(tr -d '[:space:]' < "$md5file")"
    local out="$audio/$name"
    if [ -f "$out" ] && [ "$(md5_of "$out")" = "$expected" ]; then return 0; fi
    for url in "$base$name" "$backup$name"; do
        if curl -fsSL --retry 4 --retry-connrefused --retry-delay 10 -o "$out.part" "$url" && [ "$(md5_of "$out.part")" = "$expected" ]; then
            mv "$out.part" "$out"; return 0
        fi
    done
    rm -f "$out.part"
    echo "FEHLER: $name (MD5 passt nicht oder Download gescheitert)" >&2
    return 1
}
export -f fetch_one

echo "== GiantSteps Key: Audio laden ($JOBS parallel)"
set +e
find "$GS/repo/md5" -name '*.md5' -print0 \
    | xargs -0 -n 1 -P "$JOBS" -I{} bash -c 'fetch_one "$1" "$2" "$3" "$4"' _ {} "$GS/audio" "$GS_BASEURL" "$GS_BACKUPURL"
set -e
echo "   $(find "$GS/audio" -name '*.mp3' | wc -l | tr -d ' ') von $(find "$GS/repo/md5" -name '*.md5' | wc -l | tr -d ' ') Dateien vorhanden"

# --- GiantSteps MTG Key ------------------------------------------------------

MTG="$DEST/giantsteps-mtg-key"
if [ ! -d "$MTG/repo/.git" ]; then
    echo "== GiantSteps MTG Key: Annotationen klonen"
    git clone --quiet --depth 1 "$MTG_REPO" "$MTG/repo"
fi
mkdir -p "$MTG/audio"
echo "== GiantSteps MTG Key: Audio laden ($JOBS parallel)"
set +e
find "$MTG/repo/md5" -name '*.md5' -print0 \
    | xargs -0 -n 1 -P "$JOBS" -I{} bash -c 'fetch_one "$1" "$2" "$3" "$4"' _ {} "$MTG/audio" "$MTG_BASEURL" "$MTG_BACKUPURL"
set -e
echo "   $(find "$MTG/audio" -name '*.mp3' | wc -l | tr -d ' ') von $(find "$MTG/repo/md5" -name '*.md5' | wc -l | tr -d ' ') Dateien vorhanden"

# --- GiantSteps+ -------------------------------------------------------------

GP="$DEST/giantsteps-plus"
mkdir -p "$GP"
for f in GiantSteps+.xlsx keys.zip original_metadata.zip audio.zip; do
    if [ ! -s "$GP/$f" ]; then
        echo "== GiantSteps+: $f laden"
        curl -fL --retry 10 --retry-all-errors --retry-delay 5 -C - -o "$GP/$f.part" "$ZENODO/$f?download=1"
        mv "$GP/$f.part" "$GP/$f"
    fi
done
for z in keys original_metadata audio; do
    if [ ! -d "$GP/$z" ]; then
        echo "== GiantSteps+: $z.zip entpacken"
        unzip -q -o "$GP/$z.zip" -d "$GP/$z"
    fi
done

echo "== Fertig: $DEST"
