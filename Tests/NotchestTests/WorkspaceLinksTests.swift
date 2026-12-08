import Foundation
import XCTest
@testable import Notchest

final class WorkspaceLinksTests: XCTestCase {
    @MainActor
    func testBookmarksPersistEditsAndRejectDuplicateURLs() throws {
        let suite = "Notchest.BookmarksTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let bookmarks = ProjectBookmarks(defaults: defaults)

        try bookmarks.save(title: " ", address: "EXAMPLE.COM")
        XCTAssertThrowsError(try bookmarks.save(title: "Duplicate", address: "https://example.com/")) { error in
            XCTAssertEqual(error as? ProjectBookmarks.ValidationError, .duplicateURL)
        }
        let first = try XCTUnwrap(bookmarks.items.first)
        XCTAssertEqual(first.title, "example.com")

        try bookmarks.save(title: "Project board", address: "example.com/board", editing: first.id)
        let reloaded = ProjectBookmarks(defaults: defaults)
        XCTAssertEqual(reloaded.items.map(\.id), [first.id])
        XCTAssertEqual(reloaded.items.map(\.title), ["Project board"])
        XCTAssertEqual(reloaded.items.map(\.url.absoluteString), ["https://example.com/board"])

        reloaded.remove(try XCTUnwrap(reloaded.items.first))
        XCTAssertTrue(ProjectBookmarks(defaults: defaults).items.isEmpty)
    }

    @MainActor
    func testBookmarksRejectNonWebURLsAndEmbeddedCredentials() {
        let addresses = ["", "javascript:alert(1)", "file:///tmp/report.txt", "https://user:password@example.com", "https://invalid host", "https://%20"]
        for address in addresses {
            XCTAssertNil(ProjectBookmarks.webURL(address), address)
        }
        XCTAssertEqual(ProjectBookmarks.webURL("  HTTP://example.com:8080/path  ")?.absoluteString, "http://example.com:8080/path")
    }

    func testCalendarChoosesRecognizedMeetingURLWithoutAcceptingLookalikes() throws {
        let detector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let meeting = try XCTUnwrap(URL(string: "https://meet.google.com/abc-defg-hij"))
        let unrelated = URL(string: "https://example.com/agenda")
        let location = "Meet at https://meet.google.com/abc-defg-hij."

        XCTAssertEqual(CalendarItem.meetingLink(unrelated, text: [location], detector: detector), meeting)
        XCTAssertEqual(CalendarItem.meetingLink(meeting, text: [], detector: nil), meeting)

        let lookalikes = [
            "https://meet.google.com.evil.example/abc-defg-hij",
            "https://evilzoom.us/j/123",
            "https://us02web.zoom.us@evil.example/j/123",
            "http://zoom.us/j/123",
            "https://zoom.us:8080/j/123",
            "https://zoom.us/privacy"
        ]
        XCTAssertNil(CalendarItem.meetingLink(nil, text: lookalikes, detector: detector))
    }
}
