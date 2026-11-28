# Drift-Prüfung: aubio, eigene Tracks

- Datum: 2026-11-28
- Analyzer: `aubio` (Konfiguration `aubio-raw-v1`)
- Verfahren (BPM-spec §6.2): Tempo schätzen, mit dem Preset des Ordners in die DJ-Oktave bringen und ein
  starres Grid über den Track legen. Für den frühen (5–40 %) und späten Teil (60–95 %) je ein Profil bilden,
  wo innerhalb eines Beats die Onset-Energie liegt; die Verschiebung zwischen beiden ist die Drift.
  „Auf dem Beat" = Profile ähnlich (Korrelation ≥ 0.5) und höchstens ¼ Beat verschoben.
- Nur Gesamtwerte; die Liste pro Track liegt lokal unter `TestData/TempoDatasets/`.

| Ordner (Preset) | n | auf dem Beat | Median \|Drift\| | P90 \|Drift\| | ohne Ergebnis |
|---|---:|---:|---:|---:|---:|
| DnB (dnb) | 63 | 11.1 % | 0.298 Beats | 0.462 Beats | 0 |
| Psy (psyTrance) | 43 | 18.6 % | 0.235 Beats | 0.397 Beats | 0 |

**Gesamt: 14.2 % der Tracks am Ende noch auf dem Beat** (Ziel ≥ 90 %, BPM-spec §9).
