import SwiftUI
import SetCraftCore

/// Review-Sheet für die Tag-Ergänzung.
///
/// Der Grundsatz: Vorschläge werden **nie** automatisch geschrieben. Hier steht
/// pro Feld nebeneinander, was in der Datei steht, was vorgeschlagen wird, wer
/// es vorschlägt und wie belastbar das ist. Angehakt ist zunächst nur, was
/// fehlt und was die Kette als sicher einstuft; bestehende Werte zu
/// überschreiben bleibt ein bewusster Klick.
struct MetadataFixSheet: View {

    @Bindable var model: MetadataFixViewModel
    /// Womit das Sheet aufgeht: aus dem Kontextmenü die Selektion, aus der
    /// Toolbar die Tracks mit fehlenden Tags.
    var initialScope: MetadataFixViewModel.Scope = .missing
    let onClose: () -> Void

    @AppStorage("metadata.catalogPolicy") private var policyRaw = CatalogCheckPolicy.whenUncertain.rawValue
    @AppStorage("metadata.fields") private var fieldsRaw = MetadataField.allCases.map(\.rawValue).joined(separator: ",")
    /// Liegt im Keychain, nicht in `@AppStorage` — siehe `DiscogsTokenStore`.
    @State private var discogsToken = ""

    @State private var scope: MetadataFixViewModel.Scope = .missing
    @State private var showOptions = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.Palette.border).frame(height: 1)
            content
            Rectangle().fill(Theme.Palette.border).frame(height: 1)
            footer
        }
        .frame(minWidth: 760, idealWidth: 900, minHeight: 520, idealHeight: 640)
        .background(Theme.Palette.background)
        .onAppear {
            scope = initialScope
            let token = DiscogsTokenStore().load()
            discogsToken = token
            // Ohne Token bleibt Discogs stumm — das Feld dafür gleich zeigen.
            if token.isEmpty, policyRaw != CatalogCheckPolicy.off.rawValue { showOptions = true }
        }
        .onChange(of: discogsToken) { _, token in DiscogsTokenStore().save(token) }
    }

    // MARK: - Kopf

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Complete missing tags")
                .themeSheetTitle()

            HStack(spacing: 12) {
                Picker("Tracks", selection: $scope) {
                    ForEach(MetadataFixViewModel.Scope.allCases) { option in
                        Text(scopeLabel(option)).tag(option)
                    }
                }
                .fixedSize()
                .disabled(model.isRunning)

                Picker("Catalog check", selection: $policyRaw) {
                    ForEach(CatalogCheckPolicy.allCases, id: \.rawValue) { option in
                        Text(policyLabel(option)).tag(option.rawValue)
                    }
                }
                .fixedSize()
                .disabled(model.isRunning)
                .help("Discogs costs two requests per track. “Only when uncertain” asks just for the doubtful ones.")

                Spacer()

                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                    Text("\(model.processed) of \(model.total)")
                        .font(.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Button("Stop") { model.cancel() }
                        .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight))
                } else {
                    Button("Start") {
                        model.start(scope: scope, settings: settings)
                    }
                    .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight, kind: .accentOutline))
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.tracks(for: scope).isEmpty)
                }
            }

            if !model.isRunning, model.estimatedSeconds >= 30, model.proposals.isEmpty {
                Text("Estimated runtime: \(durationText(model.estimatedSeconds))")
                    .font(.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }

            DisclosureGroup("Discogs options", isExpanded: $showOptions) {
                optionsPane
                    .padding(.top, 6)
            }
            .font(.caption)
        }
        .padding(16)
    }

    private var optionsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Personal access token")
                SecureField("Token", text: $discogsToken)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                Link("Create token…", destination: DiscogsConfiguration.tokenPageURL)
            }
            Text("Discogs only answers with a personal access token. You can create one for free with a Discogs account. It is stored in the keychain.")
                .font(.caption2)
                .foregroundStyle(Theme.Palette.textSecondary)

            Divider()

            Text("Fields to complete")
                .font(.caption)
            HStack(spacing: 12) {
                // Artist und Titel lassen sich nicht abwählen. Ein
                // ausgegrautes Häkchen, das trotzdem gesetzt ist, sieht nach
                // Fehler aus — also sagen wir es hin.
                Text(coreFieldNames)
                Text("always included")
                    .foregroundStyle(Theme.Palette.textSecondary)
                Divider()
                    .frame(height: 12)
                ForEach(optionalFields, id: \.rawValue) { field in
                    Toggle(fieldName(field), isOn: binding(for: field))
                        .toggleStyle(.checkbox)
                }
            }
            Text("Genre is deliberately left out — Discogs styles would overwrite your own curation.")
                .font(.caption2)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    // MARK: - Liste

    @ViewBuilder
    private var content: some View {
        if model.proposals.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach($model.proposals) { $proposal in
                        ProposalCard(proposal: $proposal)
                    }
                }
                .padding(16)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer()
            if model.isRunning {
                ProgressView()
                Text("Looking for suggestions…")
                    .foregroundStyle(Theme.Palette.textSecondary)
            } else if model.didRun {
                Image(systemName: "checkmark.seal")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("No suggestions — nothing to complete here.")
                    .foregroundStyle(Theme.Palette.textSecondary)
            } else {
                Image(systemName: "text.badge.plus")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("Pick a set of tracks and press Start.")
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text("\(model.tracks(for: scope).count) tracks in scope")
                    .font(.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Fuss

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Group {
                    Button("Select all missing") { model.setAllAccepted(true, onlyMissingValues: true) }
                    Button("Only high confidence") { model.acceptHighConfidenceOnly() }
                    Button("Clear selection") { model.setAllAccepted(false, onlyMissingValues: false) }
                }
                .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight))
                .disabled(model.proposals.isEmpty)

                Spacer()

                Button("Close", action: onClose)
                    .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight))
                    .keyboardShortcut(.cancelAction)

                Button("Apply") {
                    model.applyAccepted()
                }
                .buttonStyle(ThemeButtonStyle(height: Theme.Metrics.toolbarHeight, kind: .prominent))
                .disabled(model.acceptedFieldCount == 0)
            }

            // Statuszeile: was übernommen würde, und worauf sich
            // Zwillings-Abgleich und Interpreten-Trennung stützen. Beides
            // betrifft den ganzen Lauf, nicht einzelne Zeilen.
            HStack(spacing: 8) {
                Text("\(model.acceptedTrackCount) tracks · \(model.acceptedFieldCount) fields")
                    .foregroundStyle(Theme.Palette.textSecondary)

                if model.didRun {
                    // Senkrechter Strich wie in der Statuszeile der
                    // Hauptansicht (`LibraryView.statusSeparator`) — die beiden
                    // Leisten sollen gleich aussehen.
                    Rectangle()
                        .fill(Theme.Palette.borderStrong)
                        .frame(width: 1, height: 12)
                    Text("Library: \(model.libraryCandidateCount) tagged tracks · \(model.knownArtistCount) artists")
                        .foregroundStyle(model.libraryCandidateCount == 0 ? Theme.Palette.keyAmbiguous : Theme.Palette.textSecondary)
                        .help("Source for the duplicate match and for splitting concatenated artists. Scan the folders that hold your properly tagged files once, so they land in the library.")
                }

                Spacer()

                if let error = model.lastError {
                    Text(error)
                        .foregroundStyle(Theme.Palette.issueText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .font(.caption)
        }
        .padding(12)
    }

    // MARK: - Einstellungen

    private var settings: MetadataFixRunner.Settings {
        MetadataFixRunner.Settings(
            fields: selectedFields,
            policy: CatalogCheckPolicy(rawValue: policyRaw) ?? .whenUncertain,
            discogsToken: discogsToken.isEmpty ? nil : discogsToken,
            userAgent: Self.userAgent
        )
    }

    /// Discogs verlangt einen User-Agent, der die App eindeutig benennt —
    /// generische Werte werden härter gedrosselt.
    static var userAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "SetCraft/\(version) +https://github.com/synapsetm/SetCraft"
    }

    private var selectedFields: Set<MetadataField> {
        let stored = Set(fieldsRaw.split(separator: ",").compactMap { MetadataField(rawValue: String($0)) })
        return stored.union(MetadataField.core)
    }

    private func binding(for field: MetadataField) -> Binding<Bool> {
        Binding(
            get: { selectedFields.contains(field) },
            set: { isOn in
                var fields = selectedFields
                if isOn { fields.insert(field) } else { fields.remove(field) }
                fields.formUnion(MetadataField.core)
                fieldsRaw = MetadataField.allCases
                    .filter { fields.contains($0) }
                    .map(\.rawValue)
                    .joined(separator: ",")
            }
        )
    }

    // MARK: - Texte

    private func scopeLabel(_ scope: MetadataFixViewModel.Scope) -> String {
        let count = model.tracks(for: scope).count
        switch scope {
        case .selection: return String(localized: "Selection (\(count))")
        case .missing:   return String(localized: "Missing tags (\(count))")
        case .all:       return String(localized: "All tracks (\(count))")
        }
    }

    private func policyLabel(_ policy: CatalogCheckPolicy) -> String {
        switch policy {
        case .off:           return String(localized: "Discogs: off")
        case .whenUncertain: return String(localized: "Discogs: when uncertain")
        case .always:        return String(localized: "Discogs: always")
        }
    }

    private func durationText(_ seconds: Double) -> String {
        if seconds < 90 { return String(localized: "about \(Int(seconds.rounded())) s") }
        return String(localized: "about \(Int((seconds / 60).rounded())) min")
    }
}

// MARK: - Eine Vorschlagskarte

private struct ProposalCard: View {
    @Binding var proposal: MetadataProposal

    /// Breite der Markierungsspalte (Datei-Symbol bzw. Checkbox). Fix, damit
    /// Dateiname, Feldnamen und Notizzeile auf derselben Kante beginnen.
    static let markerWidth: CGFloat = 16
    static let markerSpacing: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Self.markerSpacing) {
                Image(systemName: "doc")
                    .font(.caption2)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(width: Self.markerWidth, alignment: .leading)
                Text(proposal.url.lastPathComponent)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                ConfidenceDot(confidence: proposal.confidence)
            }

            ForEach($proposal.fields) { $field in
                FieldRow(field: $field)
            }

            if let releaseURL = proposal.discogsReleaseURL {
                // Pflicht nach den Discogs-API-Bedingungen: direkt bei den
                // Daten, verlinkt auf die Release-Seite, Wortlaut fest.
                Link(destination: releaseURL) {
                    Text(verbatim: DiscogsAttribution.dataNotice)
                }
                .font(.caption2)
                .padding(.leading, Self.markerWidth + Self.markerSpacing)
            }

            if !proposal.notes.isEmpty {
                Text(proposal.notes.map(noteText).joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .padding(.leading, Self.markerWidth + Self.markerSpacing)
            }
        }
        .padding(10)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.Metrics.radius)
            .strokeBorder(Theme.Palette.border, lineWidth: 1))
    }

    private func noteText(_ note: ProposalNote) -> String {
        switch note {
        case .orderAmbiguous:       return String(localized: "Artist/title order unclear")
        case .weakSeparator:        return String(localized: "Separator was only a hyphen")
        case .noSeparator:          return String(localized: "No separator in the filename")
        case .folderPatternApplied: return String(localized: "Folder naming pattern applied")
        case .folderPatternSwapped: return String(localized: "Folder pattern: sides swapped")
        case .libraryDuplicate:     return String(localized: "Tags from a duplicate in your library")
        case .identicalFileFound:   return String(localized: "Identical file found in your library")
        case .catalogConfirmed:     return String(localized: "Confirmed by Discogs")
        case .catalogCorrected:     return String(localized: "Corrected by Discogs")
        case .artistsSplitUsingLibrary:
            return String(localized: "Split into several artists using names from your library")
        case .catalogOverruled:     return String(localized: "Discogs suggests another version — kept the derived value")
        case .libraryTwinKept:      return String(localized: "Discogs disagrees — kept your library’s value")
        case .catalogNoMatch:       return String(localized: "Not found on Discogs")
        case .catalogAmbiguous:     return String(localized: "Several plausible Discogs matches")
        case .catalogUnavailable:   return String(localized: "Discogs was unreachable")
        case .catalogNotChecked:    return String(localized: "Discogs not queried")
        }
    }
}

private struct FieldRow: View {
    @Binding var field: FieldSuggestion

    var body: some View {
        HStack(spacing: ProposalCard.markerSpacing) {
            Toggle("", isOn: $field.isAccepted)
                .labelsHidden()
                .toggleStyle(.checkbox)
                .frame(width: ProposalCard.markerWidth, alignment: .leading)

            Text(fieldName(field.field))
                .font(.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .frame(width: 48, alignment: .leading)

            Text(field.currentValue.isEmpty ? "—" : field.currentValue)
                .foregroundStyle(Theme.Palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 130, alignment: .leading)

            Image(systemName: "arrow.right")
                .font(.caption2)
                .foregroundStyle(Theme.Palette.textMuted)

            // Direkt editierbar: keine Stufe hat immer recht, und manchmal
            // weiss nur der Besitzer der Datei, wie der Track heisst.
            TextField("", text: valueBinding)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 200)

            if !field.alternatives.isEmpty {
                Menu {
                    ForEach(field.alternatives) { alternative in
                        Button {
                            field.select(alternative)
                            field.isAccepted = true
                        } label: {
                            Text("\(alternative.value) — \(sourceName(alternative.source))")
                        }
                    }
                } label: {
                    Image(systemName: "arrow.triangle.branch")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Use one of the other suggestions")
            }

            if field.isOverwrite {
                Text("overwrites")
                    .font(.caption2)
                    .foregroundStyle(Theme.Palette.keyAmbiguous)
            }

            Text(sourceName(field.source))
                .font(.caption2)
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Theme.Palette.border, in: RoundedRectangle(cornerRadius: Theme.Metrics.radius))

            ConfidenceDot(confidence: field.confidence)
        }
    }

    /// Tippen macht den Wert zu einer Handeingabe — und hakt die Zeile an,
    /// weil niemand etwas eintippt, das er nicht übernehmen will.
    private var valueBinding: Binding<String> {
        Binding(
            get: { field.value },
            set: { newValue in
                field.setManualValue(newValue)
                field.isAccepted = !newValue.trimmingCharacters(in: .whitespaces).isEmpty
            }
        )
    }
}

private struct ConfidenceDot: View {
    let confidence: Double

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .help(label)
    }

    private var color: Color {
        switch SuggestionConfidence.level(confidence) {
        case .high:   return .green
        case .medium: return Theme.Palette.keyAmbiguous
        case .low:    return Theme.Palette.issueText
        }
    }

    private var label: String {
        switch SuggestionConfidence.level(confidence) {
        case .high:   return String(localized: "High confidence")
        case .medium: return String(localized: "Medium confidence")
        case .low:    return String(localized: "Low confidence")
        }
    }
}

// MARK: - Gemeinsame Beschriftungen

/// „Artist · Titel" — die Felder, die immer mitlaufen.
private var coreFieldNames: String {
    MetadataField.allCases
        .filter { MetadataField.core.contains($0) }
        .map(fieldName)
        .joined(separator: " · ")
}

/// Felder, die sich abwählen lassen.
private var optionalFields: [MetadataField] {
    MetadataField.allCases.filter { !MetadataField.core.contains($0) }
}

private func fieldName(_ field: MetadataField) -> String {
    switch field {
    case .artist: return String(localized: "Artist")
    case .title:  return String(localized: "Title")
    case .album:  return String(localized: "Album")
    case .label:  return String(localized: "Label")
    case .year:   return String(localized: "Year")
    }
}

private func sourceName(_ source: SuggestionSource) -> String {
    switch source {
    case .filename:         return String(localized: "Filename")
    case .folderPattern:    return String(localized: "Folder pattern")
    case .libraryDuplicate: return String(localized: "Library twin")
    case .catalog:          return String(localized: "Discogs")
    case .manual:           return String(localized: "Typed in")
    }
}
