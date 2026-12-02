import XCTest

@testable import LocalTodo

/// 文字列から URL の範囲を返す `LinkTitleFetcher.webLinkRanges(in:)` のテスト。
final class WebLinkRangesTests: XCTestCase {
    /// 範囲の部分文字列と URL の組を返す。
    private func links(_ text: String) -> [(text: String, url: URL)] {
        LinkTitleFetcher.webLinkRanges(in: text).map {
            ((text as NSString).substring(with: $0.range), $0.url)
        }
    }

    // MARK: - Issue のケース

    func testTrailingJapanesePeriodIsExcluded() {
        let result = links("詳細は https://example.com/a。次")

        XCTAssertEqual(result.map(\.text), ["https://example.com/a"])
        XCTAssertEqual(result.map(\.url), [URL(string: "https://example.com/a")!])
    }

    func testClosingParenthesisIsExcluded() {
        let result = links("(https://example.com/a)")

        XCTAssertEqual(result.map(\.text), ["https://example.com/a"])
    }

    func testTwoURLsSeparatedByJapaneseCommaAreBothFound() {
        let result = links("https://a.com/x、https://b.com/y」")

        XCTAssertEqual(result.map(\.text), ["https://a.com/x", "https://b.com/y"])
    }

    func testURLWithJapaneseInPathAfterAdjacentText() {
        let result = links("見るhttps://example.com/あ/い です")

        XCTAssertEqual(result.map(\.text), ["https://example.com/あ/い"])
    }

    func testDomainOnlyIsEmpty() {
        XCTAssertTrue(LinkTitleFetcher.webLinkRanges(in: "example.com").isEmpty)
    }

    func testFtpIsEmpty() {
        XCTAssertTrue(LinkTitleFetcher.webLinkRanges(in: "ftp://x.com").isEmpty)
    }

    func testMailtoIsEmpty() {
        XCTAssertTrue(LinkTitleFetcher.webLinkRanges(in: "mailto:a@b.com").isEmpty)
    }

    func testEmptyStringIsEmpty() {
        XCTAssertTrue(LinkTitleFetcher.webLinkRanges(in: "").isEmpty)
    }

    func testURLsOnSeparateLinesHaveRangesInWholeString() {
        let text = "1行目 https://a.com/x\n2行目 https://b.com/y"
        let result = LinkTitleFetcher.webLinkRanges(in: text)

        XCTAssertEqual(result.count, 2)
        let ns = text as NSString
        XCTAssertEqual(result[0].range, ns.range(of: "https://a.com/x"))
        XCTAssertEqual(result[1].range, ns.range(of: "https://b.com/y"))
        XCTAssertEqual(result[0].url, URL(string: "https://a.com/x"))
        XCTAssertEqual(result[1].url, URL(string: "https://b.com/y"))
    }

    func testRangeIsUTF16OffsetAfterEmoji() {
        let text = "😀 https://a.com"
        let result = LinkTitleFetcher.webLinkRanges(in: text)

        XCTAssertEqual(result.count, 1)
        // 絵文字は UTF-16 で2つ分。「😀 」の後ろの 3 から始まる。
        XCTAssertEqual(result.first?.range, NSRange(location: 3, length: 13))
    }

    // MARK: - 境目のケース

    func testHttpURLIsFound() {
        let result = links("http://example.com/a")

        XCTAssertEqual(result.map(\.text), ["http://example.com/a"])
    }

    func testURLOnlyStringCoversWholeRange() {
        let text = "https://example.com"
        let result = LinkTitleFetcher.webLinkRanges(in: text)

        XCTAssertEqual(result.first?.range, NSRange(location: 0, length: (text as NSString).length))
    }

    func testPlainTextWithoutURLIsEmpty() {
        XCTAssertTrue(LinkTitleFetcher.webLinkRanges(in: "ただのメモです").isEmpty)
    }

    func testThreeURLsAreAllFound() {
        let result = links("https://a.com https://b.com https://c.com")

        XCTAssertEqual(result.count, 3)
    }

    func testResultsAreInTextOrder() {
        let result = LinkTitleFetcher.webLinkRanges(in: "https://a.com と https://b.com")
        let locations = result.map(\.range.location)

        XCTAssertEqual(locations, locations.sorted())
    }

    func testOnlyWebURLIsFoundWhenMixedWithFtp() {
        let result = links("ftp://x.com https://a.com")

        XCTAssertEqual(result.map(\.text), ["https://a.com"])
    }

    func testRangesDoNotOverlap() {
        let result = LinkTitleFetcher.webLinkRanges(in: "https://a.com/x https://b.com/y")

        XCTAssertEqual(result.count, 2)
        XCTAssertLessThanOrEqual(
            NSMaxRange(result[0].range), result[1].range.location)
    }
}
