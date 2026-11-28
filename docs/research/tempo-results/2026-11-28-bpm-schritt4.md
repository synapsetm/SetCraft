# BPM Schritt 4: Präzision – Zusammenfassung

- Datum: 2026-11-28
- Gemessen auf `train` (GiantSteps Tempo, Folds 1–7, 465 Tracks) und mit der Drift-Prüfung auf eigenen
  ganzen Tracks (DnB 63, Psy 43; nur Gesamtwerte, keine Annotation nötig). `test` wurde nicht angefasst.
- Einzelberichte: `2026-11-28-onset-train-schritt4.md`, `2026-11-28-drift-onset-schritt4.md`,
  `2026-11-28-drift-aubio-vergleich.md`

## Ergebnis

**Neuer Default der Verfeinerung: Kamm-Anpassung** – Periode und Phase eines *starren* Grids werden so
gewählt, dass es über den ganzen Track möglichst viel Onset-Energie trifft (Suchbereich ±0.8 % um das
grobe Tempo, erst 0.05 %, dann 0.005 % Schritt). Elektronische Musik entsteht im DAW-Raster, das starre
Grid ist deshalb das richtige Modell – und genau das, was ein DJ fürs Beatgrid und Sync braucht.

| Variante | Acc1 v1 (train) | ±0.5 BPM v1 (train) | Drift DnB | Drift Psy | **Drift gesamt** |
|---|---:|---:|---:|---:|---:|
| aubio | 51.8 % | 1.3 % | 11.1 % | 18.6 % | 14.2 % |
| grob (Beat-Histogramm, 0.25-BPM-Raster) | 76.3 % | 63.9 % | 42.9 % | 93.0 % | 63.2 % |
| Beat-Regression nach Ellis (BPM-spec §3.6) | 75.3 % | 57.8 % | 98.4 % | 65.1 % | 84.9 % |
| **Kamm-Anpassung** | **76.1 %** | **63.7 %** | **100 %** | **95.3 %** | **98.1 %** |

Drift = Anteil der Tracks, bei denen das Grid am Trackende noch auf dem Beat liegt (Ziel ≥ 90 %).
Genre-Preset jeweils nach Beatport-Genre bzw. Ordner (DnB, Psy-Trance).

**Laufzeit** (Mac, Release, synthetischer 7-min-Track als AAC): Tempo + Key zusammen **0.60 s**
(Ziel ≤ 3 s), Key allein 0.30 s (`ChromaKeyPerformanceTests`).

## Was unterwegs auffiel

1. **Beat-Regression ist auf echten Daten fragil.** Die Beats selbst sind sauber (fast alle Abstände bei
   1.0 Perioden), aber zwischen Abschnitten verschiebt der Tracker die Phase leicht. Die Ausreisser-Grenze
   (0.1 Perioden) wirft dann bis zu zwei Drittel der Beats raus, die Gerade durch den Rest ist um ~0.4 %
   schief. Ein grösseres α (bis 100 000) hilft nur wenig (62.4 % statt 57.8 % ±0.5 BPM). Die Variante
   bleibt als Option `TempoConfig.Refinement.beatRegression` erhalten.
2. **Die Drift-Messung brauchte zwei Anläufe.**
   - Erst: bestes Grid im Abschnitt 10–35 % mit 65–90 % vergleichen. Bei Psy lag das Grid dann bei 16
     Tracks exakt ½ Beat daneben – bei exakt ganzzahligen Tempi (141.000, 145.000). Kein Tempofehler,
     sondern ein Messartefakt: In Breakdowns rastet das Grid auf den rollenden Offbeat-Bass ein.
   - Dann: Median über 20-s-Fenster. Verworfen, weil grosse Tempofehler Scheinerfolge erzeugen
     (aubio 74 % „auf dem Beat").
   - **Endfassung:** Rhythmus-Profil (wo innerhalb eines Beats die Onset-Energie liegt) für den frühen
     (5–40 %) und späten Teil (60–95 %) vergleichen. Auf dem Beat = Profile ähnlich (Korrelation ≥ 0.5)
     und höchstens ¼ Beat verschoben. Prüfsteine: aubio (bekannt ~1.5 % zu hoch) fällt mit 14 % klar durch;
     ein Unit-Test erkennt 0.2 BPM Fehler über 4 Minuten.
3. **Die Präzision lässt sich an den GiantSteps-Labels nicht messen.** Von 358 Acc1-Treffern liegen 58
   mehr als 0.5 BPM vom v1-Label weg (±1 bis ±5 BPM, symmetrisch). Bei 51 davon landet die Schätzung
   fast exakt auf einer ganzen Zahl (±0.06; bei Zufall wären es ~12 %), z. B. 126.000 statt 127. Grobe
   Autokorrelation und starres Grid kommen unabhängig auf denselben Wert; 127 statt 126 würde über
   2 Minuten um 2 Beats verrutschen. Selbst wo v1 und v2 übereinstimmen, tritt das auf. Sehr
   wahrscheinlich sind die Labels um ganze BPM daneben (Forumsangaben, Crowd-Tapping; Schreiber & Müller
   weisen v1-Fehler bei bis zu 8.9 % der Tracks nach). Das Kriterium „≥ 90 % der Acc1-Treffer innerhalb
   ±0.5 BPM gegen v1" ist damit unabhängig vom Analyzer nicht erreichbar (train: 84 %, grob ebenso).
   Belastbar misst die Präzision die Drift-Prüfung auf ganzen Tracks.
4. **Bekannte Schwachstelle (synthetisch):** Ein lauter, exakt gestimmter Sinus-Akkord, dessen Töne im
   selben FFT-Band liegen, schwebt streng periodisch und kann einen zweiten Puls vortäuschen
   (Testsignal: 124.6 statt 128 BPM, als der Akkord lauter als die Kick war). In echten Daten nicht
   beobachtet; der Laufzeittest nutzt deshalb einen leisen Akkord unter der Kick.

## Offen

- ~~Entscheid zum Präzisions-Kriterium aus §9 (siehe Punkt 3).~~ Entschieden 2026-11-28: Präzision über die
  Drift-Prüfung, ±0.5 BPM gegen v1 nur ausgewiesen (BPM-spec §9).
- ~~Schritt 5: Tuning auf `train`~~ erledigt, siehe `2026-11-28-bpm-schritt5.md`; danach Bericht auf `test`.
