import XCTest

@testable import LocalTodo

/// `DayTracker` が、日付が変わったときだけ `now` を取り直すことのテスト。
/// 見出しや期限切れバッジは `now` を読んで描き直すので、ここが更新されないと前日のままになる。
final class DayTrackerTests: XCTestCase {
    private var calendar: Calendar!
    private var current: Date!

    override func setUpWithError() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        self.calendar = calendar
        current = try date(2026, 11, 26, 9, 0)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private func makeTracker() -> DayTracker {
        DayTracker(calendar: calendar, clock: { [unowned self] in current })
    }

    func testStartsAtClockTime() throws {
        XCTAssertEqual(makeTracker().now, try date(2026, 11, 26, 9, 0))
    }

    func testSameDayKeepsNowAndReturnsFalse() throws {
        let tracker = makeTracker()
        current = try date(2026, 11, 26, 23, 59)

        XCTAssertFalse(tracker.refreshIfDayChanged())
        XCTAssertEqual(tracker.now, try date(2026, 11, 26, 9, 0))
    }

    func testNextDayUpdatesNowAndReturnsTrue() throws {
        let tracker = makeTracker()
        current = try date(2026, 11, 27, 0, 0)

        XCTAssertTrue(tracker.refreshIfDayChanged())
        XCTAssertEqual(tracker.now, try date(2026, 11, 27, 0, 0))
    }

    /// スリープで何日かまたいだ復帰。
    func testSeveralDaysLaterUpdatesNow() throws {
        let tracker = makeTracker()
        current = try date(2026, 11, 30, 8, 30)

        XCTAssertTrue(tracker.refreshIfDayChanged())
        XCTAssertEqual(tracker.now, try date(2026, 11, 30, 8, 30))
    }

    /// 通知と復帰の両方が届いても、2回目は何もしない。
    func testRefreshingAgainOnTheSameNewDayReturnsFalse() throws {
        let tracker = makeTracker()
        current = try date(2026, 11, 27, 0, 0)
        tracker.refreshIfDayChanged()
        current = try date(2026, 11, 27, 6, 0)

        XCTAssertFalse(tracker.refreshIfDayChanged())
        XCTAssertEqual(tracker.now, try date(2026, 11, 27, 0, 0))
    }

    func testNextDayAfterAnUpdateUpdatesAgain() throws {
        let tracker = makeTracker()
        current = try date(2026, 11, 27, 0, 0)
        tracker.refreshIfDayChanged()
        current = try date(2026, 11, 28, 0, 0)

        XCTAssertTrue(tracker.refreshIfDayChanged())
        XCTAssertEqual(tracker.now, try date(2026, 11, 28, 0, 0))
    }
}
