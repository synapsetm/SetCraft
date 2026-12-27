import AppKit
import SwiftUI
import SetCraftCore

struct LibraryView: View {
    @Bindable var library: LibraryViewModel
    /// Track, den der Player gerade holt — die Zeile zeigt solange einen
    /// Spinner in der Status-Spalte (wie `TrackRowView` auf iOS).
    var loadingURL: URL? = nil
    /// Track, der im Player steht — gespielt oder pausiert. Die Zeile zeigt
    /// in der Status-Spalte das Play-/Pause-Symbol (wie `TrackRowView` auf iOS).
    var currentURL: URL? = nil
    /// Engine spielt gerade ab. Steuert nur das Symbol der aktuellen Zeile.
    var isPlaying: Bool = false
    let onLoadInPlayer: (Track) -> Void

    /// Persistente Konfiguration von Spaltenreihenfolge und -sichtbarkeit.
    /// `TableColumnCustomization` schreibt automatisch JSON in den AppStorage-
    /// Schlüssel und liest beim Start daraus zurück. Sichtbarkeit wird per
    /// Kontextmenü auf den Header umgeschaltet, Reihenfolge per Drag.
    @AppStorage("librarytable.columns") private var columnsRaw: String = ""
    @State private var columnCustomization = TableColumnCustomization<Track>()
    @State private var showResetConfirm = false
    /// Tracks, die auf die Papierkorb-Bestätigung warten.
    @State private var pendingTrashTracks: [Track] = []
    @State private var showTrashConfirm = false
    /// Tracks, für die es hier keinen Papierkorb gibt — warten auf die
    /// zweite, ausdrückliche Bestätigung „endgültig löschen".
    @State private var pendingPermanentTracks: [Track] = []
    @State private var permanentReason: String?
    @State private var showPermanentConfirm = false
    /// Als DJ-Mix erkannte Tracks, für die eine ausdrückliche Analyse
    /// angefordert wurde und die auf die Rückfrage warten.
    @State private var pendingMixAnalysis: [Track] = []
    @State private var showMixAnalysisConfirm = false
    /// Lauf der Tag-Ergaenzung. Wird pro Aufruf neu gebaut, damit ein zweites
    /// Oeffnen nicht die Vorschlaege des letzten Laufs zeigt.
    @State private var fixModel: MetadataFixViewModel?
    @State private var fixScope: MetadataFixViewModel.Scope = .missing
    /// Fokus und Fensterzustand entscheiden, ob macOS die Auswahl in Amber
    /// (betont) oder grau zeichnet — siehe `ink(_:_:)`.
    @FocusState private var tableFocused: Bool
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: Theme.Metrics.sidebarWidth)
            Rectangle()
                .fill(Theme.Palette.border)
                .frame(width: 1)
            VStack(spacing: 0) {
                toolbar
                    .padding(.horizontal, Theme.Metrics.padding)
                    .padding(.vertical, 10)
                if library.soundingContext.isActive {
                    KeyShiftBanner()
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
                hairline
                table
                    .frame(maxHeight: .infinity)
                    // Bis der erste Track eintrifft, zeigte die Tabelle nur
                    // ihre Spaltenköpfe — bei einer Netzwerk-Quelle (SMB-Mount)
                    // minutenlang. Die Statuszeile unten dreht sich zwar, in der
                    // Mitte stand aber nichts. Als Overlay, damit die Spalten
                    // sichtbar bleiben und das Layout nicht springt.
                    .overlay {
                        if library.isFiltering, library.visibleTracks.isEmpty, !library.tracks.isEmpty {
                            ContentUnavailableView.search(text: library.filterText)
                        } else if let name = library.connectingSourceName {
                            ContentUnavailableView {
                                Label {
                                    Text("Opening “\(name)”…")
                                } icon: {
                                    ProgressView()
                                }
                            } description: {
                                Text("If a network drive does not respond, this can take a while. You can pick another source in the meantime.")
                            }
                        } else if let id = library.unreachableFolderID,
                                  let source = library.folders.first(where: { $0.id == id }) {
                            ContentUnavailableView {
                                Label("Source not reachable", systemImage: "wifi.exclamationmark")
                            } description: {
                                Text("“\(source.name)” is not reachable right now. Try again once the drive is connected, or remove the source. Your files are not touched.")
                            } actions: {
                                Button("Try again") { library.retryUnreachableSource() }
                                Button("Remove source", role: .destructive) {
                                    library.removeFolder(id: source.id)
                                }
                            }
                        } else if library.tracks.isEmpty, library.isScanning {
                            ContentUnavailableView {
                                Label {
                                    Text("Loading library…")
                                } icon: {
                                    ProgressView()
                                }
                            } description: {
                                Text("Reading the folder. With many tracks on a network source this can take a moment.")
                            }
                        }
                    }
                hairline
                statusBar
            }
        }
    }

    /// Quellen-Liste im B6-Stil: nummeriert, aktive Quelle mit Amber-Kante.
    /// Eigene Zeilen statt `List`, weil die System-Selektion (blaue Fläche)
    /// sich nicht durch die B6-Markierung ersetzen lässt. Der volle Pfad
    /// steht im Tooltip.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sources")
                .themeLabel()
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(library.folders.enumerated()), id: \.element.id) { index, folder in
                        sourceRow(folder, number: index + 1)
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    library.chooseFolder()
                } label: {
                    Label("Add folder…", systemImage: "plus")
                        .font(Theme.Typo.button)
                        .tracking(Theme.Typo.buttonTracking)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    library.choosePlaylist()
                } label: {
                    Image(systemName: "music.note.list")
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Import an M3U playlist as a source")
            }
            .padding(.horizontal, 22)
            .frame(height: Self.bottomBarHeight)
        }
    }

    private func sourceRow(_ folder: FolderRecord, number: Int) -> some View {
        let isActive = folder.id == library.selectedFolderID
        return Button {
            Task { await library.selectFolder(id: folder.id) }
        } label: {
            HStack(spacing: 10) {
                Text(String(format: "%02d", number))
                    .font(Theme.Typo.bodyNumeric)
                    .foregroundStyle(isActive ? Theme.Palette.accent : Theme.Palette.textMuted)
                if folder.kind == .playlist {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 11))
                        .foregroundStyle(isActive ? Theme.Palette.accent : Theme.Palette.textMuted)
                }
                Text(folder.name)
                    .font(isActive ? Theme.Typo.body.weight(.semibold) : Theme.Typo.body)
                    .foregroundStyle(Theme.Palette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 22)
            .frame(height: 36)
            .background(isActive ? Theme.Palette.selection : .clear)
            .overlay(alignment: .leading) {
                if isActive {
                    Rectangle()
                        .fill(Theme.Palette.accent)
                        .frame(width: Theme.Metrics.selectionEdge)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(folder.displayURL.path)
        .contextMenu {
            Button("Remove source", role: .destructive) {
                library.removeFolder(id: folder.id)
            }
        }
    }

    /// Filterfeld im B6-Stil. Esc leert es.
    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.Palette.textMuted)
            TextField("Filter \(library.tracks.count) tracks", text: $library.filterText)
                .textFieldStyle(.plain)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Palette.text)
                .onExitCommand { library.filterText = "" }
            if library.isFiltering {
                Button {
                    library.filterText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Palette.textMuted)
                }
                .buttonStyle(.plain)
                .help("Clear filter")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Theme.Metrics.toolbarHeight)
        .background(Theme.Palette.surface,
                    in: RoundedRectangle(cornerRadius: Theme.Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.Metrics.radius)
            .strokeBorder(Theme.Palette.border, lineWidth: 1))
        .frame(minWidth: 160, maxWidth: 320)
    }

    private var toolbarButton: ThemeButtonStyle {
        ThemeButtonStyle(height: Theme.Metrics.toolbarHeight)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            filterField

            Button {
                library.analyzeAllMissing()
            } label: {
                // Bewusst nur der Befehl — was gerade läuft, steht in der
                // Statuszeile. Ein Knopf, der unter dem Cursor vom Befehl zur
                // Fortschrittsanzeige wird, wechselt seine Identität; und die
                // laufende Analyse ist ordnerübergreifend, während die Toolbar
                // sonst durchweg den aktuellen Ordner meint.
                let missing = library.missingAnalysisCount
                Text(missing > 0 ? "Analyze missing (\(missing))" : "Analyze")
            }
            .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight, kind: .accentOutline))
            .disabled(library.missingAnalysisCount == 0)

            Menu {
                ForEach(BPMRangePreset.allCases) { preset in
                    Button {
                        library.bpmPreset = preset
                    } label: {
                        if library.bpmPreset == preset {
                            Label(preset.displayName, systemImage: "checkmark")
                        } else {
                            Text(preset.displayName)
                        }
                    }
                }
            } label: {
                Text("BPM: \(library.bpmPreset.displayName)")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(toolbarButton)
            .fixedSize()
            .help("Expected BPM range for the octave correction")

            Spacer(minLength: 8)

            // Tag-Ergänzung bleibt sichtbar: rot als Hinweis, solange Tags
            // fehlen, sonst neutral.
            let missingTags = library.tracksMissingTags.count
            Button {
                openFixSheet(scope: missingTags == 0 ? .all : .missing)
            } label: {
                Text(missingTags > 0 ? "Complete tags (\(missingTags))" : "Complete tags")
            }
            .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight,
                                          kind: missingTags > 0 ? .issue : .standard))
            .disabled(library.tracks.isEmpty)
            .help("Derive artist and title from filenames, folder patterns and Discogs")

            Menu {
                Button("Refresh", systemImage: "arrow.triangle.2.circlepath") {
                    library.refresh()
                }
                .disabled(!library.canRefresh)
                .help("Re-scan the current source and re-apply the sort order")

                Button("Re-analyze", systemImage: "arrow.clockwise") {
                    // Ganze Selektion, nicht nur ein Track: `selectedTrack`
                    // liefert ein beliebiges Element aus dem Auswahl-Set —
                    // bei Mehrfachselektion wurde also eine zufällige Datei
                    // analysiert und die anderen fünf blieben liegen.
                    requestReanalyze(library.selectedTracks)
                }
                .disabled(library.selectedTracks.isEmpty)
                .help("Force a fresh BPM/key analysis for the selected tracks")

                Divider()

                Button("Reset plays", systemImage: "arrow.counterclockwise.circle") {
                    showResetConfirm = true
                }
                .disabled(library.folderURL == nil || library.tracks.isEmpty)
                .help("Reset the play counter for every track in this source")

                Divider()

                Button("Export as M3U8…", systemImage: "square.and.arrow.up") {
                    library.exportPlaylist()
                }
                .disabled(library.tracks.isEmpty || library.isScanning)
                .help("Save the visible list, or the selection, as an M3U8 playlist")

                Button("Export as CSV…", systemImage: "tablecells") {
                    library.exportCSV()
                }
                .disabled(library.tracks.isEmpty || library.isScanning)
                .help("Save the visible list, or the selection, as a table. With a global master tempo, an extra column shows the key each track sounds in.")
            } label: {
                Label("More actions", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(ThemeButtonStyle(width: 40, height: Theme.Metrics.toolbarHeight))
            .help("More actions")
            .confirmationDialog(
                "Reset play counts for this source?",
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button("Reset", role: .destructive) {
                    library.resetPlayCountsInCurrentFolder()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let folder = library.folderURL {
                    Text("All \(library.tracks.count) tracks in “\(folder.lastPathComponent)” will have their play count set back to 0.")
                }
            }
        }
    }

    /// Statuszeile unter der Tabelle im B6-Label-Stil, z. B.
    /// «53 TRACKS · 16 WITHOUT BPM · RANGE 75–185»; Fehler-Chips rechts.
    /// Die fixe Höhe ist gespiegelt zum „Add folder…"-Balken in der Sidebar,
    /// damit beide auf einer Linie liegen und die Bar nach Scan-Ende nicht
    /// schrumpft.
    private var statusBar: some View {
        let hasTrackCount = library.isScanning || !library.tracks.isEmpty
        return HStack(spacing: 8) {
            HStack(spacing: 0) {
                if library.isScanning {
                    Text("\(library.tracks.count) found")
                } else if library.isFiltering {
                    Text("\(library.visibleTracks.count) of \(library.tracks.count) tracks")
                } else if !library.tracks.isEmpty {
                    Text("\(library.tracks.count) tracks")
                }
                if !library.isScanning, library.isPlaylistSource {
                    let missing = library.playlistMissingCount
                    if missing > 0 {
                        Text(verbatim: " · ")
                        Text("\(missing) missing")
                    }
                    let noAccess = library.playlistNoAccessCount
                    if noAccess > 0 {
                        Text(verbatim: " · ")
                        Text("\(noAccess) no access")
                    }
                }
                if !library.isScanning, !library.tracks.isEmpty {
                    let withoutBPM = library.visibleTracks.lazy.filter { $0.bpm == nil }.count
                    if withoutBPM > 0 {
                        Text(verbatim: " · ")
                        Text("\(withoutBPM) without BPM")
                    }
                    let range = library.bpmPreset.range
                    Text(verbatim: " · ")
                    Text("Range \(Int(range.lowerBound))–\(Int(range.upperBound))")
                }
            }
            // Wie `themeLabel()`, aber beim Laden blau wie auf iOS: das
            // graue Label ging dabei zu leicht unter.
            .font(Theme.Typo.label)
            .tracking(Theme.Typo.labelTracking)
            .textCase(.uppercase)
            .foregroundStyle(library.isScanning ? Theme.Palette.scanning : Theme.Palette.textMuted)
            .lineLimit(1)
            if library.isScanning {
                ProgressView()
                    .controlSize(.small)
            }

            // Laufende Analysen — bewusst über alle Quellen hinweg gezählt:
            // die Warteschlange ist global und arbeitet nach einem
            // Ordnerwechsel weiter. Deshalb durch einen Trenner von der
            // Track-Zahl abgesetzt: die beiden Angaben meinen nicht dasselbe.
            if library.pendingAnalysisCount > 0 {
                if hasTrackCount { statusSeparator }
                ProgressView()
                    .controlSize(.small)
                // Laufende Arbeit blau, wie die Angabe beim Laden. Nicht über
                // `themeLabel()`: dessen Grau sässe innen und gewänne.
                Text("in analysis: \(library.pendingAnalysisCount)")
                    .font(Theme.Typo.label)
                    .tracking(Theme.Typo.labelTracking)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.Palette.scanning)
            }

            Spacer()

            if library.isPlaylistSource, !library.isScanning, library.playlistNoAccessCount > 0 {
                Button("Allow access…") {
                    library.requestPlaylistAccess()
                }
                .buttonStyle(ThemeButtonStyle(height: 22, kind: .accentOutline))
                .help("Grant access to the folder with the tracks that can't be loaded")
            }

            // Abgeschlossene Aktivitäten und Fehler, rechtsbündig. Die
            // Meldung blendet sich selbst aus, Fehler bleiben, bis etwas
            // gelingt oder man sie im Popover schliesst.
            if let notice = library.notice {
                StatusChip(
                    text: notice.text,
                    detail: notice.detail,
                    tint: notice.kind == .hint ? Theme.Palette.keyAmbiguous : Theme.Palette.notice,
                    onDismiss: { library.dismissNotice() }
                )
                .id(notice.id)
                .transition(.opacity)
            }
            if let error = library.lastWriteError {
                StatusChip(text: error, tint: Theme.Palette.issueText) {
                    library.lastWriteError = nil
                }
            }
            if let error = library.lastAnalysisError {
                StatusChip(text: error, tint: Theme.Palette.keyAmbiguous) {
                    library.lastAnalysisError = nil
                }
            }
            if let error = library.lastLibraryError {
                StatusChip(text: error, tint: Theme.Palette.issueText) {
                    library.lastLibraryError = nil
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: library.notice)
        .padding(.horizontal, Theme.Metrics.padding)
        .frame(height: Self.bottomBarHeight)
    }

    /// Senkrechter Trenner zwischen zwei Angaben der Statuszeile. Kurz
    /// gehalten, damit er die Zeile gliedert, ohne sie zu zerschneiden.
    private var statusSeparator: some View {
        Rectangle()
            .fill(Theme.Palette.borderStrong)
            .frame(width: 1, height: 12)
    }

    private var hairline: some View {
        Rectangle()
            .fill(Theme.Palette.border)
            .frame(height: 1)
    }

    /// Gemeinsame Höhe für die beiden unteren Bars: „Add folder…" links
    /// in der Sidebar und die Status-Bar rechts unter der Tabelle. Damit
    /// liegen sie pixel-exakt auf einer Linie, unabhängig vom aktuellen
    /// Inhalt (Caption-Text, ProgressView, leer …).
    private static let bottomBarHeight: CGFloat = 32

    private var table: some View {
        Table(
            of: Track.self,
            selection: $library.selectedTrackIDs,
            sortOrder: $library.sortOrder,
            columnCustomization: $columnCustomization
        ) {
            // Aufgeteilt in Gruppen, weil SwiftUIs Table-ViewBuilder pro
            // direktem Kind nur bis ca. zehn Spalten unterstützt.
            primaryColumns
            metadataColumns
            fileInfoColumns
            tailColumns
        } rows: {
            // Eigene Rows-Builder, damit jede Zeile via `.draggable(URL)`
            // mitsamt Multi-Selection in den Finder gezogen werden kann.
            // Achtung: Finder macht daraus immer einen **Copy** — SwiftUIs
            // `.itemProvider` kann keinen `NSFilePromiseProvider` liefern
            // (kein Bridge zwischen NSPasteboardWriting und NSItemProvider-
            // Writing), und echte Move-Semantik bräuchte eine AppKit-Tabelle
            // mit `beginDraggingSession`. Drop-IN behandelt den daraus
            // entstehenden „File exists"-Fall (siehe `importDroppedFiles`).
            ForEach(library.visibleTracks) { track in
                TableRow(track)
                    .draggable(track.url)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            // Drop auf der Tabelle = "in den aktuell angezeigten Ordner".
            // Same-Volume → Move, cross-Volume → Copy (Foundation kann
            // beides). Den globalen ContentView-Drop für „Track in den
            // Player laden" lassen wir am ContentView; SwiftUI nimmt den
            // innersten Drop-Receiver, also gewinnt diese Tabelle.
            library.importDroppedFiles(urls)
            return true
        }
        .onAppear { restoreColumnCustomization() }
        .onChange(of: columnCustomization) { _, _ in persistColumnCustomization() }
        // Spalten-Klick ändert nur `sortOrder` — Daten erst hier nachziehen.
        // Tag-Edits laufen über `update(...)` und mutieren `tracks` in-place,
        // ohne den Sort anzuwerfen — der editierte Eintrag bleibt damit dort
        // stehen, wo der User ihn gerade angefasst hat.
        .onChange(of: library.sortOrder) { _, _ in library.applySortOrder() }
        // B6: ruhiger dunkler Grund ohne Zebrastreifen, Zeilen 32 pt. Die
        // Auswahlfarbe bestimmt weiterhin das System (siehe B6-Spec, 6b).
        .focused($tableFocused)
        .font(Theme.Typo.body)
        .alternatingRowBackgrounds(.disabled)
        .scrollContentBackground(.hidden)
        .background(Theme.Palette.background)
        .environment(\.defaultMinListRowHeight, Theme.Metrics.rowHeight)
        .contextMenu(forSelectionType: Track.ID.self) { ids in
            Button("Load in player") {
                loadFirst(ids)
            }
            .disabled(ids.isEmpty)
            Button("Re-analyze") {
                reanalyzeAll(ids)
            }
            .disabled(ids.isEmpty)
            Divider()
            Button("Double BPM (×2)") {
                scaleBPM(ids, factor: 2)
            }
            .disabled(ids.isEmpty)
            Button("Halve BPM (÷2)") {
                scaleBPM(ids, factor: 0.5)
            }
            .disabled(ids.isEmpty)
            Button("BPM ×1.5 (triplet fix)") {
                scaleBPM(ids, factor: 1.5)
            }
            .disabled(ids.isEmpty)
            Button("BPM ÷1.5 (triplet fix)") {
                scaleBPM(ids, factor: 2.0 / 3.0)
            }
            .disabled(ids.isEmpty)
            Button("Complete tags…") {
                openFixSheet(scope: .selection)
            }
            .disabled(ids.isEmpty)
            Divider()
            Button("Move to Folder…") {
                moveToFolder(ids)
            }
            .disabled(ids.isEmpty)
            Button("Copy to Folder…") {
                copyToFolder(ids)
            }
            .disabled(ids.isEmpty)
            Divider()
            Button("Delete…", role: .destructive) {
                requestDelete(ids)
            }
            .disabled(ids.isEmpty)
        } primaryAction: { ids in
            loadFirst(ids)
        }
        .sheet(isPresented: Binding(
            get: { fixModel != nil },
            set: { if !$0 { fixModel = nil } }
        )) {
            if let fixModel {
                MetadataFixSheet(model: fixModel, initialScope: fixScope) {
                    self.fixModel = nil
                }
            }
        }
        .confirmationDialog(
            trashConfirmTitle,
            isPresented: $showTrashConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                let victims = pendingTrashTracks
                pendingTrashTracks = []
                Task {
                    // Volumes ohne Papierkorb (SMB/NAS) melden sich hier
                    // zurück — dann fragen wir ein zweites Mal, statt
                    // stillschweigend endgültig zu löschen.
                    let (needsConfirmation, reason) = await library.moveTracksToTrash(victims)
                    guard !needsConfirmation.isEmpty else { return }
                    pendingPermanentTracks = needsConfirmation
                    permanentReason = reason
                    showPermanentConfirm = true
                }
            }
            Button("Cancel", role: .cancel) { pendingTrashTracks = [] }
        } message: {
            Text("Removed from disk, not just from the library.")
        }
        .confirmationDialog(
            permanentConfirmTitle,
            isPresented: $showPermanentConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Permanently", role: .destructive) {
                let victims = pendingPermanentTracks
                pendingPermanentTracks = []
                Task { await library.deleteTracksPermanently(victims) }
            }
            Button("Cancel", role: .cancel) { pendingPermanentTracks = [] }
        } message: {
            Text(permanentConfirmMessage)
        }
        .confirmationDialog(
            mixAnalysisTitle,
            isPresented: $showMixAnalysisConfirm,
            titleVisibility: .visible
        ) {
            Button("Analyze") {
                let tracks = pendingMixAnalysis
                pendingMixAnalysis = []
                for track in tracks { library.reanalyze(track) }
            }
            Button("Cancel", role: .cancel) { pendingMixAnalysis = [] }
        } message: {
            Text("BPM and key say little about a whole mix, and the analysis takes several minutes per file.")
        }
    }

    private func openFixSheet(scope: MetadataFixViewModel.Scope) {
        fixScope = scope
        fixModel = MetadataFixViewModel(library: library)
    }

    private var trashConfirmTitle: String {
        if pendingTrashTracks.count == 1, let track = pendingTrashTracks.first {
            return String(localized: "Move “\(track.displayTitle)” to the Trash?")
        }
        return String(localized: "Move \(pendingTrashTracks.count) tracks to the Trash?")
    }

    private var permanentConfirmTitle: String {
        pendingPermanentTracks.count == 1
            ? String(localized: "Delete this file permanently?")
            : String(localized: "Delete \(pendingPermanentTracks.count) files permanently?")
    }

    private var permanentConfirmMessage: String {
        let reason = permanentReason ?? String(localized: "The Trash is not available on this volume.")
        return reason + "\n\n" + String(localized: "Permanent deletion cannot be undone.")
    }

    // MARK: - Spaltengruppen

    /// Schriftfarbe einer Zelle. In einer aktiv markierten Zeile (Amber-
    /// Fläche des App-Akzents) einheitlich `onAccent` — feste Farben wie
    /// Amber-Titel, Key-Farben oder Grau passt macOS dort nicht an, sie
    /// wären auf Amber unlesbar. Bei grauer Auswahl (Fenster oder Tabelle
    /// ohne Fokus) bleiben die normalen Farben.
    private func ink(_ track: Track, _ color: Color) -> Color {
        inkOverride(track) ?? color
    }

    private func inkOverride(_ track: Track) -> Color? {
        if library.isUnavailable(track) { return Theme.Palette.textMuted }
        let emphasized = tableFocused && controlActiveState != .inactive
        return emphasized && library.selectedTrackIDs.contains(track.id)
            ? Theme.Palette.onAccent : nil
    }

    /// Spaltenkopf im B6-Stil: klein, gesperrt, in Grossbuchstaben. Als
    /// `Text`, weil `TableColumn` nur einen `Text` als Kopf annimmt —
    /// `.textCase` ist dort nicht verfügbar, deshalb `localizedUppercase`.
    private func header(_ title: LocalizedStringResource) -> Text {
        Text(String(localized: title).localizedUppercase)
            .font(Theme.Typo.label)
            .tracking(Theme.Typo.labelTracking)
            .foregroundStyle(Theme.Palette.textMuted)
    }

    @TableColumnBuilder<Track, KeyPathComparator<Track>>
    private var primaryColumns: some TableColumnContent<Track, KeyPathComparator<Track>> {
        TableColumn("●") { track in
            if track.url == loadingURL {
                ProgressView()
                    .controlSize(.mini)
                    .help("Loading track")
            } else if track.url == currentURL {
                // Ungespeicherte Änderungen bleiben auch hier sichtbar: dann
                // in Rot statt Orange, mit dem passenden Tooltip.
                let unsaved = library.unsavedTrackIDs.contains(track.id)
                Image(systemName: isPlaying ? "play.fill" : "pause.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(ink(track, unsaved ? Theme.Palette.issueText : Theme.Palette.accent))
                    .help(unsaved ? "Unsaved changes" : (isPlaying ? "Playing" : "Paused"))
            } else if let status = library.playlistStatus(for: track), status.fileURL == nil {
                PlaylistStatusIcon(status: status, rawLine: library.playlistEntryLine(for: track))
            } else {
                Circle()
                    .fill(library.unsavedTrackIDs.contains(track.id) ? Theme.Palette.issueText : Color.clear)
                    .frame(width: 8, height: 8)
                    .help(library.unsavedTrackIDs.contains(track.id) ? "Unsaved changes" : "")
            }
        }
        .width(14)
        .customizationID("status")
        .disabledCustomizationBehavior([.visibility, .reorder])

        // Nur bei Playlist-Quellen, direkt nach der Status-Spalte: die
        // Playlist-Position ist dort die Hauptordnung. In Ordnern hätte die
        // Spalte keine Werte.
        if library.isPlaylistSource {
            TableColumn(header("#"), value: \.playlistIndexSortable) { track in
                Text(track.playlistIndex.map(String.init) ?? "")
                    .monospacedDigit()
                    .foregroundStyle(ink(track, Theme.Palette.textMuted))
            }
            .width(min: 28, ideal: 32, max: 50)
            .customizationID("playlistIndex")
        }

        TableColumn(header("Plays"), value: \.playCount) { track in
            Text(track.playCount == 0 ? "—" : String(track.playCount))
                .monospacedDigit()
                .foregroundStyle(ink(track, track.playCount == 0 ? Theme.Palette.textMuted : Theme.Palette.text))
        }
        .width(min: 45, ideal: 45, max: 70)
        .customizationID("plays")

        TableColumn(header("Title"), value: \.title) { track in
            TextField("Title", text: binding(track, \.title))
                .textFieldStyle(.plain)
                .foregroundStyle(ink(track, track.url == currentURL ? Theme.Palette.accent : Theme.Palette.text))
        }
        .customizationID("title")
        .disabledCustomizationBehavior(.visibility)

        TableColumn(header("Artist"), value: \.artist) { track in
            TextField("Artist", text: binding(track, \.artist))
                .textFieldStyle(.plain)
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
        }
        .customizationID("artist")

        // Direkt nach Artist (Wunsch 2026-11-29). Die Reihenfolge hier gilt
        // nur für Installationen ohne gespeicherte Anpassung — wer Spalten
        // schon verschoben hat, behält seine Ordnung (`librarytable.columns`).
        TableColumn(header("Time"), value: \.durationSeconds) { track in
            Text(formatTime(track.durationSeconds))
                .monospacedDigit()
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
        }
        .width(min: 50, ideal: 50, max: 70)
        .customizationID("time")

        TableColumn(header("BPM"), value: \.bpmSortable) { track in
            HStack(spacing: 4) {
                TextField("BPM", text: bpmBinding(for: track))
                    .textFieldStyle(.plain)
                    .foregroundStyle(ink(track, Theme.Palette.text))
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                // Spinner solange die Analyse läuft — auch bei Re-Analyze,
                // wenn schon ein alter Wert in der Zelle steht. Der bleibt
                // sichtbar, bis die neue Berechnung fertig ist.
                if library.isAnalyzing(track) {
                    ProgressView().controlSize(.mini)
                } else if track.bpm == nil, track.isLikelyDJMix {
                    // Erklärt die leere Zelle: hier wurde bewusst nicht
                    // analysiert, es hängt nichts.
                    Text("Mix")
                        .font(.caption2)
                        .foregroundStyle(ink(track, Theme.Palette.textSecondary))
                        .help(djMixHint)
                }
            }
        }
        .width(min: 60, ideal: 60, max: 100)
        .customizationID("bpm")

        TableColumn(header("Key"), value: \.keySortable) { track in
            HStack(spacing: 4) {
                SoundingKeyLabel(track: track, context: library.soundingContext,
                                 tint: inkOverride(track))
                    .fontWeight(.semibold)
                if library.isAnalyzing(track) {
                    ProgressView().controlSize(.mini)
                }
            }
        }
        .width(min: 50, ideal: 50, max: 80)
        .customizationID("key")

        TableColumn(header("Rating"), value: \.rating.stars) { track in
            StarRatingView(rating: track.rating, onAccent: inkOverride(track) != nil) { newRating in
                update(track) { $0.rating = newRating }
            }
        }
        .width(min: 90, ideal: 90, max: 120)
        .customizationID("rating")
    }

    @TableColumnBuilder<Track, KeyPathComparator<Track>>
    private var metadataColumns: some TableColumnContent<Track, KeyPathComparator<Track>> {
        TableColumn(header("Genre"), value: \.genre) { track in
            TextField("Genre", text: binding(track, \.genre))
                .textFieldStyle(.plain)
                .foregroundStyle(ink(track, Theme.Palette.text))
        }
        .width(min: 80, ideal: 120)
        .customizationID("genre")

        TableColumn(header("Album"), value: \.album) { track in
            TextField("Album", text: binding(track, \.album))
                .textFieldStyle(.plain)
                .foregroundStyle(ink(track, Theme.Palette.text))
        }
        .width(min: 80, ideal: 140)
        .customizationID("album")

        TableColumn(header("Label"), value: \.label) { track in
            TextField("Label", text: binding(track, \.label))
                .textFieldStyle(.plain)
                .foregroundStyle(ink(track, Theme.Palette.text))
        }
        .width(min: 80, ideal: 120)
        .customizationID("label")

        TableColumn(header("Year"), value: \.yearSortable) { track in
            Text(track.year.map(String.init) ?? "—")
                .monospacedDigit()
                .foregroundStyle(ink(track, track.year != nil ? Theme.Palette.text : Theme.Palette.textMuted))
        }
        .width(min: 45, ideal: 45, max: 70)
        .customizationID("year")
    }

    @TableColumnBuilder<Track, KeyPathComparator<Track>>
    private var fileInfoColumns: some TableColumnContent<Track, KeyPathComparator<Track>> {
        TableColumn(header("Filename"), value: \.fileName) { track in
            Text(track.fileName)
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(track.fileName)
        }
        .width(min: 120, ideal: 200)
        .customizationID("filename")

        TableColumn(header("Type"), value: \.fileType) { track in
            Text(track.fileType.isEmpty ? "—" : track.fileType)
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
        }
        .width(min: 40, ideal: 40, max: 70)
        .customizationID("filetype")

        TableColumn(header("Bitrate"), value: \.bitrateSortable) { track in
            Text(track.bitrate.map { "\($0) kbps" } ?? "—")
                .monospacedDigit()
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
        }
        .width(min: 60, ideal: 60, max: 100)
        .customizationID("bitrate")

        TableColumn(header("Size"), value: \.fileSizeSortable) { track in
            Text(formatSize(track.fileSize))
                .monospacedDigit()
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
        }
        .width(min: 55, ideal: 70, max: 90)
        .customizationID("size")

        TableColumn(header("Modified"), value: \.modifiedDateSortable) { track in
            Text(formatModifiedDate(track.modifiedDate))
                .monospacedDigit()
                .foregroundStyle(ink(track, Theme.Palette.textSecondary))
        }
        .width(min: 110, ideal: 140, max: 180)
        .customizationID("modified")
    }

    @TableColumnBuilder<Track, KeyPathComparator<Track>>
    private var tailColumns: some TableColumnContent<Track, KeyPathComparator<Track>> {
        TableColumn(header("Comment"), value: \.comment) { track in
            TextField("Comment", text: binding(track, \.comment))
                .textFieldStyle(.plain)
                .foregroundStyle(ink(track, Theme.Palette.text))
        }
        .width(min: 100, ideal: 180)
        .customizationID("comment")
    }

    // MARK: - Bindings

    private func binding<T>(_ track: Track, _ keyPath: WritableKeyPath<Track, T>) -> Binding<T> {
        Binding(
            get: {
                library.tracks.first(where: { $0.id == track.id })?[keyPath: keyPath]
                    ?? track[keyPath: keyPath]
            },
            set: { newValue in
                update(track) { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    /// BPM wird im UI als String editiert; leeres Feld = `nil`.
    private func bpmBinding(for track: Track) -> Binding<String> {
        Binding(
            get: {
                let current = library.tracks.first(where: { $0.id == track.id })?.bpm ?? track.bpm
                guard let bpm = current else { return "" }
                return bpm.rounded() == bpm
                    ? String(Int(bpm))
                    : String(format: "%.1f", bpm)
            },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                let parsed: Double? = trimmed.isEmpty
                    ? nil
                    : Double(trimmed.replacingOccurrences(of: ",", with: "."))
                update(track) { $0.bpm = parsed }
            }
        )
    }

    private func update(_ track: Track, _ mutate: (inout Track) -> Void) {
        guard let idx = library.tracks.firstIndex(where: { $0.id == track.id }),
              !library.isUnavailable(library.tracks[idx])
        else { return }
        mutate(&library.tracks[idx])
        library.scheduleSave(library.tracks[idx])
    }

    private func loadFirst(_ ids: Set<Track.ID>) {
        guard
            let id = ids.first,
            let track = library.tracks.first(where: { $0.id == id }),
            !library.isUnavailable(track)
        else { return }
        onLoadInPlayer(track)
    }

    private func reanalyzeAll(_ ids: Set<Track.ID>) {
        requestReanalyze(library.tracks.filter { ids.contains($0.id) && !library.isUnavailable($0) })
    }

    /// Startet die ausdrückliche Analyse. Tracks, die als DJ-Mix erkannt
    /// sind, laufen nicht einfach mit: über einen ganzen Mix sagen BPM und
    /// Key wenig aus, und die Analyse dauert Minuten pro Datei. Der Notausgang
    /// bleibt — aber als bewusste Antwort auf eine Rückfrage, nicht als
    /// stiller Nebeneffekt eines Menüklicks.
    private func requestReanalyze(_ tracks: [Track]) {
        for track in tracks where !track.isLikelyDJMix {
            library.reanalyze(track)
        }
        let mixes = tracks.filter(\.isLikelyDJMix)
        guard !mixes.isEmpty else { return }
        pendingMixAnalysis = mixes
        showMixAnalysisConfirm = true
    }

    private var mixAnalysisTitle: String {
        if pendingMixAnalysis.count == 1, let track = pendingMixAnalysis.first {
            return String(localized: "“\(track.displayTitle)” is a DJ mix — analyze anyway?")
        }
        return String(localized: "\(pendingMixAnalysis.count) tracks are DJ mixes — analyze anyway?")
    }

    private func scaleBPM(_ ids: Set<Track.ID>, factor: Double) {
        for id in ids {
            guard let track = library.tracks.first(where: { $0.id == id }) else { continue }
            library.scaleBPM(track, factor: factor)
        }
    }

    /// Verschiebt die selektierten Tracks per NSOpenPanel-Folder-Pick. Ersatz
    /// für „echtes Move beim Drag-OUT", das SwiftUI nicht unterstützt — hier
    /// haben wir volle Kontrolle: same-volume = atomic move, cross-volume =
    /// copy+remove, Konflikte werden klar gemeldet (siehe `moveTracks(_:to:)`).
    private func moveToFolder(_ ids: Set<Track.ID>) {
        let tracks = library.tracks.filter { ids.contains($0.id) }
        guard !tracks.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.title = String(localized: "Move Tracks")
        panel.prompt = String(localized: "Move Here")
        panel.message = tracks.count == 1
            ? String(localized: "Choose a folder to move 1 track into.")
            : String(localized: "Choose a folder to move \(tracks.count) tracks into.")

        guard panel.runModal() == .OK, let folder = panel.url else { return }
        library.moveTracks(tracks, to: folder)
    }

    /// Kopiert die selektierten Tracks per NSOpenPanel-Folder-Pick. Wie
    /// `moveToFolder(_:)`, nur bleibt die Quelle stehen — siehe
    /// `copyTracks(_:to:)`.
    private func copyToFolder(_ ids: Set<Track.ID>) {
        let tracks = library.tracks.filter { ids.contains($0.id) }
        guard !tracks.isEmpty else { return }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.title = String(localized: "Copy Tracks")
        panel.prompt = String(localized: "Copy Here")
        panel.message = tracks.count == 1
            ? String(localized: "Choose a folder to copy 1 track into.")
            : String(localized: "Choose a folder to copy \(tracks.count) tracks into.")

        guard panel.runModal() == .OK, let folder = panel.url else { return }
        library.copyTracks(tracks, to: folder)
    }

    /// Sammelt die Selektion ein und öffnet die Papierkorb-Rückfrage. Gelöscht
    /// wird erst im Dialog — siehe `moveTracksToTrash(_:)`.
    private func requestDelete(_ ids: Set<Track.ID>) {
        let selected = library.tracks.filter { ids.contains($0.id) }
        guard !selected.isEmpty else { return }
        pendingTrashTracks = selected
        showTrashConfirm = true
    }

    /// Erklärt den „Mix"-Hinweis in der BPM-Spalte.
    private var djMixHint: String {
        let minutes = Int(Track.djMixThresholdSeconds / 60)
        return String(localized: "Longer than \(minutes) minutes — treated as a DJ mix, so BPM, key and waveform are not computed automatically. Re-analyze asks first.")
    }

    private func formatTime(_ secs: TimeInterval) -> String {
        guard secs.isFinite, secs >= 0 else { return "0:00" }
        let total = Int(secs.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func formatSize(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return Self.sizeFormatter.string(fromByteCount: bytes)
    }

    private static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useMB, .useKB, .useGB]
        return f
    }()

    private func formatModifiedDate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return Self.fullDateFormatter.string(from: date)
    }

    fileprivate static let fullDateFormatter: DateFormatter = {
        let f = DateFormatter()
        // Explizites Format mit Punkten — `.medium`/`.short` rendert je nach
        // Locale unterschiedlich ("14. Jun 2026" / "14.06.26"), wir wollen
        // konsistent "14.06.2026, 15:43".
        f.dateFormat = "dd.MM.yyyy, HH:mm"
        return f
    }()

    // MARK: - Spalten-Persistenz

    /// `TableColumnCustomization` ist Codable; wir serialisieren als JSON
    /// in den AppStorage-Schlüssel.
    private func persistColumnCustomization() {
        guard let data = try? JSONEncoder().encode(columnCustomization),
              let json = String(data: data, encoding: .utf8) else { return }
        columnsRaw = json
    }

    private func restoreColumnCustomization() {
        guard !columnsRaw.isEmpty,
              let data = columnsRaw.data(using: .utf8),
              let restored = try? JSONDecoder().decode(TableColumnCustomization<Track>.self, from: data)
        else { return }
        columnCustomization = restored
    }

}

/// Klickbarer Toolbar-Chip für Fehlermeldungen. Standardmässig einzeilig
/// abgeschnitten, mit OS-Tooltip auf Hover (`.help`) und Popover auf Klick
/// mit voll-scrollbarer Meldung + Copy-Button. Damit bleiben lange Diagnose-
/// Texte (z. B. NSError mit Underlying + POSIX-Errno) sichtbar, ohne die
/// Toolbar zu sprengen.
/// Symbol in der Status-Spalte für Playlist-Einträge ohne ladbare Datei.
/// Der Tooltip nennt den Grund und den Pfad aus der M3U.
private struct PlaylistStatusIcon: View {
    let status: PlaylistEntryStatus
    let rawLine: String?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10))
            .foregroundStyle(Theme.Palette.textMuted)
            .help(tooltip)
    }

    private var symbol: String {
        switch status {
        case .noAccess:    return "lock"
        case .ambiguous:   return "questionmark"
        case .unsupported: return "globe"
        default:           return "exclamationmark.triangle"
        }
    }

    private var tooltip: String {
        let reason: String
        switch status {
        case .noAccess:    reason = String(localized: "No access — the folder isn't one of your sources")
        case .ambiguous:   reason = String(localized: "Several matching files found")
        case .unsupported: reason = String(localized: "Network entries are not supported")
        default:           reason = String(localized: "File not found")
        }
        guard let rawLine else { return reason }
        return reason + "\n" + rawLine
    }
}

/// Eine Meldung in der Statuszeile: in der Schrift der Zeile, aber in
/// Gross-/Kleinschreibung, weil es ein Satz ist und kein Etikett. Ein Klick
/// öffnet den vollen Wortlaut zum Kopieren — mehrzeilige Fehlerlisten passen
/// nicht in die Zeile.
private struct StatusChip: View {
    let text: String
    var detail: String? = nil
    let tint: Color
    let onDismiss: () -> Void
    @State private var showDetail = false

    private var fullText: String {
        [text, detail].compactMap { $0 }.joined(separator: "\n\n")
    }

    var body: some View {
        Button {
            showDetail = true
        } label: {
            // Bei einer mehrzeiligen Fehlerliste nur die erste Zeile.
            Text(text.components(separatedBy: "\n").first ?? text)
                .font(Theme.Typo.label)
                .tracking(Theme.Typo.labelTracking)
                .foregroundStyle(tint)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .buttonStyle(.plain)
        .help(fullText)
        .popover(isPresented: $showDetail, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView {
                    Text(fullText)
                        .font(.callout)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 280)
                HStack {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(fullText, forType: .string)
                    }
                    Button("Dismiss") {
                        showDetail = false
                        onDismiss()
                    }
                    .help("Remove the message from the status bar")
                    Spacer()
                    Button("Close") { showDetail = false }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(14)
            .frame(width: 460)
        }
    }
}

/// Sortier-Helfer für Optional-Spalten: `KeyPathComparator` möchte einen
/// `Comparable`-Pfad, `Optional` ist aber nicht von Haus aus Comparable.
///
/// `nonisolated`, weil das Target mit `SWIFT_DEFAULT_ACTOR_ISOLATION =
/// MainActor` baut und diese Properties sonst implizit MainActor-isoliert
/// wären. Ein KeyPath auf eine isolierte Property ist nicht `Sendable` —
/// `KeyPathComparator.keyPath` verlangt aber genau das. Sachlich gehört hier
/// ohnehin nichts auf den MainActor: reine Ableitungen auf einem Sendable
/// Value-Type, ohne jeden UI-Bezug.
nonisolated extension Track {
    /// BPM zum Sortieren: nil sortiert ganz nach unten (-1).
    var bpmSortable: Double { bpm ?? -1 }
    /// Key zum Sortieren: Camelot-String (z. B. "8A"), nil → "" (oben).
    var keySortable: String { key?.description ?? "" }
    /// Year zum Sortieren: nil → -1 (Anfang/Ende der Liste).
    var yearSortable: Int { year ?? -1 }
    /// Bitrate zum Sortieren: nil → -1.
    var bitrateSortable: Int { bitrate ?? -1 }
    /// File size zum Sortieren: nil → -1.
    var fileSizeSortable: Int64 { fileSize ?? -1 }
    /// Modified-Date zum Sortieren: nil → distantPast (sortiert ganz unten bei
    /// Descending, ganz oben bei Ascending — bewusst nicht .distantFuture,
    /// damit ungelesene Werte beim Default-Sortieren "alt" wirken).
    var modifiedDateSortable: Date { modifiedDate ?? .distantPast }
}

