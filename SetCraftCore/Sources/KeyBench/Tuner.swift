import Foundation
import SetCraftCore

/// Schritt 5 der KEY-spec (§8): die Klassifikation auf dem Train-Set tunen.
///
/// Arbeitet nur mit zwischengespeicherten Chromagrammen – eine Variante kostet
/// deshalb Millisekunden statt einer neuen Analyse.
///
/// 1. **Raster:** alle eingebauten Profile × Kosinus/Korrelation × einige
///    Oktav-Gewichtungen. Hier wird nichts angepasst, nur ausgewählt.
/// 2. **Koordinatensuche** ab dem besten Rasterpunkt, in drei Suchräumen:
///    nur Oktav-Gewichte (eine Referenz-Oktave fest bei 1), nur die 22
///    Profilwerte (Tonika fest) oder beides – je mit groben und feinen
///    Schritten. Kosinus und Korrelation sind skalierungs-invariant, die festen
///    Werte nehmen also keine Freiheit weg.
/// 3. **Modellauswahl per Kreuzvalidierung:** jede Variante sucht pro Fold auf
///    den übrigen Folds und wird auf dem zurückgehaltenen bewertet. Gewählt
///    wird nach der 1-SE-Regel (Hastie/Tibshirani/Friedman, *The Elements of
///    Statistical Learning*, §7.10) die einfachste Variante, die höchstens einen
///    Standardfehler unter der besten liegt. Bringt sie keinen Gewinn, bleibt
///    der Startpunkt.
/// 4. **Endgültige Suche** mit der gewählten Variante auf dem ganzen Train-Set.
struct Tuner: Sendable {

    struct Sample: Sendable {
        let chroma: ChromaResult?
        let reference: CamelotKey
        let fold: Int
    }

    struct Candidate: Sendable {
        var label: String
        var profiles: KeyProfiles
        var similarity: ChromaKeyConfig.Similarity
        var weights: [Double]
    }

    enum Coordinate: Sendable {
        case major(Int)
        case minor(Int)
        case weight(Int)
    }

    enum SearchSpace: String, CaseIterable, Sendable {
        case weights = "nur Oktav-Gewichte"
        case profiles = "nur Profilwerte"
        case both = "Profile + Oktav-Gewichte"
    }

    /// Suchraum plus Schrittfolge. Reihenfolge in `variants` = von einfach zu komplex.
    struct Variant: Sendable {
        let space: SearchSpace
        let steps: [Double]
        var label: String { "\(space.rawValue), Schritte bis \(steps.last.map { String(format: "%g", $0) } ?? "–")" }
    }

    struct VariantResult: Sendable {
        let variant: Variant
        let folds: [FoldResult]
        let cvStart: Double
        let cvTuned: Double
        var gain: Double { cvTuned - cvStart }

        /// Standardfehler des mittleren Gewinns über die Folds (gepaart gegen den
        /// Start, damit unterschiedlich schwere Folds sich herauskürzen).
        var gainSE: Double {
            let d = folds.map { $0.tunedScore - $0.startScore }
            guard d.count > 1 else { return 0 }
            let m = d.reduce(0, +) / Double(d.count)
            let v = d.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(d.count - 1)
            return (v / Double(d.count)).squareRoot()
        }
    }

    struct FoldResult: Sendable {
        let fold: Int
        let validationCount: Int
        let startScore: Double
        let tunedScore: Double
        let tunedTrainScore: Double
    }

    let samples: [Sample]
    let base: ChromaKeyConfig
    let folds: Int
    /// Diese Oktave bleibt bei Gewicht 1 (C4–B4 bei 6 Oktaven ab C1).
    let referenceOctave: Int

    static let variants: [Variant] = SearchSpace.allCases.flatMap { space in
        [Variant(space: space, steps: [0.1, 0.05]), Variant(space: space, steps: [0.1, 0.05, 0.025, 0.0125])]
    }
    static let maxPassesPerStep = 8

    init(tracks: [Reference.Track], chroma: [String: ChromaEntry], base: ChromaKeyConfig, folds: Int) {
        samples = tracks.compactMap { t in
            guard let ref = CamelotKey(t.key) else { return nil }
            return Sample(chroma: chroma[t.file]?.result, reference: ref, fold: Self.fold(of: t.id, folds: folds))
        }
        self.base = base
        self.folds = folds
        referenceOctave = min(3, max(0, base.octaves - 1))
    }

    /// Feste Fold-Zuordnung über einen FNV-1a-Hash der Track-ID (Swifts
    /// `hashValue` ist pro Prozess zufällig und taugt dafür nicht).
    static func fold(of id: String, folds: Int) -> Int {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in id.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return Int(h % UInt64(folds))
    }

    // MARK: - Bewertung

    func config(for c: Candidate) -> ChromaKeyConfig {
        var config = base
        config.profiles = c.profiles
        config.similarity = c.similarity
        config.octaveWeights = c.weights
        return config
    }

    /// MIREX-Punkte ×10 als Ganzzahl (exakt 10, Quinte/Quarte 5, relativ 3,
    /// gleichnamig 2), damit Vergleiche nicht an Rundungsfehlern hängen.
    func points(_ c: Candidate, _ indices: [Int]) -> Int {
        let analyzer = ChromaKeyAnalyzer(config: config(for: c))
        let classifier = KeyClassifier(profiles: c.profiles, similarity: c.similarity)
        var total = 0
        for i in indices {
            let s = samples[i]
            let est = s.chroma.flatMap { analyzer.classify($0, using: classifier) }
            total += Int((KeyRelation(estimated: est, reference: s.reference).points * 10).rounded())
        }
        return total
    }

    func score(_ c: Candidate, _ indices: [Int]) -> Double {
        indices.isEmpty ? 0 : Double(points(c, indices)) / Double(indices.count) * 10
    }

    func mirex(_ c: Candidate, _ indices: [Int]) -> MIREXScore {
        let analyzer = ChromaKeyAnalyzer(config: config(for: c))
        let classifier = KeyClassifier(profiles: c.profiles, similarity: c.similarity)
        var s = MIREXScore()
        for i in indices {
            let est = samples[i].chroma.flatMap { analyzer.classify($0, using: classifier) }
            s.add(KeyRelation(estimated: est, reference: samples[i].reference))
        }
        return s
    }

    // MARK: - Raster

    func weightPresets() -> [(String, [Double])] {
        let n = base.octaves
        let ones = [Double](repeating: 1, count: n)
        var presets: [(String, [Double])] = [("alle 1", ones)]
        if n > 1 {
            var a = ones; a[0] = 0; presets.append(("ohne tiefste", a))
            var b = ones; b[n - 1] = 0; presets.append(("ohne höchste", b))
            var c = ones; c[0] = 0.5; presets.append(("tiefste ×0.5", c))
            var d = ones; d[0] = 0.5; d[1] = 0.5; presets.append(("zwei tiefste ×0.5", d))
            var e = ones; e[0] = 2; presets.append(("tiefste ×2", e))
        }
        return presets
    }

    func gridCandidates() -> [Candidate] {
        var out: [Candidate] = []
        for profiles in KeyProfiles.builtIn {
            for similarity in [ChromaKeyConfig.Similarity.cosine, .correlation] {
                for (label, weights) in weightPresets() {
                    out.append(Candidate(label: "\(profiles.name) / \(similarity.rawValue) / \(label)",
                                         profiles: profiles, similarity: similarity, weights: weights))
                }
            }
        }
        return out
    }

    // MARK: - Koordinatensuche

    /// Gleiche Klassifikation, aber Profile auf Maximum 1 und Gewichte auf
    /// Referenz-Oktave 1 skaliert (ändert wegen der Invarianz nichts am Ergebnis).
    func normalized(_ c: Candidate) -> Candidate {
        var n = c
        if let m = c.profiles.major.max(), m > 0 { n.profiles.major = c.profiles.major.map { $0 / m } }
        if let m = c.profiles.minor.max(), m > 0 { n.profiles.minor = c.profiles.minor.map { $0 / m } }
        var w = (0..<base.octaves).map { $0 < c.weights.count ? c.weights[$0] : 1 }
        let ref = w[referenceOctave]
        if ref > 0 { w = w.map { $0 / ref } }
        n.weights = w
        return n
    }

    func moved(_ c: Candidate, _ coord: Coordinate, by delta: Double) -> Candidate? {
        var n = c
        switch coord {
        case .major(let i):
            let v = min(1.5, max(0, c.profiles.major[i] + delta))
            guard v != c.profiles.major[i] else { return nil }
            n.profiles.major[i] = v
        case .minor(let i):
            let v = min(1.5, max(0, c.profiles.minor[i] + delta))
            guard v != c.profiles.minor[i] else { return nil }
            n.profiles.minor[i] = v
        case .weight(let o):
            let v = min(3, max(0, c.weights[o] + 2 * delta))
            guard v != c.weights[o] else { return nil }
            n.weights[o] = v
        }
        return n
    }

    func coordinates(_ space: SearchSpace) -> [Coordinate] {
        let profile: [Coordinate] = (1..<12).map { .major($0) } + (1..<12).map { .minor($0) }
        let weights: [Coordinate] = (0..<base.octaves).filter { $0 != referenceOctave }.map { .weight($0) }
        switch space {
        case .weights: return weights
        case .profiles: return profile
        case .both: return profile + weights
        }
    }

    func search(from start: Candidate, on indices: [Int], variant: Variant) -> Candidate {
        var current = normalized(start)
        current.label = "getunt ab \(start.label)"
        current.profiles.name = "tuned"
        var currentPoints = points(current, indices)
        let coords = coordinates(variant.space)
        for step in variant.steps {
            for _ in 0..<Self.maxPassesPerStep {
                var improved = false
                for coord in coords {
                    var best: (Candidate, Int)?
                    for delta in [step, -step] {
                        guard let cand = moved(current, coord, by: delta) else { continue }
                        let p = points(cand, indices)
                        if p > (best?.1 ?? currentPoints) { best = (cand, p) }
                    }
                    if let best {
                        current = best.0
                        currentPoints = best.1
                        improved = true
                    }
                }
                if !improved { break }
            }
        }
        return current
    }

    func crossValidate(from start: Candidate, variant: Variant) async -> [FoldResult] {
        await withTaskGroup(of: FoldResult.self) { group in
            for f in 0..<folds {
                group.addTask {
                    let train = samples.indices.filter { samples[$0].fold != f }
                    let validation = samples.indices.filter { samples[$0].fold == f }
                    let tuned = search(from: start, on: train, variant: variant)
                    return FoldResult(fold: f, validationCount: validation.count,
                                      startScore: score(start, validation),
                                      tunedScore: score(tuned, validation),
                                      tunedTrainScore: score(tuned, train))
                }
            }
            var results: [FoldResult] = []
            for await r in group { results.append(r) }
            return results.sorted { $0.fold < $1.fold }
        }
    }

    static func rounded(_ c: Candidate, places: Int = 3) -> Candidate {
        let f = pow(10, Double(places))
        var n = c
        n.profiles.major = c.profiles.major.map { ($0 * f).rounded() / f }
        n.profiles.minor = c.profiles.minor.map { ($0 * f).rounded() / f }
        n.weights = c.weights.map { ($0 * f).rounded() / f }
        return n
    }

    // MARK: - Ablauf

    func run(options o: Options) async throws {
        let all = Array(samples.indices)
        let missing = samples.filter { $0.chroma == nil }.count
        let foldSizes = (0..<folds).map { f in samples.filter { $0.fold == f }.count }
        print("Tuning auf train: \(samples.count) Tracks (\(missing) ohne Chromagramm), "
              + "\(folds) Folds (\(foldSizes.map(String.init).joined(separator: "/"))), Spektrum \(base.spectralID), p = \(base.qStretch)")

        // 1. Raster
        let t0 = Date()
        let scored: [(Candidate, Double)] = gridCandidates().map { c in (c, score(c, all)) }
        let grid = scored.sorted { (a: (Candidate, Double), b: (Candidate, Double)) -> Bool in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.label < b.0.label
        }
        print("\nRaster (\(grid.count) Varianten, \(String(format: "%.1f", Date().timeIntervalSince(t0))) s), beste 10:")
        for (c, s) in grid.prefix(10) { print(String(format: "  %5.2f  ", s) + c.label) }
        let start = grid[0].0
        print(String(format: "BEST %.2f ", grid[0].1) + start.label)
        if o.gridOnly { return }

        let startPoints = points(start, all)
        if points(normalized(start), all) != startPoints {
            print("Warnung: Normierung verändert das Ergebnis – Invarianz verletzt?")
        }

        // 2./3. Modellauswahl per Kreuzvalidierung
        let t1 = Date()
        var results: [VariantResult] = []
        for v in Self.variants {
            let cv = await crossValidate(from: start, variant: v)
            results.append(VariantResult(variant: v, folds: cv,
                                         cvStart: Self.weightedMean(cv.map { ($0.startScore, $0.validationCount) }),
                                         cvTuned: Self.weightedMean(cv.map { ($0.tunedScore, $0.validationCount) })))
        }
        print("\nKreuzvalidierung je Variante (\(String(format: "%.1f", Date().timeIntervalSince(t1))) s, zurückgehaltener Fold):")
        for r in results {
            let deltas = r.folds.map { String(format: "%+.1f", $0.tunedScore - $0.startScore) }.joined(separator: " ")
            print("  " + r.variant.label.padding(toLength: 48, withPad: " ", startingAt: 0)
                  + String(format: " %.2f → %.2f (%+.2f)  Folds: ", r.cvStart, r.cvTuned, r.gain) + deltas)
        }
        // 1-SE-Regel: einfachste Variante innerhalb eines Standardfehlers der besten.
        var best = results[0]
        for r in results.dropFirst() where r.cvTuned > best.cvTuned + 1e-9 { best = r }
        let threshold = best.cvTuned - best.gainSE
        let chosen = results.first { $0.cvTuned >= threshold - 1e-9 } ?? best
        print(String(format: "Beste: %@ (%.2f, Standardfehler %.2f) → gewählt nach 1-SE-Regel: %@",
                     best.variant.label, best.cvTuned, best.gainSE, chosen.variant.label))

        // 4. Endgültige Suche mit der gewählten Variante – ohne Gewinn bleibt der Start.
        let keepStart = chosen.gain <= 0
        if keepStart { print("Kein Gewinn in der Kreuzvalidierung – der Startpunkt bleibt.") }
        let tuned = keepStart ? normalized(start) : Self.rounded(search(from: start, on: all, variant: chosen.variant))
        let cvStart = chosen.cvStart
        let cvTuned = chosen.cvTuned

        let startMirex = mirex(start, all)
        let tunedMirex = mirex(tuned, all)
        print(String(format: "Ganzes Train-Set (In-Sample): Start %.2f → getunt %.2f", startMirex.score, tunedMirex.score))
        print("  Dur:  " + tuned.profiles.major.map { String(format: "%.3f", $0) }.joined(separator: " "))
        print("  Moll: " + tuned.profiles.minor.map { String(format: "%.3f", $0) }.joined(separator: " "))
        print("  Oktav-Gewichte: " + tuned.weights.map { String(format: "%.3f", $0) }.joined(separator: " "))

        guard o.write else { return }
        let dir = o.root.appending(path: o.outPath)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        var name = "\(date)-chroma-tuning-\(base.spectralID)"
        if let label = o.label { name += "-\(label)" }

        let result = TuningResult(spectralID: base.spectralID, qStretch: base.qStretch, start: start.label,
                                  variant: chosen.variant.label,
                                  similarity: tuned.similarity.rawValue, octaveWeights: tuned.weights,
                                  major: tuned.profiles.major, minor: tuned.profiles.minor,
                                  trainStart: startMirex.score, trainTuned: tunedMirex.score,
                                  cvStart: cvStart, cvTuned: cvTuned)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let jsonURL = dir.appending(path: "\(name).json")
        try enc.encode(result).write(to: jsonURL, options: .atomic)

        let mdURL = dir.appending(path: "\(name).md")
        try markdown(date: date, grid: grid, start: start, results: results, best: best, chosen: chosen,
                     startMirex: startMirex, tuned: tuned, tunedMirex: tunedMirex)
            .write(to: mdURL, atomically: true, encoding: .utf8)
        print("→ \(mdURL.path(percentEncoded: false))\n→ \(jsonURL.path(percentEncoded: false))")
    }

    static func weightedMean(_ values: [(Double, Int)]) -> Double {
        let n = values.reduce(0) { $0 + $1.1 }
        return n > 0 ? values.reduce(0) { $0 + $1.0 * Double($1.1) } / Double(n) : 0
    }

    struct TuningResult: Codable {
        let spectralID: String
        let qStretch: Double
        let start: String
        let variant: String
        let similarity: String
        let octaveWeights: [Double]
        let major: [Double]
        let minor: [Double]
        let trainStart: Double
        let trainTuned: Double
        let cvStart: Double
        let cvTuned: Double
    }

    // MARK: - Bericht

    private func markdown(date: String, grid: [(Candidate, Double)], start: Candidate, results: [VariantResult],
                          best: VariantResult, chosen: VariantResult, startMirex: MIREXScore,
                          tuned: Candidate, tunedMirex: MIREXScore) -> String {
        func f(_ v: Double) -> String { String(format: "%.1f", v) }
        func list(_ v: [Double]) -> String { v.map { String(format: "%.3f", $0) }.joined(separator: ", ") }
        let degrees = ["1", "♭2", "2", "♭3", "3", "4", "♯4", "5", "♭6", "6", "♭7", "7"]

        var md = """
        # Schritt 5: Tuning der Klassifikation auf `train`

        - Datum: \(date)
        - Set: `train`, \(samples.count) Tracks (\(samples.filter { $0.chroma == nil }.count) ohne Chromagramm), \(folds) Folds (feste Zuordnung über einen Hash der Track-ID)
        - Spektralanalyse: \(AnalyzerChoice.describe(base).components(separatedBy: ", ").dropFirst(3).joined(separator: ", ")) (Spektrum `\(base.spectralID)`)
        - Vergleich: libKeyFinder auf `train` **64.9** (nur Gesamtscore)
        - Getunt wird ausschliesslich auf `train`; `test` und `test-original` bleiben für den Entscheid (KEY-spec.md §9).

        ## 1. Raster (ohne Anpassung)

        | Rang | Profil / Ähnlichkeit / Oktav-Gewichte | MIREX |
        |---:|---|---:|

        """
        for (i, entry) in grid.prefix(12).enumerated() {
            md += "| \(i + 1) | \(entry.0.label) | \(f(entry.1)) |\n"
        }
        if let rank = grid.firstIndex(where: { $0.0.label == "krumhansl / cosine / alle 1" }), rank >= 12 {
            md += "| \(rank + 1) | \(grid[rank].0.label) (Sha'ath-Defaults) | \(f(grid[rank].1)) |\n"
        }

        md += """

        ## 2. Modellauswahl per Kreuzvalidierung

        Start: **\(start.label)**. Jede Variante sucht pro Fold auf den übrigen \(folds - 1) Folds und wird
        auf dem zurückgehaltenen bewertet. Der Startpunkt selbst ist auf dem ganzen Train-Set ausgewählt
        (Auswahl unter \(grid.count) festen Varianten, kaum Überanpassung).

        | Variante | Parameter | Start | getunt | Δ | Δ je Fold |
        |---|---:|---:|---:|---:|---|

        """
        for r in results {
            let deltas = r.folds.map { String(format: "%+.1f", $0.tunedScore - $0.startScore) }.joined(separator: " / ")
            var mark = ""
            if r.variant.label == best.variant.label { mark += " (beste)" }
            if r.variant.label == chosen.variant.label { mark += " **← gewählt**" }
            md += "| \(r.variant.label)\(mark) | \(coordinates(r.variant.space).count) | \(f(r.cvStart)) | \(f(r.cvTuned)) | \(String(format: "%+.1f", r.gain)) | \(deltas) |\n"
        }
        md += """

        Auswahl nach der 1-SE-Regel (Hastie/Tibshirani/Friedman, *The Elements of Statistical Learning*,
        §7.10): die einfachste Variante, deren Score höchstens einen Standardfehler unter der besten liegt.
        Standardfehler des Gewinns der besten Variante: \(String(format: "%.2f", best.gainSE)) Punkte, Schwelle
        \(f(best.cvTuned - best.gainSE)). Reihenfolge der Tabelle = von einfach zu komplex.

        Gewählte Variante je Fold:

        | Fold | n | Start | getunt | Δ | getunt (In-Sample) |
        |---:|---:|---:|---:|---:|---:|

        """
        for r in chosen.folds {
            md += "| \(r.fold) | \(r.validationCount) | \(f(r.startScore)) | \(f(r.tunedScore)) | \(String(format: "%+.1f", r.tunedScore - r.startScore)) | \(f(r.tunedTrainScore)) |\n"
        }
        md += "| **Mittel** | \(chosen.folds.reduce(0) { $0 + $1.validationCount }) | **\(f(chosen.cvStart))** | **\(f(chosen.cvTuned))** | **\(String(format: "%+.1f", chosen.gain))** | |\n"

        md += """

        ## 3. Endgültige Suche auf dem ganzen Train-Set (In-Sample, optimistisch)

        | Beziehung | Start | getunt |
        |---|---:|---:|

        """
        for (rel, name) in Report.labels {
            md += "| \(name) | \(startMirex.count(rel)) | \(tunedMirex.count(rel)) |\n"
        }
        md += "| **MIREX** | **\(f(startMirex.score))** | **\(f(tunedMirex.score))** |\n"
        md += "| Camelot-inkompatibel | \(f(startMirex.incompatiblePercent)) % | \(f(tunedMirex.incompatiblePercent)) % |\n"

        md += """

        ## Getuntes Profil (\(tuned.similarity.rawValue), Werte auf 3 Stellen gerundet)

        | Stufe | \(degrees.joined(separator: " | ")) |
        |---|\(String(repeating: "---:|", count: 12))
        | Dur | \(tuned.profiles.major.map { String(format: "%.3f", $0) }.joined(separator: " | ")) |
        | Moll | \(tuned.profiles.minor.map { String(format: "%.3f", $0) }.joined(separator: " | ")) |

        Oktav-Gewichte ab MIDI \(base.lowestMIDINote): \(list(tuned.weights))

        ```swift
        public static let tuned = KeyProfiles(
            name: "tuned",
            major: [\(list(tuned.profiles.major))],
            minor: [\(list(tuned.profiles.minor))]
        )
        // ChromaKeyConfig: similarity = .\(tuned.similarity.rawValue), octaveWeights = [\(list(tuned.weights))]
        ```

        Massgeblich für die Übernahme ist die Kreuzvalidierung, nicht der In-Sample-Wert. Das endgültige
        Urteil fällt auf den Test-Sets (Schritt 6).

        """
        return md
    }
}
