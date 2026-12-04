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

    // MARK: - 境目

    func testUppercaseStringFallsBackToSystem() {
        // 保存するのはこのアプリだけなので、大文字小文字は区別して緩く読まない
        XCTAssertEqual(Appearance(storedValue: "Dark"), .system)
    }

    func testSurroundingSpacesFallBackToSystem() {
        XCTAssertEqual(Appearance(storedValue: " dark "), .system)
    }
}
