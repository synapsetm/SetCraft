# Tempo-Messung: aubio, Set `test`

- Datum: 2026-11-28
- Analyzer: `aubio` (Konfiguration `aubio-raw-v1`)
- Referenz: `docs/research/tempo-datasets/reference.json`
- Tracks: 199, davon mit v2-Tempo: 197; Analyse-Fehler: 0
- Labels: **v2** = Schreiber & Müller 2018 (Crowd-Tapping, wahrgenommene Oktave),
  **v1** = Knees et al. 2015 (Beatport-Forum, DJ-Konvention). Toleranz Acc1/Acc2: ±4 %.
- Genre-Preset: Beatport-Genre → `BPMRangePreset` (DnB, Psy-Trance, House, Disco, HipHop; sonst Universal).

| Korrektur | Acc1 v2 | Acc2 v2 | Acc1 v1 | Acc2 v1 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|---:|
| roh | 42.1 % | 54.3 % | 35.2 % | 45.7 % | 1.0 % |
| Universal | 44.2 % | 54.3 % | 36.2 % | 45.7 % | 0.5 % |
| Genre-Preset | 60.9 % | 66.5 % | 51.8 % | 57.8 % | 1.0 % |

### Oktav- und Triolenfehler gegen v1 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 70 | 15 | 6 | 50 | 0 | 0 | 0 | 58 |
| Universal | 72 | 12 | 7 | 50 | 1 | 0 | 0 | 57 |
| Genre-Preset | 103 | 2 | 10 | 27 | 1 | 0 | 0 | 56 |

### Oktav- und Triolenfehler gegen v2 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 83 | 20 | 4 | 52 | 1 | 0 | 0 | 37 |
| Universal | 87 | 16 | 4 | 52 | 2 | 0 | 0 | 36 |
| Genre-Preset | 120 | 4 | 7 | 31 | 2 | 0 | 0 | 33 |

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.29 s, P90 0.31 s.

## Nach Genre (Genre-Preset, nur Gruppen ab 20 Tracks)

| Genre | n | Acc1 v1 | Acc2 v2 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|
| drum and bass | 40 | 82.5 % | 90.0 % | 2.5 % |
| dubstep | 28 | 25.0 % | 42.9 % | 0.0 % |
| trance | 22 | 59.1 % | 59.1 % | 0.0 % |

Nur Gesamtwerte als Vergleich – keine Einzelergebnisse (BPM-spec.md §1).
