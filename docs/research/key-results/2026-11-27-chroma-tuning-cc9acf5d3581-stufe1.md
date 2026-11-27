# Tuning der Klassifikation auf `train`

- Datum: 2026-11-27
- Set: `train`, 1159 Tracks (0 ohne Chromagramm), 5 Folds (feste Zuordnung über einen Hash der Track-ID)
- Spektralanalyse: p = 0.8, 6 Oktaven ab MIDI 24, FFT 16384/4096, Tiefpass 2100 Hz, Ziel-Rate 4410 Hz (Spektrum `cc9acf5d3581`)
- Vergleich: libKeyFinder auf `train` **64.9** (nur Gesamtscore)
- Getunt wird ausschliesslich auf `train`; `test` und `test-original` bleiben für den Entscheid (KEY-spec.md §9).

## 1. Raster (ohne Anpassung)

| Rang | Profil / Ähnlichkeit / Oktav-Gewichte / Modi | MIREX |
|---:|---|---:|
| 1 | braw / cosine / tiefste ×0.5 / ohne Modi | 66.2 |
| 2 | braw / cosine / ohne tiefste / ohne Modi | 65.9 |
| 3 | braw / cosine / ohne tiefste / +phrygisch | 65.6 |
| 4 | braw / cosine / tiefste ×0.5 / +phrygisch | 65.5 |
| 5 | braw / cosine / zwei tiefste ×0.5 / ohne Modi | 65.3 |
| 6 | braw / cosine / ohne tiefste / +phrygisch+dorisch | 65.2 |
| 7 | braw / cosine / tiefste ×0.5 / +phrygisch+dorisch | 65.1 |
| 8 | braw / cosine / zwei tiefste ×0.5 / +phrygisch | 64.5 |
| 9 | braw / cosine / ohne tiefste / +alle Modi | 64.3 |
| 10 | braw / cosine / zwei tiefste ×0.5 / +phrygisch+dorisch | 64.0 |
| 11 | braw / cosine / alle 1 / ohne Modi | 64.0 |
| 12 | braw / cosine / tiefste ×0.5 / +alle Modi | 63.9 |
| 166 | krumhansl / cosine / alle 1 / ohne Modi (Sha'ath-Defaults) | 52.8 |

## 2. Modellauswahl per Kreuzvalidierung

Start: **braw / cosine / tiefste ×0.5 / ohne Modi**. Jede Variante sucht pro Fold auf den übrigen 4 Folds und wird
auf dem zurückgehaltenen bewertet. Der Startpunkt selbst ist auf dem ganzen Train-Set ausgewählt
(Auswahl unter 288 festen Varianten, kaum Überanpassung).

| Variante | Parameter | Start | getunt | Δ (± SE) | Δ je Fold |
|---|---:|---:|---:|---:|---|
| nur Oktav-Gewichte, Schritte bis 0.05 **← gewählt** | 5 | 66.2 | 67.0 | +0.7 ± 0.4 | +0.2 / +1.1 / +1.0 / +1.8 / -0.3 |
| nur Oktav-Gewichte, Schritte bis 0.0125 | 5 | 66.2 | 67.0 | +0.8 ± 0.4 | -0.3 / +1.1 / +1.2 / +1.8 / +0.1 |
| Oktav-Gewichte + Obertöne, Schritte bis 0.05 | 8 | 66.2 | 66.5 | +0.3 ± 0.7 | +0.2 / -1.6 / +1.8 / +1.8 / -0.8 |
| Oktav-Gewichte + Obertöne, Schritte bis 0.0125 | 8 | 66.2 | 66.7 | +0.4 ± 0.7 | +1.0 / -1.6 / +1.1 / +2.3 / -0.8 |
| nur Profilwerte, Schritte bis 0.05 | 22 | 66.2 | 65.9 | -0.4 ± 0.7 | +1.5 / -1.8 / +1.0 / -1.5 / -1.3 |
| nur Profilwerte, Schritte bis 0.0125 | 22 | 66.2 | 66.7 | +0.5 ± 0.5 | +1.6 / +0.3 / +1.3 / -1.0 / +0.1 |
| Profile + Oktav-Gewichte + Obertöne, Schritte bis 0.05 | 30 | 66.2 | 67.1 | +0.9 ± 0.7 | +1.9 / -0.8 / +2.2 / +1.7 / -0.7 |
| Profile + Oktav-Gewichte + Obertöne, Schritte bis 0.0125 (beste) | 30 | 66.2 | 67.5 | +1.2 ± 0.4 | +1.9 / +0.4 / +2.3 / +1.2 / +0.1 |

Auswahl nach der 1-SE-Regel (Hastie/Tibshirani/Friedman, *The Elements of Statistical Learning*,
§7.10): die einfachste Variante, deren Score höchstens einen Standardfehler unter der besten liegt.
Standardfehler des CV-Scores der besten Variante über die Folds: 1.55
Punkte, Schwelle 65.9. Reihenfolge der Tabelle = von einfach zu komplex.
«± SE» beim Gewinn ist der gepaarte Standardfehler gegenüber dem Start.

Gewählte Variante je Fold:

| Fold | n | Start | getunt | Δ | getunt (In-Sample) |
|---:|---:|---:|---:|---:|---:|
| 0 | 234 | 62.0 | 62.1 | +0.2 | 69.1 |
| 1 | 224 | 72.2 | 73.3 | +1.1 | 66.3 |
| 2 | 252 | 62.5 | 63.4 | +1.0 | 68.6 |
| 3 | 217 | 67.0 | 68.8 | +1.8 | 67.4 |
| 4 | 232 | 68.2 | 67.9 | -0.3 | 67.6 |
| **Mittel** | 1159 | **66.2** | **67.0** | **+0.7** | |

## 3. Endgültig auf dem ganzen Train-Set (In-Sample, optimistisch)

| Beziehung | Start | getunt |
|---|---:|---:|
| Exakt | 656 | 679 |
| Quinte (Dominante) | 92 | 85 |
| Quarte (Subdominante) | 50 | 46 |
| Paralleltonart (relativ) | 42 | 37 |
| Gleichnamig (parallel) | 141 | 144 |
| Falsch | 178 | 168 |
| **MIREX** | **66.2** | **67.7** |
| Camelot-inkompatibel | 27.5 % | 26.9 % |

## 4. Kalibrierung der Confidence

Sicherheitsmass = Abstand der Ähnlichkeit zur besten *anderen* Tonart. Die Tracks sind nach diesem
Mass in fünf gleich grosse Gruppen geteilt, gemessen auf den zurückgehaltenen Folds.

| Fünftel | Abstand | n | exakt | Camelot-inkompatibel | MIREX |
|---:|---|---:|---:|---:|---:|
| 1 | 0.000–0.006 | 231 | 35.1 % | 41.1 % | 48.4 |
| 2 | 0.006–0.013 | 232 | 49.1 % | 30.6 % | 61.1 |
| 3 | 0.013–0.021 | 232 | 56.9 % | 29.7 % | 66.7 |
| 4 | 0.021–0.029 | 232 | 73.3 % | 18.5 % | 79.3 |
| 5 | 0.029–0.068 | 232 | 73.7 % | 16.4 % | 79.4 |

## Ergebnis (cosine, Werte auf 3 Stellen gerundet)

| Stufe | 1 | ♭2 | 2 | ♭3 | 3 | 4 | ♯4 | 5 | ♭6 | 6 | ♭7 | 7 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Dur | 1.000 | 0.160 | 0.420 | 0.160 | 0.530 | 0.370 | 0.160 | 0.770 | 0.170 | 0.380 | 0.210 | 0.300 |
| Moll | 1.000 | 0.230 | 0.360 | 0.390 | 0.290 | 0.380 | 0.200 | 0.740 | 0.270 | 0.220 | 0.420 | 0.230 |

- Modale Zusatz-Templates: keine
- Oktav-Gewichte ab MIDI 24: 0.300, 1.200, 1.200, 1.000, 1.000, 0.800
- Obertöne: h3 0.000, h5 0.000, h6 0.000

Massgeblich für die Übernahme ist die Kreuzvalidierung, nicht der In-Sample-Wert. Das endgültige
Urteil fällt auf den Test-Sets.
