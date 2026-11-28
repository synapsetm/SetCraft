# Drift-Prüfung: onset, eigene Tracks

- Datum: 2026-11-28
- Analyzer: `onset` (Konfiguration `onset-e25c9b63e519`)
- Verfahren (BPM-spec §6.2): Tempo schätzen, mit dem Preset des Ordners in die DJ-Oktave bringen und ein
  starres Grid über den Track legen. Für den frühen (5–40 %) und späten Teil (60–95 %) je ein Profil bilden,
  wo innerhalb eines Beats die Onset-Energie liegt; die Verschiebung zwischen beiden ist die Drift.
  „Auf dem Beat" = Profile ähnlich (Korrelation ≥ 0.5) und höchstens ¼ Beat verschoben.
- Nur Gesamtwerte; die Liste pro Track liegt lokal unter `TestData/TempoDatasets/`.

| Ordner (Preset) | n | auf dem Beat | Median \|Drift\| | P90 \|Drift\| | ohne Ergebnis |
|---|---:|---:|---:|---:|---:|
| DnB (dnb) | 63 | 100.0 % | 0.008 Beats | 0.034 Beats | 0 |
| Psy (psyTrance) | 43 | 95.3 % | 0.000 Beats | 0.000 Beats | 0 |

**Gesamt: 98.1 % der Tracks am Ende noch auf dem Beat** (Ziel ≥ 90 %, BPM-spec §9).
