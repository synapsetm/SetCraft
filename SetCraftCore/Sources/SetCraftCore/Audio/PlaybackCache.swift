import CryptoKit
import Foundation
import OSLog

/// Hält eine lokale Kopie der Datei, aus der gerade gespielt wird — und der
/// acht, die als nächste dran sind. Mehr nicht: höchstens neun Dateien
/// gleichzeitig.
///
/// **Warum überhaupt kopieren.** Bis 2026-09-19 las die Engine direkt von der
/// Quell-URL. Bei einer Quelle über den FileProvider (iCloud, NAS/SMB aus der
/// Files-App) hängt damit die Wiedergabe am Provider: bricht das Netz weg,
/// stirbt die SMB-Session, das offene Handle wird ungültig, die Lese-Aufrufe
/// schlagen fehl — und `AVAudioPlayerNode` zählt seine Sample-Position trotzdem
/// weiter. Ergebnis: Stille bei laufendem Playhead, ohne jede Meldung. Mit einer
/// eigenen Kopie ist der Provider aus dem Wiedergabe-Pfad heraus.
///
/// **Was die Kopie kostet.** Beim ERSTEN Zugriff auf einen Track steckt der
/// Download in ihr drin: der Provider liefert sequenziell, und jeder Read
/// blockiert, bis die jeweilige Stelle übertragen ist (am Gerät gemessen:
/// 6–9 s für eine MP3 über Mobilfunk, siehe `SPEC.md` §5c). Genau deshalb
/// kopiert `copyInChunks` häppchenweise — daraus entsteht der Ladefortschritt,
/// den das Dateisystem nicht hergibt. Liegt die Datei bereits lokal, kostet die
/// Kopie Millisekunden.
///
/// Die frühere Lesbarkeitsprobe ist damit entfallen: wer jedes Byte kopiert hat,
/// hat die Vollständigkeit bewiesen. Sie lief einen zweiten Mal durch dieselbe
/// Datei und war der eigentliche Auslöser des Downloads.
///
/// **Abgrenzung zur Projektregel.** SetCraft kopiert die *Bibliothek* nicht in
/// die App-Sandbox, das bleibt so. Dies hier ist ein flüchtiger
/// Wiedergabe-Puffer von maximal neun Dateien in `Caches/`, vom Nutzer am
/// 2026-09-19 so entschieden, am 2026-09-20 von zwei auf vier und am
/// 2026-09-21 von vier auf neun erhöht (der gesperrte FileProvider liefert
/// nicht nach) — keine Zweitkopie der Sammlung.
public final class PlaybackCache: @unchecked Sendable {

    public static let shared = PlaybackCache()

    private static let log = Logger(subsystem: "ch.buehler.beat.SetCraft", category: "PlaybackCache")

    /// Höchstzahl gehaltener Kopien: der laufende Track und die acht
    /// vorausgeholten.
    ///
    /// Von 2 auf 4 erhöht am 2026-09-20, nach dem Auto-Fahrt-Befund: liefert
    /// der FileProvider bei gesperrtem Gerät nicht, reicht die Wiedergabe
    /// genau so weit, wie Kopien bereitliegen. Mit einer war nach einem Track
    /// Schluss.
    ///
    /// Von 4 auf 9 erhöht am 2026-09-21. Vier Kopien tragen **zwanzig
    /// Minuten** — zweimal im selben Set gemessen (16:48→17:08 und
    /// 17:13→17:35, beide Male endete es mit `playbackRate 0.0`). Ein Set in
    /// der Hosentasche dauert länger. Neun decken rund fünfundvierzig
    /// Minuten und hätten beide Abbrüche verhindert. Das ist
    /// Symptombekämpfung — die Ursache ist die tote SMB-Session, siehe
    /// `SourceKeepAlive` — aber sie wirkt unabhängig davon, ob der
    /// Wach-Lesezugriff den Server wirklich erreicht.
    ///
    /// Preis: rund 90 MB in `Caches/` statt 40. Exakt so viele wie die
    /// Vorausschau holt — Platz für einen zehnten gibt es nicht, der zuletzt
    /// gespielte Track fliegt also raus.
    /// Nicht `private`: die Tests leiten ihre Erwartungen daraus ab,
    /// statt die Zahl zu wiederholen. Als sie 4 → 9 ging, blieben zwei
    /// Tests mit hartcodierter 4 stehen und schlugen fehl, ohne dass es
    /// jemandem auffiel.
    static let capacity = 9

    private let lock = NSLock()
    /// Zuletzt benutzte Cache-Dateinamen, jüngste zuerst. Das ist die
    /// Verdrängungsordnung — bei dieser Kapazität reicht eine Liste, kein Heap.
    private var recent: [String] = []
    private var didClearStaleEntries = false
    /// Was der Bibliotheks-Scan zuletzt über eine Quelle wusste, nach
    /// Cache-Dateiname. Gegen diesen Stand wird der Stempel einer Kopie geprüft.
    private var knownStamps: [String: SourceStamp] = [:]

    /// Grösse und Änderungsdatum einer Quelle. Hängt als erweitertes Attribut
    /// an jeder Kopie: Passt der Stempel nicht mehr zu dem, was der Scan über
    /// die Quelle weiss, wurde die Datei ersetzt, und die Kopie ist veraltet.
    ///
    /// Ohne diese Prüfung spielte SetCraft nach dem Ersetzen einer Datei unter
    /// gleichem Namen weiter die alte Kopie – und rechnete aus ihr Waveform und
    /// BPM/Key, die dann unter dem neuen Änderungsdatum gespeichert wurden
    /// (gefunden 2026-11-28 bei den App-Store-Screenshots).
    public struct SourceStamp: Sendable, Equatable {
        public let size: Int64
        public let modified: Date

        public init(size: Int64, modified: Date) {
            self.size = size
            self.modified = modified
        }

        /// Änderungsdaten weichen je nach Dateisystem um Bruchteile ab (SMB
        /// rundet), deshalb mit Toleranz.
        func matches(_ other: SourceStamp) -> Bool {
            size == other.size && abs(modified.timeIntervalSince(other.modified)) < 2
        }
    }

    private static let stampAttribute = "ch.setcraft.playback.source"

    private lazy var directory: URL? = {
        guard let caches = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        ).first else { return nil }
        let dir = caches.appendingPathComponent("playback", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        } catch {
            Self.log.error("Cache-Verzeichnis nicht anlegbar: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }()

    private init() {}

    // MARK: - Entscheidung

    /// Ob diese Quelle überhaupt kopiert werden soll.
    ///
    /// Eine Datei, die schon auf lokalem Speicher liegt, zu kopieren wäre reine
    /// Verschwendung — sie kann nicht wegen eines Netzausfalls verschwinden.
    /// Die Prüfung unterscheidet sich je Plattform, weil sich der Problemfall
    /// unterschiedlich zeigt:
    ///
    /// - **iOS:** alles, was ausserhalb des App-Containers liegt, kommt über den
    ///   FileProvider — auch ein SMB-Share aus der Files-App. `volumeIsLocal`
    ///   hilft hier nicht, der Provider präsentiert seine Dateien auf der
    ///   lokalen Platte und meldet `true`.
    /// - **macOS:** die Bibliothek liegt im Home des Nutzers und ist lokal; das
    ///   Problem sind gemountete Netz-Volumes. Dort greift `volumeIsLocal`
    ///   genau richtig, und wir kopieren nicht bei jedem Track im Home.
    public func shouldCache(_ source: URL) -> Bool {
        #if os(iOS)
        let container = URL(fileURLWithPath: NSHomeDirectory()).standardizedFileURL.path
        let path = source.standardizedFileURL.path
        return !path.hasPrefix(container)
        #else
        let values = try? source.resourceValues(forKeys: [.volumeIsLocalKey])
        // Keine Auskunft → nicht kopieren. Im Zweifel das bisherige Verhalten.
        return values?.volumeIsLocal == false
        #endif
    }

    // MARK: - Lesen

    /// Die bereits vorhandene Kopie, falls es eine gibt. Kostet einen `stat`,
    /// nichts weiter — darum auch vom MainActor aus unbedenklich, was
    /// `AVAudioEnginePlayer.load` ausnutzt.
    ///
    /// Eine Datei mit null Bytes gilt als nicht vorhanden: `AVAudioFile`
    /// beantwortet die sonst mit einem nackten CoreAudio-Fehler, und der
    /// Aufrufer soll in dem Fall die Quelle nehmen statt aufzugeben.
    ///
    /// Passt die Kopie nicht mehr zu dem, was der Scan über die Quelle weiss
    /// (`noteSource`), wird sie verworfen. Auch das liest nur die Kopie, nie
    /// die Quelle.
    public func existingCopy(of source: URL) -> URL? {
        guard let target = targetURL(for: source),
              let size = try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0
        else { return nil }
        if isStale(target, copySize: Int64(size)) {
            Self.log.notice("Kopie veraltet, Quelle wurde ersetzt: \(source.lastPathComponent, privacy: .public)")
            invalidate(source)
            return nil
        }
        touch(target.lastPathComponent)
        return target
    }

    // MARK: - Stempel

    /// Meldet, was der Bibliotheks-Scan über eine Quelle weiss. Reiner
    /// Speicherzugriff, vom MainActor aus unbedenklich.
    public func noteSource(_ source: URL, size: Int64?, modified: Date?) {
        guard let size, let modified, let target = targetURL(for: source) else { return }
        let key = Self.stampKey(of: target)
        lock.withLock { knownStamps[key] = SourceStamp(size: size, modified: modified) }
    }

    /// Nach einem eigenen Tag-Write: Die Quelle hat ein neues Datum und oft eine
    /// neue Grösse, das Audio ist aber dasselbe. Ohne Nachführen hielte
    /// `existingCopy` die Kopie für veraltet, und jede Bewertung kostete beim
    /// nächsten Abspielen einen neuen Download vom NAS.
    public func restamp(_ source: URL, to stamp: SourceStamp) {
        guard let target = targetURL(for: source) else { return }
        lock.withLock { knownStamps[Self.stampKey(of: target)] = stamp }
        for copy in [target, decodedURL(for: target)]
        where FileManager.default.fileExists(atPath: copy.path) {
            Self.writeStamp(stamp, to: copy)
        }
    }

    /// Grösse und Änderungsdatum einer Datei, wie sie auch der Scan liest.
    /// Blockierendes IO – nicht auf dem MainActor aufrufen.
    static func currentStamp(of url: URL) -> SourceStamp? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              let modified = attributes[.modificationDate] as? Date
        else { return nil }
        return SourceStamp(size: size, modified: modified)
    }

    /// Veraltet, wenn der Scan für die Quelle etwas anderes kennt als den
    /// Stempel der Kopie. Kopien ohne Stempel (angelegt vor 2026-11-28)
    /// vergleichen die Grösse – eine Kopie ist byte-gleich mit ihrer Quelle.
    /// Weiss der Scan nichts über die Quelle, gilt die Kopie wie bisher.
    private func isStale(_ target: URL, copySize: Int64?) -> Bool {
        guard let known = lock.withLock({ knownStamps[Self.stampKey(of: target)] }) else { return false }
        if let stamp = Self.readStamp(of: target) {
            return !stamp.matches(known)
        }
        // Ohne Stempel und ohne Grössenbezug (dekodierte Kopie): im Zweifel neu.
        guard let copySize else { return true }
        return copySize != known.size
    }

    /// Stempel einer frischen Kopie: bevorzugt der Stand des Scans. Er beschreibt
    /// die Quelle, gegen die `existingCopy` später prüft – so entsteht keine
    /// Kopierschleife, wenn sich die Datei geändert hat, der Scan es aber noch
    /// nicht weiss. Ohne Scan-Stand liest der Stempel die Quelle selbst.
    private func stampFreshCopy(_ target: URL, source: URL) {
        let known = lock.withLock { knownStamps[Self.stampKey(of: target)] }
        if let stamp = known ?? Self.currentStamp(of: source) {
            Self.writeStamp(stamp, to: target)
        }
    }

    static func writeStamp(_ stamp: SourceStamp, to target: URL) {
        let value = "\(stamp.size) \(stamp.modified.timeIntervalSince1970)"
        _ = value.withCString { pointer in
            setxattr(target.path, stampAttribute, pointer, strlen(pointer), 0, 0)
        }
    }

    static func readStamp(of target: URL) -> SourceStamp? {
        let length = getxattr(target.path, stampAttribute, nil, 0, 0, 0)
        guard length > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard getxattr(target.path, stampAttribute, &buffer, length, 0, 0) == length else { return nil }
        // Geschrieben ohne Null-Terminator (`strlen`), gelesen genau `length`
        // Bytes — also direkt dekodieren.
        let parts = String(decoding: buffer, as: UTF8.self).split(separator: " ")
        guard parts.count == 2, let size = Int64(parts[0]), let seconds = Double(parts[1]) else { return nil }
        return SourceStamp(size: size, modified: Date(timeIntervalSince1970: seconds))
    }

    /// Wirft die Kopie weg. Für den Fall, dass sie sich nicht öffnen lässt —
    /// dann ist sie unbrauchbar, und der nächste `store` legt sie neu an,
    /// statt die kaputte über die `fileExists`-Abkürzung ewig weiterzureichen.
    public func invalidate(_ source: URL) {
        guard let target = targetURL(for: source) else { return }
        let decoded = decodedURL(for: target)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.removeItem(at: decoded)
        let names: Set = [target.lastPathComponent, decoded.lastPathComponent]
        lock.withLock { recent.removeAll { names.contains($0) } }
    }

    // MARK: - Dekodierte Kopie

    /// Die dekodierte Kopie (CAF) einer Quelle, deren Codec `AVAudioFile`
    /// nicht lesen kann (`PlaybackTranscoder`), falls es sie gibt. Gleiche
    /// Regeln wie `existingCopy`: nur ein `stat`, veraltete Kopien fliegen.
    public func existingDecodedCopy(of source: URL) -> URL? {
        guard let target = targetURL(for: source) else { return nil }
        let decoded = decodedURL(for: target)
        guard let size = try? decoded.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0
        else { return nil }
        if isStale(decoded, copySize: nil) {
            Self.log.notice("Dekodierte Kopie veraltet: \(source.lastPathComponent, privacy: .public)")
            invalidate(source)
            return nil
        }
        touch(decoded.lastPathComponent)
        return decoded
    }

    /// Dekodiert `source` in eine spielbare CAF und legt sie unter `cacheKey`
    /// ab. Eine rohe Kopie derselben Quelle wird dabei verworfen — sie wäre
    /// ohnehin nicht abspielbar. Blockierendes IO, wie `store`.
    ///
    /// Ein Fehlschlag ist hier immer `.sourceIncomplete`: ohne dekodierte
    /// Kopie gibt es keinen Weg, die Datei abzuspielen.
    @discardableResult
    public func storeDecoded(
        _ source: URL,
        cacheKey: URL? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) -> StoreResult {
        let key = cacheKey ?? source
        guard let target = targetURL(for: key) else {
            return .sourceIncomplete(reason: "No cache directory available.")
        }
        if let existing = existingDecodedCopy(of: key) {
            evictBeyondCapacity()
            onProgress?(1)
            return .cached(existing)
        }
        invalidate(key)
        clearStaleEntriesOnce()

        let fm = FileManager.default
        let decoded = decodedURL(for: target)
        // Endung .caf, damit AVAudioFile beim Schreiben das Format erkennt.
        let staging = target.deletingLastPathComponent()
            .appendingPathComponent("\(Self.stagingPrefix)\(UUID().uuidString).caf")
        do {
            try PlaybackTranscoder.decode(source, to: staging, onProgress: onProgress)
            try fm.moveItem(at: staging, to: decoded)
        } catch {
            try? fm.removeItem(at: staging)
            if fm.fileExists(atPath: decoded.path) {
                // Wettlauf mit der Vorausschau, wie in `store`.
                stampFreshCopy(decoded, source: key)
                touch(decoded.lastPathComponent)
                evictBeyondCapacity()
                return .cached(decoded)
            }
            Self.log.error("""
                Dekodieren fehlgeschlagen für \(source.lastPathComponent, privacy: .public): \
                \(error.localizedDescription, privacy: .public)
                """)
            return .sourceIncomplete(reason: error.localizedDescription)
        }
        stampFreshCopy(decoded, source: key)
        touch(decoded.lastPathComponent)
        evictBeyondCapacity()
        return .cached(decoded)
    }

    // MARK: - Schreiben

    /// Legt die Kopie an (oder bestätigt eine vorhandene) und liefert die
    /// spielbare URL. Blockierendes IO — nur von einer Hintergrund-Queue
    /// aufrufen; in SetCraft ist das die Materialisierungs-Queue in
    /// `AVAudioEnginePlayer`.
    ///
    /// Die drei Ausgänge sind bewusst getrennt, weil sie **verschiedene
    /// Konsequenzen** haben:
    ///
    /// - `.cached` — aus der Kopie spielen.
    /// - `.sourceIncomplete` — die Quelle liess sich nicht vollständig lesen.
    ///   Das ist der Fall, für den die Prüfung da ist: von einer halben Datei
    ///   zu spielen ergibt Stille bei laufendem Playhead. Der Load muss **mit
    ///   Meldung** abbrechen.
    /// - `.cacheUnavailable` — der Cache liess sich nicht beschreiben (Platte
    ///   voll, Rechte). Die Quelle ist in Ordnung, also wird von ihr gespielt.
    ///   Ein voller Cache darf die Wiedergabe nicht verhindern.
    ///
    /// Bis 2026-09-20 lieferte die Funktion nur `URL?`, und der Aufrufer machte
    /// aus jedem `nil` einen Ladefehler — damit scheiterte die Wiedergabe auch
    /// dann, wenn bloss der Cache klemmte.
    public enum StoreResult: Sendable {
        case cached(URL)
        case sourceIncomplete(reason: String)
        case cacheUnavailable(reason: String)
    }

    /// `cacheKey` ist die URL, unter der die Kopie später wiedergefunden wird —
    /// normalerweise `source` selbst. Der `NSFileCoordinator` reicht seinem
    /// Closure aber eine **koordinierte** URL, die vom Original abweichen darf;
    /// unter der abgelegt, fände `existingCopy(of: originalURL)` die Kopie nie
    /// wieder und die Wiedergabe hinge doch wieder am FileProvider.
    @discardableResult
    public func store(
        _ source: URL,
        cacheKey: URL? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) -> StoreResult {
        guard let target = targetURL(for: cacheKey ?? source) else {
            return .cacheUnavailable(reason: "No cache directory available.")
        }
        let fm = FileManager.default

        if fm.fileExists(atPath: target.path) {
            let size = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            if size > 0, !isStale(target, copySize: size) {
                touch(target.lastPathComponent)
                evictBeyondCapacity()
                onProgress?(1)
                return .cached(target)
            }
            // Leer oder veraltet: wegwerfen und neu kopieren.
            invalidate(cacheKey ?? source)
        }

        clearStaleEntriesOnce()

        // Erst in eine Nachbardatei schreiben, dann umbenennen. Ein
        // abgebrochener Kopiervorgang (App beendet, Platte voll) hinterlässt so
        // keine halbe Datei, die anschliessend als gültige Kopie durchgeht und
        // als Stille abgespielt wird.
        let staging = target.deletingLastPathComponent()
            .appendingPathComponent("\(Self.stagingPrefix)\(UUID().uuidString)")
        do {
            try copyInChunks(from: source, to: staging, onProgress: onProgress)
            try fm.moveItem(at: staging, to: target)
        } catch {
            try? fm.removeItem(at: staging)

            // Wettlauf, kein Fehler: `prefetch` und `prefetchAhead` laufen auf
            // getrennten Queues und holen beim Durchskippen oft DIESELBE Datei —
            // der angetippte Track ist meist der, den die Vorausschau schon
            // lädt. Beide sehen „Ziel existiert nicht", beide kopieren, und der
            // zweite `moveItem` scheitert am inzwischen vorhandenen Ziel. Die
            // fremde Kopie ist genauso gut wie unsere.
            if fm.fileExists(atPath: target.path) {
                stampFreshCopy(target, source: cacheKey ?? source)
                touch(target.lastPathComponent)
                evictBeyondCapacity()
                onProgress?(1)
                return .cached(target)
            }

            Self.log.error("""
                Kopie fehlgeschlagen für \(source.lastPathComponent, privacy: .public): \
                \(error.localizedDescription, privacy: .public)
                """)
            if case CopyFailure.source(let reason) = error {
                return .sourceIncomplete(reason: reason)
            }
            return .cacheUnavailable(reason: error.localizedDescription)
        }

        stampFreshCopy(target, source: cacheKey ?? source)
        touch(target.lastPathComponent)
        evictBeyondCapacity()
        return .cached(target)
    }

    /// Trennt „die Quelle gab nicht alles her" von „der Cache nahm es nicht an".
    /// Nur das Erste darf die Wiedergabe verhindern.
    private enum CopyFailure: Error {
        case source(String)
        case destination(String)
    }

    /// Kopiert häppchenweise statt mit `FileManager.copyItem` — und das ist der
    /// ganze Zweck: bei einer Quelle über den FileProvider lädt jeder Read genau
    /// so lange, bis der Download seine Stelle erreicht hat (am Gerät gemessen:
    /// ein Read in der Dateimitte wartet 6–8s, einer am Ende nochmal so lange).
    /// Kehrt ein Häppchen zurück, sind seine Bytes übertragen — damit ist der
    /// Fortschritt bekannt, den weder `copyItem` noch das Dateisystem preisgeben
    /// (`totalFileAllocatedSize` steht von Anfang an auf 100 %).
    ///
    /// Ersetzt zugleich die frühere Lesbarkeitsprobe: wer jedes Byte kopiert
    /// hat, hat die Vollständigkeit bewiesen. Vorher lief die Datei zweimal
    /// durch — einmal für die Probe, einmal für die Kopie.
    private func copyInChunks(
        from source: URL,
        to staging: URL,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws {
        // Frisch lesen: Foundation hält Ressourcenwerte pro URL-Objekt fest, und
        // die URL eines Tracks lebt lange. Nach dem Ersetzen der Datei lieferte
        // sie noch die alte Grösse, und die Gegenprobe unten meldete eine
        // unvollständige Quelle („Only 120 of 100 bytes").
        var fresh = source
        fresh.removeAllCachedResourceValues()
        let total = (try? fresh.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        // Die Kopie muss bei gesperrtem Gerät lesbar bleiben — sonst wäre sie
        // genau dann wertlos, wenn sie am meisten gebraucht wird (Track-Wechsel
        // in der Hosentasche). `completeUntilFirstUserAuthentication` ist zwar
        // ohnehin der Standard für neu angelegte Dateien, steht hier aber
        // ausdrücklich: es ist eine Zusicherung dieses Caches, kein Zufall.
        #if os(iOS)
        let attributes: [FileAttributeKey: Any] = [
            .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
        ]
        #else
        let attributes: [FileAttributeKey: Any]? = nil
        #endif
        guard FileManager.default.createFile(
            atPath: staging.path, contents: nil, attributes: attributes
        ) else {
            throw CopyFailure.destination("Could not create the cache file.")
        }
        let input: FileHandle
        let output: FileHandle
        do {
            input = try FileHandle(forReadingFrom: source)
        } catch {
            throw CopyFailure.source(error.localizedDescription)
        }
        do {
            output = try FileHandle(forWritingTo: staging)
        } catch {
            throw CopyFailure.destination(error.localizedDescription)
        }
        defer {
            try? input.close()
            try? output.close()
        }

        var copied: Int64 = 0
        while true {
            let chunk: Data
            do {
                chunk = try input.read(upToCount: Self.chunkBytes) ?? Data()
            } catch {
                throw CopyFailure.source(error.localizedDescription)
            }
            if chunk.isEmpty { break }
            do {
                try output.write(contentsOf: chunk)
            } catch {
                throw CopyFailure.destination(error.localizedDescription)
            }
            copied += Int64(chunk.count)
            if total > 0 {
                onProgress?(min(1, Double(copied) / Double(total)))
            }
        }

        // Grössen-Gegenprobe: ein stillschweigend kurzer Read würde sonst als
        // vollständige Kopie durchgehen und später als Stille abgespielt.
        if total > 0, copied != total {
            throw CopyFailure.source("Only \(copied) of \(total) bytes were readable.")
        }
        onProgress?(1)
    }

    /// Namenspräfix der halbfertigen Kopie. Eigene Konstante, weil der
    /// Aufräumer sie kennen muss — er läuft nebenläufig zu laufenden Kopien.
    private static let stagingPrefix = "staging-"

    /// 256 KB pro Häppchen. Gross genug, dass der Overhead nicht auffällt,
    /// klein genug für eine flüssige Fortschrittsanzeige — bei 10 MB sind das
    /// rund 40 Aktualisierungen.
    private static let chunkBytes = 256 * 1024

    // MARK: - Intern

    /// Deterministischer Dateiname aus dem Quellpfad. Die Endung bleibt
    /// erhalten — manche Decoder-Pfade in AVFoundation schauen darauf.
    private func targetURL(for source: URL) -> URL? {
        guard let directory else { return nil }
        let digest = SHA256.hash(data: Data(source.standardizedFileURL.path.utf8))
        let name = digest.prefix(10).map { String(format: "%02x", $0) }.joined()
        let ext = source.pathExtension
        let filename = ext.isEmpty ? name : "\(name).\(ext)"
        return directory.appendingPathComponent(filename)
    }

    /// Die dekodierte Fassung neben der rohen Kopie: gleicher Hash, eigene
    /// Endung. Teilt sich mit ihr den Stempel-Eintrag (`stampKey`).
    private func decodedURL(for target: URL) -> URL {
        let hash = Self.stampKey(of: target)
        return target.deletingLastPathComponent().appendingPathComponent("\(hash).decoded.caf")
    }

    /// Schlüssel für `knownStamps`: der Hash-Teil des Dateinamens, damit rohe
    /// und dekodierte Kopie derselben Quelle denselben Scan-Stand sehen.
    private static func stampKey(of target: URL) -> String {
        let name = target.lastPathComponent
        return name.split(separator: ".", maxSplits: 1).first.map(String.init) ?? name
    }

    private func touch(_ filename: String) {
        lock.withLock {
            recent.removeAll { $0 == filename }
            recent.insert(filename, at: 0)
        }
    }

    /// Alles ausser den jüngsten `capacity` Einträgen löschen.
    private func evictBeyondCapacity() {
        let doomed: [String] = lock.withLock {
            guard recent.count > Self.capacity else { return [] }
            let extra = Array(recent[Self.capacity...])
            recent = Array(recent[..<Self.capacity])
            return extra
        }
        guard let directory, !doomed.isEmpty else { return }
        for name in doomed {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Reste einer früheren Sitzung einmalig wegräumen. `Caches/` überlebt
    /// Neustarts, die `recent`-Liste nicht — ohne das wüchse das Verzeichnis
    /// über die Sitzungen hinweg, obwohl höchstens vier Dateien gebraucht werden.
    private func clearStaleEntriesOnce() {
        let shouldClear: Bool = lock.withLock {
            guard !didClearStaleEntries else { return false }
            didClearStaleEntries = true
            return true
        }
        guard shouldClear, let directory else { return }
        let keep = Set(lock.withLock { recent })
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )) ?? []
        for entry in entries where !keep.contains(entry.lastPathComponent) {
            // `staging-…` gehört einer Kopie, die in diesem Moment läuft: die
            // beiden Queues kopieren nebenläufig, und der Aufräumer sieht die
            // halbfertige Datei der jeweils anderen. Sie hier wegzuräumen liess
            // deren `moveItem` ins Leere laufen.
            if entry.lastPathComponent.hasPrefix(Self.stagingPrefix) { continue }
            try? FileManager.default.removeItem(at: entry)
        }
    }
}
