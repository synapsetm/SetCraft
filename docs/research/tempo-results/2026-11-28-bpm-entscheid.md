# BPM: Entscheidungsmessung auf dem Test-Set

Kriterien: `docs/design/BPM-spec.md` §9 (festgelegt 2026-11-28 nach der aubio-Messung; das
Präzisions-Kriterium gegen v1 am 2026-11-28 durch die Drift-Prüfung ersetzt). Getunt wurde ausschliesslich
auf `train` (Folds 1–7, Schritte 3–5). Jeder Lauf auf `test` (Folds 8–10) wird hier protokolliert; eine
Änderung nach einem Lauf darf nur mit Ergebnissen auf `train` begründet werden.

## Protokoll der Test-Läufe

| Lauf | Datum | Konfiguration | Acc1 v1 | Acc2 v2 | Berichte |
|---:|---|---|---:|---:|---|
| 1 | 2026-11-28 | Default nach Schritt 5: Paper-Parameter, Kamm-Verfeinerung, Verdopplungs-Schwelle 90 (`onset-acac54373012`) | **73.9** | **93.4** | `2026-11-28-onset-test-lauf1.md` |

## Stand der Kriterien (nach Lauf 1, Genre-Preset)

| Kriterium | Schwelle | neu | aubio | Status |
|---|---|---:|---:|---|
| Acc2 gegen v2 (Puls richtig, Oktave egal) | ≥ 85 % | 93.4 % | 66.5 % | erfüllt (+8.4; Standardfehler ≈ 1.8) |
| Acc1 gegen v1 (richtiges Tempo in der DJ-Oktave) | ≥ 70 % | 73.9 % | 51.8 % | erfüllt (+3.9; Standardfehler ≈ 3.1) |
| In keiner Metrik schlechter als aubio | – | – | – | erfüllt: alle 15 Werte (3 Korrekturen × 5 Metriken) und alle drei Genres ab 20 Tracks |
| Drift-Prüfung eigene Tracks (§6.2) | ≥ 90 % | 98.1 % | 14.2 % | erfüllt (DnB 100 %, Psy 95.3 %; `2026-11-28-drift-onset-schritt5.md`) |
| Synthetische Tests (Kapitel 5) | alle grün | 14 Tempo-Tests | – | erfüllt |
| Laufzeit pro 7-min-Track (Mac, Release) | Tempo ≤ 2 s, Tempo + Key ≤ 3 s | 0.60 s Tempo + Key | – | erfüllt (`ChromaKeyPerformanceTests`) |
| Kein Fremdcode, Quellen im README | – | – | – | erfüllt (README, Abschnitt «Sources for the in-house tempo detection») |
| ±0.5 BPM gegen v1 (nur ausgewiesen) | – | 61.8 % | 1.0 % | – |

**Alle Abnahmekriterien sind erfüllt.** Acc1 liegt knapp über einem Standardfehler über der Schwelle;
Acc2 und die Drift-Prüfung klar.

## train und test im Vergleich (Genre-Preset)

| | `train` (465) | `test` (199) |
|---|---:|---:|
| Acc1 v1 | 76.3 % | 73.9 % |
| Acc2 v2 | 90.9 % | 93.4 % |
| ±0.5 BPM v1 | 63.0 % | 61.8 % |

Die Abweichungen liegen im Rauschen (Standardfehler auf `test` ≈ 2–3 Punkte), in beide Richtungen. Kein
Hinweis auf Überanpassung; getunt wurde ohnehin nur ein Parameter.

## Nach Genre (`test`, Genre-Preset, n ≥ 20)

| Genre | n | Acc1 v1 neu / aubio | Acc2 v2 neu / aubio | ±0.5 BPM v1 neu / aubio |
|---|---:|---:|---:|---:|
| Drum & Bass | 40 | 90.0 / 82.5 | 97.5 / 90.0 | 77.5 / 2.5 |
| Dubstep | 28 | 71.4 / 25.0 | 92.9 / 42.9 | 67.9 / 0.0 |
| Trance | 22 | 95.5 / 59.1 | 100.0 / 59.1 | 90.9 / 0.0 |

## Fehlerbild gegen v1 (`test`, Genre-Preset, Anzahl Tracks)

| | richtig | ×½ | ×2 | ×⅔ | ×1½ | ×⅓ | sonst |
|---|---:|---:|---:|---:|---:|---:|---:|
| neu | 147 | 2 | 15 | 1 | 1 | 1 | 32 |
| aubio | 103 | 2 | 10 | 27 | 1 | 0 | 56 |

- Den typischen aubio-Fehler (Triole, ×⅔: 27 Tracks) macht der neue Analyzer praktisch nicht mehr (1).
- Häufigster verbliebener Oktavfehler: ×2 (15). Das ist der Preis der Verdopplungs-Schwelle 90: Tracks,
  deren Label unter ~92 BPM liegt, landen im doppelten Tempo, wenn kein Preset sie zurückholt.
- «sonst» gegen v1: 32, gegen v2 nur 12. Bei mindestens 18 dieser 32 Tracks passt die Schätzung zur
  Crowd-Annotation v2 (bis auf Oktave oder Triole), nur nicht zu v1 – dort widersprechen sich die Labels.

## Einordnung (Literatur auf allen 664 Tracks, also nur Orientierung)

- Acc1 v1: Traktor 77.0 %, Rekordbox 74.5 % – der neue Analyzer liegt mit 73.9 % (test) bzw. 76.3 % (train)
  im selben Bereich.
- Acc2 v2: Schreiber 95.2 %, Böck 94.0 % – neu 93.4 % (test) bzw. 90.9 % (train).
- Acc2 v1: Traktor 88.7 %, Rekordbox 89.2 % – neu 82.9 % (test). Hier liegen die kommerziellen Tools vorn.

## Entscheid

**Entschieden 2026-11-28 (Autor): macOS und iOS nutzen den `OnsetTempoAnalyzer`.** aubio und libKeyFinder
werden danach aus den Apps entfernt und bleiben nur als Vergleich im Mess-Harness `KeyBench`.

Bei der Umstellung bedacht:
- Neu analysierte Tracks bekommen das richtige Tempo, rund 1.5 % tiefer als bisher mit aubio
  (z. B. 174.0 statt ~176.6).
- Analyse-Ergebnisse stehen bereits in den Datei-Tags (`persistAfterAnalysis`). Von aubio berechnete
  BPM bleiben dort stehen; analysiert wird nur, was keinen Wert hat. Neu rechnen geht auf dem Mac mit
  «Re-analyze» (überschreibt BPM und Key im Tag), auf iOS gibt es keinen solchen Befehl.
