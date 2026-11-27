# Paper zur Key- und BPM-Erkennung (nur lokal)

Dieser Ordner ist in `.gitignore`: Die meisten Paper dürfen nicht weiterverteilt werden.
Nur zum Lesen für die Umsetzung nach `docs/design/KEY-spec.md` und `docs/design/BPM-spec.md`.
Sha'aths Masterarbeit liegt versioniert unter `docs/research/KeyFinder-Shaath-2011.pdf` (Weitergabe erlaubt).

## Vorhanden

| Datei | Arbeit | Fassung | Für |
|---|---|---|---|
| `Ellis2007-Beat-Tracking-Dynamic-Programming.pdf` | Ellis, D. P. W. (2007): Beat Tracking by Dynamic Programming. J. New Music Research 36(1) | Autorenfassung, Juli 2007 | BPM §3.6 (Beat-Positionen) |
| `Scheirer1998-Tempo-and-Beat-Analysis.pdf` | Scheirer, E. D. (1998): Tempo and beat analysis of acoustic musical signals. JASA 103(1) | Verlagsfassung (Kopie auf Columbia-Server) | BPM, Hintergrund |
| `TzanetakisPercival2013-Simple-Tempo-Estimation-ICASSP.pdf` | Tzanetakis, G. & Percival, G. (2013): An effective, simple tempo estimation method based on self-similarity and regularity. ICASSP | Autorenfassung | BPM §3.2–3.4, **Vorgänger** von Percival & Tzanetakis (2014) |
| `Knees2015-GiantSteps-Tempo-Key-Datasets.pdf` | Knees, P. et al. (2015): Two Data Sets for Tempo Estimation and Key Detection in EDM Annotated from User Corrections. ISMIR | Open Access (ISMIR) | Key §6, BPM §6 |
| `SchreiberMueller2018-Crowdsourced-Tempo-EDM.pdf` | Schreiber, H. & Müller, M. (2018): A Crowdsourced Experiment for Tempo Estimation of EDM. ISMIR | Open Access (ISMIR) | BPM §6.1 (korrigierte Annotationen) |

Ausserdem liegt hier `experimental-results-raw.zip`: Faraldos Rohergebnisse zur Dissertation, darunter
**Einzelausgaben von KeyFinder, Mixed In Key, Traktor, Essentia und QM** pro Track. Nach KEY-spec §1
nicht für Tuning oder Vergleiche einzelner Tracks verwenden.

## Fehlt (nicht automatisch ladbar — bitte im Browser holen und hier ablegen)

| Arbeit | Bezug | Wichtigkeit |
|---|---|---|
| Percival, G. & Tzanetakis, G. (2014): Streamlined Tempo Estimation Based on Autocorrelation and Cross-correlation With Pulses. IEEE/ACM TASLP 22(12) | IEEE Xplore (kostenpflichtig) oder Autorenversion auf ResearchGate | **hoch** (Hauptverfahren BPM) |
| Faraldo, Á. (2017): Tonality Estimation in Electronic Dance Music. PhD, UPF | https://zenodo.org/records/1154586/files/Faraldo_PhDThesis.pdf (Zenodo blockt Server-Downloads, im Browser öffnen) | **hoch** (EDM-Tonprofile, Key §4) |
| Faraldo, Á. et al. (2016): Key Estimation in Electronic Dance Music. ECIR | https://doi.org/10.1007/978-3-319-30671-1_25 (Springer) bzw. UPF-Repositorium | mittel (Inhalt auch in der Dissertation) |
| Davies, M. E. P. & Plumbley, M. D. (2007): Context-dependent beat tracking of musical audio. IEEE TASLP 15(3) | IEEE Xplore; Autorenversion früher unter elec.qmul.ac.uk (offline) | niedrig (Grundlage von aubio, nicht nötig) |
| Temperley, D. (1999): What's Key for Key? Music Perception 17(1) | University of California Press / JSTOR | niedrig (Profilwerte stehen in der KEY-Spec) |
| Krumhansl, C. L. (1990): Cognitive Foundations of Musical Pitch. Oxford UP | Buch | niedrig (Profilwerte stehen in der KEY-Spec) |
