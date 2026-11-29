import XCTest

@testable import LocalTodo

/// 取得に失敗したときにタイトルにするドメイン名（`LinkTitleFetcher.domainName(of:)`）のテスト。
final class LinkDomainNameTests: XCTestCase {
    private func assertDomain(
        _ url: String, _ expected: String,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let parsed = try XCTUnwrap(URL(string: url), file: file, line: line)
        XCTAssertEqual(LinkTitleFetcher.domainName(of: parsed), expected, file: file, line: line)
    }

    // MARK: - Issue のケース

    func testRemovesWwwAndPathAndQuery() throws {
        try assertDomain("https://www.example.com/a/b?c=1", "example.com")
    }

    func testLowercasesHost() throws {
        try assertDomain("https://EXAMPLE.COM/", "example.com")
    }

    func testKeepsSubdomainAndDropsPort() throws {
        try assertDomain("https://sub.example.co.jp:8443/a", "sub.example.co.jp")
    }

    func testDropsUserInfo() throws {
        try assertDomain("https://user:pw@example.com/", "example.com")
    }

    func testLocalhostWithPort() throws {
        try assertDomain("http://localhost:3000/x", "localhost")
    }

    func testKeepsMobileSubdomain() throws {
        try assertDomain("https://m.example.com/", "m.example.com")
    }

    // MARK: - 境目（自分で足したケース）

    func testRemovesOnlyLeadingWww() throws {
        try assertDomain("https://www.www.example.com/", "www.example.com")
    }

    func testKeepsWwwInTheMiddle() throws {
        try assertDomain("https://foo.www.example.com/", "foo.www.example.com")
    }

    func testUppercaseWwwIsRemoved() throws {
        try assertDomain("https://WWW.Example.com/", "example.com")
    }

    func testHostWithoutPath() throws {
        try assertDomain("https://example.com", "example.com")
    }

    func testKeepsPunycodeForJapaneseDomain() throws {
        try assertDomain("https://xn--eckwd4c7c.jp/", "xn--eckwd4c7c.jp")
    }

    func testWww2IsNotRemoved() throws {
        // `www.` ではなく `www2.` は外さない
        try assertDomain("https://www2.example.com/", "www2.example.com")
    }
}
