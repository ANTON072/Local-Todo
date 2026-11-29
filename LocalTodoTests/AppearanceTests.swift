import XCTest

@testable import LocalTodo

/// `@AppStorage` に文字列で保存した外観を、起動時に戻せるか。
final class AppearanceTests: XCTestCase {
    // MARK: - 保存した文字列から外観へ

    func testLightStringIsLight() {
        XCTAssertEqual(Appearance(storedValue: "light"), .light)
    }

    func testDarkStringIsDark() {
        XCTAssertEqual(Appearance(storedValue: "dark"), .dark)
    }

    func testSystemStringIsSystem() {
        XCTAssertEqual(Appearance(storedValue: "system"), .system)
    }

    func testEmptyStringFallsBackToSystem() {
        XCTAssertEqual(Appearance(storedValue: ""), .system)
    }

    func testUnknownStringFallsBackToSystem() {
        XCTAssertEqual(Appearance(storedValue: "unknown"), .system)
    }

    // MARK: - 値から文字列へ

    func testStoredValueOfLight() {
        XCTAssertEqual(Appearance.light.storedValue, "light")
    }

    func testStoredValueOfDark() {
        XCTAssertEqual(Appearance.dark.storedValue, "dark")
    }

    func testStoredValueOfSystem() {
        XCTAssertEqual(Appearance.system.storedValue, "system")
    }

    // MARK: - 往復

    func testRoundTripSystem() {
        XCTAssertEqual(Appearance(storedValue: Appearance.system.storedValue), .system)
    }

    func testRoundTripLight() {
        XCTAssertEqual(Appearance(storedValue: Appearance.light.storedValue), .light)
    }

    func testRoundTripDark() {
        XCTAssertEqual(Appearance(storedValue: Appearance.dark.storedValue), .dark)
    }

    func testStoredValuesAreDifferent() {
        let values = [Appearance.system, .light, .dark].map(\.storedValue)
        XCTAssertEqual(Set(values).count, 3)
    }

    // MARK: - 境目

    func testUppercaseStringFallsBackToSystem() {
        // 保存するのはこのアプリだけなので、大文字小文字は区別して緩く読まない
        XCTAssertEqual(Appearance(storedValue: "Dark"), .system)
    }

    func testSurroundingSpacesFallBackToSystem() {
        XCTAssertEqual(Appearance(storedValue: " dark "), .system)
    }

    func testOtherStoredValueFallsBackToSystem() {
        // 並び順の保存値を渡しても、外観としては読めない
        XCTAssertEqual(Appearance(storedValue: InboxSortOrder.createdAt.storedValue), .system)
    }
}
