import XCTest

@testable import LocalTodo

/// タグの名前の変更で入力された名前を検査する、状態を持たない関数のテスト。
final class TagNameValidatorTests: XCTestCase {
    private func validate(_ input: String, current: String = "仕事") -> TagNameValidator.Result {
        TagNameValidator.validate(input, current: current)
    }

    // MARK: - Issue のケース

    func testPlainNameIsValid() {
        XCTAssertEqual(validate("読書"), .valid("読書"))
    }

    func testHalfWidthHashIsStripped() {
        XCTAssertEqual(validate("#読書"), .valid("読書"))
    }

    func testFullWidthHashIsStripped() {
        XCTAssertEqual(validate("＃読書"), .valid("読書"))
    }

    func testEmptyIsInvalid() {
        XCTAssertEqual(validate(""), .invalid(.empty))
    }

    func testHashOnlyIsInvalidAsEmpty() {
        XCTAssertEqual(validate("#"), .invalid(.empty))
    }

    func testHalfWidthSpaceInsideIsInvalid() {
        XCTAssertEqual(validate("読 書"), .invalid(.containsWhitespace))
    }

    func testFullWidthSpaceInsideIsInvalid() {
        XCTAssertEqual(validate("読　書"), .invalid(.containsWhitespace))
    }

    func testHashInsideWordIsInvalid() {
        XCTAssertEqual(validate("C#"), .invalid(.containsHash))
    }

    func testDoubleHashIsInvalid() {
        XCTAssertEqual(validate("##読書"), .invalid(.containsHash))
    }

    func testFullWidthHashInsideWordIsInvalid() {
        XCTAssertEqual(validate("a＃b"), .invalid(.containsHash))
    }

    func testSameAsCurrentNameIsUnchanged() {
        XCTAssertEqual(validate("仕事", current: "仕事"), .unchanged)
    }

    // MARK: - 境目

    func testSameAsCurrentWithHashPrefixIsUnchanged() {
        XCTAssertEqual(validate("#仕事", current: "仕事"), .unchanged)
    }

    func testCaseOnlyDifferenceFromCurrentIsValid() {
        XCTAssertEqual(validate("work", current: "Work"), .valid("work"))
    }

    func testFullWidthHashDoubleIsInvalid() {
        XCTAssertEqual(validate("＃＃読書"), .invalid(.containsHash))
    }

    func testMixedDoubleHashIsInvalid() {
        XCTAssertEqual(validate("#＃読書"), .invalid(.containsHash))
    }

    func testFullWidthHashOnlyIsInvalidAsEmpty() {
        XCTAssertEqual(validate("＃"), .invalid(.empty))
    }

    func testWhitespaceOnlyIsInvalidAsEmpty() {
        XCTAssertEqual(validate("   "), .invalid(.empty))
    }

    func testNewlineInsideIsInvalid() {
        XCTAssertEqual(validate("読\n書"), .invalid(.containsWhitespace))
    }

    func testSurroundingWhitespaceIsIgnored() {
        // TagParser.parseList と同じく、空白で区切った語として読むので、前後の空白は名前に入らない
        XCTAssertEqual(validate(" 読書 "), .valid("読書"))
    }

    func testEmptyIsInvalidEvenWhenCurrentIsEmpty() {
        XCTAssertEqual(validate("", current: ""), .invalid(.empty))
    }

    func testSymbolsOtherThanHashAreValid() {
        XCTAssertEqual(validate("C++"), .valid("C++"))
    }

    // MARK: - 理由の文面

    func testEmptyMessage() {
        XCTAssertEqual(TagNameValidator.Reason.empty.message, "空にできません")
    }

    func testWhitespaceMessage() {
        XCTAssertEqual(TagNameValidator.Reason.containsWhitespace.message, "空白や # は使えません")
    }

    func testHashMessage() {
        XCTAssertEqual(TagNameValidator.Reason.containsHash.message, "空白や # は使えません")
    }
}
