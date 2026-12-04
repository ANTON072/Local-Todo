import XCTest

@testable import LocalTodo

/// 追加リンクに関する `TodoStore` の操作（追加・表示名の編集・削除・ページのタイトルの取得・取り消し）のテスト。
/// 通信はせず、結果を返す偽物を `TodoStore` に渡す。
@MainActor
final class TodoStoreExtraLinkTests: XCTestCase {
    private var directory: URL!
    private var fetcher: ExtraLinkFakeFetcher!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoStoreExtraLinkTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fetcher = ExtraLinkFakeFetcher()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func url(_ text: String) -> URL {
        URL(string: text)!
    }

    // MARK: - 追加（Issue のケース）

    func testAddLinkAppendsWithInitialDisplayName() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        let added = store.addLink(id: todo.id, text: "https://github.com/ANTON072/Local-Todo/pull/69")

        XCTAssertTrue(added)
        XCTAssertEqual(store.todos.first?.links.count, 1)
        XCTAssertEqual(store.todos.first?.links.first?.url, url("https://github.com/ANTON072/Local-Todo/pull/69"))
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "github.com/69")
    }

    func testAddLinkWithoutPathUsesDomainOnly() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.addLink(id: todo.id, text: "https://example.com/")

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "example.com")
    }

    func testAddLinkAcceptsHttp() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        XCTAssertTrue(store.addLink(id: todo.id, text: "http://example.com/a"))
    }

    func testAddLinkTrimsSurroundingWhitespace() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        XCTAssertTrue(store.addLink(id: todo.id, text: "  https://example.com/a \n"))
        XCTAssertEqual(store.todos.first?.links.first?.url, url("https://example.com/a"))
    }

    func testAddLinkRejectsNonURLText() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        XCTAssertFalse(store.addLink(id: todo.id, text: "example.com"))
        XCTAssertFalse(store.addLink(id: todo.id, text: "ftp://example.com/a"))
        XCTAssertFalse(store.addLink(id: todo.id, text: "資料 https://example.com/a"))
        XCTAssertFalse(store.addLink(id: todo.id, text: "https://a.com https://b.com"))

        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
        XCTAssertFalse(store.canUndo)
    }

    func testAddLinkRejectsEmptyAndWhitespaceOnly() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        XCTAssertFalse(store.addLink(id: todo.id, text: ""))
        XCTAssertFalse(store.addLink(id: todo.id, text: "  \n "))

        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
        XCTAssertFalse(store.canUndo)
    }

    func testAddSameURLTwiceKeepsBoth() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.addLink(id: todo.id, text: "https://example.com/a")
        store.addLink(id: todo.id, text: "https://example.com/a")

        let links = try XCTUnwrap(store.todos.first?.links)
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links[0].url, links[1].url)
        XCTAssertNotEqual(links[0].id, links[1].id)
    }

    func testLinksKeepInsertionOrder() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.addLink(id: todo.id, text: "https://a.com/1")
        store.addLink(id: todo.id, text: "https://b.com/2")
        store.addLink(id: todo.id, text: "https://c.com/3")

        XCTAssertEqual(
            store.todos.first?.links.map(\.url),
            [url("https://a.com/1"), url("https://b.com/2"), url("https://c.com/3")])
    }

    func testNoLimitOnNumberOfLinks() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        for index in 0..<50 {
            XCTAssertTrue(store.addLink(id: todo.id, text: "https://example.com/\(index)"))
        }

        XCTAssertEqual(store.todos.first?.links.count, 50)
    }

    func testAddLinkToMissingTodoReturnsFalse() throws {
        let store = try makeStore([Todo(title: "資料")])

        XCTAssertFalse(store.addLink(id: UUID(), text: "https://example.com/a"))
        XCTAssertFalse(store.canUndo)
    }

    func testAddLinkDoesNotChangeTitleLink() throws {
        let todo = Todo(title: "資料", titleURL: url("https://title.com"))
        let store = try makeStore([todo])

        store.addLink(id: todo.id, text: "https://example.com/a")

        XCTAssertEqual(store.todos.first?.titleURL, url("https://title.com"))
        XCTAssertEqual(store.todos.first?.title, "資料")
    }

    func testAddLinkIsSavedToFile() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.addLink(id: todo.id, text: "https://example.com/a")
        store.saveNow()

        let reloaded = Persistence(directory: directory, saveDelay: 10).load().todos
        XCTAssertEqual(reloaded.first?.links.first?.url, url("https://example.com/a"))
    }

    // MARK: - ページのタイトルの取得（Issue のケース）

    func testAddLinkFetchesPageTitle() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])

        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)

        XCTAssertEqual(fetcher.requests, [url("https://example.com/a")])
    }

    func testFetchedTitleReplacesDisplayName() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "ページの題名")
    }

    func testFailedFetchKeepsInitialDisplayName() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.fail(0)
        await settle()

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "example.com/a")
    }

    func testFetchResultIsDiscardedWhenLinkWasDeleted() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)
        let linkID = try XCTUnwrap(store.todos.first?.links.first?.id)
        store.removeLink(id: todo.id, linkID: linkID)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
    }

    func testFetchResultIsDiscardedWhenTodoWasDeleted() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)
        store.delete(id: todo.id)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.todos.isEmpty)
    }

    func testFetchResultIsDiscardedWhenUserRenamed() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)
        let linkID = try XCTUnwrap(store.todos.first?.links.first?.id)
        store.commitLinkName(id: todo.id, linkID: linkID, text: "自分で付けた名前")

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "自分で付けた名前")
    }

    func testFetchResultOnlyReplacesTheLinkItWasFetchedFor() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        let secondURL = url("https://b.com/2")
        store.addLink(id: todo.id, text: "https://a.com/1")
        store.addLink(id: todo.id, text: secondURL.absoluteString)
        await fetcher.waitForRequests(2)

        // 取得の開始順は、追加リンクを足した順とは限らない。
        let requestIndex = try XCTUnwrap(fetcher.requests.firstIndex(of: secondURL))
        fetcher.succeed(requestIndex, with: "B の題名")
        await settle()

        XCTAssertEqual(store.todos.first?.links.map(\.displayName), ["a.com/1", "B の題名"])
    }

    func testSameURLAddedTwiceReplacesEachOnItsOwn() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://a.com/1")
        store.addLink(id: todo.id, text: "https://a.com/1")
        await fetcher.waitForRequests(2)
        let secondID = try XCTUnwrap(store.todos.first?.links.last?.id)
        store.removeLink(id: todo.id, linkID: secondID)

        fetcher.succeed(0, with: "題名")
        fetcher.succeed(1, with: "題名")
        await settle()

        XCTAssertEqual(store.todos.first?.links.map(\.displayName), ["題名"])
    }

    // MARK: - ページのタイトルの整え方（境目）

    func testFetchedTitleIsTrimmed() async throws {
        let name = try await fetchedDisplayName(returning: "  題名 \n")
        XCTAssertEqual(name, "題名")
    }

    func testFetchedTitleNewlineBecomesSpace() async throws {
        let name = try await fetchedDisplayName(returning: "一行目\n二行目")
        XCTAssertEqual(name, "一行目 二行目")
    }

    func testFetchedTitleKeepsHashAsIs() async throws {
        let name = try await fetchedDisplayName(returning: "Pull Request #69")
        XCTAssertEqual(name, "Pull Request #69")
    }

    func testEmptyFetchedTitleKeepsInitialDisplayName() async throws {
        let name = try await fetchedDisplayName(returning: "  \n ")
        XCTAssertEqual(name, "example.com/a")
    }

    // MARK: - 取り消しの履歴に載せない（Issue のケース）

    func testFetchReplacementKeepsUndoNameAndSingleStep() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertEqual(store.undoActionName, "追加リンクの追加")
        store.undo()
        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
        XCTAssertFalse(store.canUndo)
    }

    func testFetchReplacementDoesNotClearRedoHistory() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://a.com/1")
        await fetcher.waitForRequests(1)
        store.addLink(id: todo.id, text: "https://b.com/2")
        store.undo()
        XCTAssertTrue(store.canRedo)

        fetcher.succeed(0, with: "ページの題名")
        await settle()

        XCTAssertTrue(store.canRedo)
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "ページの題名")
    }

    // MARK: - 表示名の編集（Issue のケース）

    func testCommitLinkNameChangesDisplayName() throws {
        let (store, todo, link) = try storeWithLink()

        let shown = store.commitLinkName(id: todo.id, linkID: link.id, text: "新しい名前")

        XCTAssertEqual(shown, "新しい名前")
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "新しい名前")
    }

    func testCommitLinkNameTrimsWhitespace() throws {
        let (store, todo, link) = try storeWithLink()

        let shown = store.commitLinkName(id: todo.id, linkID: link.id, text: "  新しい名前 \n")

        XCTAssertEqual(shown, "新しい名前")
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "新しい名前")
    }

    func testCommitLinkNameEmptyRestoresOriginal() throws {
        let (store, todo, link) = try storeWithLink()

        let shown = store.commitLinkName(id: todo.id, linkID: link.id, text: "")

        XCTAssertEqual(shown, "資料 A")
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "資料 A")
        XCTAssertFalse(store.canUndo)
    }

    func testCommitLinkNameWhitespaceOnlyRestoresOriginal() throws {
        let (store, todo, link) = try storeWithLink()

        let shown = store.commitLinkName(id: todo.id, linkID: link.id, text: " \n  ")

        XCTAssertEqual(shown, "資料 A")
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "資料 A")
    }

    func testCommitLinkNameNewlineBecomesSpace() throws {
        let (store, todo, link) = try storeWithLink()

        let shown = store.commitLinkName(id: todo.id, linkID: link.id, text: "一行目\n二行目")

        XCTAssertEqual(shown, "一行目 二行目")
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "一行目 二行目")
    }

    func testCommitLinkNameCrLfBecomesSingleSpace() throws {
        let (store, todo, link) = try storeWithLink()

        store.commitLinkName(id: todo.id, linkID: link.id, text: "一行目\r\n二行目")

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "一行目 二行目")
    }

    func testCommitLinkNameDoesNotChangeURL() throws {
        let (store, todo, link) = try storeWithLink()

        store.commitLinkName(id: todo.id, linkID: link.id, text: "新しい名前")

        XCTAssertEqual(store.todos.first?.links.first?.url, link.url)
        XCTAssertEqual(store.todos.first?.links.first?.id, link.id)
    }

    func testCommitLinkNameDoesNotParseTagsOrURLs() throws {
        // 表示名は文字としてそのまま使う（#タグ や URL を取り出さない）
        let (store, todo, link) = try storeWithLink()

        store.commitLinkName(id: todo.id, linkID: link.id, text: "PR #69 https://a.com")

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "PR #69 https://a.com")
        XCTAssertTrue(store.todos.first?.tags.isEmpty ?? false)
        XCTAssertNil(store.todos.first?.titleURL)
    }

    func testCommitLinkNameOnlyChangesTheTargetLink() throws {
        let first = TodoLink(url: url("https://a.com/1"), displayName: "A")
        let second = TodoLink(url: url("https://b.com/2"), displayName: "B")
        let todo = Todo(title: "資料", links: [first, second])
        let store = try makeStore([todo])

        store.commitLinkName(id: todo.id, linkID: second.id, text: "B 改")

        XCTAssertEqual(store.todos.first?.links.map(\.displayName), ["A", "B 改"])
    }

    func testCommitUnchangedLinkNameDoesNotRegisterUndo() throws {
        let (store, todo, link) = try storeWithLink()

        let shown = store.commitLinkName(id: todo.id, linkID: link.id, text: "資料 A")

        XCTAssertEqual(shown, "資料 A")
        XCTAssertFalse(store.canUndo)
    }

    func testCommitLinkNameWithMissingLinkChangesNothing() throws {
        let (store, todo, _) = try storeWithLink()

        store.commitLinkName(id: todo.id, linkID: UUID(), text: "新しい名前")

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "資料 A")
        XCTAssertFalse(store.canUndo)
    }

    func testCommitLinkNameWithMissingTodoChangesNothing() throws {
        let (store, _, link) = try storeWithLink()

        store.commitLinkName(id: UUID(), linkID: link.id, text: "新しい名前")

        XCTAssertEqual(store.todos.first?.links.first?.displayName, "資料 A")
        XCTAssertFalse(store.canUndo)
    }

    // MARK: - 削除（Issue のケース）

    func testRemoveLinkDeletesIt() throws {
        let (store, todo, link) = try storeWithLink()

        store.removeLink(id: todo.id, linkID: link.id)

        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
    }

    func testRemoveLinkKeepsOthersInOrder() throws {
        let first = TodoLink(url: url("https://a.com/1"), displayName: "A")
        let second = TodoLink(url: url("https://b.com/2"), displayName: "B")
        let third = TodoLink(url: url("https://c.com/3"), displayName: "C")
        let todo = Todo(title: "資料", links: [first, second, third])
        let store = try makeStore([todo])

        store.removeLink(id: todo.id, linkID: second.id)

        XCTAssertEqual(store.todos.first?.links.map(\.displayName), ["A", "C"])
    }

    func testRemoveOneOfTwoLinksWithSameURLKeepsTheOther() throws {
        let first = TodoLink(url: url("https://a.com/1"), displayName: "A")
        let second = TodoLink(url: url("https://a.com/1"), displayName: "B")
        let todo = Todo(title: "資料", links: [first, second])
        let store = try makeStore([todo])

        store.removeLink(id: todo.id, linkID: first.id)

        XCTAssertEqual(store.todos.first?.links.map(\.id), [second.id])
    }

    func testRemoveMissingLinkChangesNothing() throws {
        let (store, todo, _) = try storeWithLink()

        store.removeLink(id: todo.id, linkID: UUID())

        XCTAssertEqual(store.todos.first?.links.count, 1)
        XCTAssertFalse(store.canUndo)
    }

    // MARK: - 取り消し・やり直し（Issue のケース）

    func testUndoAddLinkNameAndRedo() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        XCTAssertEqual(store.undoActionName, "追加リンクの追加")

        store.undo()
        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
        XCTAssertEqual(store.redoActionName, "追加リンクの追加")

        store.redo()
        XCTAssertEqual(store.todos.first?.links.first?.url, url("https://example.com/a"))
    }

    func testUndoRemoveLinkRestoresAtOriginalPosition() throws {
        let first = TodoLink(url: url("https://a.com/1"), displayName: "A")
        let second = TodoLink(url: url("https://b.com/2"), displayName: "B")
        let third = TodoLink(url: url("https://c.com/3"), displayName: "C")
        let todo = Todo(title: "資料", links: [first, second, third])
        let store = try makeStore([todo])
        store.removeLink(id: todo.id, linkID: second.id)
        XCTAssertEqual(store.undoActionName, "追加リンクの削除")

        store.undo()
        XCTAssertEqual(store.todos.first?.links, [first, second, third])

        store.redo()
        XCTAssertEqual(store.todos.first?.links, [first, third])
    }

    func testUndoCommitLinkNameRestoresOldName() throws {
        let (store, todo, link) = try storeWithLink()
        store.commitLinkName(id: todo.id, linkID: link.id, text: "新しい名前")
        XCTAssertEqual(store.undoActionName, "追加リンクの表示名の編集")

        store.undo()
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "資料 A")

        store.redo()
        XCTAssertEqual(store.todos.first?.links.first?.displayName, "新しい名前")
    }

    func testUndoLinkChangeKeepsLaterChangeToOtherFields() throws {
        // 取り消しは links の変更だけを当てる。あとから直した説明は巻き込まない。
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        var edited = try XCTUnwrap(store.todos.first)
        edited.descriptionText = "あとから書いた説明"
        store.update(edited, registersUndo: false)

        store.undo()

        XCTAssertTrue(store.todos.first?.links.isEmpty ?? false)
        XCTAssertEqual(store.todos.first?.descriptionText, "あとから書いた説明")
    }

    func testUndoOtherFieldChangeKeepsLinks() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        store.commitTitle(id: todo.id, text: "新しいタイトル")

        store.undo()

        XCTAssertEqual(store.todos.first?.title, "資料")
        XCTAssertEqual(store.todos.first?.links.count, 1)
    }

    func testEachLinkOperationIsSingleUndoStep() throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        store.addLink(id: todo.id, text: "https://example.com/b")

        store.undo()
        XCTAssertEqual(store.todos.first?.links.count, 1)
        store.undo()
        XCTAssertEqual(store.todos.first?.links.count, 0)
        XCTAssertFalse(store.canUndo)
    }

    // MARK: - ヘルパー

    private func storeWithLink() throws -> (TodoStore, Todo, TodoLink) {
        let link = TodoLink(url: url("https://example.com/a"), displayName: "資料 A")
        let todo = Todo(title: "資料", links: [link])
        return (try makeStore([todo]), todo, link)
    }

    private func fetchedDisplayName(returning result: String) async throws -> String? {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://example.com/a")
        await fetcher.waitForRequests(1)
        fetcher.succeed(0, with: result)
        await settle()
        return store.todos.first?.links.first?.displayName
    }

    /// 非同期の置き換えが終わるのを待つ。
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 100_000_000)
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
private final class ExtraLinkFakeFetcher {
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
