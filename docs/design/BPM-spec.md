# BPM-Erkennung im Eigenbau (permissiv lizenziert)

Ziel: Eine eigene Tempo-Erkennung in Swift, die **aubio (GPL v3)** ersetzen kann, mindestens im iOS-Target.
Zusammen mit dem Key-Eigenbau (`docs/design/KEY-spec.md`) wird das iOS-Target damit frei von GPL-Analyse
und die Weitergabe per TestFlight lizenzrechtlich möglich. macOS darf aubio vorerst behalten.

Aufbau, Leitplanken und Harness bewusst parallel zur KEY-Spec.

---

## 1. Rechtliche Leitplanken (verbindlich)

- **Erlaubt:** Verfahren aus **publizierten Arbeiten** (Kapitel 10) in eigenem Code umsetzen, Quelle nennen.
- **Verboten:**
  - Code aus `aubio` (GPL), `madmom`, `Essentia` (AGPL), `librosa`-Implementierungen o. Ä. lesen,
    übersetzen oder abschreiben. aubios Tempo-Erkennung beruht auf Davies & Plumbley (2007) —
    das **Paper** darf umgesetzt werden, aubios **C-Code** nicht angeschaut werden.
  - Den eigenen Detektor auf die **Ausgaben von aubio** oder kommerzieller Software optimieren.
- **Erlaubt als Messlatte:** `AubioBPMAnalyzer` einmal über das Testset laufen lassen, **nur den Score** festhalten.
- **Optimierungsziel** sind ausschliesslich annotierte Referenzdaten (Kapitel 6).

---

## 2. Bestehende Architektur (Stand 2026-11)

- Protokoll `SetCraftCore/Sources/SetCraftCore/Analysis/Analyzer.swift`:
  ```swift
  public protocol BPMAnalyzer: Sendable {
      func analyzeBPM(url: URL, expectedRange: BPMRangePreset) async throws -> Double
  }
  ```
- Heute: `AubioBPMAnalyzer` → `PCMLoader.load(url:)` → `SetCraftAnalyzerBridge.analyzeBPM(...)` →
  `expectedRange.corrected(raw)`.
- `BPMRangePreset` (Universal 75–185, DnB 140–185, Psy-Trance 135–165, House 115–135, HipHop 75–110,
  Disco 105–130) korrigiert Oktav- und Triolenfehler mit den Faktoren ½, ⅔, 1½, 2. **Unverändert weiterverwenden.**

**Neu:** `OnsetTempoAnalyzer` (Name frei) im selben Ordner, implementiert `BPMAnalyzer`, nur Accelerate/vDSP.
- iOS: Pflicht, sobald die Abnahme erreicht ist. macOS: Umschaltung erst nach Vergleich.
- Optional (Stufe 2): erweitertes Ergebnis `TempoResult { bpm, firstBeatOffset, confidence }` für das
  Beatgrid in der Waveform. Dafür ein zusätzliches Protokoll, `BPMAnalyzer` bleibt kompatibel.

---

## 3. Verfahren

Grundlage: **Tzanetakis & Percival (2013, ICASSP)** – das Verfahren ist dort mit allen Parametern
beschrieben und liegt lokal vor (`docs/research/papers/`). Die erweiterte Fassung Percival & Tzanetakis
(2014, TASLP) ist nicht verfügbar und für die Umsetzung nicht nötig (entschieden 2026-11-28). Ergänzt um
die Beat-Ausrichtung nach **Ellis (2007)** und einen eigenen Präzisionsschritt. Pipeline:

**Dekodieren → Mono → Onset-Stärke-Signal (OSS) → Autokorrelation → Tempo-Kandidaten →
Kreuzkorrelation mit Pulsmustern → Oktav-Korrektur (BPMRangePreset) → Präzision auf 0.01 BPM**

### 3.1 Vorverarbeitung
- Mono (Mittelwert der Kanäle), Resampling auf eine feste Rate (z. B. 22.05 kHz oder 11.025 kHz).
- Ganzer Track wird analysiert. EDM hat konstantes Tempo; Intro/Outro ohne Kick tragen wenig zum OSS bei.

### 3.2 Onset-Stärke-Signal (Spectral Flux)
- STFT mit Hann-Fenster (Grössenordnung 1024 Samples, Hop 128–256 → OSS-Rate ca. 100–200 Hz).
- Log-Kompression der Beträge: `log(1 + γ·|X|)`.
- Spectral Flux: Summe der **positiven** Differenzen zum vorherigen Frame über alle Bins.
- Tiefpass/Glättung des OSS, Mittelwert abziehen.
- Optional für EDM prüfen: Bass-Band (< 200 Hz) stärker gewichten, weil die Kick das Tempo trägt.

### 3.3 Tempo-Kandidaten (Autokorrelation)
- Autokorrelation des OSS über Lags, die 50–220 BPM entsprechen (`lag = 60 · ossRate / bpm`).
- Harmonische Verstärkung: Wert bei Lag L um die Werte bei 2L und 4L ergänzen (Periodizität verstärken).
- Die stärksten Spitzen (z. B. 10) als Kandidaten, Peak-Position per parabolischer Interpolation verfeinern.

### 3.4 Kandidatenauswahl (Pulsmuster)
- Für jeden Kandidaten und jede Phase das OSS mit einem Pulsmuster kreuzkorrelieren
  (Impulse auf Beats, schwächere auf Halb- und Viertelschläge).
- Bewertung je Kandidat: maximale Korrelation über alle Phasen plus Varianz über die Phasen
  (klare Periodizität = hohe Varianz). Bester Kandidat gewinnt.
- Details und Gewichtungen nach Tzanetakis & Percival (2013) übernehmen und auf Train justieren.

### 3.5 Oktav- und Triolenfehler
- Ergebnis durch das vorhandene `BPMRangePreset.corrected(_:)` schicken. Keine zweite Logik bauen.
- **Getunt 2026-11-28:** Die Verdopplungs-Heuristik des Papers (bei einem 2:1-Kandidatenpaar das
  doppelte Tempo bis 68 BPM) steht für EDM auf **90 BPM** – sonst bleibt DnB im halben Tempo stehen.
  Acc1 v1 auf train: roh 37 → 74 %, Universal 66 → 76 %, Genre-Preset unverändert 76 %.
  `docs/research/tempo-results/2026-11-28-bpm-schritt5.md`.
- Im Harness zusätzlich **ohne** Korrektur messen, damit sichtbar ist, wie viel der Detektor selbst richtig macht.

### 3.6 Präzision auf 0.1 BPM (eigener Schritt)
Die Autokorrelation liefert nur ca. ±0.5 BPM. Für ein DJ-Tool zu grob. Zweistufig verfeinern:
1. **Beat-Positionen** über den ganzen Track bestimmen (Dynamische Programmierung nach Ellis 2007:
   Folge von Beats, die hohe OSS-Werte trifft und deren Abstände nahe der Kandidaten-Periode bleiben).
2. **Lineare Regression** Beat-Nummer → Zeit über alle Beats; Steigung = Periode → BPM.
   Ausreisser (Breakdowns ohne Kick) per robuster Regression oder Residuen-Schwelle ausschliessen.
- Ausgabe auf **0.1 BPM** runden (wie bisher angezeigt), intern 0.01.
- Nebenprodukt: Achsenabschnitt = Position des ersten Beats → Beatgrid (Stufe 2).
- **Umgesetzt 2026-11-28 mit Abweichung:** DP + Regression war auf echten Daten fragil (Phasensprünge
  zwischen Abschnitten → Ausreisser-Ausschluss bis zwei Drittel der Beats → ~0.4 % schief). Default ist
  stattdessen die **Kamm-Anpassung**: Periode und Phase eines starren Grids gemeinsam so, dass es über
  den ganzen Track möglichst viel Onset-Energie trifft. Drift-Prüfung auf eigenen Tracks: 98.1 % statt
  84.9 %. DP + Regression bleibt als Option. Details:
  `docs/research/tempo-results/2026-11-28-bpm-schritt4.md`.

### 3.7 Konfiguration
Alle Grössen (Sample-Rate, FFT/Hop, γ, Lag-Bereich, Anzahl Kandidaten, Pulsgewichte, Bass-Gewichtung)
als Konfigurations-Struct, damit der Harness sie variieren kann.

---

## 4. Typische Fehlerbilder (gezielt testen)
- **Halb-/Doppeltempo:** DnB 174 ↔ 87; HipHop 90 ↔ 180.
- **Triole:** Psytrance 146 als 97.3 (÷ 1.5) — durch `BPMRangePreset` abgedeckt, im Harness separat zählen.
- **Lange Breakdowns** ohne Kick: dürfen die Regression nicht verziehen.
- **Halftime-Abschnitte** in DnB/Dubstep.
- **Tempowechsel** (selten in EDM): als «nicht konstant» erkennen (hohe Residuen) statt falschen Mittelwert ausgeben.

---

## 5. Unit-Tests (synthetisch)
- Click-Track 145.37 BPM, 60 s → 145.4 ± 0.05.
- Click-Track mit Kick nur auf jedem 2. Beat → richtige Periode, nicht halbes Tempo.
- 4/4-Kick + Offbeat-Hihat bei 128.00 → 128.0.
- Track mit 32 Takten Breakdown ohne Kick in der Mitte → Abweichung < 0.05 BPM.
- Stille → Fehler `analysisFailed`, kein Wert.

---

## 6. Referenzdaten

### 6.1 GiantSteps Tempo (EDM)
- **GiantSteps Tempo Dataset:** 664 EDM-Ausschnitte (Beatport-Previews), Knees et al., ISMIR 2015.
  https://github.com/GiantSteps/giantsteps-tempo-dataset
- **Korrigierte Annotationen:** Schreiber & Müller, *A Crowdsourced Experiment for Tempo Estimation of
  Electronic Dance Music*, ISMIR 2018.
- **Entschieden 2026-11-28 – beide Fassungen messen:** v2 (Schreiber & Müller) ist das am häufigsten
  getappte Tempo der Crowd, also die *wahrgenommene* Oktave; v1 (Knees, Beatport-Forum) ist die
  DJ-Konvention mit exakten Werten. Beide stimmen nur bei 81.5 % der Tracks überein. Gemessen wird
  **Accuracy2 gegen v2** und **Accuracy1 (mit Genre-Preset) sowie ±0.5 BPM gegen v1**.
- **Aufteilung:** die 10 Folds, die das Repo mitliefert – Folds 1–7 = Train, 8–10 = Test (≈ 70/30).
  Versioniert in `docs/research/tempo-datasets/reference.json`.

**Einschränkung:** Die Annotationen sind meist **ganzzahlig** (Beatport-Angaben). Für Accuracy ±0.5 und
Oktavfehler gut geeignet, für die **0.1-BPM-Präzision nicht**.

### 6.2 Präzision prüfen
- Synthetische Tests (Kapitel 5).
- Ursprünglich geplant: 20–30 eigene Tracks mit Beatgrid-Sichtprüfung am Trackende. **Ersetzt
  (2026-11-28):** öffentliche Daten mit Beat-Annotationen ganzer Tracks – **RBMA Various Assets 2013**
  (30 Tracks, Beat-, Akkord- und Key-Annotationen aus dem GiantSteps-Projekt,
  https://github.com/GiantSteps/RBMA_various_annotations). Die Audios gibt es nur noch als Kauf auf
  Bandcamp (7 USD, FLAC). **Entschieden 2026-11-28: nicht gekauft** – die Tracks sind stilistisch bunt
  (kaum DnB/Psytrance) und nur 30.
- **Stattdessen: automatische Drift-Prüfung** auf eigenen ganzen Tracks (`TestData/TempoDatasets/DnB`,
  `…/Psy`; keine Annotation nötig; `KeyBench --mode drift`): starres Grid mit dem geschätzten Tempo über
  den Track legen, für den frühen (5–40 %) und späten Teil (60–95 %) je ein Rhythmus-Profil bilden (wo
  innerhalb eines Beats die Onset-Energie liegt) und die Verschiebung zwischen beiden messen.
  Auf dem Beat = Profile ähnlich (Korrelation ≥ 0.5) und höchstens ¼ Beat verschoben. Unabhängig davon,
  ob Kick oder Offbeat-Bass lauter ist. 0.1 BPM Fehler verschieben das Grid nach 7 min um fast einen Beat.
- Merke: Bei 7 min und 145 BPM verschiebt ein Fehler von 0.1 BPM das Grid am Ende um ca. 0.7 Beats.

### 6.3 Ablage
- Audio nicht ins Repo, lokal unter `TestData/TempoDatasets/` (durch `TestData/` in `.gitignore` abgedeckt).
- Im Repo nur `reference.json` (`{ id, file, bpm }`), Train/Test-Listen, Download-Anleitung.

---

## 7. Mess-Harness
Gleiches Target wie für Key (`docs/design/KEY-spec.md` §7), zweiter Modus «tempo». Metriken:

| Metrik | Definition |
|---|---|
| Acc1 (MIREX) | Anteil mit \|Schätzung − Referenz\| ≤ 4 % |
| Acc2 (MIREX) | wie Acc1, zusätzlich ×2, ×3, ½, ⅓ als richtig |
| ±0.5 BPM | Anteil mit Abweichung ≤ 0.5 BPM |
| Oktavfehler | Anzahl je Faktor (½, 2, ⅔, 1½, ⅓, 3) |

Jeweils **mit** und **ohne** `BPMRangePreset`-Korrektur (Universal und genrespezifisch).
Ausgabe als Markdown/CSV nach `docs/research/tempo-results/`, inkl. Fehltreffer-Liste und Laufzeit pro Track.
Einmalig `AubioBPMAnalyzer` als Vergleichswert.

---

## 8. Vorgehen
1. Referenzdaten aufbereiten (6.1, 6.3).
2. Harness-Modus «tempo», Vergleichsmessung mit `AubioBPMAnalyzer`.
3. Pipeline 3.1–3.5 mit Unit-Tests (Kapitel 5).
4. Präzisionsschritt 3.6, Prüfung per Beatgrid an eigenen Tracks (6.2).
5. Tuning auf Train, Bericht auf Test, Entscheid zur Umstellung von iOS.

**Aufwand (Schätzung):** Pipeline + Präzision 1–2 Tage Claude-Code-Arbeit, Harness-Erweiterung ½ Tag,
Tuning 1–2 Sitzungen. Eigene Zeit: ca. 1 h Beatgrid-Sichtprüfung.

---

## 9. Abnahme
- ~~GiantSteps-Testteil mit Universal-Korrektur: Acc1 ≥ 90 %, ±0.5 BPM ≥ 85 %.~~ **Revidiert 2026-11-28:**
  Kein publiziertes System erreicht das auf GiantSteps (der Datensatz besteht aus Tracks, bei denen
  Beatport falsch lag). **Festgelegt nach der aubio-Messung, vor dem Bau des neuen Analyzers** (Testset,
  Genre-Preset):

  | Kriterium | Schwelle | aubio |
  |---|---:|---:|
  | Acc2 gegen v2 (Puls richtig, Oktave egal) | **≥ 85 %** | 66.5 % |
  | Acc1 gegen v1 (richtiges Tempo in der DJ-Oktave) | **≥ 70 %** | 51.8 % |
  | ~~Präzision: Anteil der Acc1-Treffer innerhalb ±0.5 BPM (v1)~~ | entfällt, nur ausgewiesen (siehe unten) | ~2 % |
  | in keiner Metrik schlechter als aubio | – | – |
  | Drift-Prüfung (§6.2): Grid am Trackende noch auf dem Kick | **≥ 90 % der Tracks** | – |

  aubio liegt systematisch +1.3 bis +1.8 % zu hoch (auch auf synthetischen Kicks, 128.000 → 129.85),
  deshalb fast nie innerhalb ±0.5 BPM.

  **Entschieden 2026-11-28 (Autor):** Das Präzisions-Kriterium gegen v1 entfällt – mit den
  GiantSteps-Labels ist es nicht erreichbar, viele liegen um ganze BPM neben dem exakten Tempo, das zwei
  unabhängige Verfahren übereinstimmend finden (Schritt-4-Bericht, Punkt 3). Die Präzision wird über die
  **Drift-Prüfung** abgenommen (≥ 90 %); ±0.5 BPM gegen v1 wird nur noch ausgewiesen.

  Orientierung aus der Literatur:

  | Labels | System | Acc1 | Acc2 |
  |---|---|---:|---:|
  | v1 | Traktor (88–175, bestes in Knees 2015) | 77.0 % | 88.7 % |
  | v1 | Rekordbox | 74.5 % | 89.2 % |
  | v1 | Percival & Tzanetakis 2014 | 51.4 % | 88.4 % |
  | v1 | Davies & Plumbley (Grundlage von aubio) | 29.4 % | 48.0 % |
  | v2 | Schreiber / Böck (Schreiber & Müller 2018) | 70.2 / 64.8 % | 95.2 / 94.0 % |

- Nicht schlechter als `AubioBPMAnalyzer` auf demselben Testteil.
- Synthetische Tests (Kapitel 5) alle grün.
- Beatgrid bei mindestens 90 % der eigenen Prüftracks am Trackende noch auf dem Kick (automatische Drift-Prüfung, §6.2).
- Analysezeit ≤ 2 s pro 7-min-Track (Key + BPM zusammen ≤ 3 s, gemeinsames `PCMLoader`-Ergebnis nutzen).
  Gemessen auf dem **Mac** statt auf dem iPhone (entschieden 2026-11-28, wie bei der KEY-Spec).
- Kein Code aus aubio/madmom/Essentia; Quellen im README-Lizenzabschnitt.

**Stand nach Test-Lauf 1 (2026-11-28): alle Kriterien erfüllt.** Testset, Genre-Preset: Acc2 v2 93.4 %
(aubio 66.5), Acc1 v1 73.9 % (aubio 51.8), in jeder Metrik und jedem Genre vor aubio; Drift-Prüfung
98.1 %; Tempo + Key 0.60 s pro 7-min-Track (Mac, Release).

**Entschieden 2026-11-28 (Autor): macOS und iOS nutzen den `OnsetTempoAnalyzer`.** Der
`AnalysisCoordinator` rechnet Tempo und Key in einem gemeinsamen Lese-Durchgang (0.39 s pro
7-min-Track); aubio und libKeyFinder sind aus beiden Apps entfernt und bleiben nur als
Vergleich in `KeyBench` (Module `GPLBaselines*`; App-Binaries ohne deren Symbole geprüft).
Protokoll und Zahlen: `docs/research/tempo-results/2026-11-28-bpm-entscheid.md`.

---

## 10. Quellen
- Tzanetakis, G. & Percival, G. (2013): An effective, simple tempo estimation method based on
  self-similarity and regularity. *ICASSP*.
- Percival, G. & Tzanetakis, G. (2014): Streamlined Tempo Estimation Based on Autocorrelation and
  Cross-correlation With Pulses. *IEEE/ACM Transactions on Audio, Speech, and Language Processing* 22(12).
  (nicht verfügbar, siehe §3)
- Ellis, D. P. W. (2007): Beat Tracking by Dynamic Programming. *Journal of New Music Research* 36(1).
- Davies, M. E. P. & Plumbley, M. D. (2007): Context-dependent beat tracking of musical audio.
  *IEEE Transactions on Audio, Speech, and Language Processing* 15(3).
- Scheirer, E. D. (1998): Tempo and beat analysis of acoustic musical signals. *JASA* 103(1).
- Knees, P. et al. (2015): Two Data Sets for Tempo Estimation and Key Detection in Electronic Dance Music
  Annotated from User Corrections. ISMIR.
- Schreiber, H. & Müller, M. (2018): A Crowdsourced Experiment for Tempo Estimation of Electronic Dance Music. ISMIR.
- GiantSteps Tempo Dataset: https://github.com/GiantSteps/giantsteps-tempo-dataset
- MIREX Audio Tempo Estimation: https://www.music-ir.org/mirex/

Lokale Kopien der verfügbaren Paper: `docs/research/papers/` (gitignored, nur README versioniert;
Übersicht und fehlende Arbeiten dort). Die Paper nicht ins Repo committen, sofern ihre Lizenz das nicht
ausdrücklich erlaubt (anders als bei Sha'aths Arbeit).
