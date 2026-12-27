# App Store – Texte für SetCraft DJ (iOS)

Zum Kopieren nach App Store Connect. Stand 2026-12-27: 1.4.3 (47) im Store,
1.4.4 (48) eingereicht. Die Texte
für die Mac-App stehen in [`metadata-mac.md`](metadata-mac.md). Längen sind
geprüft (Apple zählt Zeichen; Stichwörter: höchstens 100 Zeichen, Kommas ohne
Leerzeichen).

Hinweis (2026-11-29): Der Satz zum «Bewertungs-Tag» in der Beschreibung greift
vor. 1.4 (42) schreibt das Rating nur in den Kommentar, POPM bzw.
RATING/FMPS_RATING kommen mit 1.4.1 (43) (`docs/DISTRIBUTION.md` §8.3).
Store-Texte übernimmt App Store Connect bei einer neuen Version aus der
vorigen; neu einzutragen ist nur „What's New".

Bewusst weggelassen: Namen anderer DJ-Software und der Begriff „Camelot" –
Apple-Richtlinie 2.3.7 verbietet fremde Marken in Stichwörtern, und in den
übrigen Texten bringen sie nur Risiko. Der Discogs-Satz am Ende der
Beschreibung ist von den Discogs-API-Bedingungen wörtlich vorgeschrieben und
bleibt auch in der deutschen Fassung englisch.

## Allgemein (gilt für alle Sprachen)

| Feld | Wert |
|---|---|
| Name | SetCraft DJ |
| Primäre Kategorie | Music |
| Sekundäre Kategorie | – |
| Preis | Gratis |
| Verfügbarkeit | alle Länder |
| Support-URL | https://github.com/synapsetm/SetCraft/issues |
| Marketing-URL | https://github.com/synapsetm/SetCraft |
| Datenschutz-URL | https://synapsetm.github.io/SetCraft/privacy.html |
| Copyright | 2026 Beat Bühler |
| Altersfreigabe | Fragebogen überall „None"/„No" → niedrigste Stufe |
| App Privacy | Data Not Collected (die optionale Discogs-Suche bewusst einordnen) |
| Third-party content | Ja, Discogs-Daten (CC0, Discogs-API-Bedingungen) – Rechte vorhanden |

## Screenshots

App Store Connect verlangt (Stand 2026-11-28) das Fach **„iPhone with Dynamic
Island (medium display)"**: 1206×2622 (6.1"/6.3"). Diese Fassung liegt in
`docs/appstore/screenshots/iphone-6.3/` – aus den 6.9"-Originalen verkleinert
(`iphone-6.9/`, 1320×2868, gleiches Seitenverhältnis). Das Fach „iPhone Duo"
(Faltgerät, innen 2007×2853, aussen 1398×2034) lässt sich nicht aus diesen
Bildern ableiten; falls App Store Connect es verlangt, im Simulator „iPhone
Duo" neu aufnehmen. iPad-Bilder sind nicht nötig, die App ist nur fürs iPhone
gebaut (`UIDeviceFamily` = 1).

In dieser Reihenfolge hochladen (die ersten drei zeigt der Store schon in den
Suchergebnissen):

1. `1-player.png` – Waveform mit Aufbau, Drop und Breakdown
2. `2-library.png` – Bibliothek mit Sternen, BPM und Keys
3. `3-tempo-key.png` – Tempo +7.3 %, Key 9B → 4B
4. `4-complete-tags.png` – Tags aus unordentlichen Dateinamen
5. `5-edit-tags.png` – Tags bearbeiten

Aufgenommen im Simulator iPhone 18 Pro Max (Statusleiste 9:41) mit den
Demo-Tracks aus `scripts/appstore/make-demo-tracks.py` – keine fremden Titel
oder Cover. Ohne deutsche Screenshots zeigt der deutsche Store diese.

## English (U.S.) – Hauptsprache

**What's New in 1.4.4**

```
- Sources now open in the background, so an unreachable network drive no longer blocks the app. You can pick another source while it connects.
- If a drive is not reachable, you choose between "Try again" and "Remove source". A source whose folder was deleted is removed from the list.
- "Complete tags": Discogs now only answers with a personal access token. The app says so clearly, links to the page where you create one for free, and works without Discogs until then.
- "Complete tags" recognises more messy file names, for example a bare hyphen between artist and title or a website name at the end.
```

**What's New in 1.4.3**

```
- After an interruption by other audio or a switch to AirPlay or Bluetooth, playback now resumes where it stopped instead of starting the track over. Plugging in headphones pauses playback.
- A source that cannot be reached at launch (for example a NAS away from home) now stays in the list with "Try again" instead of disappearing.
- A file that cannot be opened now shows one clear message instead of two.
- Safer tag writing: if saving fails, the original file stays untouched. A decoding error in the middle of a track no longer cuts the analysis short.
```

**What's New in 1.4.2**

```
- M4A files with the Opus codec now play, with waveform.
- Writing tags to M4A files no longer duplicates foreign tags such as iTunSMPB.
```

**What's New in 1.4.1**

```
- Ratings are now also written to the rating tag of the file (POPM for MP3, AIFF and WAV; RATING and FMPS_RATING for FLAC and M4A), in addition to the stars in the comment. Removing all stars clears them.
- About SetCraft shows the full licence text of TagLib.
```

**Subtitle** (30)

```
BPM, Key & Waveform for DJs
```

**Promotional Text** (170)

```
Your own tracks, analysed on your iPhone: BPM and key, a colour waveform and a master tempo for the whole set. No streaming, no account, no tracking.
```

**Keywords** (100)

```
dj,bpm,key,waveform,tempo,library,tags,harmonic,mixing,beatmatch,mp3,flac,nas,rating,setlist
```

**Description**

```
SetCraft DJ is a music player for DJs who prepare their sets from their own files. Point it at a folder – on your iPhone, in iCloud Drive or on a NAS mounted in the Files app – and it turns your tracks into a library you can sort, rate and analyse.

KNOW YOUR TRACKS
• Automatic BPM and key detection, right on your device – no upload, no account.
• Keys in the 1A–12B notation used for harmonic mixing, colour-coded around the wheel.
• A frequency-coloured waveform: bass in red, mids in green, highs in blue. It grows while it is computed, so you never stare at a spinner.
• Long DJ mixes are recognised and left alone instead of burning battery on analysis.

PLAY AND MATCH
• Tempo per track or as a master tempo for the whole set: every track you load snaps to it.
• Pitch follows speed, like on a turntable.
• Lock-screen and Control Center controls.
• Playback from network sources runs from a local cache, so a dropped Wi-Fi connection doesn’t turn into silence mid-track.

KEEP YOUR TAGS IN SHAPE
• Edit title, artist, BPM, key, genre and more; rate tracks with 1–5 stars.
• Changes are written straight into your files, in fields that common DJ software reads – ratings both as a rating tag and as stars in the comment.
• Complete missing tags from messy file names: download junk is stripped, mix versions are recognised, the naming pattern of each folder is learned from the files that are already tagged. Optionally cross-checked against Discogs (requires a free Discogs account). Nothing is written without your review.

PRIVATE BY DESIGN
SetCraft has no account, no analytics, no ads and no servers of its own. Your music stays where it is.

SetCraft is free software (GPLv3 or later); the source code is on GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Deutsch

**Neuerungen in 1.4.4** (What's New)

```
- Quellen öffnen jetzt im Hintergrund, ein nicht erreichbares Netzlaufwerk blockiert die App nicht mehr. Während des Verbindens kannst du eine andere Quelle wählen.
- Ist ein Laufwerk nicht erreichbar, wählst du zwischen «Erneut versuchen» und «Quelle entfernen». Eine Quelle, deren Ordner gelöscht wurde, verschwindet aus der Liste.
- «Tags ergänzen»: Discogs antwortet neu nur noch mit einem Personal Access Token. Die App sagt das klar, verlinkt die Seite, auf der du ihn gratis erstellst, und arbeitet bis dahin ohne Discogs.
- «Tags ergänzen» erkennt mehr unordentliche Dateinamen, etwa einen blossen Bindestrich zwischen Artist und Titel oder einen angehängten Website-Namen.
```

**Neuerungen in 1.4.3** (What's New)

```
- Nach einer Unterbrechung durch anderes Audio oder einem Wechsel auf AirPlay oder Bluetooth spielt der Track jetzt an der richtigen Stelle weiter, statt von vorn zu beginnen. Kopfhörer einstecken pausiert die Wiedergabe.
- Eine Quelle, die beim Start nicht erreichbar ist (etwa das NAS unterwegs), bleibt jetzt mit «Erneut versuchen» in der Liste, statt zu verschwinden.
- Lässt sich eine Datei nicht öffnen, erscheint jetzt eine verständliche Meldung statt zwei.
- Sichereres Schreiben der Tags: Schlägt das Speichern fehl, bleibt die Originaldatei unangetastet. Ein Dekodierfehler mitten im Track bricht die Analyse nicht mehr vorzeitig ab.
```

**Neuerungen in 1.4.2** (What's New)

```
- M4A-Dateien mit Opus-Codec spielen jetzt ab, mit Waveform.
- Beim Schreiben der Tags in M4A-Dateien werden fremde Tags wie iTunSMPB nicht mehr verdoppelt.
```

**Neuerungen in 1.4.1** (What's New)

```
- Bewertungen landen jetzt zusätzlich zu den Sternen im Kommentar auch im Bewertungs-Tag der Datei (POPM bei MP3, AIFF und WAV; RATING und FMPS_RATING bei FLAC und M4A). Ohne Sterne werden sie entfernt.
- «Über SetCraft» zeigt den vollständigen Lizenztext von TagLib.
```

**Untertitel** (30)

```
BPM, Key & Waveform für DJs
```

**Werbetext** (170)

```
Deine eigenen Tracks, analysiert auf deinem iPhone: BPM und Key, eine farbige Waveform und ein Master-Tempo fürs ganze Set. Kein Streaming, kein Konto.
```

**Stichwörter** (100)

```
dj,bpm,key,tonart,waveform,tempo,bibliothek,tags,harmonisch,mixen,beatmatch,mp3,flac,nas,bewertung
```

**Beschreibung**

```
SetCraft DJ ist ein Musikplayer für DJs, die ihre Sets aus eigenen Dateien vorbereiten. Wähle einen Ordner – auf dem iPhone, in iCloud Drive oder auf einem NAS, das du in der Dateien-App eingebunden hast – und SetCraft macht daraus eine Bibliothek, die du sortieren, bewerten und analysieren kannst.

KENNE DEINE TRACKS
• Automatische Erkennung von BPM und Key, direkt auf deinem Gerät – ohne Upload, ohne Konto.
• Keys in der Notation 1A–12B fürs harmonische Mixen, farbig rund um den Kreis.
• Eine Waveform nach Frequenzen gefärbt: Bässe rot, Mitten grün, Höhen blau. Sie wächst, während sie berechnet wird – kein Warten vor einem Ladekreis.
• Lange DJ-Mixe erkennt SetCraft und lässt sie in Ruhe, statt den Akku mit Analysen zu belasten.

ABSPIELEN UND ANGLEICHEN
• Tempo pro Track oder als Master-Tempo fürs ganze Set: Jeder geladene Track passt sich an.
• Die Tonhöhe folgt dem Tempo, wie beim Plattenspieler.
• Steuerung im Sperrbildschirm und im Kontrollzentrum.
• Wiedergabe von Netzwerk-Quellen über einen lokalen Zwischenspeicher – fällt das WLAN aus, bricht der Track nicht ab.

TAGS IN ORDNUNG HALTEN
• Titel, Künstler, BPM, Key, Genre und mehr bearbeiten; Tracks mit 1 bis 5 Sternen bewerten.
• Änderungen landen direkt in deinen Dateien, in Feldern, die verbreitete DJ-Software liest – Bewertungen sowohl als Bewertungs-Tag als auch als Sterne im Kommentar.
• Fehlende Tags aus unordentlichen Dateinamen ergänzen: Download-Zusätze fallen weg, Mix-Versionen werden erkannt, das Benennungsschema jedes Ordners lernt SetCraft aus den schon getaggten Dateien. Auf Wunsch mit Discogs abgeglichen (dafür braucht es ein kostenloses Discogs-Konto). Geschrieben wird nichts ohne deine Durchsicht.

PRIVAT VON GRUND AUF
SetCraft hat kein Konto, keine Auswertungen, keine Werbung und keine eigenen Server. Deine Musik bleibt, wo sie ist.

SetCraft ist freie Software (GPLv3 oder später); der Quellcode liegt auf GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Hinweise für die App-Prüfung (App Review Information → Notes, englisch)

Das Test-Paket liegt als Pre-Release auf GitHub (`appstore-demo-tracks`),
erzeugt mit `scripts/appstore/make-demo-tracks.py`.

```
SetCraft DJ plays and analyses the user's own audio files. There is no account, no login and no in-app purchase.

To test without your own music:
1. Download the demo pack (8 synthetic MP3 tracks we generated ourselves, free of third-party rights): https://github.com/synapsetm/SetCraft/releases/download/appstore-demo-tracks/SetCraft-demo-tracks.zip
2. In the Files app, save the tracks to "On My iPhone".
3. In SetCraft DJ, tap "Open folder…", choose "On My iPhone" and tap "Open". The library lists the tracks with BPM, key and rating.
4. Tap a track to play it; the Player tab shows the colour waveform and the tempo controls. "…" → "Master BPM" sets a tempo for all tracks.
5. Optional: "…" → "Complete tags" suggests tags from file names and can cross-check them with the public Discogs API. The Discogs check needs the user's own personal access token; without one, the feature works offline from file names and the library.

All analysis runs on the device. The only network access is the optional Discogs lookup.
```
