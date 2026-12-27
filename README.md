# SetCraft

A DJ-oriented music player for **macOS** and **iOS** (iPhone), written in
Swift / SwiftUI. Native, no streaming — your files, your library, your
beat-matched chops.

**iPhone:** [SetCraft DJ on the App Store](https://apps.apple.com/app/id6776962620) (free).
**Mac:** notarized DMG from [GitHub Releases](https://github.com/synapsetm/SetCraft/releases);
the Mac App Store version is in review.

### macOS

| Player & Library | Master tempo |
|:---:|:---:|
| ![macOS — Player & Library](docs/screenshots/mac/main.png) | ![macOS — Master tempo, keys shifted](docs/screenshots/mac/master-tempo.png) |
| **Complete missing tags** | **Track context menu** |
| ![macOS — Complete missing tags](docs/screenshots/mac/complete-tags.png) | ![macOS — Track context menu](docs/screenshots/mac/context-menu.png) |

All screenshots use synthetic demo tracks (`scripts/appstore/make-demo-tracks.py`).

### iOS

| Player | Library | Tempo & key | Complete missing tags | Edit tags |
|:---:|:---:|:---:|:---:|:---:|
| ![iOS — Player](docs/screenshots/ios/player.png) | ![iOS — Library](docs/screenshots/ios/library.png) | ![iOS — Tempo and key](docs/screenshots/ios/tempo-key.png) | ![iOS — Complete missing tags](docs/screenshots/ios/complete-tags.png) | ![iOS — Edit tags](docs/screenshots/ios/edit-tags.png) |

---

## Features

- **Frequency-coloured RGB waveform** (vDSP FFT, additive R = bass, G = mids,
  B = highs; SwiftUI Canvas on iOS, Metal-ready on macOS). It is computed
  block by block alongside the decoder and **grows from left to right while
  you wait**, instead of appearing only when the whole file is done — and
  nothing of the file is ever held in memory as a whole.
- **Tempo control** via `AVAudioUnitVarispeed`: per-track or set globally as
  a "master" value; every newly loaded track snaps to it. There is no
  key-lock — pitch follows speed, like on a turntable.
- **Editable library** (Mac: inline text fields for title, artist, BPM,
  genre, album, label, comment + clickable 5-star rating; iOS: dedicated edit
  sheet). Atomic write-back via TagLib; writes to the currently playing file
  are queued and flushed when the player switches tracks.
- **Tag completion from filenames**, for the untagged half of a collection.
  Four stages, each allowed to overrule the previous one: a filename parser
  (strips download junk like `[320kbps]`, `(WEB)` and site suffixes, brackets
  bare mix versions — `Higher Dimension Original MIx` becomes
  `Higher Dimension (Original Mix)` — and spells out `rmx` → `Remix`); the
  folder's own naming pattern, **learned from the files that already are
  tagged**, which is the only way to tell `Artist - Title` from
  `Title - Artist`; a tagged twin of the same recording elsewhere in the
  library, matched on duration plus file size or parsed name; and finally a
  cross-check against **Discogs**. Multiple artists concatenated by a
  download site (`Luca_Antolini_Andrea_Montorsi`) are split again using names
  already known from the library, and written Beatport-style with `, `.
  Nothing is ever written automatically — a review sheet shows current value,
  proposal, source and confidence per field, every value is editable, and
  every discarded suggestion stays one click away.
- **Discogs is a second opinion, not an authority.** It costs two requests per
  track (search is release-level, the tracklist needs a second call), so the
  default only asks where the offline stages are uncertain; responses are
  cached in SQLite for at most six hours (the Discogs API terms allow no
  longer; expired ones are deleted), and a sliding-window limiter honours the
  60 requests-per-minute budget. Since December 2026 Discogs only answers
  authenticated requests, so this step needs your own free personal access token;
  without one, SetCraft skips Discogs and uses the offline stages. Where the sources disagree, the value derived
  from your files wins — Discogs does not know your bootlegs — except when it
  looks like a spelling fix (`IK N` → `Ikøn`), adds a mix version you lack, or
  resolves swapped artist/title sides. A disagreement never reaches "high"
  confidence and is never pre-selected. Every proposal that used Discogs
  carries a “Data provided by Discogs.” link to its release page.
  *This application uses Discogs’ API but is not affiliated with, sponsored or
  endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.*
- **Automatic BPM and key analysis** (in-house tempo and chroma key
  detectors, both in one decoding pass — see [Licenses](#licenses)) on track open or
  via the menu's "Analyze all" button. BPM octave correction by genre preset
  (Universal / DnB / Psy-Trance / House / HipHop / Disco), plus a ⅔ / 1½
  factor for triplet mis-detections. Re-analyze and manual ×2 / ÷2 / ×1.5 /
  ÷1.5 corrections per track from the context menu / edit sheet.
- **Plays from network sources** — a NAS over SMB or iCloud Drive on iOS,
  mounted network volumes on macOS — without ever reading straight from the
  provider URL. Such a read blocks until the sequential download reaches its
  offset, which the engine renders as silence under a running playhead, with
  no error. Playback therefore runs from a local `PlaybackCache` (the current
  track plus eight prefetched ones), and a once-a-minute one-byte read keeps
  the SMB session from idling out — because reconnecting needs the keychain,
  which a locked iPhone will not hand over. Verified on device: 92 minutes,
  14 tracks, phone locked throughout, no dropout.
- **DJ mixes are left alone.** Anything from 20 minutes up is treated as a
  mix (derived purely from its duration): BPM/key analysis and waveform
  prefetch are skipped, because both say little about a whole set while
  costing minutes of CPU per file. An explicit re-analyze still runs — after
  asking.
- **Delete to the Trash** (macOS context menu, iOS swipe), after
  confirmation. On volumes without a Trash — SMB/NAS shares — a second,
  explicit confirmation offers permanent deletion; nothing is ever deleted
  permanently without it.
- **Camelot key colouring** in the player chip and the library, in the
  colours DJ apps have trained your eyes on (positions 1–12 around the hue
  wheel, minor saturated, major brighter).
- **Drag & drop** (macOS) loads a track into the player immediately and
  promotes its folder to a library source if it wasn't one yet.
- **iCloud Drive aware** (iOS): pick folders straight out of iCloud or any
  Files app source (incl. NAS / SMB shares mounted via the system file
  provider). Non-downloaded files are surfaced as placeholders and the
  download is triggered automatically.
- **M3U / M3U8 playlists** (macOS): import a playlist as a library source —
  the file itself is never modified — and see its tracks in playlist order,
  duplicates included, with missing entries kept in place, greyed out, with
  their original path. Handles UTF-8 and Windows-1252, every line-ending
  style, relative, absolute, `file://` and Windows paths. Entries whose file
  moved are found again by path tail or name, Unicode-normalised for NAS
  shares. Any list — a folder, a playlist, a filtered view or just the
  selection — exports as M3U8 with absolute or relative paths. Verified so
  far: importing a Rekordbox export, and importing SetCraft's export into
  Serato.
- **Tag round-trip that Serato DJ and Rekordbox both honour**: ratings get
  written to both the format's rating field — `POPM` with the
  Windows-Media-Player byte mapping for MP3/AIFF/WAV, `RATING` and
  `FMPS_RATING` for FLAC/M4A — and a star-prefix in the comment field.
  Rekordbox ignores `POPM` but does read the comment. Ratings set in other
  players come in through those fields when the comment has no stars.
- **Network sources that behave** (iOS: a NAS/SMB share mounted in the Files
  app; macOS: a mounted network volume). Playback never reads through the
  file provider: the track is copied into a nine-file cache first, so losing
  the network mid-track can no longer turn into silence under a playhead that
  keeps running. The copy goes in chunks, which is also where the **real**
  progress bar comes from — the file system reports a provider-backed file as
  100 % allocated from the start and tells you nothing. With no network path
  at all the load gives up quickly and says so, instead of spinning for
  minutes; a merely *slow* source is still allowed to take its time.
- **Auto-advance** on both platforms: when a track ends, the next one in the
  currently displayed sort order starts. It stops at the end of the list
  rather than wrapping, and on macOS a multi-selection you made for a bulk tag
  write survives the track change.
- **Localised** (English + German, auto-switch by system language).
  `scripts/check-localization.py` audits both string catalogues against the
  keys the compiler actually extracted — missing translations, mismatched
  placeholders, and the classic trap of the two catalogues drifting apart.
- **Appearance toggle** (System / Light / Dark) on the macOS app via the
  "View" menu (default: Dark). Applied through `NSApp.appearance` so AppKit
  subviews (List, Table, Canvas) follow reliably.
- **Auto-updates** (macOS) via Sparkle 2.x, EdDSA-signed. The appcast itself
  is signed too, and an update is verified before it is unpacked. "Check for
  Updates…" menu plus a daily background poll.
- **Both macOS builds ship together**: `scripts/release-mac.sh` is the only
  way to release on the Mac. It checks that the two targets carry the same
  version and build number (`scripts/bump-mac-build.sh` sets both), uploads
  the App Store build first and then publishes the DMG — from the same
  pushed commit, and re-runnable if one half fails. See
  `docs/DISTRIBUTION.md`.
- **Distribution outside the App Store** (macOS): the DMG half,
  `scripts/release.sh`, produces a Developer-ID-signed, notarized, stapled
  DMG and pushes the Sparkle appcast in one go.
- **Mac App Store build** ("SetCraft DJ"): a second macOS target built from
  the same sources, without Sparkle and without sandbox exceptions — shipped
  as the macOS platform of the same App Store record as the iPhone app.
  `scripts/release-mas.sh` archives, checks the signed `.pkg` (installer
  signature, embedded profile, entitlements, no Sparkle) and uploads it.
- **App Store pipelines** (iOS and macOS): `scripts/release-ios.sh` and
  the App Store half of `release-mac.sh` upload to App Store Connect using an
  ASC API Key.
  `scripts/asc-status.sh` answers "did my build make it?" from the terminal —
  platform, processing state, expiry and whether the build carries an app
  icon, straight from the App Store Connect API.
  `scripts/asc-expire-builds.sh` then expires everything but the newest valid
  build of each platform — never one that is submitted or live — so testers
  cannot install a stale one by accident.
- **About panel** with full license and copyright listings for the bundled
  open-source libraries and a link back to the repo (GPL §6 compliant).

A private project, licensed under **GPLv3 or later** (`LICENSE`) — see
[Licenses](#licenses) for the dependencies.

> **Planning documents:** `CLAUDE.md` (project guardrails), `SPEC.md`
> (full spec and phase plan), `STATUS.md` (rolling log).
> UI sketch: open `docs/mockup-main.html` in a browser.

---

## Prerequisites

| Tool | Purpose | Install |
|---|---|---|
| Xcode (App Store) | App build, `xcodebuild`, `xcodebuild -create-xcframework` | App Store |
| Command-Line Tools | git, clang | `xcode-select --install` |
| Homebrew | build tools | https://brew.sh |
| CMake | build TagLib | `brew install cmake` |

TagLib is **not** pulled via Homebrew. It's built from source as a universal
Apple `.xcframework` and checked into `SetCraftCore/Vendor/` so the build is
reproducible.

---

## Build

### 1) Generate the `.xcframework` (one-off, only when updating TagLib)

```bash
Vendor/TagLib/build-taglib.sh
```

The script downloads the sources, builds for `arm64 + x86_64` (macOS) and
`arm64 + arm64-simulator` (iOS) and drops the `.xcframework` into
`SetCraftCore/Vendor/`. Every download is checked against a pinned SHA-256
before anything is unpacked or built. The `Vendor/*/build/` and `Vendor/*/src/`
directories are gitignored.

The pre-built framework is already in the repo; you only need to run the
script if you bump the TagLib version.

### 2) Build the apps

**macOS** (the DMG app; the App Store build is the scheme `"SetCraft DJ"`):
```bash
xcodebuild -project SetCraft.xcodeproj -scheme SetCraft \
  -destination 'platform=macOS' build
```

**iOS (Simulator):**
```bash
xcodebuild -project SetCraft.xcodeproj -scheme "SetCraft iOS" \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

Or open `SetCraft.xcodeproj` in Xcode and hit Run. The macOS target builds
as a sandboxed app with `readwrite` files-entitlement and security-scoped
bookmarks; iOS uses `UIDocumentPickerViewController` for source folders.

### 3) Tests

```bash
cd SetCraftCore && swift test
```

396 tests, no network access — the Discogs layer is exercised through an
HTTP stub built from real API responses. The tag round-trips write real
AIFF, FLAC, M4A and MP3 files (MP3 via `lame`, skipped if it is missing).
If `xcode-select` points at the Command Line Tools, prefix the command with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` — otherwise
XCTest is not found.

### 4) Localisation check

```bash
python3 scripts/check-localization.py                 # macOS and iOS
python3 scripts/check-localization.py --target ios    # one target only
python3 scripts/check-localization.py --target mas    # the Mac App Store build
```

Build the target(s) first — the script reads the `.stringsdata` the compiler
emits. It exits non-zero on a blocking finding, and also when the build data
is missing or older than the sources, so it never reports a stale state as
clean. Both release scripts run it after the archive and before the export,
so an untranslated string aborts the release before anything is notarised or
uploaded (`SKIP_L10N_CHECK=1` overrides it deliberately).

---

## Architecture (short version)

```
┌────────────────────────────────────────────────────┐
│ App targets                                        │
│  • SetCraft (macOS, SwiftUI + AppKit interop)      │
│  • SetCraft iOS (SwiftUI, sandboxed)               │
└──────────────────────┬─────────────────────────────┘
                       │  imports
┌──────────────────────▼─────────────────────────────┐
│ Swift Package SetCraftCore (platform-agnostic)     │
│  Models • AudioEngine • Analyzer • TrackStore      │
│  Waveform • Library • Persistence (GRDB)           │
└──────────────────────┬─────────────────────────────┘
                       │  Objective-C++ (.mm)
┌──────────────────────▼─────────────────────────────┐
│ SetCraftCoreObjC target                            │
│  SetCraftTagBridge      → TagLib                   │
└──────────────────────┬─────────────────────────────┘
                       │  static lib (binaryTarget)
┌──────────────────────▼─────────────────────────────┐
│ SetCraftCore/Vendor/TagLib.xcframework             │
└────────────────────────────────────────────────────┘
```

The UI only sees the protocols exposed by `SetCraftCore`; the C++
library stays sealed behind the ObjC++ bridge — keeps the iOS port
straightforward. BPM and key detection are SetCraft's own Swift code on
Accelerate (see [Licenses](#licenses)).

---

## Licenses

**SetCraft is licensed under the GNU GPL v3 or later** — full text in
`LICENSE`. The apps contain no third-party GPL code: BPM and key detection
are SetCraft's own (sources below), and the libraries they bundle are under
the MPL, MIT or Boost licences.

| Dependency | Version | License | Linkage | Distribution impact | Compliance artifact |
|---|---|---|---|---|---|
| TagLib | 2.3.2 | MPL 1.1 (alternatively LGPLv2.1) | static, built without the tracker modules (`WITH_MOD=OFF`) | MPL: notice and where TagLib's (unmodified) source is available; two tracker-module files are LGPL-only and are left out, so the whole build is usable under the MPL | `Vendor/TagLib/build-taglib.sh`; full MPL 1.1 text in the About panel (macOS) and About sheet (iOS) |
| utfcpp | 4.1.1 | Boost SL 1.0 | header-only, inside TagLib | permissive, attribution only | About panel |
| GRDB.swift | 7.x | MIT | SwiftPM | permissive, attribution only | About panel |
| Sparkle | 2.10.x | MIT | SwiftPM (macOS only) | permissive, attribution only | About panel |
| AVFoundation, Accelerate, Metal | — | Apple system frameworks | dynamic | system libraries, no obligation | — |

> **iOS distribution.** On 2026-10-02 it was decided that iOS builds stay on
> the author's own devices: back then the apps linked third-party GPL code,
> and Apple's distribution terms clash with GPLv3 §10 (the reason VLC was
> pulled from the App Store in 2011). Since 2026-11-28 the apps contain none,
> so that obstacle is gone. Decided the same day: the iOS app goes to the App
> Store, free and worldwide — preparation in `docs/DISTRIBUTION.md` §8.3;
> version 1.4 (42) was approved on 2026-11-30 ([App Store](https://apps.apple.com/app/id6776962620)). The
> Mac app followed on 2026-11-29 as the second platform of the same record
> ("SetCraft DJ", §10); the notarized DMG with Sparkle stays available.

### Sources for the in-house key detection

`ChromaKeyAnalyzer` (SetCraftCore) is SetCraft's own key detector, specified
in `docs/design/KEY-spec.md`. It implements the method as *published* —
written from the papers, not from the code of existing implementations — and
uses only Accelerate. Both apps use it since 2026-11-27.

| Source | Used for |
|---|---|
| I. Sha'ath (2011): *Estimation of key in digital music recordings*. MSc report, Birkbeck College, University of London | pipeline, direct spectral kernel, default spectral parameters (Table C.8) |
| C. L. Krumhansl (1990): *Cognitive Foundations of Musical Pitch*. Oxford University Press | Krumhansl tone profiles |
| D. Temperley (1999): What's Key for Key? The Krumhansl-Schmuckler Key-Finding Algorithm Reconsidered. *Music Perception* 17(1) | Temperley tone profiles |
| Á. Faraldo, E. Gómez, S. Jordà, P. Herrera (2016): Key Estimation in Electronic Dance Music. ECIR; Á. Faraldo (2017): *Tonality Estimation in Electronic Dance Music*. PhD thesis, Universitat Pompeu Fabra | EDM tone profiles EDMA, EDMM, BRAW (default) and BGATE, taken from the thesis figures |
| P. Knees et al. (2015): Two Data Sets for Tempo Estimation and Key Detection in Electronic Dance Music Annotated from User Corrections. ISMIR; GiantSteps MTG Key dataset; GiantSteps+ EDM Key Dataset (Zenodo, doi:10.5281/zenodo.1095691, CC BY-SA 4.0) | reference annotations for tuning and evaluation; the audio previews are not redistributed |

The octave weights of the default configuration are SetCraft's own, fitted on
the GiantSteps MTG Key set; measurements and method in `docs/research/key-results/`.

### Sources for the in-house tempo detection

`OnsetTempoAnalyzer` (SetCraftCore) is SetCraft's own tempo detector,
specified in `docs/design/BPM-spec.md`. Like the key detector it implements
the method as *published* — written from the papers, not from the code of
existing implementations — and uses only Accelerate. Both apps use it since
2026-11-28.

| Source | Used for |
|---|---|
| G. Tzanetakis, G. Percival (2013): An Effective, Simple Tempo Estimation Method Based on Self-Similarity and Regularity. ICASSP | onset strength signal, generalized autocorrelation, beat histogram, pulse-train scoring, doubling heuristic; default parameters |
| D. P. W. Ellis (2007): Beat Tracking by Dynamic Programming. *Journal of New Music Research* 36(1) | optional beat-tracking refinement (`TempoConfig.Refinement.beatRegression`) |
| P. Knees et al. (2015): Two Data Sets for Tempo Estimation and Key Detection in Electronic Dance Music Annotated from User Corrections. ISMIR; H. Schreiber, M. Müller (2018): A Crowdsourced Experiment for Tempo Estimation of Electronic Dance Music. ISMIR; GiantSteps Tempo dataset | reference annotations (v1 and v2) for tuning and evaluation; the audio previews are not redistributed |

The comb-fit refinement and the drift check are SetCraft's own. The doubling
threshold (90 BPM instead of the paper's 68) was fitted on GiantSteps Tempo
folds 1–7; measurements and method in `docs/research/tempo-results/`.

Copyrights and full license texts of the bundled libraries also live in the
About window (macOS) and under “About SetCraft” (iOS).

### KeyBench (developer tool, not part of the apps)

`KeyBench` is the command-line harness that measures the key and tempo
detectors against public reference data (`docs/research/`). For comparison
it also runs aubio and libKeyFinder, through the separate targets
`GPLBaselinesBridge` and `GPLBaselines`; the `SetCraftCore` product the apps
consume never links them, and KeyBench itself is never distributed.

| Library | Version | License | Build script |
|---|---|---|---|
| aubio | 0.4.9 | GPLv3 | `Vendor/aubio/build-aubio.sh` (needs Python 3.11 — waf doesn't run on 3.12+) |
| libKeyFinder | 2.2.8 (Mixxx fork) | GPLv3 | `Vendor/KeyFinder/build-keyfinder.sh` (needs CMake) |
| FFTW | 3.3.11 | GPLv2+ | built inside the KeyFinder script |

Their pre-built `.xcframework`s are checked into `SetCraftCore/Vendor/`; the
scripts pin each upstream version and verify it by SHA-256. Releases up to
v1.6 still contained aubio and libKeyFinder — their exact sources can be
reproduced from the release tags.
