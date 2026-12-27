import Foundation

/// Eigene Queue statt Cooperative Pool: Bei einem Netz-Volume, das nicht
/// antwortet, blockiert ein Auflösen bis zum Verbindungs-Timeout des Systems
/// (gemessen 47 s und mehr). `concurrent`, damit eine tote Quelle das
/// Umschalten auf eine andere nicht aufhält.
private let bookmarkQueue = DispatchQueue(
    label: "ch.setcraft.core.bookmarks", qos: .userInitiated, attributes: .concurrent
)

/// Löst das gespeicherte Bookmark einer Quelle abseits des MainActors auf.
///
/// macOS verbindet dabei ein nicht gemountetes Netz-Volume von selbst — das
/// ist erwünscht, darf aber nie die UI anhalten.
public enum BookmarkResolver {

    public struct Resolved: Sendable {
        public let url: URL
        /// Neues Bookmark, falls das alte veraltet war — zum Speichern.
        public let refreshedBookmark: Data?
    }

    public enum Failure: Error {
        /// Das Volume ist verbunden, Ordner bzw. Datei gibt es dort nicht mehr.
        case targetGone
        /// Volume nicht verbunden — oder es lässt sich nicht sicher sagen.
        case unreachable(any Error)
    }

    /// Wirft immer `Failure`.
    ///
    /// - Parameter allowUI: `false` bittet das System, beim Verbinden keine
    ///   Dialoge zu zeigen (automatischer Aufruf beim App-Start).
    public static func resolve(_ bookmark: Data, allowUI: Bool = true) async throws -> Resolved {
        try await withCheckedThrowingContinuation { continuation in
            bookmarkQueue.async {
                continuation.resume(with: Result { try resolveBlocking(bookmark, allowUI: allowUI) })
            }
        }
    }

    private static func resolveBlocking(_ bookmark: Data, allowUI: Bool) throws -> Resolved {
        #if os(macOS)
        var options: URL.BookmarkResolutionOptions = [.withSecurityScope]
        let creation: URL.BookmarkCreationOptions = [.withSecurityScope]
        #else
        var options: URL.BookmarkResolutionOptions = []
        let creation: URL.BookmarkCreationOptions = []
        #endif
        if !allowUI { options.insert(.withoutUI) }

        var isStale = false
        let url: URL
        do {
            url = try URL(resolvingBookmarkData: bookmark, options: options,
                          relativeTo: nil, bookmarkDataIsStale: &isStale)
        } catch {
            throw isTargetGone(bookmark, error) ? Failure.targetGone : Failure.unreachable(error)
        }
        guard isStale else { return Resolved(url: url, refreshedBookmark: nil) }

        // Ein neues Bookmark braucht offenen Zugriff.
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        let refreshed = try? url.bookmarkData(options: creation,
                                              includingResourceValuesForKeys: nil, relativeTo: nil)
        return Resolved(url: url, refreshedBookmark: refreshed)
    }

    /// `true` nur bei positivem Beleg, denn der Aufrufer löscht daraufhin die
    /// Quelle. Der Fehler allein genügt nicht: macOS meldet „no such file"
    /// auch, wenn das Volume fehlt oder unter demselben Pfad ein anderes liegt
    /// (zwei NAS mit einer Freigabe `share`; gemessen 2026-12-27).
    private static func isTargetGone(_ bookmark: Data, _ error: any Error) -> Bool {
        guard (error as? CocoaError)?.code == .fileNoSuchFile,
              let stored = URL.resourceValues(
                forKeys: [.pathKey, .volumeURLKey, .volumeUUIDStringKey, .volumeCreationDateKey],
                fromBookmarkData: bookmark),
              let path = stored.path, let volume = stored.volume,
              let live = try? URL(fileURLWithPath: volume.path, isDirectory: true)
                .resourceValues(forKeys: [.volumeUUIDStringKey, .volumeCreationDateKey]),
              isSameVolume(stored, live), !isCloudPath(path) else { return false }

        // Ein NAS kann weg und trotzdem noch gemountet sein. Dann kommt hier
        // ein Verbindungsfehler statt ENOENT.
        var info = stat()
        return lstat(path, &info) != 0 && errno == ENOENT
    }

    /// Ordner von Cloud-Anbietern liegen auf dem lokalen Volume. Ist das Konto
    /// abgemeldet, fehlen sie dort genauso wie nach dem Löschen — also nie
    /// als weg werten. Auf iOS trifft das auch «Auf meinem iPhone», das sich
    /// am Pfad nicht von einem Anbieter unterscheiden lässt.
    static func isCloudPath(_ path: String) -> Bool {
        ["/Library/CloudStorage/", "/Mobile Documents/", "/File Provider Storage/"]
            .contains { (path + "/").contains($0) }
    }

    /// SMB-Freigaben haben oft keine UUID; dann entscheidet das
    /// Erstellungsdatum. Fehlt beides, gilt das Volume als unbekannt.
    private static func isSameVolume(_ stored: URLResourceValues, _ live: URLResourceValues) -> Bool {
        if stored.volumeUUIDString != nil || live.volumeUUIDString != nil {
            return stored.volumeUUIDString == live.volumeUUIDString
        }
        guard let a = stored.volumeCreationDate, let b = live.volumeCreationDate,
              a.timeIntervalSince1970 > 0 else { return false }
        return abs(a.timeIntervalSince(b)) < 1
    }
}
