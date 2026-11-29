import XCTest

@testable import LocalTodo

/// 追加リンクの最初の表示名「ドメイン名/URL の最後のパス要素」（`LinkTitleFetcher.initialDisplayName(of:)`）のテスト。
final class LinkDisplayNameTests: XCTestCase {
    private func assertName(
        _ url: String, _ expected: String,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let parsed = try XCTUnwrap(URL(string: url), file: file, line: line)
        XCTAssertEqual(LinkTitleFetcher.initialDisplayName(of: parsed), expected, file: file, line: line)
    }

    // MARK: - Issue のケース

    func testUsesLastPathComponent() throws {
        try assertName("https://github.com/ANTON072/Local-Todo/pull/69", "github.com/69")
    }

    func testRootPathIsDomainOnly() throws {
        try assertName("https://example.com/", "example.com")
    }

    // MARK: - 境目

    func testNoPathIsDomainOnly() throws {
        try assertName("https://example.com", "example.com")
    }

    func testSinglePathComponent() throws {
        try assertName("https://example.com/a", "example.com/a")
    }

    func testDropsTrailingSlash() throws {
        try assertName("https://example.com/a/b/", "example.com/b")
    }

    func testDropsQuery() throws {
        try assertName("https://example.com/a/b?x=1&y=2", "example.com/b")
    }

    func testDropsFragment() throws {
        try assertName("https://example.com/a/b#section", "example.com/b")
    }

    func testDropsQueryAndFragmentAndTrailingSlash() throws {
        try assertName("https://example.com/a/b/?x=1#top", "example.com/b")
    }

    func testQueryWithoutPathIsDomainOnly() throws {
        try assertName("https://example.com?x=1", "example.com")
    }

    func testRootPathWithQueryIsDomainOnly() throws {
        try assertName("https://example.com/?x=1#top", "example.com")
    }

    func testHttpScheme() throws {
        try assertName("http://example.com/a", "example.com/a")
    }

    func testLowercasesHostAndKeepsPathCase() throws {
        try assertName("https://EXAMPLE.com/Docs/ReadMe", "example.com/ReadMe")
    }

    func testDropsPortAndUserInfo() throws {
        try assertName("https://user:pw@example.com:8443/a/b", "example.com/b")
    }

    func testStripsLeadingWww() throws {
        // ドメイン名は `domainName(of:)` と同じ（先頭の www. を外す）
        try assertName("https://www.example.com/a", "example.com/a")
    }
}
