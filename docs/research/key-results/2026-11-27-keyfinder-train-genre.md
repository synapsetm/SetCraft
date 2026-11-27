# Key-Messung: keyfinder, Set `train`

- Datum: 2026-11-27
- Analyzer: `keyfinder` (Konfiguration `libkeyfinder-v1`)
- Referenz: `docs/research/key-datasets/reference.json`
- Tracks: 1159, ohne Ergebnis: 0 (davon Fehler: 0)

**MIREX-Score: 64.9**

| Beziehung | Anzahl | Anteil |
|---|---:|---:|
| Exakt | 634 | 54.7 % |
| Quinte (Dominante) | 86 | 7.4 % |
| Quarte (Subdominante) | 39 | 3.4 % |
| Paralleltonart (relativ) | 69 | 6.0 % |
| Gleichnamig (parallel) | 174 | 15.0 % |
| Falsch | 157 | 13.5 % |

Camelot-inkompatible Fehler (gleichnamig + falsch): **28.6 %**

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.35 s, P90 0.37 s.

## Nach Genre (nur Gruppen ab 20 Tracks)

| Genre | n | MIREX | Exakt | Camelot-inkompatibel |
|---|---:|---:|---:|---:|
| breaks | 84 | 71.4 | 61.9 % | 23.8 % |
| hip hop | 83 | 56.4 | 44.6 % | 33.7 % |
| psy trance | 83 | 78.4 | 73.5 % | 20.5 % |
| trance | 83 | 63.5 | 50.6 % | 28.9 % |
| electro house | 82 | 60.9 | 50.0 % | 39.0 % |
| progressive house | 82 | 68.5 | 57.3 % | 28.0 % |
| electronica | 77 | 63.0 | 50.6 % | 24.7 % |
| chill out | 76 | 63.9 | 56.6 % | 27.6 % |
| house | 76 | 63.8 | 53.9 % | 26.3 % |
| tech house | 71 | 64.2 | 53.5 % | 29.6 % |
| hard dance | 70 | 71.7 | 64.3 % | 21.4 % |
| deep house | 65 | 66.0 | 52.3 % | 18.5 % |
| dubstep | 62 | 59.5 | 48.4 % | 33.9 % |
| drum and bass | 58 | 67.6 | 60.3 % | 25.9 % |
| techno | 55 | 57.3 | 45.5 % | 41.8 % |
| minimal | 52 | 56.5 | 46.2 % | 38.5 % |

Nur Gesamtscore als Vergleichswert – keine Einzelergebnisse (KEY-spec.md §1).
