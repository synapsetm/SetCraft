import XCTest
import GRDB
@testable import SetCraftCore

/// Migrationen gegen eine Datenbank auf älterem Stand. Ein Fehler hier bräche
/// den App-Start: `DatabaseService.init` wirft, und die App endet in
/// `fatalError`.
final class DatabaseMigrationTests: XCTestCase {

    /// v8 markiert nur Zeilen ohne Rating als veraltet, damit ihre Tags neu
    /// gelesen werden (POPM & Co. als Rating-Quelle). Bewertete Zeilen und
    /// die Wiedergabezähler bleiben unberührt.
    func test_v8_marksOnlyUnratedTracksStale() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("setcraft-migration-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: url) }

        let queue = try DatabaseQueue(path: url.path)
        try DatabaseService.migrator.migrate(queue, upTo: "v7_playlist_links")
        try queue.write { db in
            let insert = "INSERT INTO tracks (url, rating, modified_at, play_count) VALUES (?, ?, ?, ?)"
            try db.execute(sql: insert, arguments: ["/music/unrated.mp3", 0, 1_000.0, 5])
            try db.execute(sql: insert, arguments: ["/music/rated.mp3", 4, 1_000.0, 2])
        }

        try DatabaseService.migrator.migrate(queue)

        try queue.read { db in
            let unrated = try XCTUnwrap(Row.fetchOne(
                db, sql: "SELECT modified_at, play_count FROM tracks WHERE url = ?",
                arguments: ["/music/unrated.mp3"]))
            XCTAssertEqual(unrated["modified_at"] as Double, 0, "ohne Rating: neu lesen")
            XCTAssertEqual(unrated["play_count"] as Int, 5, "Plays bleiben")

            let rated = try XCTUnwrap(Row.fetchOne(
                db, sql: "SELECT modified_at, play_count FROM tracks WHERE url = ?",
                arguments: ["/music/rated.mp3"]))
            XCTAssertEqual(rated["modified_at"] as Double, 1_000, "mit Rating: Cache gilt weiter")
            XCTAssertEqual(rated["play_count"] as Int, 2)
        }

        // Und die App öffnet die so migrierte Datenbank.
        XCTAssertNoThrow(try DatabaseService(databaseURL: url))
    }
}
