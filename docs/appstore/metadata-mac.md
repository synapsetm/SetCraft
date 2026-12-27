# App Store – Texte für SetCraft DJ (macOS)

Zum Kopieren nach App Store Connect, Plattform **macOS** der App «SetCraft
DJ». Stand 2026-12-27: 1.7.3 (34) im Store, 1.7.4 (35) eingereicht. Die
Texte für iOS stehen in
[`metadata.md`](metadata.md). Längen sind geprüft: Apple zählt Zeichen,
Stichwörter höchstens 100 Zeichen, Kommas ohne Leerzeichen.

Wie bei iOS bewusst weggelassen: Namen anderer DJ-Software und der Begriff
„Camelot" (Richtlinie 2.3.7). Der Discogs-Satz am Ende der Beschreibung ist
von den Discogs-API-Bedingungen wörtlich vorgeschrieben und bleibt auch in
der deutschen Fassung englisch.

## Was gemeinsam ist und was nicht

**Gemeinsam mit iOS** (App-Informationen, schon eingetragen – nichts zu tun):
Name «SetCraft DJ», Untertitel, Kategorie, Datenschutz-URL, App Privacy,
Altersfreigabe, Preis und Länder.

**Je Plattform** (hier eintragen): Werbetext, Beschreibung, Stichwörter,
Support- und Marketing-URL, Copyright, Screenshots, Prüfer-Hinweise. „What's
New" entfiel bei 1.7, der ersten Mac-Version; ab 1.7.1 steht es je Sprache
unten.

| Feld | Wert |
|---|---|
| Support-URL | https://github.com/synapsetm/SetCraft/issues |
| Marketing-URL | https://github.com/synapsetm/SetCraft |
| Copyright | 2026 Beat Bühler |
| Build | 1.7 (31) – nicht 30, dem fehlen Korrekturen und POPM; danach 1.7.1 (32), 1.7.2 (33), 1.7.3 (34), 1.7.4 (35) |
| Freigabe | automatisch nach der Prüfung (wie bei iOS) |

## Was in den Mac-Texten anders ist als bei iOS

Beschrieben ist nur, was die Mac-App wirklich kann (Stand 1.7, am Code
geprüft):

- **Mac statt iPhone.** Quellen sind Ordner auf dem Mac, auf externen
  Festplatten und auf NAS-Freigaben. Die Dateien-App und iCloud Drive kommen
  nicht vor.
- **Fehlt auf dem Mac:** Steuerung im Sperrbildschirm und im Kontrollzentrum.
  Key-Lock gibt es auf keiner Plattform.
- **Nur auf dem Mac:**
  - Titel, Künstler, BPM und Genre direkt in der Tabelle bearbeiten.
  - Halbes oder doppeltes Tempo per Kontextmenü korrigieren.
  - M3U-Import und M3U8-Export.
  - Tracks verschieben, kopieren oder in den Papierkorb legen.
  - Audiodateien aus dem Finder öffnen, mit SetCraft DJ als Standard-Player.
- **Stichwörter ohne «dj», «bpm», «key» und «waveform».** Apple durchsucht
  Name und Untertitel ohnehin. Der frei gewordene Platz geht an Begriffe, die
  dort fehlen. Bei iOS lässt sich das mit der nächsten Version nachziehen,
  denn Stichwörter ändern sich nur mit einer neuen Version.

## Screenshots (macOS)

Seitenverhältnis 16:10, eine dieser Grössen: 1280×800, 1440×900, 2560×1600
oder 2880×1800. Mindestens eines, höchstens zehn. Ziel: 2880×1800, abgelegt
in `docs/appstore/screenshots/mac/`. Wie bei iOS nur mit den Demo-Tracks aus
`scripts/appstore/make-demo-tracks.py`, ohne fremde Titel, Cover oder echte
Quellen in der Seitenleiste.

In dieser Reihenfolge hochladen (Fach „Mac", 2880×1800):

1. `1-player.png` – «Rush Hour Theory» geladen und beim Drop pausiert,
   Bibliothek mit BPM, Keys und Sternen («Friday Set»)
2. `2-master-tempo.png` – Master-Tempo aktiv, Keys verschoben, sortiert nach
   klingendem Key
3. `3-complete-tags.png` – Tags aus unordentlichen Dateinamen («Incoming»,
   Discogs aus)
4. `4-context-menu.png` – Kontextmenü mit Tempo-Korrektur, Verschieben und
   Kopieren

Aufgenommen am 2026-11-29 mit dem TestFlight-Build 1.7 (30) als
Fensteraufnahme ohne Schatten (⌘⇧4, Leertaste, ⌥-Klick). Gerahmt mit
`python3 scripts/appstore/frame-mac-screenshots.py <aufnahme> <ziel> …`:
Fenster mittig auf dunklem Hintergrund, RGB ohne Alpha-Kanal.

Für neue Aufnahmen beachten:

- **Nur Demo-Quellen in der Seitenleiste.** Die Fusszeile des Tags-Blatts
  («Library: … tagged tracks») zählt alle Tracks, die diese Installation je
  gescannt hat, auch aus inzwischen entfernten Quellen. Bei Bild 3 stammen
  die 247 aus dem Klick-Test; das sind nur Zahlen, keine Namen.
- Vor «Complete tags» in «Incoming» den Player leeren (•••, «Unload»).
- Die Spalte «Label» ausblenden: Die Demo-Tracks haben keins, sonst steht
  überall der graue Platzhalter.

## English (U.S.)

**What's New in 1.7.4**

```
- The app no longer freezes at launch when a network drive is switched off. You can pick another source while it connects.
- If a drive is not reachable, you choose between "Try again" and "Remove source". A source whose folder was deleted is removed from the list.
- "Complete tags": Discogs now only answers with a personal access token. The app says so clearly, links to the page where you create one for free, and works without Discogs until then.
- "Complete tags" recognises more messy file names, for example a bare hyphen between artist and title or a website name at the end.
```

**What's New in 1.7.3**

```
- After an interruption or a switch of the audio output, playback now resumes where it stopped instead of starting the track over.
- A file that cannot be opened now shows one clear message instead of two.
- Safer tag writing: if saving fails, the original file stays untouched. A decoding error in the middle of a track no longer cuts the analysis short.
```

**What's New in 1.7.2**

```
- Finished actions now report in the status bar: saved tags, analyses, exports, copying, moving, deleting and imports. For a single track the message names artist and title.
- "Open audio file…" adds the track to the library and analyses it, so BPM and key are filled in right away.
- M4A files with the Opus codec now play, with waveform.
- Writing tags to M4A files no longer duplicates foreign tags such as iTunSMPB.
```

**What's New in 1.7.1**

```
- Export the list as CSV, with every column and the file path. With a global master tempo, an extra column shows the key each track sounds in at that tempo.
- When exporting, choose the whole list or just the selection. A single highlighted row no longer limits the export to that one track.
- If a file with the same name already exists at the destination, SetCraft DJ now asks: keep both, replace or cancel. This applies to copying, moving and dropping files.
- Unsaved edits such as a new rating now go along when you copy or move a track, including the one that is playing.
- The Modified column updates right after SetCraft DJ writes tags.
- Click the cover in the player to see it in large size.
- About SetCraft shows the full licence text of TagLib.
```

**Promotional Text** (170)

```
Your own tracks, analysed on your Mac: BPM and key, a colour waveform, a master tempo for the whole set and tags your DJ software reads. No streaming, no account.
```

**Keywords** (100)

```
tempo,library,tags,harmonic,mixing,beatmatch,mp3,flac,aiff,nas,rating,m3u,playlist,player,setlist
```

**Description**

```
SetCraft DJ is a music player for DJs who prepare their sets from their own files. Point it at a folder – on your Mac, on an external drive or on a NAS share – and it turns your tracks into a library you can sort, rate and analyse.

KNOW YOUR TRACKS
• Automatic BPM and key detection, right on your Mac – no upload, no account.
• Keys in the 1A–12B notation used for harmonic mixing, colour-coded around the wheel.
• A frequency-coloured waveform: bass in red, mids in green, highs in blue.
• Half- or double-tempo readings fixed with one click. Long DJ mixes are recognised and only analysed if you ask for it.

PLAY AND MATCH
• Tempo per track or as a master tempo for the whole set: every track you load snaps to it.
• Pitch follows speed, like on a turntable – the library shows the key each track will sound in.
• Playback from a NAS runs from a local copy, so a network hiccup doesn’t turn into silence mid-track.
• Open audio files straight from the Finder – SetCraft DJ can be your default player.

KEEP YOUR LIBRARY IN SHAPE
• Edit title, artist, BPM and genre right in the table; rate tracks with 1–5 stars.
• Changes are written straight into your files, in fields that common DJ software reads – ratings both as a rating tag and as stars in the comment.
• Complete missing tags from messy file names: download junk is stripped, mix versions are recognised, the naming pattern of each folder is learned from the files that are already tagged. Optionally cross-checked against Discogs (requires a free Discogs account). Nothing is written without your review.
• Import M3U playlists, and export any list or selection as M3U8.
• Move or copy tracks to another folder, or put them in the Trash, without leaving the app.

PRIVATE BY DESIGN
SetCraft DJ has no account, no analytics, no ads and no servers of its own. Your music stays where it is.

SetCraft is free software (GPLv3 or later); the source code is on GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Deutsch

**Neuerungen in 1.7.4** (What's New)

```
- Die App bleibt beim Start nicht mehr hängen, wenn ein Netzlaufwerk ausgeschaltet ist. Während des Verbindens kannst du eine andere Quelle wählen.
- Ist ein Laufwerk nicht erreichbar, wählst du zwischen «Erneut versuchen» und «Quelle entfernen». Eine Quelle, deren Ordner gelöscht wurde, verschwindet aus der Liste.
- «Tags ergänzen»: Discogs antwortet neu nur noch mit einem Personal Access Token. Die App sagt das klar, verlinkt die Seite, auf der du ihn gratis erstellst, und arbeitet bis dahin ohne Discogs.
- «Tags ergänzen» erkennt mehr unordentliche Dateinamen, etwa einen blossen Bindestrich zwischen Artist und Titel oder einen angehängten Website-Namen.
```

**Neuerungen in 1.7.3** (What's New)

```
- Nach einer Unterbrechung oder einem Wechsel der Audioausgabe spielt der Track jetzt an der richtigen Stelle weiter, statt von vorn zu beginnen.
- Lässt sich eine Datei nicht öffnen, erscheint jetzt eine verständliche Meldung statt zwei.
- Sichereres Schreiben der Tags: Schlägt das Speichern fehl, bleibt die Originaldatei unangetastet. Ein Dekodierfehler mitten im Track bricht die Analyse nicht mehr vorzeitig ab.
```

**Neuerungen in 1.7.2** (What's New)

```
- Abgeschlossene Aktionen melden sich jetzt in der Statuszeile: gespeicherte Tags, Analysen, Exporte, Kopieren, Verschieben, Löschen und Importe. Bei einem einzelnen Track nennt die Meldung Artist und Titel.
- «Audiodatei öffnen» nimmt den Track in die Bibliothek auf und analysiert ihn, BPM und Key stehen gleich da.
- M4A-Dateien mit Opus-Codec spielen jetzt ab, mit Waveform.
- Beim Schreiben der Tags in M4A-Dateien werden fremde Tags wie iTunSMPB nicht mehr verdoppelt.
```

**Neuerungen in 1.7.1** (What's New)

```
- Liste als CSV exportieren, mit allen Spalten und dem Dateipfad. Bei globalem Master-Tempo zeigt eine zusätzliche Spalte, in welchem Key jeder Track bei diesem Tempo klingt.
- Beim Exportieren wählst du, ob die ganze Liste oder nur die Auswahl. Eine einzelne markierte Zeile beschränkt den Export nicht mehr auf diesen Track.
- Liegt am Ziel schon eine Datei mit gleichem Namen, fragt SetCraft DJ jetzt nach: beide behalten, ersetzen oder abbrechen. Das gilt beim Kopieren, Verschieben und Hineinziehen.
- Ungespeicherte Änderungen wie eine neue Bewertung gehen beim Kopieren und Verschieben mit, auch beim laufenden Track.
- Die Spalte «Geändert» zeigt das neue Datum gleich nach dem Schreiben der Tags.
- Ein Klick aufs Cover im Player zeigt es gross.
- «Über SetCraft» zeigt den vollständigen Lizenztext von TagLib.
```

**Werbetext** (170)

```
Deine eigenen Tracks, analysiert auf deinem Mac: BPM und Key, eine farbige Waveform, ein Master-Tempo fürs ganze Set und Tags, die deine DJ-Software liest. Kein Konto.
```

**Stichwörter** (100)

```
tonart,tempo,bibliothek,tags,harmonisch,mixen,beatmatch,mp3,flac,aiff,nas,bewertung,m3u,playlist,id3
```

**Beschreibung**

```
SetCraft DJ ist ein Musikplayer für DJs, die ihre Sets aus eigenen Dateien vorbereiten. Wähle einen Ordner – auf dem Mac, auf einer externen Festplatte oder auf einem NAS – und SetCraft macht daraus eine Bibliothek, die du sortieren, bewerten und analysieren kannst.

KENNE DEINE TRACKS
• Automatische Erkennung von BPM und Key, direkt auf deinem Mac – ohne Upload, ohne Konto.
• Keys in der Notation 1A–12B fürs harmonische Mixen, farbig rund um den Kreis.
• Eine Waveform nach Frequenzen gefärbt: Bässe rot, Mitten grün, Höhen blau.
• Halbes oder doppeltes Tempo korrigierst du mit einem Klick. Lange DJ-Mixe erkennt SetCraft und analysiert sie nur, wenn du es willst.

ABSPIELEN UND ANGLEICHEN
• Tempo pro Track oder als Master-Tempo fürs ganze Set: Jeder geladene Track passt sich an.
• Die Tonhöhe folgt dem Tempo, wie beim Plattenspieler – die Bibliothek zeigt, in welchem Key ein Track dann klingt.
• Wiedergabe vom NAS über eine lokale Kopie – ein Aussetzer im Netz bricht den Track nicht ab.
• Audiodateien direkt aus dem Finder öffnen – SetCraft DJ kann dein Standard-Player sein.

BIBLIOTHEK IN ORDNUNG HALTEN
• Titel, Künstler, BPM und Genre direkt in der Tabelle bearbeiten; Tracks mit 1 bis 5 Sternen bewerten.
• Änderungen landen direkt in deinen Dateien, in Feldern, die verbreitete DJ-Software liest – Bewertungen sowohl als Bewertungs-Tag als auch als Sterne im Kommentar.
• Fehlende Tags aus unordentlichen Dateinamen ergänzen: Download-Zusätze fallen weg, Mix-Versionen werden erkannt, das Benennungsschema jedes Ordners lernt SetCraft aus den schon getaggten Dateien. Auf Wunsch mit Discogs abgeglichen (dafür braucht es ein kostenloses Discogs-Konto). Geschrieben wird nichts ohne deine Durchsicht.
• M3U-Playlists importieren, jede Liste oder Auswahl als M3U8 exportieren.
• Tracks in einen anderen Ordner verschieben oder kopieren oder in den Papierkorb legen, ohne die App zu verlassen.

PRIVAT VON GRUND AUF
SetCraft DJ hat kein Konto, keine Auswertungen, keine Werbung und keine eigenen Server. Deine Musik bleibt, wo sie ist.

SetCraft ist freie Software (GPLv3 oder später); der Quellcode liegt auf GitHub.

This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.
```

## Hinweise für die App-Prüfung (App Review Information → Notes, englisch)

Dasselbe Test-Paket wie bei iOS (GitHub-Pre-Release `appstore-demo-tracks`).

```
SetCraft DJ plays and analyses the user's own audio files. There is no account, no login and no in-app purchase.

To test without your own music:
1. Download and unzip the demo pack (8 synthetic MP3 tracks we generated ourselves, free of third-party rights): https://github.com/synapsetm/SetCraft/releases/download/appstore-demo-tracks/SetCraft-demo-tracks.zip
2. In SetCraft DJ, choose File → "Choose folder…" (Shift-Command-O) and select the unzipped folder. The library lists the tracks with BPM, key and rating.
3. Double-click a track to load it into the player at the top, then press Play. Click the BPM chip next to the waveform to change the tempo; the "global" switch makes it a master tempo for every track.
4. Optional: "Complete tags" in the library toolbar suggests tags from file names and can cross-check them with the public Discogs API. The Discogs check needs the user's own personal access token; without one, the feature works offline from file names and the library.

All analysis runs on the Mac. The only network access is the optional Discogs lookup. The app reads and writes only files and folders the user selects, and remembers them with security-scoped bookmarks.
```
