# Schritt 4: Startprofile auf `train` (ChromaKeyAnalyzer, Defaults nach Sha'ath 2011)

- Datum: 2026-11-27
- Set: `train` (GiantSteps MTG Key, Konfidenz 2, eine Dur-/Moll-Tonart), 1159 Tracks
- Parameter: Tabelle C.8 – 6 Oktaven ab C1, p = 0.8, FFT 2^14/2^12, Blackman, Tiefpass 2100 Hz
- Vergleich: libKeyFinder auf demselben Set **64.9** (`2026-11-27-keyfinder-train.md`)
- Inkompatibel = Camelot-inkompatible Fehler (gleichnamig + falsch), libKeyFinder: 28.6 %

| Profil | Ähnlichkeit | MIREX | Exakt | Quinte | Quarte | Relativ | Gleichnamig | Falsch | Inkompatibel |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| braw | cosine | 64.0 | 624 | 95 | 56 | 43 | 146 | 195 | 29.4 % |
| braw | correlation | 61.1 | 587 | 89 | 38 | 75 | 177 | 193 | 31.9 % |
| bgate | correlation | 59.2 | 554 | 97 | 42 | 73 | 202 | 191 | 33.9 % |
| edmm | correlation | 58.2 | 542 | 120 | 34 | 97 | 134 | 232 | 31.6 % |
| bgate | cosine | 55.9 | 514 | 93 | 33 | 77 | 240 | 202 | 38.1 % |
| edma | correlation | 54.8 | 499 | 107 | 24 | 70 | 249 | 210 | 39.6 % |
| krumhansl | cosine | 52.8 | 467 | 151 | 22 | 53 | 212 | 254 | 40.2 % |
| temperley | cosine | 48.9 | 405 | 134 | 45 | 108 | 198 | 269 | 40.3 % |
| temperley | correlation | 48.9 | 405 | 134 | 45 | 108 | 198 | 269 | 40.3 % |
| krumhansl | correlation | 47.8 | 400 | 125 | 22 | 62 | 309 | 241 | 47.5 % |
| edma | cosine | 46.2 | 384 | 97 | 14 | 76 | 363 | 225 | 50.7 % |
| edmm | cosine | 27.4 | 232 | 43 | 18 | 90 | 140 | 636 | 67.0 % |

## Beobachtungen

- **Bestes Startprofil: BRAW mit Kosinus, 64.0**, nur 0.9 unter libKeyFinder. Einschränkung: Faraldo hat
  BRAW aus 600 Tracks *dieses* Datensatzes abgeleitet (Dissertation, §6.4.2). Der Train-Score ist für BRAW
  daher optimistisch. Massgeblich ist erst der Test-Score nach dem Tuning.
- Häufigster benannter Fehlertyp ist bei allen Profilen die **Dur/Moll-Verwechslung** (gleichnamig, 12–31 %).
  Danach folgen Quintfehler, bei Krumhansl auffällig viele (13 %).
- Kosinus gegen Korrelation hängt vom Profil ab. Bei Profilen mit grossem Wertebereich (EDMA, EDMM, BGATE)
  gewinnt die Korrelation, bei BRAW und Krumhansl der Kosinus. EDMM (flaches Dur) funktioniert nur mit
  Korrelation: Beim Kosinus ergibt das konstante Dur-Profil für alle 12 Dur-Tonarten denselben Wert und
  schlägt oft das Moll-Profil. Dann gewinnt die zuerst geprüfte Dur-Tonart, daher 636 Fehltreffer. Bei der
  Korrelation ist ein konstantes Profil nach Abzug des Mittelwerts null (Wert 0) und verliert fast immer, fast alles geht nach Moll.
- Temperley: Kosinus = Korrelation, weil Dur und Moll dieselben zwölf Werte enthalten (gleicher Mittelwert,
  gleiche Norm). Die Rangfolge der 24 Kandidaten ist dadurch identisch.
- Laufzeit: Median 0.18 s pro 2-min-Ausschnitt auf dem Mac (10 parallel).

Ausgangspunkt für Schritt 5: **BRAW + Kosinus**.
