# BPM Schritt 5: Tuning auf `train` – Zusammenfassung

- Datum: 2026-11-28
- Set: `train` (GiantSteps Tempo, Folds 1–7, 465 Tracks); `test` nicht angefasst.
- Vorgehen: jeden Paper-Parameter einzeln gegen die Defaults variieren. Übernommen wird nur, was klar
  über dem Rauschen liegt (Standardfehler einer Trefferquote auf 465 Tracks ≈ 2 Punkte) und nichts
  anderes verschlechtert.

## Ergebnis

**Genau eine Änderung: Verdopplungs-Schwelle 90 statt 68 BPM.** Alle anderen Parameter bleiben wie im
Paper (Tzanetakis & Percival 2013).

| | vorher (Schwelle 68) | **nachher (Schwelle 90)** |
|---|---:|---:|
| Acc1 v1 roh (ohne Preset) | 37.4 % | **74.4 %** |
| Acc1 v1 mit Universal-Preset | 66.0 % | **75.7 %** |
| Acc1 v1 mit Genre-Preset | 76.1 % | 76.3 % |
| Acc2 v2 mit Genre-Preset | 91.4 % | 90.9 % |
| Drift-Prüfung eigene Tracks | 98.1 % | 98.1 % |

Die Paper-Schwelle 68 stammt aus allgemeiner Musik. In EDM liegt das halbe Tempo von DnB (85–90 BPM)
darüber und blieb stehen – der Universal-Preset (75–185) korrigiert 87 BPM nicht. Mit 90 gewinnt bei
einem 2:1-Paar das doppelte Tempo. Tracks, die wirklich um 85–90 BPM liegen (Hip-Hop, Downtempo), bringt
der HipHop-Preset (75–110) zurück.

## Durchlauf (ein Parameter je Zeile, sonst Defaults)

| Variante | Acc1 v1 Universal | Acc1 v1 Genre | Acc2 v2 Genre | ±0.5 BPM v1 Genre |
|---|---:|---:|---:|---:|
| Default (Paper) | 66.0 | 76.1 | 91.4 | 63.7 |
| Verdopplung off | 71.4 | 76.6 | 92.0 | 63.7 |
| Verdopplung 75 | 66.5 | 77.0 | 91.2 | 64.7 |
| Verdopplung 80 | 65.6 | 76.3 | 91.2 | 64.1 |
| Verdopplung 90 | 75.7 | 76.3 | 90.9 | 63.0 |
| Verdopplung 100 | 75.3 | 75.9 | 90.3 | 62.8 |
| Verdopplung 110 | 75.3 | 75.9 | 90.3 | 62.8 |
| ACF k=0.3 | 65.4 | 76.1 | 91.6 | 63.9 |
| ACF k=0.7 | 65.8 | 76.1 | 91.6 | 63.7 |
| ACF k=1.0 | 66.2 | 76.6 | 91.2 | 64.1 |
| γ=100 | 62.6 | 75.3 | 91.4 | 63.0 |
| γ=10000 | 66.2 | 75.9 | 90.7 | 63.2 |
| Bass ×2 | 66.0 | 76.1 | 91.4 | 63.7 |
| Bass ×4 | 66.0 | 76.1 | 91.4 | 63.7 |
| Kandidaten bis 200 | 65.8 | 75.9 | 91.6 | 63.7 |
| Neben-Pulse 0 | 57.8 | 67.5 | 85.1 | 55.7 |
| Neben-Pulse 1 | 64.3 | 76.3 | 92.0 | 63.9 |

- **Neben-Pulse** (2P und 1.5P) sind wesentlich: ohne sie −9 Punkte Acc1.
- **k, γ, Kandidaten-Obergrenze, Neben-Puls-Gewicht 1**: Unterschiede ≤ 0.5 Punkte, im Rauschen.
- **Bass-Gewicht**: wirkte zunächst gar nicht – bei 256 Punkten ist ein FFT-Bin 172 Hz breit, die Formel
  erfasste unter 200 Hz nur den (genullten) Gleichanteil. Korrigiert; mit Schwelle 90 und Gewicht ×2/×4/×8:
  75.5 / 75.1 / 74.8 % Acc1 Universal – kein Gewinn, bleibt ×1.

Nächster Schritt: einmaliger Lauf auf `test` gegen die Abnahme (BPM-spec §9) und Entscheid.
