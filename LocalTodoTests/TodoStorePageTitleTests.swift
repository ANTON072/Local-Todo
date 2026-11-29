import XCTest

@testable import LocalTodo

/// URL のページタイトルを取得してタイトルを置き換える動作のテスト。
/// 通信はせず、結果を返す偽物（`FakePageTitleFetcher`）を `TodoStore` に渡す。
@MainActor
final class TodoStorePageTitleTests: XCTestCase {
    private var directory: URL!
    private var fetcher: FakePageTitleFetcher!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoStorePageTitleTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fetcher = FakePageTitleFetcher()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func url(_ text: String) -> URL {
        URL(string: text)!
    }

    // MARK: - 取得のきっかけ（Issue のケース）

    func testAddWholeURLFetches() async throws {
        let store = try makeStore([])

        store.add(title: "https://example.com/a")
        await settle()

        XCTAssertEqual(fetcher.requests, [url("https://example.com/a")])
    }

    func testAddWholeURLWithTagFetchesTheURL() async throws {
        let store = try makeStore([])

        store.add(title: "https://x.com #仕事")
        await settle()

        XCTAssertEqual(fetcher.requests, [url("https://x.com")])
    }

    func testAddURLInPartOfTitleDoesNotFetch() async throws {
        let store = try makeStore([])

        store.add(title: "資料 https://a.com")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    func testAddTitleWithoutURLDoesNotFetch() async throws {
        let store = try makeStore([])

        store.add(title: "資料")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    func testCommitTitleToWholeURLFetches() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.commitTitle(id: todo.id, text: "https://example.com/a")
        await settle()

        XCTAssertEqual(fetcher.requests, [url("https://example.com/a")])
    }

    func testCommitUneditedTitleDoesNotFetch() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.commitTitle(id: todo.id, text: "資料")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    // MARK: - 取得のきっかけ（境目）

    func testCommitUneditedWholeURLTitleDoesNotFetch() async throws {
        let todo = Todo(title: "https://a.com", titleURL: url("https://a.com"))
        let store = try makeStore([todo])

        store.commitTitle(id: todo.id, text: "https://a.com")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    func testCommitTitleWithURLInPartDoesNotFetch() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.commitTitle(id: todo.id, text: "資料 https://a.com")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    func testCommitTitleToWholeURLWithTagFetches() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.commitTitle(id: todo.id, text: "https://x.com #仕事")
        await settle()

        XCTAssertEqual(fetcher.requests, [url("https://x.com")])
    }

    func testCommitLinkFieldDoesNotFetch() async throws {
        let todo = Todo(title: "資料", titleURL: url("https://a.com"))
        let store = try makeStore([todo])

        store.commitTitleURL(id: todo.id, text: "https://b.com")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    func testLaunchWithWholeURLTitleDoesNotFetch() async throws {
        // 起動時の再取得はしない
        _ = try makeStore([Todo(title: "https://a.com", titleURL: url("https://a.com"))])
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    func testAddNonHttpSchemeDoesNotFetch() async throws {
        let store = try makeStore([])

        store.add(title: "ftp://example.com/x")
        await settle()

        XCTAssertTrue(fetcher.requests.isEmpty)
    }

    // MARK: - 成功（Issue のケース）

    func testSuccessReplacesTitleKeepsLinkAndSaves() async throws {
        let store = try makeStore([])
        let added = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.id, added.id)
        XCTAssertEqual(store.todos.first?.title, "ページの題名")
        XCTAssertEqual(store.todos.first?.titleURL, url("https://example.com/a"))
        // 置き換えたら保存する
        store.saveNow()
        let saved = Persistence(directory: directory).load().todos
        XCTAssertEqual(saved.first?.title, "ページの題名")
        XCTAssertEqual(saved.first?.titleURL, url("https://example.com/a"))
    }

    // MARK: - 成功（境目）

    func testSuccessAfterCommitTitleReplacesTitle() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.commitTitle(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "ページの題名")
        XCTAssertEqual(store.todos.first?.titleURL, url("https://example.com/a"))
    }

    func testSuccessKeepsTags() async throws {
        let store = try makeStore([])
        store.add(title: "https://x.com #仕事")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "題名")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "題名")
        XCTAssertEqual(store.todos.first?.tags, ["仕事"])
        XCTAssertEqual(store.todos.first?.titleURL, url("https://x.com"))
    }

    // MARK: - 整え方（Issue のケース）

    func testTrimsSurroundingWhitespace() async throws {
        let title = try await fetchedTitle(returning: "  \n ページ \t\n")

        XCTAssertEqual(title, "ページ")
    }

    func testReplacesInnerNewlineWithSpace() async throws {
        let title = try await fetchedTitle(returning: "行1\n行2")

        XCTAssertEqual(title, "行1 行2")
    }

    func testPullRequestNumberIsNotTurnedIntoTag() async throws {
        let store = try makeStore([])
        store.add(title: "https://github.com/a/b/pull/69")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページ Pull Request #69 ·")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "ページ Pull Request #69 ·")
        XCTAssertEqual(store.todos.first?.tags, [])
    }

    func testURLInsideFetchedTitleIsNotExtractedAsLink() async throws {
        let store = try makeStore([])
        store.add(title: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "見て https://other.com を")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "見て https://other.com を")
        XCTAssertEqual(store.todos.first?.titleURL, url("https://example.com/a"))
    }

    // MARK: - 整え方（境目）

    func testConsecutiveNewlinesBecomeSingleSpace() async throws {
        let title = try await fetchedTitle(returning: "行1\n\n\n行2")

        XCTAssertEqual(title, "行1 行2")
    }

    func testDoesNotTruncateLongTitle() async throws {
        let long = String(repeating: "あ", count: 1000)

        let title = try await fetchedTitle(returning: long)

        XCTAssertEqual(title, long)
    }

    // MARK: - 失敗（Issue のケース）

    func testFailureUsesDomainName() async throws {
        let store = try makeStore([])
        store.add(title: "https://www.example.com/a/b")
        await fetcher.waitForRequests(1)

        fetcher.fail(0)
        await settle()

        XCTAssertEqual(store.todos.first?.title, "example.com")
        XCTAssertEqual(store.todos.first?.titleURL, url("https://www.example.com/a/b"))
    }

    func testEmptyStringUsesDomainName() async throws {
        let title = try await fetchedTitle(returning: "")

        XCTAssertEqual(title, "example.com")
    }

    func testWhitespaceOnlyUsesDomainName() async throws {
        let title = try await fetchedTitle(returning: " \n\t ")

        XCTAssertEqual(title, "example.com")
    }

    // MARK: - 失敗（境目）

    func testFailureSavesDomainName() async throws {
        let store = try makeStore([])
        store.add(title: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.fail(0)
        await settle()

        store.saveNow()
        XCTAssertEqual(Persistence(directory: directory).load().todos.first?.title, "example.com")
    }

    // MARK: - 捨てる（Issue のケース）

    func testResultIsDiscardedWhenUserEditedTitle() async throws {
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.commitTitle(id: todo.id, text: "自分で書いたタイトル")

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "自分で書いたタイトル")
    }

    func testResultIsDiscardedWhenTodoWasUndoneAndDoesNotComeBack() async throws {
        let store = try makeStore([])
        store.add(title: "https://example.com/a")
        await fetcher.waitForRequests(1)
        store.undo()

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.todos.isEmpty)
    }

    func testResultIsDiscardedWhenTodoWasDeleted() async throws {
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.delete(id: todo.id)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.todos.isEmpty)
    }

    func testResultIsDiscardedWhenLinkChangedToAnotherURL() async throws {
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.commitTitleURL(id: todo.id, text: "https://other.com")

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "https://example.com/a")
        XCTAssertEqual(store.todos.first?.titleURL, url("https://other.com"))
    }

    // MARK: - 捨てる（境目）

    func testFailureIsDiscardedWhenUserEditedTitle() async throws {
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.commitTitle(id: todo.id, text: "自分で書いたタイトル")

        fetcher.fail(0)
        await settle()

        XCTAssertEqual(store.todos.first?.title, "自分で書いたタイトル")
    }

    func testResultIsDiscardedWhenLinkWasRemoved() async throws {
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.commitTitleURL(id: todo.id, text: "")

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "https://example.com/a")
        XCTAssertNil(store.todos.first?.titleURL)
    }

    func testResultIsAppliedWhenOnlyOtherFieldsChanged() async throws {
        // タイトルが URL のままでリンクも同じなら、期限日を付けていても置き換える
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.setDueDay(id: todo.id, day: try day(2026, 12, 1))

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.title, "ページの題名")
        XCTAssertNotNil(store.todos.first?.dueDate)
    }

    func testStaleResultDoesNotOverwriteNewerFetch() async throws {
        // タイトルを別の URL に書き換えて再取得したあと、古い URL の結果は捨てる
        let store = try makeStore([])
        let todo = try XCTUnwrap(store.add(title: "https://old.com"))
        await fetcher.waitForRequests(1)
        store.commitTitle(id: todo.id, text: "https://new.com")
        await fetcher.waitForRequests(2)

        fetcher.succeed(0, with: "古い題名")
        await settle()
        XCTAssertEqual(store.todos.first?.title, "https://new.com")

        fetcher.succeed(1, with: "新しい題名")
        await settle()
        XCTAssertEqual(store.todos.first?.title, "新しい題名")
        XCTAssertEqual(store.todos.first?.titleURL, url("https://new.com"))
    }

    // MARK: - 取り消しの履歴（Issue のケース）

    func testReplacementKeepsUndoNameAsAdd() async throws {
        let store = try makeStore([])
        store.add(title: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.undoActionName, "追加")
        store.undo()
        XCTAssertTrue(store.todos.isEmpty)
        XCTAssertFalse(store.canUndo)
    }

    func testRedoIsStillAvailableWhenResultArrivesAfterUndo() async throws {
        let store = try makeStore([])
        let added = try XCTUnwrap(store.add(title: "https://example.com/a"))
        await fetcher.waitForRequests(1)
        store.undo()

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.canRedo)
        store.redo()
        XCTAssertEqual(store.todos.first?.id, added.id)
    }

    // MARK: - 取り消しの履歴（境目）

    func testReplacementAfterCommitTitleKeepsUndoNameAndSingleStep() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.commitTitle(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.undoActionName, "タイトルの編集")
        store.undo()
        XCTAssertEqual(store.todos.first?.title, "資料")
        XCTAssertFalse(store.canUndo)
    }

    func testReplacementDoesNotClearRedoHistory() async throws {
        // 別の Todo の追加を取り消した（やり直しがある）あとに置き換えても、やり直しは消えない
        let store = try makeStore([])
        store.add(title: "https://example.com/a")
        await fetcher.waitForRequests(1)
        store.add(title: "B")
        store.undo()
        XCTAssertTrue(store.canRedo)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.canRedo)
        XCTAssertEqual(store.todos.first?.title, "ページの題名")
    }

    // MARK: - ヘルパー

    /// `https://example.com/a` を追加し、偽物が `result` を返したあとのタイトルを返す。
    private func fetchedTitle(returning result: String) async throws -> String? {
        let store = try makeStore([])
        store.add(title: "https://example.com/a")
        await fetcher.waitForRequests(1)
        fetcher.succeed(0, with: result)
        await settle()
        return store.todos.first?.title
    }

    /// 非同期の置き換えが終わるのを待つ。
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> CalendarDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day)))
        return CalendarDay(date, calendar: calendar)
    }

    private func makeStore(_ todos: [Todo]) throws -> TodoStore {
        try Persistence.encode(todos).write(to: directory.appendingPathComponent("todos.json"))
        return TodoStore(
            persistence: Persistence(directory: directory, saveDelay: 10),
            fetchPageTitle: { [fetcher] url in
                try await fetcher!.fetch(url)
            })
    }
}

/// ページタイトルの取得の偽物。要求を記録し、テストが好きなときに結果（成功・失敗）を返す。
@MainActor
private final class FakePageTitleFetcher {
    struct Failure: Error {}

    private(set) var requests: [URL] = []
    private var continuations: [CheckedContinuation<String, Error>] = []

    func fetch(_ url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            requests.append(url)
            continuations.append(continuation)
        }
    }

    func succeed(_ index: Int, with title: String) {
        continuations[index].resume(returning: title)
    }

    func fail(_ index: Int) {
        continuations[index].resume(throwing: Failure())
    }

    /// 要求が `count` 件になるまで待つ（最大およそ2秒）。
    func waitForRequests(_ count: Int) async {
        for _ in 0..<200 where requests.count < count {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
