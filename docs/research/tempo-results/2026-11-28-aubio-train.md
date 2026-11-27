# Tempo-Messung: aubio, Set `train`

- Datum: 2026-11-28
- Analyzer: `aubio` (Konfiguration `aubio-raw-v1`)
- Referenz: `docs/research/tempo-datasets/reference.json`
- Tracks: 465, davon mit v2-Tempo: 464; Analyse-Fehler: 1
- Labels: **v2** = Schreiber & Müller 2018 (Crowd-Tapping, wahrgenommene Oktave),
  **v1** = Knees et al. 2015 (Beatport-Forum, DJ-Konvention). Toleranz Acc1/Acc2: ±4 %.
- Genre-Preset: Beatport-Genre → `BPMRangePreset` (DnB, Psy-Trance, House, Disco, HipHop; sonst Universal).

| Korrektur | Acc1 v2 | Acc2 v2 | Acc1 v1 | Acc2 v1 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|---:|
| roh | 39.0 % | 48.9 % | 32.9 % | 44.1 % | 1.1 % |
| Universal | 40.1 % | 48.7 % | 34.0 % | 43.9 % | 1.1 % |
| Genre-Preset | 58.4 % | 63.8 % | 51.8 % | 58.7 % | 1.3 % |

### Oktav- und Triolenfehler gegen v1 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 153 | 34 | 18 | 125 | 2 | 0 | 0 | 133 |
| Universal | 158 | 29 | 17 | 125 | 2 | 0 | 0 | 134 |
| Genre-Preset | 241 | 6 | 26 | 64 | 2 | 0 | 0 | 126 |

### Oktav- und Triolenfehler gegen v2 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 181 | 31 | 15 | 135 | 0 | 0 | 0 | 102 |
| Universal | 186 | 26 | 14 | 135 | 0 | 0 | 0 | 103 |
| Genre-Preset | 271 | 4 | 21 | 69 | 0 | 0 | 0 | 99 |

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.27 s, P90 0.28 s.

## Nach Genre (Genre-Preset, nur Gruppen ab 20 Tracks)

| Genre | n | Acc1 v1 | Acc2 v2 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|
| drum and bass | 99 | 81.8 % | 94.9 % | 1.0 % |
| trance | 52 | 55.8 % | 57.7 % | 0.0 % |
| dubstep | 48 | 39.6 % | 47.9 % | 0.0 % |
| techno | 42 | 45.2 % | 50.0 % | 0.0 % |
| electronica | 41 | 26.8 % | 37.5 % | 0.0 % |
| psy trance | 27 | 59.3 % | 70.4 % | 0.0 % |

Nur Gesamtwerte als Vergleich – keine Einzelergebnisse (BPM-spec.md §1).
