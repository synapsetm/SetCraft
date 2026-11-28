# Key-Erkennung im Eigenbau (permissiv lizenziert)

Ziel: Eine eigene Key-Erkennung in Swift, die **libKeyFinder (GPL v3)** ersetzen kann, mindestens im
iOS-Target. Damit wird die iOS-Weitergabe (TestFlight) lizenzrechtlich möglich, sobald auch die
BPM-Erkennung (aubio, GPL) ersetzt ist. Der macOS-Weg darf libKeyFinder vorerst behalten.

> **Stand 2026-11-28:** erreicht und auf beide Apps ausgedehnt — Key und BPM kommen aus eigenem Code,
> libKeyFinder und aubio sind in keinem App-Binary mehr (nur noch Vergleich in `KeyBench`, BPM-spec §9).

Grundlage ist die publizierte Masterarbeit des libKeyFinder-Autors:

> Ibrahim Sha'ath: *Estimation of key in digital music recordings*. MSc Computer Science Project Report,
> Birkbeck College, University of London, 2011. Betreuer: Steve Maybank.
> Lokal: `docs/research/KeyFinder-Shaath-2011.pdf` · Online: https://www.ibrahimshaath.co.uk/keyfinder/KeyFinder.pdf
> Lizenz laut Dokument: darf frei kopiert und verteilt werden, sofern die Quelle genannt wird.

---

## 1. Rechtliche Leitplanken (verbindlich)

- **Erlaubt:** den Algorithmus nach der **publizierten Beschreibung** (Paper, Formeln, Parameter, Profile aus
  Publikationen) in eigenem Code umsetzen und die Quelle nennen. Die GPL schützt Sha'aths *Code*,
  nicht die publizierte *Methode*.
- **Verboten:**
  - Code aus `libKeyFinder` (GPL) oder `Essentia` (AGPL) lesen, übersetzen oder abschreiben.
    Das gilt auch für Zahlenwerte (z. B. Tonprofile), die **nur** im Code stehen.
  - Den eigenen Detektor darauf optimieren, die **Ausgaben von libKeyFinder** nachzubilden
    (Parameter so lange drehen, bis die Ergebnisse übereinstimmen). Das wäre abgeleitete Arbeit und
    würde zudem libKeyFinders Fehler mitlernen.
  - Ausgaben kommerzieller Produkte (Serato, Mixed In Key, Rekordbox) systematisch als Trainingsziel verwenden.
- **Erlaubt als Messlatte:** libKeyFinder einmal über denselben Testdatensatz laufen lassen und **nur den
  Gesamtscore** als Vergleichswert festhalten («wo stehen wir gegenüber dem Open-Source-Standard»).
- **Optimierungsziel** sind ausschliesslich von Menschen annotierte Referenzdaten (Kapitel 6).

---

## 2. Bestehende Architektur (Stand 2026-11)

- Protokoll in `SetCraftCore/Sources/SetCraftCore/Analysis/Analyzer.swift`:
  ```swift
  public protocol KeyAnalyzer: Sendable {
      /// Liefert eine Camelot-Tonart oder `nil`, wenn das Stück als Silence
      /// klassifiziert oder die Analyse fehlgeschlagen ist.
      func analyzeKey(url: URL) async throws -> CamelotKey?
  }
  ```
- Heutige Implementierung: `KeyFinderAnalyzer` (actor) → `PCMLoader.load(url:)` →
  `SetCraftAnalyzerBridge.analyzeKey(fromFloat32Samples:sampleRate:)` (Objective-C++ zu libKeyFinder).
- Aufrufer: `AnalysisCoordinator.swift`.

**Neu:** `ChromaKeyAnalyzer` (Name frei) im selben Ordner, implementiert `KeyAnalyzer`, nutzt
`PCMLoader` und **nur** Accelerate/vDSP. Kein C++, keine Fremd-Library.
Auswahl per Target bzw. Einstellung – **entschieden 2026-11-27: beide Plattformen nutzen den
`ChromaKeyAnalyzer`** (über `AnalysisCoordinator`, siehe §9). `KeyFinderAnalyzer` bleibt nur als
Vergleichswert im Harness `KeyBench`.

Bestehende Regeln gelten weiter: Key in Camelot, Schreiben in `TKEY`/`INITIALKEY` usw. wie bisher;
Wiedergabewerte (verschobener Key) werden nie persistiert (SPEC §5b).

---

## 3. Algorithmus nach Sha'ath (Kapitel 2 der Arbeit)

Pipeline (Abb. 3.1): **Dekodieren → Mono → Tiefpass + Downsampling → FFT-Frames → Direct Spectral Kernel
→ 72-Bin-Chromagramm → 12-Bin-Chromagramm → über die Zeit summieren → Vergleich mit 24 Tonprofilen → Key.**

### 3.1 Vorverarbeitung (§2.2)
- Stereo → Mono: Mittelwert beider Kanäle.
- Tiefpass, dann Downsampling um Faktor **10** (44.1 kHz → 4.41 kHz). Sha'ath nutzt einen
  161-Tap-Root-Raised-Cosine-Filter mit Roll-off ab ca. 1760 Hz bis 2205 Hz.
  Eigene Umsetzung: beliebiger sauberer Tiefpass unterhalb von 2205 Hz (z. B. vDSP-FIR) — Hauptsache kein Aliasing.
  Andere Sample-Raten (48 kHz) → zuerst auf 44.1 kHz resamplen oder Faktor/Filter anpassen.

### 3.2 Frames (§2.3.4)
- Framegrösse **N = 2^14** Samples (nach Downsampling ≈ 3.7 s), **Hop = 2^12** (¼, ≈ 0.93 s).
- Fensterfunktion **Blackman** pro Frame, dann FFT (vDSP).

### 3.3 Direct Spectral Kernel (§2.3.3, Sha'aths Beitrag)
Statt Constant-Q-Transform wird für jede Notenfrequenz `f_k` direkt ein Fenster über die FFT-Bins gelegt
(s = Sample-Rate nach Downsampling, N = FFT-Grösse):

```
Q   = p · (2^(1/12) − 1)                      (2.6)   mit p = 0.8
l_k = (1 − Q/2) · f_k · N / s                 (2.4)   linke Grenze in FFT-Bins
r_k = (1 + Q/2) · f_k · N / s                 (2.5)   rechte Grenze
w_{x,k} = 1 − cos(2π · (x − l_k) / (r_k − l_k))                       (2.8)
c_{b,k} = (w_{b,k} · f_k) / Σ_{i=⌈l_k⌉}^{⌊r_k⌋} w_{i,k}       für l_k ≤ b ≤ r_k   (2.7)
(korrigiert 2026-11-27 nach dem Paper, S. 21: kein Faktor 1/b)
```
- Koeffizienten einmal vorberechnen (Matrix 72 × N/2), pro Frame: `chroma72 = C · |FFT|`.
- Mit **p = 0.8** überlappen benachbarte Fenster nicht mehr; laut Arbeit deutlich genauer als p = 3.8
  (≈ klassische CQT), Abb. 4.4/4.5.

### 3.4 Chromagramm (§2.3.5)
- Notenfrequenzen: **6 Oktaven C1–B6** (≈ 32.7–1975 Hz), 12-TET ab A440, **1 Bin pro Halbton** → 72 Bins.
- 72 → 12 Bins: gleiche Tonklasse über alle Oktaven summieren.
- Über alle Frames summieren → **ein 12er-Vektor** für den ganzen Track (keine Segmentierung, siehe 3.6).

### 3.5 Klassifikation (§2.5)
- 24 Profile (12 Dur, 12 Moll) durch Rotation der beiden Grundprofile auf jede Tonika.
- Ähnlichkeit **Kosinus** (2.10): `s = x·y / (‖x‖‖y‖)` — in der Arbeit für Dance Music durchgehend besser
  als Korrelation (2.9).
- Höchster Wert = Key. Silence (Energie unter Schwelle) → `nil`.

### 3.6 Was laut Arbeit NICHTS bringt (nicht bauen)
- **Tuning-Korrektur** (Harte-Algorithmus, bin-adaptive): verschlechtert bzw. ändert die Dance-Ergebnisse nicht
  (Abb. 4.6/4.7) → 1 Bin pro Halbton, keine Tuning-Schätzung.
- **Segmentierung** nach Tonartwechseln (HCDF) oder in gleich lange Stücke: kein Gewinn (Abb. 4.8).
  Grund: EDM moduliert kaum.
- Frequenzbereich > 6 Oktaven: verschlechtert.
- FFT > 2^14: kein relevanter Gewinn; < 2^11 zu ungenau im Bass.

### 3.7 Default-Parameter (Tabelle C.8)
| Parameter | Wert |
|---|---|
| Frequenzbereich | C1–B6 (6 Oktaven) |
| Bins pro Halbton | 1 |
| Downsampling | Faktor 10 |
| Framegrösse / Hop | 2^14 / 2^12 |
| Spektralanalyse | Direct Spectral Kernel, Q-Stretch p = 0.8 |
| Fenster | Blackman |
| Segmentierung | keine |
| Tonprofile | Sha'ath (nur als Grafik publiziert, siehe 4) |
| Ähnlichkeitsmass | Kosinus |

Alle Parameter als Konfigurations-Struct anlegen (nicht hart kodieren), damit der Harness sie variieren kann.

### 3.8 Ergebnisse der Arbeit (Referenz)
Primärdatensatz: 100 Dance-Tracks (Drum & Bass, Breaks, House, Dubstep, Hip-Hop …), manuell klassifiziert.

| | Rapid Evolution 2 | Rapid Evolution 3β | Mixed In Key 4.1 | KeyFinder |
|---|---|---|---|---|
| Exakt | 39 | 36 | 51 | **59** |
| Quinte (Dominante) | 6 | 4 | 7 | 2 |
| Quarte (Subdominante) | 7 | 6 | 8 | 11 |
| Paralleltonart (relativ) | 6 | 6 | 6 | 5 |
| gleichnamige Tonart (parallel) | 18 | 17 | 9 | 8 |
| Falsch | 24 | 31 | 19 | 15 |
| **MIREX-Score** | 50.9 | 46.2 | 62.1 | **68.6** |

Auf dem Beatles-Set war KeyFinder am schwächsten → Profile sind genre-abhängig. Die meisten Dance-Tracks sind Moll.

---

## 4. Tonprofile

Der grösste Hebel überhaupt (Abb. 4.9). Werte jeweils für Tonika C, Index 0 = C … 11 = H.

**Krumhansl (1990)** — publiziert, frei verwendbar:
```
Dur:  6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88
Moll: 6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17
```
**Temperley (1999)** — publiziert, frei verwendbar:
```
Dur:  5.0, 2.0, 3.5, 2.0, 4.5, 4.0, 2.0, 4.5, 2.0, 3.5, 1.5, 4.0
Moll: 5.0, 2.0, 3.5, 4.5, 2.0, 4.0, 2.0, 4.5, 3.5, 2.0, 1.5, 4.0
```
**Sha'ath (2011)** — nur als Grafik (Abb. 2.8): leichte Anpassung von Krumhansl, v. a. Tonika (P1) und
letzte diatonische Stufe (M7 bzw. m7). Die exakten Zahlen stehen nur im GPL-Code → **nicht übernehmen**.
Höchstens als Startrichtung: Krumhansl, Tonika und siebte Stufe anheben, dann auf eigenen Daten optimieren.

**Faraldo (EDM-spezifisch)** — Ángel Faraldo hat in seiner Dissertation (2017, UPF Barcelona) und in
«Key Estimation in Electronic Dance Music» (ECIR 2016) eigene Profile für EDM publiziert. Werte **aus der
Publikation** übernehmen (nicht aus Essentia-Code, AGPL). Gute Startprofile, weil auf GiantSteps entwickelt.

Vorgehen: alle drei Startprofile (Krumhansl, Temperley, Faraldo) auf dem Trainingsteil messen, das beste
als Ausgangspunkt nehmen, dann die 24 Werte (2 × 12) per einfacher Optimierung (Koordinatensuche,
kleine Schritte) auf den **Trainingsteil** anpassen. Ergebnis nur auf dem **Testteil** berichten.

---

## 5. Camelot-Zuordnung

Tonklasse (0 = C … 11 = H) → Camelot. Moll = A, Dur = B.

| Moll | Camelot | Dur | Camelot |
|---|---|---|---|
| Am (9) | 8A | C (0) | 8B |
| Em (4) | 9A | G (7) | 9B |
| Hm (11) | 10A | D (2) | 10B |
| F♯m (6) | 11A | A (9) | 11B |
| C♯m (1) | 12A | E (4) | 12B |
| G♯m/A♭m (8) | 1A | H (11) | 1B |
| D♯m/E♭m (3) | 2A | F♯/G♭ (6) | 2B |
| A♯m/B♭m (10) | 3A | D♭ (1) | 3B |
| Fm (5) | 4A | A♭ (8) | 4B |
| Cm (0) | 5A | E♭ (3) | 5B |
| Gm (7) | 6A | B♭ (10) | 6B |
| Dm (2) | 7A | F (5) | 7B |

Bestehendes `CamelotKey` in SetCraftCore verwenden, nicht neu erfinden.

---

## 6. Referenzdaten

### 6.1 GiantSteps (Standard-Benchmark für EDM)
- **GiantSteps Key Dataset** — 604 MP3-Ausschnitte EDM, Knees et al., ISMIR 2015.
  Repo: https://github.com/GiantSteps/giantsteps-key-dataset (Annotationen + Skripte zum Laden der MP3s).
  Übersicht: https://www.cp.jku.at/datasets/giantsteps/
- **GiantSteps+ EDM Key Dataset** — 600 Ausschnitte à 2 min (Beatport-Previews), 500 davon detailliert
  analysiert inkl. Tonart- und Moduswechsel; Annotation Daniel G. Camhi mit **Konfidenz**, überarbeitet von
  Ángel Faraldo. Lizenz CC BY-SA 4.0. https://zenodo.org/record/1095691
  Zitieren: DOI des Records und Faraldos Dissertation (2017).

**Aufbereitung**
- Nur Tracks mit hoher Konfidenz, **einer** Tonart und Dur/Moll verwenden. Ausschliessen: Tonart-/Moduswechsel,
  modale Skalen, «other»/atonal.
- **GiantSteps MTG Key Dataset** — 1486 Beatport-Previews, annotiert von Ángel Faraldo mit Konfidenz 0–2,
  **disjunkt** zu GiantSteps Key. https://github.com/GiantSteps/giantsteps-mtg-key-dataset
- Achtung: GiantSteps+ ist **kein** eigener Datensatz, sondern eine Neu-Annotation derselben Tracks wie
  GiantSteps Key (599 von 600 IDs identisch).
- **Aufteilung (entschieden 2026-11-27):** Train = **GiantSteps MTG Key** (gefiltert). Test = die
  **GiantSteps-Key-Tracks** mit den revidierten **GiantSteps+**-Labels (gefiltert nach Konfidenz).
  Zusätzlich ein Score auf den Original-Labels von GiantSteps Key, nur zum Vergleich mit publizierten
  Zahlen. Zwei disjunkte Track-Mengen statt 70/30-Split: kein Leck zwischen Tuning und Bericht.
  Versionierte Liste in `docs/research/key-datasets/reference.json`. Tuning nur auf Train.

### 6.2 Genre-Prüfung (zweite Messreihe)
- Ursprünglich geplant: 30–50 eigene Psytrance/DnB-Tracks mit eindeutiger Tonart. **Ersetzt (2026-11-27):**
  Es gibt keine eigene Bibliothek mit gesicherter Tonart. Stattdessen Genre-Teilmengen der öffentlichen
  GiantSteps-Daten (Beatport-Genres in `reference.json`, `KeyBench --by-genre`): Psy-Trance (`train`, 83
  Tracks; `test-original` hat nur 5) und Drum & Bass (`train` 58, `test-original` 38).
- Geprüft und verworfen: **Freesound Loop Dataset** (Ramires et al., ISMIR 2020). Die menschlichen
  Key-Labels wurden mit Faraldos EDM-Key-Algorithmus vorbelegt, die Annotatoren stimmen nur zu ~68 %
  überein, und es sind kurze Loops statt Tracks – keine unabhängige Wahrheit.

### 6.3 Ablage und Lizenz
- Audio **nicht ins Git-Repo**. Lokaler Ordner z. B. `TestData/KeyDatasets/` (in `.gitignore`).
- Im Repo nur: Annotationen bzw. daraus erzeugte `reference.json`, Train/Test-ID-Listen, Download-Anleitung.
- Beatport-Previews nur lokal zum Testen verwenden, nicht weitergeben.

---

## 7. Mess-Harness

Eigenes Kommandozeilen-Target oder Test-Target in Swift (kein Python nötig):
1. Liest `reference.json` (`{ id, file, key, confidence }`) und die Parameter-Konfiguration.
2. Analysiert alle Dateien mit `ChromaKeyAnalyzer` (parallel, Ergebnis-Cache pro Datei + Parameter-Hash).
3. Bewertet nach **MIREX** (Tabelle 4.1):

   | Beziehung | Punkte | Camelot-Regel |
   |---|---|---|
   | exakt | 1.0 | gleicher Code |
   | Quinte (Dominante) | 0.5 | gleicher Buchstabe, Zahl +1 |
   | Quarte (Subdominante) | 0.5 | gleicher Buchstabe, Zahl −1 |
   | Paralleltonart (relativ, z. B. Am↔C) | 0.3 | gleiche Zahl, anderer Buchstabe |
   | gleichnamig (z. B. Am↔A) | 0.2 | Moll nA ↔ Dur (n+3)B |
   | sonst | 0 | |

   Score = Summe / Anzahl × 100.
4. Ausgabe: MIREX-Score, Anzahl je Kategorie (wie Tabelle 4.2), Anteil Camelot-inkompatibler Fehler
   (gleichnamig + falsch, siehe §9), Liste der Fehltreffer mit erwartetem/erkanntem Key, Laufzeit pro Track.
   Ergebnis als Markdown/CSV nach `docs/research/key-results/`.
5. Einmalig dieselbe Messung mit `KeyFinderAnalyzer` als **Vergleichswert** (nur Score festhalten, siehe 1).

---

## 8. Vorgehen

1. **Referenzdaten aufbereiten** (6.1, 6.3): Download-Anleitung, Filter, Train/Test-Listen.
2. **Harness** bauen (7) und mit `KeyFinderAnalyzer` einmal laufen lassen → Vergleichswert.
3. **Pipeline** `ChromaKeyAnalyzer` mit Unit-Tests:
   - synthetische Sinustöne → korrekte Chroma-Bins,
   - synthetische C-Dur- und A-Moll-Akkordfolgen → 8B bzw. 8A,
   - Stille → `nil`.
4. **Erste Messung** mit Defaults (3.7) und Krumhansl/Temperley/Faraldo-Profilen.
5. **Tuning auf Train:** Profile, p (0.6–1.2), Frequenzbereich (5–6 Oktaven), Gewichtung Bass.
   Erledigt 2026-11-27: BRAW + Kosinus + Oktav-Gewichte, siehe
   `docs/research/key-results/2026-11-27-chroma-schritt5-train.md`.
6. **Bericht auf Test** + eigene Bibliothek; Entscheid nach §9 (iOS, optional macOS).
7. **Stufe 1 – Verfeinerungen** (2026-11-28): modale Zusatz-Templates, Obertonkorrektur, Log-Kompression
   pro Frame, Stimmungssuche. Ergebnis: kein belastbarer Gewinn, Default unverändert; das neue
   Sicherheitsmass (`KeyClassifier.estimate`) ist dagegen gut kalibriert. Siehe
   `docs/research/key-results/2026-11-28-chroma-stufe1-train.md`.

**Aufwand (Schätzung):** Pipeline und Tests ca. 1–3 Tage Claude-Code-Arbeit, Harness ½ Tag,
Tuning 1–3 Sitzungen. Eigene Zeit: ca. 1 h Stichproben + Review der Ergebnisse.

---

## 9. Abnahme (überarbeitet 2026-11-27)

Vergleichswerte `KeyFinderAnalyzer` (nur Gesamtscore, `docs/research/key-results/2026-11-27-keyfinder-*.md`):
`test` **85.9**, `test-original` **69.0**. `train` (64.9) ist nur informativ, weil dort getunt wird.

**iOS-Umstellung** – alle Punkte müssen erfüllt sein:
- MIREX auf `test` höchstens 5 Punkte unter KeyFinder → **≥ 80.9**.
- MIREX auf `test-original` höchstens 5 Punkte unter KeyFinder → **≥ 64.0**. Deckt die modalen und mehrdeutigen
  Tracks ab, die `test` ausfiltert (Psytrance ist oft phrygisch).
- Analysezeit pro Track auf iPhone ≤ 2 s für einen 7-min-Track.
- Kein Code, keine Zahlenwerte aus libKeyFinder oder Essentia; Quellen im README-Lizenzabschnitt genannt
  (Sha'ath 2011, Krumhansl 1990, Temperley 1999, Faraldo 2016/2017, GiantSteps).
- Eigene Bibliothek (§6.2) nur als Plausibilitätsprüfung: nicht mehr als ~10 Punkte unter KeyFinder. Bei
  30–50 Tracks schwankt der Score um ±5–6 Punkte, ein hartes Kriterium wäre Zufall. Die Prüfung fängt aber
  genretypische Ausreisser ab.

**macOS-Umstellung** – optional, dort gibt es keinen Lizenzdruck: nur wenn `ChromaKeyAnalyzer` auf `test` und
`test-original` höchstens 2 Punkte unter KeyFinder liegt (≥ 83.9 bzw. ≥ 67.0), also innerhalb der
Zufallsschwankung. Sonst bleibt macOS bei `KeyFinderAnalyzer`.

**Zusätzlich ausgewiesen, kein Kriterium:** Anteil der Camelot-inkompatiblen Fehler (gleichnamig + falsch).
Das sind die Fehler, die beim Mixen stören; Quinte, Quarte und Paralleltonart sind auf dem Camelot-Rad
Nachbarn. KeyFinder auf `test`: 8.2 %.

**Begründung**
- Das frühere absolute Kriterium (≥ 60) war auf Sha'aths 100 Tracks kalibriert (Mixed In Key 62.1,
  KeyFinder 68.6). Auf `test` liegt KeyFinder bei 85.9, ≥ 60 hätte also 26 Punkte Rückstand zugelassen.
  Absolute Werte hängen vom Datensatz ab, der Abstand zu KeyFinder auf denselben Tracks nicht.
- 5 Punkte: Ein MIREX-Score auf 257 Tracks hat einen Standardfehler von etwa 2 Punkten; Unterschiede
  unter 3–4 Punkten sind nicht belastbar. 5 Punkte entsprechen auf `test` etwa 13 zusätzlichen Tracks,
  die ganz danebenliegen.
- Erreichbar: Faraldos profilbasiertes BGATE2 liegt auf GiantSteps+ gleichauf mit KeyFinder (76.8 zu 76.8,
  Dissertation Tab. 6.5) und auf dem Beatport-Set (= unser `train`) 1.2 Punkte darunter (Tab. 6.4).
- Kontrolle des Harness: Faraldo misst KeyFinder auf GiantSteps Key mit 69.2 (Tab. 4.12), KeyBench mit 69.0.

**Umgang mit den Test-Sets:** `test` und `test-original` erst für den Entscheid messen und jeden Lauf in
`docs/research/key-results/` protokollieren. Fällt ein Kandidat durch, darf jede weitere Änderung nur mit
Ergebnissen auf `train` begründet werden – sonst wird über Umwege doch auf dem Test-Set getunt.

**Entscheide nach Lauf 1 (2026-11-27, vom Autor):**
- Die Laufzeit wird in der **Mac-App** geprüft statt auf dem iPhone (Mac, Release: 0.27 s pro 7-min-Track).
- **macOS wird mit umgestellt**, obwohl das macOS-Kriterium verfehlt ist (`test` 81.3 < 83.9,
  `test-original` 66.7 < 67.0). Grund: eine Key-Erkennung auf beiden Plattformen, gleiche Keys.
- Die eigene Bibliothek ist ersetzt durch die Genre-Prüfung auf öffentlichen Daten (§6.2).
- Protokoll und Zahlen: `docs/research/key-results/2026-11-27-schritt6-entscheid.md`.

---

## 10. Quellen
- Sha'ath, I. (2011): *Estimation of key in digital music recordings*. MSc, Birkbeck. https://www.ibrahimshaath.co.uk/keyfinder/KeyFinder.pdf
- Krumhansl, C. L. (1990): *Cognitive Foundations of Musical Pitch*. Oxford University Press.
- Temperley, D. (1999): What's Key for Key? The Krumhansl-Schmuckler Key-Finding Algorithm Reconsidered. *Music Perception* 17(1).
- Knees, P. et al. (2015): Two Data Sets for Tempo Estimation and Key Detection in Electronic Dance Music Annotated from User Corrections. ISMIR.
- Faraldo, Á. et al. (2016): Key Estimation in Electronic Dance Music. ECIR.
- Faraldo, Á. (2017): *Tonality Estimation in Electronic Dance Music*. PhD, Universitat Pompeu Fabra.
- GiantSteps Key Dataset: https://github.com/GiantSteps/giantsteps-key-dataset
- GiantSteps+ EDM Key Dataset: https://zenodo.org/record/1095691
- MIREX Audio Key Detection: https://www.music-ir.org/mirex/
