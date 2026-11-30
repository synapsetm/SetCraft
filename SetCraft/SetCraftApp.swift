import AppKit
import SwiftUI
import SetCraftCore

@main
struct SetCraftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var player: PlayerViewModel
    @State private var library: LibraryViewModel
    @State private var transport: TransportViewModel
    @State private var waveform: WaveformViewModel

    #if !MAC_APP_STORE
    /// Sparkle-Updater. Lebt über die gesamte App-Lebenszeit, damit
    /// Hintergrund-Checks gemäss `SUScheduledCheckInterval` laufen können.
    /// Nicht in der App-Store-Fassung (Target „SetCraft DJ"): Apple erlaubt
    /// dort keine eigenen Update-Mechanismen.
    @State private var updater = UpdaterController()
    #endif

    @State private var showingDefaultPlayer = false

    init() {
        // Design B6 ist fest dunkel. Appearance VOR der Fenstererzeugung
        // setzen — sonst öffnet das erste Window mit dem System-Schema.
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)

        // SQLite-Datei im macOS-Sandbox-Application-Support.
        let supportDir = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let databaseURL = supportDir.appendingPathComponent("library.sqlite")

        let database: DatabaseService
        do {
            database = try DatabaseService(databaseURL: databaseURL)
        } catch {
            fatalError("Could not open SQLite database: \(error.localizedDescription)")
        }

        // Ein gemeinsamer Waveform-Cache, geteilt zwischen Library (Prefetch
        // beim Analyze-Trigger) und WaveformViewModel (Anzeige des aktiven
        // Tracks). Memory-Cache + DB-Cache landen so an einer Stelle.
        let waveformCache = WaveformCache(database: database)

        let p = PlayerViewModel()
        let lib = LibraryViewModel(
            repository: LibraryRepository(database: database),
            database: database,
            waveformCache: waveformCache
        )
        _player = State(initialValue: p)
        _library = State(initialValue: lib)
        _transport = State(initialValue: TransportViewModel(player: p))
        _waveform = State(initialValue: WaveformViewModel(cache: waveformCache))
        AppDelegate.unsavedQuery = { [weak lib] in lib?.hasUnsavedChanges ?? false }
        // Beim Beenden auch den geladenen Track schreiben: Player anhalten,
        // damit er nichts mehr liest, dann alles, inklusive Geparktem.
        AppDelegate.saveAll = { [weak lib, weak p] in
            p?.player.pause()
            await lib?.saveAllBeforeQuit()
        }
        AppDelegate.runningAnalysesQuery = { [weak lib] in lib?.pendingAnalysisCount ?? 0 }
    }

    var body: some Scene {
        // `Window` statt `WindowGroup`: SetCraft ist eine Ein-Fenster-App —
        // ein Player, eine Library, ein Satz ViewModels. Eine `WindowGroup`
        // legt für jede vom Finder gereichte Datei ein WEITERES Fenster an;
        // `Window` kann per Definition nur eine Instanz haben, das Open-Event
        // landet damit immer im bestehenden Fenster. Dass ⌘W/Fenster-Schliessen
        // hier die App beendet, ist erwünscht (siehe AppDelegate).
        Window("SetCraft", id: "main") {
            ContentView(player: player, library: library, transport: transport, waveform: waveform)
                // Datei-Open-Events kommen NICHT über `.onOpenURL`, sondern
                // über `AppDelegate.application(_:open:)` — sonst öffnet
                // SwiftUI für jede Datei ein zusätzliches Fenster dieser
                // WindowGroup. ContentView registriert dort seinen Handler.
                //
                // Bewusst KEIN `.preferredColorScheme(.dark)` — der SwiftUI-
                // Modifier hinterlässt bei AppKit-Subviews (List, Table, Canvas)
                // hängende Zustände. `NSApp.appearance` (siehe init) plus
                // explizites Setzen am Window ist der robuste Weg.
                .onAppear {
                    for window in NSApplication.shared.windows {
                        window.appearance = NSAppearance(named: .darkAqua)
                    }
                }
                .sheet(isPresented: $showingDefaultPlayer) { DefaultPlayerSheet() }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About SetCraft") {
                    showAboutPanel()
                }
            }
            CommandGroup(after: .appInfo) {
                #if !MAC_APP_STORE
                Button("Check for Updates…") {
                    updater.checkForUpdates()
                }
                .disabled(!updater.canCheckForUpdates)
                #endif

                Button("Set as Default Player…") {
                    showingDefaultPlayer = true
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("Open audio file…") {
                    player.openFile()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Choose folder…") {
                    library.chooseFolder()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Import playlist…") {
                    library.choosePlaylist()
                }
            }
            // Ersetzt „SetCraft Help": ohne Hilfe-Buch zeigte der nur eine
            // Fehlermeldung. Datenschutzerklärung gut auffindbar (Richtlinie 5.1.1).
            CommandGroup(replacing: .help) {
                Button("Privacy Policy") {
                    NSWorkspace.shared.open(Self.privacyPolicyURL)
                }
            }
        }
    }

    static let privacyPolicyURL = URL(string: "https://synapsetm.github.io/SetCraft/privacy.html")!

    /// Eigenes About-Fenster mit Lizenz- und Quell-Hinweisen für die genutzten
    /// Open-Source-Bibliotheken. MPL 1.1 (TagLib), MIT und BSL verlangen
    /// Copyright + Lizenz-Nennung; der GitHub-Link am Ende liefert die Quelle
    /// von SetCraft (GPLv3+) und das Build-Skript für TagLib. TagLib ist ohne
    /// die LGPL-only-Tracker-Module gebaut und damit ganz MPL 1.1; deren
    /// Volltext steht am Ende der Credits. aubio, libKeyFinder und FFTW sind seit 2026-11-28 nicht mehr in
    /// der App, nur noch im Mess-Harness KeyBench.
    private func showAboutPanel() {
        let credits = NSMutableAttributedString()
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.labelColor
        ]
        let headAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 11),
            .foregroundColor: NSColor.labelColor
        ]

        func add(_ s: String, _ attrs: [NSAttributedString.Key: Any] = bodyAttrs) {
            credits.append(NSAttributedString(string: s, attributes: attrs))
        }

        add("SetCraft uses the following open-source libraries:\n\n")

        add("TagLib (Mozilla Public License 1.1)\n", headAttrs)
        add("© Scott Wheeler and the TagLib contributors. Used unmodified under " +
            "the MPL 1.1 (full text below). Source: https://taglib.org and " +
            "https://github.com/taglib/taglib\n\n")

        add("utfcpp (Boost Software License 1.0)\n", headAttrs)
        add("© Nemanja Trifunovic\n\n")

        #if !MAC_APP_STORE
        add("Sparkle (MIT)\n", headAttrs)
        add("© Andy Matuschak and the Sparkle project — https://sparkle-project.org\n\n")
        #endif

        add("GRDB.swift (MIT)\n", headAttrs)
        add("© Gwendal Roué — https://github.com/groue/GRDB.swift\n\n")

        // Wortlaut von den Discogs-API-Bedingungen vorgegeben.
        add("Discogs\n", headAttrs)
        add("\(DiscogsAttribution.apiNotice)\n\n")

        add(
            "SetCraft is free software under the GPLv3 or later. Its complete " +
            "source — including the build script that produced the bundled " +
            "TagLib binary — is available at:\nhttps://github.com/synapsetm/SetCraft\n",
            bodyAttrs
        )

        // App-Store-Richtlinie 5.1.1: Datenschutzerklärung in der App verlinkt.
        add("\nPrivacy policy: ", bodyAttrs)
        var linkAttrs = bodyAttrs
        linkAttrs[.link] = Self.privacyPolicyURL
        add(Self.privacyPolicyURL.absoluteString + "\n", linkAttrs)

        add("\nMozilla Public License 1.1 (TagLib)\n\n", headAttrs)
        add(LicenseTexts.mpl11, bodyAttrs)

        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            NSApplication.AboutPanelOptionKey.credits: credits
        ])
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
