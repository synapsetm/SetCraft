# CLAUDE.md — Projektleitplanken (SetCraft)

Diese Datei wird bei jeder Sitzung gelesen. Sie enthält die **verbindlichen Kern-Regeln**.
Den vollständigen Plan (Architektur, Phasen, Detailentscheidungen) findest du in **`SPEC.md`** — lies sie bei Bedarf.

> **Status:** Das Xcode-Projekt **SetCraft** existiert bereits in der schlanken Xcode-Default-Struktur
> (`SetCraft.xcodeproj` + innerer `SetCraft/`-Ordner mit `SetCraftApp.swift`, `ContentView.swift`, `Assets.xcassets`).
> Die in `SPEC.md` skizzierte Aufteilung in ein separates Swift Package ist ein **Vorschlag**, kein Zwang —
> in **Phase 0** entscheiden wir gemeinsam, ob wir bei der flachen Struktur bleiben oder das Package ergänzen.

---

## Was wir bauen

Eine **DJ-orientierte Musikplayer-App für macOS** (Swift / SwiftUI), die später auf **iOS (iPhone)** portierbar sein soll.
Kernmerkmale:

- Frequenzbasierte **RGB-Waveform** (Mixxx-Stil: Bass = Rot, Mitten = Grün, Höhen = Blau).
- **Track-Bibliothek** mit direkt editierbaren Spalten (Titel, Artist, BPM, Genre) und klickbarer **Sterne-Bewertung**.
- **Tempo- und Key-Steuerung**: pro Track änderbar **und** global als „Master" setzbar — jeder geöffnete Track wird auf den Master-Wert gezogen.
- **Automatische BPM- und Key-Analyse** beim Öffnen, falls die Werte nicht in den Metadaten stehen.

Das Projekt ist **privat / nicht-kommerziell**, und **SetCraft selbst steht unter GPLv3+**
(`LICENSE`) — ursprünglich, weil die GPL-Libraries aubio und libKeyFinder eingebunden waren. Seit
2026-11-28 sind sie in keiner App mehr (eigene Tempo- und Key-Erkennung), nur noch im Mess-Harness
`KeyBench`. Nicht-kommerziell heißt *nicht* „GPL egal": die Pflichten hängen am Verteilen, nicht am
Geldverdienen, und verteilt wird (DMG in GitHub Releases, iOS und macOS über den App Store). Details pro
Abhängigkeit in der Lizenztabelle im `README.md`.

**iOS-Verteilung ist dadurch begrenzt** (entschieden 2026-10-02): die Builds bleiben auf den
eigenen Geräten des Autors. Weitergabe an eine zweite Person — ein TestFlight-Tester, ein
App-Store-Release — kollidiert mit Apples Zusatzbedingungen und ist deshalb eine
Lizenzentscheidung, keine organisatorische. Vorher muss die GPL-Analyse aus dem iOS-Target
oder durch permissiv lizenzierte ersetzt werden. Der macOS-Weg ist davon nicht betroffen.

**Stand 2026-11-28:** Diese Voraussetzung ist erfüllt — die Analyse ist durch eigenen Code ersetzt,
aubio und libKeyFinder sind in keinem App-Binary mehr. Ob eine zweite Person einen iOS-Build
bekommt, bleibt eine Lizenzentscheidung des Autors; bis dahin gilt die Regel oben.

**Entschieden 2026-11-28 (Autor):** Die iOS-App wird **gratis und weltweit im App Store**
veröffentlicht; die Beschränkung auf eigene Geräte ist damit aufgehoben. Vorbereitung und offene
Schritte: `docs/DISTRIBUTION.md` §8.3, Store-Texte: `docs/appstore/metadata.md`
(iOS) und `docs/appstore/metadata-mac.md` (macOS, §10).

**Entschieden 2026-11-29 (Autor):** Die Mac-App kommt zusätzlich in den **Mac App Store**, als zweite
Plattform von «SetCraft DJ» (Target `SetCraft DJ`, ohne Sparkle); das notarisierte DMG mit Sparkle
bleibt. Aktuell im Store (freigegeben bis 2026-12-13): macOS 1.7.2 (33) und iOS 1.4.2 (44); zur Prüfung eingereicht am 2026-12-19: macOS 1.7.3 (34) und iOS 1.4.3 (47); DMG v1.7.3-34.
Details: `docs/DISTRIBUTION.md` §10.

---

## Tech-Stack (Kurzfassung)

| Aufgabe | Werkzeug |
|---|---|
| Audio laden/dekodieren | AVFoundation (`AVAudioFile`) |
| Abspielen + Tempo/Key | AVAudioEngine + `AVAudioUnitVarispeed` (Tempo) + `AVAudioUnitTimePitch` (Master-Key) |
| BPM-Analyse | `OnsetTempoAnalyzer` (eigene Umsetzung nach Tzanetakis & Percival 2013, nur Accelerate), Tempo und Key in einem Lese-Durchgang über `AnalysisCoordinator`; aubio nur noch als Vergleich in `KeyBench` (siehe `docs/design/BPM-spec.md`) |
| Key-Analyse | `ChromaKeyAnalyzer` (eigene Umsetzung nach Sha'ath 2011, nur Accelerate) → Camelot; libKeyFinder nur noch als Vergleich in `KeyBench` (siehe `docs/design/KEY-spec.md`) |
| Waveform-DSP (3 Bänder) | Accelerate / vDSP |
| Waveform-Rendering | Metal |
| Tags lesen/schreiben | TagLib (LGPL) |
| Bibliothek-Speicher | `TrackStore`-Protokoll (erst Tags-only, später SQLite-Cache via GRDB) |

**Native zuerst.** Greife erst zu einer Fremd-Library, wenn der native Apple-Weg nicht reicht — und erkläre dann kurz warum.

---

## Architektur-Grundsatz (nicht verletzen)

- Die plattformunabhängige Logik (Modelle, Engine, Analyse, Store, Waveform-DSP) wird **sauber von der UI getrennt**
  gehalten — entweder als eigenes Swift Package `SetCraftCore` oder als klar abgegrenzte Ordnergruppe im
  bestehenden Projekt. Die SwiftUI-Views enthalten **keine** Audio-/Analyse-/Tag-Logik.
- Die C/C++-Libraries (**aubio, libKeyFinder, TagLib**) werden über eine **Objective-C++-Brücke (`.mm`)** eingebunden
  und hinter **sauberen Swift-Protokollen** versteckt (`Analyzer`, `TrackStore`, `AudioEngine`).
  Niemand außerhalb der Bridge sieht C++-Typen.
- **aubio und libKeyFinder (GPL) leben nur in `GPLBaselinesBridge` / `GPLBaselines`**, die allein
  `KeyBench` und die Tests linken. Nie vom Produkt `SetCraftCore` (also von den Apps) aus
  einbinden — sonst ist jedes ausgelieferte Binary wieder ein GPL-Werk (README → Licenses).
- Grund: einfacher iOS-Port, und die GPL-Bausteine bleiben an einer Stelle austauschbar.

---

## Tag-Strategie (KRITISCH — Serato DJ & Rekordbox müssen lesen können)

Beim Zurückschreiben in die Datei (siehe `SPEC.md` für Details):

- **BPM** → `TBPM` (ID3) / `BPM` (Vorbis) / `tmpo` (MP4).
- **Key** → `TKEY` + `INITIALKEY` (ID3) / `INITIALKEY` (Vorbis), Wert in **Camelot** (z. B. `8A`).
- **Rating** → **zwei Felder gleichzeitig**:
  1. Das Rating-Feld des Formats: `POPM` mit WMP-Mapping (5★=255, 4★=196, 3★=128, 2★=64, 1★=1)
     bei ID3 (MP3, AIFF, WAV) — eigener Rahmen mit der Kennung „Windows Media Player 9 Series",
     fremde POPM-Rahmen (etwa von Traktor) bleiben unberührt; bei FLAC/M4A `RATING` (0–100) und
     `FMPS_RATING` (0.0–1.0). 0 Sterne entfernt die Felder.
  2. **Sterne-Präfix im Kommentarfeld** (`COMM`/`COMMENT`), z. B. `★★★★☆ | <bestehender Kommentar>`.
     Grund: Rekordbox liest `POPM` **nicht**, zeigt aber das Kommentarfeld an. Das Kommentarfeld ist der
     verlässliche gemeinsame Nenner für Serato **und** Rekordbox.
  Beim Lesen gewinnt das Kommentar-Präfix, danach POPM, `FMPS_RATING`, `RATING` (`RatingTags`).
  Umgesetzt erst seit 2026-11-29 — davor stand das Rating trotz dieser Regel nur im Kommentar.

**Pflichtregeln beim Tag-Schreiben:**
- **NIEMALS berechnete Wiedergabewerte persistieren.** In die Datei geht immer der **Original**-Key und
  die **Original**-BPM aus Analyse/Tag — nie der durch Master-Tempo/Master-Key verschobene Anzeigewert.
  Modell strikt trennen: `track.key` / `track.bpm` (persistiert) vs. `track.playingKey` / `track.playingBPM`
  (berechnet, nur Anzeige). Siehe `SPEC.md` §5b.
- **Bestehenden Kommentar erhalten.** Nur das eigene Sterne-Token aktualisieren, den Rest unangetastet lassen.
  Beim Lesen das Token sauber herausparsen.
- **Atomar schreiben**: in temporäre Datei schreiben, dann umbenennen. Niemals direkt in die Originaldatei schreiben.
- **Nie in den gerade abgespielten Track schreiben.** Schreibvorgänge serialisieren.
- WAV ist als Tag-Ziel schwach — als Sonderfall behandeln / warnen.

---

## Verhaltensregeln für dich (Claude Code)

1. **Kleine, testbare Schritte.** Kein „große App in einem Rutsch".
2. **Nach jedem funktionierenden Teilschritt committen** mit aussagekräftiger Message im Conventional-Commits-Stil
   (`feat:`, `fix:`, `refactor:`, `chore:`, `docs:`). Beispiel: `feat(audio): play/pause über AVAudioEngine`.
3. **Vor jeder neuen Phase** zuerst deinen Plan in 3–6 Sätzen zusammenfassen und nachfragen, falls etwas unklar ist —
   erst dann Code schreiben.
4. **Vor dem Einbinden einer externen Library** kurz begründen, warum sie nötig ist.
5. **UI nie blockieren** — Analyse und Bibliotheks-Scan laufen asynchron im Hintergrund.
6. **Vor destruktiven Aktionen** (Dateien löschen, Tags überschreiben ohne Backup-Pfad) nachfragen.
7. **Keine Geheimnisse/Keys** committen. `.gitignore` respektieren.
8. Halte dich an die **Phasenreihenfolge** in `SPEC.md`, sofern nicht anders abgesprochen.
9. **Respektiere die bestehende Projektstruktur** — lege nicht ungefragt eine zweite, parallele Struktur an.
   Wenn eine Umstrukturierung sinnvoll ist, schlage sie vor und warte auf Zustimmung.
10. **Bei GUI-Änderungen die Übersetzungen im selben Schritt nachziehen** — siehe unten.

---

## Lokalisierung (bei jeder GUI-Änderung mitziehen)

Beide Plattformen haben einen eigenen String-Katalog, Quellsprache ist **Englisch**:
`SetCraft/Localizable.xcstrings` (macOS) und `SetCraft iOS/Localizable.xcstrings` (iOS).
Die Mac-App-Store-Fassung (Target `SetCraft DJ`) nutzt den macOS-Katalog mit.

**Regel:** Wer einen benutzersichtbaren String hinzufügt, ändert oder entfernt, ergänzt im
**selben Commit** die deutsche Übersetzung. Ein Feature gilt erst als fertig, wenn im
betroffenen Katalog kein Eintrag ohne `de`-Localization steht — ausgenommen reine Symbol-
und Formatstrings (`—`, `●`, `%lld kbps`, `BPM: %@`), die im Deutschen identisch sind.

- **Neue Strings immer auf Englisch in den Code schreiben.** Die Quellsprache ist `en`;
  ein deutscher Literal im Code wird zum Katalog-Key und erscheint dann auch bei
  englischer Systemsprache.
- **Betrifft es beide Plattformen, beide Kataloge pflegen** — sie sind getrennt und
  driften sonst auseinander.
- Der Build extrahiert neue Keys automatisch (Clean-Build nötig, inkrementell reicht nicht);
  **Übersetzungen fügt er nicht hinzu**, das ist Handarbeit.
- **Kataloge nie mit einem JSON-Dumper umschreiben** — das normalisiert Xcodes Formatierung
  und bläht den Diff auf hunderte Zeilen. Einträge direkt im Text einfügen.
- **Mehrfach-Platzhalter positionsbasiert** schreiben (`%1$@`, `%2$@`), weil sich die
  Wortstellung im Deutschen verschiebt.

**Stil im Deutschen** (am Bestand ausgerichtet): geduzt („Was möchtest du tun?"),
Tooltips im Infinitiv („Markierten Track aus der Bibliothek laden"), Schweizer **„ss"
statt „ß"** („Grösse", „Schliessen"). Fachbegriffe bleiben englisch: Track, Player,
Tempo, BPM, Key.

**Prüfen** (das betroffene Target vorher bauen, das Skript liest die vom
Compiler extrahierten `.stringsdata`):

```sh
python3 scripts/check-localization.py                 # beide Targets
python3 scripts/check-localization.py --target ios    # nur iOS
python3 scripts/check-localization.py --target mas    # Mac-App-Store-Fassung
```

Gemeldet werden fehlende `de`-Einträge, nicht zusammenpassende Platzhalter,
„ß" statt „ss", Karteileichen, Keys ohne Katalogeintrag — und Fälle, in denen
macOS und iOS denselben Key unterschiedlich übersetzen. Letzteres ist der
häufigste Fehler, weil die Kataloge getrennt sind.

**Der Rückgabewert taugt als Gate:** 0 = sauber, 1 = blockierender Befund
**oder** fehlende bzw. veraltete Build-Daten. Rein informative Kategorien
(Karteileichen, `de` == Key bei Einzelbegriffen wie „Album") lassen ihn in
Ruhe. Sind die `.stringsdata` älter als die Quellen, bricht das Skript ab,
statt einen veralteten Stand als sauber zu melden.

**Alle drei Release-Skripte prüfen das automatisch** (`release.sh`,
`release-ios.sh`, `release-mas.sh`) — nach dem Archive, vor dem Export. Ein fehlender deutscher String bricht den Release ab, bevor etwas
notarisiert oder zu App Store Connect hochgeladen wird. Bewusst übergehen:
`SKIP_L10N_CHECK=1 ./scripts/release-mac.sh`.

---

## Praktische Stolpersteine (im Hinterkopf behalten)

- **BPM-Oktavfehler**: Der `OnsetTempoAnalyzer` nimmt bei einem 2:1-Kandidatenpaar bis 90 BPM das
  doppelte Tempo (auf EDM getunt) – DnB kommt meist schon roh mit 174 statt 87. Die Kehrseite: Ein
  echtes 85–90-BPM-Stück kann auf 175 landen; das holt der Genre-Preset (`BPMRangePreset`, z. B.
  HipHop 75–110) zurück. Presets sind die zweite Stufe, keine zweite Oktav-Logik danebenbauen.
- **Master-Key kann große Pitch-Shifts erzeugen** (Camelot-Nachbarn liegen 5–7 Halbtöne auseinander).
  Key-Anpassung nur sinnvoll mit aktivem **Key-Lock**. Siehe `SPEC.md`.
- **Rekordbox lädt geänderte Tags nicht automatisch neu** — Nutzer muss „reload tags". Erwartetes Verhalten, kein Bug.
- **Jede Datei-API kann bei einer Netz-Quelle blockieren.** Bei einer
  FileProvider-URL (iCloud, NAS/SMB aus der Files-App, gemountetes Netz-Volume)
  geht auch eine harmlos aussehende Metadaten-Abfrage zum Provider und kehrt
  ohne Netz nicht zurück — `resourceValues`, ein Verzeichnis-Listing, ein
  `AVAudioFile`-Open. Drei Einfrier-Befunde dieser Art stehen in `STATUS.md`,
  alle nach demselben Muster: synchroner Aufruf auf dem MainActor. Solche
  Aufrufe gehören auf eine **eigene DispatchQueue** — nicht auf den MainActor
  und nicht auf den Cooperative Pool, dessen enges Thread-Budget ein
  sekundenlang blockierter Aufruf sprengt. Achtung: die App-Targets laufen mit
  `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, ein `Task { }` in einer
  ViewModel-Klasse erbt den MainActor also.
- **Nie direkt von einer Provider-URL abspielen.** Der Download läuft
  sequenziell, Reads blockieren bis zu ihrer Stelle — die Engine spielt sonst
  Stille bei laufendem Playhead, ohne Fehlermeldung. Gespielt wird aus
  `PlaybackCache`. Details und Messwerte in `SPEC.md` §5c.
- **Die Mac-App gibt es zweimal, aus denselben Quellen:** `SetCraft` (DMG,
  Sparkle, Sandbox-Ausnahme für `/Volumes/`) und `SetCraft DJ` (Mac App Store,
  Kompilierbedingung `MAC_APP_STORE`, ohne Sparkle und ohne Ausnahmen).
  Code, der Sparkle oder freien Zugriff auf `/Volumes/` voraussetzt, gehört
  hinter `#if !MAC_APP_STORE` bzw. braucht in der Store-Fassung einen
  Freigabe-Dialog. Beide Fassungen bauen, bevor ein Mac-Schritt als fertig
  gilt. Details: `docs/DISTRIBUTION.md` §10.
  **Releases immer zusammen:** Build-Nummer mit `scripts/bump-mac-build.sh`
  (beide Targets), veröffentlichen nur mit `scripts/release-mac.sh` (App Store,
  dann DMG, gleiche Nummer, gleicher Commit). `release.sh` und
  `release-mas.sh` direkt aufgerufen brechen ab.
- **Swift 6: ein nicht-`@Sendable`-Callback erbt die Isolation seines
  Entstehungsorts.** Ruft das Framework ihn auf einer eigenen Queue auf, prüft
  die Runtime das und der Prozess stirbt mit `EXC_BREAKPOINT` — genau so beim
  `MPMediaItemArtwork`-Handler passiert, der im `@MainActor`-NowPlayingManager
  gebildet wurde. Solche Closures in einer `nonisolated` Funktion bauen.
