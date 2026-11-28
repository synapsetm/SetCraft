import Foundation
import GPLBaselinesBridge
import SetCraftCore

/// Key-Erkennung über libKeyFinder, Ergebnis in Camelot. Nur noch
/// Vergleichswert im Mess-Harness `KeyBench`; die Apps nutzen seit
/// 2026-11-27 den `ChromaKeyAnalyzer` und linken libKeyFinder nicht mehr
/// (GPL, README → Licenses).
public actor KeyFinderAnalyzer: KeyAnalyzer {

    public init() {}

    public func analyzeKey(url: URL) async throws -> CamelotKey? {
        let pcm = try PCMLoader.load(url: url)
        let camelot = SetCraftAnalyzerBridge.analyzeKey(
            fromFloat32Samples: pcm.samples,
            sampleRate: pcm.sampleRate
        )
        guard let camelot else { return nil }
        guard let key = CamelotKey(camelot) else {
            throw AnalysisError.analysisFailed(url, reason: "Unbekannte Camelot-Notation: \(camelot)")
        }
        return key
    }
}
