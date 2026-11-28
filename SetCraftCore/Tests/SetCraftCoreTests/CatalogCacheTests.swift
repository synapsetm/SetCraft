import XCTest
@testable import SetCraftCore

/// Discogs-API-Bedingungen: Katalogdaten höchstens sechs Stunden zeigen und
/// nicht länger speichern als nötig (`CatalogCachePolicy`).
final class CatalogCacheTests: XCTestCase {

    private var directory: URL!
    private var databaseURL: URL { directory.appending(path: "library.sqlite") }
    /// Grosszügig, damit die Tests prüfen, ob eine Zeile noch existiert –
    /// nicht, ob sie beim Lesen als abgelaufen gilt.
    private let anyAge: TimeInterval = 365 * 24 * 60 * 60

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appending(path: "catalog-cache-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func test_policy_isSixHours_andDiscogsDefaultFollowsIt() {
        XCTAssertEqual(CatalogCachePolicy.maxAge, 6 * 60 * 60)
        XCTAssertEqual(DiscogsConfiguration(userAgent: "SetCraftTests/1").cacheMaxAge, CatalogCachePolicy.maxAge)
    }

    func test_expiredResponses_areDeletedWhenTheDatabaseOpens() async throws {
        do {
            let database = try DatabaseService(databaseURL: databaseURL)
            // Frische zuerst: Jedes Speichern löscht vorher Abgelaufenes.
            try await database.saveCatalogResponse(Data("fresh".utf8), key: "fresh", cachedAt: hoursAgo(1))
            try await database.saveCatalogResponse(Data("old".utf8), key: "old", cachedAt: hoursAgo(7))
            let stillThere = try await database.loadCatalogResponse(key: "old", maxAge: anyAge)
            XCTAssertNotNil(stillThere)
        }
        let reopened = try DatabaseService(databaseURL: databaseURL)
        let old = try await reopened.loadCatalogResponse(key: "old", maxAge: anyAge)
        let fresh = try await reopened.loadCatalogResponse(key: "fresh", maxAge: anyAge)
        XCTAssertNil(old)
        XCTAssertEqual(fresh, Data("fresh".utf8))
    }

    func test_expiredResponses_areDeletedWhenANewOneIsStored() async throws {
        let database = try DatabaseService(databaseURL: databaseURL)
        try await database.saveCatalogResponse(Data("old".utf8), key: "old", cachedAt: hoursAgo(7))
        try await database.saveCatalogResponse(Data("new".utf8), key: "new")
        let old = try await database.loadCatalogResponse(key: "old", maxAge: anyAge)
        let new = try await database.loadCatalogResponse(key: "new", maxAge: anyAge)
        XCTAssertNil(old)
        XCTAssertEqual(new, Data("new".utf8))
    }

    func test_readingHonoursMaxAge() async throws {
        let database = try DatabaseService(databaseURL: databaseURL)
        try await database.saveCatalogResponse(Data("x".utf8), key: "k", cachedAt: hoursAgo(2))
        let withinLimit = try await database.loadCatalogResponse(key: "k", maxAge: CatalogCachePolicy.maxAge)
        let tooOld = try await database.loadCatalogResponse(key: "k", maxAge: 60 * 60)
        XCTAssertNotNil(withinLimit)
        XCTAssertNil(tooOld)
    }

    private func hoursAgo(_ hours: Double) -> Date {
        Date().addingTimeInterval(-hours * 60 * 60)
    }
}

/// Pflicht-Hinweise der Discogs-API-Bedingungen.
final class DiscogsAttributionTests: XCTestCase {

    func test_releaseURL_comesFromTheCatalogReference() {
        XCTAssertEqual(DiscogsAttribution.releaseURL(forReference: "discogs:release/42#A1"),
                       URL(string: "https://www.discogs.com/release/42"))
        XCTAssertEqual(DiscogsAttribution.releaseURL(forReference: "discogs:release/1234567"),
                       URL(string: "https://www.discogs.com/release/1234567"))
    }

    func test_releaseURL_isNilWithoutAReleaseID() {
        XCTAssertNil(DiscogsAttribution.releaseURL(forReference: nil))
        XCTAssertNil(DiscogsAttribution.releaseURL(forReference: ""))
        XCTAssertNil(DiscogsAttribution.releaseURL(forReference: "discogs:release/#A1"))
        XCTAssertNil(DiscogsAttribution.releaseURL(forReference: "discogs:master/42"))
        XCTAssertNil(DiscogsAttribution.releaseURL(forReference: "musicbrainz:release/42"))
    }

    func test_notices_keepTheRequiredWording() {
        XCTAssertEqual(DiscogsAttribution.dataNotice, "Data provided by Discogs.")
        XCTAssertEqual(DiscogsAttribution.apiNotice,
                       "This application uses Discogs’ API but is not affiliated with, sponsored or endorsed by Discogs. ‘Discogs’ is a trademark of Zink Media, LLC.")
    }
}
