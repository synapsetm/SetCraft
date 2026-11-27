#!/bin/bash
# Lädt die Referenzdaten für die Tempo-Erkennung (docs/design/BPM-spec.md §6).
#
#   GiantSteps Tempo – 664 Beatport-Previews (Knees et al. 2015), Annotationen
#                      im Original (v1) und korrigiert von Schreiber & Müller
#                      2018 (v2), dazu 10 feste Folds. Audio vom JKU-Backup,
#                      sonst von Beatport, per MD5 geprüft.
#
# Ziel: TestData/TempoDatasets/ (in .gitignore). Audio nie committen, nicht
# weitergeben – es sind Beatport-Previews.
#
# Aufruf:  ./scripts/tempo-datasets/download.sh [Zielordner]
# Mehrfach aufrufbar: Vorhandene, korrekte Dateien werden übersprungen.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="${1:-$ROOT/TestData/TempoDatasets}"
JOBS="${JOBS:-2}"   # JKU sperrt bei zu vielen gleichzeitigen Downloads

GS_REPO="https://github.com/GiantSteps/giantsteps-tempo-dataset.git"
GS_BASEURL="https://www.cp.jku.at/datasets/giantsteps/backup/"
GS_BACKUPURL="https://geo-samples.beatport.com/lofi/"

mkdir -p "$DEST"

md5_of() {
    if command -v md5 >/dev/null; then md5 -q "$1"; else md5sum "$1" | awk '{print $1}'; fi
}
export -f md5_of

fetch_one() {
    local md5file="$1" audio="$2" base="$3" backup="$4"
    local name expected
    name="$(basename "$md5file" .md5).mp3"
    expected="$(tr -d '[:space:]' < "$md5file")"
    local out="$audio/$name"
    if [ -f "$out" ] && [ "$(md5_of "$out")" = "$expected" ]; then return 0; fi
    for url in "$base$name" "$backup$name"; do
        if curl -fsSL --retry 4 --retry-connrefused --retry-delay 10 -o "$out.part" "$url" \
            && [ "$(md5_of "$out.part")" = "$expected" ]; then
            mv "$out.part" "$out"; return 0
        fi
    done
    rm -f "$out.part"
    echo "FEHLER: $name (MD5 passt nicht oder Download gescheitert)" >&2
    return 1
}
export -f fetch_one

GS="$DEST/giantsteps-tempo"
if [ ! -d "$GS/repo/.git" ]; then
    echo "== GiantSteps Tempo: Annotationen klonen"
    git clone --quiet --depth 1 "$GS_REPO" "$GS/repo"
fi
mkdir -p "$GS/audio"

echo "== GiantSteps Tempo: Audio laden ($JOBS parallel)"
set +e
find "$GS/repo/md5" -name '*.md5' -print0 \
    | xargs -0 -n 1 -P "$JOBS" -I{} bash -c 'fetch_one "$1" "$2" "$3" "$4"' _ {} "$GS/audio" "$GS_BASEURL" "$GS_BACKUPURL"
set -e
echo "   $(find "$GS/audio" -name '*.mp3' | wc -l | tr -d ' ') von $(find "$GS/repo/md5" -name '*.md5' | wc -l | tr -d ' ') Dateien vorhanden"
echo "== Fertig: $DEST"
