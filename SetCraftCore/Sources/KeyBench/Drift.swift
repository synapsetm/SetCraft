import Foundation
import GPLBaselines
import SetCraftCore

/// Drift-Prüfung auf eigenen ganzen Tracks (BPM-spec §6.2): Tempo schätzen,
/// mit dem Preset des Ordners in die DJ-Oktave bringen, dann prüfen, ob ein
/// starres Beatgrid am Trackende noch auf den Onsets liegt. Braucht keine
/// Annotation. Ins Repo kommen nur Gesamtwerte; die Liste pro Track mit den
/// Dateinamen bleibt lokal unter TestData/.
enum DriftBench {

    struct Entry: Codable, Sendable {
        let raw: Double?
        let bpm: Double?
        let drift: Double?
        let coherence: Double?
        let spanSeconds: Double?
        let durationSeconds: Double?
        let seconds: Double
        let error: String?
    }

    static let audioExtensions: Set<String> = ["mp3", "flac", "wav", "aif", "aiff", "m4a", "ogg"]
    static let datasetFolders: Set<String> = ["giantsteps-tempo", "cache"]

    /// Preset nach Ordnername, wie ein DJ ihn für den Ordner wählen würde.
    static func preset(forFolder name: String) -> BPMRangePreset {
        let n = name.lowercased()
        if n.contains("dnb") || n.contains("drum") { return .dnb }
        if n.contains("psy") { return .psyTrance }
        if n.contains("house") { return .house }
        if n.contains("hip") { return .hipHop }
        if n.contains("disco") { return .disco }
        return .universal
    }

    static func run(_ o: Options) async throws {
        let dataRoot = o.root.appending(path: o.dataPath ?? "TestData/TempoDatasets")
        let fm = FileManager.default
        var folders = o.folders
        if folders.isEmpty {
            folders = ((try? fm.contentsOfDirectory(atPath: dataRoot.path(percentEncoded: false))) ?? [])
                .filter { name in
                    var isDir: ObjCBool = false
                    return !datasetFolders.contains(name) && !name.hasPrefix(".")
                        && fm.fileExists(atPath: dataRoot.appending(path: name).path(percentEncoded: false), isDirectory: &isDir) && isDir.boolValue
                }
                .sorted()
        }
        var files: [String] = []
        for folder in folders {
            let dir = dataRoot.appending(path: folder)
            let all = (try? fm.subpathsOfDirectory(atPath: dir.path(percentEncoded: false))) ?? []
            for rel in all where audioExtensions.contains((rel as NSString).pathExtension.lowercased()) {
                files.append("\(folder)/\(rel)")
            }
        }
        files.sort()
        guard !files.isEmpty else { throw UsageError(message: "Keine Audiodateien in \(folders.joined(separator: ", ")) unter \(dataRoot.path(percentEncoded: false))") }

        let kind = o.tempoAnalyzer
        let config = o.tempoConfig
        let id = kind.configID(config)
        // Version der Messmethode im Cache-Namen: ändert sich die Drift-Prüfung,
        // dürfen alte Werte nicht wiederverwendet werden (v3 = Profilvergleich).
        let cacheURL = dataRoot.appending(path: "cache/drift-v3-\(id).json")
        let entries = try await KeyBench.cached(files, cacheURL: cacheURL, label: "drift \(kind.rawValue) (\(id))",
                                                dataRoot: dataRoot, options: o) { url in
            let t0 = Date()
            let folder = url.deletingLastPathComponent().lastPathComponent
            do {
                let raw: Double
                switch kind {
                case .aubio: raw = try await AubioBPMAnalyzer().analyzeRawBPM(url: url)
                case .onset: raw = try await OnsetTempoAnalyzer(config: config).analyzeRawBPM(url: url)
                }
                let bpm = preset(forFolder: folder).corrected(raw)
                let drift = try await OnsetTempoAnalyzer(config: config).gridDrift(url: url, bpm: bpm)
                return Entry(raw: raw, bpm: bpm, drift: drift?.driftBeats, coherence: drift?.coherence, spanSeconds: drift?.spanSeconds,
                             durationSeconds: drift?.durationSeconds, seconds: Date().timeIntervalSince(t0), error: nil)
            } catch {
                return Entry(raw: nil, bpm: nil, drift: nil, coherence: nil, spanSeconds: nil, durationSeconds: nil,
                             seconds: Date().timeIntervalSince(t0), error: error.localizedDescription)
            }
        }

        // Auswertung je Ordner
        struct Group { var n = 0, onBeat = 0, failed = 0; var drifts: [Double] = []; var bpms: [Double] = [] }
        var groups: [String: Group] = [:]
        var csv = "file,raw,bpm,drift_beats,coherence,span_s,duration_s,seconds,error\n"
        for f in files {
            let folder = String(f.split(separator: "/").first ?? "")
            var g = groups[folder] ?? Group()
            g.n += 1
            if let e = entries[f], let d = e.drift, let c = e.coherence, let b = e.bpm {
                g.drifts.append(abs(d))
                g.bpms.append(b)
                if c >= 0.5 && abs(d) <= 0.25 { g.onBeat += 1 }
            } else {
                g.failed += 1
            }
            groups[folder] = g
            let e = entries[f]
            let fields: [String] = [f, e?.raw.map { String(format: "%.3f", $0) } ?? "", e?.bpm.map { String(format: "%.3f", $0) } ?? "",
                                    e?.drift.map { String(format: "%.3f", $0) } ?? "", e?.coherence.map { String(format: "%.3f", $0) } ?? "",
                                    e?.spanSeconds.map { String(format: "%.1f", $0) } ?? "",
                                    e?.durationSeconds.map { String(format: "%.1f", $0) } ?? "", String(format: "%.2f", e?.seconds ?? 0), e?.error ?? ""]
            csv += fields.map { $0.contains(",") || $0.contains("\"") ? "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" : $0 }
                .joined(separator: ",") + "\n"
        }
        func pct(_ a: Int, _ b: Int) -> Double { b > 0 ? Double(a) / Double(b) * 100 : 0 }
        func quantile(_ v: [Double], _ q: Double) -> Double {
            let s = v.sorted()
            return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count - 1) * q))]
        }
        var lines = ["", "Drift \(kind.rawValue) (\(id)): \(files.count) Tracks",
                     "  Ordner (Preset)                    n   auf dem Beat   Median |Drift|   P90 |Drift|   ohne Ergebnis"]
        var md = """
        # Drift-Prüfung: \(kind.rawValue), eigene Tracks

        - Datum: \(ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate]))
        - Analyzer: `\(kind.rawValue)` (Konfiguration `\(id)`)
        - Verfahren (BPM-spec §6.2): Tempo schätzen, mit dem Preset des Ordners in die DJ-Oktave bringen und ein
          starres Grid über den Track legen. Für den frühen (5–40 %) und späten Teil (60–95 %) je ein Profil bilden,
          wo innerhalb eines Beats die Onset-Energie liegt; die Verschiebung zwischen beiden ist die Drift.
          „Auf dem Beat" = Profile ähnlich (Korrelation ≥ 0.5) und höchstens ¼ Beat verschoben.
        - Nur Gesamtwerte; die Liste pro Track liegt lokal unter `TestData/TempoDatasets/`.

        | Ordner (Preset) | n | auf dem Beat | Median \\|Drift\\| | P90 \\|Drift\\| | ohne Ergebnis |
        |---|---:|---:|---:|---:|---:|

        """
        var totalN = 0, totalOn = 0
        for folder in folders {
            guard let g = groups[folder] else { continue }
            totalN += g.n
            totalOn += g.onBeat
            let label = "\(folder) (\(preset(forFolder: folder).rawValue))"
            lines.append("  " + label.padding(toLength: 32, withPad: " ", startingAt: 0)
                         + String(format: " %4d   %5.1f %%        %5.3f          %5.3f         %d",
                                  g.n, pct(g.onBeat, g.n), quantile(g.drifts, 0.5), quantile(g.drifts, 0.9), g.failed))
            md += "| \(label) | \(g.n) | \(String(format: "%.1f %%", pct(g.onBeat, g.n))) | \(String(format: "%.3f", quantile(g.drifts, 0.5))) Beats | \(String(format: "%.3f", quantile(g.drifts, 0.9))) Beats | \(g.failed) |\n"
        }
        lines.append(String(format: "  Gesamt: %.1f %% auf dem Beat (Ziel ≥ 90 %%)", pct(totalOn, totalN)))
        md += String(format: "\n**Gesamt: %.1f %% der Tracks am Ende noch auf dem Beat** (Ziel ≥ 90 %%, BPM-spec §9).\n", pct(totalOn, totalN))
        print(lines.joined(separator: "\n"))

        if o.write {
            let date = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
            var base = "\(date)-drift-\(kind.rawValue)"
            if let label = o.label { base += "-\(label)" }
            let dir = o.root.appending(path: o.outPath)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let mdURL = dir.appending(path: "\(base).md")
            try md.write(to: mdURL, atomically: true, encoding: .utf8)
            let csvURL = dataRoot.appending(path: "\(base).csv")
            try csv.write(to: csvURL, atomically: true, encoding: .utf8)
            print("→ \(mdURL.path(percentEncoded: false))\n→ \(csvURL.path(percentEncoded: false)) (lokal, nicht im Repo)")
        }
    }
}
