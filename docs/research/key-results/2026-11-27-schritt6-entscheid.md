# Schritt 6: Entscheidungsmessung auf den Test-Sets

Kriterien: `docs/design/KEY-spec.md` §9 (überarbeitet 2026-11-27). Getunt wurde ausschliesslich auf `train`
(Schritt 5). Jeder Lauf auf `test` / `test-original` wird hier protokolliert; eine Änderung nach einem Lauf
darf nur mit Ergebnissen auf `train` begründet werden.

## Protokoll der Test-Läufe

| Lauf | Datum | Konfiguration | `test` | `test-original` | Berichte |
|---:|---|---|---:|---:|---|
| 1 | 2026-11-27 | Default nach Schritt 5: BRAW, Kosinus, Oktav-Gewichte 0.3/1.2/1.2/1/1/0.8, p = 0.8 (`ed7a4e4d61fe`) | **81.3** | **66.7** | `2026-11-27-chroma-test-braw-ed7a4e4d61fe-schritt6.md`, `2026-11-27-chroma-test-original-braw-ed7a4e4d61fe-schritt6.md` |

## Stand der Kriterien (nach Lauf 1)

**iOS-Umstellung**

| Kriterium | Schwelle | Wert | Status |
|---|---|---:|---|
| MIREX `test` | ≥ 80.9 (KeyFinder 85.9 − 5) | 81.3 | erfüllt – knapp (+0.4, Standardfehler ≈ 2) |
| MIREX `test-original` | ≥ 64.0 (KeyFinder 69.0 − 5) | 66.7 | erfüllt (+2.7) |
| Laufzeit (in der Mac-App statt auf dem iPhone, Entscheid 2026-11-27) | ≤ 2 s pro 7-min-Track | 0.27 s (Mac, Release) | erfüllt im Test; Klick-Test in der App offen |
| Kein Fremdcode, Quellen im README | – | – | erfüllt (README, Abschnitt «Sources for the in-house key detection») |
| Genre-Prüfung statt eigener Bibliothek (Plausibilität) | nicht mehr als ~10 unter KeyFinder | Psy-Trance +0.8, DnB −0.5 / −4.2 | erfüllt |

**macOS-Umstellung** (höchstens 2 Punkte unter KeyFinder): `test` 81.3 < 83.9, `test-original` 66.7 < 67.0 →
nicht erfüllt. **Auf Entscheid des Autors trotzdem umgestellt** (eine Key-Erkennung auf beiden Plattformen).

**Entscheid 2026-11-27: macOS und iOS nutzen den `ChromaKeyAnalyzer`.**

## Genre-Prüfung (ersetzt die eigene Bibliothek, KEY-spec §6.2)

Beatport-Genres der GiantSteps-Daten, nur Gruppen ab 20 Tracks. Auf `train` hat der ChromaKeyAnalyzer einen
Heimvorteil (BRAW und Oktav-Gewichte stammen von dort); `test-original` ist frei davon.

| Genre | Set | n | ChromaKey | KeyFinder | Abstand | inkompatibel Chroma / KeyFinder |
|---|---|---:|---:|---:|---:|---:|
| **Psy-Trance** | `train` | 83 | 79.2 | 78.4 | +0.8 | 18.1 % / 20.5 % |
| **Drum & Bass** | `train` | 58 | 67.1 | 67.6 | −0.5 | 27.6 % / 25.9 % |
| **Drum & Bass** | `test-original` | 38 | 53.2 | 57.4 | −4.2 | 42.1 % / 34.2 % |
| Trance | `test-original` | 58 | 59.0 | 60.3 | −1.3 | 17.2 % / 22.4 % |
| Techno | `test-original` | 34 | 61.5 | 63.5 | −2.0 | 32.4 % / 29.4 % |
| Dubstep | `test-original` | 22 | 57.3 | 61.4 | −4.1 | 22.7 % / 27.3 % |
| Hard Dance | `train` | 70 | 57.9 | 71.7 | **−13.8** | 38.6 % / 21.4 % |

- Psy-Trance und Drum & Bass halten die Plausibilitätsgrenze ein.
- Drum & Bass auf `test-original` hat mehr Camelot-inkompatible Fehler (+7.9 Prozentpunkte); bei 38 Tracks
  (Standardfehler ≈ 6 Punkte) noch nicht belastbar, aber zu beobachten.
- **Schwäche:** Hard Dance liegt trotz Heimvorteil 13.8 Punkte hinter libKeyFinder. Nicht das Kerngenre der
  App, aber der deutlichste Ansatzpunkt für eine spätere Verbesserung (nur auf `train` begründet).
- Vollständige Tabellen: `2026-11-27-*-genre.md` in diesem Ordner.

## Fehlerbild gegenüber libKeyFinder (nur Gesamtzahlen)

| Beziehung | `test` Chroma | `test` KeyFinder | `test-original` Chroma | `test-original` KeyFinder |
|---|---:|---:|---:|---:|
| Exakt | 73.5 % | 80.5 % | 57.3 % | 60.4 % |
| Quinte | 8.9 % | 4.7 % | 8.4 % | 7.8 % |
| Quarte | 3.5 % | 2.7 % | 4.8 % | 3.3 % |
| Paralleltonart (relativ) | 3.9 % | 3.9 % | 6.6 % | 6.5 % |
| Gleichnamig | 1.9 % | 2.3 % | 4.0 % | 5.6 % |
| Falsch | 8.2 % | 5.8 % | 18.9 % | 16.4 % |
| **Camelot-inkompatibel** | **10.1 %** | **8.2 %** | **22.8 %** | **22.0 %** |
| **MIREX** | **81.3** | **85.9** | **66.7** | **69.0** |

## Einordnung

- **Auf `train` lag der ChromaKeyAnalyzer vor libKeyFinder (67.0 in der Kreuzvalidierung zu 64.9), auf den
  Test-Sets liegt er dahinter (−4.6 bzw. −2.3).** Ein Teil des Train-Vorsprungs war erwartbar optimistisch,
  weil Faraldo das BRAW-Profil aus diesem Datensatz abgeleitet hat (Schritt 5, Vorbehalte).
- Der Rückstand auf `test` steckt vor allem in **Quintfehlern** (8.9 % zu 4.7 %) und ganz falschen Treffern.
  Beim Mixen stören davon nur die falschen; der Anteil Camelot-inkompatibler Fehler liegt 1.9 Prozentpunkte
  (`test`) bzw. 0.8 Prozentpunkte (`test-original`) über libKeyFinder.
- **`test` ist knapp bestanden.** 0.4 Punkte über der Schwelle liegen deutlich innerhalb der
  Zufallsschwankung eines Scores auf 257 Tracks. Formal ist das Kriterium erfüllt; mehr Abstand wäre nur
  über weitere Verbesserungen zu haben, die auf `train` begründet und dann als Lauf 2 gemessen werden.
- Laufzeit auf dem Mac (2-min-Ausschnitte, 10 parallel): Median 0.23 s pro Track.

## Laufzeit

`ChromaKeyPerformanceTests` erzeugt einen 7-min-Track (AAC, 44.1 kHz, Stereo) und misst die Analyse inklusive
Dekodieren: Mac im Release-Build 0.27 s. Unoptimiert (Debug) dauert dieselbe Analyse 4.5 s – für die
Beurteilung zählt der Release-Build, so wie ausgeliefert wird.
