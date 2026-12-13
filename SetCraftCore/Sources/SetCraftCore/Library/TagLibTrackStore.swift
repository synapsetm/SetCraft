import Foundation
import OSLog
import SetCraftCoreObjC

/// `TrackStore`-Implementierung über die TagLib-Bridge. Schreibt Tag-
/// Änderungen atomar (Kopie nach Temp → TagLib → atomic replace) und
/// serialisiert alle Schreibzugriffe (durch den Actor selbst).
public actor TagLibTrackStore: TrackStore {

    public enum StoreError: LocalizedError {
        case fileInUse
        case deviceLocked
        case bridgeFailed(URL, underlying: Error?)
        case fileSystem(URL, stage: String, underlying: Error)

        /// Kein Fehlschlag, sondern ein „später": der Aufrufer soll den Save
        /// parken statt ihn dem Nutzer als Problem zu melden.
        public var isDeferrable: Bool {
            switch self {
            case .fileInUse, .deviceLocked: return true
            case .bridgeFailed, .fileSystem: return false
            }
        }

        public var errorDescription: String? {
            switch self {
            case .fileInUse:
                return "File is currently active in the player — write skipped."
            case .deviceLocked:
                return "Device is locked — write deferred until it is unlocked."
            case .bridgeFailed(let url, let underlying):
                return "TagLib could not write \(url.lastPathComponent): \(underlying?.localizedDescription ?? "unknown")"
            case .fileSystem(let url, let stage, let underlying):
                return "Filesystem error for \(url.lastPathComponent) at \(stage): \(Self.diagnostic(underlying))"
            }
        }

        /// Dieselbe Aufschlüsselung für Log-Zeilen. `localizedDescription`
        /// allein liefert bei Datei-Fehlern die Cocoa-Floskel „The file …
        /// couldn't be opened." — ohne Domain, Code und den entscheidenden
        /// Errno. Genau daran scheiterte die Diagnose der SMB-Write-Fehler
        /// vom 2026-09-21: drei Fehlschläge im Gerätelog, aus denen sich
        /// nicht ablesen liess, ob der Server ablehnt (EACCES), die Sandbox
        /// (EPERM) oder die Datei gar nicht erst da war (ENOENT).
        static func diagnostic(_ error: Error) -> String {
            let ns = error as NSError
            let errno = posixErrno(in: ns)
            let errnoSuffix = errno.map { " errno=\($0) (\(String(cString: strerror(Int32($0)))))" } ?? ""
            return "\(ns.localizedDescription) [\(ns.domain) #\(ns.code)\(errnoSuffix)]"
        }

        /// Sucht im NSError und seinen `NSUnderlyingError`-Ketten nach einem
        /// `NSPOSIXErrorDomain`-Code. Foundation verpackt SMB-/Sandbox-
        /// Fehler oft so, dass der eigentliche POSIX-Errno nur im
        /// Underlying steckt — der ist aber für die Diagnose entscheidend
        /// (EACCES = Server lehnt ab, EPERM = Sandbox, ENOTSUP = xattr).
        /// Rechtefehler: der Server oder die Sandbox lässt das Anlegen einer
        /// neuen Datei nicht zu (`veto files`, Share-User ohne Create-Recht).
        /// Nur in diesem Fall ist der nicht-atomare In-place-Write vertretbar.
        static func isPermissionDenied(_ error: Error) -> Bool {
            let ns = error as NSError
            if let errno = posixErrno(in: ns) {
                return errno == Int(EACCES) || errno == Int(EPERM)
            }
            return ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteNoPermissionError
        }

        private static func posixErrno(in error: NSError) -> Int? {
            if error.domain == NSPOSIXErrorDomain { return error.code }
            if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
                return posixErrno(in: underlying)
            }
            return nil
        }
    }

    private static let log = Logger(subsystem: "ch.setcraft.core", category: "TagWrite")

    private var activeURL: URL?

    public init() {}

    public func setActiveTrack(_ url: URL?) {
        activeURL = url
    }

    public func save(_ track: Track) async throws {
        try await save(track, force: false)
    }

    /// Schreibt Tags. Wenn `force == true`, wird der Active-Track-Guard
    /// übersprungen — gedacht für explizite User-Edits aus dem Player
    /// (TagEditSheet, Rating-Tap), die sonst hängen blieben, weil der
    /// gerade abgespielte Track aktiv ist. `replaceItemAt` ist unter
    /// Unix-Semantik sicher: AVAudioFile hält das alte inode via fd
    /// weiterhin offen, der Pfad zeigt nach dem atomaren Swap aufs neue.
    public func save(_ track: Track, force: Bool) async throws {
        if !force, let active = activeURL, active == track.url {
            throw StoreError.fileInUse
        }

        let original = track.url

        // Bei gesperrtem Gerät kommt `smbclientd` nicht an die Zugangsdaten
        // des Shares (`errSecInteractionNotAllowed`) — jeder Zugriff endet
        // mit EAUTH. Ohne diesen Riegel lief der Write in den Fallback:
        // `copyItem` scheitert mit errno 80, und der Store versucht als
        // letzte Eskalation einen **nicht-atomaren** In-place-Write auf die
        // Originaldatei, der dann seinerseits scheitert. Genau die Kette
        // steht dreimal im Gerätelog vom 2026-09-21. Eine Datei auf einer
        // Netz-Quelle nicht-atomar anzufassen, während die Verbindung
        // nachweislich kaputt ist, ist der schlechteste Moment dafür.
        //
        // `shouldCache` beantwortet hier dieselbe Frage wie im
        // `PlaybackCache`: liegt die Datei hinter einem FileProvider bzw.
        // auf einem Netz-Volume? Nur dann hängt der Write an einer Session,
        // die das Sperren nicht überlebt.
        if !ProtectedDataMonitor.shared.isAvailable,
           PlaybackCache.shared.shouldCache(original) {
            throw StoreError.deviceLocked
        }
        let fm = FileManager.default

        let comment = RatingPrefix.format(track.rating, rest: track.comment)
        let bpmString = track.bpm.map(Self.formatBPM) ?? ""
        let keyString = track.key?.description ?? ""
        // Rating zusätzlich im Feld des Formats (POPM bzw. RATING/FMPS_RATING),
        // nicht nur im Kommentar — siehe `RatingTags`.
        let ratingFields = RatingFields(track.rating)

        // Sibling-Temp im selben Ordner wie das Original. Bewusst KEIN
        // `.itemReplacementDirectory` mehr: dessen `(A Document Being Saved …)`-
        // Unterordner liegt auf SMB-Mounts zwar physisch am richtigen Ort,
        // wird aber von der Sandbox-Extension der gewählten Quelle in manchen
        // Konstellationen nicht abgedeckt — Schreibversuche schlagen dann mit
        // EPERM/ENOTSUP fehl. Ein Dot-File neben dem Original bleibt
        // garantiert innerhalb des Security-Scope.
        let parent = original.deletingLastPathComponent()
        let tempFile = parent.appendingPathComponent(
            ".setcraft-\(UUID().uuidString)-\(original.lastPathComponent)"
        )
        defer { try? fm.removeItem(at: tempFile) }

        do {
            try fm.copyItem(at: original, to: tempFile)
        } catch {
            // Sibling-Temp lässt sich auf manchen SMB-Shares nicht anlegen —
            // typischerweise weil der Server Dot-Files unter `veto files`
            // sperrt oder der Share-User nur Schreibrechte auf existierende
            // Dateien hat, nicht aufs Anlegen neuer. Da wir die Original-
            // datei nachweislich lesen können (sonst hätten wir keinen
            // Track), versuchen wir als letzte Eskalation einen direkten
            // TagLib-Write auf dem Original. Nicht-atomar, aber pragmatisch.
            //
            // **Nur bei Rechtefehlern.** Jeder andere Kopierfehler — volle
            // Platte (ENOSPC), abgerissene Netzverbindung, Timeout — ist genau
            // der Zustand, in dem ein In-place-Write die Datei abschneiden
            // kann. Dann lieber den Write scheitern lassen; das Original
            // bleibt unangetastet.
            guard StoreError.isPermissionDenied(error) else {
                Self.log.error("copyItem failed for \(original.path, privacy: .public): \(StoreError.diagnostic(error), privacy: .public) — no in-place fallback for this error")
                throw StoreError.fileSystem(original, stage: "copy to temp", underlying: error)
            }
            Self.log.warning("copyItem failed for \(original.path, privacy: .public): \(StoreError.diagnostic(error), privacy: .public) — falling back to in-place write")
            try Self.writeInPlace(
                original: original,
                title: track.title,
                artist: track.artist,
                album: track.album,
                genre: track.genre,
                comment: comment,
                bpm: bpmString,
                initialKey: keyString,
                label: track.label,
                rating: ratingFields,
                copyError: error
            )
            Self.restampPlaybackCopy(original)
            return
        }

        do {
            try SetCraftTagBridge.writeTags(
                atPath: tempFile.path,
                title: track.title,
                artist: track.artist,
                album: track.album,
                genre: track.genre,
                comment: comment,
                bpm: bpmString,
                initialKey: keyString,
                label: track.label,
                popm: ratingFields.popm,
                ratingText: ratingFields.ratingText,
                fmpsRatingText: ratingFields.fmpsText
            )
        } catch {
            throw StoreError.bridgeFailed(original, underlying: error)
        }

        try Self.atomicReplace(original: original, with: tempFile, fm: fm)
        Self.restampPlaybackCopy(original)
    }

    /// Nach dem eigenen Write den Stempel der Wiedergabe-Kopie nachführen: Nur
    /// die Tags haben sich geändert, das Audio nicht. Sonst hielte der Cache die
    /// Kopie für veraltet, und jede Bewertung kostete beim nächsten Abspielen
    /// einen neuen Download.
    private static func restampPlaybackCopy(_ url: URL) {
        if let stamp = PlaybackCache.currentStamp(of: url) {
            PlaybackCache.shared.restamp(url, to: stamp)
        }
    }

    /// Letzter Ausweg: schreibt direkt auf die Originaldatei, ohne Sibling-
    /// Temp und ohne Rename. Wird **nur** aufgerufen, wenn der Sibling-Temp-
    /// Pfad scheitert — typischerweise auf SMB-Shares, die Dot-Files oder
    /// das Anlegen neuer Dateien per ACL blockieren. TagLib öffnet das
    /// Original mit `O_RDWR` und arbeitet in-place; das überlebt die meisten
    /// SMB-Konstellationen, ist aber nicht atomar. Wenn auch das scheitert,
    /// surfacen wir den ursprünglichen Copy-Fehler — der ist diagnostisch
    /// wertvoller als ein generischer TagLib-Error.
    private static func writeInPlace(
        original: URL,
        title: String,
        artist: String,
        album: String,
        genre: String,
        comment: String,
        bpm: String,
        initialKey: String,
        label: String,
        rating: RatingFields,
        copyError: Error
    ) throws {
        do {
            try SetCraftTagBridge.writeTags(
                atPath: original.path,
                title: title,
                artist: artist,
                album: album,
                genre: genre,
                comment: comment,
                bpm: bpm,
                initialKey: initialKey,
                label: label,
                popm: rating.popm,
                ratingText: rating.ratingText,
                fmpsRatingText: rating.fmpsText
            )
            log.notice("In-place write succeeded for \(original.path, privacy: .public)")
        } catch let bridgeError {
            log.error("In-place write failed for \(original.path, privacy: .public): \(StoreError.diagnostic(bridgeError), privacy: .public) — vorangegangener copyItem: \(StoreError.diagnostic(copyError), privacy: .public)")
            // Lieber den copy-Fehler zeigen (513/EACCES erklärt die
            // Ursache); der bridge-Fehler wäre nur "TagLib could not open".
            throw StoreError.fileSystem(original, stage: "copyItem", underlying: copyError)
        }
    }

    /// Ersetzt `original` durch `tempFile`. Versucht zuerst den atomaren
    /// `replaceItemAt`-Pfad (APFS, lokale Volumes) und fällt bei Fehlern auf
    /// einen Rename-Über-Backup-Pfad zurück, der auf SMB-Mounts zuverlässig
    /// funktioniert. `replaceItemAt` schlägt auf SMB regelmässig fehl, weil
    /// es interne `setattrlist`-/xattr-Operationen macht, die der SMB-Server
    /// mit ENOTSUP quittiert.
    private static func atomicReplace(
        original: URL,
        with tempFile: URL,
        fm: FileManager
    ) throws {
        do {
            _ = try fm.replaceItemAt(original, withItemAt: tempFile)
            return
        } catch {
            // Fallback: rename(original → backup) + rename(temp → original) +
            // remove(backup). Nicht atomar, aber überlebt jeden Zwischenschritt
            // ohne Datenverlust:
            //   - backup bleibt liegen, falls move scheitert
            //   - falls remove(backup) scheitert, ist die Datei trotzdem korrekt
            let backup = original.appendingPathExtension("setcraft-bak-\(UUID().uuidString)")
            do {
                try fm.moveItem(at: original, to: backup)
            } catch let moveError {
                throw StoreError.fileSystem(original, stage: "replaceItemAt+backup", underlying: moveError)
            }
            do {
                try fm.moveItem(at: tempFile, to: original)
            } catch let renameError {
                // Original aus Backup wiederherstellen, sonst verliert der
                // Nutzer die Datei.
                try? fm.moveItem(at: backup, to: original)
                throw StoreError.fileSystem(original, stage: "replaceItemAt+rename", underlying: renameError)
            }
            try? fm.removeItem(at: backup)
        }
    }

    private static func formatBPM(_ bpm: Double) -> String {
        bpm.rounded() == bpm ? String(Int(bpm)) : String(format: "%.1f", bpm)
    }
}

/// Die Rating-Werte für die Felder neben dem Kommentar-Präfix, einmal pro
/// Write berechnet und an beide Schreibwege der Brücke gereicht.
struct RatingFields {
    let popm: Int
    let ratingText: String
    let fmpsText: String

    init(_ rating: Rating) {
        popm = RatingTags.popm(for: rating)
        ratingText = RatingTags.ratingText(for: rating)
        fmpsText = RatingTags.fmpsText(for: rating)
    }
}
