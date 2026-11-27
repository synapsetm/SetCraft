# Stufe 1: Verfeinerungen der Key-Erkennung – Zusammenfassung

- Experimente: 2026-11-27/28, ausschliesslich auf `train` (GiantSteps MTG Key, 1159 Tracks)
- Details der Modellauswahl: `2026-11-27-chroma-tuning-cc9acf5d3581-stufe1.md` (+ `.json`)
- Die Test-Sets wurden **nicht** erneut gemessen: Es gibt keine auf `train` begründete Änderung (KEY-spec §9).

## Ergebnis

**Keine der vier Verfeinerungen bringt einen belastbaren Gewinn. Die Default-Konfiguration aus Schritt 5
bleibt unverändert** (BRAW, Kosinus, Oktav-Gewichte 0.3/1.2/1.2/1/1/0.8, Spektralanalyse nach Sha'ath).
Brauchbar ist dagegen das neue **Sicherheitsmass**: Es trennt sichere von unsicheren Keys deutlich.

## Spektralanalyse (neue Analyse je Variante, bester Rasterpunkt)

| Variante | MIREX | Δ |
|---|---:|---:|
| Basis (Sha'ath) | 66.25 | |
| Log-Kompression pro Frame, η = 1 | 66.62 | +0.4 |
| η = 10 | 65.28 | −1.0 |
| η = 100 | 64.61 | −1.6 |
| η = 1000 | 64.37 | −1.9 |
| Stimmungssuche ±⅓ Halbton | 65.96 | −0.3 |

+0.4 liegt im Rauschen; stärkere Kompression hebt leise, oft geräuschhafte Passagen zu sehr an. Die
Stimmungssuche bestätigt Sha'aths Befund: digital produzierte EDM ist fast immer auf A440 gestimmt.

## Modale Zusatz-Templates (Raster, ohne neue Analyse)

Aus BRAW durch Tausch der veränderten Stufe abgeleitet (phrygisch, dorisch, harmonisch Moll, mixolydisch),
erkannt wird weiterhin Dur/Moll derselben Tonika. Beim besten Rasterpunkt (BRAW, Kosinus, tiefste Oktave
×0.5): ohne Modi **66.25**, mit phrygisch 65.50; ohne tiefste Oktave 65.88 zu 65.64. Bei den besten
Rasterpunkten liegen die Modi durchwegs leicht darunter – BRAW trägt die EDM-typischen Stufen (♭7, ♭6)
offenbar schon in sich.

Faraldos Zusatzprofile («majmin», «other») sind etwas anderes als Kirchentonarten; «majmin» wurde nicht
übernommen, weil nicht dokumentiert ist, aus welchen Tracks es stammt (möglicherweise GiantSteps+ = unser
Test-Set), und «other» hat laut Faraldo selbst geschadet (Dissertation, Abb. 6.15).

## Obertonkorrektur und Profilwerte (Koordinatensuche, fünffache Kreuzvalidierung)

| Variante | Parameter | Gewinn in der Kreuzvalidierung |
|---|---:|---:|
| nur Oktav-Gewichte (**= heutiger Default**) | 5 | +0.7 ± 0.4 |
| Oktav-Gewichte + Obertöne | 8 | +0.3 bis +0.4 ± 0.7 |
| nur Profilwerte | 22 | −0.4 bis +0.5 |
| Profile + Oktav-Gewichte + Obertöne | 30 | +0.9 bis +1.2 |

- Die Obertonkorrektur verschlechtert das Ergebnis, sobald sie zu den Oktav-Gewichten dazukommt.
- Nur zusammen mit frei getunten Profilwerten (30 Parameter) gibt es ein knapp besseres CV-Ergebnis –
  0.45 Punkte über «nur Oktav-Gewichte», bei einem gepaarten Standardfehler von 0.55: nicht signifikant.
  In-Sample wären es +3.7 statt +0.9 bis +1.2, also wieder deutliche Überanpassung.
- Nach der 1-SE-Regel (Standardfehler des CV-Scores 1.55) bleibt die einfachste Variante.

**Korrektur am Werkzeug:** Die 1-SE-Regel war mit dem gepaarten Standardfehler des Gewinns umgesetzt,
strenger als bei Hastie/Tibshirani/Friedman beschrieben. Damit hätte der Tuner das 30-Parameter-Modell
gewählt, weil «nur Oktav-Gewichte» die Schwelle um 0.02 Punkte verfehlte. Jetzt nutzt er den
Standardfehler des CV-Scores wie im Buch. Am Ergebnis von Schritt 5 ändert das nichts.

## Sicherheitsmass (Confidence)

Abstand der Ähnlichkeit zur besten *anderen* Tonart (`KeyClassifier.estimate`). Gemessen auf den
zurückgehaltenen Folds der Default-Konfiguration, Tracks in fünf gleich grosse Gruppen geteilt:

| Fünftel | Abstand | exakt | Camelot-inkompatibel | MIREX |
|---:|---|---:|---:|---:|
| 1 (unsicherste) | 0.000–0.006 | 35.1 % | 41.1 % | 48.4 |
| 2 | 0.006–0.013 | 49.1 % | 30.6 % | 61.1 |
| 3 | 0.013–0.021 | 56.9 % | 29.7 % | 66.7 |
| 4 | 0.021–0.029 | 73.3 % | 18.5 % | 79.3 |
| 5 (sicherste) | 0.029–0.068 | 73.7 % | 16.4 % | 79.4 |

Das unsicherste Fünftel liegt nur in einem von drei Fällen exakt richtig und in 41 % störend daneben;
die sicheren zwei Fünftel in drei von vier Fällen. `train` ist das schwierigste Set (insgesamt 58.6 %
exakt) – auf klaren Tracks liegen alle Gruppen höher. Für eine Markierung unsicherer Keys in der App
bietet sich ein Schwellwert um 0.006 (unterstes Fünftel) bis 0.013 (unterste zwei Fünftel) an.

## Folgerung

Mit der Chroma-/Profil-Methode scheint auf diesen Daten das Machbare weitgehend ausgereizt. Grössere
Sprünge verspricht erst Stufe 2 (eigenes neuronales Netz). Unabhängig davon kann das Sicherheitsmass
unsichere Keys in der App kennzeichnen.
