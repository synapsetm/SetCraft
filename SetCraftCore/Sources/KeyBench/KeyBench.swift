import Foundation
import SetCraftCore

/// Mess-Harness für die Key-Erkennung (docs/design/KEY-spec.md §7).
///
///     swift run -c release --package-path SetCraftCore KeyBench \
///         --analyzer keyfinder --set test
///
/// Liest `docs/research/key-datasets/reference.json`, analysiert alle Tracks
/// des Sets parallel, bewertet nach MIREX und schreibt einen Bericht nach
/// `docs/research/key-results/`. Ergebnisse werden pro Datei und Analyzer-
/// Konfiguration in `TestData/KeyDatasets/cache/` gecacht.
@main
struct KeyBench {

    static func main() async {
        do {
            let options = try Options.parse(Array(CommandLine.arguments.dropFirst()))
            try await run(options)
        } catch let error as UsageError {
            FileHandle.standardError.write(Data("\(error.message)\n\n\(Options.usage)\n".utf8))
            exit(2)
        } catch {
            FileHandle.standardError.write(Data("Fehler: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func run(_ o: Options) async throws {
        let reference = try Reference.load(o.root.appending(path: o.referencePath))
        let dataRoot = o.root.appending(path: o.dataPath ?? reference.dataRoot)
        var tracks = reference.tracks.filter { $0.set == o.set }
        guard !tracks.isEmpty else {
            let sets = Set(reference.tracks.map(\.set)).sorted().joined(separator: ", ")
            throw UsageError(message: "Set '\(o.set)' ist leer. Vorhanden: \(sets)")
        }
        if let limit = o.limit { tracks = Array(tracks.prefix(limit)) }

        let analyzer = o.analyzer
        let cacheURL = dataRoot.appending(path: "cache/\(analyzer.name)-\(analyzer.configID).json")
        let cache = o.useCache ? ResultCache.load(cacheURL) : ResultCache()

        let todo = tracks.filter { cache.entries[$0.file] == nil }
        print("KeyBench: \(analyzer.name) (\(analyzer.configID)), Set '\(o.set)': \(tracks.count) Tracks, "
              + "\(tracks.count - todo.count) aus dem Cache, \(todo.count) zu analysieren, \(o.jobs) parallel")

        let started = Date()
        let fresh = await analyze(todo, dataRoot: dataRoot, analyzer: analyzer, jobs: o.jobs)
        var merged = cache
        for (file, entry) in fresh { merged.entries[file] = entry }
        if o.useCache { try merged.save(cacheURL) }
        let wall = Date().timeIntervalSince(started)

        let evaluation = Evaluation(tracks: tracks, results: merged.entries)
        let report = Report(options: o, analyzer: analyzer, evaluation: evaluation,
                            analysedNow: todo.count, wallSeconds: wall)
        print(report.summary)
        if o.write {
            let paths = try report.write(to: o.root.appending(path: o.outPath))
            for p in paths { print("→ \(p.path(percentEncoded: false))") }
        }
    }

    /// Arbeitet `tracks` mit höchstens `jobs` gleichzeitigen Analysen ab.
    /// Jede Analyse bekommt eine eigene Analyzer-Instanz – ein Actor würde
    /// sonst alles serialisieren.
    static func analyze(_ tracks: [Reference.Track], dataRoot: URL,
                        analyzer: AnalyzerChoice, jobs: Int) async -> [String: ResultCache.Entry] {
        var results: [String: ResultCache.Entry] = [:]
        var pending = tracks.makeIterator()
        var done = 0
        await withTaskGroup(of: (String, ResultCache.Entry).self) { group in
            func enqueue() {
                guard let track = pending.next() else { return }
                let url = dataRoot.appending(path: track.file)
                group.addTask {
                    let t0 = Date()
                    do {
                        let key = try await analyzer.make().analyzeKey(url: url)
                        return (track.file, .init(key: key?.description, seconds: Date().timeIntervalSince(t0), error: nil))
                    } catch {
                        return (track.file, .init(key: nil, seconds: Date().timeIntervalSince(t0),
                                                  error: error.localizedDescription))
                    }
                }
            }
            for _ in 0..<max(1, jobs) { enqueue() }
            for await (file, entry) in group {
                results[file] = entry
                done += 1
                if done % 25 == 0 || done == tracks.count {
                    print("  \(done)/\(tracks.count)")
                }
                enqueue()
            }
        }
        return results
    }
}

// MARK: - Analyzer-Auswahl

struct AnalyzerChoice: Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case keyfinder
        case chroma
    }

    var kind: Kind = .keyfinder
    /// Nur für `.chroma`.
    var chroma = ChromaKeyConfig()

    var name: String { kind.rawValue }

    /// Fliesst in den Cache-Schlüssel. Ändert sich der Analyzer oder seine
    /// Parameter, muss sich diese ID ändern.
    var configID: String {
        switch kind {
        case .keyfinder: "libkeyfinder-v1"
        case .chroma: "\(chroma.profiles.name)-\(chroma.configID)"
        }
    }

    /// Ob Einzelergebnisse (Fehltreffer-Liste, CSV) geschrieben werden dürfen.
    /// Für libKeyFinder bewusst nicht: nur Gesamtscore als Vergleichswert,
    /// damit niemand gegen dessen Einzelausgaben optimiert (KEY-spec.md §1).
    var reportsDetails: Bool { kind != .keyfinder }

    /// Lesbare Parameterliste für den Bericht.
    var parameterSummary: String? {
        guard kind == .chroma else { return nil }
        let c = chroma
        return "Profile \(c.profiles.name), \(c.similarity.rawValue), p = \(c.qStretch), "
            + "\(c.octaves) Oktaven ab MIDI \(c.lowestMIDINote), FFT \(c.fftSize)/\(c.hopSize), "
            + "Tiefpass \(Int(c.lowpassCutoffHz)) Hz, Ziel-Rate \(Int(c.targetSampleRate)) Hz"
    }

    func make() -> any KeyAnalyzer {
        switch kind {
        case .keyfinder: KeyFinderAnalyzer()
        case .chroma: ChromaKeyAnalyzer(config: chroma)
        }
    }
}
