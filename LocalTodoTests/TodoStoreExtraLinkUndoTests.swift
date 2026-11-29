import XCTest

@testable import LocalTodo

/// 追加リンクの取り消し・やり直しが、対象の追加リンクだけに当たること
/// （別の追加リンクの取得済みの表示名を、取得前の値に戻さない）。
@MainActor
final class TodoStoreExtraLinkUndoTests: XCTestCase {
    private var directory: URL!
    private var fetcher: PendingFetcher!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoStoreExtraLinkUndoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fetcher = PendingFetcher()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeStore(_ todos: [Todo]) throws -> TodoStore {
        try Persistence.encode(todos).write(to: directory.appendingPathComponent("todos.json"))
        return TodoStore(
            persistence: Persistence(directory: directory, saveDelay: 10),
            fetchPageTitle: { [fetcher] url in try await fetcher!.fetch(url) })
    }

    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }

    private func names(_ store: TodoStore) -> [String] {
        store.todos.first?.links.map(\.displayName) ?? []
    }

    /// A の取得中に B を足し、A の取得が終わってから B の追加を取り消しても、A の表示名は取得済みのまま。
    func testUndoOfLaterAddKeepsFetchedNameOfEarlierLink() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://a.example.com/one")
        store.addLink(id: todo.id, text: "https://b.example.com/two")
        await fetcher.waitForRequests(2)
        fetcher.succeed("https://a.example.com/one", with: "A のタイトル")
        await settle()
        XCTAssertEqual(names(store), ["A のタイトル", "b.example.com/two"])

        store.undo()
        XCTAssertEqual(names(store), ["A のタイトル"])

        store.redo()
        XCTAssertEqual(names(store), ["A のタイトル", "b.example.com/two"])
    }

    /// 削除を取り消すと、削除した追加リンクだけが元の位置に戻り、そのあとで取得した別の表示名は残る。
    func testUndoOfRemoveKeepsOtherLinksChanges() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://a.example.com/one")
        store.addLink(id: todo.id, text: "https://b.example.com/two")
        await fetcher.waitForRequests(2)
        let removedID = try XCTUnwrap(store.todos.first?.links.first?.id)
        store.removeLink(id: todo.id, linkID: removedID)
        fetcher.succeed("https://b.example.com/two", with: "B のタイトル")
        await settle()
        XCTAssertEqual(names(store), ["B のタイトル"])

        store.undo()
        XCTAssertEqual(names(store), ["a.example.com/one", "B のタイトル"])
        XCTAssertEqual(store.todos.first?.links.first?.id, removedID)
    }

    /// 表示名の編集を取り消しても、別の追加リンクの取得済みの表示名は戻らない。
    func testUndoOfRenameKeepsOtherLinksFetchedName() async throws {
        let todo = Todo(title: "資料")
        let store = try makeStore([todo])
        store.addLink(id: todo.id, text: "https://a.example.com/one")
        store.addLink(id: todo.id, text: "https://b.example.com/two")
        await fetcher.waitForRequests(2)
        let firstID = try XCTUnwrap(store.todos.first?.links.first?.id)
        store.commitLinkName(id: todo.id, linkID: firstID, text: "名前を変えた")
        fetcher.succeed("https://b.example.com/two", with: "B のタイトル")
        await settle()

        store.undo()
        XCTAssertEqual(names(store), ["a.example.com/one", "B のタイトル"])
    }
}

/// 取得の偽物。URL ごとに結果を保留し、テストが好きなときに返す。
@MainActor
private final class PendingFetcher {
    private(set) var requests: [URL] = []
    private var continuations: [URL: CheckedContinuation<String, Error>] = [:]

    func fetch(_ url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            requests.append(url)
            continuations[url] = continuation
        }
    }

    func succeed(_ url: String, with title: String) {
        continuations[URL(string: url)!]?.resume(returning: title)
    }

    func waitForRequests(_ count: Int) async {
        for _ in 0..<200 where requests.count < count {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
