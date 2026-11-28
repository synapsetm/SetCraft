# Tempo-Messung: onset, Set `train`

- Datum: 2026-11-28
- Analyzer: `onset` (Konfiguration `onset-3a3604177a15`)
- Referenz: `docs/research/tempo-datasets/reference.json`
- Tracks: 465, davon mit v2-Tempo: 464; Analyse-Fehler: 0
- Labels: **v2** = Schreiber & Müller 2018 (Crowd-Tapping, wahrgenommene Oktave),
  **v1** = Knees et al. 2015 (Beatport-Forum, DJ-Konvention). Toleranz Acc1/Acc2: ±4 %.
- Genre-Preset: Beatport-Genre → `BPMRangePreset` (DnB, Psy-Trance, House, Disco, HipHop; sonst Universal).

| Korrektur | Acc1 v2 | Acc2 v2 | Acc1 v1 | Acc2 v1 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|---:|
| roh | 39.9 % | 92.2 % | 37.4 % | 86.7 % | 29.9 % |
| Universal | 70.5 % | 92.2 % | 66.2 % | 86.7 % | 55.5 % |
| Genre-Preset | 81.0 % | 91.6 % | 76.3 % | 86.7 % | 63.9 % |

### Oktav- und Triolenfehler gegen v1 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 174 | 225 | 4 | 23 | 0 | 0 | 0 | 39 |
| Universal | 308 | 83 | 12 | 23 | 2 | 0 | 0 | 37 |
| Genre-Preset | 355 | 26 | 22 | 13 | 8 | 0 | 0 | 41 |

### Oktav- und Triolenfehler gegen v2 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 185 | 241 | 2 | 20 | 0 | 0 | 0 | 16 |
| Universal | 327 | 94 | 7 | 20 | 0 | 0 | 0 | 16 |
| Genre-Preset | 376 | 32 | 17 | 11 | 6 | 0 | 0 | 22 |

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.32 s, P90 0.42 s.

## Nach Genre (Genre-Preset, nur Gruppen ab 20 Tracks)

| Genre | n | Acc1 v1 | Acc2 v2 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|
| drum and bass | 99 | 84.8 % | 98.0 % | 71.7 % |
| trance | 52 | 96.2 % | 96.2 % | 84.6 % |
| dubstep | 48 | 83.3 % | 91.7 % | 79.2 % |
| techno | 42 | 76.2 % | 90.5 % | 57.1 % |
| electronica | 41 | 58.5 % | 82.5 % | 53.7 % |
| psy trance | 27 | 77.8 % | 92.6 % | 59.3 % |
