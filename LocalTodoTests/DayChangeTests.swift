import XCTest

@testable import LocalTodo

/// 日付が変わったかの判定のテスト。判定は渡されたカレンダー（タイムゾーン）の日で行う。
final class DayChangeTests: XCTestCase {
    private func calendar(_ identifier: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier) ?? .gmt
        return calendar
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0,
        in calendar: Calendar
    ) throws -> Date {
        try XCTUnwrap(
            calendar.date(
                from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)))
    }

    // MARK: - Issue のケース

    func testSameDayIsNotChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertFalse(
            DayChange.hasChanged(
                from: try date(2026, 11, 26, 9, 0, in: tokyo), to: try date(2026, 11, 26, 18, 0, in: tokyo),
                calendar: tokyo))
    }

    func testCrossingMidnightIsChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertTrue(
            DayChange.hasChanged(
                from: try date(2026, 11, 26, 23, 59, 59, in: tokyo), to: try date(2026, 11, 27, 0, 0, in: tokyo),
                calendar: tokyo))
    }

    /// 同じ2つの瞬間でも、渡されたカレンダーの日で決まる。
    /// 東京の 11/26 23:00 と 11/27 01:00 は、ロサンゼルスでは同じ日（11/26）。
    func testJudgesByGivenCalendarTimeZone() throws {
        let tokyo = calendar("Asia/Tokyo")
        let losAngeles = calendar("America/Los_Angeles")
        let before = try date(2026, 11, 26, 23, 0, in: tokyo)
        let after = try date(2026, 11, 27, 1, 0, in: tokyo)

        XCTAssertTrue(DayChange.hasChanged(from: before, to: after, calendar: tokyo))
        XCTAssertFalse(DayChange.hasChanged(from: before, to: after, calendar: losAngeles))
    }

    // MARK: - 足したケース

    func testSameInstantIsNotChanged() throws {
        let tokyo = calendar("Asia/Tokyo")
        let instant = try date(2026, 11, 26, 0, 0, in: tokyo)

        XCTAssertFalse(DayChange.hasChanged(from: instant, to: instant, calendar: tokyo))
    }

    func testStartOfDayToEndOfSameDayIsNotChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertFalse(
            DayChange.hasChanged(
                from: try date(2026, 11, 26, 0, 0, in: tokyo), to: try date(2026, 11, 26, 23, 59, 59, in: tokyo),
                calendar: tokyo))
    }

    func testSeveralDaysLaterIsChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertTrue(
            DayChange.hasChanged(
                from: try date(2026, 11, 26, 12, 0, in: tokyo), to: try date(2026, 11, 30, 12, 0, in: tokyo),
                calendar: tokyo))
    }

    /// 時計が戻っていても、日が違えば変わったとする。
    func testEarlierDayIsAlsoChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertTrue(
            DayChange.hasChanged(
                from: try date(2026, 11, 27, 12, 0, in: tokyo), to: try date(2026, 11, 26, 12, 0, in: tokyo),
                calendar: tokyo))
    }

    func testSameDayNumberInDifferentMonthIsChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertTrue(
            DayChange.hasChanged(
                from: try date(2026, 11, 26, 12, 0, in: tokyo), to: try date(2026, 12, 26, 12, 0, in: tokyo),
                calendar: tokyo))
    }

    func testSameDayNumberInDifferentYearIsChanged() throws {
        let tokyo = calendar("Asia/Tokyo")

        XCTAssertTrue(
            DayChange.hasChanged(
                from: try date(2026, 11, 26, 12, 0, in: tokyo), to: try date(2027, 11, 26, 12, 0, in: tokyo),
                calendar: tokyo))
    }
}
