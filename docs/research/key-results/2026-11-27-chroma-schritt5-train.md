# Schritt 5: Tuning auf `train` – Zusammenfassung

- Datum: 2026-11-27
- Set: `train` (GiantSteps MTG Key, Konfidenz 2, eine Dur-/Moll-Tonart), 1159 Tracks
- Getunt wurde ausschliesslich auf `train`. `test` und `test-original` sind für den Entscheid in Schritt 6
  reserviert (KEY-spec.md §9) und wurden für den ChromaKeyAnalyzer noch nicht gemessen.
- Details der Modellauswahl: `2026-11-27-chroma-tuning-964990b75a06.md` (+ `.json`)

## Ergebnis

**Neuer Default von `ChromaKeyConfig`:** Spektralanalyse unverändert nach Sha'ath (Tabelle C.8, p = 0.8,
C1–B6), Klassifikation mit Faraldos **BRAW**-Profil (unverändert), **Kosinus**, **Oktav-Gewichte**
C1 ×0.3 · C2 ×1.2 · C3 ×1.2 · C4 ×1 · C5 ×1 · C6 ×0.8.

| Stand | MIREX | Exakt | Gleichnamig | Falsch | Camelot-inkompatibel |
|---|---:|---:|---:|---:|---:|
| Sha'ath-Defaults (Krumhansl, Kosinus) | 52.8 | 40.3 % | 18.3 % | 21.9 % | 40.2 % |
| Faraldo BRAW, Kosinus | 64.0 | 53.8 % | 12.6 % | 16.8 % | 29.4 % |
| + tiefste Oktave ×0.5 (bester Rasterpunkt) | 66.2 | 56.6 % | 12.2 % | 15.4 % | 27.5 % |
| **+ getunte Oktav-Gewichte (In-Sample)** | **67.7** | **58.6 %** | 12.4 % | 14.5 % | **26.9 %** |
| dieselbe Konfiguration, Kreuzvalidierung | 67.0 | | | | |
| libKeyFinder (Vergleichswert) | 64.9 | 54.7 % | 15.0 % | 13.5 % | 28.6 % |

Der ehrliche Schätzwert für die eigene Anpassung ist die Kreuzvalidierung: **+0.7 Punkte** gegenüber dem
Rasterpunkt (Fold-Gewinne +0.2 / +1.1 / +1.0 / +1.8 / −0.3).

## Was getestet wurde

**p (Q-Stretch), jeweils bester Rasterpunkt:**

| p | 0.6 | 0.7 | 0.8 | 0.9 | 1.0 | 1.2 |
|---|---:|---:|---:|---:|---:|---:|
| MIREX | 66.5 | 66.6 | 66.2 | 65.8 | 65.8 | 65.3 |

Flach zwischen 0.6 und 0.8 (0.3 Punkte, weit unter der Zufallsschwankung), ab 0.9 leicht fallend.
Sha'aths 0.8 bleibt.

**Raster** (6 Profile × Kosinus/Korrelation × 6 Oktav-Gewichtungen): BRAW mit Kosinus führt bei jedem p.
Die tiefste Oktave (C1–B1, 33–62 Hz: Kick und Sub-Bass) abzuschwächen oder wegzulassen bringt durchgehend
rund +2 Punkte, die höchste wegzulassen schadet leicht (−0.6 bei p = 0.8). Das deckt den Punkt
«Frequenzbereich 5–6 Oktaven» der Spec ab: Weglassen (5 Oktaven ab C2) und Abschwächen liegen gleichauf,
je nach p liegt mal das eine, mal das andere vorne. Die getunten Gewichte landen dazwischen (×0.3).

**Koordinatensuche mit Modellauswahl:** drei Suchräume (nur Oktav-Gewichte: 5 Parameter, nur Profilwerte:
22, beides: 27), je mit groben und feinen Schritten, per fünffacher Kreuzvalidierung verglichen.

- Die freie Suche über alle 27 Parameter passt deutlich über: In-Sample +4.8, in der Kreuzvalidierung
  nur +1.0, ein Fold wird schlechter.
- Die Profilwerte allein bringen in der Kreuzvalidierung −0.4 bis +0.5, also nichts Belastbares.
- Gewählt nach der 1-SE-Regel: die einfachste Variante innerhalb eines Standardfehlers (0.6) der besten –
  **nur die Oktav-Gewichte**. BRAW bleibt damit unverändert, eigene Zahlen gibt es nur fünf.

## Einordnung und Vorbehalte

- **BRAW stammt aus diesem Datensatz.** Faraldo hat es aus 600 Tracks des Beatport-Sets abgeleitet,
  das hier `train` ist (Dissertation §6.4.2). Alle BRAW-Werte auf `train` sind deshalb etwas optimistisch,
  auch der Abstand zu libKeyFinder. Belastbar ist erst `test` (andere Tracks, andere Annotation).
- **Rauschen:** Ein MIREX-Score auf 1159 Tracks schwankt um etwa ±1.3 Punkte. Vergleiche zwischen
  Konfigurationen auf denselben Tracks sind genauer (Standardfehler der Fold-Gewinne 0.4–0.6).
- **Fehlerbild gegenüber libKeyFinder** (nur Gesamtzahlen): mehr exakte Treffer (58.6 % zu 54.7 %), weniger
  Dur/Moll-Verwechslungen (12.4 % zu 15.0 %), etwas mehr ganz falsche (14.5 % zu 13.5 %). Unter dem Strich
  weniger Camelot-inkompatible Fehler (26.9 % zu 28.6 %).

## Nächster Schritt (6)

Einmalige Messung der Default-Konfiguration auf `test` und `test-original` gegen die Schwellen aus §9
(≥ 80.9 bzw. ≥ 64.0), Laufzeit auf dem iPhone, Plausibilitätsprüfung mit der eigenen Bibliothek.
