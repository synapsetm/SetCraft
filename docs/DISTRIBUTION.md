# Distribution — SetCraft

Anleitung, um SetCraft auszuliefern: als notarisiertes,
automatisch-updatebares macOS-DMG **ausserhalb des App Stores** (Abschnitte
1–7), als iOS-App über TestFlight und den App Store (Abschnitt 8) und als
Mac-App im Mac App Store (Abschnitt 10). Das Repo enthält die fertigen
Build-Pfade: `scripts/release-mac.sh` veröffentlicht **beide Mac-Fassungen
zusammen** (ruft `release-mas.sh` und `release.sh`), `scripts/release-ios.sh`
die iPhone-App. Diese Doku erklärt, was du **einmalig** einrichten musst,
bevor die Skripte durchlaufen.

> Voraussetzung: Apple Developer Program-Mitgliedschaft (kostenpflichtig), weil
> nur damit Zertifikate, Notarisierung und TestFlight möglich sind.

### Stand der Einrichtung (2026-11-29)

Alles Folgende ist **erledigt** und für einen Release nicht zu wiederholen.
Neu anlegen nur, wenn etwas abgelaufen ist oder auf einem neuen Mac der private
Schlüssel fehlt.

| Was | Wofür | Abschnitt | Gültig bis |
|---|---|---|---|
| Zertifikat „Developer ID Application" (Sub-CA G2) | Mac-DMG signieren | 1 | 17.09.2031 |
| Notarytool-Profil `AC_SETCRAFT` | Mac-DMG notarisieren | 2 | – |
| Sparkle-EdDSA-Schlüssel (Schlüsselbund) | Auto-Updates signieren | 3 | – |
| Zertifikat „Apple Distribution" + Profil „SetCraft iOS App Store" | iOS: TestFlight und App Store | 8.1 | 18.09.2027 |
| App-Store-Connect-API-Key (`~/.appstoreconnect/`) | iOS-Upload, Status, Ablauf alter Builds | 8 | – |
| Zertifikat „Mac Installer Distribution" | Mac App Store: .pkg signieren | 10.2 | 28.11.2027 |
| Profil „SetCraft DJ Mac App Store" | Mac App Store (App signiert „Apple Distribution") | 10.2 | 18.09.2027 |

Prüfen, welche Signier-Identitäten im Schlüsselbund liegen:

```sh
security find-identity -v -p codesigning
```

Erwartet: „Developer ID Application", „Apple Distribution" und „Apple
Development". **TestFlight und App Store brauchen kein Developer-ID-Zertifikat**
– das ist nur für den Mac ausserhalb des Stores. Das Installer-Zertifikat für
den Mac App Store ist keine Code-Signing-Identität und erscheint erst mit
`security find-identity -v -p basic` (als „3rd Party Mac Developer
Installer").

---

## 1) Developer-ID-Zertifikat erzeugen (nur bei Ablauf oder neuem Mac)

**Vorhanden bis 17.09.2031** (siehe „Stand der Einrichtung"). Nicht vorsorglich
ein zweites anlegen: Gleichnamige Zertifikate lassen `codesign` mit „ambiguous"
abbrechen (unten), und ein Developer-ID-Zertifikat lässt sich nicht selbst
widerrufen.

1. Die Zertifikatsanfrage (CSR) als Datei erzeugen, in der App **Keychain
   Access** (Schlüsselbundverwaltung). Sie liegt in aktuellen macOS-Versionen
   nicht mehr unter Programme → Dienstprogramme, sondern unter
   `/System/Library/CoreServices/Applications/` (geprüft auf macOS 27); am
   schnellsten per Spotlight („Keychain Access"). Dort im Menü **Keychain
   Access → Certificate Assistant → Request a Certificate From a Certificate
   Authority…** (deutsch: *Zertifikatsassistent → Zertifikat einer
   Zertifizierungsinstanz anfordern…*), E-Mail und Namen eintragen, **Saved to
   disk** wählen. Ergebnis: `CertificateSigningRequest.certSigningRequest`. Der
   private Schlüssel bleibt dabei im Login-Schlüsselbund.
2. https://developer.apple.com/account → **Certificates, IDs & Profiles →
   Certificates → +** → „Developer ID Application" → als Intermediary die
   **G2 Sub-CA** wählen (siehe unten) → die CSR-Datei aus Schritt 1 hochladen.
3. Heruntergeladene `.cer` doppelklicken → landet im Login-Keychain.
4. Prüfen mit:
   ```sh
   security find-identity -v -p codesigning
   ```
   Ein Eintrag mit `Developer ID Application: <Name> (D75S77JA58)` muss
   erscheinen.

Optional: für signierte Installer-Pakete (`.pkg`) zusätzlich
„Developer ID Installer". Für DMG-Distribution nicht nötig.

### Sub-CA: zwingend G2

Die ursprüngliche ausstellende Stelle („Developer ID Certification Authority",
`OU=Apple Certification Authority`) **läuft am 1. Februar 2027 ab**, und mit ihr
jedes von ihr ausgestellte Zertifikat — unabhängig davon, wann es erzeugt wurde.
Ausgestellt wird nur noch von **G2** (`OU=G2`, gültig bis 17.09.2031).

**Nimm Schritt 2 oben über das Portal, nicht über Xcode.** Xcodes
*Settings → Accounts → Manage Certificates → + → Developer ID Application*
hat am 2026-10-02 noch ein Zertifikat der **alten** Sub-CA ausgegeben; das fiel
erst beim Nachrechnen des Ablaufdatums auf. Im Portal fragt Apple nach dem
*Developer ID Certificate Intermediary* — dort ausdrücklich **G2 Sub-CA**
wählen.

Nach dem Import prüfen — der Name allein sagt nichts, beide Sub-CAs stellen
gleichnamige Zertifikate aus:

```sh
security find-certificate -c "Developer ID Application: <Name> (D75S77JA58)" -p \
  | openssl x509 -noout -issuer -enddate
```

Erwartet: `OU=G2` und ein Ablauf 2031. `release.sh` prüft das beim Vorflug
selbst und bricht ab, wenn das gewählte Zertifikat von der alten Sub-CA kommt
(bewusst übergehen: `ALLOW_LEGACY_DEVID=1`).

> **Ein Developer-ID-Zertifikat lässt sich nicht selbst widerrufen.** Die API
> antwortet mit `403 — "This certificate can only be revoked by Apple Developer
> Program Support"`, und im Portal fehlt der Knopf aus demselben Grund: ein
> Widerruf träfe sämtliche damit signierte, bereits ausgelieferte Software.
> Ein versehentlich erzeugtes Zertifikat lässt man darum einfach ablaufen und
> löscht es lokal aus dem Keychain (`security delete-identity -Z <SHA-1>`).

### Mehrere gleichnamige Zertifikate

Beim Wechsel der Sub-CA liegen alt und neu gleichzeitig im Keychain, unter
**identischem Namen**. `codesign --sign "<Name>"` bricht dann ab:

```
Developer ID Application: … : ambiguous (matches "…" and "…" in login.keychain-db)
```

`release.sh` löst die Identity deshalb seit 2026-10-02 über den **SHA-1** auf
und wählt das Zertifikat mit dem spätesten Ablaufdatum. Für den Export gilt das
nicht — `ExportOptions.plist` steht auf `signingStyle: automatic`, da wählt
Xcode selbst. Darum prüft das Skript nach dem Export **und** nach dem
DMG-Signieren, mit welchem Zertifikat tatsächlich signiert wurde, und bricht bei
Abweichung ab. Sauberer ist es trotzdem, das alte Zertifikat nach dem Umstieg
lokal zu entfernen.

---

## 2) Notarytool-Keychain-Profil anlegen (einmalig, erledigt)

Notarytool akzeptiert entweder Apple-ID + App-spezifisches Passwort **oder**
einen App-Store-Connect-API-Key. Variante mit App-spezifischem Passwort:

1. https://appleid.apple.com → **Sign-In and Security → App-Specific Passwords**
   → neues Passwort `SetCraft Notary` erzeugen.
2. Profil im Keychain ablegen (passiert einmalig):
   ```sh
   xcrun notarytool store-credentials AC_SETCRAFT \
     --apple-id "deine-apple-id@example.com" \
     --team-id "D75S77JA58" \
     --password "abcd-efgh-ijkl-mnop"
   ```
3. Smoke-Test:
   ```sh
   xcrun notarytool history --keychain-profile AC_SETCRAFT
   ```
   Sollte ohne Fehler eine Liste zurückgeben: direkt nach dem Einrichten leer,
   später mit den bisherigen Einreichungen – pro Mac-Release zwei (das App-ZIP
   und das DMG), Status `Accepted`.

Der Profilname `AC_SETCRAFT` ist im Release-Skript der Default. Anderen Namen
kannst du via `NOTARY_PROFILE=eigener_name ./scripts/release-mac.sh` benutzen
(die Variable reicht durch bis zum DMG-Teil).

---

## 3) Sparkle einrichten (Auto-Update, einmalig, erledigt)

Sparkle erwartet einen **EdDSA-Signaturschlüssel** und einen statisch
gehosteten Appcast.

### 3.1) Schlüsselpaar erzeugen

> **Erledigt – nie einen neuen Schlüssel erzeugen.** Installierte Apps prüfen
> jedes Update gegen den öffentlichen Schlüssel in ihrer Info.plist
> (`SUPublicEDKey`). Ein mit einem neuen Schlüssel signiertes Update lehnen sie
> ab, und alle bestehenden Installationen blieben auf ihrer Version stehen.
> Zur Kontrolle nur anzeigen lassen – muss mit `SUPublicEDKey` übereinstimmen:
> `"$SPARKLE_BIN_DIR/generate_keys" -p`

Einrichtung, wie sie einmalig gelaufen ist:

```sh
# Sparkle wurde via Swift Package eingebunden. Das CLI-Tooling liegt im
# DerivedData-Cache, nachdem Xcode das Paket einmal aufgelöst hat.
# Achtung: der bin-Ordner liegt unter .../artifacts/sparkle/Sparkle/bin —
# also nach 'bin' suchen, nicht nach 'Sparkle'.
SPARKLE_BIN_DIR="$(find ~/Library/Developer/Xcode/DerivedData \
    -type d -name bin -path '*/artifacts/*/Sparkle/bin' 2>/dev/null | head -1)"

# Ohne Cache: einmal `xcodebuild -resolvePackageDependencies` laufen lassen.

"$SPARKLE_BIN_DIR/generate_keys"
```

`generate_keys` legt den **Private-Key automatisch im Login-Keychain** ab
(Sparkle wird ihn beim Signieren wiederfinden) und gibt den Public-Key als
Base64-String auf stdout aus.

### 3.2) Public-Key in `SetCraft/Info.plist` eintragen

```xml
<key>SUPublicEDKey</key>
<string>HIER_DER_AUSGEGEBENE_PUBLIC_KEY</string>
```

### 3.3) Appcast-URL festlegen

`SetCraft/Info.plist` zeigt mit `SUFeedURL` auf den statisch gehosteten Appcast:

```xml
<key>SUFeedURL</key>
<string>https://synapsetm.github.io/SetCraft/appcast.xml</string>
```

Diese URL bedient GitHub Pages aus dem `docs/`-Ordner des Hauptrepos. Aktiviere
Pages einmalig unter *Repo → Settings → Pages → Source: Deploy from a branch →
Branch `main` / `/docs`*.

Die DMG selbst landet **nicht** in `docs/`, sondern als Asset eines
**GitHub-Releases** (`https://github.com/synapsetm/SetCraft/releases/download/<tag>/<dmg>`).

### 3.4) Signierter Feed (seit 2026-10-02)

`SetCraft/Info.plist` setzt zusätzlich zwei Schalter, die **nur zusammen**
funktionieren — ist nur einer gesetzt, bricht Sparkle beim Start mit einem
Fehler ab:

```xml
<key>SURequireSignedFeed</key>
<true/>
<key>SUVerifyUpdateBeforeExtraction</key>
<true/>
```

Jede DMG war schon vorher EdDSA-signiert; ein manipulierter Feed allein konnte
also keinen fremden Code ausliefern. Neu ist, dass der **Appcast selbst**
signiert ist und die Signatur **vor dem Entpacken** geprüft wird — der
Entpacker sieht keine unverifizierten Bytes mehr, und Version, Release Notes
und Mindest-OS im Feed sind authentifiziert statt nur per HTTPS geholt.

Zu tun ist dafür nichts: `generate_appcast` liest `SURequireSignedFeed` aus dem
Bundle im Archiv und hängt die Feed-Signatur selbst an, mit demselben
Keychain-Key wie bei den DMGs. Sie steht als `<!-- sparkle-signatures:`-Block
am Ende von `appcast.xml`; `release.sh` bricht ab, wenn der Block fehlt.

> **`docs/appcast.xml` nie von Hand editieren.** Jede Änderung am Inhalt macht
> die Feed-Signatur ungültig, und der Update-Check schlägt dann bei allen
> Clients fehl. Stattdessen `generate_appcast` erneut laufen lassen.

Alte Installationen ohne diese Keys ignorieren die zusätzliche Signatur, der
Umstieg braucht also keinen Zwischenschritt.
Das Release-Skript erzeugt den Tag, lädt die DMG hoch und schreibt im
`enclosure`-Tag des Appcasts die korrekte Download-URL.

### 3.5) GitHub-CLI authentifizieren

Das Release-Skript benutzt `gh` für Release-Upload und das Pushen des
Appcasts. Einmalig:

```sh
brew install gh        # falls nicht da
gh auth login          # GitHub-Account, Scope 'repo' aktivieren
```

### 3.6) Spätere Updates

Pro Release brauchst du nur Version und Build-Nummer in beiden Mac-Targets
anheben, committen, pushen — und dann beide Fassungen zusammen
veröffentlichen:

```sh
./scripts/bump-mac-build.sh        # nächste Build-Nummer, beide Mac-Targets
git commit -am "chore(mac): build …" && git push
./scripts/release-mac.sh
```

Das Skript erledigt von da an alles automatisch (Build → Notarize → DMG →
GitHub-Release-Upload → Appcast-Generierung → Pages-Commit + Push).

---

## 4) Version bumpen

Vor jedem Release:

- `MARKETING_VERSION` (z. B. `1.3`) und `CURRENT_PROJECT_VERSION` (Buildnummer,
  monoton steigend) in der Xcode-Projektkonfiguration anheben. Im pbxproj steht
  jeder Wert **sechsmal** — Mac (DMG), Mac App Store («SetCraft DJ») und iOS,
  je Debug und Release.
- **Mac-DMG und Mac App Store zählen gemeinsam:** beide Fassungen bauen
  dieselben Quellen und teilen `MARKETING_VERSION` und die Build-Nummer.
  Jeder Mac-Build, der hinausgeht – DMG-Release oder Store-Upload – bekommt
  eine neue Nummer, gesetzt in **beiden** Mac-Targets. Gleiche Nummer heisst
  damit gleicher Stand, auch wenn ein Kanal sie (noch) nicht ausgeliefert hat.
  Stand 2026-11-29: beide Kanäle auf **1.7 (31)**, das DMG veröffentlicht
  (`v1.7-31`), die Store-Fassung eingereicht. Build 30 war nur ein
  Zwischenstand in TestFlight. 31 bringt die Spalte «Time» nach Artist, den
  Player-Kopf beim Quellenwechsel, «Save» beim Beenden und das Rating in
  POPM bzw. RATING/FMPS_RATING.
  Die Configs des Store-Targets erkennt man an
  `INFOPLIST_FILE = "SetCraft/Info-MAS.plist"`.
- **Durchgesetzt von den Skripten (seit 2026-11-29):**
  - `scripts/bump-mac-build.sh [<build> [<version>]]` setzt Build-Nummer und
    Version in allen vier Mac-Konfigurationen zugleich (DMG und Store, je
    Debug und Release). iOS bleibt unberührt; kleinere Nummern lehnt es ab.
  - `scripts/release-mac.sh` ist der einzige Weg für Mac-Releases.
    `release.sh` und `release-mas.sh` brechen ab, wenn man sie direkt
    aufruft.
  - Alle drei prüfen, dass beide Mac-Targets dieselbe Version und
    Build-Nummer tragen (`scripts/mac-release-lib.sh`), und brechen sonst ab.
- **Mac und iOS zählen seit 1.3-16 bewusst getrennt** (Stand 2026-10-02:
  Mac 19, iOS 37), weil iOS-only-Fixes eigene TestFlight-Builds bekommen,
  während für den Mac kein Release ansteht. Anzuheben ist also nur die
  Plattform, die released wird — beim Mac immer beide Targets zusammen. Die iOS-Configs sind die mit
  `PRODUCT_BUNDLE_IDENTIFIER = ch.buehler.beat.SetCraft.iOS`; alternativ
  `BUILD_NUMBER=<n> ./scripts/release-ios.sh`, das überschreibt den Wert.
  `MARKETING_VERSION` bleibt gemeinsam.
- **Nach einer Freigabe braucht jeder weitere Build eine neue
  `MARKETING_VERSION`**, auch wenn er nur nach TestFlight geht: App Store
  Connect nimmt zu einer freigegebenen Version keine Builds mehr an.
  Beispiel: Nach der Freigabe von iOS 1.4.2 (44) ging der Diagnose-Build
  als 1.4.3 (45) hoch (2026-12-13).
- **Alle drei Release-Skripte prüfen die Lokalisierung** — nach dem Archive, vor
  dem Export (`release-mas.sh` mit `--target mas`). Ein fehlender deutscher String bricht ab, bevor etwas
  notarisiert oder hochgeladen wird. Bewusst übergehen: `SKIP_L10N_CHECK=1`.
- Das Skript zieht beide Werte automatisch und benennt das DMG entsprechend
  (`SetCraft-1.1-4.dmg`).
- **Den Versions-Commit vorher pushen.** Der Vorflug-Check in `release.sh`
  bricht bei ungepushten Commits ab — sonst hinge das GitHub-Release an
  einem Stand, den sonst niemand sieht.

---

## 5) Release ausführen

```sh
./scripts/release-mac.sh --check   # Stand je Kanal, ändert nichts
./scripts/release-mac.sh           # was für diese Build-Nummer noch fehlt
```

`release-mac.sh` veröffentlicht beide Mac-Fassungen aus demselben, gepushten
Commit:

1. **Prüfungen:** beide Targets mit derselben Version; die Nummer ist nicht
   kleiner als im Sparkle-Feed oder bei App Store Connect; Arbeitsbaum
   sauber und gepusht; Vorflug des DMG-Teils (`PREFLIGHT_ONLY=1
   release.sh`: Zertifikat, Notarisierung, GitHub, Sparkle-CLI).
2. **App Store** (`release-mas.sh`, §10.3). Zuerst, weil Apples Validierung
   die strengere Hürde ist: Scheitert sie, ist noch nichts veröffentlicht.
3. **DMG** (`release.sh`, unten). Ab hier haben DMG-Nutzer das Update.

Wiederholbar: Was für diese Nummer schon erledigt ist, wird übersprungen.
Der Store gilt als erledigt, wenn App Store Connect den Build kennt oder die
Upload-Marke `build/mas/uploaded-<version>-<build>` vorliegt; das DMG, wenn
GitHub-Release und Feed-Eintrag da sind. Scheitert ein Teil, holt ein zweiter
Lauf nur ihn nach. Ein halbes DMG-Release (Release ohne Feed-Eintrag)
benennt das Skript, statt es zu überfahren. Einreichen bleibt Handarbeit in
App Store Connect.

Der DMG-Teil `release.sh` ruft in dieser Reihenfolge:

1. `xcodebuild archive`
2. `xcodebuild -exportArchive` (Developer-ID, Hardened Runtime)
3. `notarytool submit` für die `.app` (warten) + `stapler staple`
4. `hdiutil create` für das DMG + `codesign`
5. `notarytool submit` für das DMG (warten) + `stapler staple`
6. `gh release create v<version>-<build>` mit der DMG als Asset
7. `generate_appcast --download-url-prefix …` (Sparkle, EdDSA-Signatur aus Keychain)
8. `docs/appcast.xml` aktualisieren, committen, `git push origin <branch>`
9. `spctl --assess` für DMG und App (informativer Selbsttest)

Lokale Outputs unter `build/release/` (gitignored):

```
build/release/
├── SetCraft.xcarchive
├── export/SetCraft.app          ← stapled, kann auch einzeln verschickt werden
└── dist/
    ├── SetCraft-1.0-1.dmg       ← parallel an GitHub-Release hochgeladen
    └── appcast.xml            ← Quelle für docs/appcast.xml
```

Veröffentlicht wird automatisch:
- `docs/appcast.xml` → `https://synapsetm.github.io/SetCraft/appcast.xml`
- DMG → `https://github.com/synapsetm/SetCraft/releases/download/v<version>-<build>/SetCraft-<version>-<build>.dmg`

---

## 6) GPL-Hinweis (Hintergrund)

Bis v1.6 linkten die Apps **aubio** und **libKeyFinder** (GPL). Seit
2026-11-28 sind beide nicht mehr in den Apps (eigene Tempo- und Key-Erkennung;
die beiden Bibliotheken nur noch im Mess-Harness `KeyBench`).

Für die bereits verteilten Versionen gilt die GPL weiter: Solange ihre DMGs
zum Download stehen, muss der zugehörige Quellcode verfügbar bleiben. Das
erfüllt das öffentliche Repo mit den Release-Tags; die `.xcframework`s in
`SetCraftCore/Vendor/` sind aus reproduzierbaren Build-Skripten gebaut, deren
Quelle ebenfalls im Repo liegt. **Repo nicht privat schalten, solange alte
DMGs downloadbar sind** – das würde ausserdem Sparkle brechen (Feed auf
GitHub Pages, DMGs in GitHub Releases).

Ab dem ersten Release ohne aubio/libKeyFinder enthalten die Apps nur noch
TagLib unter MPL 1.1 (gebaut ohne die LGPL-only Tracker-Formate), utfcpp
(Boost) sowie GRDB und Sparkle (MIT). SetCraft selbst steht unter GPLv3+;
den Autor als Urheber bindet das nicht. Details: README → Licenses.

---

## 7) Erstinstallation testen

Nach dem ersten Release auf einem **frischen** Mac (oder einem zweiten
User-Account, der die App noch nie gesehen hat) prüfen:

```sh
# DMG mounten, App in /Applications ziehen, dann:
spctl --assess --type execute --verbose=4 /Applications/SetCraft.app
```

Sollte `accepted, source=Notarized Developer ID` ausgeben. Wenn nicht:
Stapling-Ticket fehlt oder Notarisierung nicht durchgelaufen — Log über
`xcrun notarytool log <submission-id> --keychain-profile AC_SETCRAFT` anfordern.

---

## 8) iOS — TestFlight

Der iOS-Weg läuft **nicht** über GitHub-Release-Assets, sondern über
App Store Connect / TestFlight.

```sh
./scripts/release-ios.sh
```

Das Skript archiviert, exportiert das IPA und lädt per `altool` hoch.
Die Build-Nummer kommt aus dem pbxproj und lässt sich per
`BUILD_NUMBER=… ./scripts/release-ios.sh` überschreiben.

**Credentials** liegen ausserhalb des Repos und werden automatisch gelesen:

| Datei | Inhalt |
|---|---|
| `~/.appstoreconnect/setcraft.env` (0600) | `ASC_API_KEY_ID`, `ASC_API_ISSUER_ID` |
| `~/.appstoreconnect/private_keys/AuthKey_<KEY>.p8` (0600) | der API-Key selbst |

ENV-Variablen überschreiben die Datei, falls nötig.

### 8.1) Distribution-Signatur einrichten (einmalig)

Vor dem ersten Release einmal:

```sh
./scripts/asc-setup-signing.sh
```

Das Skript legt an, was der Export braucht, und überspringt, was schon da ist:

1. ein **Apple-Distribution-Zertifikat** (CSR lokal erzeugt, über die ASC-API
   signiert, als PKCS#12 in den Login-Schlüsselbund importiert),
2. ein **App-Store-Provisioning-Profil** „SetCraft iOS App Store", das genau
   dieses Zertifikat enthält, abgelegt unter
   `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`.

Ist-Zustand ansehen, ohne etwas anzulegen: `./scripts/asc-setup-signing.sh --list`.

Der private Schlüssel liegt in `~/.appstoreconnect/certificates/` (0600).
**Mitsichern** — ohne ihn ist das Zertifikat auf einem neuen Rechner wertlos
und muss neu angelegt werden. Apple erlaubt zwei Distribution-Zertifikate pro
Account; das Skript legt deshalb kein zweites an, sondern bricht ab.

Zertifikat und Profil laufen nach einem Jahr ab (aktuell bis **2027-09-18**).
Danach das Skript erneut laufen lassen.

#### Warum nicht einfach automatisches Signieren?

Weil es reproduzierbar scheitert:

```
error: exportArchive Cloud signing permission error
  You haven't been given access to cloud-managed distribution certificates.
```

Die Ursache ist nicht Sprunghaftigkeit, sondern eine fehlende Identität:
`security find-identity -v -p codesigning` zeigte nur „Apple Development" und
„Developer ID Application" — Letzteres ist der Mac-Weg am Store vorbei und für
iOS nutzlos. Ohne lokale Distribution-Identität weicht `xcodebuild` auf
Cloud-Signing aus, und dafür trägt der ASC-API-Key die falsche Rolle: nötig
wäre Admin oder App Manager.

Interessant dabei: ein **reguläres** Distribution-Zertifikat darf der Key sehr
wohl anlegen — die Rollenprüfung greift nur bei den *cloud-managed*. Deshalb
kommt `asc-setup-signing.sh` ohne Rollenänderung aus.

`ExportOptions-iOS.plist` signiert entsprechend **manuell**
(`signingStyle: manual`, `signingCertificate: Apple Distribution`,
`provisioningProfiles` → „SetCraft iOS App Store"). Damit fragt der Export das
Cloud-Signing gar nicht erst, und der Umweg über den Xcode Organizer entfällt.

Verifiziert am 2026-09-18 mit Build 1.3-16: `** EXPORT SUCCEEDED **`, IPA
signiert mit `Apple Distribution: Beat Buehler (D75S77JA58)`.

### 8.1b) Alte Builds ablaufen lassen

```sh
scripts/asc-expire-builds.sh              # je Plattform alles ausser dem neuesten VALID
scripts/asc-expire-builds.sh --dry-run    # nur zeigen
```

Apple raeumt TestFlight nicht zuverlaessig auf: am 2026-09-20 standen Build 21
und Build 19 gleichzeitig aktiv, waehrend 20 und 18 abgelaufen waren. Wer dann
in TestFlight auf „Installieren" tippt, testet womoeglich einen Stand, dessen
Fehler laengst behoben sind.

**Sicherheitsregeln** (seit 2026-11-29 je Plattform, weil der Datensatz iOS
und macOS mit getrennten Build-Nummern führt — vorher hätte das Skript nur
einen einzigen Build für beide behalten und den Mac-Build in der Prüfung
ablaufen lassen):

- Behalten wird je Plattform der neueste Build mit `processingState ==
  VALID`. Ist der neueste einer Plattform noch in Verarbeitung, bleibt diese
  Plattform unangetastet — sonst gäbe es für die Dauer der Verarbeitung
  nichts Installierbares.
- Ein Build, der an einer App-Store-Version hängt (eingereicht, in Prüfung,
  freigegeben), läuft nie ab.
- Ein abgelaufener TestFlight-Build startet nicht mehr, auch nicht der schon
  installierte. Also: erst `asc-status.sh`, dann `--dry-run`, dann ablaufen
  lassen.

Der schreibende Zugriff laeuft ueber `asc_api_patch` in `scripts/asc-auth.sh`
(vorher konnte der Helfer nur GET).

### 8.2) Was Apple sonst erwartet

- `ITSAppUsesNonExemptEncryption=false` im `SetCraft-iOS-Info.plist` —
  spart den Compliance-Dialog vor jedem Build.
- AppIcon 1024×1024 **ohne** Alpha-Kanal. Der Mac-Icon-Master ist RGBA und
  muss vor der Übernahme auf RGB geflattet werden.
- `CURRENT_PROJECT_VERSION` muss pro Upload eindeutig sein — Apple zählt
  auch abgelehnte Builds mit.

### 8.3) App Store (iOS 1.4 Build 42: eingereicht 2026-11-28, 23:55, freigegeben 2026-11-30; 1.4.1 Build 43 eingereicht und freigegeben 2026-12-06; 1.4.2 Build 44 eingereicht 2026-12-12, freigegeben bis 2026-12-13; 1.4.3 Build 47 eingereicht und freigegeben 2026-12-19; 1.4.4 Build 48 eingereicht 2026-12-27)

Im Store: https://apps.apple.com/app/id6776962620 (Apple-ID 6776962620, ein Datensatz für iOS und macOS).

1.4.1 (43): hochgeladen mit `release-ios.sh`, am 2026-12-06 um 11:49 per API
eingereicht (Submission `71bff9bc-e1ad-4b44-8d65-505fc9772fad`), gleicher
Ablauf wie in §10.4 für macOS 1.7.1. Freigegeben am selben Tag, ohne
Rückfrage (automatische Veröffentlichung).

**Entschieden 2026-11-28 (Autor): gratis, alle Länder.** Vorbereitet ist im
Projekt:

> **Nachtrag 2026-11-29:** iOS 1.4 (42) schreibt das Rating nur als Sterne in
> den Kommentar. POPM bzw. RATING/FMPS_RATING kamen erst danach dazu, die
> iPhone-App bekommt sie mit dem nächsten Build. Bis dahin greift der Satz
> zum «Bewertungs-Tag» in der iOS-Beschreibung vor.

- `SetCraft iOS/PrivacyInfo.xcprivacy`: UserDefaults (`CA92.1`), Datei-
  Zeitstempel freigegebener Musikdateien (`3B52.1`), Laufzeit seit
  Systemstart (`35F9.1`). GRDB bringt sein eigenes Manifest mit, TagLib ruft
  keine meldepflichtigen Funktionen auf. **Nutzt neuer Code eine Funktion aus
  Apples Liste, hier nachziehen.**
- Blatt «Über SetCraft» (•••-Menü der Bibliothek): Link zur
  Datenschutzerklärung (Richtlinie 5.1.1), Quellcode, Lizenzhinweise für
  TagLib, utfcpp, GRDB und der Discogs-Hinweis.
- Datenschutzerklärung `docs/privacy.html`, erreichbar unter
  https://synapsetm.github.io/SetCraft/privacy.html (erst nach dem Push live).
- TagLib ohne Tracker-Formate, damit ganz unter MPL 1.1.
- Discogs-API-Bedingungen (Stand 2025-05-27, umgesetzt 2026-11-28): der
  vorgeschriebene Satz „This application uses Discogs’ API …" im About (Mac
  und iOS) und im README; „Data provided by Discogs." mit Link auf die
  Release-Seite bei jedem Vorschlag, der Discogs genutzt hat; Cache höchstens
  sechs Stunden (`CatalogCachePolicy`). SetCraft nutzt nur CC0-Felder, keine
  Bilder, Marktplatz- oder Nutzerdaten.

- Store-Texte (EN, DE), Stichwörter, Prüfer-Hinweise: `docs/appstore/metadata.md`.
- Demo-Tracks ohne fremde Rechte (für Screenshots und als Test-Paket für die
  Prüfer): `python3 scripts/appstore/make-demo-tracks.py <Ordner>`. Tags und
  Audio passen zusammen, die Analyse der App findet dieselben Werte.

Offen, nur in App Store Connect bzw. beim Autor (im Developer-Portal unter
**Certificates** ist für den App Store nichts zu tun – signiert wird mit
„Apple Distribution" aus 8.1):

- Die App heisst in App Store Connect bereits «SetCraft DJ» (Name reserviert).
- Die Store-Version steht auf 1.0: auf **1.4** ändern, sonst lässt sich der
  Build 1.4 (42) nicht auswählen. Build 42 statt 41 einreichen: Er enthält den
  Fix für veraltete Wiedergabe-Kopien.
- Datenschutz-URL und Support-URL (das Repo genügt) eintragen.
- App-Privacy-Angaben: vermutlich „keine Daten erfasst"; die optionale
  Discogs-Suche (Titel, Künstler, Katalognummer an api.discogs.com) bewusst
  einordnen.
- Screenshots ins Fach „iPhone with Dynamic Island (medium display)"
  (1206×2622) aus `docs/appstore/screenshots/iphone-6.3/`. Das Fach verlangte
  am 2026-11-28 genau diese Grösse, nicht 6.9" (Upload von 1320×2868 abgelehnt:
  „File dimensions are invalid"). „iPhone Duo" nur, falls verlangt (siehe
  `docs/appstore/metadata.md`).
- Beschreibung, Stichwörter, Kategorie (Musik), Copyright.
- Altersfreigabe-Fragebogen, inklusive Social-Media-Fragen (seit 2026-09) und
  Standort/Dating (bis 2027-01-12).
- Hinweis für die Review: Prüfer brauchen eigene Audiodateien (über die
  Dateien-App öffnen).
- Länderauswahl. Für EU-Storefronts den Händlerstatus nach DSA angeben;
  einzelne Länder (z. B. Texas, Brasilien, Australien) haben eigene
  Alters-Regeln. Am einfachsten zuerst nur die Schweiz.
- In der App-Store-Beschreibung Discogs nur beschreibend nennen und den
  Pflichtsatz „This application uses Discogs’ API …" anfügen; die
  Namensrichtlinie von Discogs („Application Name and Description Policy")
  vorher lesen.
- Die App ist iPhone-only, läuft aber im Kompatibilitätsmodus auch auf dem
  iPad, und Prüfer testen manchmal dort: einmal im iPad-Simulator prüfen.

---

## 9) Troubleshooting-Häppchen

- **„… veröffentlicht nur eine der beiden Mac-Fassungen"**: `release.sh` oder
  `release-mas.sh` wurde direkt aufgerufen. Mac-Releases laufen über
  `./scripts/release-mac.sh`. Nur im echten Notfall einzeln:
  `ALLOW_SINGLE_MAC_RELEASE=1 ./scripts/release.sh` — dann muss der andere
  Kanal mit derselben Nummer nachziehen.
- **„Die beiden Mac-Fassungen laufen auseinander"**: Version oder
  Build-Nummer der Targets `SetCraft` und `SetCraft DJ` unterscheiden sich.
  `./scripts/bump-mac-build.sh <build>` gleicht alle vier Konfigurationen an.

- **„xcode-select: error: tool 'xcodebuild' requires Xcode, but active
  developer directory '/Library/Developer/CommandLineTools'"**: Auf diesem Mac
  zeigt `xcode-select` auf die Command Line Tools. Alle drei Release-Skripte
  setzen `DEVELOPER_DIR` seit 2026-11-29 selbst (bei `release.sh` fehlte es,
  der erste Anlauf von 1.7-31 brach daran ab). Einzelne `xcodebuild`-,
  `xcrun`- und `swift test`-Aufrufe brauchen weiter
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` davor.

- **„Keine signierfaehige Developer ID Application-Identity"**: Zertifikat
  nicht im Login-Keychain, nicht verifiziert — oder ohne privaten Schlüssel.
  Letzteres passiert, wenn die `.cer` auf einem anderen Rechner erzeugt wurde
  als der CSR: dann liegt zwar das Zertifikat da, aber keine Identity.
  `security find-identity -v -p codesigning` zeigt nur Identities.
- **`ambiguous (matches … and …)`**: zwei gleichnamige Developer-ID-Zertifikate
  im Keychain, typisch beim Sub-CA-Wechsel. Siehe Abschnitt 1.
- **Notary-Fehler `Invalid signature`**: Sandbox + Hardened Runtime müssen
  beide aktiv sein, und alle eingebetteten Frameworks (auch Sparkle, auch die
  xcframeworks) müssen Developer-ID-signiert sein. `xcodebuild archive`
  übernimmt das normalerweise selbst — falls nicht, hilft ein Cleanbuild
  (`rm -rf build/ ~/Library/Developer/Xcode/DerivedData/SetCraft-*`).
- **Sparkle meint „Update fehlerhaft"**: `SUPublicEDKey` in der installierten
  App passt nicht zum Private-Key, mit dem das DMG signiert wurde. Public-
  Key in `Info.plist` ersetzen und neu releasen.
- **`errSecInternalComponent` beim iOS-`exportArchive`**: Signieren scheitert,
  ohne dass am Code etwas falsch waere. Ursache ist der Schluesselbund-Dialog,
  der nach dem Zugriff auf den privaten Schluessel des Distribution-Zertifikats
  fragt — wird er abgebrochen, scheitert der Export mit genau diesem Code.
  Im Dialog „**Immer erlauben**" waehlen; „Erlauben" beantwortet nur diesen
  einen Lauf und die Rueckfrage kommt beim naechsten Release wieder.
  Hochgeladen wird dabei nichts, die Build-Nummer bleibt frei.
- **Lokalisierungs-Gate meldet „keine .stringsdata gefunden"**: das Skript
  sucht seit 2026-09-19 auch unter `ArchiveIntermediates/`. Kommt die Meldung
  trotzdem, wurde das Target noch nie gebaut oder ein `clean` des anderen
  Targets hat die Daten weggeraeumt — dann einmal bauen und erneut pruefen.
  Der Befund ist bewusst blockierend: „nicht pruefbar" darf nicht als „sauber"
  durchgehen.
- **`generate_appcast`: „Private key for account ed25519 not found in the
  Keychain (-60008)"**: Der Schlüssel ist da (`generate_keys -p` zeigt ihn),
  aber die Schlüsselbund-Abfrage für `generate_appcast` blieb unbeantwortet.
  `release.sh` bricht dann **nach** dem GitHub-Release ab, der Feed fehlt
  (zuletzt bei v1.7-29). Nicht das ganze Skript neu starten, sondern Schritt 8
  von Hand: `generate_appcast --download-url-prefix
  https://github.com/synapsetm/SetCraft/releases/download/v<version>-<build>/
  build/release/dist`, prüfen, dass `build/release/dist/appcast.xml` den
  Block `<!-- sparkle-signatures:` enthält und das DMG auf GitHub gleich gross
  ist, dann nach `docs/appcast.xml` kopieren, committen, pushen. Im Dialog
  „**Immer erlauben**" wählen.
- **„The application can't be opened"** auf einem Test-Mac, der zuvor das
  unsignierte Dev-Build kannte: Quarantäne-Attribut hängt noch dran,
  `xattr -dr com.apple.quarantine /Applications/SetCraft.app` räumt auf.

---

## 10) Mac App Store («SetCraft DJ»)

**Entschieden 2026-11-29 (Autor):** Das DMG mit Sparkle bleibt (Abschnitte
1–7). Zusätzlich kommt die Mac-App in den Mac App Store, als zweite Plattform
der App «SetCraft DJ»: derselbe App-Datensatz wie iOS, dieselbe Bundle-ID
`ch.buehler.beat.SetCraft.iOS` (Universal Purchase). Damit hat die
Store-Fassung eine eigene Identität neben der DMG-App
(`ch.buehler.beat.SetCraft`): eigener Sandbox-Container, eigene Bibliothek,
beide lassen sich nebeneinander installieren. Ein Wechsel vom DMG in den
Store beginnt mit leerer Bibliothek – Ordner neu freigeben.

### 10.1) Das Target «SetCraft DJ»

Gleiche Quellen wie `SetCraft` (synchronisierte Ordner `SetCraft/` und
`Shared/`), gleicher String-Katalog, aber:

| | DMG (`SetCraft`) | App Store (`SetCraft DJ`) |
|---|---|---|
| Bundle-ID | `ch.buehler.beat.SetCraft` | `ch.buehler.beat.SetCraft.iOS` |
| Updates | Sparkle | Mac App Store |
| Berechtigungen | `SetCraft.entitlements`, mit Ausnahmen für `/Volumes/` und Sparkles XPC-Dienste | `SetCraft-MAS.entitlements`: Sandbox, freigegebene Dateien, Bookmarks, Netz – keine Ausnahmen |
| Info.plist | `Info.plist` (mit Sparkle-Schlüsseln) | `Info-MAS.plist` (ohne, dafür `ITSAppUsesNonExemptEncryption`) |
| Kompilierbedingung | – | `MAC_APP_STORE` |

- Hinter `#if !MAC_APP_STORE`: Updater, Menüpunkt «Check for Updates…» und
  Sparkle in den Credits (`SetCraftApp.swift`). `UpdaterController.swift` ist
  vom Store-Target ganz ausgenommen.
- Hinter `#if MAC_APP_STORE`: keine implizite Freigabe von `/Volumes` im
  Playlist-Resolver (`LibraryViewModel.implicitRoots`). Tracks einer M3U auf
  NAS oder USB brauchen in der Store-Fassung den Freigabe-Dialog für ihren
  Ordner, wie Pfade auf der internen Platte. **Neuer Code, der die
  `/Volumes/`-Ausnahme voraussetzt, braucht dieselbe Weiche.**
- `CFBundleDocumentTypes` stehen in beiden Info.plists – bei Änderungen beide
  nachziehen.
- Privacy-Manifest `SetCraft/PrivacyInfo.xcprivacy` gilt für beide Fassungen
  (UserDefaults `CA92.1`; Datei-Zeitstempel `3B52.1` und `DDA9.1` für die
  Spalte «Modified»; Laufzeit `35F9.1`). Datenschutz-Link im About-Fenster und
  im Help-Menü («Privacy Policy»).

### 10.2) Signatur einrichten (einmalig, erledigt 2026-11-29)

```sh
./scripts/asc-setup-signing-mac.sh          # legt an, was fehlt
./scripts/asc-setup-signing-mac.sh --list   # nur den Ist-Zustand zeigen
```

- Die App signiert „Apple Distribution" – dasselbe Zertifikat wie iOS (8.1).
- Das .pkg signiert „Mac Installer Distribution". Apple stellt es als „3rd
  Party Mac Developer Installer: Beat Buehler (…)" aus, und nur unter diesem
  Namen findet es der Export (`ExportOptions-MAS.plist`); der Selektor „Mac
  Installer Distribution" scheitert mit „No certificate … matching".
- Profil „SetCraft DJ Mac App Store" (Typ `MAC_APP_STORE`), an „Apple
  Distribution" gebunden und darum ebenfalls bis 18.09.2027 gültig. Es liegt
  als `.provisionprofile` (nicht `.mobileprovision`) unter
  `~/Library/Developer/Xcode/UserData/Provisioning Profiles/`.
- Schlüssel und Zertifikate unter `~/.appstoreconnect/certificates/`
  mitsichern.

### 10.3) Release

```sh
UPLOAD=0 ./scripts/release-mas.sh   # nur bauen und lokal prüfen
./scripts/release-mac.sh            # veröffentlichen: Store und DMG zusammen (§5)
```

Direkt aufgerufen lädt `release-mas.sh` nicht hoch (Sperre, siehe §4).

Archive → Lokalisierung (`--target mas`) → .pkg-Export → lokale Prüfung
(Installer-Signatur, „Apple Distribution", eingebettetes Profil, Sandbox ohne
temporäre Ausnahmen und ohne `get-task-allow`, kein Sparkle, Bundle-ID,
Build-Nummer, Privacy-Manifest) → `altool --validate-app` → Upload. Danach in
TestFlight auf dem Mac testen und in App Store Connect einreichen. Store-Texte
und Prüfer-Hinweise: `docs/appstore/metadata-mac.md`.
`scripts/asc-status.sh` zeigt iOS- und Mac-Builds mit Plattform.

- altool meldet beim Upload `ERROR: Failed to create URL for
  'CDUploaderStateInfoResumeFilePath'` – harmlos: Es gibt keinen
  abgebrochenen Upload fortzusetzen. Entscheidend ist «UPLOAD SUCCEEDED».
- Der Sandbox-Container der Store-Fassung heisst nicht nach der Bundle-ID,
  sondern `~/Library/Containers/<UUID>/` (neues macOS-Verhalten; im Finder
  erscheint er unter dem App-Namen). Wer nach `ch.buehler.beat.SetCraft.iOS`
  sucht, findet nichts und schliesst fälschlich, die App sei nie gelaufen.

### 10.4) Stand (macOS 1.7 Build 31: eingereicht 2026-11-29, 10:33, freigegeben 2026-12-06; 1.7.1 Build 32 eingereicht und freigegeben 2026-12-06; 1.7.2 Build 33 eingereicht 2026-12-12, freigegeben bis 2026-12-13; 1.7.3 Build 34 eingereicht und freigegeben 2026-12-19; 1.7.4 Build 35 eingereicht 2026-12-27)

Erledigt:

- Plattform **macOS** (1.7) in App Store Connect angelegt. Ohne sie lehnt
  App Store Connect Validierung und Upload ab.
- Klick-Test der Store-Fassung bestanden, auch M3U mit Tracks auf dem NAS:
  16 Einträge als «kein Zugriff» erkannt, nach der Ordner-Freigabe alle
  aufgelöst. Bei «Choose folder…» fragt macOS nichts zusätzlich – der
  Auswahldialog *ist* die Freigabe. Die einmalige Rückfrage der DMG-Fassung
  kommt von deren `/Volumes/`-Ausnahme.
- 1.7 (30) hochgeladen, aber nicht eingereicht: Ihm fehlen die Korrekturen
  aus den Screenshots (Player-Kopf beim Quellenwechsel, «Save» beim Beenden)
  und das Rating in POPM.
- Mac-Screenshots (2880×1800) in `docs/appstore/screenshots/mac/`,
  aufgenommen mit dem TestFlight-Build 30.
- **1.7 (31) hochgeladen und eingereicht**, Texte aus
  `docs/appstore/metadata-mac.md`. Dasselbe 1.7 (31) ist als DMG
  veröffentlicht (`v1.7-31`).
- **1.7 (31) freigegeben 2026-12-06** (Submission
  `edd473e7-7ac0-4516-b9b0-04514523e573`), ohne Rückfrage von Apple;
  automatische Veröffentlichung, Stand `READY_FOR_SALE`.
- Build 30 am 2026-12-06 mit `asc-expire-builds.sh` abgelaufen.
- 1.7.1 (32) über `release-mac.sh` veröffentlicht: DMG `v1.7.1-32` live,
  Store-Build 32 hochgeladen (VALID).

- **1.7.1 (32) eingereicht 2026-12-06, 10:49** (Submission
  `b3513ad2-1587-4d8c-b7db-e8d1b6f2dd40`), ganz über die API: Version
  angelegt (`POST appStoreVersions` mit Build, `AFTER_APPROVAL`), die
  Store-Texte übernimmt Apple aus 1.7, nur `whatsNew` je Sprache gesetzt,
  dann `reviewSubmissions` + `reviewSubmissionItems` + `submitted: true`.
- **1.7.1 (32) freigegeben 2026-12-06**, am selben Tag, ohne Rückfrage;
  automatisch veröffentlicht, Stand `READY_FOR_SALE`.

- **1.7.2 (33) am 2026-12-12 veröffentlicht:** DMG `v1.7.2-33` live,
  Store-Build 33 am selben Tag um 15:08 eingereicht (Submission
  `ed1f9bee-00e8-4bf0-a96a-1b81eec82f1e`), gleicher API-Ablauf wie bei 1.7.1.
  Enthält den M4A-Fix (`a163222`) und Opus-M4A. iOS 1.4.2 (44) zeitgleich
  eingereicht (Submission `317ff4d4-4735-44f9-82a8-7ecf7c628ee1`).
  **Beide freigegeben und im App Store** (gemeldet 2026-12-13).
- **1.7.3 (34) am 2026-12-19 veröffentlicht:** DMG `v1.7.3-34` live,
  Store-Build 34 eingereicht (Submission
  `3f1cb246-ae18-43b7-a22d-e9fb042ae6e2`), gleicher API-Ablauf. iOS 1.4.3 (47)
  zeitgleich eingereicht (Submission `8d9f9f86-0cea-4590-9a74-1c136e3e8a32`).
  **Beide freigegeben und im App Store** (gemeldet 2026-12-19).
- **1.7.4 (35) am 2026-12-27 veröffentlicht:** DMG `v1.7.4-35` live,
  Store-Build 35 eingereicht (Submission
  `11bab526-57a3-474b-adcb-d3199bbf2878`), gleicher API-Ablauf, dazu
  Beschreibung und Prüfhinweise um das nötige Discogs-Konto ergänzt.
  iOS 1.4.4 (48) zeitgleich eingereicht (Submission
  `f008ee10-5a79-4fcb-9091-7981e28d1439`). Freigabe ausstehend.
