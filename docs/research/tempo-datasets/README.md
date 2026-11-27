# Referenzdaten für die Tempo-Erkennung

Grundlage für den Tempo-Modus von `KeyBench` (siehe `docs/design/BPM-spec.md` §6–7).
Im Repo liegt nur die daraus erzeugte `reference.json`; die Audios liegen lokal unter
`TestData/TempoDatasets/` (in `.gitignore`).

## Herunterladen und aufbereiten

```sh
./scripts/tempo-datasets/download.sh                 # ~1 GB, mehrfach aufrufbar
python3 scripts/tempo-datasets/build_reference.py    # schreibt reference.json neu
```

`download.sh` prüft jede Datei per MD5 und überspringt vorhandene. Standardmässig laufen 2
Downloads gleichzeitig (`JOBS=<n>`); der JKU-Server sperrt bei mehr zeitweise.

## Datensatz

**GiantSteps Tempo** – 664 Beatport-Previews à 2 min, https://github.com/GiantSteps/giantsteps-tempo-dataset.
Ausgewählt wurden Tracks, bei denen Nutzer im Beatport-Forum ein falsches Tempo gemeldet hatten – also
eher schwierige Fälle (Beatports eigene Werte treffen hier nur 4.8 % Accuracy1, Knees et al. 2015).

Jeder Track hat zwei Fassungen der Annotation:

| Feld | Fassung | Herkunft | Eigenschaft |
|---|---|---|---|
| `bpm` | **v2** | Schreiber & Müller 2018, Crowdsourcing-Experiment | am häufigsten getapptes Tempo – die *wahrgenommene* Oktave; ganzzahlig; `null` bei 3 Tracks ohne Tempo |
| `bpmOriginal` | **v1** | Knees et al. 2015, Korrekturen aus dem Beatport-Forum | DJ-Konvention (DnB um 174), teils mit Nachkommastellen |

Die beiden Fassungen stimmen nur bei 81.5 % der Tracks innerhalb ±4 % überein (Schreiber & Müller 2018).
Darum misst der Harness beide: **Accuracy2 gegen v2** (stimmt die Periodizität?), **Accuracy1 mit
Genre-Preset und ±0.5 BPM gegen v1** (DJ-Konvention, wie sie `BPMRangePreset` abbildet).

## Aufteilung

Das Repo liefert 10 feste Folds (`splits/fold01.txt` … `fold10.txt`). **Folds 1–7 = `train`, 8–10 =
`test`** (≈ 70/30). Getunt wird nur auf `train`; `test` bleibt für den Entscheid (BPM-spec §9).

## Lizenz und Zitate

- Die Audios sind Beatport-Previews. Nur lokal zum Messen verwenden, nicht weitergeben und nicht committen.
- Zitieren:
  - P. Knees, Á. Faraldo, P. Herrera, R. Vogl, S. Böck, F. Hörschläger, M. Le Goff: *Two Data Sets for
    Tempo Estimation and Key Detection in Electronic Dance Music Annotated from User Corrections.* ISMIR 2015.
  - H. Schreiber, M. Müller: *A Crowdsourced Experiment for Tempo Estimation of Electronic Dance Music.*
    ISMIR 2018.
