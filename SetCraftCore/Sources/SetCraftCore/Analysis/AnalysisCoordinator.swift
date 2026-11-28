import Foundation
import OSLog

/// Bündelt BPM- und Key-Analyse eines Tracks: Die Datei wird **einmal**
/// blockweise dekodiert, jeder Block geht an beide Analysen. Der Track liegt
/// dabei nie ganz im Speicher – auch nicht bei einem zweistündigen Mix.
///
/// Beides sind eigene Umsetzungen mit Accelerate:
/// - BPM über den `OnsetTempoAnalyzer` (nach Tzanetakis & Percival 2013,
///   docs/design/BPM-spec.md; seit 2026-11-28 statt aubio),
/// - Key über den `ChromaKeyAnalyzer` (nach Sha'ath 2011,
///   docs/design/KEY-spec.md; seit 2026-11-27 statt libKeyFinder).
///
/// Gerechnet wird auf einer eigenen seriellen Queue: Das Dekodieren kann bei
/// Netz-Quellen blockieren und gehört weder auf den MainActor noch auf den
/// Cooperative Pool (CLAUDE.md). Seriell, damit eine ganze Bibliothek auf
/// einmal angestossen werden kann, ohne dass Analysen um Kerne und
/// Speicher konkurrieren. Die Queue hat keine eigene QoS: Jede Analyse läuft
/// mit der Priorität ihres Aufrufers, wie früher im Actor.
public actor AnalysisCoordinator {

    private static let log = Logger(subsystem: "ch.buehler.beat.SetCraft", category: "Analysis")
    private static let queue = DispatchQueue(label: "ch.setcraft.core.analysis")

    private let tempoAnalyzer = OnsetTempoAnalyzer()
    private let keyAnalyzer = ChromaKeyAnalyzer()

    public struct Result: Sendable {
        public let bpm: Double?
        public let key: CamelotKey?

        public init(bpm: Double? = nil, key: CamelotKey? = nil) {
            self.bpm = bpm
            self.key = key
        }
    }

    public init() {}

    /// `bpm` kommt durch `bpmRange` oktav-korrigiert und auf 0.1 BPM gerundet
    /// zurück (BPM-spec §3.6); `nil`, wenn kein Tempo erkennbar ist (Stille).
    public func analyze(
        url: URL,
        needsBPM: Bool,
        needsKey: Bool,
        bpmRange: BPMRangePreset
    ) async throws -> Result {
        guard needsBPM || needsKey else { return Result() }
        let tempo = tempoAnalyzer, key = keyAnalyzer
        return try await withCheckedThrowingContinuation { continuation in
            Self.queue.async {
                continuation.resume(with: Swift.Result {
                    try Self.analyzeSync(url: url, needsBPM: needsBPM, needsKey: needsKey,
                                         bpmRange: bpmRange, tempo: tempo, key: key)
                })
            }
        }
    }

    /// Synchroner Kern, ein Lese-Durchgang für beide Analysen. Blockiert, bis
    /// die Datei dekodiert ist – nur von einer eigenen Queue aufrufen.
    static func analyzeSync(
        url: URL,
        needsBPM: Bool,
        needsKey: Bool,
        bpmRange: BPMRangePreset,
        tempo: OnsetTempoAnalyzer,
        key: ChromaKeyAnalyzer
    ) throws -> Result {
        let name = url.lastPathComponent
        log.info("Analysing \(name, privacy: .public) (needsBPM=\(needsBPM), needsKey=\(needsKey))")

        var onsets: OnsetStrength?
        var chroma: ChromaPipeline?
        var started = false
        try PCMLoader.stream(
            url: url,
            onStart: { format in
                // Kann nach einem Decoder-Neustart erneut kommen: von vorn beginnen.
                started = true
                onsets = needsBPM ? OnsetStrength(config: tempo.config, sampleRate: format.sampleRate) : nil
                chroma = needsKey ? ChromaPipeline(config: key.config, sampleRate: format.sampleRate) : nil
            },
            onBlock: { block in
                onsets?.feed(block)
                chroma?.feed(block)
            }
        )
        guard started else { throw AnalysisError.noSamples(url) }

        var bpm: Double?
        if let onsets {
            if let estimate = tempo.estimateTempo(onsets.finish()) {
                let corrected = bpmRange.corrected(estimate.bpm)
                bpm = (corrected * 10).rounded() / 10
                log.info("Tempo for \(name, privacy: .public): raw \(estimate.bpm) (coarse \(estimate.coarseBPM), refined \(estimate.isRefined)), \(bpmRange.rawValue, privacy: .public) → \(bpm ?? 0)")
            } else {
                log.info("Tempo for \(name, privacy: .public): none (silence or no pulse)")
            }
        }

        var camelot: CamelotKey?
        if let chroma {
            camelot = key.classify(chroma.finish())
            log.info("Key result for \(name, privacy: .public): \(camelot?.description ?? "nil", privacy: .public)")
        }

        return Result(bpm: bpm, key: camelot)
    }
}
