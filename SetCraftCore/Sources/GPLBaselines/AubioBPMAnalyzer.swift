import Foundation
import GPLBaselinesBridge
import SetCraftCore

/// BPM-Analyse über aubio (Beat-Tracking), mit der Oktav-Korrektur des
/// `BPMRangePreset`. Nur noch Vergleichswert im Mess-Harness `KeyBench`;
/// die Apps nutzen seit 2026-11-28 den `OnsetTempoAnalyzer` und linken
/// aubio nicht mehr (GPL, README → Licenses).
public actor AubioBPMAnalyzer: BPMAnalyzer {

    public init() {}

    public func analyzeBPM(url: URL, expectedRange: BPMRangePreset) async throws -> Double {
        expectedRange.corrected(try analyzeRawBPM(url: url))
    }

    /// aubios Schätzung ohne Oktav-Korrektur – für den Mess-Harness, der die
    /// Korrektur selbst und in mehreren Varianten anwendet (BPM-spec §7).
    public func analyzeRawBPM(url: URL) throws -> Double {
        let pcm = try PCMLoader.load(url: url)
        let raw = SetCraftAnalyzerBridge.analyzeBPM(
            fromFloat32Samples: pcm.samples,
            sampleRate: pcm.sampleRate
        )
        guard raw > 0 else {
            throw AnalysisError.analysisFailed(url, reason: "aubio lieferte keine BPM")
        }
        return raw
    }
}
