//
//  LibraryStore.swift
//  SetCraft iOS
//
//  Created by BeatBuehler on 03.06.2026.
//

import Foundation
import Observation
import os
import SetCraftCore

/// iOS-Pendant zum Mac-`LibraryViewModel`. Bewusst schlank gehalten: kein
/// Inline-Edit, kein Drag&Drop, kein NSOpenPanel. Der DocumentPicker wird aus
/// der View via `.fileImporter` ausgelöst und ruft `addFolder(url:)`.
@Observable
@MainActor
final class LibraryStore {
    /// `.error`, weil `log collect` nur `default` und `error` behält.
    private static let log = Logger(
        subsystem: "ch.buehler.beat.SetCraft", category: "LibraryStore"
    )

    var folders: [FolderRecord] = []

    /// ID der aktiven Quelle. Wird bei jeder Änderung mitgeschrieben, damit
    /// der nächste App-Start wieder denselben Ordner öffnet (siehe
    /// `restoreSavedFolders`).
    var selectedFolderID: String? {
        didSet {
            guard selectedFolderID != oldValue else { return }
            LastSelectedSource.id = selectedFolderID
        }
    }
    var tracks: [Track] = []
    var isScanning = false
    var lastError: String?

    /// Quelle, deren Bookmark sich beim letzten Versuch nicht auflösen liess
    /// (NAS ohne Netz). Die View zeigt dafür einen eigenen Leerzustand mit
    /// „Try again" — Pull-to-Refresh gibt es ohne Liste nicht.
    var unreachableFolderID: String?

    /// Name der Quelle, deren Zugriff gerade aufgelöst wird.
    private(set) var connectingSourceName: String?
    /// Zählt die Quellenwechsel, damit ein spätes Ergebnis einer verlassenen
    /// Quelle verworfen wird.
    private var selectionGeneration = 0

    /// Tracks, deren BPM-/Key-Analyse gerade läuft. Wird von der
    /// `TrackRowView` gelesen, um statt der BPM einen Spinner zu zeigen.
    var analyzing: Set<UUID> = []

    /// BPM-Bereichs-Heuristik (Verdoppeln/Halbieren). Default „universal".
    /// Auf iOS aktuell nicht in der UI änderbar — Mac-Toolbar-Preset wäre
    /// das Pendant, kommt ggf. später.
    var bpmPreset: BPMRangePreset = .universal

    enum SortField: String, CaseIterable, Identifiable {
        case title    = "Title"
        case artist   = "Artist"
        case bpm      = "BPM"
        case key      = "Key"
        case rating   = "Rating"
        case modified = "Modified"
        var id: String { rawValue }
    }

    /// Sort-Kriterium für die Anzeige. Persistiert über App-Sessions via
    /// UserDefaults. `tracks` selbst ist die Anzeige-Reihenfolge — Edits
    /// laufen in-place, ohne dass die Liste umsortiert wird. Re-Sort
    /// passiert nur, wenn der User explizit das Sort-Kriterium ändert
    /// (`didSet`), beim Pull-to-Refresh (siehe `refresh()`) oder am Ende
    /// eines Scans.
    var sortField: SortField = SortField(
        rawValue: UserDefaults.standard.string(forKey: "librarySortField") ?? ""
    ) ?? .title {
        didSet {
            UserDefaults.standard.set(sortField.rawValue, forKey: "librarySortField")
            applySortOrder()
        }
    }

    /// Wiedergabezustand für die Anzeige klingender Tonarten. Wird vom
    /// `PlayerStore` gesetzt, sobald sich das Master-Tempo ändert. Reiner
    /// Anzeige-Zustand — er beeinflusst nie, was in die Datei geschrieben
    /// wird (siehe Pflichtregel in `CLAUDE.md`).
    var soundingContext: SoundingContext = .none {
        didSet {
            guard soundingContext != oldValue, sortField == .key else { return }
            applySortOrder()
        }
    }

    /// Re-sortiert `tracks` in-place nach `sortField`. Sekundärer Sort nach
    /// Titel hält die Reihenfolge bei Gleichstand stabil. Wird vom
    /// `sortField`-didSet, vom Pull-to-Refresh und am Ende eines Scans
    /// aufgerufen.
    func applySortOrder() {
        tracks.sort { a, b in
            switch sortField {
            case .title:
                return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            case .artist:
                let cmp = a.artist.localizedCaseInsensitiveCompare(b.artist)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            case .bpm:
                let av = a.bpm ?? .greatestFiniteMagnitude
                let bv = b.bpm ?? .greatestFiniteMagnitude
                if av != bv { return av < bv }
                return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            case .key:
                // Bei gesetztem Master-Tempo nach dem klingenden Key sortieren,
                // sonst nach dem getaggten — die Sortierung muss dem folgen,
                // was in der Zeile steht.
                let av = soundingContext.isActive
                    ? a.keySortValue(in: soundingContext) : Self.keyOrder(a.key)
                let bv = soundingContext.isActive
                    ? b.keySortValue(in: soundingContext) : Self.keyOrder(b.key)
                if av != bv { return av < bv }
                return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            case .rating:
                // Absteigend: 5★ zuerst, ungerated (0★) zuletzt — DJ-Workflow
                // (Top-Tracks oben). Bei Gleichstand sekundär nach Titel.
                if a.rating.stars != b.rating.stars { return a.rating.stars > b.rating.stars }
                return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            case .modified:
                // Neueste zuerst — typischer DJ-Workflow (neu zugefügte Tracks
                // oben). nil-Werte landen ganz unten (distantPast).
                let av = a.modifiedDate ?? .distantPast
                let bv = b.modifiedDate ?? .distantPast
                if av != bv { return av > bv }
                return a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle) == .orderedAscending
            }
        }
    }

    private static func keyOrder(_ key: CamelotKey?) -> Int {
        guard let key else { return .max }
        // 1A < 1B < 2A < 2B < ... < 12B
        return (key.number - 1) * 2 + (key.mode == .minor ? 0 : 1)
    }

    private let database: DatabaseService
    private let repository: LibraryRepository
    private let analyzer = AnalysisCoordinator()
    private var scanTask: Task<Void, Never>?
    /// Hält den Security-Scoped Zugriff auf die aktive Quelle offen und zählt
    /// die laufenden Zugriffe mit. Beim Quellenwechsel wird der alte Scope nur
    /// abgemeldet — geschlossen wird er erst, wenn die letzte noch laufende
    /// Analyse bzw. der letzte Tag-Write sein Token zurückgibt. Ohne diese
    /// Zählung verliert ein Schreibvorgang mitten in der Operation den
    /// Dateizugriff (EPERM beim Rename, siehe `SecurityScope`).
    private let scopes = SecurityScopeRegistry()
    /// `restoreSavedFolders` ist als `.task`-Aufruf aus der Library-View
    /// verdrahtet. SwiftUI-TabView feuert `.task` bei jedem Tab-Wechsel
    /// neu — ohne diesen Guard würde jedes Wechsel zurück zur Library-Tab
    /// einen kompletten Re-Scan auslösen (tracks = [] → neu füllen).
    private var didRestoreFolders = false
    /// Markiert, ob `lastError` aktuell die Scan-Diagnostik trägt — sonst
    /// können wir nicht über die lokalisierten Varianten hinweg sauber
    /// unterscheiden, welche Message vom Scan gesetzt wurde.
    private var scanDiagnosticActive = false

    /// Saves, die der `TagLibTrackStore` verschoben hat: die Datei ist gerade
    /// im Player aktiv (`.fileInUse`) oder das Gerät ist gesperrt und der
    /// Share damit unerreichbar (`.deviceLocked`). Werden in `setActiveTrack`
    /// beim Track-Wechsel und in `drainPendingSaves` beim Entsperren
    /// nachgeholt.
    private var pendingSaves: [UUID: Track] = [:]

    init(database: DatabaseService, repository: LibraryRepository) {
        self.database = database
        self.repository = repository

        // Beim Entsperren nachholen, was der gesperrte Share abgewiesen hat.
        // Das betrifft vor allem die Auto-Analyse: sie läuft beim Laden jedes
        // Tracks, also auch mitten in einem Set mit dem iPhone in der Tasche.
        ProtectedDataMonitor.shared.onBecameAvailable { [weak self] in
            Task { @MainActor in await self?.drainPendingSaves() }
        }
    }

    /// Tracks, bei denen Artist oder Titel fehlt — die Kundschaft der
    /// Metadaten-Ergaenzung.
    var tracksMissingTags: [Track] {
        tracks.filter { $0.title.isEmpty || $0.artist.isEmpty }
    }

    /// Der DB-Actor dient der Metadaten-Kette als Cache fuer Katalog-Antworten.
    var catalogCache: CatalogResponseCache { database }

    /// Kandidaten fuer den Zwillings-Abgleich: **alle** je gescannten Tracks mit
    /// brauchbaren Tags, nicht nur die der offenen Quelle. Genau der wichtigste
    /// Fall liegt sonst ausserhalb — die rohe Kopie in einem Ordner, die
    /// saubere in einem anderen. Die Zeilen der offenen Quelle gewinnen, weil
    /// sie frischer sind.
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

    /// Uebernimmt die angehakten Felder eines Vorschlags und schreibt sie ueber
    /// den normalen Save-Pfad zurueck. Liefert `false`, wenn der Track nicht
    /// mehr in der Liste steht oder der Vorschlag nichts aendert.
    @discardableResult
    func applyMetadata(_ proposal: MetadataProposal) async -> Bool {
        guard let idx = tracks.firstIndex(where: { $0.url == proposal.url }) else { return false }
        let updated = proposal.applied(to: tracks[idx])
        guard updated != tracks[idx] else { return false }
        await updateTrack(updated)
        return true
    }

    /// Wird gerufen, wenn sich ein Track im Bestand geändert hat — Analyse,
    /// Metadaten-Fix, Rating von aussen.
    ///
    /// `PlayerStore.currentTrack` ist eine **Kopie** vom Ladezeitpunkt. Ohne
    /// diesen Kanal sieht die Liste den neuen Wert und der Player nicht: nach
    /// einer Analyse standen BPM und Key in der Bibliothek, im Player aber
    /// weiter „—", bis man den Track gewechselt und zurückgewechselt hatte.
    /// Der Mac löst dasselbe seit jeher über `onTrackAnalyzed`.
    var onTrackChanged: ((Track) -> Void)?

    /// Einziger Weg, einen Track im Bestand zu ersetzen — damit der Hook nicht
    /// beim nächsten neuen Schreibpfad wieder vergessen wird.
    private func replaceInList(_ track: Track) {
        if let idx = tracks.firstIndex(where: { $0.id == track.id }) {
            tracks[idx] = track
        }
        onTrackChanged?(track)
    }

    func isAnalyzing(trackID: UUID) -> Bool {
        analyzing.contains(trackID)
    }

    /// Stösst eine **vollständige** Re-Analyse (BPM + Key) für jeden
    /// geladenen Track an. Bewusst kein Skip-Wenn-Vorhanden-Guard: User
    /// hat sich aktiv für „alle analysieren" entschieden, und ohne echte
    /// Arbeit blitzen die Spinner nur für Mikrosekunden auf — wirkt
    /// wie ein Bug.
    func analyzeAll() {
        for track in tracks {
            let id = track.id
            Task { await analyze(trackID: id) }
        }
    }

    var selectedFolder: FolderRecord? {
        guard let id = selectedFolderID else { return nil }
        return folders.first(where: { $0.id == id })
    }

    // MARK: - Play-Count

    /// Inkrementiert den Play-Count des Tracks an `url` (DB + In-Memory).
    /// Wird vom `PlayerStore.load` bei jedem erfolgreichen Track-Load
    /// aufgerufen — analog zur Mac-`loadIntoPlayer`-Stelle.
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

    /// Setzt die Play-Counts aller Tracks des aktuell ausgewählten Folders
    /// auf 0. Aus dem ContentView-Source-Menü mit Bestätigungsdialog
    /// aufgerufen.
    func resetPlayCountsInCurrentFolder() async {
        // Während des Verbindens gehört `activeURL` noch zur vorigen Quelle.
        guard connectingSourceName == nil, let folderURL = selectedFolderURL else { return }
        try? await database.resetPlayCounts(inFolder: folderURL)
        for idx in tracks.indices {
            tracks[idx].playCount = 0
        }
    }

    /// URL des aktuell ausgewählten Folders über die Bookmark-Resolution in
    /// `scopes` — das ist die einzige Stelle, an der die echte Filesystem-URL
    /// der Quelle vorliegt (FolderRecord.url ist nur ein Anzeige-Pfad-String).
    private var selectedFolderURL: URL? {
        scopes.activeURL
    }

    /// Lädt alle gespeicherten Quellen beim App-Start und aktiviert die
    /// zuletzt benutzte — wie auf dem Mac. Ist die nicht mehr da, greift der
    /// Fallback auf die zuletzt hinzugefügte (`LastSelectedSource.resolve`).
    /// Idempotent: weitere Aufrufe (z. B. wenn SwiftUI das `.task` beim
    /// Tab-Wechsel neu feuert) sind ein No-op und triggern keinen Re-Scan.
    func restoreSavedFolders() async {
        guard !didRestoreFolders else { return }
        didRestoreFolders = true
        let saved = (try? await database.listFolders()) ?? []
        folders = saved
        if let target = LastSelectedSource.resolve(in: saved) {
            await selectFolder(id: target.id)
        }
    }

    /// Aus `.fileImporter` aufgerufen, nachdem der Nutzer einen Ordner gewählt
    /// hat (lokal, iCloud Drive oder ein in der Files-App gemountetes NAS).
    func addFolder(url: URL) async {
        // Auf iOS müssen wir den Security-Scope **vor** `bookmarkData` öffnen,
        // sonst wirft die iCloud-Drive-URL `NSURLBookmarkResolutionWithoutUIMask`
        // mit „Permission denied". DocumentPicker liefert die URL Security-Scoped,
        // aber inaktiv — wir aktivieren sie kurz, bookmarken, deaktivieren wieder.
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            // iOS-Bookmarks aus dem DocumentPicker sind bereits Security-Scoped,
            // daher KEIN `.withSecurityScope` (macOS-only Flag).
            let bookmark = try url.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            let record = FolderRecord(
                url: url,
                name: url.lastPathComponent,
                bookmarkData: bookmark
            )
            try await database.saveFolder(record)
            folders.append(record)
            await selectFolder(id: record.id)
        } catch {
            // Der Scope-Zustand bleibt in der Meldung — bei Sandbox-Problemen
            // auf externen Quellen ist er die entscheidende Information.
            lastError = String(localized: "Could not add the folder (scope=\(String(describing: didAccess))): \(error.localizedDescription)")
        }
    }

    /// Re-scannt die aktuell ausgewählte Quelle und wartet, bis der Stream
    /// durch ist. Wird vom Pull-to-Refresh in der Library-Liste aufgerufen,
    /// damit extern hinzugefügte/entfernte Dateien sichtbar werden.
    func refresh() async {
        guard let id = selectedFolderID else { return }
        await selectFolder(id: id)
        // selectFolder() startet einen neuen scanTask — auf dessen Ende
        // warten, damit der Pull-to-Refresh-Spinner nicht zu früh ausgeht.
        await scanTask?.value
    }

    /// Wechselt die aktive Quelle und wartet, bis ihr Zugriff steht oder
    /// gescheitert ist. Den Scan wartet es nicht ab.
    ///
    /// Das Bookmark löst `BookmarkResolver` im Hintergrund auf: Der Resolve
    /// geht über den FileProvider und kann bei einem NAS, das nicht antwortet,
    /// lange blockieren — auf dem MainActor stünde die App so lange still.
    ///
    /// Lässt es sich nicht auflösen, gibt es zwei Fälle wie auf dem Mac: Ist
    /// das Volume nachweislich da und nur der Ordner weg, wird die Quelle
    /// entfernt. Sonst (NAS unterwegs nicht erreichbar, oder unklar) bleibt sie
    /// ausgewählt, und der Nutzer entscheidet: erneut versuchen oder entfernen.
    func selectFolder(id: String?) async {
        selectionGeneration += 1
        let generation = selectionGeneration
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
        connectingSourceName = nil
        unreachableFolderID = nil
        tracks = []

        guard let id, let record = folders.first(where: { $0.id == id }) else {
            scopes.deactivate()
            selectedFolderID = nil
            return
        }
        // Der Scope der bisherigen Quelle bleibt offen, bis die neue steht oder
        // gescheitert ist: ein Tag-Write während des Verbindens braucht ihn.
        selectedFolderID = id
        lastError = nil
        connectingSourceName = record.name
        isScanning = true

        let result: Result<BookmarkResolver.Resolved, Error>
        do {
            result = .success(try await BookmarkResolver.resolve(record.bookmark_data))
        } catch {
            result = .failure(error)
        }
        // Inzwischen wurde eine andere Quelle gewählt.
        guard selectionGeneration == generation else { return }
        connectingSourceName = nil
        isScanning = false

        switch result {
        case .success(let resolved):
            guard scopes.activate(resolved.url) else {
                Self.log.error("Quelle \(record.name, privacy: .public): Zugriff verweigert")
                scopes.deactivate()
                unreachableFolderID = id
                return
            }
            scan(folder: resolved.url)

            if let refreshed = resolved.refreshedBookmark {
                var updated = record
                updated.bookmark_data = refreshed
                if let index = folders.firstIndex(where: { $0.id == id }) {
                    folders[index] = updated
                }
                try? await database.saveFolder(updated)
            }

        case .failure(BookmarkResolver.Failure.targetGone):
            Self.log.notice("Quelle \(record.name, privacy: .public) existiert nicht mehr, entfernt")
            scopes.deactivate()
            folders.removeAll { $0.id == id }
            selectedFolderID = nil
            lastError = String(
                localized: "‘\(record.name)’ no longer exists and was removed from the sources."
            )
            try? await database.deleteFolder(id: id)

        case .failure(let failure):
            var cause = failure
            if case BookmarkResolver.Failure.unreachable(let underlying) = failure { cause = underlying }
            let nsError = cause as NSError
            Self.log.error(
                "Bookmark für Quelle \(record.name, privacy: .public) nicht auflösbar: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) – \(nsError.localizedDescription, privacy: .public)"
            )
            scopes.deactivate()
            unreachableFolderID = id
        }
    }

    /// Persistiert einen geänderten Track (Rating / BPM / Key Edits aus dem
    /// Player oder Library-Swipe) in der Liste und schreibt ihn über das
    /// Repository zurück in Datei + DB-Cache. Wird `.fileInUse` zurückgemeldet
    /// (Datei ist gerade im Player aktiv), wird der Save in `pendingSaves`
    /// geparkt — `setActiveTrack` drained ihn beim nächsten Player-Wechsel,
    /// `flushPendingSaves` beim App-Backgrounding (siehe scenePhase-Hook).
    func updateTrack(_ track: Track) async {
        replaceInList(track)
        do {
            try await persistOrPark(track)
        } catch {
            lastError = String(localized: "Save failed: \(error.localizedDescription)")
        }
    }

    /// Einziger Schreibpfad in die Datei — und die Stelle, an der entschieden
    /// wird, ob ein Fehlschlag dem Nutzer gehört oder nur ein „später" ist.
    ///
    /// Zwei Gründe verschieben einen Save, statt ihn abzulehnen:
    /// `.fileInUse` (die Datei läuft gerade im Player) und `.deviceLocked`
    /// (das iPhone ist gesperrt, der Share liefert nicht — siehe
    /// `ProtectedDataMonitor`). Beide landen in `pendingSaves`;
    /// `setActiveTrack` holt sie beim nächsten Track-Wechsel nach,
    /// `drainPendingSaves` beim Entsperren, `flushPendingSaves` beim
    /// Backgrounding.
    ///
    /// Ein echter Fehler nimmt den Eintrag dagegen aus der Queue und fliegt
    /// weiter — sonst versuchte die App bis zum Appende immer wieder
    /// denselben aussichtslosen Write.
    private func persistOrPark(_ track: Track, force: Bool = false) async throws {
        let token = scopes.token(for: track.url)
        defer { token?.release() }
        do {
            try await repository.save(track, force: force)
            pendingSaves.removeValue(forKey: track.id)
        } catch let storeError as TagLibTrackStore.StoreError where storeError.isDeferrable {
            pendingSaves[track.id] = track
        } catch {
            pendingSaves.removeValue(forKey: track.id)
            throw error
        }
    }

    /// Nachholen, was wegen des gesperrten Geräts liegengeblieben ist.
    /// Ohne `force`: der Active-Track-Guard gilt weiter, der laufende Track
    /// wartet also bis zum nächsten Wechsel.
    func drainPendingSaves() async {
        for track in Array(pendingSaves.values) {
            try? await persistOrPark(track)
        }
    }

    /// Schreibt alle bisher als `.fileInUse` abgelehnten Saves jetzt mit
    /// `force: true` raus — Notbremse für App-Backgrounding, damit der User
    /// keine Edits verliert, wenn iOS die App suspendiert oder beendet,
    /// bevor der Player auf einen anderen Track wechselt. `replaceItemAt`
    /// ist atomar; die noch offene `AVAudioFile`-fd zeigt anschließend
    /// aufs alte inode und spielt weiter ohne Glitch.
    ///
    /// `force` überspringt nur den Active-Track-Guard. Ist das Gerät
    /// gesperrt, bleibt der Save auch hier liegen — gegen einen Share, der
    /// keine Session mehr aufbauen kann, hilft Zwang nicht.
    func flushPendingSaves() async {
        for track in Array(pendingSaves.values) {
            try? await persistOrPark(track, force: true)
        }
    }

    /// Vom PlayerStore aufgerufen, wenn ein neuer Track in den Player
    /// geladen wird. Der TagLibTrackStore-Active-Guard schützt damit
    /// gleichzeitig vor parallelen Schreibvorgängen auf die noch im Player
    /// gehaltene Datei. Bei jedem Wechsel werden zuvor blockierte Saves
    /// (von Tracks, die jetzt nicht mehr aktiv sind) nachgeholt.
    func setActiveTrack(_ url: URL?) async {
        await repository.setActiveTrack(url)

        for track in Array(pendingSaves.values.filter { $0.url != url }) {
            try? await persistOrPark(track)
        }
    }

    // MARK: - Löschen

    /// Verschiebt die Tracks in den Papierkorb und nimmt sie aus der Liste.
    /// Liefert die Tracks zurück, für die es hier keinen Papierkorb gibt —
    /// typisch auf SMB-/NAS-Quellen aus der Files-App. Der Aufrufer muss
    /// dafür „endgültig löschen?" bestätigen lassen und dann
    /// `deleteTracksPermanently(_:)` rufen; stillschweigend endgültig
    /// gelöscht wird nie.
    func moveTracksToTrash(_ tracks: [Track]) async -> (needsConfirmation: [Track], reason: String?) {
        guard !tracks.isEmpty else { return ([], nil) }
        // Die Dateien liegen in der aktiven Quelle — deren Scope muss über den
        // ganzen Lauf offen bleiben, auch wenn zwischendurch gewechselt wird.
        let token = scopes.tokenForActiveSource()
        defer { token?.release() }

        let report = await repository.moveToTrash(tracks)
        applyDeletion(report)
        return (report.trashUnavailable, report.trashFailureReason)
    }

    /// Löscht endgültig. Nur nach ausdrücklicher Bestätigung aufrufen.
    func deleteTracksPermanently(_ tracks: [Track]) async {
        guard !tracks.isEmpty else { return }
        let token = scopes.tokenForActiveSource()
        defer { token?.release() }

        let report = await repository.deletePermanently(tracks)
        applyDeletion(report)
    }

    /// Zieht die Liste und alle Nebenregister auf den Stand nach dem Löschen
    /// nach: geparkte Saves für verschwundene Dateien werden verworfen, sonst
    /// schreibt der nächste Player-Wechsel noch in eine Datei, die es nicht
    /// mehr gibt.
    private func applyDeletion(_ report: LibraryRepository.DeletionReport) {
        let removedIDs = Set(report.removed.map(\.id))
        if !removedIDs.isEmpty {
            for id in removedIDs {
                pendingSaves.removeValue(forKey: id)
                analyzing.remove(id)
            }
            tracks.removeAll { removedIDs.contains($0.id) }
        }

        guard !report.failures.isEmpty else {
            if !removedIDs.isEmpty {
                lastError = nil
                scanDiagnosticActive = false
            }
            return
        }
        let header = removedIDs.isEmpty
            ? String(localized: "Delete failed for \(report.failures.count):")
            : String(localized: "Removed \(removedIDs.count); \(report.failures.count) failed:")
        let lines = report.failures.map { "‘\($0.track.url.lastPathComponent)’: \($0.message)" }
        lastError = ([header] + lines).joined(separator: "\n")
        scanDiagnosticActive = false
    }

    /// Vergisst die Quelle. Dateien selbst bleiben unangetastet.
    func removeFolder(id: String) async {
        try? await database.deleteFolder(id: id)
        folders.removeAll { $0.id == id }
        if selectedFolderID == id {
            await selectFolder(id: folders.last?.id)
        }
    }

    /// Startet die Analyse (OnsetTempoAnalyzer für BPM, ChromaKeyAnalyzer für den Key) für einen Track (nur die noch fehlenden
    /// Werte). Resultate werden in `tracks` und über `LibraryRepository.save`
    /// auch in der Datei + DB-Cache aktualisiert. Wird vom Swipe-Trailing-
    /// Analyze in der Track-Liste aufgerufen.
    /// Analyse beim Öffnen eines Tracks, wenn die Werte nicht schon in den Tags
    /// stehen. Das ist die Regel aus `CLAUDE.md` („Automatische BPM- und
    /// Key-Analyse beim Öffnen") — der Mac erfüllt sie seit jeher über
    /// `analyzeIfNeeded`, auf iOS fehlte das Gegenstück schlicht. Angestossen
    /// aus `PlayerStore.performLoad`, also für jeden Track, der wirklich
    /// geöffnet wird.
    ///
    /// Anders als der vom Nutzer ausgelöste Weg wird hier **nur berechnet, was
    /// fehlt**, und ein DJ-Mix bleibt aussen vor: über einen ganzen Mix sagen
    /// BPM und Key wenig aus, und die Analyse kostet Minuten.
    func analyzeIfNeeded(_ track: Track) {
        guard !track.isLikelyDJMix else { return }
        guard track.bpm == nil || track.key == nil else { return }
        guard !analyzing.contains(track.id) else { return }
        let id = track.id
        Task { await analyze(trackID: id, force: false) }
    }

    /// `force: true` (Default) analysiert immer alles — so kommen Swipe und
    /// Menü herein, und Re-Analyze ist genau dann nützlich, wenn man den
    /// vorhandenen Werten misstraut. `force: false` rechnet nur die fehlenden
    /// Werte und ist der Weg für die automatische Analyse beim Öffnen.
    func analyze(trackID: UUID, force: Bool = true) async {
        guard !analyzing.contains(trackID),
              let track = tracks.first(where: { $0.id == trackID })
        else { return }

        let needsBPM = force || track.bpm == nil
        let needsKey = force || track.key == nil
        guard needsBPM || needsKey else { return }

        analyzing.insert(trackID)
        defer { analyzing.remove(trackID) }

        // Analyse liest die Datei und schreibt danach Tags — beides braucht
        // den Scope der Quelle, aus der der Track stammt. Wechselt der Nutzer
        // zwischendurch die Quelle, hält dieses Token ihn offen.
        let token = scopes.token(for: track.url)
        defer { token?.release() }

        do {
            // Gelesen wird aus der Wiedergabe-Kopie, wenn es eine gibt: der
            // gerade geöffnete Track liegt dort ohnehin lokal, und damit hängt
            // die Analyse nicht am FileProvider. Geschrieben wird weiterhin in
            // die QUELLE — die Kopie ist ein flüchtiger Puffer, keine Datei,
            // die Tags behalten dürfte.
            let readURL = PlaybackCache.shared.existingCopy(of: track.url) ?? track.url
            let result = try await analyzer.analyze(
                url: readURL,
                needsBPM: needsBPM,
                needsKey: needsKey,
                bpmRange: bpmPreset
            )
            guard result.bpm != nil || result.key != nil else { return }

            var updated = track
            if let bpm = result.bpm { updated.bpm = bpm }
            if let key = result.key { updated.key = key }

            // Re-find passiert in `replaceInList` — das tracks-Array könnte
            // sich zwischendurch verändert haben (laufender Scan, andere
            // Selektion).
            replaceInList(updated)
            try await persistOrPark(updated)
        } catch {
            lastError = String(localized: "Analysis failed: \(error.localizedDescription)")
        }
    }

    private func scan(folder: URL) {
        scanTask?.cancel()
        isScanning = true
        scanDiagnosticActive = false
        scanTask = Task { [weak self, repository] in
            // Das Verzeichnis-Listing wartet jetzt hier, nicht auf dem
            // MainActor — `isScanning` ist schon gesetzt, die Ladeanzeige
            // läuft also, während der FileProvider auflistet.
            let (stream, report) = await repository.scan(folder: folder)
            if Task.isCancelled { return }
            for await track in stream {
                if Task.isCancelled { break }
                // Sobald der erste Track ankommt, eine evtl. von einer
                // vorherigen leeren Scan-Runde stehengebliebene Diagnostik
                // wegräumen — sonst klebt der rote Hinweis über einer
                // funktionierenden Liste.
                if self?.scanDiagnosticActive == true {
                    self?.lastError = nil
                    self?.scanDiagnosticActive = false
                }
                self?.tracks.append(track)
            }
            // Abgebrochen heisst: eine andere Quelle ist dran, und deren
            // Ladeanzeige gehört nicht mehr diesem Scan.
            guard !Task.isCancelled else { return }
            self?.isScanning = false
            // Tracks während des Scans landen unsortiert am Ende — am Schluss
            // einmal in die aktuelle Sortierung bringen. Danach bleibt die
            // Reihenfolge stabil, bis der User explizit re-sortiert oder
            // ein Refresh läuft.
            self?.applySortOrder()
            // Wenn der Scan nichts gefunden hat, Diagnostik in lastError —
            // sonst rätselt der Nutzer, ob's am Picker, an iCloud, am
            // Filter oder am Pfad liegt.
            if self?.tracks.isEmpty == true {
                self?.lastError = String(localized: "Scan diagnostics · \(report.summary)")
                self?.scanDiagnosticActive = true
            }
        }
    }
}
