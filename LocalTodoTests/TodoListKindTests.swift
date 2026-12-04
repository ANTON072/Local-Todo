import XCTest

@testable import LocalTodo

/// サイドバーで選ぶ Inbox／アーカイブが、一覧に出す Todo と入力欄の有無に正しく答えるか。
@MainActor
final class TodoListKindTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoListKindTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 並び

    func testSidebarListsInboxThenArchive() {
        XCTAssertEqual(TodoListKind.allCases, [.inbox, .archive])
    }

    // MARK: - Inbox の一覧

    func testInboxShowsInboxTodosNewestFirstWithoutArchivedOnes() throws {
        // アーカイブの Todo を、作成日時が Inbox の Todo の間に入るように混ぜる
        try writeFile([
            Todo(title: "古い", createdAt: try date(2026, 11, 22, 9, 0, 0)),
            Todo(
                title: "アーカイブ", createdAt: try date(2026, 11, 23, 9, 0, 0),
                completedAt: try date(2026, 11, 25, 9, 0, 0)),
            Todo(title: "新しい", createdAt: try date(2026, 11, 24, 9, 0, 0)),
        ])

        let todos = TodoListKind.inbox.todos(in: makeStore())

        XCTAssertEqual(todos.map(\.title), ["新しい", "古い"])
    }

    // MARK: - アーカイブの一覧

    func testArchiveShowsArchivedTodosNewestCompletedFirstWithoutInboxOnes() throws {
        try writeFile([
            Todo(
                title: "先に完了", createdAt: try date(2026, 11, 21, 9, 0, 0),
                completedAt: try date(2026, 11, 22, 9, 0, 0)),
            Todo(title: "Inbox", createdAt: try date(2026, 11, 25, 9, 0, 0)),
            Todo(
                title: "あとで完了", createdAt: try date(2026, 11, 20, 9, 0, 0),
                completedAt: try date(2026, 11, 23, 9, 0, 0)),
        ])

        let todos = TodoListKind.archive.todos(in: makeStore())

        XCTAssertEqual(todos.map(\.title), ["あとで完了", "先に完了"])
    }

    // MARK: - 入力欄

    func testInboxShowsNewTodoField() {
        XCTAssertTrue(TodoListKind.inbox.showsNewTodoField)
    }

    func testArchiveHidesNewTodoField() {
        XCTAssertFalse(TodoListKind.archive.showsNewTodoField)
    }

    // MARK: - ヘルパー

    private var fileURL: URL { directory.appendingPathComponent("todos.json") }

    private func makeStore() -> TodoStore {
        TodoStore(persistence: Persistence(directory: directory, saveDelay: 10))
    }

    private func writeFile(_ todos: [Todo]) throws {
        try Persistence.encode(todos).write(to: fileURL)
    }

    private func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int
    ) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        return try XCTUnwrap(
            calendar.date(
                from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)))
    }
}
