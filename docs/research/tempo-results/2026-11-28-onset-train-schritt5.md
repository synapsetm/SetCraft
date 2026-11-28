# Tempo-Messung: onset, Set `train`

- Datum: 2026-11-28
- Analyzer: `onset` (Konfiguration `onset-acac54373012`)
- Referenz: `docs/research/tempo-datasets/reference.json`
- Tracks: 465, davon mit v2-Tempo: 464; Analyse-Fehler: 0
- Labels: **v2** = Schreiber & Müller 2018 (Crowd-Tapping, wahrgenommene Oktave),
  **v1** = Knees et al. 2015 (Beatport-Forum, DJ-Konvention). Toleranz Acc1/Acc2: ±4 %.
- Genre-Preset: Beatport-Genre → `BPMRangePreset` (DnB, Psy-Trance, House, Disco, HipHop; sonst Universal).

| Korrektur | Acc1 v2 | Acc2 v2 | Acc1 v1 | Acc2 v1 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|---:|
| roh | 81.9 % | 92.2 % | 74.4 % | 86.7 % | 61.3 % |
| Universal | 82.8 % | 92.2 % | 75.7 % | 86.7 % | 61.9 % |
| Genre-Preset | 82.3 % | 90.9 % | 76.3 % | 86.0 % | 63.0 % |

### Oktav- und Triolenfehler gegen v1 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 346 | 10 | 47 | 9 | 5 | 0 | 0 | 48 |
| Universal | 352 | 4 | 47 | 9 | 5 | 0 | 0 | 48 |
| Genre-Preset | 355 | 3 | 42 | 8 | 4 | 0 | 0 | 53 |

### Oktav- und Triolenfehler gegen v2 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 380 | 9 | 39 | 6 | 0 | 0 | 0 | 30 |
| Universal | 384 | 5 | 39 | 6 | 0 | 0 | 0 | 30 |
| Genre-Preset | 382 | 3 | 37 | 8 | 0 | 0 | 0 | 34 |

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.34 s, P90 0.36 s.

## Nach Genre (Genre-Preset, nur Gruppen ab 20 Tracks)

| Genre | n | Acc1 v1 | Acc2 v2 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|
| drum and bass | 99 | 84.8 % | 98.0 % | 70.7 % |
| trance | 52 | 96.2 % | 96.2 % | 82.7 % |
| dubstep | 48 | 85.4 % | 91.7 % | 79.2 % |
| techno | 42 | 78.6 % | 90.5 % | 59.5 % |
| electronica | 41 | 58.5 % | 82.5 % | 53.7 % |
| psy trance | 27 | 81.5 % | 96.3 % | 63.0 % |
