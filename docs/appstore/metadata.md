# App Store – Texte für SetCraft DJ (iOS und macOS)

Zum Kopieren nach App Store Connect. iOS: Stand 2026-11-28, Version 1.4;
macOS: Stand 2026-11-29, Version 1.7 (Abschnitt [macOS](#macos) am Ende). Längen sind
geprüft (Apple zählt Zeichen; Stichwörter: höchstens 100 Zeichen, Kommas ohne
Leerzeichen).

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
• Complete missing tags from messy file names: download junk is stripped, mix versions are recognised, the naming pattern of each folder is learned from the files that are already tagged. Optionally cross-checked against Discogs. Nothing is written without your review.

PRIVATE BY DESIGN
SetCraft has no account, no analytics, no ads and no servers of its own. Your music stays where it is.

SetCraft is free software (GPLv3 or later); the source code is on GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Deutsch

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
• Fehlende Tags aus unordentlichen Dateinamen ergänzen: Download-Zusätze fallen weg, Mix-Versionen werden erkannt, das Benennungsschema jedes Ordners lernt SetCraft aus den schon getaggten Dateien. Auf Wunsch mit Discogs abgeglichen. Geschrieben wird nichts ohne deine Durchsicht.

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
5. Optional: "…" → "Complete tags" suggests tags from file names and can cross-check them with the public Discogs API.

All analysis runs on the device. The only network access is the optional Discogs lookup.
```

---

# macOS

Die Mac-App («SetCraft DJ», Target ohne Sparkle, siehe `docs/DISTRIBUTION.md`
§10) ist die zweite Plattform desselben App-Datensatzes. **Gemeinsam** mit iOS
sind Name, Untertitel, Kategorie, Datenschutz-URL, App Privacy, Altersfreigabe
und Preis – dort ist nichts neu einzutragen. **Je Plattform getrennt** sind
Beschreibung, Stichwörter, Werbetext, Support- und Marketing-URL, Screenshots
und die Prüfer-Hinweise: die folgenden Fassungen.

Nur beschrieben, was die Mac-App wirklich kann (Stand 1.7): keine
Mediensteuerung im Kontrollzentrum und kein Key-Lock, dafür M3U-Import und
-Export, Verschieben und Papierkorb.

## Screenshots (macOS)

Seitenverhältnis 16:10, eine dieser Grössen: 1280×800, 1440×900, 2560×1600
oder 2880×1800. Mindestens eines, höchstens zehn. Wie bei iOS nur mit den
Demo-Tracks, keine fremden Titel oder Cover. Noch aufzunehmen.

## English (U.S.) – macOS

**Promotional Text** (170)

```
Your own tracks, analysed on your Mac: BPM and key, a colour waveform, a master tempo for the whole set and tags your DJ software reads. No streaming, no account.
```

**Keywords** (100)

```
dj,bpm,key,waveform,tempo,library,tags,harmonic,mixing,beatmatch,mp3,flac,nas,rating,m3u,playlist
```

**Description**

```
SetCraft DJ is a music player for DJs who prepare their sets from their own files. Point it at a folder – on your Mac, on an external drive or on a NAS share – and it turns your tracks into a library you can sort, rate and analyse.

KNOW YOUR TRACKS
• Automatic BPM and key detection, right on your Mac – no upload, no account.
• Keys in the 1A–12B notation used for harmonic mixing, colour-coded around the wheel.
• A frequency-coloured waveform: bass in red, mids in green, highs in blue.
• Long DJ mixes are recognised and only analysed if you ask for it.

PLAY AND MATCH
• Tempo per track or as a master tempo for the whole set: every track you load snaps to it.
• Pitch follows speed, like on a turntable – the library shows the key each track will sound in.
• Playback from a NAS runs from a local copy, so a network hiccup doesn’t turn into silence mid-track.

KEEP YOUR LIBRARY IN SHAPE
• Edit title, artist, BPM and genre right in the table; rate tracks with 1–5 stars.
• Changes are written straight into your files, in fields that common DJ software reads – ratings both as a rating tag and as stars in the comment.
• Complete missing tags from messy file names: download junk is stripped, mix versions are recognised, the naming pattern of each folder is learned from the files that are already tagged. Optionally cross-checked against Discogs. Nothing is written without your review.
• Import M3U playlists, and export any list or selection as M3U8.
• Move tracks to another folder or to the Trash without leaving the app.

PRIVATE BY DESIGN
SetCraft has no account, no analytics, no ads and no servers of its own. Your music stays where it is.

SetCraft is free software (GPLv3 or later); the source code is on GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Deutsch – macOS

**Werbetext** (170)

```
Deine eigenen Tracks, analysiert auf deinem Mac: BPM und Key, eine farbige Waveform, ein Master-Tempo fürs ganze Set und Tags, die deine DJ-Software liest. Kein Konto.
```

**Stichwörter** (100)

```
bpm,key,tonart,waveform,tempo,bibliothek,tags,harmonisch,mixen,beatmatch,mp3,flac,nas,m3u,playlist
```

(„dj" fehlt bewusst: steht schon im App-Namen, den Apple mit durchsucht –
mit ihm wären es 101 Zeichen.)

**Beschreibung**

```
SetCraft DJ ist ein Musikplayer für DJs, die ihre Sets aus eigenen Dateien vorbereiten. Wähle einen Ordner – auf dem Mac, auf einer externen Festplatte oder auf einem NAS – und SetCraft macht daraus eine Bibliothek, die du sortieren, bewerten und analysieren kannst.

KENNE DEINE TRACKS
• Automatische Erkennung von BPM und Key, direkt auf deinem Mac – ohne Upload, ohne Konto.
• Keys in der Notation 1A–12B fürs harmonische Mixen, farbig rund um den Kreis.
• Eine Waveform nach Frequenzen gefärbt: Bässe rot, Mitten grün, Höhen blau.
• Lange DJ-Mixe erkennt SetCraft und analysiert sie nur, wenn du es willst.

ABSPIELEN UND ANGLEICHEN
• Tempo pro Track oder als Master-Tempo fürs ganze Set: Jeder geladene Track passt sich an.
• Die Tonhöhe folgt dem Tempo, wie beim Plattenspieler – die Bibliothek zeigt, in welchem Key ein Track dann klingt.
• Wiedergabe vom NAS über eine lokale Kopie – ein Aussetzer im Netz bricht den Track nicht ab.

BIBLIOTHEK IN ORDNUNG HALTEN
• Titel, Künstler, BPM und Genre direkt in der Tabelle bearbeiten; Tracks mit 1 bis 5 Sternen bewerten.
• Änderungen landen direkt in deinen Dateien, in Feldern, die verbreitete DJ-Software liest – Bewertungen sowohl als Bewertungs-Tag als auch als Sterne im Kommentar.
• Fehlende Tags aus unordentlichen Dateinamen ergänzen: Download-Zusätze fallen weg, Mix-Versionen werden erkannt, das Benennungsschema jedes Ordners lernt SetCraft aus den schon getaggten Dateien. Auf Wunsch mit Discogs abgeglichen. Geschrieben wird nichts ohne deine Durchsicht.
• M3U-Playlists importieren, jede Liste oder Auswahl als M3U8 exportieren.
• Tracks in einen anderen Ordner verschieben oder in den Papierkorb legen, ohne die App zu verlassen.

PRIVAT VON GRUND AUF
SetCraft hat kein Konto, keine Auswertungen, keine Werbung und keine eigenen Server. Deine Musik bleibt, wo sie ist.

SetCraft ist freie Software (GPLv3 oder später); der Quellcode liegt auf GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Hinweise für die App-Prüfung – macOS (englisch)

```
SetCraft DJ plays and analyses the user's own audio files. There is no account, no login and no in-app purchase.

To test without your own music:
1. Download and unzip the demo pack (8 synthetic MP3 tracks we generated ourselves, free of third-party rights): https://github.com/synapsetm/SetCraft/releases/download/appstore-demo-tracks/SetCraft-demo-tracks.zip
2. In SetCraft DJ, choose File → "Choose folder…" (Shift-Command-O) and select the unzipped folder. The library lists the tracks with BPM, key and rating.
3. Double-click a track to load it into the player at the top, then press Play. The tempo controls sit next to the waveform.
4. Optional: "Complete tags" in the library toolbar suggests tags from file names and can cross-check them with the public Discogs API.

All analysis runs on the Mac. The only network access is the optional Discogs lookup. The app reads and writes only files and folders the user selects, and remembers them with security-scoped bookmarks.
```
