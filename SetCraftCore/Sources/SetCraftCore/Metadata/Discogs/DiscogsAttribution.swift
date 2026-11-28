import Foundation

/// Hinweise, die die Discogs-API-Bedingungen (Stand 2025-05-27, Abschnitt
/// „Discogs Intellectual Property") wörtlich vorschreiben. Beide Apps zeigen
/// sie unverändert und unübersetzt: Der Wortlaut ist Teil der Bedingung.
public enum DiscogsAttribution {

    /// Steht direkt neben jedem Wert aus der Discogs-API, verlinkt auf die
    /// Discogs-Seite mit diesen Daten (`releaseURL`).
    public static let dataNotice = "Data provided by Discogs."

    /// Gut sichtbar in der App oder in ihrer Dokumentation (About, README,
    /// App-Store-Beschreibung).
    public static let apiNotice = "This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC."

    /// Release-Seite auf discogs.com zu einer Katalog-Kennung der Form
    /// `discogs:release/<ID>#<Position>`; `nil` für alles andere.
    public static func releaseURL(forReference reference: String?) -> URL? {
        let prefix = "discogs:release/"
        guard let reference, reference.hasPrefix(prefix) else { return nil }
        let id = reference.dropFirst(prefix.count).prefix(while: \.isASCIIDigit)
        guard !id.isEmpty else { return nil }
        return URL(string: "https://www.discogs.com/release/\(id)")
    }
}

extension MetadataProposal {
    /// Discogs-Seite des verwendeten Treffers, falls einer verwendet wurde –
    /// Ziel des Hinweises `DiscogsAttribution.dataNotice`.
    public var discogsReleaseURL: URL? {
        DiscogsAttribution.releaseURL(forReference: catalogReference)
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
