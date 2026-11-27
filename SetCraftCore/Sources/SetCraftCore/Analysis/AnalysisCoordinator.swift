import Foundation
import OSLog
import SetCraftCoreObjC

/// Bündelt BPM- und Key-Analyse eines Tracks, damit die Datei nur einmal
/// dekodiert werden muss: BPM über aubio, Key über den `ChromaKeyAnalyzer`
/// (eigene Umsetzung nach Sha'ath 2011, docs/design/KEY-spec.md; seit
/// 2026-11-27 auf beiden Plattformen statt libKeyFinder). Mehrere Anfragen
/// werden vom Actor serialisiert — das hält den Spitzenspeicherverbrauch
/// konstant, auch wenn der Nutzer eine ganze Bibliothek auf einmal anstösst.
public actor AnalysisCoordinator {

    private static let log = Logger(subsystem: "ch.buehler.beat.SetCraft", category: "Analysis")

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

    public func analyze(
        url: URL,
        needsBPM: Bool,
        needsKey: Bool,
        bpmRange: BPMRangePreset
    ) async throws -> Result {
        guard needsBPM || needsKey else { return Result() }

        Self.log.info("Analysing \(url.lastPathComponent, privacy: .public) (needsBPM=\(needsBPM), needsKey=\(needsKey))")

        // Nur der Key fehlt: die Datei durch den Analyzer streamen, statt den
        // ganzen Track in den Speicher zu laden (aubio braucht ihn am Stück).
        if !needsBPM {
            let key = try keyAnalyzer.analyzeKeySync(url: url)
            Self.log.info("Key result for \(url.lastPathComponent, privacy: .public): \(key?.description ?? "nil", privacy: .public)")
            return Result(key: key)
        }

        let pcm = try PCMLoader.load(url: url)

        var bpm: Double? = nil
        let raw = SetCraftAnalyzerBridge.analyzeBPM(
            fromFloat32Samples: pcm.samples,
            sampleRate: pcm.sampleRate
        )
        Self.log.info("aubio raw BPM for \(url.lastPathComponent, privacy: .public): \(raw)")
        if raw > 0 {
            bpm = bpmRange.corrected(raw)
        }

        var key: CamelotKey? = nil
        if needsKey {
            key = keyAnalyzer.analyzeKey(pcm: pcm)
            Self.log.info("Key result for \(url.lastPathComponent, privacy: .public): \(key?.description ?? "nil", privacy: .public)")
        }

        return Result(bpm: bpm, key: key)
    }
}
