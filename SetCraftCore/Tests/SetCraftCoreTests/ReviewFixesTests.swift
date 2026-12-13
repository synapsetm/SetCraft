import XCTest
@testable import SetCraftCore

/// Play-Count-Reset per Ordnerpräfix und die Klassifizierung der Kopierfehler
/// vor dem In-place-Fallback beim Tag-Schreiben.
final class ReviewFixesTests: XCTestCase {

    func test_resetPlayCounts_treatsUnderscoreLiterally() async throws {
        let dbURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("setcraft-reset-\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: dbURL) }
        let db = try DatabaseService(databaseURL: dbURL)

        let inside = URL(fileURLWithPath: "/music/Music_2000/a.mp3")
        let nested = URL(fileURLWithPath: "/music/Music_2000/sub/b.mp3")
        let neighbour = URL(fileURLWithPath: "/music/MusicX2000/c.mp3")
        for url in [inside, nested, neighbour] {
            try await db.saveTrack(Track(url: url), modifiedAt: Date())
            try await db.incrementPlayCount(url: url)
        }

        try await db.resetPlayCounts(inFolder: URL(fileURLWithPath: "/music/Music_2000"))

        let insideCount = try await db.loadTrack(url: inside)?.play_count
        let nestedCount = try await db.loadTrack(url: nested)?.play_count
        let neighbourCount = try await db.loadTrack(url: neighbour)?.play_count
        XCTAssertEqual(insideCount, 0)
        XCTAssertEqual(nestedCount, 0, "Unterordner gehören dazu")
        XCTAssertEqual(neighbourCount, 1, "`_` ist kein Platzhalter")
    }

    func test_permissionDenied_onlyForAccessErrors() {
        typealias E = TagLibTrackStore.StoreError
        func cocoa(wrapping errno: Int32) -> NSError {
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError, userInfo: [
                NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            ])
        }
        XCTAssertTrue(E.isPermissionDenied(cocoa(wrapping: EACCES)))
        XCTAssertTrue(E.isPermissionDenied(cocoa(wrapping: EPERM)))
        XCTAssertTrue(E.isPermissionDenied(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)))

        XCTAssertFalse(E.isPermissionDenied(cocoa(wrapping: ENOSPC)), "volle Platte: kein In-place")
        XCTAssertFalse(E.isPermissionDenied(cocoa(wrapping: ETIMEDOUT)))
        XCTAssertFalse(E.isPermissionDenied(cocoa(wrapping: EAUTH)))
        XCTAssertFalse(E.isPermissionDenied(
            NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)))
    }
}
