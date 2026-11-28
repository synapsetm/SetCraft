import Foundation
import GPLBaselines
import SetCraftCore

// MARK: - Referenz

/// `docs/research/tempo-datasets/reference.json` (BPM-spec §6).
struct TempoReference: Decodable, Sendable {
    struct Track: Decodable, Sendable {
        let id: String
        let set: String
        let fold: Int
        let file: String
        /// v2, Schreiber & Müller 2018: am häufigsten getapptes Tempo der Crowd
        /// (wahrgenommene Oktave). `nil`, wo die Crowd kein Tempo fand.
        let bpm: Double?
        /// v1, Knees et al. 2015: Korrektur aus dem Beatport-Forum (DJ-Konvention).
        let bpmOriginal: Double
        let genre: String?
    }
    let version: Int
    let dataRoot: String
    let tracks: [Track]

    static func load(_ url: URL) throws -> TempoReference {
        do {
            return try JSONDecoder().decode(TempoReference.self, from: Data(contentsOf: url))
        } catch {
            throw UsageError(message: "Tempo-Referenz nicht lesbar (\(url.path(percentEncoded: false))): \(error.localizedDescription)\n"
                             + "Zuerst scripts/tempo-datasets/download.sh und build_reference.py ausführen.")
        }
    }
}

/// Rohe Tempo-Schätzung eines Tracks (ohne Oktav-Korrektur).
struct TempoEntry: Codable, Sendable {
    let raw: Double?
    let seconds: Double
    let error: String?
}

enum TempoAnalyzerKind: String, CaseIterable, Sendable {
    case aubio
    /// OnsetTempoAnalyzer (Tzanetakis & Percival 2013) mit der Default-Konfiguration.
    case onset

    func configID(_ config: TempoConfig) -> String {
        switch self {
        case .aubio: "aubio-raw-v1"
        case .onset: "onset-\(config.configID)"
        }
    }

    /// Für aubio nur Gesamtwerte als Vergleich, keine Einzelergebnisse (BPM-spec §1).
    var reportsDetails: Bool { self != .aubio }
}

/// Wie die Schätzung vor dem Vergleich korrigiert wird.
enum TempoCorrection: String, CaseIterable, Sendable {
    case raw = "roh"
    case universal = "Universal"
    case genre = "Genre-Preset"

    func apply(_ bpm: Double?, genre: String?) -> Double? {
        guard let bpm else { return nil }
        switch self {
        case .raw: return bpm
        case .universal: return BPMRangePreset.universal.corrected(bpm)
        case .genre: return TempoBench.preset(forGenre: genre).corrected(bpm)
        }
    }
}

// MARK: - Ablauf

enum TempoBench {

    /// Den Preset, den ein DJ für einen Ordner dieses Beatport-Genres wählen
    /// würde. Genres ohne passenden Preset → Universal.
    static func preset(forGenre genre: String?) -> BPMRangePreset {
        switch genre ?? "" {
        case "drum and bass": .dnb
        case "psy trance": .psyTrance
        case "house", "deep house", "tech house", "progressive house", "electro house", "minimal": .house
        case "indie dance nu disco", "funk r and b": .disco
        case "hip hop": .hipHop
        default: .universal
        }
    }

    struct Evaluation: Sendable {
        /// [Korrektur: (gegen v2, gegen v1)]
        let scores: [TempoCorrection: (v2: TempoScore, v1: TempoScore)]
        let tracks: [TempoReference.Track]
        let entries: [String: TempoEntry]

        init(tracks: [TempoReference.Track], entries: [String: TempoEntry]) {
            var scores: [TempoCorrection: (v2: TempoScore, v1: TempoScore)] = [:]
            for c in TempoCorrection.allCases {
                var v2 = TempoScore(), v1 = TempoScore()
                for t in tracks {
                    let est = c.apply(entries[t.file]?.raw, genre: t.genre)
                    if let ref2 = t.bpm { v2.add(estimated: est, reference: ref2) }
                    v1.add(estimated: est, reference: t.bpmOriginal)
                }
                scores[c] = (v2, v1)
            }
            self.scores = scores
            self.tracks = tracks
            self.entries = entries
        }

        func secondsPercentile(_ p: Double) -> Double {
            let s = tracks.compactMap { entries[$0.file]?.seconds }.sorted()
            guard !s.isEmpty else { return 0 }
            return s[min(s.count - 1, Int(Double(s.count - 1) * p))]
        }

        var errors: Int { tracks.filter { entries[$0.file]?.error != nil }.count }

        /// Score je Genre (Genre-Preset), nur Gruppen ab `Report.minGenreGroup` Tracks.
        func byGenre() -> [(genre: String, v2: TempoScore, v1: TempoScore)] {
            var groups: [String: (TempoScore, TempoScore)] = [:]
            for t in tracks {
                let g = t.genre ?? "ohne Genre"
                var pair = groups[g] ?? (TempoScore(), TempoScore())
                let est = TempoCorrection.genre.apply(entries[t.file]?.raw, genre: t.genre)
                if let ref2 = t.bpm { pair.0.add(estimated: est, reference: ref2) }
                pair.1.add(estimated: est, reference: t.bpmOriginal)
                groups[g] = pair
            }
            return groups
                .filter { $0.value.1.total >= Report.minGenreGroup }
                .map { (genre: $0.key, v2: $0.value.0, v1: $0.value.1) }
                .sorted { a, b in a.v1.total != b.v1.total ? a.v1.total > b.v1.total : a.genre < b.genre }
        }
    }

    static func run(_ o: Options) async throws {
        let reference = try TempoReference.load(o.root.appending(path: o.referencePath))
        let dataRoot = o.root.appending(path: o.dataPath ?? reference.dataRoot)
        var tracks = reference.tracks.filter { $0.set == o.set }
        guard !tracks.isEmpty else {
            let sets = Set(reference.tracks.map(\.set)).sorted().joined(separator: ", ")
            throw UsageError(message: "Set '\(o.set)' ist leer. Vorhanden: \(sets)")
        }
        if let limit = o.limit { tracks = Array(tracks.prefix(limit)) }

        let analyzer = o.tempoAnalyzer
        let config = o.tempoConfig
        let id = analyzer.configID(config)
        let cacheURL = dataRoot.appending(path: "cache/tempo-\(id).json")
        let entries = try await KeyBench.cached(tracks.map(\.file), cacheURL: cacheURL,
                                                label: "tempo \(analyzer.rawValue) (\(id))",
                                                dataRoot: dataRoot, options: o) { url in
            let t0 = Date()
            do {
                let raw: Double
                switch analyzer {
                case .aubio: raw = try await AubioBPMAnalyzer().analyzeRawBPM(url: url)
                case .onset: raw = try await OnsetTempoAnalyzer(config: config).analyzeRawBPM(url: url)
                }
                return TempoEntry(raw: raw, seconds: Date().timeIntervalSince(t0), error: nil)
            } catch {
                return TempoEntry(raw: nil, seconds: Date().timeIntervalSince(t0), error: error.localizedDescription)
            }
        }

        let evaluation = Evaluation(tracks: tracks, entries: entries)
        print(summary(evaluation, options: o))
        if o.write {
            for url in try write(evaluation, options: o) { print("→ \(url.path(percentEncoded: false))") }
        }
    }

    // MARK: - Bericht

    static func summary(_ e: Evaluation, options o: Options) -> String {
        let n2 = e.scores[.raw]?.v2.total ?? 0
        var lines = ["", "Tempo \(o.tempoAnalyzer.rawValue), Set '\(o.set)': \(e.tracks.count) Tracks (v2: \(n2)), Fehler: \(e.errors)",
                     "  Korrektur      Acc1 v2  Acc2 v2   Acc1 v1  Acc2 v1  ±0.5 v1"]
        for c in TempoCorrection.allCases {
            guard let s = e.scores[c] else { continue }
            lines.append("  " + c.rawValue.padding(toLength: 13, withPad: " ", startingAt: 0)
                         + String(format: "  %6.1f   %6.1f    %6.1f   %6.1f   %6.1f", s.v2.acc1, s.v2.acc2, s.v1.acc1, s.v1.acc2, s.v1.halfBPM))
        }
        lines.append(String(format: "  Laufzeit pro Track: Median %.2f s, P90 %.2f s (bei %d parallel)",
                            e.secondsPercentile(0.5), e.secondsPercentile(0.9), o.jobs))
        if o.byGenre {
            lines.append("Nach Genre (Genre-Preset, n ≥ \(Report.minGenreGroup)):")
            for g in e.byGenre() {
                lines.append("  " + "\(g.genre) (\(g.v1.total))".padding(toLength: 26, withPad: " ", startingAt: 0)
                             + String(format: " Acc1 v1 %5.1f  Acc2 v2 %5.1f  ±0.5 v1 %5.1f", g.v1.acc1, g.v2.acc2, g.v1.halfBPM))
            }
        }
        return lines.joined(separator: "\n")
    }

    static func write(_ e: Evaluation, options o: Options) throws -> [URL] {
        let dir = o.root.appending(path: o.outPath)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        var base = "\(date)-\(o.tempoAnalyzer.rawValue)-\(o.set)"
        if let label = o.label { base += "-\(label)" }
        if let limit = o.limit { base += "-limit\(limit)" }
        func f(_ v: Double) -> String { String(format: "%.1f %%", v) }

        let n2 = e.scores[.raw]?.v2.total ?? 0
        var md = """
        # Tempo-Messung: \(o.tempoAnalyzer.rawValue), Set `\(o.set)`

        - Datum: \(date)
        - Analyzer: `\(o.tempoAnalyzer.rawValue)` (Konfiguration `\(o.tempoAnalyzer.configID(o.tempoConfig))`)
        - Referenz: `\(o.referencePath)`\(o.limit.map { ", nur die ersten \($0) Tracks" } ?? "")
        - Tracks: \(e.tracks.count), davon mit v2-Tempo: \(n2); Analyse-Fehler: \(e.errors)
        - Labels: **v2** = Schreiber & Müller 2018 (Crowd-Tapping, wahrgenommene Oktave),
          **v1** = Knees et al. 2015 (Beatport-Forum, DJ-Konvention). Toleranz Acc1/Acc2: ±4 %.
        - Genre-Preset: Beatport-Genre → `BPMRangePreset` (DnB, Psy-Trance, House, Disco, HipHop; sonst Universal).

        | Korrektur | Acc1 v2 | Acc2 v2 | Acc1 v1 | Acc2 v1 | ±0.5 BPM v1 |
        |---|---:|---:|---:|---:|---:|

        """
        for c in TempoCorrection.allCases {
            guard let s = e.scores[c] else { continue }
            md += "| \(c.rawValue) | \(f(s.v2.acc1)) | \(f(s.v2.acc2)) | \(f(s.v1.acc1)) | \(f(s.v1.acc2)) | \(f(s.v1.halfBPM)) |\n"
        }
        for (labelName, pick) in [("v1", true), ("v2", false)] {
            md += "\n### Oktav- und Triolenfehler gegen \(labelName) (Anzahl)\n\n| Korrektur | "
                + TempoRelation.allCases.map(\.label).joined(separator: " | ") + " |\n|---|"
                + String(repeating: "---:|", count: TempoRelation.allCases.count) + "\n"
            for c in TempoCorrection.allCases {
                guard let pair = e.scores[c] else { continue }
                let s = pick ? pair.v1 : pair.v2
                md += "| \(c.rawValue) | " + TempoRelation.allCases.map { String(s.count($0)) }.joined(separator: " | ") + " |\n"
            }
        }
        md += String(format: "\nLaufzeit pro Track (inkl. Dekodieren, %d parallel): Median %.2f s, P90 %.2f s.\n",
                     o.jobs, e.secondsPercentile(0.5), e.secondsPercentile(0.9))
        if o.byGenre {
            md += "\n## Nach Genre (Genre-Preset, nur Gruppen ab \(Report.minGenreGroup) Tracks)\n\n| Genre | n | Acc1 v1 | Acc2 v2 | ±0.5 BPM v1 |\n|---|---:|---:|---:|---:|\n"
            for g in e.byGenre() {
                md += "| \(g.genre) | \(g.v1.total) | \(f(g.v1.acc1)) | \(f(g.v2.acc2)) | \(f(g.v1.halfBPM)) |\n"
            }
        }
        var written: [URL] = []
        if o.tempoAnalyzer.reportsDetails {
            var csv = "id,set,fold,genre,bpm_v2,bpm_v1,raw,genre_corrected,relation_v1,seconds,error\n"
            for t in e.tracks {
                let entry = e.entries[t.file]
                let corrected = TempoCorrection.genre.apply(entry?.raw, genre: t.genre)
                let rel = TempoRelation(estimated: corrected, reference: t.bpmOriginal)
                let fields = [t.id, t.set, String(t.fold), t.genre ?? "", t.bpm.map { String($0) } ?? "", String(t.bpmOriginal),
                              entry?.raw.map { String(format: "%.2f", $0) } ?? "", corrected.map { String(format: "%.2f", $0) } ?? "",
                              rel.rawValue, String(format: "%.3f", entry?.seconds ?? 0), entry?.error ?? ""]
                csv += fields.map { $0.contains(",") ? "\"\($0)\"" : $0 }.joined(separator: ",") + "\n"
            }
            let csvURL = dir.appending(path: "\(base).csv")
            try csv.write(to: csvURL, atomically: true, encoding: .utf8)
            written.append(csvURL)
        } else {
            md += "\nNur Gesamtwerte als Vergleich – keine Einzelergebnisse (BPM-spec.md §1).\n"
        }
        let mdURL = dir.appending(path: "\(base).md")
        try md.write(to: mdURL, atomically: true, encoding: .utf8)
        return [mdURL] + written
    }
}
