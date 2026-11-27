import Foundation
import SetCraftCore

// MARK: - Optionen

struct UsageError: Error { let message: String }

struct Options: Sendable {
    var root: URL
    var referencePath = "docs/research/key-datasets/reference.json"
    var dataPath: String?
    var outPath = "docs/research/key-results"
    var analyzer: AnalyzerChoice = .keyfinder
    var set = "test"
    var jobs = ProcessInfo.processInfo.activeProcessorCount
    var limit: Int?
    var useCache = true
    var write = true
    var label: String?

    static let usage = """
    KeyBench – MIREX-Messung der Key-Erkennung (docs/design/KEY-spec.md §7)

      --analyzer <name>   \(AnalyzerChoice.allCases.map(\.rawValue).joined(separator: " | ")) (Default: keyfinder)
      --set <name>        train | test | test-original (Default: test)
      --jobs <n>          gleichzeitige Analysen (Default: Anzahl Kerne)
      --limit <n>         nur die ersten n Tracks (Schnelltest)
      --label <text>      Zusatz im Dateinamen des Berichts
      --no-cache          Cache weder lesen noch schreiben
      --no-write          keinen Bericht schreiben, nur Zusammenfassung ausgeben
      --root <pfad>       Repo-Root (Default: wird ab dem Arbeitsordner gesucht)
      --data <pfad>       Datenordner relativ zum Root (Default: dataRoot aus reference.json)
    """

    static func parse(_ args: [String]) throws -> Options {
        var o = Options(root: findRoot())
        var it = args.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let v = it.next() else { throw UsageError(message: "\(flag) braucht einen Wert") }
            return v
        }
        while let arg = it.next() {
            switch arg {
            case "--analyzer":
                let v = try value(arg)
                guard let a = AnalyzerChoice(rawValue: v) else { throw UsageError(message: "Unbekannter Analyzer: \(v)") }
                o.analyzer = a
            case "--set": o.set = try value(arg)
            case "--jobs":
                guard let n = Int(try value(arg)), n > 0 else { throw UsageError(message: "--jobs braucht eine Zahl > 0") }
                o.jobs = n
            case "--limit":
                guard let n = Int(try value(arg)), n > 0 else { throw UsageError(message: "--limit braucht eine Zahl > 0") }
                o.limit = n
            case "--label": o.label = try value(arg)
            case "--no-cache": o.useCache = false
            case "--no-write": o.write = false
            case "--root": o.root = URL(filePath: try value(arg), directoryHint: .isDirectory)
            case "--data": o.dataPath = try value(arg)
            case "-h", "--help": throw UsageError(message: "")
            default: throw UsageError(message: "Unbekannte Option: \(arg)")
            }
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

struct ResultCache: Codable, Sendable {
    struct Entry: Codable, Sendable {
        /// Erkannter Camelot-Key, `nil` bei Silence oder Fehler.
        let key: String?
        let seconds: Double
        let error: String?
    }
    /// Schlüssel: Dateipfad relativ zum Datenordner.
    var entries: [String: Entry] = [:]

    static func load(_ url: URL) -> ResultCache {
        guard let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(ResultCache.self, from: data) else { return ResultCache() }
        return cache
    }

    func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        try enc.encode(self).write(to: url, options: .atomic)
    }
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

    init(tracks: [Reference.Track], results: [String: ResultCache.Entry]) {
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
    let analysedNow: Int
    let wallSeconds: Double

    private static let labels: [(KeyRelation, String)] = [
        (.exact, "Exakt"), (.fifth, "Quinte (Dominante)"), (.fourth, "Quarte (Subdominante)"),
        (.relative, "Paralleltonart (relativ)"), (.parallel, "Gleichnamig (parallel)"), (.other, "Falsch"),
    ]

    var summary: String {
        let s = evaluation.score
        var lines = ["", String(format: "MIREX %.1f  (%d Tracks)", s.score, s.total)]
        for (rel, name) in Self.labels {
            let padded = name.padding(toLength: 26, withPad: " ", startingAt: 0)
            lines.append("  " + padded + String(format: " %4d  %5.1f %%", s.count(rel),
                                                 Double(s.count(rel)) / Double(max(1, s.total)) * 100))
        }
        lines.append("  ohne Ergebnis: \(evaluation.noResult), davon Fehler: \(evaluation.errors)")
        lines.append(String(format: "  Laufzeit pro Track: Median %.2f s, P90 %.2f s (bei %d parallel)",
                            evaluation.secondsPercentile(0.5), evaluation.secondsPercentile(0.9), options.jobs))
        return lines.joined(separator: "\n")
    }

    func write(to dir: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        var base = "\(date)-\(analyzer.name)-\(options.set)"
        if let label = options.label { base += "-\(label)" }
        if options.limit != nil { base += "-limit\(options.limit!)" }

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
        - Analyzer: `\(analyzer.name)` (Konfiguration `\(analyzer.configID)`)
        - Referenz: `\(options.referencePath)`\(options.limit.map { ", nur die ersten \($0) Tracks" } ?? "")
        - Tracks: \(s.total), ohne Ergebnis: \(evaluation.noResult) (davon Fehler: \(evaluation.errors))

        **MIREX-Score: \(String(format: "%.1f", s.score))**

        | Beziehung | Anzahl | Anteil |
        |---|---:|---:|

        """
        for (rel, name) in Self.labels {
            md += "| \(name) | \(s.count(rel)) | \(String(format: "%.1f %%", Double(s.count(rel)) / Double(max(1, s.total)) * 100)) |\n"
        }
        md += String(format: "\nLaufzeit pro Track (inkl. Dekodieren, %d parallel): Median %.2f s, P90 %.2f s.\n",
                     options.jobs, evaluation.secondsPercentile(0.5), evaluation.secondsPercentile(0.9))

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
