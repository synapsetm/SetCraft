#!/usr/bin/env python3
"""Erzeugt docs/research/tempo-datasets/reference.json aus GiantSteps Tempo
(siehe download.sh und docs/design/BPM-spec.md §6).

Pro Track beide Fassungen der Annotation:
  bpm          v2, Schreiber & Müller 2018: das am häufigsten getappte Tempo der
               Crowd (wahrgenommene Oktave). null, wo die Crowd kein Tempo fand.
  bpmOriginal  v1, Knees et al. 2015: Korrektur aus dem Beatport-Forum
               (DJ-Konvention, teils mit Nachkommastellen).

Aufteilung über die 10 Folds, die das Repo mitliefert: Folds 1–7 = train,
8–10 = test (≈ 70/30, reproduzierbar).

Nur Python-Standardbibliothek. Aufruf (vom Repo-Root):
  python3 scripts/tempo-datasets/build_reference.py [--data TestData/TempoDatasets]
"""

import argparse
import json
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs/research/tempo-datasets/reference.json"
TRAIN_FOLDS = set(range(1, 8))


def read_number(path):
    try:
        return float(path.read_text().split()[0])
    except (FileNotFoundError, IndexError, ValueError):
        return None


def read_genre(path):
    """Beatport-Genre, vereinheitlicht wie bei den Key-Daten:
    'drum-and-bass' → 'drum and bass'."""
    try:
        raw = path.read_text().strip().lower()
    except FileNotFoundError:
        return None
    if not raw:
        return None
    raw = raw.replace("&", " and ").replace("-", " ").replace("/", " ")
    return " ".join(raw.split())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=str(ROOT / "TestData/TempoDatasets"))
    args = ap.parse_args()
    data = Path(args.data)
    gs = data / "giantsteps-tempo"
    repo = gs / "repo"

    fold_of = {}
    for n in range(1, 11):
        for line in (repo / f"splits/fold{n:02d}.txt").read_text().split():
            fold_of[line.strip()] = n

    tracks, reasons = [], Counter()
    for name in (repo / "splits/files.txt").read_text().split():
        stem = name[:-len(".mp3")] if name.endswith(".mp3") else name
        tid = stem.split(".")[0]
        fold = fold_of.get(name)
        if fold is None:
            reasons["ohne Fold"] += 1
            continue
        audio = gs / "audio" / name
        if not audio.exists():
            reasons["Audio fehlt"] += 1
            continue
        v1 = read_number(repo / f"annotations/tempo/{stem}.bpm")
        v2 = read_number(repo / f"annotations_v2/tempo/{stem}.bpm")
        if v1 is None or v1 <= 0:
            reasons["ohne Original-Tempo"] += 1
            continue
        if v2 is not None and v2 <= 0:
            v2 = None
            reasons["v2 ohne Tempo (nur v1-Metriken)"] += 1
        reasons["aufgenommen"] += 1
        tracks.append({
            "id": f"gst-{tid}",
            "set": "train" if fold in TRAIN_FOLDS else "test",
            "fold": fold,
            "file": str(audio.relative_to(data)),
            "bpm": v2,
            "bpmOriginal": v1,
            "genre": read_genre(repo / f"annotations/genre/{stem}.genre"),
        })

    tracks.sort(key=lambda t: (t["set"], t["id"]))
    out = {
        "version": 1,
        "generatedBy": "scripts/tempo-datasets/build_reference.py",
        "dataRoot": "TestData/TempoDatasets",
        "note": "Pfade relativ zu dataRoot. bpm = v2 (Schreiber & Müller 2018), bpmOriginal = v1 (Knees et al. 2015).",
        "tracks": tracks,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")

    print("GiantSteps Tempo: " + ", ".join(f"{k} {v}" for k, v in reasons.most_common()))
    for name in ("train", "test"):
        sel = [t for t in tracks if t["set"] == name]
        genres = Counter(t["genre"] for t in sel)
        print(f"{name}: {len(sel)} Tracks; " + ", ".join(f"{g} {n}" for g, n in genres.most_common(8)))
    print(f"→ {OUT.relative_to(ROOT)} ({len(tracks)} Einträge)")
    if not tracks:
        sys.exit("Keine Tracks – zuerst scripts/tempo-datasets/download.sh ausführen.")


if __name__ == "__main__":
    main()
