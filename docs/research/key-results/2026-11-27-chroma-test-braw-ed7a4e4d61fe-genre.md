# Key-Messung: chroma, Set `test`

- Datum: 2026-11-27
- Analyzer: `chroma` (Konfiguration `braw-ed7a4e4d61fe`)
- Parameter: Profil braw, cosine, Oktav-Gewichte 0.3/1.2/1.2/1/1/0.8, p = 0.8, 6 Oktaven ab MIDI 24, FFT 16384/4096, Tiefpass 2100 Hz, Ziel-Rate 4410 Hz
- Referenz: `docs/research/key-datasets/reference.json`
- Tracks: 257, ohne Ergebnis: 0 (davon Fehler: 0)

**MIREX-Score: 81.3**

| Beziehung | Anzahl | Anteil |
|---|---:|---:|
| Exakt | 189 | 73.5 % |
| Quinte (Dominante) | 23 | 8.9 % |
| Quarte (Subdominante) | 9 | 3.5 % |
| Paralleltonart (relativ) | 10 | 3.9 % |
| Gleichnamig (parallel) | 5 | 1.9 % |
| Falsch | 21 | 8.2 % |

Camelot-inkompatible Fehler (gleichnamig + falsch): **10.1 %**

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.23 s, P90 0.26 s.

## Nach Genre (nur Gruppen ab 20 Tracks)

| Genre | n | MIREX | Exakt | Camelot-inkompatibel |
|---|---:|---:|---:|---:|
| tech house | 40 | 87.5 | 82.5 % | 7.5 % |
| progressive house | 38 | 79.7 | 73.7 % | 13.2 % |
| deep house | 35 | 84.3 | 74.3 % | 5.7 % |
| trance | 35 | 75.4 | 62.9 % | 8.6 % |
| electro house | 31 | 85.5 | 80.6 % | 9.7 % |

## Fehltreffer (68)

| Track | Label | erwartet | erkannt | Beziehung |
|---|---|---|---|---|
| gsk-1034795 | Gb minor harmonic | 11A | 12A | fifth |
| gsk-1041574 | Ab major | 4B | 5A | other |
| gsk-1234750 | F major ionian | 7B | 8A | other |
| gsk-1234752 | B minor aeolian | 10A | 10B | relative |
| gsk-1353830 | D minor | 7A | 8A | fifth |
| gsk-1389887 | F major | 7B | 8A | other |
| gsk-1681077 | C major | 8B | 4A | other |
| gsk-1771576 | C minor | 5A | 6A | fifth |
| gsk-1822502 | D minor | 7A | 6A | fourth |
| gsk-1856889 | Bb minor | 3A | 5A | other |
| gsk-1904501 | A minor | 8A | 7A | fourth |
| gsk-1944125 | C major | 8B | 5A | parallel |
| gsk-2047796 | D minor aeolian | 7A | 8B | other |
| gsk-2054968 | C major | 8B | 5A | parallel |
| gsk-208158 | E minor aeolian | 9A | 10B | other |
| gsk-2673157 | Bb minor | 3A | 10A | other |
| gsk-2673254 | D minor | 7A | 10A | other |
| gsk-3014118 | E minor | 9A | 10A | fifth |
| gsk-3116329 | G minor | 6A | 8A | other |
| gsk-3250632 | F minor aeolian | 4A | 3A | fourth |
| gsk-3262951 | C minor aeolian | 5A | 5B | relative |
| gsk-3274260 | D minor aeolian | 7A | 8A | fifth |
| gsk-3317417 | G minor aeolian | 6A | 6B | relative |
| gsk-3334471 | Db minor harmonic | 12A | 1A | fifth |
| gsk-3345479 | D minor | 7A | 8A | fifth |
| gsk-3383171 | A major | 11B | 8A | parallel |
| gsk-3415063 | G minor aeolian | 6A | 6B | relative |
| gsk-3426285 | Eb minor | 2A | 3A | fifth |
| gsk-3467773 | Bb minor aeolian | 3A | 3B | relative |
| gsk-3519499 | Ab minor aeolian | 1A | 2A | fifth |
| gsk-3533740 | B minor aeolian | 10A | 9A | fourth |
| gsk-3625299 | G minor aeolian | 6A | 6B | relative |
| gsk-3625787 | G minor aeolian | 6A | 5A | fourth |
| gsk-3628628 | E minor melodic | 9A | 10A | fifth |
| gsk-3668409 | E minor aeolian | 9A | 10A | fifth |
| gsk-3841927 | C minor aeolian | 5A | 3A | other |
| gsk-3949799 | A minor aeolian | 8A | 7B | other |
| gsk-3958755 | Eb major | 5B | 2A | parallel |
| gsk-3958861 | E minor aeolian | 9A | 9B | relative |
| gsk-3979989 | Eb minor | 2A | 3A | fifth |
| gsk-4014747 | C minor | 5A | 6A | fifth |
| gsk-4014749 | C minor | 5A | 6A | fifth |
| gsk-4093908 | C minor aeolian | 5A | 6A | fifth |
| gsk-4173942 | C major ionian | 8B | 9A | other |
| gsk-4191993 | E minor | 9A | 10A | fifth |
| gsk-4207145 | Eb minor aeolian | 2A | 3A | fifth |
| gsk-423054 | D minor | 7A | 5A | other |
| gsk-4325645 | C minor aeolian | 5A | 4A | fourth |
| gsk-4325646 | D major ionian | 10B | 10A | relative |
| gsk-4360488 | F minor | 4A | 11A | other |
| gsk-4450726 | E minor | 9A | 10A | fifth |
| gsk-4505122 | Gb major ionian | 2B | 3A | other |
| gsk-4868146 | F minor aeolian | 4A | 4B | relative |
| gsk-4920936 | Db minor | 12A | 11A | fourth |
| gsk-4927725 | Eb minor aeolian | 2A | 1A | fourth |
| gsk-4934196 | A minor | 8A | 6A | other |
| gsk-4960012 | G major | 9B | 1A | other |
| gsk-4981541 | Bb minor | 3A | 4A | fifth |
| gsk-4997222 | Db minor harmonic | 12A | 1A | fifth |
| gsk-5013063 | E minor | 9A | 10A | fifth |
| gsk-5036476 | D major ionian | 10B | 10A | relative |
| gsk-634032 | E minor harmonic | 9A | 5A | other |
| gsk-677299 | Gb major | 2B | 11A | parallel |
| gsk-74982 | C minor aeolian | 5A | 3A | other |
| gsk-835903 | D minor aeolian | 7A | 8A | fifth |
| gsk-883724 | F minor aeolian | 4A | 3A | fourth |
| gsk-907837 | G minor | 6A | 3A | other |
| gsk-973819 | F minor aeolian | 4A | 5A | fifth |
