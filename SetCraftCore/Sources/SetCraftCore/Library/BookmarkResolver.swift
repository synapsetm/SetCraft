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
        let url = try URL(resolvingBookmarkData: bookmark, options: options,
                          relativeTo: nil, bookmarkDataIsStale: &isStale)
        guard isStale else { return Resolved(url: url, refreshedBookmark: nil) }

        // Ein neues Bookmark braucht offenen Zugriff.
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        let refreshed = try? url.bookmarkData(options: creation,
                                              includingResourceValuesForKeys: nil, relativeTo: nil)
        return Resolved(url: url, refreshedBookmark: refreshed)
    }
}
