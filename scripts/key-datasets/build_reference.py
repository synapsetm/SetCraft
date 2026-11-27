#!/usr/bin/env python3
"""Erzeugt docs/research/key-datasets/reference.json aus den heruntergeladenen
Datensätzen (siehe download.sh und docs/design/KEY-spec.md §6).

Sets:
  train          GiantSteps MTG Key, Konfidenz 2, genau eine Dur-/Moll-Tonart.
  test           GiantSteps-Key-Tracks mit revidierten GiantSteps+-Labels:
                 nur die 500 detailliert analysierten Tracks ('+'), Konfidenz 2,
                 eine Tonart ohne Wechsel, Dur/Moll ohne modale Skala.
  test-original  Alle GiantSteps-Key-Tracks mit den Original-Labels (Beatport-Forum).
                 Nur zum Vergleich mit publizierten Zahlen, nicht für die Abnahme.

Nur Python-Standardbibliothek. Aufruf (vom Repo-Root):
  python3 scripts/key-datasets/build_reference.py [--data TestData/KeyDatasets]
"""

import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
import zipfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs/research/key-datasets/reference.json"

# Tonklasse → Camelot (KEY-spec.md §5). Index = Tonika, C = 0.
CAMELOT_MINOR = [5, 12, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10]
CAMELOT_MAJOR = [8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1]
PITCH = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}

# Zusätze, die Dur bzw. Moll nicht verlassen. Alles andere (dorian, phrygian,
# mixolydian, …) gilt als modale Skala und fliegt raus (§6.1).
TONAL_QUALIFIERS = {
    "minor": {"", "aeolian", "harmonic", "melodic"},
    "major": {"", "ionian"},
}

KEY_RE = re.compile(r"^\s*([A-Ga-g])\s*([#b♯♭]?)\s+(major|minor)\s*(\w*)\s*$")


def parse_key(label):
    """'Eb minor aeolian' → ('2A', None) oder (None, Ausschlussgrund)."""
    if label is None or not label.strip() or label.strip() == "-":
        return None, "kein Label"
    if "|" in label or "/" in label:
        return None, "mehrdeutig/Wechsel"
    m = KEY_RE.match(label)
    if not m:
        return None, "other/atonal"
    letter, acc, mode, qual = m.groups()
    if qual.lower() not in TONAL_QUALIFIERS[mode]:
        return None, "modal"
    pc = PITCH[letter.upper()] + {"#": 1, "♯": 1, "b": -1, "♭": -1, "": 0}[acc]
    pc %= 12
    if mode == "minor":
        return f"{CAMELOT_MINOR[pc]}A", None
    return f"{CAMELOT_MAJOR[pc]}B", None


def read_genre(path):
    """Beatport-Genre aus einer GiantSteps-.genre-Datei, vereinheitlicht:
    'drum-and-bass' und 'drum & bass' → 'drum and bass'. Fehlt die Datei: None."""
    try:
        raw = path.read_text().strip().lower()
    except FileNotFoundError:
        return None
    if not raw:
        return None
    raw = raw.replace("&", " and ").replace("-", " ").replace("/", " ")
    return " ".join(raw.split())


def read_xlsx_rows(path):
    """Erstes Tabellenblatt als Liste von {Spaltenbuchstabe: Wert}."""
    ns = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
    z = zipfile.ZipFile(path)
    strings = [
        "".join(t.text or "" for t in si.iter(f"{{{ns['m']}}}t"))
        for si in ET.fromstring(z.read("xl/sharedStrings.xml")).findall("m:si", ns)
    ]
    sheet = ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
    rows = []
    for r in sheet.find("m:sheetData", ns):
        row = {}
        for c in r:
            v = c.find("m:v", ns)
            if v is None:
                continue
            col = re.sub(r"\d", "", c.get("r"))
            row[col] = strings[int(v.text)] if c.get("t") == "s" else v.text
        rows.append(row)
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default=str(ROOT / "TestData/KeyDatasets"))
    args = ap.parse_args()
    data = Path(args.data)

    tracks = []
    report = {}

    # --- Train: GiantSteps MTG Key -------------------------------------------
    mtg = data / "giantsteps-mtg-key"
    reasons = Counter()
    lines = (mtg / "repo/annotations/annotations.txt").read_text().splitlines()
    for line in lines[1:]:
        if not line.strip():
            continue
        tid, label, conf = (line.split("\t") + ["", ""])[:3]
        tid = tid.strip()
        conf = int(conf) if conf.strip().isdigit() else None
        key, why = parse_key(label)
        if why is None and conf != 2:
            why = f"Konfidenz {conf}"
        audio = mtg / f"audio/{tid}.LOFI.mp3"
        if why is None and not audio.exists():
            why = "Audio fehlt"
        if why:
            reasons[why] += 1
            continue
        reasons["aufgenommen"] += 1
        tracks.append({"id": f"mtg-{tid}", "set": "train", "file": str(audio.relative_to(data)),
                       "key": key, "label": label.strip(), "confidence": conf,
                       "genre": read_genre(mtg / f"repo/annotations/genre/{tid}.LOFI.genre")})
    report["train"] = reasons

    # --- Audio-Auflösung für GiantSteps Key ----------------------------------
    gs = data / "giantsteps-key"
    plus_audio = {}
    plus_dir = data / "giantsteps-plus/audio/audio"
    if plus_dir.exists():
        for f in plus_dir.glob("*.mp3"):
            plus_audio[f.name.split(" ", 1)[0]] = f

    def gs_audio(tid):
        primary = gs / f"audio/{tid}.LOFI.mp3"
        if primary.exists():
            return primary
        return plus_audio.get(tid)   # gleicher Track aus GiantSteps+, andere Tags

    gs_ids = sorted(p.name.split(".")[0] for p in (gs / "repo/annotations/key").glob("*.key"))

    # --- Test: GiantSteps-Key-Tracks mit GiantSteps+-Labels -------------------
    # Spalten laut Kopfzeile: A id, B Status (+ revidiert / * nur Original),
    # H global-key, I confidence, N key-change.
    rows = read_xlsx_rows(data / "giantsteps-plus/GiantSteps+.xlsx")
    header = rows[0]
    col = {v: k for k, v in header.items()}
    for needed in ("id", "+", "global-key", "confidence", "key-change"):
        if needed not in col:
            sys.exit(f"GiantSteps+.xlsx: Spalte '{needed}' nicht gefunden – Format geändert?")
    gs_set = set(gs_ids)
    reasons = Counter()
    for row in rows[1:]:
        tid = row.get(col["id"], "").strip()
        label = row.get(col["global-key"])
        conf = row.get(col["confidence"])
        conf = int(conf) if conf and conf.isdigit() else None
        why = None
        if tid not in gs_set:
            why = "nicht in GiantSteps Key"
        elif row.get(col["+"]) != "+":
            why = "nicht revidiert"
        elif row.get(col["key-change"]):
            why = "mehrdeutig/Wechsel"
        if why is None:
            key, why = parse_key(label)
        if why is None and conf != 2:
            why = f"Konfidenz {conf}"
        audio = gs_audio(tid) if why is None else None
        if why is None and audio is None:
            why = "Audio fehlt"
        if why:
            reasons[why] += 1
            continue
        reasons["aufgenommen"] += 1
        tracks.append({"id": f"gsk-{tid}", "set": "test", "file": str(audio.relative_to(data)),
                       "key": key, "label": label.strip(), "confidence": conf,
                       "genre": read_genre(gs / f"repo/annotations/genre/{tid}.LOFI.genre")})
    report["test"] = reasons

    # --- Test-Original: GiantSteps Key mit Beatport-Forum-Labels -------------
    reasons = Counter()
    for tid in gs_ids:
        label = (gs / f"repo/annotations/key/{tid}.LOFI.key").read_text()
        key, why = parse_key(label)
        audio = gs_audio(tid) if why is None else None
        if why is None and audio is None:
            why = "Audio fehlt"
        if why:
            reasons[why] += 1
            continue
        reasons["aufgenommen"] += 1
        tracks.append({"id": f"gsk-{tid}", "set": "test-original", "file": str(audio.relative_to(data)),
                       "key": key, "label": label.strip(), "confidence": None,
                       "genre": read_genre(gs / f"repo/annotations/genre/{tid}.LOFI.genre")})
    report["test-original"] = reasons

    # Sicherheitsnetz: Train und Test dürfen keine Tracks teilen.
    train_ids = {t["id"].split("-", 1)[1] for t in tracks if t["set"] == "train"}
    test_ids = {t["id"].split("-", 1)[1] for t in tracks if t["set"] != "train"}
    overlap = train_ids & test_ids
    if overlap:
        sys.exit(f"Train und Test überschneiden sich: {sorted(overlap)[:10]} …")

    tracks.sort(key=lambda t: (t["set"], t["id"]))
    out = {
        "version": 1,
        "generatedBy": "scripts/key-datasets/build_reference.py",
        "dataRoot": "TestData/KeyDatasets",
        "note": "Pfade relativ zu dataRoot. Keys in Camelot. Siehe README.md im selben Ordner.",
        "tracks": tracks,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")

    for name, r in report.items():
        print(f"{name}: " + ", ".join(f"{k} {v}" for k, v in r.most_common()))
    for name in ("train", "test", "test-original"):
        genres = Counter(t["genre"] for t in tracks if t["set"] == name)
        print(f"Genres {name}: " + ", ".join(f"{g} {n}" for g, n in genres.most_common()))
    print(f"→ {OUT.relative_to(ROOT)} ({len(tracks)} Einträge)")


if __name__ == "__main__":
    main()
