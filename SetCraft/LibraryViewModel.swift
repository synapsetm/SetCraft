import AppKit
import Foundation
import Observation
import SetCraftCore
import OSLog
import UniformTypeIdentifiers

private let sourceLog = Logger(subsystem: "ch.buehler.beat.SetCraft", category: "Sources")
private let playlistLog = Logger(subsystem: "ch.buehler.beat.SetCraft", category: "Playlist")

@Observable
final class LibraryViewModel {
    var tracks: [Track] = []
    /// Verzeichnis der aktiven Quelle — `nil`, wenn eine Einzeldatei-Quelle
    /// gewählt ist. Ordner-Aktionen (Import-Drop, Play-Count-Reset, Refresh
    /// über den Scanner) hängen daran.
    var folderURL: URL?
    /// Datei der aktiven Quelle — `nil` bei Ordner-Quellen. Genau eines von
    /// beiden ist gesetzt, sobald eine Quelle ausgewählt ist.
    var fileURL: URL?

    /// M3U der aktiven Quelle — `nil`, wenn keine Playlist gewählt ist.
    var playlistURL: URL?

    /// Pfad der aktiven Quelle, egal welcher Art — für Anzeige und für die
    /// Frage, ob überhaupt etwas ausgewählt ist.
    var sourceURL: URL? { folderURL ?? fileURL ?? playlistURL }

    var isPlaylistSource: Bool { playlistURL != nil }

    /// Eintrag und Auflösungsstatus jeder Zeile der aktiven Playlist, über
    /// `Track.id`. Leer bei Ordner- und Datei-Quellen.
    private(set) var playlistRows: [Track.ID: PlaylistRow] = [:]

    struct PlaylistRow {
        var entry: PlaylistEntry
        var status: PlaylistEntryStatus
    }

    /// Playlists, für die in dieser Sitzung schon um Freigabe gebeten wurde —
    /// der Dialog kommt genau einmal, nicht bei jedem Auswählen.
    private var accessPromptedPlaylists: Set<String> = []
    var isScanning = false
    /// Name der Quelle, deren Zugriff gerade aufgelöst wird. Bei einem NAS,
    /// das nicht antwortet, dauert das bis zum Timeout des Systems.
    private(set) var connectingSourceName: String?
    /// Quelle, die sich zuletzt nicht öffnen liess. Sie bleibt ausgewählt und
    /// in der Liste; `retryUnreachableSource` versucht es erneut.
    private(set) var unreachableFolderID: String?
    /// Zählt die Quellenwechsel. Kommt ein Auflösen erst zurück, wenn längst
    /// eine andere Quelle gewählt ist, wird sein Ergebnis verworfen.
    private var selectionGeneration = 0
    /// Das laufende Auflösen. Wer den Scan der Quelle abwarten will, muss
    /// zuerst darauf warten: vorher gibt es noch keinen `scanTask`.
    private var connectTask: Task<Void, Never>?
    /// Mehrfachselektion: `Table` braucht ein `Set<Track.ID>` als Binding,
    /// damit Shift-/Cmd-Klick und Drag-Bulkaktionen funktionieren. Einzel-
    /// Track-Operationen (Re-Analyze, Player laden) greifen weiter auf
    /// `selectedTrack` — das liefert den ersten Eintrag der Selektion.
    var selectedTrackIDs: Set<Track.ID> = []
    var lastWriteError: String?
    var lastAnalysisError: String?
    var lastLibraryError: String?

    /// Meldung zu einer abgeschlossenen Aktivität, unten rechts in der
    /// Statuszeile. Ersetzt die Fenster, die nach einem Export kamen, und
    /// meldet, was bisher still passierte (Tag-Write, Analyse). Fehler
    /// stehen weiter in `last…Error` — die bleiben, bis etwas gelingt.
    private(set) var notice: ActivityNotice?
    private var noticeExpiry: Task<Void, Never>?
    /// Titel der Tracks, die die aktuelle Sammel-Meldung umfasst. Gleiche
    /// Ereignisse kurz hintereinander (Tag-Writes einer Mehrfach-Bearbeitung,
    /// Analysen einer Auswahl) werden zu einer Meldung mit Zähler.
    private var noticeTitles: [String] = []

    /// Liste aller persistierten Quellen (Ordner). Wird beim App-Start
    /// aus der DB geladen.
    var folders: [FolderRecord] = []

    /// ID des aktuell angezeigten Ordners. Schaltet beim Wechsel den
    /// `tracks`-Inhalt um. Wird bei jeder Änderung mitgeschrieben, damit der
    /// nächste App-Start wieder dieselbe Quelle öffnet (siehe
    /// `restoreSavedFolders`).
    var selectedFolderID: String? {
        didSet {
            guard selectedFolderID != oldValue else { return }
            LastSelectedSource.id = selectedFolderID
        }
    }

    /// Aktuell aktive Sortierreihenfolge. Default: Titel A→Z. Mehrere
    /// Comparators sind möglich (z. B. Artist → Album → Titel).
    /// `tracks` wird **nicht** automatisch nachgezogen, wenn sich ein Tag
    /// ändert — sonst springt der gerade editierte Eintrag aus dem Sichtfeld.
    /// Re-Sort passiert nur bei expliziten Anlässen: Spalten-Klick (siehe
    /// `LibraryView.onChange(sortOrder)`), `refresh()`-Button und nach
    /// einem abgeschlossenen Scan (`applySortOrder` am Ende von `scan`).
    var sortOrder: [KeyPathComparator<Track>] = [
        KeyPathComparator(\Track.title, order: .forward)
    ]

    /// Wiedergabezustand für die Anzeige klingender Tonarten. Wird vom
    /// `ContentView` aus dem `TransportViewModel` gespiegelt. Reiner
    /// Anzeige-Zustand — er beeinflusst nie, was in die Datei geschrieben
    /// wird (siehe Pflichtregel in `CLAUDE.md`).
    var soundingContext: SoundingContext = .none {
        didSet {
            guard soundingContext != oldValue, isSortingByKey else { return }
            applySortOrder()
        }
    }

    /// `true`, wenn aktuell nach der Key-Spalte sortiert wird.
    private var isSortingByKey: Bool {
        sortOrder.first?.keyPath == \Track.keySortable
    }

    /// Re-sortiert `tracks` in-place mit der aktuellen `sortOrder`. Wird
    /// vom Refresh-Button, beim Wechsel der Sortierspalte und am Ende
    /// eines Scans aufgerufen.
    ///
    /// Sonderfall Key-Spalte: ist ein Master-Tempo gesetzt, sind die Tonarten
    /// verschoben und es wird nach dem **klingenden** Key sortiert.
    /// `KeyPathComparator` kann das nicht abbilden, weil der Wert vom
    /// Wiedergabezustand abhängt und nicht am `Track` hängt.
    func applySortOrder() {
        guard isSortingByKey, soundingContext.isActive,
              let order = sortOrder.first?.order
        else {
            tracks.sort(using: sortOrder)
            return
        }
        let context = soundingContext
        tracks.sort { lhs, rhs in
            let l = lhs.keySortValue(in: context)
            let r = rhs.keySortValue(in: context)
            if l != r {
                return order == .forward ? l < r : l > r
            }
            // Gleicher klingender Key → stabile Zweitsortierung nach Titel,
            // damit die Liste bei Tempoänderungen nicht zufällig umspringt.
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
    }

    /// IDs der Tracks mit Änderungen, die noch nicht auf der Platte sind.
    /// Erst nach erfolgreichem `save` wird die ID hier wieder entfernt.
    var unsavedTrackIDs: Set<Track.ID> = []

    /// Fragt der Beenden-Dialog ab. Geparkte Writes zählen mit: Analyse-
    /// Ergebnisse für den spielenden Track stehen nur dort, nicht in
    /// `unsavedTrackIDs` — ohne sie kam beim Beenden gar kein Dialog, und die
    /// Werte waren still verloren.
    var hasUnsavedChanges: Bool { !unsavedTrackIDs.isEmpty || !orphanedSaves.isEmpty }

    /// URLs, deren Analyse gerade läuft oder eingeplant ist.
    ///
    /// Bewusst über die URL statt über `Track.id`: die ID wird bei jedem Scan
    /// neu vergeben. Über die ID würde ein Wechsel weg und wieder zurück
    /// dieselbe Datei ein zweites Mal in die Queue stellen, und die Spinner in
    /// der Tabelle blieben aus, weil die neu gescannte Zeile die alte ID nicht
    /// kennt.
    private(set) var analysesInFlight: Set<URL> = []

    /// Läuft für diesen Track gerade eine Analyse? Steuert die Spinner in der
    /// BPM- und der Key-Spalte.
    func isAnalyzing(_ track: Track) -> Bool {
        analysesInFlight.contains(track.url)
    }

    /// Wahl des erwarteten BPM-Bereichs für die Oktav-Korrektur.
    var bpmPreset: BPMRangePreset = .universal

    var pendingAnalysisCount: Int { analysesInFlight.count }

    /// Wie viele Tracks des **aktuellen Ordners** der Analyse noch offenstehen
    /// — die Zahl hinter „Analyze missing". Zwei Ausnahmen:
    ///
    /// - DJ-Mixes zählen nicht mit; sie werden bewusst übersprungen, also darf
    ///   der Knopf sie auch nicht versprechen.
    /// - Bereits eingeplante Tracks zählen nicht mit. Sonst stünde nach dem
    ///   Klick weiter dieselbe Zahl da, obwohl alles schon läuft, und der
    ///   Knopf lüde zum wirkungslosen Nachklicken ein. Wie viel gerade
    ///   gerechnet wird, sagt `pendingAnalysisCount` in der Statuszeile.
    /// - Bezieht sich wie `analyzeAllMissing` auf die gefilterte Liste.
    var missingAnalysisCount: Int {
        let inFlight = analysesInFlight
        return visibleTracks.lazy.filter {
            !self.isUnavailable($0)
                && !$0.isLikelyDJMix
                && ($0.bpm == nil || $0.key == nil)
                && !inFlight.contains($0.url)
        }.count
    }

    /// Wird nach jeder abgeschlossenen Analyse mit dem aktualisierten Track
    /// gerufen. ContentView verdrahtet das so, dass der PlayerViewModel
    /// seine originalBPM/originalKey nachzieht, wenn der Analysetrack gerade
    /// geladen ist — sonst zeigen die Player-Chips weiter "—".
    var onTrackAnalyzed: ((Track) -> Void)?

    private let repository: LibraryRepository
    private let database: DatabaseService
    private let analyzer = AnalysisCoordinator()
    private let waveformCache: WaveformCache
    private var scanTask: Task<Void, Never>?
    private var restoreTask: Task<Void, Never>?
    private var pendingSaves: [Track.ID: Task<Void, Never>] = [:]
    private var waveformPrefetchInflight: Set<URL> = []
    private var waveformPrefetchQueue: [URL] = []
    private var waveformPrefetchQueued: Set<URL> = []

    /// Wie viele Waveform-Prefetches gleichzeitig laufen dürfen. Jeder
    /// Prefetch öffnet einen AVAssetReader/AVAudioFile; ohne Limit sättigt
    /// der Scan eines Library-Ordners den MediaToolbox-Decoder-Pool und
    /// alle Worker bleiben in `copyNextSampleBuffer` auf einem internen
    /// Semaphor hängen.
    private static let maxConcurrentPrefetches = 3

    /// Hält den Security-Scoped Zugriff auf die aktive Quelle offen und zählt
    /// die laufenden Zugriffe mit. Beim Quellenwechsel wird der alte Scope nur
    /// abgemeldet — geschlossen wird er erst, wenn die letzte noch laufende
    /// Analyse bzw. der letzte Tag-Write sein Token zurückgibt. Ohne diese
    /// Zählung verliert ein Schreibvorgang mitten in der Operation den
    /// Dateizugriff (EPERM beim Rename, siehe `SecurityScope`).
    private let scopes = SecurityScopeRegistry()

    init(
        repository: LibraryRepository,
        database: DatabaseService,
        waveformCache: WaveformCache
    ) {
        self.repository = repository
        self.database = database
        self.waveformCache = waveformCache
    }

    deinit {
        scopes.releaseAll()
    }

    /// Tracks, deren Schreibvorgang abgelehnt wurde, weil die Datei im Player
    /// aktiv ist. Werden automatisch nachgeholt, sobald `setActiveTrack` auf
    /// eine andere URL wechselt.
    private var blockedByActivePlayer: Set<Track.ID> = []
    private var previousActiveURL: URL?

    /// Hält den Scope der Quelle des geladenen Tracks offen, solange er im
    /// Player ist. Ohne das schliesst ein Quellenwechsel den Zugriff, und ein
    /// Rating aus dem Player-Kopf liesse sich nach dem Entladen nicht mehr
    /// schreiben.
    private var activeTrackToken: SecurityScope.Token?

    /// Letzter Stand des geladenen Tracks aus der Liste. Der Player-Kopf
    /// braucht Titel, Artist und Rating auch dann, wenn gerade eine andere
    /// Quelle angezeigt wird — sonst zeigte er nach jedem Quellenwechsel den
    /// Dateinamen, «Unknown artist» und gesperrte Sterne (2026-11-29).
    private(set) var loadedTrackSnapshot: Track?

    /// Wo die Datei des geladenen Tracks jetzt liegt, falls sie während der
    /// Wiedergabe verschoben wurde. Der Player hält sie offen und kennt nur die
    /// Adresse von beim Laden (`previousActiveURL`) — Edits aus dem
    /// Player-Kopf und geparkte Writes müssen aber an den neuen Ort. Gilt nur
    /// für den geladenen Track und fällt beim nächsten Track-Wechsel weg.
    private var loadedTrackRelocation: URL?

    /// Die Adresse, unter der die Datei an `url` jetzt liegt. Nur für den
    /// geladenen Track nach einem Verschieben verschieden von `url`.
    private func currentLocation(of url: URL) -> URL {
        if url == previousActiveURL, let moved = loadedTrackRelocation { return moved }
        return url
    }

    /// Geparkte Schreibvorgänge für Dateien, die gerade im Player laufen —
    /// über die URL gehalten, weil die Scan-ID nach einem Quellenwechsel
    /// nicht mehr in `tracks` steht. Zwei Herkünfte:
    /// - Analyse-Ergebnisse für Tracks, die schon beim Ergebnis nicht mehr
    ///   in der Liste standen (`persistOrphanedAnalysis`),
    /// - Edits aus `performSave`, die am Player-Guard hängen blieben. Ohne
    ///   diese Kopie ging ein Rating auf den spielenden Track verloren, wenn
    ///   der Nutzer danach die Quelle wechselte (2026-11-21).
    ///
    /// Das Token hält den Scope der Quelle offen, bis geschrieben ist —
    /// sonst wäre er nach dem Wechsel womöglich schon zu.
    private var orphanedSaves: [URL: ParkedSave] = [:]

    private struct ParkedSave {
        var track: Track
        var token: SecurityScope.Token?
    }

    private func park(_ track: Track) {
        let url = track.url
        // Bestehendes Token weiterverwenden: ein frisches liefert `nil`,
        // wenn die Quelle inzwischen gewechselt hat.
        let token = orphanedSaves[url]?.token ?? scopes.token(for: url)
        orphanedSaves[url] = ParkedSave(track: track, token: token)
    }

    /// Frisch geladene Zeile mit dem Stand eines geparkten Writes für dieselbe
    /// Datei. Ohne das zeigte ein Wechsel weg und zurück das alte Rating: der
    /// Write wartet noch auf den Player, Cache und Datei kennen den neuen
    /// Wert also nicht (2026-11-21). Der geparkte Write wird auf die neue
    /// Zeile umgehängt, damit ihr «ungespeichert»-Punkt nach dem Schreiben
    /// verschwindet.
    private func adoptParked(_ loaded: Track) -> Track {
        guard let parked = orphanedSaves[loaded.url] else { return loaded }
        let merged = parked.track.reassigned(to: loaded)
        unsavedTrackIDs.remove(parked.track.id)
        blockedByActivePlayer.remove(parked.track.id)
        unsavedTrackIDs.insert(merged.id)
        orphanedSaves[loaded.url] = ParkedSave(track: merged, token: parked.token)
        return merged
    }

    /// Entfernt die geparkte Kopie, wenn sie zu genau diesem Track gehört —
    /// ein Analyse-Ergebnis für dieselbe Datei (andere ID) bleibt stehen.
    private func unpark(_ track: Track) {
        guard let parked = orphanedSaves[track.url], parked.track.id == track.id else { return }
        parked.token?.release()
        orphanedSaves.removeValue(forKey: track.url)
    }

    /// Debounce-Fenster für Inline-Edits: spätestens danach landet das letzte
    /// Setzen auf der Platte. Kürzere Eingaben kollabieren in einen Schreibvorgang.
    private let saveDebounce: Duration = .milliseconds(600)

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.title = String(localized: "Choose music folder")
        if panel.runModal() == .OK, let url = panel.url {
            persistAndScan(url)
        }
    }

    // MARK: - Playlist-Quellen (M3U)

    /// `true` für Playlist-Zeilen ohne ladbare Datei (fehlt, kein Zugriff,
    /// mehrdeutig, Netz-Eintrag). Auf solche Zeilen wird nie geschrieben,
    /// sie werden weder analysiert noch gespielt.
    func isUnavailable(_ track: Track) -> Bool {
        guard let row = playlistRows[track.id] else { return false }
        return row.status.fileURL == nil
    }

    func playlistStatus(for track: Track) -> PlaylistEntryStatus? {
        playlistRows[track.id]?.status
    }

    /// Pfadzeile aus der M3U, für den Tooltip fehlender Einträge.
    func playlistEntryLine(for track: Track) -> String? {
        playlistRows[track.id]?.entry.rawLine
    }

    /// Zahlen für die Statuszeile: fehlende Einträge (inkl. mehrdeutiger und
    /// Netz-Einträge) und Einträge ohne Zugriff.
    var playlistMissingCount: Int {
        playlistRows.values.lazy.filter {
            switch $0.status {
            case .missing, .ambiguous, .unsupported: return true
            default: return false
            }
        }.count
    }

    var playlistNoAccessCount: Int {
        playlistRows.values.lazy.filter {
            if case .noAccess = $0.status { return true }
            return false
        }.count
    }

    /// Räumt den Playlist-Zustand ab, wenn eine Ordner- oder Datei-Quelle
    /// geladen wird. Steht die Sortierung noch auf «#», zurück auf Titel —
    /// ausserhalb einer Playlist hat die Spalte keine Werte.
    private func leavePlaylist() {
        playlistURL = nil
        playlistRows = [:]
        if sortOrder.first?.keyPath == \Track.playlistIndexSortable {
            sortOrder = [KeyPathComparator(\Track.title, order: .forward)]
        }
    }

    /// Steht dieselbe Datei mehrfach in der Playlist, bekommen alle Zeilen
    /// den neuen Stand. Sonst schriebe ein späterer Edit an einer veralteten
    /// Zeile zum Beispiel das alte Rating zurück in die Datei.
    private func mirrorToDuplicates(_ track: Track) {
        guard isPlaylistSource else { return }
        for i in tracks.indices where tracks[i].url == track.url && tracks[i].id != track.id {
            guard !isUnavailable(tracks[i]) else { continue }
            tracks[i] = track.reassigned(to: tracks[i])
        }
    }

    func choosePlaylist() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType.m3uPlaylist]
            + ["m3u", "m3u8"].compactMap { UTType(filenameExtension: $0) }
        panel.title = String(localized: "Import playlist")
        if panel.runModal() == .OK, let url = panel.url {
            importPlaylist(url)
        }
    }

    /// Doppelklick auf eine M3U im Finder (SetCraft als Standard-App).
    /// Wie bei Audiodateien erst die gespeicherten Quellen laden — sonst
    /// legte der Kaltstart eine schon bekannte Playlist doppelt an.
    func handleExternallyOpenedPlaylist(_ url: URL) async {
        restoreSavedFolders()
        await restoreTask?.value
        importPlaylist(url.standardizedFileURL)
    }

    /// Nimmt die M3U als Quelle auf. Ist sie schon da, wird nur umgeschaltet.
    /// Das Bookmark auf die Datei reicht, um sie nach einem Neustart wieder zu
    /// lesen; die Musik selbst kommt über die Ordnerquellen.
    private func importPlaylist(_ url: URL) {
        let path = url.standardizedFileURL.path
        if let existing = folders.first(where: { $0.kind == .playlist && $0.url == path }) {
            Task { await selectFolder(id: existing.id) }
            return
        }
        guard let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else {
            lastLibraryError = String(localized: "Could not add ‘\(url.lastPathComponent)’ to the library.")
            return
        }
        let record = FolderRecord(
            url: url,
            name: url.deletingPathExtension().lastPathComponent,
            bookmarkData: bookmark,
            kind: .playlist
        )
        folders.append(record)
        Task { [database] in
            try? await database.saveFolder(record)
        }
        // Panel-URLs sind ohne Scope zugreifbar — siehe `persistFileSource`.
        scopes.activate(url, requireScope: false)
        selectedFolderID = record.id
        lastLibraryError = nil
        loadPlaylist(id: record.id, url: url)
    }

    /// Liest die Playlist, löst die Einträge auf und füllt `tracks` in
    /// Playlist-Reihenfolge. Der Scope der M3U ist zu diesem Zeitpunkt
    /// bereits aktiv; die Ordnerquellen kommen als Begleit-Scopes dazu.
    ///
    /// Zwei Durchläufe: der erste mit den Pfaden aus dem Track-Cache als
    /// Relink-Kandidaten (billig), der zweite nur, wenn danach noch etwas
    /// fehlt — dann mit dem Listing aller Ordnerquellen, das auf einem NAS
    /// Sekunden kosten kann.
    func loadPlaylist(id: String, url: URL) {
        supersedeSelection()
        scanTask?.cancel()
        cancelPendingWaveformPrefetches()
        let previouslySelected = Set(
            tracks.filter { selectedTrackIDs.contains($0.id) }.map(\.url.standardizedFileURL)
        )
        let wasSamePlaylist = playlistURL == url
        folderURL = nil
        fileURL = nil
        playlistURL = url
        playlistRows = [:]
        tracks = []
        isScanning = true
        if !wasSamePlaylist {
            sortOrder = [KeyPathComparator(\Track.playlistIndexSortable, order: .forward)]
        }

        scopes.retireCompanions()
        let sources = folders.filter { $0.kind != .playlist }
        scanTask = Task { [weak self, database, repository] in
            let bookmarkURLs = await PlaylistResolver.resolveBookmarks(sources.map(\.bookmark_data))
            guard let self, !Task.isCancelled else { return }
            // DMG-Fassung: `/Volumes/` ist per Entitlement freigegeben (siehe
            // `SetCraft.entitlements`) — Tracks auf NAS und USB brauchen
            // keinen Ordner-Dialog. Nur für Pfade ausserhalb bleibt er.
            // App-Store-Fassung: ohne diese Ausnahme. `/Volumes` darf dann
            // nicht als freigegeben gelten, sonst meldet der Resolver solche
            // Tracks als fehlend statt «kein Zugriff», und der Freigabe-Dialog
            // erscheint nie.
            var roots: [URL] = Self.implicitRoots
            var folderRoots: [URL] = []
            for (record, resolved) in zip(sources, bookmarkURLs) {
                guard let resolved, self.scopes.addCompanion(resolved) else { continue }
                roots.append(resolved)
                if record.kind == .folder { folderRoots.append(resolved) }
            }

            let links = (try? await database.playlistLinks(playlistID: id)) ?? [:]
            let cachedPaths = (try? await database.cachedTrackPaths()) ?? []
            let cachedFiles = cachedPaths.map { URL(fileURLWithPath: $0) }
            var context = PlaylistResolver.Context(
                grantedRoots: roots,
                relinkIndex: RelinkIndex(files: cachedFiles),
                storedLinks: links
            )

            var resolved: [ResolvedPlaylistEntry]
            do {
                resolved = try await PlaylistResolver.load(playlistAt: url, context: context)
            } catch {
                guard !Task.isCancelled else { return }
                self.lastLibraryError = String(
                    localized: "Could not read playlist ‘\(url.lastPathComponent)’: \(error.localizedDescription)"
                )
                self.isScanning = false
                return
            }

            let stillOpen = resolved.contains {
                switch $0.status {
                case .missing, .ambiguous: return true
                default: return false
                }
            }
            if stillOpen, !folderRoots.isEmpty, !Task.isCancelled {
                let listed = await PlaylistResolver.collectAudioFiles(in: folderRoots)
                context.relinkIndex = RelinkIndex(files: cachedFiles + listed)
                resolved = await PlaylistResolver.resolve(resolved.map(\.entry), context: context)
            }

            // Verteilung ins Log: daran lässt sich ablesen, ob die Sandbox für
            // Pfade ausserhalb der Quellen EPERM (→ noAccess) oder ENOENT
            // (→ missing) meldet.
            let summary = Dictionary(grouping: resolved, by: { Self.statusName($0.status) })
                .map { "\($0.key)=\($0.value.count)" }.sorted().joined(separator: " ")
            playlistLog.notice("Loaded \(url.lastPathComponent, privacy: .public): \(summary, privacy: .public), roots=\(roots.count)")

            for item in resolved {
                if Task.isCancelled { break }
                var track: Track
                if let file = item.status.fileURL {
                    track = await repository.loadTrack(url: file) ?? Self.placeholderTrack(for: item.entry, url: file)
                } else {
                    track = Self.placeholderTrack(for: item.entry, url: nil)
                }
                if Task.isCancelled { break }
                track.playlistIndex = item.entry.index
                track = self.adoptParked(track)
                self.playlistRows[track.id] = PlaylistRow(entry: item.entry, status: item.status)
                self.tracks.append(track)
                self.prefetchWaveform(track)
            }
            guard !Task.isCancelled else { return }
            self.isScanning = false
            self.applySortOrder()
            if !previouslySelected.isEmpty {
                self.selectedTrackIDs = Set(
                    self.tracks.filter { previouslySelected.contains($0.url.standardizedFileURL) }.map(\.id)
                )
            }
            self.requestAccessIfNeeded(playlistID: id, resolved: resolved)
        }
    }

    /// Ohne Ordner-Dialog freigegeben: in der DMG-Fassung `/Volumes` per
    /// Sandbox-Ausnahme (`SetCraft.entitlements`), im App Store nichts.
    #if MAC_APP_STORE
    private static let implicitRoots: [URL] = []
    #else
    private static let implicitRoots = [URL(fileURLWithPath: "/Volumes", isDirectory: true)]
    #endif

    private static func statusName(_ status: PlaylistEntryStatus) -> String {
        switch status {
        case .resolved:    return "resolved"
        case .relinked:    return "relinked"
        case .noAccess:    return "noAccess"
        case .ambiguous:   return "ambiguous"
        case .missing:     return "missing"
        case .unsupported: return "unsupported"
        }
    }

    /// Zeile für einen Eintrag ohne lesbaren Tag: Artist und Titel aus
    /// `#EXTINF`, sonst der Dateiname.
    private static func placeholderTrack(for entry: PlaylistEntry, url: URL?) -> Track {
        let fallbackURL: URL
        switch entry.location {
        case .local(let local):     fallbackURL = local
        case .foreign(let path):    fallbackURL = URL(fileURLWithPath: path)
        case .remote(let remote):   fallbackURL = remote
        }
        let target = url ?? fallbackURL
        return Track(
            url: target,
            title: entry.extTitle ?? target.deletingPathExtension().lastPathComponent,
            artist: entry.extArtist ?? "",
            durationSeconds: TimeInterval(entry.extDuration ?? 0)
        )
    }

    /// Bittet einmal pro Sitzung und Playlist um Zugriff auf den kleinsten
    /// Ordner, der alle Einträge ohne Zugriff enthält. Die Freigabe wird wie
    /// «Add folder…» als Ordnerquelle gespeichert, danach wird neu aufgelöst.
    private func requestAccessIfNeeded(playlistID: String, resolved: [ResolvedPlaylistEntry]) {
        guard resolved.contains(where: { if case .noAccess = $0.status { return true }; return false }),
              !accessPromptedPlaylists.contains(playlistID)
        else { return }
        accessPromptedPlaylists.insert(playlistID)
        requestPlaylistAccess()
    }

    /// Fragt nach Zugriff auf die Tracks der aktiven Playlist, die ausserhalb
    /// der Quellen liegen. Automatisch einmal nach dem Laden, danach über den
    /// Knopf in der Statuszeile — wer den Dialog abgelehnt hat, braucht einen
    /// Weg zurück, ohne die App neu zu starten.
    ///
    /// Die Freigabe wird wie «Add folder…» als Ordnerquelle gespeichert. Neu
    /// aufgelöst werden danach nur die Zeilen ohne Datei, an Ort und Stelle —
    /// Auswahl, Scrollposition und laufende Wiedergabe bleiben unberührt.
    func requestPlaylistAccess() {
        let denied = tracks.compactMap { track -> URL? in
            if case .noAccess(let url) = playlistRows[track.id]?.status { return url }
            return nil
        }
        guard !denied.isEmpty,
              let playlistID = selectedFolderID,
              let record = folders.first(where: { $0.id == playlistID && $0.kind == .playlist })
        else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = PlaylistResolver.commonAncestor(of: denied)
        panel.message = String(
            localized: "“\(record.name)” contains \(denied.count) tracks outside your sources. Allow access to their folder so SetCraft can load them."
        )
        panel.prompt = String(localized: "Allow Access")
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        if !folders.contains(where: { $0.kind == .folder && $0.url == folder.standardizedFileURL.path }),
           let bookmark = try? folder.bookmarkData(
               options: .withSecurityScope,
               includingResourceValuesForKeys: nil,
               relativeTo: nil
           ) {
            let source = FolderRecord(url: folder, name: folder.lastPathComponent, bookmarkData: bookmark)
            folders.append(source)
            Task { [database] in
                try? await database.saveFolder(source)
            }
        }
        // Panel-URLs sind ohne Scope zugreifbar. Beim nächsten vollen Laden
        // kommt der Ordner regulär über sein Bookmark dazu.
        scopes.addCompanion(folder, requireScope: false)
        resolveUnavailableRows(playlistID: playlistID, newFolder: folder)
    }

    /// Löst nur die Zeilen ohne Datei erneut auf und ersetzt sie in `tracks`
    /// an derselben Stelle und mit derselben ID. Der freigegebene Ordner
    /// dient zusätzlich als Relink-Kandidat für Einträge, die vorher fehlten.
    private func resolveUnavailableRows(playlistID: String, newFolder: URL) {
        let pending = tracks.compactMap { track -> (Track.ID, PlaylistEntry)? in
            guard let row = playlistRows[track.id], row.status.fileURL == nil else { return nil }
            return (track.id, row.entry)
        }
        guard !pending.isEmpty else { return }
        let roots = scopes.openURLs

        Task { [weak self, repository] in
            let listed = await PlaylistResolver.collectAudioFiles(in: [newFolder])
            let context = PlaylistResolver.Context(grantedRoots: roots, relinkIndex: RelinkIndex(files: listed))
            let resolved = await PlaylistResolver.resolve(pending.map(\.1), context: context)

            for ((id, _), item) in zip(pending, resolved) {
                guard let file = item.status.fileURL else { continue }
                let loaded = await repository.loadTrack(url: file)
                // Quelle gewechselt, während geladen wurde → nichts mehr anfassen.
                guard let self, self.selectedFolderID == playlistID,
                      let idx = self.tracks.firstIndex(where: { $0.id == id })
                else { return }
                let fresh = loaded ?? Track(url: file, title: self.tracks[idx].title,
                                            artist: self.tracks[idx].artist,
                                            durationSeconds: self.tracks[idx].durationSeconds)
                self.tracks[idx] = self.adoptParked(fresh.reassigned(to: self.tracks[idx]))
                self.playlistRows[id] = PlaylistRow(entry: item.entry, status: item.status)
                self.prefetchWaveform(self.tracks[idx])
            }
            playlistLog.notice("Access granted for \(newFolder.lastPathComponent, privacy: .public): \(resolved.filter { $0.status.fileURL != nil }.count, privacy: .public) of \(pending.count, privacy: .public) rows now loadable")
        }
    }

    // MARK: - Export als M3U8

    /// Exportiert die angezeigte Liste in der aktuellen Sortierung als M3U8,
    /// oder nur die Auswahl — das entscheidet das Feld «Exportieren» im
    /// Dialog (`ExportScope`). Einträge ohne Datei werden übersprungen und im
    /// Abschlussdialog gezählt. Geschrieben werden die Werte aus dem Tag
    /// (Artist, Titel, Dauer) — nie Wiedergabewerte.
    func exportPlaylist() {
        let scope = ExportScope(visible: visibleTracks, selectedIDs: selectedTrackIDs)
        guard scope.all.contains(where: { !isUnavailable($0) }) else {
            showNothingToExport()
            return
        }

        let panel = NSSavePanel()
        panel.title = String(localized: "Export playlist")
        let baseName = folders.first(where: { $0.id == selectedFolderID })?.name ?? "Playlist"
        panel.nameFieldStringValue = baseName + ".m3u8"
        panel.canCreateDirectories = true

        let relativeKey = "m3uExport.relativePaths"
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: [
            String(localized: "Absolute"),
            String(localized: "Relative to playlist")
        ])
        popup.selectItem(at: UserDefaults.standard.bool(forKey: relativeKey) ? 1 : 0)
        let scopePopup = scope.makePopup()
        panel.accessoryView = Self.exportAccessory([
            scopePopup.map { (String(localized: "Export:"), $0) },
            (String(localized: "Paths:"), popup),
        ].compactMap { $0 })

        guard panel.runModal() == .OK, var target = panel.url else { return }
        if !["m3u8", "m3u"].contains(target.pathExtension.lowercased()) {
            target.appendPathExtension("m3u8")
        }
        let relative = popup.indexOfSelectedItem == 1
        UserDefaults.standard.set(relative, forKey: relativeKey)

        let chosen = scope.tracks(choosing: scopePopup)
        let items = chosen.map { track in
            var item = M3UWriter.Item(track: track)
            if isUnavailable(track) { item.url = nil }
            return item
        }
        guard items.contains(where: { $0.url != nil }) else {
            showNothingToExport()
            return
        }
        let result = M3UWriter.write(items, pathStyle: relative ? .relative(toPlaylistAt: target) : .absolute)
        let written = chosen.filter { !isUnavailable($0) }
        let singleName = written.count == 1 ? Self.noticeName(written[0]) : nil
        Task { [weak self, target, result, singleName] in
            let error = await Self.writeExport(result.data, to: target)
            self?.showExportSummary(result, singleName: singleName, target: target, error: error)
        }
    }

    private func showNothingToExport() {
        announce(
            String(localized: "Nothing to export: the list contains no tracks with a file."),
            kind: .hint
        )
    }

    /// Was ein Export umfasst: die ganze sichtbare Liste oder die Auswahl.
    ///
    /// Eine einzelne markierte Zeile ist meist nur der Cursor, nicht die
    /// Absicht, genau diesen Track zu exportieren — exportiert wurde dann
    /// aber nur er, und man musste erst alles markieren oder die Quelle
    /// wechseln. Deshalb fragt der Dialog: bei einer Zeile mit «Alle Tracks»
    /// vorbelegt, bei mehreren mit «Auswahl». Ohne Auswahl, oder wenn alles
    /// markiert ist, gibt es nichts zu wählen und das Feld fehlt.
    struct ExportScope {
        let all: [Track]
        let selection: [Track]

        init(visible: [Track], selectedIDs: Set<Track.ID>) {
            all = visible
            selection = visible.filter { selectedIDs.contains($0.id) }
        }

        var offersChoice: Bool { !selection.isEmpty && selection.count < all.count }

        func makePopup() -> NSPopUpButton? {
            guard offersChoice else { return nil }
            let popup = NSPopUpButton(frame: .zero, pullsDown: false)
            popup.addItems(withTitles: [
                String(localized: "All tracks in the list (\(all.count))"),
                String(localized: "Selection (\(selection.count))"),
            ])
            popup.selectItem(at: selection.count > 1 ? 1 : 0)
            return popup
        }

        func tracks(choosing popup: NSPopUpButton?) -> [Track] {
            popup?.indexOfSelectedItem == 1 ? selection : all
        }
    }

    /// Zeilen «Bezeichnung: Auswahlfeld» untereinander, für die Speichern-
    /// Dialoge der Exporte. Bezeichnungen rechtsbündig in einer Spalte.
    private static func exportAccessory(_ rows: [(label: String, control: NSView)]) -> NSView {
        let grid = NSGridView(views: rows.map { row in
            [NSTextField(labelWithString: row.label), row.control]
        })
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 6
        grid.columnSpacing = 8
        let container = NSStackView(views: [grid])
        container.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        return container
    }

    /// Eigene Queue fürs Schreiben: das Ziel kann auf dem NAS liegen.
    private nonisolated static let exportQueue = DispatchQueue(label: "ch.buehler.beat.SetCraft.m3u-export", qos: .userInitiated)

    /// Atomar, wenn möglich. Die Sandbox gibt bei einem Save-Panel nur die
    /// Zieldatei frei; scheitert die Temp-Datei daneben, wird direkt
    /// geschrieben. Die M3U ist eine neue bzw. vom Nutzer zum Überschreiben
    /// bestätigte Datei, keine Musikdatei.
    private nonisolated static func writeExport(_ data: Data, to url: URL) async -> Error? {
        await withCheckedContinuation { continuation in
            exportQueue.async {
                do {
                    try data.write(to: url, options: .atomic)
                    continuation.resume(returning: nil)
                } catch {
                    do {
                        try data.write(to: url)
                        continuation.resume(returning: nil)
                    } catch {
                        continuation.resume(returning: error)
                    }
                }
            }
        }
    }

    private func showExportSummary(_ result: M3UWriter.Result, singleName: String?, target: URL, error: Error?) {
        if let error {
            lastWriteError = String(localized: "Could not save the playlist: \(error.localizedDescription)")
            return
        }
        var notes: [String] = []
        if result.skippedMissingCount > 0 {
            notes.append(String(localized: "\(result.skippedMissingCount) entries without a file were skipped."))
        }
        if result.absoluteFallbackCount > 0 {
            notes.append(String(localized: "\(result.absoluteFallbackCount) tracks are on another volume and were written with absolute paths."))
        }
        // Die Hinweise in Kurzform an die Zeile hängen, damit man sie sieht,
        // ohne zu klicken; der volle Wortlaut steht im Popover.
        let file = target.lastPathComponent
        var parts = [result.writtenCount == 1 && singleName != nil
            ? String(localized: "Exported “\(singleName!)” to “\(file)”")
            : String(localized: "Exported \(result.writtenCount) tracks to “\(file)”")]
        if result.skippedMissingCount > 0 {
            parts.append(String(localized: "\(result.skippedMissingCount) skipped"))
        }
        if result.absoluteFallbackCount > 0 {
            parts.append(String(localized: "\(result.absoluteFallbackCount) with absolute paths"))
        }
        announce(
            parts.joined(separator: " · "),
            detail: notes.isEmpty ? nil : notes.joined(separator: "\n")
        )
    }

    // MARK: - Export als CSV

    /// Exportiert die angezeigte Liste in der aktuellen Sortierung als CSV,
    /// oder nur die Auswahl (Feld «Exportieren», `ExportScope`). Anders als
    /// beim M3U8 bleiben Einträge ohne Datei drin — die Liste ist hier ein
    /// Dokument, keine Abspielliste. Spalten und Formate: `TrackListCSV`.
    ///
    /// Bei globalem Master-BPM kommt eine Spalte mit dem klingenden Key dazu.
    /// Massgeblich ist der Stand beim Export.
    func exportCSV() {
        let scope = ExportScope(visible: visibleTracks, selectedIDs: selectedTrackIDs)
        guard !scope.all.isEmpty else { return }

        let panel = NSSavePanel()
        panel.title = String(localized: "Export list as CSV")
        let baseName = folders.first(where: { $0.id == selectedFolderID })?.name ?? "SetCraft"
        panel.nameFieldStringValue = baseName + ".csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true

        let separatorKey = "csvExport.separator"
        let separators = CSVWriter.Separator.allCases
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: separators.map { separator in
            switch separator {
            case .semicolon: String(localized: "Semicolon (Excel)")
            case .comma: String(localized: "Comma")
            }
        })
        let saved = UserDefaults.standard.string(forKey: separatorKey)
            .flatMap(CSVWriter.Separator.init(rawValue:)) ?? .semicolon
        popup.selectItem(at: separators.firstIndex(of: saved) ?? 0)
        let scopePopup = scope.makePopup()
        panel.accessoryView = Self.exportAccessory([
            scopePopup.map { (String(localized: "Export:"), $0) },
            (String(localized: "Separator:"), popup),
        ].compactMap { $0 })

        guard panel.runModal() == .OK, var target = panel.url else { return }
        if target.pathExtension.lowercased() != "csv" {
            target.appendPathExtension("csv")
        }
        let separator = separators[max(0, popup.indexOfSelectedItem)]
        UserDefaults.standard.set(separator.rawValue, forKey: separatorKey)

        let chosen = scope.tracks(choosing: scopePopup)
        let data = TrackListCSV(separator: separator, masterBPM: soundingContext.masterBPM)
            .data(for: chosen)
        let count = chosen.count
        let singleName = count == 1 ? Self.noticeName(chosen[0]) : nil
        Task { [weak self, target, data, count, singleName] in
            let error = await Self.writeExport(data, to: target)
            self?.showCSVExportSummary(count: count, singleName: singleName, target: target, error: error)
        }
    }

    private func showCSVExportSummary(count: Int, singleName: String?, target: URL, error: Error?) {
        let file = target.lastPathComponent
        if let error {
            lastWriteError = String(localized: "Could not save the list: \(error.localizedDescription)")
        } else if let singleName {
            announce(String(localized: "Exported “\(singleName)” to “\(file)”"))
        } else {
            announce(String(localized: "Exported \(count) tracks to “\(file)”"))
        }
    }

    // MARK: - Externes Öffnen (Finder / Standard-Player / Drop)

    /// Verarbeitet eine Datei, die von aussen hereingereicht wurde (Finder-
    /// Doppelklick, wenn SetCraft Standard-Player ist, „Öffnen mit", Drag &
    /// Drop). Stellt sicher, dass der Track in der Library sichtbar ist, und
    /// liefert ihn zurück — damit der Aufrufer Selektion, Analyse und
    /// Player-Baseline nachziehen kann.
    ///
    /// Deckt bereits eine Quelle die Datei ab, wird nur dorthin umgeschaltet.
    /// Sonst wird **genau dieser Track** als eigene Quelle aufgenommen — ohne
    /// Rückfrage und ohne sein Verzeichnis mitzunehmen.
    ///
    /// Lässt sich die Datei nicht als Quelle aufnehmen, wirft die Funktion
    /// `CouldNotAddFile`, **ohne** selbst eine Meldung zu setzen: der Aufrufer
    /// lädt dieselbe Datei parallel in den Player, und scheitert der auch,
    /// genügt dessen Meldung (`reportCouldNotAdd`).
    @MainActor
    @discardableResult
    func handleExternallyOpenedFile(_ url: URL) async throws -> Track? {
        // Beim Kaltstart kann das Open-Event vor `ContentView.onAppear`
        // eintreffen. Erst die gespeicherten Quellen laden — sonst hielten
        // wir eine längst bekannte Datei für neu und legten sie doppelt an.
        restoreSavedFolders()
        await restoreTask?.value

        let file = url.standardizedFileURL

        if let existing = source(covering: file) {
            if selectedFolderID != existing.id {
                await selectFolder(id: existing.id)
            }
        } else {
            guard persistFileSource(file) else { throw CouldNotAddFile() }
        }

        let track = await trackAfterScan(url: file)
        // Ein aktiver Filter darf den Track nicht verstecken — der Aufrufer
        // wählt ihn gleich aus, und eine unsichtbare Auswahl wäre gefährlich.
        if let track, isFiltering, !visibleTracks.contains(where: { $0.id == track.id }) {
            filterText = ""
        }
        return track
    }

    struct CouldNotAddFile: Error {}

    /// Meldung in der Statuszeile, wenn eine von aussen geöffnete Datei nicht
    /// als Quelle aufgenommen werden konnte.
    func reportCouldNotAdd(_ url: URL) {
        lastLibraryError = String(
            localized: "Could not add ‘\(url.lastPathComponent)’ to the library."
        )
    }

    /// Erste Quelle, die `file` bereits abdeckt: entweder die Datei selbst als
    /// Einzel-Quelle oder **genau** ihr Eltern-Ordner. Vorfahren weiter oben
    /// zählen nicht — der Scan ist flach, dort würde die Datei nicht auftauchen.
    private func source(covering file: URL) -> FolderRecord? {
        let parentPath = file.deletingLastPathComponent().path
        return folders.first { record in
            switch record.kind {
            case .file:     return record.url == file.path
            case .folder:   return record.url == parentPath
            case .playlist: return false
            }
        }
    }

    /// Nimmt eine einzelne Datei als Quelle auf. Der Sandbox-Zugriff auf eine
    /// von aussen gereichte Datei reicht aus, um ein Security-Scoped Bookmark
    /// darauf zu erzeugen — damit überlebt der Eintrag den Neustart, ganz ohne
    /// Dialog. (Für das *Verzeichnis* wäre eine explizite Freigabe nötig —
    /// genau deshalb wird hier nur der Track selbst aufgenommen.)
    @discardableResult
    private func persistFileSource(_ url: URL) -> Bool {
        guard let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) else {
            return false
        }

        let record = FolderRecord(
            url: url,
            name: url.lastPathComponent,
            bookmarkData: bookmark,
            kind: .file
        )
        folders.append(record)
        Task { [database] in
            try? await database.saveFolder(record)
        }

        // Panel-URLs sind nicht security-scoped — sie bleiben auch ohne
        // Scope zugreifbar, deshalb `requireScope: false`.
        scopes.activate(url, requireScope: false)
        selectedFolderID = record.id
        lastLibraryError = nil
        scan(file: url)
        return true
    }

    /// Wartet auf den laufenden Scan und sucht die Datei in der Liste. Wird sie
    /// nicht gefunden, ist sie vermutlich nach dem letzten Scan dazugekommen —
    /// dann einmal frisch scannen und erneut nachsehen.
    @MainActor
    private func trackAfterScan(url: URL) async -> Track? {
        await connectTask?.value
        await scanTask?.value
        if let hit = tracks.first(where: { $0.url.standardizedFileURL == url }) { return hit }

        refresh()
        await scanTask?.value
        return tracks.first(where: { $0.url.standardizedFileURL == url })
    }

    /// Lädt die gespeicherten Ordner und scannt automatisch die zuletzt
    /// benutzte Quelle; ist die nicht mehr da, die zuletzt hinzugefügte
    /// (`LastSelectedSource.resolve`). Wird in `ContentView.onAppear`
    /// ausgelöst — und von
    /// `handleExternallyOpenedFile`, falls das Open-Event zuerst kommt.
    /// Idempotent: der zweite Aufruf hängt sich an den laufenden Task.
    @MainActor
    func restoreSavedFolders() {
        guard restoreTask == nil else { return }
        restoreTask = Task { [weak self, database] in
            let folders = (try? await database.listFolders()) ?? []
            await MainActor.run {
                guard let self else { return }
                self.folders = folders
            }
            // Nur anstossen, nicht abwarten: Auf `restoreTask` wartet auch eine
            // aus dem Finder geöffnete Datei, und die darf nicht an einem NAS
            // hängen, das nicht antwortet. Ohne System-Dialoge, weil hier
            // niemand auf die Quelle geklickt hat.
            if let target = LastSelectedSource.resolve(in: folders) {
                self?.beginSelecting(id: target.id, allowUI: false)
            }
        }
    }

    /// Schaltet die aktive Quelle um und wartet, bis ihr Zugriff steht (oder
    /// gescheitert ist). Den Scan wartet es nicht ab.
    @MainActor
    func selectFolder(id: String?) async {
        await beginSelecting(id: id, allowUI: true)?.value
    }

    /// Neuer Versuch für eine Quelle, die nicht erreichbar war.
    func retryUnreachableSource() {
        guard let unreachableFolderID else { return }
        beginSelecting(id: unreachableFolderID, allowUI: true)
    }

    /// Schaltet sofort um und leert die Liste.
    /// Das Bookmark der neuen Quelle löst `BookmarkResolver` im Hintergrund
    /// auf, dann wird gescannt. Früher lief das auf dem MainActor, und die App
    /// stand still, solange macOS ein ausgeschaltetes NAS zu verbinden
    /// versuchte (Befund 2026-12-27, 47 s im Hang-Report).
    ///
    /// Lässt sich eine Quelle nicht öffnen, gibt es zwei Fälle: Ist ihr Volume
    /// verbunden und nur der Ordner weg, wird der Eintrag entfernt. Ist das
    /// Volume weg (NAS aus), entscheidet der Nutzer: erneut versuchen oder
    /// Quelle entfernen.
    @discardableResult
    private func beginSelecting(id: String?, allowUI: Bool) -> Task<Void, Never>? {
        supersedeSelection()
        scanTask?.cancel()
        scanTask = nil
        cancelPendingWaveformPrefetches()
        isScanning = false
        tracks = []
        folderURL = nil
        fileURL = nil
        playlistURL = nil
        playlistRows = [:]
        lastLibraryError = nil

        // Der Scope der bisherigen Quelle bleibt offen, bis die neue steht
        // oder gescheitert ist: ein Tag-Write während des Verbindens braucht ihn.
        guard let id, let record = folders.first(where: { $0.id == id }) else {
            scopes.deactivate()
            selectedFolderID = nil
            return nil
        }
        selectedFolderID = id
        connectingSourceName = record.name
        isScanning = true

        let generation = selectionGeneration
        let task = Task { [weak self] in
            let result: Result<BookmarkResolver.Resolved, Error>
            do {
                result = .success(try await BookmarkResolver.resolve(record.bookmark_data, allowUI: allowUI))
            } catch {
                result = .failure(error)
            }
            guard let self, self.selectionGeneration == generation else { return }
            self.finishSelecting(record, result)
        }
        connectTask = task
        return task
    }

    private func finishSelecting(_ record: FolderRecord, _ result: Result<BookmarkResolver.Resolved, Error>) {
        connectingSourceName = nil
        isScanning = false

        let resolved: BookmarkResolver.Resolved
        switch result {
        case .success(let value):
            resolved = value
        case .failure(BookmarkResolver.Failure.targetGone):
            // Das Volume ist da, der Ordner nicht mehr: Eintrag entfernen und
            // sagen, warum. Dateien werden dabei nie angefasst.
            scopes.deactivate()
            sourceLog.notice("Source \(record.name, privacy: .public) no longer exists, removed")
            folders.removeAll { $0.id == record.id }
            selectedFolderID = nil
            lastLibraryError = String(
                localized: "‘\(record.name)’ no longer exists and was removed from the sources."
            )
            Task { [database] in
                try? await database.deleteFolder(id: record.id)
            }
            return
        case .failure(let failure):
            var cause = failure
            if case BookmarkResolver.Failure.unreachable(let underlying) = failure { cause = underlying }
            let nsError = cause as NSError
            scopes.deactivate()
            sourceLog.error("Source \(record.name, privacy: .public) not reachable: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) – \(nsError.localizedDescription, privacy: .public)")
            unreachableFolderID = record.id
            return
        }

        guard scopes.activate(resolved.url) else {
            // TCC-Zugriff verloren (typisch nach App-Neuinstallation oder
            // Signaturwechsel). Pfad und Bookmark sind formal intakt, aber
            // das System verweigert den Scope. Eintrag behalten, damit der
            // Nutzer ihn gezielt entfernen und neu hinzufügen kann.
            scopes.deactivate()
            lastLibraryError = String(
                localized: "Access to ‘\(record.name)’ was lost. Remove the folder and add it again."
            )
            return
        }

        switch record.kind {
        case .folder:   scan(folder: resolved.url)
        case .file:     scan(file: resolved.url)
        case .playlist: loadPlaylist(id: record.id, url: resolved.url)
        }

        if let refreshed = resolved.refreshedBookmark {
            var updated = record
            updated.bookmark_data = refreshed
            if let index = folders.firstIndex(where: { $0.id == record.id }) { folders[index] = updated }
            Task { [database] in
                try? await database.saveFolder(updated)
            }
        }
    }

    /// Verwirft ein noch laufendes Auflösen, weil jetzt etwas anderes geladen
    /// wird. Jeder Weg, der eine Quelle anzeigt, ruft das zuerst auf.
    private func supersedeSelection() {
        selectionGeneration += 1
        connectTask = nil
        connectingSourceName = nil
        unreachableFolderID = nil
    }

    /// Entfernt einen Ordner aus der Library. Datei-Inhalt bleibt
    /// unangetastet — nur das Bookmark wird vergessen.
    func removeFolder(id: String) {
        Task { [weak self, database] in
            try? await database.deleteFolder(id: id)
            await MainActor.run {
                guard let self else { return }
                self.folders.removeAll { $0.id == id }
                // Selektion neu setzen, wenn der aktive Ordner weg ist ODER
                // wenn selectedFolderID gar nicht (mehr) auf einen existierenden
                // Ordner zeigt. Letzteres deckt Desync-Fälle ab und sorgt vor
                // allem dafür, dass `tracks` zuverlässig geleert wird, wenn
                // der letzte Ordner verschwindet.
                let stillValid = self.folders.contains { $0.id == self.selectedFolderID }
                if !stillValid {
                    Task { await self.selectFolder(id: self.folders.last?.id) }
                }
            }
        }
    }

    /// Persistiert den vom Nutzer gewählten Ordner als FolderRecord mit
    /// Security-Scoped Bookmark, übernimmt den Scope und startet den Scan.
    private func persistAndScan(_ url: URL) {
        let bookmark = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        scopes.activate(url, requireScope: false)
        if let bookmark {
            let record = FolderRecord(
                url: url,
                name: url.lastPathComponent,
                bookmarkData: bookmark
            )
            folders.append(record)
            selectedFolderID = record.id
            Task { [database] in
                try? await database.saveFolder(record)
            }
        }
        scan(folder: url)
    }

    /// Lädt eine Einzeldatei-Quelle: genau ein Track, kein Verzeichnis-Scan.
    /// `folderURL` bleibt bewusst `nil` — es benennt das Ziel für Ordner-
    /// Aktionen (Import-Drop, Play-Count-Reset), und die gibt es hier nicht.
    func scan(file: URL) {
        supersedeSelection()
        scanTask?.cancel()
        cancelPendingWaveformPrefetches()
        folderURL = nil
        fileURL = file
        leavePlaylist()
        tracks = []
        isScanning = true

        scanTask = Task { [file, repository] in
            let loaded = await repository.loadTrack(url: file) ?? Track(url: file)
            if !Task.isCancelled {
                let track = adoptParked(loaded)
                tracks = [track]
                prefetchWaveform(track)
            }
            // Abgebrochen heisst: eine andere Quelle ist dran, und deren
            // Ladeanzeige gehört nicht mehr diesem Scan.
            guard !Task.isCancelled else { return }
            isScanning = false
        }
    }

    func scan(folder: URL) {
        supersedeSelection()
        scanTask?.cancel()
        cancelPendingWaveformPrefetches()
        // `Track.id` wird beim Scan neu vergeben — die Selektion über IDs
        // hinweg zu retten geht also nicht. Die URL ist die stabile Identität,
        // darum die vorher merken und nachher wieder auflösen. Betrifft jeden
        // Refresh: Pull-to-Refresh, Refresh-Knopf, Folder-Mutationen.
        let previouslySelected = Set(
            tracks.filter { selectedTrackIDs.contains($0.id) }
                .map { $0.url.standardizedFileURL }
        )
        folderURL = folder
        fileURL = nil
        leavePlaylist()
        tracks = []
        isScanning = true

        scanTask = Task { [folder, repository] in
            let (stream, _) = await repository.scan(folder: folder)
            if Task.isCancelled { return }
            for await loaded in stream {
                if Task.isCancelled { break }
                let track = adoptParked(loaded)
                tracks.append(track)
                // Welle direkt im Hintergrund rechnen lassen, sobald der Track
                // beim Scan auftaucht. WaveformCache dedupliziert per URL und
                // hält das Ergebnis sowohl im Speicher als auch in der DB —
                // ein späterer Klick auf den Track holt die Welle dann sofort
                // aus dem Cache statt synchron zu analysieren.
                prefetchWaveform(track)
            }
            guard !Task.isCancelled else { return }
            isScanning = false
            // Tracks während des Scans landen unsortiert am Ende — am Schluss
            // einmal in die aktuelle Sortierung bringen. Danach bleibt die
            // Reihenfolge stabil, bis der User explizit re-sortiert.
            applySortOrder()
            if !previouslySelected.isEmpty {
                selectedTrackIDs = Set(
                    tracks.filter { previouslySelected.contains($0.url.standardizedFileURL) }
                        .map(\.id)
                )
            }
        }
    }

    var selectedTrack: Track? {
        guard let id = selectedTrackIDs.first else { return nil }
        return tracks.first(where: { $0.id == id })
    }

    /// Liefert alle aktuell selektierten Tracks in Tabellenreihenfolge.
    /// Sinnvoll für Bulk-Aktionen (Re-Analyze, BPM-Scaling, Drag-OUT), die
    /// stabil über die sichtbare Sortierung iterieren sollen.
    var selectedTracks: [Track] {
        tracks.filter { selectedTrackIDs.contains($0.id) && !isUnavailable($0) }
    }

    /// Tracks, bei denen Artist oder Titel fehlt — die Kundschaft der
    /// Metadaten-Ergaenzung. Nur die sichtbaren, wenn ein Filter aktiv ist.
    var tracksMissingTags: [Track] {
        visibleTracks.filter { !isUnavailable($0) && ($0.title.isEmpty || $0.artist.isEmpty) }
    }

    /// Der DB-Actor dient der Metadaten-Kette als Cache fuer Katalog-Antworten.
    var catalogCache: CatalogResponseCache { database }

    /// Kandidaten fuer den Zwillings-Abgleich: **alle** je gescannten Tracks mit
    /// brauchbaren Tags, nicht nur die der offenen Quelle. Genau der wichtigste
    /// Fall liegt sonst ausserhalb — die rohe Kopie im Download-Ordner, die
    /// saubere im Album-Ordner.
    ///
    /// Die Zeilen der offenen Quelle ueberschreiben die aus der DB: sie sind
    /// frischer, weil Edits erst verzoegert geschrieben werden.
    func taggedTracksAcrossLibrary() async -> [Track] {
        var byPath: [String: Track] = [:]
        for track in (try? await database.taggedTracks()) ?? [] {
            byPath[track.url.standardizedFileURL.path] = track
        }
        for track in tracks where !track.artist.isEmpty && !track.title.isEmpty {
            byPath[track.url.standardizedFileURL.path] = track
        }
        return Array(byPath.values)
    }

    /// Uebernimmt die angehakten Felder eines Vorschlags in die Liste und
    /// schreibt sie ueber den normalen Save-Pfad zurueck. Liefert `false`, wenn
    /// der Track nicht mehr in der Liste steht (Quelle gewechselt) oder der
    /// Vorschlag nichts aendert.
    @discardableResult
    func applyMetadata(_ proposal: MetadataProposal) -> Bool {
        guard let idx = tracks.firstIndex(where: { $0.url == proposal.url }) else { return false }
        let updated = proposal.applied(to: tracks[idx])
        guard updated != tracks[idx] else { return false }
        tracks[idx] = updated
        scheduleSave(updated)
        return true
    }

    // MARK: - Navigation

    /// Nächster Track in der aktuell angezeigten Sortierung. Wenn der gerade
    /// geladene Track nicht in der Library ist (z. B. via „Open file…"), wird
    /// auf den ersten Library-Track gesprungen, damit der Knopf trotzdem
    /// etwas Sinnvolles tut.
    func nextTrack(after url: URL?) -> Track? {
        let list = playableTracks
        guard !list.isEmpty else { return nil }
        guard let url, let idx = position(of: url, in: list) else {
            return list.first
        }
        let next = idx + 1
        return next < list.count ? list[next] : nil
    }

    /// Vorheriger Track in der aktuell angezeigten Sortierung. Bei nicht-in-
    /// der-Library-geladenen Tracks Fallback auf den ersten Track.
    func previousTrack(before url: URL?) -> Track? {
        let list = playableTracks
        guard !list.isEmpty else { return nil }
        guard let url, let idx = position(of: url, in: list) else {
            return list.first
        }
        let prev = idx - 1
        return prev >= 0 ? list[prev] : nil
    }

    /// Sichtbare Tracks ohne Playlist-Einträge, deren Datei fehlt.
    private var playableTracks: [Track] {
        visibleTracks.filter { !isUnavailable($0) }
    }

    /// Position des gespielten Tracks. Steht dieselbe Datei mehrfach in einer
    /// Playlist, zählt die ausgewählte Zeile — sonst liefe Auto-Advance nach
    /// dem zweiten Vorkommen wieder hinter das erste und käme nie ans Ende.
    private func position(of url: URL, in list: [Track]) -> Int? {
        list.firstIndex { $0.url == url && selectedTrackIDs.contains($0.id) }
            ?? list.firstIndex { $0.url == url }
    }

    // MARK: - Filter

    /// Suchtext aus dem Filterfeld. Wirkt auf die Tabelle **und** auf
    /// Prev/Next/Auto-Advance — angezeigt und gespielt wird dieselbe Liste.
    /// Ausgewählte Tracks, die der Filter ausblendet, fallen aus der
    /// Selektion, damit Sammelaktionen (Tag-Write, Löschen) nie unsichtbare
    /// Tracks treffen.
    var filterText: String = "" {
        didSet {
            guard filterText != oldValue, !selectedTrackIDs.isEmpty else { return }
            let visibleIDs = Set(visibleTracks.map(\.id))
            selectedTrackIDs.formIntersection(visibleIDs)
        }
    }

    var isFiltering: Bool {
        !filterText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// `tracks` in aktueller Sortierung, eingeschränkt auf den Filter. Jedes
    /// Wort muss irgendwo vorkommen (Titel, Artist, Album, Genre, Label, Key,
    /// Dateiname), Gross-/Kleinschreibung und Akzente egal.
    var visibleTracks: [Track] {
        let terms = filterText
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !terms.isEmpty else { return tracks }
        return tracks.filter { track in
            let haystack = [
                track.title, track.artist, track.album, track.genre,
                track.label, track.key?.description ?? "", track.fileName
            ].joined(separator: " ")
            return terms.allSatisfy {
                haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    /// Re-scannt die aktuell ausgewählte Quelle. Frisst extern hinzugefügte/
    /// entfernte Dateien ein und stellt die aktuelle Sortierung am Ende
    /// wieder her (siehe `scan` → `applySortOrder` nach Stream-Ende).
    func refresh() {
        if let folderURL {
            scan(folder: folderURL)
        } else if let fileURL {
            scan(file: fileURL)
        } else if let playlistURL, let id = selectedFolderID {
            loadPlaylist(id: id, url: playlistURL)
        }
    }

    /// Ob die aktive Quelle neu eingelesen werden kann — für beide Quellenarten.
    var canRefresh: Bool { sourceURL != nil && !isScanning }

    /// Verschiebt (gleiches Volume) bzw. kopiert (volume-übergreifend) per
    /// Drag & Drop in die Liste gezogene Dateien in den aktuell angezeigten
    /// Library-Ordner. Anschliessend wird neu gescannt, damit die Tracks
    /// auftauchen. Tracks im selben Folder werden ignoriert (Self-Drop).
    /// Fehler landen in `lastWriteError`, damit die Toolbar sie zeigt.
    @MainActor
    func importDroppedFiles(_ urls: [URL]) {
        guard let target = folderURL else { return }
        let fm = FileManager.default
        let token = scopes.token(for: target)
        Task { [weak self, target, urls, token] in
            defer { token?.release() }
            guard let self else { return }
            var anyImported = false
            var importedCount = 0
            var lastImportedName = ""
            var session = ConflictSession()
            files: for (index, src) in urls.enumerated() {
                let src = src.standardizedFileURL
                let proposed = target.appendingPathComponent(src.lastPathComponent)
                if src == proposed.standardizedFileURL { continue }
                if src.deletingLastPathComponent().standardizedFileURL == target.standardizedFileURL {
                    continue // schon im Ziel-Ordner
                }
                // Gleicher Name schon im Ordner: Rückfrage (ersetzen, beide
                // behalten, abbrechen) — nie ungefragt überschreiben.
                let dst: URL
                let replacing: Bool
                switch self.placement(for: proposed, session: &session, filesLeft: urls.count - index) {
                case .place(let url, let replace):
                    dst = url
                    replacing = replace
                case .refuse(let message):
                    self.lastWriteError = message
                    continue files
                case .stop:
                    break files
                }
                let sameVolume = (try? src.resourceValues(forKeys: [.volumeURLKey]).volume)
                    == (try? target.resourceValues(forKeys: [.volumeURLKey]).volume)
                do {
                    if sameVolume {
                        try Self.transfer(src, to: dst, rename: true, replacing: replacing)
                    } else {
                        // Cross-Volume: Foundation kennt keinen atomaren
                        // Move über Volumes, also Copy + Delete der Quelle.
                        // Delete ist best-effort — wenn die Sandbox uns das
                        // Löschen verweigert (Source liegt ausserhalb der
                        // gedroppten/bookmarked Scopes), bleibt die Datei
                        // halt am alten Ort und wir surfacen das als Warnung.
                        try Self.transfer(src, to: dst, rename: false, replacing: replacing)
                        do {
                            try fm.removeItem(at: src)
                        } catch {
                            await MainActor.run {
                                self.lastWriteError = String(
                                    localized: "Imported, but could not remove source ‘\(src.lastPathComponent)’: \(error.localizedDescription)"
                                )
                            }
                        }
                    }
                    anyImported = true
                    importedCount += 1
                    lastImportedName = dst.deletingPathExtension().lastPathComponent
                } catch {
                    await MainActor.run {
                        self.lastWriteError = String(
                            localized: "Could not import \(src.lastPathComponent): \(error.localizedDescription)"
                        )
                    }
                }
            }
            if anyImported {
                let count = importedCount
                let name = lastImportedName
                await MainActor.run {
                    // Bei einer einzelnen Datei deren Name; Tags sind hier
                    // noch nicht gelesen.
                    self.announce(count == 1
                        ? String(localized: "Imported “\(name)” into “\(target.lastPathComponent)”")
                        : String(localized: "Imported \(count) tracks into “\(target.lastPathComponent)”"))
                    self.scheduleRefresh()
                }
            }
        }
    }

    // MARK: - Namenskonflikte am Ziel

    /// Rückfrage, wenn am Ziel schon eine Datei gleichen Namens liegt. Setzt
    /// die View (`FileConflictAlert`); ohne sie wird nichts überschrieben,
    /// sondern beide behalten.
    var resolveFileConflict: (@MainActor (_ fileName: String, _ offerApplyToAll: Bool) -> FileConflictDecision)?

    /// Ein Lauf über mehrere Dateien: merkt sich «Für alle übernehmen».
    struct ConflictSession {
        var remembered: FileConflictChoice?
    }

    enum Placement {
        /// Ablegen unter dieser Adresse; `replacing` heisst, dort liegt eine
        /// Datei, die vorher weg muss.
        case place(URL, replacing: Bool)
        /// Diese Datei nicht, mit Meldung.
        case refuse(String)
        /// Nutzer hat abgebrochen: den Rest des Laufs nicht mehr anfassen.
        case stop
    }

    /// Wohin die Datei für `dst` kommt. Fragt bei einer Kollision nach, ausser
    /// der Nutzer hat für den Lauf schon «Für alle übernehmen» gewählt.
    ///
    /// Ersetzen wird für die Datei verweigert, die gerade im Player liegt —
    /// sie wegzuräumen, während die Engine daraus liest, ist dieselbe Klasse
    /// Problem wie ein Tag-Write in den laufenden Track. Und offene Writes für
    /// die ersetzte Datei werden verworfen: sie gehören zur alten Datei und
    /// schrieben sonst deren Titel, Artist usw. in die neue.
    func placement(for dst: URL, session: inout ConflictSession, filesLeft: Int) -> Placement {
        guard FileManager.default.fileExists(atPath: dst.path) else { return .place(dst, replacing: false) }
        let choice: FileConflictChoice
        if let remembered = session.remembered {
            choice = remembered
        } else {
            let decision = resolveFileConflict?(dst.lastPathComponent, filesLeft > 1)
                ?? FileConflictDecision(choice: .keepBoth, applyToAll: false)
            if decision.applyToAll { session.remembered = decision.choice }
            choice = decision.choice
        }
        switch choice {
        case .cancel:
            return .stop
        case .keepBoth:
            return .place(Self.uniqueURL(near: dst), replacing: false)
        case .replace:
            if let active = previousActiveURL,
               currentLocation(of: active).standardizedFileURL == dst.standardizedFileURL {
                return .refuse(String(
                    localized: "‘\(dst.lastPathComponent)’ is loaded in the player — not replaced."
                ))
            }
            forgetPendingWrites(for: dst)
            let cache = waveformCache
            Task { await cache.invalidate(dst) }
            return .place(dst, replacing: true)
        }
    }

    /// Freier Name neben `url` nach Finder-Art: «Track 2.mp3», «Track 3.mp3» …
    nonisolated static func uniqueURL(near url: URL) -> URL {
        let folder = url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var number = 2
        while true {
            let name = ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)"
            let candidate = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            number += 1
        }
    }

    /// Legt `src` unter `dst` ab — umbenannt (`rename`, nur im selben Volume)
    /// oder kopiert. Eine Quelle auf einem anderen Volume räumt der Aufrufer
    /// danach selbst ab; die Fehlerbehandlung dafür ist je Weg verschieden.
    ///
    /// Beim Ersetzen kommt die neue Datei zuerst unter einem Dot-Namen neben
    /// das Ziel, erst dann geht die alte in den Papierkorb (auf Volumes ohne
    /// Papierkorb wird sie gelöscht — so steht es in der Rückfrage). Scheitert
    /// das Wegräumen, wird zurückgerollt: Bis dahin ist nichts verloren.
    nonisolated static func transfer(_ src: URL, to dst: URL, rename: Bool, replacing: Bool) throws {
        let fm = FileManager.default
        guard replacing else {
            if rename { try fm.moveItem(at: src, to: dst) } else { try fm.copyItem(at: src, to: dst) }
            return
        }
        let staging = dst.deletingLastPathComponent()
            .appendingPathComponent(".setcraft-\(UUID().uuidString)-\(dst.lastPathComponent)")
        if rename { try fm.moveItem(at: src, to: staging) } else { try fm.copyItem(at: src, to: staging) }
        do {
            do {
                try fm.trashItem(at: dst, resultingItemURL: nil)
            } catch {
                try fm.removeItem(at: dst)
            }
        } catch {
            if rename { try? fm.moveItem(at: staging, to: src) } else { try? fm.removeItem(at: staging) }
            throw error
        }
        try fm.moveItem(at: staging, to: dst)
    }

    /// Bewegt eine Auswahl von Tracks in einen Zielordner. Wird vom
    /// Library-Kontextmenü „Move to Folder…" aufgerufen, weil echtes Move
    /// beim SwiftUI-Drag-OUT auf macOS nicht möglich ist (kein Bridge zu
    /// `NSFilePromiseProvider`). Hier haben wir volle Kontrolle und können
    /// pro Datei entscheiden: same-volume = atomic `moveItem`, cross-volume
    /// = `copyItem` + anschliessendes `removeItem` auf der Quelle.
    /// Liegt am Ziel schon eine Datei gleichen Namens, fragt `placement`
    /// nach: ersetzen, beide behalten oder abbrechen.
    ///
    /// Noch nicht geschriebene Edits ziehen mit um (`takeUnsavedState`):
    /// sofort an den neuen Ort geschrieben, beim gerade gespielten Track dort
    /// geparkt bis zum Track-Wechsel. Vorher zielten sie auf die alte Adresse
    /// und gingen verloren.
    @MainActor
    func moveTracks(_ tracks: [Track], to folder: URL) {
        let fm = FileManager.default
        // Quell-Dateien liegen in der aktiven Quelle — deren Scope muss über
        // den ganzen Move-Lauf offen bleiben.
        let token = scopes.tokenForActiveSource()
        Task { [weak self, tracks, folder, token] in
            defer { token?.release() }
            var failures: [String] = []
            var movedURLs: [URL] = []
            var movedTracks: [Track] = []
            var pendingWrites: [Track] = []
            var session = ConflictSession()
            files: for (index, track) in tracks.enumerated() {
                let src = track.url.standardizedFileURL
                let proposed = folder.appendingPathComponent(src.lastPathComponent)
                if src == proposed.standardizedFileURL { continue }
                if src.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL {
                    continue // schon im Zielordner
                }
                guard let placement = self?.placement(
                    for: proposed, session: &session, filesLeft: tracks.count - index
                ) else { break }
                let dst: URL
                let replacing: Bool
                switch placement {
                case .place(let url, let replace):
                    dst = url
                    replacing = replace
                case .refuse(let message):
                    failures.append(message)
                    continue files
                case .stop:
                    break files
                }
                let sameVolume = (try? src.resourceValues(forKeys: [.volumeURLKey]).volume)
                    == (try? folder.resourceValues(forKeys: [.volumeURLKey]).volume)
                do {
                    if sameVolume {
                        try Self.transfer(src, to: dst, rename: true, replacing: replacing)
                    } else {
                        try Self.transfer(src, to: dst, rename: false, replacing: replacing)
                        // Cross-Volume-Move = Copy + Delete. Wenn Delete
                        // scheitert (z. B. Sandbox / read-only NAS-Mount),
                        // surfacen wir das, aber lassen die Kopie stehen.
                        try fm.removeItem(at: src)
                    }
                    movedURLs.append(src)
                    movedTracks.append(track)
                } catch {
                    failures.append("‘\(src.lastPathComponent)’: \(error.localizedDescription)")
                    continue
                }
                // Noch nicht geschriebene Edits gehören jetzt an den neuen
                // Ort — unter der alten Adresse liefe der Write ins Leere.
                // Ohne `await` dazwischen: hier darf kein Debounce mehr an
                // die alte Adresse schreiben.
                if let pending = self?.takeUnsavedState(movedFrom: track.url, to: dst) {
                    pendingWrites.append(pending)
                }
            }
            for pending in pendingWrites {
                guard let self else { break }
                do {
                    try await self.repository.save(pending)
                } catch {
                    failures.append(String(
                        localized: "‘\(pending.url.lastPathComponent)’: moved, but unsaved changes could not be written: \(error.localizedDescription)"
                    ))
                }
            }
            await MainActor.run { [weak self] in
                if !failures.isEmpty {
                    let header = !movedURLs.isEmpty
                        ? String(localized: "Moved \(movedURLs.count); failed for \(failures.count):")
                        : String(localized: "Move failed for \(failures.count):")
                    self?.lastWriteError = ([header] + failures).joined(separator: "\n")
                }
                guard let self, !movedURLs.isEmpty else { return }
                let name = folder.lastPathComponent
                self.announce(movedTracks.count == 1
                    ? String(localized: "Moved “\(Self.noticeName(movedTracks[0]))” to “\(name)”")
                    : String(localized: "Moved \(movedURLs.count) tracks to “\(name)”"))
                // Die verschobenen Zeilen direkt aus der Liste nehmen, statt den
                // Ordner neu zu scannen. Ein Scan wirft Selektion UND Scroll-
                // Position weg — nach jedem Move muss man dann die Stelle
                // wiederfinden, an der man war. Derselbe Weg, den der
                // Papierkorb-Pfad schon geht.
                self.removeRowsAfterFolderMutation(urls: movedURLs)
                // Landen die Dateien in der gerade angezeigten Quelle, kommen
                // sie dort als neue Zeilen dazu — das sieht nur ein Scan.
                if folder.standardizedFileURL == self.folderURL?.standardizedFileURL {
                    self.scheduleRefresh()
                }
            }
        }
    }

    /// Kopiert eine Auswahl von Tracks in einen Zielordner. Geschwister von
    /// `moveTracks(_:to:)`, nur ohne den Abbau der Quelle — und deshalb
    /// deutlich einfacher: `copyItem` kann Volume-Grenzen von sich aus, der
    /// Vergleich same-volume/cross-volume entfällt.
    ///
    /// Liegt am Ziel schon eine Datei gleichen Namens, fragt `placement`
    /// nach: ersetzen, beide behalten («Track 2.mp3») oder abbrechen. Nie
    /// stillschweigend — in einer DJ-Bibliothek ist eine ungefragte Dublette
    /// so schlecht wie ein ungefragt überschriebener Track.
    ///
    /// Noch nicht geschriebene Edits (Debounce läuft, oder der Write wartet
    /// auf den Player, weil der Track gerade spielt) kämen mit einer reinen
    /// Dateikopie nicht mit: `copyItem` kopiert den Stand auf der Platte, und
    /// der spätere Write zielt auf das Original. Deshalb bekommt die Kopie
    /// diesen Stand nach dem Kopieren selbst geschrieben. Das Original fasst
    /// das bewusst nicht an — der gespielte Track wird erst beim
    /// Track-Wechsel geschrieben, wie bisher (CLAUDE.md: nie in den gerade
    /// abgespielten Track schreiben).
    @MainActor
    func copyTracks(_ tracks: [Track], to folder: URL) {
        // Quell-Dateien liegen in der aktiven Quelle — deren Scope muss über
        // den ganzen Lauf offen bleiben.
        let token = scopes.tokenForActiveSource()
        // Jetzt festhalten, nicht erst im Task: das ist der Stand, den der
        // Nutzer beim Kopieren vor sich hat.
        let unsaved = Dictionary(
            tracks.compactMap { track in unsavedState(for: track.url).map { (track.url, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
        Task { [weak self, tracks, folder, token, unsaved] in
            defer { token?.release() }
            var failures: [String] = []
            var copiedCount = 0
            var lastCopied: Track?
            var session = ConflictSession()
            files: for (index, track) in tracks.enumerated() {
                let src = track.url.standardizedFileURL
                let proposed = folder.appendingPathComponent(src.lastPathComponent)
                // In den eigenen Ordner kopieren hiesse, die Datei über sich
                // selbst zu legen.
                if src == proposed.standardizedFileURL { continue }
                guard let placement = self?.placement(
                    for: proposed, session: &session, filesLeft: tracks.count - index
                ) else { break }
                let dst: URL
                let replacing: Bool
                switch placement {
                case .place(let url, let replace):
                    dst = url
                    replacing = replace
                case .refuse(let message):
                    failures.append(message)
                    continue files
                case .stop:
                    break files
                }
                do {
                    try Self.transfer(src, to: dst, rename: false, replacing: replacing)
                    copiedCount += 1
                    lastCopied = track
                } catch {
                    failures.append("‘\(src.lastPathComponent)’: \(error.localizedDescription)")
                    continue
                }
                guard let pending = unsaved[track.url], let self else { continue }
                var copy = pending
                copy.url = dst
                copy.playCount = 0
                do {
                    try await self.repository.save(copy)
                } catch {
                    failures.append(String(
                        localized: "‘\(src.lastPathComponent)’: copied, but unsaved changes could not be written to the copy: \(error.localizedDescription)"
                    ))
                }
            }
            await MainActor.run { [weak self] in
                if !failures.isEmpty {
                    let header = copiedCount > 0
                        ? String(localized: "Copied \(copiedCount); failed for \(failures.count):")
                        : String(localized: "Copy failed for \(failures.count):")
                    self?.lastWriteError = ([header] + failures).joined(separator: "\n")
                }
                if copiedCount > 0 {
                    let name = folder.lastPathComponent
                    self?.announce(copiedCount == 1 && lastCopied != nil
                        ? String(localized: "Copied “\(Self.noticeName(lastCopied!))” to “\(name)”")
                        : String(localized: "Copied \(copiedCount) tracks to “\(name)”"))
                }
                // Nur nötig, wenn das Ziel die gerade angezeigte Quelle ist.
                // Das lässt sich sehr wohl feststellen — und ein Refresh ist
                // NICHT billig: er kostet Selektion und Scroll-Position, und
                // seit dem Umbau des Listings zusätzlich eine komplette
                // Neu-Auflistung des Ordners (über eine Netz-Quelle teuer).
                // Beim Kopieren woandershin ändert sich an der Quelle nichts.
                if copiedCount > 0,
                   folder.standardizedFileURL == self?.folderURL?.standardizedFileURL {
                    self?.scheduleRefresh()
                }
            }
        }
    }

    // MARK: - Löschen

    /// Verschiebt die Tracks in den Papierkorb und nimmt sie aus der Liste.
    /// Liefert die Tracks zurück, für die es hier keinen Papierkorb gibt —
    /// typisch auf SMB-/NAS-Mounts. Der Aufrufer muss dafür „endgültig
    /// löschen?" bestätigen lassen und dann `deleteTracksPermanently(_:)`
    /// rufen; stillschweigend endgültig gelöscht wird nie.
    @MainActor
    func moveTracksToTrash(_ tracks: [Track]) async -> (needsConfirmation: [Track], reason: String?) {
        guard !tracks.isEmpty else { return ([], nil) }
        // Die Dateien liegen in der aktiven Quelle — deren Scope muss über den
        // ganzen Lauf offen bleiben, auch wenn zwischendurch gewechselt wird.
        let token = scopes.tokenForActiveSource()
        defer { token?.release() }

        let report = await repository.moveToTrash(tracks)
        applyDeletion(report)
        if !report.removed.isEmpty {
            announce(report.removed.count == 1
                ? String(localized: "Moved “\(Self.noticeName(report.removed[0]))” to the Trash")
                : String(localized: "Moved \(report.removed.count) tracks to the Trash"))
        }
        return (report.trashUnavailable, report.trashFailureReason)
    }

    /// Löscht endgültig. Nur nach ausdrücklicher Bestätigung aufrufen.
    @MainActor
    func deleteTracksPermanently(_ tracks: [Track]) async {
        guard !tracks.isEmpty else { return }
        let token = scopes.tokenForActiveSource()
        defer { token?.release() }

        let report = await repository.deletePermanently(tracks)
        applyDeletion(report)
        if !report.removed.isEmpty {
            announce(report.removed.count == 1
                ? String(localized: "Deleted “\(Self.noticeName(report.removed[0]))”")
                : String(localized: "Deleted \(report.removed.count) files"))
        }
    }

    /// Zieht die Liste und alle Nebenregister auf den Stand nach dem Löschen
    /// nach: geplante Saves für verschwundene Dateien werden abgebrochen,
    /// sonst schreibt der Debounce gleich noch in eine Datei, die es nicht
    /// mehr gibt.
    @MainActor
    private func applyDeletion(_ report: LibraryRepository.DeletionReport) {
        let removedIDs = Set(report.removed.map(\.id))
        if !removedIDs.isEmpty {
            for track in report.removed {
                pendingSaves[track.id]?.cancel()
                pendingSaves.removeValue(forKey: track.id)
                blockedByActivePlayer.remove(track.id)
                orphanedSaves.removeValue(forKey: track.url)?.token?.release()
                let cache = waveformCache
                let url = track.url
                Task { await cache.invalidate(url) }
            }
            unsavedTrackIDs.subtract(removedIDs)
            selectedTrackIDs.subtract(removedIDs)
            tracks.removeAll { removedIDs.contains($0.id) }
        }

        guard !report.failures.isEmpty else {
            if !removedIDs.isEmpty { lastWriteError = nil }
            return
        }
        let header = removedIDs.isEmpty
            ? String(localized: "Delete failed for \(report.failures.count):")
            : String(localized: "Removed \(removedIDs.count); \(report.failures.count) failed:")
        let lines = report.failures.map { "‘\($0.track.url.lastPathComponent)’: \($0.message)" }
        lastWriteError = ([header] + lines).joined(separator: "\n")
    }

    /// Nimmt Zeilen aus der Liste, deren Dateien den Ordner verlassen haben,
    /// und setzt die Selektion auf die Zeile, die deren Platz einnimmt — wie ein
    /// Dateimanager. Ohne das steht der Nutzer nach jedem Move ohne Anker da.
    @MainActor
    private func removeRowsAfterFolderMutation(urls: [URL]) {
        let gone = Set(urls.map { $0.standardizedFileURL })
        guard let firstIndex = tracks.firstIndex(where: { gone.contains($0.url.standardizedFileURL) })
        else { return }

        let removedIDs = Set(tracks.filter { gone.contains($0.url.standardizedFileURL) }.map(\.id))
        tracks.removeAll { removedIDs.contains($0.id) }
        selectedTrackIDs.subtract(removedIDs)

        // Nur nachrücken, wenn die Selektion durch das Entfernen leer wurde.
        // Hat der Nutzer noch etwas anderes markiert, gehört ihm die Auswahl.
        // Bei aktivem Filter nur, wenn der Nachrücker auch sichtbar ist.
        if selectedTrackIDs.isEmpty, !tracks.isEmpty {
            let target = tracks[min(firstIndex, tracks.count - 1)]
            if !isFiltering || visibleTracks.contains(where: { $0.id == target.id }) {
                selectedTrackIDs = [target.id]
            }
        }
    }

    /// Plant einen debouncten `refresh()` ein (Default 250 ms). Sinnvoll,
    /// wenn mehrere Folder-Mutationen parallel passieren — etwa Drag-OUT
    /// mit Multi-Select, wo jeder erfüllte File-Promise einzeln signalisiert
    /// "Folder hat sich geändert". Ohne Debounce würde scan() N-mal laufen.
    private var refreshDebounceTask: Task<Void, Never>?

    @MainActor
    func scheduleRefresh() {
        refreshDebounceTask?.cancel()
        refreshDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.refresh() }
        }
    }

    /// Setzt das Rating eines Tracks anhand seiner URL und plant den
    /// gewohnten Debounce-Save ein. Wird vom Player-Rating-Chip aufgerufen,
    /// damit dieselbe Persistenz-Pipeline läuft wie bei einer Inline-Edit
    /// in der Library-Tabelle.
    func setRating(forURL url: URL, _ rating: Rating) {
        // Der Player-Kopf meldet die Adresse von beim Laden — liegt die Datei
        // inzwischen woanders, gehört das Rating dorthin.
        let url = currentLocation(of: url)
        if let idx = tracks.firstIndex(where: { $0.url == url && !isUnavailable($0) }) {
            guard tracks[idx].rating != rating else { return }
            tracks[idx].rating = rating
            scheduleSave(tracks[idx])
            return
        }
        // Geladener Track, dessen Quelle gerade nicht angezeigt wird. Wie jeder
        // Edit am spielenden Track erst schreiben, wenn der Player die Datei
        // freigibt — bis dahin geparkt; den Scope hält `activeTrackToken`.
        // Eine schon geparkte Fassung (Edit vor dem Wechsel, Analyse) ist die
        // Basis, damit am Ende ein einziger Write alles enthält.
        guard let snapshot = loadedTrackSnapshot, snapshot.url == url,
              !isUnavailable(snapshot) else { return }
        var updated = orphanedSaves[url]?.track ?? snapshot
        guard updated.rating != rating else { return }
        updated.rating = rating
        loadedTrackSnapshot = updated
        unsavedTrackIDs.insert(updated.id)
        blockedByActivePlayer.insert(updated.id)
        park(updated)
    }

    /// Der noch nicht geschriebene Stand der Datei an `url`, oder `nil`, wenn
    /// Datei und Bibliothek übereinstimmen. Eine Listenzeile mit offenem Edit
    /// geht vor: sie ist während des Debounce neuer als eine geparkte Fassung.
    /// Ohne Zeile zählt die geparkte (Edit am Player-Kopf nach einem
    /// Quellenwechsel, Analyse-Ergebnis).
    private func unsavedState(for url: URL) -> Track? {
        if let row = trackInList(for: url), unsavedTrackIDs.contains(row.id) {
            return row
        }
        return orphanedSaves[url]?.track
    }

    /// Die Zeile des Tracks an `url` in der aktuellen Liste, falls vorhanden.
    func trackInList(for url: URL?) -> Track? {
        guard let url else { return nil }
        let location = currentLocation(of: url)
        return tracks.first(where: { $0.url == location })
    }

    /// Der geladene Track für den Player-Kopf: die Zeile aus der Liste, sonst
    /// ihr zuletzt bekannter Stand. `nil` für Dateien ausserhalb der
    /// Bibliothek — die zeigt der Kopf weiter mit Dateinamen und ohne Rating.
    func loadedTrack(for url: URL?) -> Track? {
        guard let url else { return nil }
        if let live = trackInList(for: url) { return live }
        if let snapshot = loadedTrackSnapshot, snapshot.url == currentLocation(of: url) {
            return snapshot
        }
        return nil
    }

    /// Merkt sich den aktuellen Stand des geladenen Tracks, solange er in der
    /// Liste steht. Holt dabei den Scope seiner Quelle nach, falls das beim
    /// Laden noch nicht ging (Datei aus dem Finder, Quelle erst danach
    /// angezeigt).
    func rememberLoadedTrack(_ track: Track) {
        guard let active = previousActiveURL, track.url == currentLocation(of: active) else { return }
        loadedTrackSnapshot = track
        if activeTrackToken == nil {
            activeTrackToken = scopes.token(for: track.url)
        }
    }

    // MARK: - Persistence

    /// Vom UI nach jeder Mutation aufrufen. Mehrere schnelle Aufrufe für
    /// denselben Track werden zu einem einzigen Schreibvorgang gebündelt.
    func scheduleSave(_ track: Track) {
        // Playlist-Eintrag ohne Datei: es gibt nichts zu schreiben.
        guard !isUnavailable(track) else { return }
        mirrorToDuplicates(track)
        unsavedTrackIDs.insert(track.id)
        pendingSaves[track.id]?.cancel()
        let debounce = saveDebounce
        // Token schon jetzt nehmen, nicht erst nach dem Debounce: der Edit
        // gehört zu der Quelle, die beim Tippen sichtbar war.
        let token = scopes.token(for: track.url)
        pendingSaves[track.id] = Task { [weak self, track, token] in
            defer { token?.release() }
            try? await Task.sleep(for: debounce)
            if Task.isCancelled { return }
            await self?.performSave(track)
        }
    }

    /// Manueller Speicher-Befehl (z. B. ⌘S oder Toolbar-Knopf): bricht das
    /// Debouncing ab und schreibt alle aktuell dirty Tracks sofort.
    func saveAllNow() {
        Task { [weak self] in await self?.saveAllNowAndWait() }
    }

    /// Wie `saveAllNow()`, kehrt aber erst zurück, wenn alles auf der Platte
    /// ist. Daran hängt der Beenden-Dialog: „Speichern" darf die App nicht
    /// beenden, bevor der letzte Tag-Write durch ist.
    ///
    /// Sequenziell, weil `TagLibTrackStore` die Schreibvorgänge ohnehin
    /// serialisiert — parallele Tasks brächten hier nichts ausser
    /// Unübersichtlichkeit.
    func saveAllNowAndWait() async {
        for (_, task) in pendingSaves { task.cancel() }
        pendingSaves.removeAll()
        let dirty = unsavedTrackIDs
        for id in dirty {
            guard let track = tracks.first(where: { $0.id == id }) else { continue }
            let token = scopes.token(for: track.url)
            await performSave(track)
            token?.release()
        }
    }

    /// Beim Beenden mit «Save»: alles schreiben, auch was am Player hängt.
    ///
    /// Edits am geladenen Track und geparkte Analyse-Ergebnisse warten sonst
    /// darauf, dass der Player die Datei freigibt — beim Beenden passiert das
    /// nie, und sie gingen verloren (2026-11-29). Der Aufrufer hält den Player
    /// vorher an (`AppDelegate.saveAll`), dann fällt hier die Sperre für den
    /// geladenen Track. Das atomare Ersetzen wäre auch bei laufendem Player
    /// sicher (`TagLibTrackStore.save(_:force:)`), angehalten liest er aber
    /// auch beim nicht-atomaren Ausweichweg auf Netz-Volumes nichts mehr.
    func saveAllBeforeQuit() async {
        await repository.setActiveTrack(nil)
        await saveAllNowAndWait()
        // Was danach noch geparkt ist, steht nicht (mehr) in der Liste:
        // Rating aus dem Player-Kopf nach einem Quellenwechsel, Analyse-
        // Ergebnisse. Jeder Eintrag hält seinen Scope über das eigene Token.
        let parked = orphanedSaves
        orphanedSaves.removeAll()
        for (url, entry) in parked {
            let token = entry.token ?? scopes.token(for: url)
            await performSave(entry.track)
            token?.release()
        }
    }

    /// Trägt das Änderungsdatum nach einem eigenen Write in die Liste ein.
    /// Sonst zeigt die Spalte «Modified» bis zum nächsten Scan den alten Stand
    /// — bei frisch heruntergeladenen Dateien oft ein Platzhalter wie
    /// 30.11.1979, obwohl BPM und Key längst in der Datei stehen (2026-12-05).
    /// Alle Zeilen derselben Datei, auch Duplikate in einer Playlist.
    private func noteWritten(_ url: URL, modified: Date) {
        for idx in tracks.indices where tracks[idx].url == url {
            tracks[idx].modifiedDate = modified
        }
        if loadedTrackSnapshot?.url == url {
            loadedTrackSnapshot?.modifiedDate = modified
        }
    }

    /// `announce: false` für Writes, die eine eigene Meldung haben (die
    /// Analyse meldet sich selbst, nicht noch einmal als Tag-Write).
    private func performSave(_ track: Track, announce: Bool = true) async {
        guard !isUnavailable(track) else { return }
        // Safety-Net: hält den Scope mindestens für die Dauer des
        // Schreibvorgangs fest, auch wenn der Aufrufer keinen Token hielt.
        let token = scopes.token(for: track.url)
        defer { token?.release() }
        do {
            let modified = try await repository.save(track, force: false)
            unsavedTrackIDs.remove(track.id)
            blockedByActivePlayer.remove(track.id)
            unpark(track)
            noteWritten(track.url, modified: modified)
            lastWriteError = nil
            if announce { announceTagsSaved(track) }
        } catch let error as TagLibTrackStore.StoreError {
            if case .fileInUse = error {
                // Track ist gerade im Player aktiv: roten Punkt stehen
                // lassen, Schreiben wird beim Entladen automatisch nachgeholt.
                // Zusätzlich über die URL parken, falls der Track bis dahin
                // nicht mehr in der Liste steht.
                blockedByActivePlayer.insert(track.id)
                park(track)
            } else {
                lastWriteError = error.localizedDescription
            }
        } catch {
            lastWriteError = error.localizedDescription
        }
        pendingSaves.removeValue(forKey: track.id)
    }

    func setActiveTrack(_ url: URL?) {
        let previous = previousActiveURL
        // Vor dem Umsetzen: wo die bisher geladene Datei jetzt liegt.
        let previousLocation = previous.map(currentLocation(of:))
        previousActiveURL = url
        if url != previous {
            loadedTrackRelocation = nil
            activeTrackToken?.release()
            activeTrackToken = url.flatMap { scopes.token(for: $0) }
            loadedTrackSnapshot = trackInList(for: url)
        }
        // Der Store sperrt die Datei dort, wo sie liegt — nach einem
        // Verschieben also am neuen Ort, nicht unter der Adresse des Players.
        let location = url.map(currentLocation(of:))
        Task { [weak self, repository, previous, previousLocation, url, location] in
            await repository.setActiveTrack(location)
            await MainActor.run {
                guard let self else { return }
                if let previous, let previousLocation, previous != url {
                    self.flushBlockedSaves(previousActiveURL: previousLocation)
                }
                self.flushOrphanedSaves(activeURL: location)
            }
        }
    }

    /// Verwirft alle offenen Writes für die Datei an `url`: Debounce, Sperre
    /// durch den Player, geparkte Fassung. Für Dateien, die weggezogen oder
    /// ersetzt werden — ein späterer Write ginge ins Leere oder in die falsche
    /// Datei.
    private func forgetPendingWrites(for url: URL) {
        let target = url.standardizedFileURL
        for row in tracks where row.url.standardizedFileURL == target {
            pendingSaves[row.id]?.cancel()
            pendingSaves.removeValue(forKey: row.id)
            unsavedTrackIDs.remove(row.id)
            blockedByActivePlayer.remove(row.id)
        }
        for key in orphanedSaves.keys where key.standardizedFileURL == target {
            guard let parked = orphanedSaves.removeValue(forKey: key) else { continue }
            parked.token?.release()
            unsavedTrackIDs.remove(parked.track.id)
            blockedByActivePlayer.remove(parked.track.id)
        }
    }

    /// Räumt beim Verschieben die offenen Saves der Datei an `url` ab und
    /// liefert den noch nicht geschriebenen Stand, umadressiert auf `dst` —
    /// der Aufrufer schreibt ihn dorthin. Synchron direkt nach dem `moveItem`
    /// aufrufen, damit kein Debounce mehr an die alte Adresse schreibt.
    ///
    /// Für den geladenen Track kommt `nil` zurück: Er wird nicht jetzt
    /// geschrieben (bei einem Move im selben Volume ist `dst` genau die Datei,
    /// die der Player liest), sondern unter `dst` geparkt und beim
    /// Track-Wechsel geschrieben. Ab hier zeigt `currentLocation` für die
    /// Player-Adresse auf `dst`.
    private func takeUnsavedState(movedFrom url: URL, to dst: URL) -> Track? {
        let state = unsavedState(for: url)
        forgetPendingWrites(for: url)

        var relocated = state
        relocated?.url = dst

        guard let active = previousActiveURL, currentLocation(of: active) == url else {
            return relocated
        }
        // Zurück an den Ladeort verschoben: keine Umleitung mehr nötig.
        loadedTrackRelocation = dst == active ? nil : dst
        loadedTrackSnapshot?.url = dst
        if let relocated {
            loadedTrackSnapshot = relocated
            park(relocated)
        }
        Task { [repository, dst] in await repository.setActiveTrack(dst) }
        return nil
    }

    /// Spielt zurückgestellte Schreibvorgänge ab, sobald der Player die Datei
    /// freigibt. Jedes ID-Match führt zu einem neuen `performSave` mit der
    /// aktuell im ViewModel hinterlegten Track-Version.
    private func flushBlockedSaves(previousActiveURL: URL) {
        let ids = blockedByActivePlayer.filter { id in
            tracks.first(where: { $0.id == id })?.url == previousActiveURL
        }
        for id in ids {
            guard let track = tracks.first(where: { $0.id == id }) else { continue }
            blockedByActivePlayer.remove(id)
            // Der Track steht noch in der Liste — die geparkte Kopie wäre
            // ein zweiter Write desselben Stands.
            var token: SecurityScope.Token?
            if let parked = orphanedSaves[track.url], parked.track.id == id {
                orphanedSaves.removeValue(forKey: track.url)
                token = parked.token
            }
            token = token ?? scopes.token(for: track.url)
            Task { [weak self, track, token] in
                defer { token?.release() }
                await self?.performSave(track)
            }
        }
    }

    // MARK: - Play-Count

    /// Inkrementiert den Play-Count des Tracks an `url` im DB-Cache und
    /// zieht den neuen Wert ins In-Memory-`tracks`-Array nach. Wird aus
    /// `ContentView.loadIntoPlayer` aufgerufen — also genau dann, wenn der
    /// Nutzer einen Track aus der Library in den Player lädt.
    func notePlay(forURL url: URL) {
        Task { [weak self, database] in
            guard let count = try? await database.incrementPlayCount(url: url) else { return }
            await MainActor.run {
                guard let self,
                      let idx = self.tracks.firstIndex(where: { $0.url == url })
                else { return }
                self.tracks[idx].playCount = count
            }
        }
    }

    /// Setzt die Play-Counts aller Tracks im aktuell ausgewählten Folder
    /// auf 0 (DB + In-Memory). Wird vom Toolbar-Knopf aufgerufen.
    func resetPlayCountsInCurrentFolder() {
        guard let folder = folderURL else { return }
        Task { [weak self, database] in
            try? await database.resetPlayCounts(inFolder: folder)
            await MainActor.run {
                guard let self else { return }
                for idx in self.tracks.indices {
                    self.tracks[idx].playCount = 0
                }
                self.announce(String(localized: "Play counts reset for “\(folder.lastPathComponent)”"))
            }
        }
    }

    // MARK: - Analyse

    /// Startet eine Analyse für `track`, wenn BPM oder Key fehlen, und wärmt
    /// in jedem Fall den Waveform-Cache vor (auch wenn BPM+Key komplett sind),
    /// damit beim späteren Anklicken die Welle sofort da ist. Ein zweiter
    /// Aufruf während laufender Audio-Analyse wird ignoriert.
    func analyzeIfNeeded(_ track: Track) {
        guard !isUnavailable(track) else { return }
        prefetchWaveform(track)

        // DJ-Mix: BPM und Key ergeben über einen ganzen Mix keinen Sinn, und
        // die Analyse würde Minuten und über ein Gigabyte Speicher kosten.
        // Ein ausdrücklicher `reanalyze` läuft weiterhin durch — wer es
        // trotzdem anstösst, hat sich dafür entschieden.
        guard !track.isLikelyDJMix else { return }

        let needsBPM = track.bpm == nil
        let needsKey = track.key == nil
        guard needsBPM || needsKey else { return }
        if analysesInFlight.contains(track.url) { return }

        analysesInFlight.insert(track.url)
        let preset = bpmPreset
        let analyzer = analyzer
        // Analyse liest die Datei und schreibt danach Tags — beides braucht
        // den Scope der Quelle, aus der der Track stammt. Wechselt der Nutzer
        // zwischendurch den Ordner, hält dieses Token ihn offen.
        let token = scopes.token(for: track.url)

        Task { [weak self, track, needsBPM, needsKey, preset, token] in
            defer {
                token?.release()
                self?.analysesInFlight.remove(track.url)
            }
            do {
                let result = try await analyzer.analyze(
                    url: track.url,
                    needsBPM: needsBPM,
                    needsKey: needsKey,
                    bpmRange: preset
                )
                let landedInList = await MainActor.run { [weak self] () -> Bool in
                    guard let self else { return true }
                    let landed = self.applyAnalysis(result, toRowFor: track.url)
                    // „Kein BPM gefunden" nur melden, solange der Track auch
                    // sichtbar ist. Sonst stünde in der Statuszeile eine
                    // Meldung über eine Datei aus dem verlassenen Ordner.
                    guard landed else { return false }
                    let gotBPM = result.bpm != nil
                    let gotKey = result.key != nil
                    if needsBPM && !gotBPM && needsKey && !gotKey {
                        self.lastAnalysisError = String(localized: "No BPM and no key detected: \(track.url.lastPathComponent)")
                    } else if needsBPM && !gotBPM {
                        self.lastAnalysisError = String(localized: "No BPM detected: \(track.url.lastPathComponent)")
                    } else if needsKey && !gotKey {
                        self.lastAnalysisError = String(localized: "No key detected: \(track.url.lastPathComponent)")
                    } else {
                        self.lastAnalysisError = nil
                    }
                    if gotBPM || gotKey { self.announceAnalyzed(track) }
                    return true
                }
                if !landedInList {
                    await self?.persistOrphanedAnalysis(result, forURL: track.url)
                }
            } catch {
                await MainActor.run {
                    self?.lastAnalysisError = error.localizedDescription
                }
            }
        }
    }

    /// Bulk-Trigger: stösst für jeden Track die Waveform-Vorberechnung an und
    /// — falls BPM oder Key fehlen — zusätzlich die Audio-Analyse. Der
    /// nil-Guard in `analyzeIfNeeded` sorgt dafür, dass die teure Analyse
    /// (OnsetTempoAnalyzer und ChromaKeyAnalyzer in einem Durchgang) nur dort läuft, wo
    /// wirklich etwas fehlt.
    /// Bei aktivem Filter nur die sichtbaren Tracks.
    func analyzeAllMissing() {
        for track in visibleTracks {
            analyzeIfNeeded(track)
        }
    }

    /// Verdoppelt bzw. halbiert den BPM-Wert manuell und persistiert die
    /// Änderung. Hilft bei einzelnen Tracks, bei denen die Analyse die Oktave
    /// daneben gegriffen hat (typisch: 71 statt 142, 176 statt 88).
    /// Tracks ohne BPM-Wert werden übersprungen.
    func scaleBPM(_ track: Track, factor: Double) {
        guard let idx = tracks.firstIndex(where: { $0.id == track.id }),
              let current = tracks[idx].bpm,
              current > 0 else { return }
        let updated = (current * factor * 10).rounded() / 10
        tracks[idx].bpm = updated
        scheduleSave(tracks[idx])
        onTrackAnalyzed?(tracks[idx])
    }

    /// Erzwingt eine komplette Neuanalyse (BPM + Key) für `track` — auch wenn
    /// bereits Werte vorhanden sind. Wird vom Re-Analyze-Befehl in der Library
    /// verwendet, wenn man den Auto-Werten nicht traut.
    func reanalyze(_ track: Track) {
        guard !isUnavailable(track) else { return }
        prefetchWaveform(track, force: true)
        if analysesInFlight.contains(track.url) { return }

        analysesInFlight.insert(track.url)
        let preset = bpmPreset
        let analyzer = analyzer
        let token = scopes.token(for: track.url)

        Task { [weak self, track, preset, token] in
            defer {
                token?.release()
                self?.analysesInFlight.remove(track.url)
            }
            do {
                let result = try await analyzer.analyze(
                    url: track.url,
                    needsBPM: true,
                    needsKey: true,
                    bpmRange: preset
                )
                let landedInList = await MainActor.run { [weak self] () -> Bool in
                    guard let self else { return true }
                    let landed = self.applyAnalysis(result, toRowFor: track.url)
                    // Siehe `analyzeIfNeeded`: keine Meldungen über Dateien,
                    // die gar nicht mehr angezeigt werden.
                    guard landed else { return false }
                    if result.bpm == nil && result.key == nil {
                        self.lastAnalysisError = String(localized: "No BPM and no key detected: \(track.url.lastPathComponent)")
                    } else {
                        self.lastAnalysisError = nil
                        self.announceAnalyzed(track)
                    }
                    return true
                }
                if !landedInList {
                    await self?.persistOrphanedAnalysis(result, forURL: track.url)
                }
            } catch {
                await MainActor.run {
                    self?.lastAnalysisError = error.localizedDescription
                }
            }
        }
    }

    /// Stellt sicher, dass die Waveform für `track` im Cache (Memory oder DB)
    /// liegt. Idempotent — pro URL läuft hoechstens ein Detached-Task. Ergebnis
    /// wird nicht verbraucht; `WaveformViewModel.setActiveURL` greift später
    /// auf dieselbe Cache-Instanz zu. Drosselt auf `maxConcurrentPrefetches`,
    /// überzählige Anfragen werden in einer FIFO-Queue abgearbeitet.
    private func prefetchWaveform(_ track: Track, force: Bool = false) {
        guard !isUnavailable(track) else { return }
        // DJ-Mixes nicht im Hintergrund vorrechnen: `PCMLoader` hält die
        // ganze Datei dekodiert im RAM (~1,3 GB bei zwei Stunden), und bis
        // zu drei Prefetches laufen parallel. Die Welle entsteht stattdessen
        // erst, wenn der Track wirklich in den Player geladen wird.
        guard force || !track.isLikelyDJMix else { return }

        let url = track.url
        guard !waveformPrefetchInflight.contains(url),
              !waveformPrefetchQueued.contains(url) else { return }
        waveformPrefetchQueue.append(url)
        waveformPrefetchQueued.insert(url)
        pumpWaveformPrefetchQueue()
    }

    private func pumpWaveformPrefetchQueue() {
        while waveformPrefetchInflight.count < Self.maxConcurrentPrefetches,
              !waveformPrefetchQueue.isEmpty {
            let url = waveformPrefetchQueue.removeFirst()
            waveformPrefetchQueued.remove(url)
            waveformPrefetchInflight.insert(url)
            let cache = waveformCache
            let token = scopes.token(for: url)
            Task.detached(priority: .utility) { [weak self, token] in
                defer { token?.release() }
                _ = try? await cache.waveform(for: url)
                await self?.finishWaveformPrefetch(url)
            }
        }
    }

    /// Gibt den Platz in der Prefetch-Drosselung wieder frei und lässt den
    /// nächsten Eintrag nachrücken.
    @MainActor
    private func finishWaveformPrefetch(_ url: URL) {
        waveformPrefetchInflight.remove(url)
        pumpWaveformPrefetchQueue()
    }

    /// Wirft die Prefetch-Queue weg (Inflight-Tasks laufen aus, ihre
    /// Ergebnisse landen einfach im Cache). Wird beim Folder-Wechsel
    /// aufgerufen, damit nicht weiter Wellen für die alte Quelle gerechnet
    /// werden.
    private func cancelPendingWaveformPrefetches() {
        waveformPrefetchQueue.removeAll()
        waveformPrefetchQueued.removeAll()
    }

    /// Analysisergebnisse landen direkt auf der Platte (ohne 600-ms-Debounce),
    /// damit Auto-Werte beim nächsten Programmstart vorhanden sind. Ist die
    /// Datei gerade im Player aktiv, lehnt der Store ab — `performSave`
    /// markiert sie dann für Nachschreiben beim nächsten Player-Wechsel.
    /// Trägt ein Analyse-Ergebnis in die sichtbare Zeile ein und schreibt es
    /// zurück. Gesucht wird über die **URL**: `Track.id` wird bei jedem Scan
    /// neu vergeben (`Track.init` vergibt eine frische UUID, kein Aufrufer
    /// übergibt je eine), überlebt also weder Ordnerwechsel noch Refresh.
    /// Über die URL landet ein spät eintreffendes Ergebnis auch dann richtig,
    /// wenn der Ordner zwischenzeitlich neu gescannt wurde.
    ///
    /// `false`, wenn es die Zeile nicht mehr gibt — dann übernimmt
    /// `persistOrphanedAnalysis`.
    @MainActor
    private func applyAnalysis(_ result: AnalysisCoordinator.Result, toRowFor url: URL) -> Bool {
        guard let idx = tracks.firstIndex(where: { $0.url == url && !isUnavailable($0) }) else { return false }
        var updated = tracks[idx]
        if let bpm = result.bpm { updated.bpm = bpm }
        if let key = result.key { updated.key = key }
        tracks[idx] = updated
        if result.bpm != nil || result.key != nil {
            persistAfterAnalysis(updated)
            onTrackAnalyzed?(updated)
        }
        return true
    }

    /// Sichert ein Ergebnis, dessen Track nicht mehr in der Liste steht —
    /// der Nutzer hat den Ordner gewechselt, refresht oder importiert,
    /// während die Analyse lief. Ohne das wäre die ganze Rechenarbeit weg und
    /// die Datei würde beim nächsten Besuch des Ordners erneut analysiert.
    ///
    /// Der aktuelle Stand wird **frisch aus dem Repository** geholt, statt die
    /// im Task eingefrorene Kopie zu schreiben: sonst überschriebe ein spätes
    /// Analyse-Ergebnis Tag-Edits, die der Nutzer zwischendurch gemacht hat.
    /// Aufgesetzt werden nur BPM und Key.
    private func persistOrphanedAnalysis(_ result: AnalysisCoordinator.Result, forURL url: URL) async {
        guard result.bpm != nil || result.key != nil else { return }
        let token = scopes.token(for: url)
        defer { token?.release() }

        guard var fresh = await repository.loadTrack(url: url) else { return }
        if let bpm = result.bpm { fresh.bpm = bpm }
        if let key = result.key { fresh.key = key }

        do {
            let modified = try await repository.save(fresh, force: false)
            noteWritten(fresh.url, modified: modified)
            lastWriteError = nil
        } catch let error as TagLibTrackStore.StoreError {
            if case .fileInUse = error {
                // Datei läuft gerade im Player. `blockedByActivePlayer` hilft
                // hier nicht — das geht über die Scan-ID, die es für diesen
                // Track nicht mehr gibt. Also über die URL parken und beim
                // nächsten Player-Wechsel nachholen.
                park(fresh)
            } else {
                lastWriteError = error.localizedDescription
            }
        } catch {
            lastWriteError = error.localizedDescription
        }
    }

    /// Schreibt geparkte Ergebnisse, sobald der Player die jeweilige Datei
    /// nicht mehr hält.
    private func flushOrphanedSaves(activeURL: URL?) {
        let due = orphanedSaves.filter { $0.key != activeURL }
        for (url, parked) in due {
            orphanedSaves.removeValue(forKey: url)
            blockedByActivePlayer.remove(parked.track.id)
            let track = parked.track
            let token = parked.token ?? scopes.token(for: url)
            Task { [weak self, track, token] in
                defer { token?.release() }
                await self?.performSave(track)
            }
        }
    }

    private func persistAfterAnalysis(_ track: Track) {
        mirrorToDuplicates(track)
        unsavedTrackIDs.insert(track.id)
        pendingSaves[track.id]?.cancel()
        pendingSaves[track.id] = nil
        let token = scopes.token(for: track.url)
        Task { [weak self, track, token] in
            defer { token?.release() }
            await self?.performSave(track, announce: false)
        }
    }
}

// MARK: - Meldungen

/// Eine Meldung unten rechts in der Statuszeile. `detail` steht nur im
/// Popover, das ein Klick öffnet (Hinweise zum Export, z. B. übersprungene
/// Einträge).
struct ActivityNotice: Equatable {
    enum Kind: Equatable {
        /// Tag-Write aus der Tabelle, dem Player-Kopf oder «Complete Tags».
        case tagsSaved
        /// BPM/Key-Analyse eines Tracks.
        case analyzed
        /// Einzelmeldung ohne Zusammenfassen (Export, Kopieren, …).
        case single
        /// Nichts passiert, aber kein Fehler — etwa «Nothing to export».
        case hint
    }

    let id = UUID()
    let kind: Kind
    let text: String
    var detail: String?
}

extension LibraryViewModel {
    /// Wie lange eine Meldung stehen bleibt. Jede weitere Meldung derselben
    /// Art verlängert sie.
    private static let noticeDuration: Duration = .seconds(10)

    /// Zeigt eine Einzelmeldung.
    func announce(_ text: String, detail: String? = nil, kind: ActivityNotice.Kind = .single) {
        noticeTitles = []
        show(ActivityNotice(kind: kind, text: text, detail: detail))
    }

    /// Meldet einen geschriebenen Track. Folgen weitere, solange die Meldung
    /// steht, wird daraus «Tags saved for 5 tracks».
    func announceTagsSaved(_ track: Track) {
        collect(track, kind: .tagsSaved) { titles in
            titles.count == 1
                ? String(localized: "Tags saved: \(titles[0])")
                : String(localized: "Tags saved for \(titles.count) tracks")
        }
    }

    /// Meldet eine abgeschlossene Analyse, zusammengefasst wie die Tag-Writes.
    func announceAnalyzed(_ track: Track) {
        collect(track, kind: .analyzed) { titles in
            titles.count == 1
                ? String(localized: "Analyzed: \(titles[0])")
                : String(localized: "Analyzed \(titles.count) tracks")
        }
    }

    /// «Artist - Title» für Meldungen zu einem einzelnen Track, ohne Artist
    /// nur der Titel. Dieselbe Form wie im M3U-`#EXTINF`.
    nonisolated static func noticeName(_ track: Track) -> String {
        let artist = track.artist.trimmingCharacters(in: .whitespaces)
        return artist.isEmpty ? track.displayTitle : "\(artist) - \(track.displayTitle)"
    }

    func dismissNotice() {
        noticeExpiry?.cancel()
        notice = nil
        noticeTitles = []
    }

    private func collect(_ track: Track, kind: ActivityNotice.Kind, text: ([String]) -> String) {
        if notice?.kind != kind { noticeTitles = [] }
        let title = Self.noticeName(track)
        if !noticeTitles.contains(title) { noticeTitles.append(title) }
        show(ActivityNotice(kind: kind, text: text(noticeTitles)))
    }

    private func show(_ newNotice: ActivityNotice) {
        notice = newNotice
        noticeExpiry?.cancel()
        let id = newNotice.id
        noticeExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDuration)
            guard !Task.isCancelled, let self, self.notice?.id == id else { return }
            self.notice = nil
            self.noticeTitles = []
        }
    }
}
