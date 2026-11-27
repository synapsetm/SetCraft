# Key-Messung: keyfinder, Set `test-original`

- Datum: 2026-11-27
- Analyzer: `keyfinder` (Konfiguration `libkeyfinder-v1`)
- Referenz: `docs/research/key-datasets/reference.json`
- Tracks: 604, ohne Ergebnis: 0 (davon Fehler: 0)

**MIREX-Score: 69.0**

| Beziehung | Anzahl | Anteil |
|---|---:|---:|
| Exakt | 365 | 60.4 % |
| Quinte (Dominante) | 47 | 7.8 % |
| Quarte (Subdominante) | 20 | 3.3 % |
| Paralleltonart (relativ) | 39 | 6.5 % |
| Gleichnamig (parallel) | 34 | 5.6 % |
| Falsch | 99 | 16.4 % |

Camelot-inkompatible Fehler (gleichnamig + falsch): **22.0 %**

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.33 s, P90 0.36 s.

## Nach Genre (nur Gruppen ab 20 Tracks)

| Genre | n | MIREX | Exakt | Camelot-inkompatibel |
|---|---:|---:|---:|---:|
| progressive house | 88 | 68.0 | 56.8 % | 18.2 % |
| tech house | 81 | 65.8 | 56.8 % | 27.2 % |
| deep house | 77 | 77.1 | 70.1 % | 16.9 % |
| trance | 58 | 60.3 | 46.6 % | 22.4 % |
| electro house | 51 | 78.2 | 72.5 % | 13.7 % |
| house | 47 | 64.5 | 55.3 % | 25.5 % |
| drum and bass | 38 | 57.4 | 50.0 % | 34.2 % |
| techno | 34 | 63.5 | 52.9 % | 29.4 % |
| dubstep | 22 | 61.4 | 50.0 % | 27.3 % |
| electronica | 20 | 73.5 | 65.0 % | 20.0 % |

Nur Gesamtscore als Vergleichswert – keine Einzelergebnisse (KEY-spec.md §1).
