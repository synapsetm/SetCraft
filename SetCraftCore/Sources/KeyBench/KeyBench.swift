import Foundation
import GPLBaselines
import SetCraftCore

/// Mess-Harness für die Key-Erkennung (docs/design/KEY-spec.md §7).
///
///     swift run -c release --package-path SetCraftCore KeyBench \
///         --analyzer keyfinder --set test
///
/// Liest `docs/research/key-datasets/reference.json`, analysiert alle Tracks
/// des Sets parallel, bewertet nach MIREX und schreibt einen Bericht nach
/// `docs/research/key-results/`. Gecacht wird in `TestData/KeyDatasets/cache/`:
/// für libKeyFinder der erkannte Key, für den ChromaKeyAnalyzer das
/// Chromagramm (pro Spektral-Konfiguration). Profile, Ähnlichkeitsmass und
/// Oktav-Gewichte lassen sich so ohne neue Analyse variieren.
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
        if o.mode == .tempo {
            try await TempoBench.run(o)
            return
        }
        if o.mode == .drift {
            try await DriftBench.run(o)
            return
        }
        let reference = try Reference.load(o.root.appending(path: o.referencePath))
        let dataRoot = o.root.appending(path: o.dataPath ?? reference.dataRoot)
        var tracks = reference.tracks.filter { $0.set == o.set }
        guard !tracks.isEmpty else {
            let sets = Set(reference.tracks.map(\.set)).sorted().joined(separator: ", ")
            throw UsageError(message: "Set '\(o.set)' ist leer. Vorhanden: \(sets)")
        }
        if let limit = o.limit { tracks = Array(tracks.prefix(limit)) }

        if o.tune {
            // Getunt wird nur auf train – die Test-Sets bleiben für den Entscheid (KEY-spec.md §9).
            guard o.set == "train" else {
                throw UsageError(message: "--tune ist nur auf --set train erlaubt (KEY-spec.md §9).")
            }
            let chroma = try await chromaResults(tracks, dataRoot: dataRoot, options: o)
            let tuner = Tuner(tracks: tracks, chroma: chroma, base: o.analyzer.chroma, folds: o.folds)
            try await tuner.run(options: o)
            return
        }

        let entries: [String: KeyEntry]
        switch o.analyzer.kind {
        case .keyfinder:
            entries = try await keyFinderResults(tracks, dataRoot: dataRoot, options: o)
        case .chroma:
            let chroma = try await chromaResults(tracks, dataRoot: dataRoot, options: o)
            let analyzer = ChromaKeyAnalyzer(config: o.analyzer.chroma)
            let classifier = KeyClassifier(profiles: o.analyzer.chroma.profiles, similarity: o.analyzer.chroma.similarity)
            entries = chroma.mapValues { e in
                KeyEntry(key: e.result.flatMap { analyzer.classify($0, using: classifier) }?.description,
                         seconds: e.seconds, error: e.error)
            }
        }

        let evaluation = Evaluation(tracks: tracks, results: entries)
        let report = Report(options: o, analyzer: o.analyzer, evaluation: evaluation)
        print(report.summary)
        if o.write {
            let paths = try report.write(to: o.root.appending(path: o.outPath))
            for p in paths { print("→ \(p.path(percentEncoded: false))") }
        }
    }

    // MARK: - Analyse mit Cache

    static func keyFinderResults(_ tracks: [Reference.Track], dataRoot: URL,
                                 options o: Options) async throws -> [String: KeyEntry] {
        try await cached(tracks.map(\.file), cacheURL: dataRoot.appending(path: "cache/keyfinder-libkeyfinder-v1.json"),
                         label: "keyfinder (libkeyfinder-v1)", dataRoot: dataRoot, options: o) { url in
            let t0 = Date()
            do {
                let key = try await KeyFinderAnalyzer().analyzeKey(url: url)
                return KeyEntry(key: key?.description, seconds: Date().timeIntervalSince(t0), error: nil)
            } catch {
                return KeyEntry(key: nil, seconds: Date().timeIntervalSince(t0), error: error.localizedDescription)
            }
        }
    }

    static func chromaResults(_ tracks: [Reference.Track], dataRoot: URL,
                              options o: Options) async throws -> [String: ChromaEntry] {
        let config = o.analyzer.chroma
        return try await cached(tracks.map(\.file), cacheURL: dataRoot.appending(path: "cache/chroma-spectral-\(config.spectralID).json"),
                                label: "chroma (Spektrum \(config.spectralID))", dataRoot: dataRoot, options: o) { url in
            let t0 = Date()
            do {
                let result = try await ChromaKeyAnalyzer(config: config).analyzeChroma(url: url)
                return ChromaEntry(result: result, seconds: Date().timeIntervalSince(t0), error: nil)
            } catch {
                return ChromaEntry(result: nil, seconds: Date().timeIntervalSince(t0), error: error.localizedDescription)
            }
        }
    }

    /// Analysiert, was noch nicht im Cache steht, und gibt alle Einträge zurück.
    static func cached<E: Codable & Sendable>(
        _ files: [String], cacheURL: URL, label: String, dataRoot: URL, options o: Options,
        work: @escaping @Sendable (URL) async -> E
    ) async throws -> [String: E] {
        var cache = o.useCache ? JSONCache<E>.load(cacheURL) : JSONCache<E>()
        let todo = files.filter { cache.entries[$0] == nil }
        print("KeyBench: \(label), Set '\(o.set)': \(files.count) Tracks, "
              + "\(files.count - todo.count) aus dem Cache, \(todo.count) zu analysieren, \(o.jobs) parallel")
        let fresh = await process(todo, dataRoot: dataRoot, jobs: o.jobs, work: work)
        for (file, entry) in fresh { cache.entries[file] = entry }
        if o.useCache && !fresh.isEmpty { try cache.save(cacheURL) }
        return cache.entries
    }

    /// Arbeitet `tracks` mit höchstens `jobs` gleichzeitigen Analysen ab.
    /// Jede Analyse erzeugt ihre eigene Analyzer-Instanz – ein Actor würde
    /// sonst alles serialisieren.
    static func process<E: Sendable>(_ files: [String], dataRoot: URL, jobs: Int,
                                     work: @escaping @Sendable (URL) async -> E) async -> [String: E] {
        var results: [String: E] = [:]
        var pending = files.makeIterator()
        var done = 0
        await withTaskGroup(of: (String, E).self) { group in
            func enqueue() {
                guard let file = pending.next() else { return }
                let url = dataRoot.appending(path: file)
                group.addTask { (file, await work(url)) }
            }
            for _ in 0..<max(1, jobs) { enqueue() }
            for await (file, entry) in group {
                results[file] = entry
                done += 1
                if done % 100 == 0 || done == files.count {
                    print("  \(done)/\(files.count)")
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

    /// Kennung für Berichts-Dateinamen.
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
        return Self.describe(chroma)
    }

    static func describe(_ c: ChromaKeyConfig) -> String {
        describeClassification(c) + ", " + describeSpectral(c)
    }

    static func describeClassification(_ c: ChromaKeyConfig) -> String {
        var parts = ["Profil \(c.profiles.name)", c.similarity.rawValue, "Oktav-Gewichte \(describeWeights(c.octaveWeights))"]
        if !c.overtones.isNone {
            parts.append(String(format: "Obertöne h3 %g / h5 %g / h6 %g", c.overtones.h3, c.overtones.h5, c.overtones.h6))
        }
        return parts.joined(separator: ", ")
    }

    static func describeSpectral(_ c: ChromaKeyConfig) -> String {
        var parts = ["p = \(c.qStretch)", "\(c.octaves) Oktaven ab MIDI \(c.lowestMIDINote)", "FFT \(c.fftSize)/\(c.hopSize)",
                     "Tiefpass \(Int(c.lowpassCutoffHz)) Hz", "Ziel-Rate \(Int(c.targetSampleRate)) Hz"]
        if let eta = c.frameCompression { parts.append(String(format: "Kompression η = %g", eta)) }
        if c.tuningSearch { parts.append("Stimmungssuche ±⅓ Halbton") }
        return parts.joined(separator: ", ")
    }

    static func describeWeights(_ w: [Double]) -> String {
        w.isEmpty || w.allSatisfy { $0 == 1 } ? "alle 1" : w.map { String(format: "%g", $0) }.joined(separator: "/")
    }
}
