# Referenzdaten für die Key-Erkennung

Grundlage für den Mess-Harness `KeyBench` (siehe `docs/design/KEY-spec.md` §6–7).
Im Repo liegt nur die daraus erzeugte `reference.json`; die Audios liegen lokal unter
`TestData/KeyDatasets/` (in `.gitignore`).

## Herunterladen und aufbereiten

```sh
./scripts/key-datasets/download.sh                 # ~2 GB, mehrfach aufrufbar
python3 scripts/key-datasets/build_reference.py    # schreibt reference.json neu
```

`download.sh` prüft jede Datei per MD5 und überspringt vorhandene. Mit `JOBS=<n>` lässt
sich die Parallelität einstellen. Der JKU-Server sperrt bei zu vielen gleichzeitigen Downloads
zeitweise, dann einfach später mit kleinerem `JOBS` erneut aufrufen.

## Datensätze

| Datensatz | Rolle | Tracks | Quelle |
|---|---|---:|---|
| GiantSteps MTG Key | **Train** | 1486 | https://github.com/GiantSteps/giantsteps-mtg-key-dataset |
| GiantSteps Key | **Test** (Audio, Original-Labels) | 604 | https://github.com/GiantSteps/giantsteps-key-dataset |
| GiantSteps+ | **Test** (revidierte Labels) | 600 | https://zenodo.org/record/1095691 |

GiantSteps+ ist eine Neu-Annotation **derselben** Tracks wie GiantSteps Key (599 von 600 IDs
identisch), kein eigener Datensatz. Die Train-Menge (MTG) ist disjunkt zu beiden;
`build_reference.py` bricht ab, falls sich das je ändert.

Acht GiantSteps-Key-Dateien sind an keiner der beiden Download-Adressen mehr verfügbar. Für sie
nimmt das Skript die Datei aus dem `audio.zip` von GiantSteps+: gleicher Track, aber die MD5
weicht ab (andere Tags oder ein anderer Encode).

## Sets in `reference.json`

| Set | Inhalt | Filter |
|---|---|---|
| `train` | GiantSteps MTG Key | Konfidenz 2, genau eine Dur-/Moll-Tonart, Audio vorhanden |
| `test` | GiantSteps-Key-Tracks mit GiantSteps+-Labels | nur revidierte Tracks (`+`), Konfidenz 2, keine Tonart- oder Moduswechsel und keine mehrdeutigen Labels (`a \| b`), keine modalen Skalen (dorisch, phrygisch, mixolydisch …), kein «other»/atonal |
| `test-original` | GiantSteps Key mit den Original-Labels (Beatport-Forum) | keiner; nur zum Vergleich mit publizierten Zahlen |

Als Dur bzw. Moll zählen auch die Zusätze `aeolian`, `harmonic`, `melodic` (Moll) und
`ionian` (Dur). Konfidenz 2 ist die Stufe «confident» der Skala 0–2
(Faraldo 2017, Tabelle 5.2: confident / ambivalent / insecure).

**Die Abnahme (KEY-spec.md §9) misst auf `test`. Getunt wird ausschliesslich auf `train`.**

Ausgeschlossene Tracks und ihr Grund gibt `build_reference.py` beim Lauf aus.

## Lizenz und Zitate

- Annotationen GiantSteps+: CC BY-SA 4.0.
- Die Audios sind Beatport-Previews. Nur lokal zum Messen verwenden, nicht weitergeben und nicht committen.
- Zitieren:
  - P. Knees, Á. Faraldo, P. Herrera, R. Vogl, S. Böck, F. Hörschläger, M. Le Goff: *Two Data Sets for
    Tempo Estimation and Key Detection in Electronic Dance Music Annotated from User Corrections.* ISMIR 2015.
  - Á. Faraldo: *Tonality Estimation in Electronic Dance Music.* PhD, Universitat Pompeu Fabra, 2017.
  - GiantSteps+ EDM Key Dataset, Zenodo, doi:10.5281/zenodo.1095691.
