import Foundation

/// Persistenter Cache für Katalog-Antworten.
///
/// Nicht Bequemlichkeit, sondern Notwendigkeit: Discogs erlaubt 25 Anfragen pro
/// Minute ohne Token und 60 mit. Ein zweiter Lauf über denselben Ordner — nach
/// einem Abbruch, einem Neustart oder weil der Nutzer nochmal hinschaut — darf
/// dieses Budget nicht erneut verbrennen.
public protocol CatalogResponseCache: Sendable {
    /// Rohe Antwort, falls vorhanden und nicht älter als `maxAge`.
    func cachedResponse(forKey key: String, maxAge: TimeInterval) async -> Data?
    func store(_ data: Data, forKey key: String) async
}

/// Wie lange Katalog-Antworten höchstens gelten und gespeichert bleiben.
///
/// Vorgabe der Discogs-API-Bedingungen (Stand 2025-05-27): Angezeigte Daten
/// dürfen höchstens sechs Stunden älter sein als auf discogs.com, gespeichert
/// werden darf nur so lange, wie es für den Dienst nötig ist. Sechs Stunden
/// decken wiederholte Läufe in derselben Arbeitssitzung ab; ältere Einträge
/// löscht `DatabaseService` beim Öffnen und bei jedem neuen Eintrag.
public enum CatalogCachePolicy {
    public static let maxAge: TimeInterval = 6 * 60 * 60
}
