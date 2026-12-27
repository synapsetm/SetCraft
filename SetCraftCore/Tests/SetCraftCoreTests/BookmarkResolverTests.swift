import XCTest
@testable import SetCraftCore

final class BookmarkResolverTests: XCTestCase {

    func test_resolvesExistingFolder() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookmarkResolverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let bookmark = try folder.bookmarkData(options: .withSecurityScope)
        let resolved = try await BookmarkResolver.resolve(bookmark, allowUI: false)
        XCTAssertEqual(resolved.url.resolvingSymlinksInPath().path, folder.resolvingSymlinksInPath().path)
    }

    func test_deletedFolderOnMountedVolume_isGone() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("BookmarkResolverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bookmark = try folder.bookmarkData(options: .withSecurityScope)
        try FileManager.default.removeItem(at: folder)

        do {
            _ = try await BookmarkResolver.resolve(bookmark, allowUI: false)
            XCTFail("Gelöschter Ordner muss werfen")
        } catch BookmarkResolver.Failure.targetGone {
        } catch { XCTFail("targetGone erwartet, nicht \(error)") }
    }

    func test_cloudFolders_areNeverTreatedAsGone() {
        XCTAssertTrue(BookmarkResolver.isCloudPath("/Users/x/Library/CloudStorage/Dropbox/Musik"))
        XCTAssertTrue(BookmarkResolver.isCloudPath("/Users/x/Library/Mobile Documents/com~apple~CloudDocs/Musik"))
        XCTAssertTrue(BookmarkResolver.isCloudPath("/private/var/mobile/Containers/Shared/AppGroup/A/File Provider Storage"))
        XCTAssertFalse(BookmarkResolver.isCloudPath("/Volumes/share/Musik"))
    }

    /// Ohne Beleg nie „weg" — sonst würde die Quelle gelöscht.
    func test_unreadableBookmark_isOnlyUnreachable() async {
        do {
            _ = try await BookmarkResolver.resolve(Data([1, 2, 3]))
            XCTFail("Unlesbares Bookmark muss werfen")
        } catch BookmarkResolver.Failure.unreachable {
        } catch { XCTFail("unreachable erwartet, nicht \(error)") }
    }
}
