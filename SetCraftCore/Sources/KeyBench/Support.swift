import Foundation
import SetCraftCore

// MARK: - Optionen

struct UsageError: Error { let message: String }

struct Options: Sendable {
    enum Mode: String, Sendable { case key, tempo, drift }

    var root: URL
    var mode: Mode = .key
    var tempoAnalyzer: TempoAnalyzerKind = .aubio
    /// Konfiguration des OnsetTempoAnalyzer im Tempo-Modus.
    var tempoConfig = TempoConfig()
    /// Drift-Modus: Unterordner mit eigenen Tracks (leer = alle ausser den Datensätzen).
    var folders: [String] = []
    var referencePath = "docs/research/key-datasets/reference.json"
    var dataPath: String?
    var outPath = "docs/research/key-results"
    var analyzer = AnalyzerChoice()
    var set = "test"
    var jobs = ProcessInfo.processInfo.activeProcessorCount
    var limit: Int?
    var useCache = true
    var write = true
    var label: String?
    var tune = false
    var gridOnly = false
    var folds = 5
    var byGenre = false

    static let usage = """
    KeyBench – Messung der Key- und Tempo-Erkennung (KEY-spec.md §7, BPM-spec.md §7)

      --mode <m>          key | tempo | drift (Default: key)
                          drift: Beatgrid-Drift auf eigenen ganzen Tracks (BPM-spec §6.2)
      --analyzer <name>   key: \(AnalyzerChoice.Kind.allCases.map(\.rawValue).joined(separator: " | ")) (Default: keyfinder)
                          tempo: \(TempoAnalyzerKind.allCases.map(\.rawValue).joined(separator: " | ")) (Default: aubio)

      Nur für --analyzer chroma (Defaults = ChromaKeyConfig.default, siehe KEY-spec.md):
      --profile <name>    \(KeyProfiles.builtIn.map(\.name).joined(separator: " | ")) (Default: braw)
      --similarity <s>    cosine | correlation (Default: cosine)
      --weights <liste>   Gewicht pro Oktave ab der tiefsten, z. B. 0,1,1,1,1,1
                          (Default: 0.3,1.2,1.2,1,1,0.8)
      --modal <liste>     modale Zusatz-Templates: none | all | phrygian,dorian,harmonicMinor,mixolydian
      --overtones <liste> Obertonkorrektur h3,h5,h6, z. B. 0.3,0.1,0 (Default: aus)
      --compression <η>   Log-Kompression pro Frame, η ≥ 0 (0 = nur normieren; Default: aus)
      --tuning-search     Stimmung ±⅓ Halbton suchen
      --p <wert>          Q-Stretch p (Default: 0.8)
      --octaves <n>       Anzahl Oktaven (Default: 6)
      --lowest <midi>     tiefste Note als MIDI-Nummer (Default: 24 = C1)

      Nur für --mode tempo --analyzer onset (Defaults = TempoConfig.default):
      --no-refine         ohne Präzisionsschritt (nur Beat-Histogramm, 0.25-BPM-Raster)
      --refinement <m>    beatRegression | comb (Default: TempoConfig.default)
      --folders <liste>   nur für drift: Unterordner von TestData/TempoDatasets (Default: alle eigenen)
      --tightness <α>     Gewicht der Übergangskosten im Beat-Tracking (Default: 680)
      --outlier <f>       Ausreisser-Grenze als Anteil der Periode (Default: 0.1)
      --doubling <bpm>    Schwelle der Verdopplungs-Heuristik oder off (Default: 68)
      --acf-k <k>         Exponent der verallgemeinerten Autokorrelation (Default: 0.5)
      --gamma <γ>         Log-Kompression des Spektrums (Default: 1000)
      --bass-weight <w>   Gewicht der Bins unter 200 Hz im Flux (Default: 1)
      --cand-max <bpm>    Obergrenze der Tempo-Kandidaten (Default: 180)
      --secondary <w>     Gewicht der Neben-Pulse mit 2P und 1.5P (Default: 0.5)

      Tuning (KEY-spec.md §8, Schritt 5) – nur auf train:
      --tune              Raster über Profile/Ähnlichkeit/Oktav-Gewichte, dann Koordinatensuche
                          mit Kreuzvalidierung; schreibt Bericht und getuntes Profil
      --grid-only         nur das Raster (z. B. für einen p-Vergleich)
      --folds <n>         Anzahl Folds der Kreuzvalidierung (Default: 5)

      --set <name>        train | test | test-original (Default: test, mit --tune: train)
      --jobs <n>          gleichzeitige Analysen (Default: Anzahl Kerne)
      --limit <n>         nur die ersten n Tracks (Schnelltest)
      --label <text>      Zusatz im Dateinamen des Berichts
      --by-genre          Score zusätzlich je Beatport-Genre (nur Gruppen ab \(Report.minGenreGroup) Tracks)
      --no-cache          Cache weder lesen noch schreiben
      --no-write          keinen Bericht schreiben, nur Zusammenfassung ausgeben
      --reference <pfad>  Referenzdatei relativ zum Root (Default je Modus)
      --out <pfad>        Berichtsordner relativ zum Root (Default: docs/research/key-results bzw. tempo-results)
      --root <pfad>       Repo-Root (Default: wird ab dem Arbeitsordner gesucht)
      --data <pfad>       Datenordner relativ zum Root (Default: dataRoot aus reference.json)
    """

    static func parse(_ args: [String]) throws -> Options {
        var o = Options(root: findRoot())
        var setGiven = false
        var referenceGiven = false
        var outGiven = false
        var analyzerName: String?
        var modal: [KeyProfiles.ModalVariant]?
        var it = args.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let v = it.next() else { throw UsageError(message: "\(flag) braucht einen Wert") }
            return v
        }
        while let arg = it.next() {
            switch arg {
            case "--mode":
                let v = try value(arg)
                guard let m = Mode(rawValue: v) else { throw UsageError(message: "Unbekannter Modus: \(v)") }
                o.mode = m
            case "--analyzer": analyzerName = try value(arg)
            case "--reference": o.referencePath = try value(arg); referenceGiven = true
            case "--out": o.outPath = try value(arg); outGiven = true
            case "--profile":
                let v = try value(arg)
                guard let p = KeyProfiles.builtIn.first(where: { $0.name == v }) else { throw UsageError(message: "Unbekanntes Profil: \(v)") }
                o.analyzer.chroma.profiles = p
            case "--similarity":
                let v = try value(arg)
                guard let s = ChromaKeyConfig.Similarity(rawValue: v) else { throw UsageError(message: "Unbekanntes Ähnlichkeitsmass: \(v)") }
                o.analyzer.chroma.similarity = s
            case "--weights":
                let v = try value(arg)
                let w = v.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard !w.isEmpty, w.count == v.split(separator: ",").count, w.allSatisfy({ $0 >= 0 }) else {
                    throw UsageError(message: "--weights braucht eine Liste nicht-negativer Zahlen, z. B. 0,1,1,1,1,1")
                }
                o.analyzer.chroma.octaveWeights = w
            case "--modal":
                let v = try value(arg)
                switch v {
                case "none": modal = []
                case "all": modal = KeyProfiles.ModalVariant.allCases
                default:
                    let list = v.split(separator: ",").map { String($0) }
                    let parsed = list.compactMap(KeyProfiles.ModalVariant.init(rawValue:))
                    guard parsed.count == list.count else { throw UsageError(message: "Unbekannter Modus in --modal: \(v)") }
                    modal = parsed
                }
            case "--overtones":
                let v = try value(arg)
                let a = v.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard a.count == 3, a.allSatisfy({ $0 >= 0 }) else { throw UsageError(message: "--overtones braucht drei Zahlen ≥ 0: h3,h5,h6") }
                o.analyzer.chroma.overtones = .init(h3: a[0], h5: a[1], h6: a[2])
            case "--compression":
                guard let eta = Double(try value(arg)), eta >= 0 else { throw UsageError(message: "--compression braucht eine Zahl ≥ 0") }
                o.analyzer.chroma.frameCompression = eta
            case "--tuning-search": o.analyzer.chroma.tuningSearch = true
            case "--no-refine": o.tempoConfig.refinePrecision = false
            case "--refinement":
                let v = try value(arg)
                guard let r = TempoConfig.Refinement(rawValue: v) else { throw UsageError(message: "Unbekannte Verfeinerung: \(v)") }
                o.tempoConfig.refinement = r
            case "--folders": o.folders = try value(arg).split(separator: ",").map(String.init)
            case "--tightness":
                guard let a = Double(try value(arg)), a > 0 else { throw UsageError(message: "--tightness braucht eine Zahl > 0") }
                o.tempoConfig.beatTightness = a
            case "--outlier":
                guard let f = Double(try value(arg)), f > 0 else { throw UsageError(message: "--outlier braucht eine Zahl > 0") }
                o.tempoConfig.beatOutlierFraction = f
            case "--acf-k":
                guard let k = Double(try value(arg)), k > 0 else { throw UsageError(message: "--acf-k braucht eine Zahl > 0") }
                o.tempoConfig.acfExponent = k
            case "--gamma":
                guard let g = Double(try value(arg)), g > 0 else { throw UsageError(message: "--gamma braucht eine Zahl > 0") }
                o.tempoConfig.logGamma = g
            case "--bass-weight":
                guard let w = Double(try value(arg)), w >= 0 else { throw UsageError(message: "--bass-weight braucht eine Zahl ≥ 0") }
                o.tempoConfig.bassWeight = w
            case "--cand-max":
                guard let c = Double(try value(arg)), c > 60 else { throw UsageError(message: "--cand-max braucht eine Zahl > 60") }
                o.tempoConfig.candidateMaxBPM = c
            case "--secondary":
                guard let w = Double(try value(arg)), w >= 0 else { throw UsageError(message: "--secondary braucht eine Zahl ≥ 0") }
                o.tempoConfig.secondaryPulseWeight = w
            case "--doubling":
                let v = try value(arg)
                if v == "off" { o.tempoConfig.doublingThreshold = nil } else {
                    guard let t = Double(v), t > 0 else { throw UsageError(message: "--doubling braucht eine Zahl oder off") }
                    o.tempoConfig.doublingThreshold = t
                }
            case "--p":
                guard let p = Double(try value(arg)), p > 0 else { throw UsageError(message: "--p braucht eine Zahl > 0") }
                o.analyzer.chroma.qStretch = p
            case "--octaves":
                guard let n = Int(try value(arg)), (1...8).contains(n) else { throw UsageError(message: "--octaves braucht 1…8") }
                o.analyzer.chroma.octaves = n
            case "--lowest":
                guard let n = Int(try value(arg)), (12...60).contains(n) else { throw UsageError(message: "--lowest braucht eine MIDI-Nummer 12…60") }
                o.analyzer.chroma.lowestMIDINote = n
            case "--tune": o.tune = true
            case "--grid-only": o.tune = true; o.gridOnly = true
            case "--folds":
                guard let n = Int(try value(arg)), (2...20).contains(n) else { throw UsageError(message: "--folds braucht 2…20") }
                o.folds = n
            case "--set": o.set = try value(arg); setGiven = true
            case "--jobs":
                guard let n = Int(try value(arg)), n > 0 else { throw UsageError(message: "--jobs braucht eine Zahl > 0") }
                o.jobs = n
            case "--limit":
                guard let n = Int(try value(arg)), n > 0 else { throw UsageError(message: "--limit braucht eine Zahl > 0") }
                o.limit = n
            case "--label": o.label = try value(arg)
            case "--by-genre": o.byGenre = true
            case "--no-cache": o.useCache = false
            case "--no-write": o.write = false
            case "--root": o.root = URL(filePath: try value(arg), directoryHint: .isDirectory)
            case "--data": o.dataPath = try value(arg)
            case "-h", "--help": throw UsageError(message: "")
            default: throw UsageError(message: "Unbekannte Option: \(arg)")
            }
        }
        switch o.mode {
        case .key:
            if let analyzerName {
                guard let k = AnalyzerChoice.Kind(rawValue: analyzerName) else { throw UsageError(message: "Unbekannter Analyzer: \(analyzerName)") }
                o.analyzer.kind = k
            }
        case .tempo, .drift:
            if let analyzerName {
                guard let k = TempoAnalyzerKind(rawValue: analyzerName) else { throw UsageError(message: "Unbekannter Tempo-Analyzer: \(analyzerName)") }
                o.tempoAnalyzer = k
            }
            if !referenceGiven { o.referencePath = "docs/research/tempo-datasets/reference.json" }
            if !outGiven { o.outPath = "docs/research/tempo-results" }
            guard !o.tune else { throw UsageError(message: "--tune gibt es bisher nur für --mode key.") }
        }
        if let modal {
            var base = o.analyzer.chroma.profiles
            base.modalVariants = []
            if let original = KeyProfiles.builtIn.first(where: { $0.major == base.major && $0.minor == base.minor }) {
                base.name = original.name
            }
            o.analyzer.chroma.profiles = base.adding(modal)
        }
        if o.tune {
            o.analyzer.kind = .chroma
            if !setGiven { o.set = "train" }
        }
        return o
    }

    /// Sucht ab dem Arbeitsordner aufwärts nach `SetCraft.xcodeproj`.
    private static func findRoot() -> URL {
        var dir = URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
        for _ in 0..<6 {
            if FileManager.default.fileExists(atPath: dir.appending(path: "SetCraft.xcodeproj").path) { return dir }
            dir.deleteLastPathComponent()
        }
        return URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
    }
}

// MARK: - Referenzdaten

struct Reference: Decodable, Sendable {
    struct Track: Decodable, Sendable {
        let id: String
        let set: String
        let file: String
        let key: String
        let label: String
        let confidence: Int?
        /// Beatport-Genre, vereinheitlicht (z. B. "drum and bass", "psy trance").
        let genre: String?
    }
    let version: Int
    let dataRoot: String
    let tracks: [Track]

    static func load(_ url: URL) throws -> Reference {
        do {
            return try JSONDecoder().decode(Reference.self, from: Data(contentsOf: url))
        } catch {
            throw UsageError(message: "reference.json nicht lesbar (\(url.path(percentEncoded: false))): \(error.localizedDescription)\n"
                             + "Zuerst scripts/key-datasets/download.sh und build_reference.py ausführen.")
        }
    }
}

// MARK: - Cache

/// Ergebnis-Cache als JSON; Schlüssel ist der Dateipfad relativ zum Datenordner.
struct JSONCache<Entry: Codable & Sendable>: Codable, Sendable {
    var entries: [String: Entry] = [:]

    static func load(_ url: URL) -> JSONCache {
        guard let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(JSONCache.self, from: data) else { return JSONCache() }
        return cache
    }

    func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}

/// Erkannter Key eines Tracks.
struct KeyEntry: Codable, Sendable {
    /// Camelot-Key, `nil` bei Silence oder Fehler.
    let key: String?
    let seconds: Double
    let error: String?
}

/// Chromagramm eines Tracks (ChromaKeyAnalyzer, vor der Klassifikation).
struct ChromaEntry: Codable, Sendable {
    let result: ChromaResult?
    let seconds: Double
    let error: String?
}

// MARK: - Bewertung

struct Evaluation: Sendable {
    struct Row: Sendable {
        let track: Reference.Track
        let estimated: String?
        let relation: KeyRelation
        let seconds: Double
        let error: String?
    }
    let rows: [Row]
    let score: MIREXScore

    init(tracks: [Reference.Track], results: [String: KeyEntry]) {
        var score = MIREXScore()
        var rows: [Row] = []
        for t in tracks {
            guard let ref = CamelotKey(t.key) else { continue }
            let entry = results[t.file]
            let est = entry?.key.flatMap(CamelotKey.init)
            let rel = KeyRelation(estimated: est, reference: ref)
            score.add(rel)
            rows.append(Row(track: t, estimated: entry?.key, relation: rel,
                            seconds: entry?.seconds ?? 0, error: entry?.error))
        }
        self.rows = rows
        self.score = score
    }

    var noResult: Int { rows.filter { $0.estimated == nil }.count }
    var errors: Int { rows.filter { $0.error != nil }.count }

    func secondsPercentile(_ p: Double) -> Double {
        let s = rows.map(\.seconds).sorted()
        guard !s.isEmpty else { return 0 }
        return s[min(s.count - 1, Int(Double(s.count - 1) * p))]
    }
}

// MARK: - Bericht

struct Report {
    let options: Options
    let analyzer: AnalyzerChoice
    let evaluation: Evaluation

    /// Kleinere Genre-Gruppen werden nicht ausgewiesen: sie wären fast
    /// Einzelergebnisse (für libKeyFinder ausgeschlossen, KEY-spec.md §1).
    static let minGenreGroup = 20

    /// Score je Genre, grösste Gruppen zuerst.
    var genreScores: [(genre: String, score: MIREXScore)] {
        var groups: [String: MIREXScore] = [:]
        for r in evaluation.rows { groups[r.track.genre ?? "ohne Genre", default: MIREXScore()].add(r.relation) }
        return groups
            .filter { $0.value.total >= Self.minGenreGroup }
            .map { (genre: $0.key, score: $0.value) }
            .sorted { a, b in a.score.total != b.score.total ? a.score.total > b.score.total : a.genre < b.genre }
    }

    static let labels: [(KeyRelation, String)] = [
        (.exact, "Exakt"), (.fifth, "Quinte (Dominante)"), (.fourth, "Quarte (Subdominante)"),
        (.relative, "Paralleltonart (relativ)"), (.parallel, "Gleichnamig (parallel)"), (.other, "Falsch"),
    ]

    var summary: String {
        let s = evaluation.score
        var lines = [""]
        if let params = analyzer.parameterSummary { lines.append(params) }
        lines.append(String(format: "MIREX %.1f  (%d Tracks)", s.score, s.total))
        for (rel, name) in Self.labels {
            let padded = name.padding(toLength: 26, withPad: " ", startingAt: 0)
            lines.append("  " + padded + String(format: " %4d  %5.1f %%", s.count(rel),
                                                 Double(s.count(rel)) / Double(max(1, s.total)) * 100))
        }
        lines.append(String(format: "  Camelot-inkompatibel (gleichnamig + falsch): %.1f %%", s.incompatiblePercent))
        lines.append("  ohne Ergebnis: \(evaluation.noResult), davon Fehler: \(evaluation.errors)")
        lines.append(String(format: "  Laufzeit pro Track: Median %.2f s, P90 %.2f s (bei %d parallel)",
                            evaluation.secondsPercentile(0.5), evaluation.secondsPercentile(0.9), options.jobs))
        if options.byGenre {
            lines.append("Nach Genre (n ≥ \(Self.minGenreGroup)):")
            for g in genreScores {
                lines.append("  " + "\(g.genre) (\(g.score.total))".padding(toLength: 28, withPad: " ", startingAt: 0)
                             + String(format: " MIREX %5.1f  exakt %5.1f %%  inkompatibel %5.1f %%", g.score.score,
                                      Double(g.score.count(.exact)) / Double(g.score.total) * 100, g.score.incompatiblePercent))
            }
        }
        return lines.joined(separator: "\n")
    }

    func write(to dir: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        var base = "\(date)-\(analyzer.name)-\(options.set)"
        if analyzer.kind == .chroma { base += "-\(analyzer.configID)" }
        if let label = options.label { base += "-\(label)" }
        if let limit = options.limit { base += "-limit\(limit)" }

        let md = dir.appending(path: "\(base).md")
        try markdown(date: date).write(to: md, atomically: true, encoding: .utf8)
        var written = [md]
        if analyzer.reportsDetails {
            let csvURL = dir.appending(path: "\(base).csv")
            try csv.write(to: csvURL, atomically: true, encoding: .utf8)
            written.append(csvURL)
        }
        return written
    }

    private func markdown(date: String) -> String {
        let s = evaluation.score
        var md = """
        # Key-Messung: \(analyzer.name), Set `\(options.set)`

        - Datum: \(date)
        - Analyzer: `\(analyzer.name)` (Konfiguration `\(analyzer.configID)`)\(analyzer.parameterSummary.map { "\n- Parameter: \($0)" } ?? "")
        - Referenz: `\(options.referencePath)`\(options.limit.map { ", nur die ersten \($0) Tracks" } ?? "")
        - Tracks: \(s.total), ohne Ergebnis: \(evaluation.noResult) (davon Fehler: \(evaluation.errors))

        **MIREX-Score: \(String(format: "%.1f", s.score))**

        | Beziehung | Anzahl | Anteil |
        |---|---:|---:|

        """
        for (rel, name) in Self.labels {
            md += "| \(name) | \(s.count(rel)) | \(String(format: "%.1f %%", Double(s.count(rel)) / Double(max(1, s.total)) * 100)) |\n"
        }
        md += String(format: "\nCamelot-inkompatible Fehler (gleichnamig + falsch): **%.1f %%**\n", s.incompatiblePercent)
        md += String(format: "\nLaufzeit pro Track (inkl. Dekodieren, %d parallel): Median %.2f s, P90 %.2f s.\n",
                     options.jobs, evaluation.secondsPercentile(0.5), evaluation.secondsPercentile(0.9))

        if options.byGenre {
            md += "\n## Nach Genre (nur Gruppen ab \(Self.minGenreGroup) Tracks)\n\n| Genre | n | MIREX | Exakt | Camelot-inkompatibel |\n|---|---:|---:|---:|---:|\n"
            for g in genreScores {
                md += "| \(g.genre) | \(g.score.total) | \(String(format: "%.1f", g.score.score)) | "
                    + String(format: "%.1f %%", Double(g.score.count(.exact)) / Double(g.score.total) * 100)
                    + " | \(String(format: "%.1f %%", g.score.incompatiblePercent)) |\n"
            }
        }

        if analyzer.reportsDetails {
            let misses = evaluation.rows.filter { $0.relation != .exact }
            md += "\n## Fehltreffer (\(misses.count))\n\n| Track | Label | erwartet | erkannt | Beziehung |\n|---|---|---|---|---|\n"
            for r in misses {
                md += "| \(r.track.id) | \(r.track.label) | \(r.track.key) | \(r.estimated ?? "–") | \(r.relation.rawValue) |\n"
            }
        } else {
            md += "\nNur Gesamtscore als Vergleichswert – keine Einzelergebnisse (KEY-spec.md §1).\n"
        }
        return md
    }

    private var csv: String {
        var out = "id,set,file,expected,estimated,relation,points,seconds,error\n"
        for r in evaluation.rows {
            let fields = [r.track.id, r.track.set, r.track.file, r.track.key, r.estimated ?? "",
                          r.relation.rawValue, String(r.relation.points), String(format: "%.3f", r.seconds), r.error ?? ""]
            out += fields.map { f in f.contains(",") || f.contains("\"") ? "\"\(f.replacingOccurrences(of: "\"", with: "\"\""))\"" : f }
                .joined(separator: ",") + "\n"
        }
        return out
    }
}
