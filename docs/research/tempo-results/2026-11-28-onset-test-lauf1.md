# Tempo-Messung: onset, Set `test`

- Datum: 2026-11-28
- Analyzer: `onset` (Konfiguration `onset-acac54373012`)
- Referenz: `docs/research/tempo-datasets/reference.json`
- Tracks: 199, davon mit v2-Tempo: 197; Analyse-Fehler: 0
- Labels: **v2** = Schreiber & Müller 2018 (Crowd-Tapping, wahrgenommene Oktave),
  **v1** = Knees et al. 2015 (Beatport-Forum, DJ-Konvention). Toleranz Acc1/Acc2: ±4 %.
- Genre-Preset: Beatport-Genre → `BPMRangePreset` (DnB, Psy-Trance, House, Disco, HipHop; sonst Universal).

| Korrektur | Acc1 v2 | Acc2 v2 | Acc1 v1 | Acc2 v1 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|---:|
| roh | 85.3 % | 92.9 % | 71.9 % | 82.4 % | 60.8 % |
| Universal | 85.8 % | 92.4 % | 72.9 % | 81.9 % | 60.8 % |
| Genre-Preset | 86.8 % | 93.4 % | 73.9 % | 82.9 % | 61.8 % |

### Oktav- und Triolenfehler gegen v1 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 143 | 4 | 16 | 3 | 1 | 1 | 0 | 31 |
| Universal | 145 | 2 | 16 | 3 | 1 | 0 | 0 | 32 |
| Genre-Preset | 147 | 2 | 15 | 1 | 1 | 1 | 0 | 32 |

### Oktav- und Triolenfehler gegen v2 (Anzahl)

| Korrektur | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | ×3 | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| roh | 168 | 4 | 10 | 3 | 0 | 1 | 0 | 11 |
| Universal | 169 | 3 | 10 | 3 | 0 | 0 | 0 | 12 |
| Genre-Preset | 171 | 3 | 9 | 1 | 0 | 1 | 0 | 12 |

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.31 s, P90 0.36 s.

## Nach Genre (Genre-Preset, nur Gruppen ab 20 Tracks)

| Genre | n | Acc1 v1 | Acc2 v2 | ±0.5 BPM v1 |
|---|---:|---:|---:|---:|
| drum and bass | 40 | 90.0 % | 97.5 % | 77.5 % |
| dubstep | 28 | 71.4 % | 92.9 % | 67.9 % |
| trance | 22 | 95.5 % | 100.0 % | 90.9 % |
