import XCTest

@testable import LocalTodo

/// 期限切れバッジの件数のテスト。
/// 「今日」は 2026/11/26（木）12:00 の Asia/Tokyo。
@MainActor
final class OverdueBadgeTests: XCTestCase {
    private var directory: URL!
    private var calendar: Calendar!
    private var now: Date!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OverdueBadgeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        self.calendar = calendar
        now = try date(2026, 11, 26, 12, 0)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Issue のケース

    func testCountIsZeroWithNoTodos() throws {
        let store = try makeStore([])

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testCountIsZeroWhenNothingIsOverdue() throws {
        let store = try makeStore([try todo(due: (2026, 11, 26)), try todo(due: (2026, 11, 27))])

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testYesterdayIsCounted() throws {
        let store = try makeStore([try todo(due: (2026, 11, 25))])

        XCTAssertEqual(store.overdueCount(now: now), 1)
    }

    func testTodayIsNotCounted() throws {
        let store = try makeStore([try todo(due: (2026, 11, 26))])

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testTodoWithoutDueDateIsNotCounted() throws {
        let store = try makeStore([try todo(due: nil)])

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testArchivedTodoIsNotCounted() throws {
        let store = try makeStore([try todo(due: (2026, 11, 25), completed: true)])

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testPendingTodoIsNotCounted() throws {
        let target = try todo(due: (2026, 11, 25))
        let store = try makeStore([target])

        store.toggleCompletion(id: target.id)

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testCountIsNotAffectedByFilter() throws {
        // フィルタを受け取る口はない。Inbox の全件から数えるので、絞り込みの結果と件数は一致しなくてよい
        let milk = try todo(title: "牛乳", due: (2026, 11, 25))
        let egg = try todo(title: "卵", due: (2026, 11, 20))
        let store = try makeStore([milk, egg])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), now: now)

        XCTAssertEqual(shown.count, 1)
        XCTAssertEqual(store.overdueCount(now: now), 2)
    }

    // MARK: - 足したケース

    func testOnlyOverdueTodosAreCountedAmongMixed() throws {
        let store = try makeStore([
            try todo(due: (2026, 11, 25)),
            try todo(due: (2020, 1, 1)),
            try todo(due: (2026, 11, 26)),
            try todo(due: nil),
            try todo(due: (2026, 11, 24), completed: true),
        ])

        XCTAssertEqual(store.overdueCount(now: now), 2)
    }

    func testBecomesOverdueAtMidnightExactly() throws {
        let store = try makeStore([try todo(due: (2026, 11, 26))])

        XCTAssertEqual(store.overdueCount(now: try date(2026, 11, 26, 23, 59)), 0)
        XCTAssertEqual(store.overdueCount(now: try date(2026, 11, 27, 0, 0)), 1)
    }

    func testUncheckingPendingTodoCountsItAgain() throws {
        let target = try todo(due: (2026, 11, 25))
        let store = try makeStore([target])

        store.toggleCompletion(id: target.id)
        store.toggleCompletion(id: target.id)

        XCTAssertEqual(store.overdueCount(now: now), 1)
    }

    func testPendingRestoreInArchiveIsNotCounted() throws {
        // アーカイブで戻すチェックを入れても、確定するまでは Inbox の Todo ではない
        let target = try todo(due: (2026, 11, 25), completed: true)
        let store = try makeStore([target])

        store.toggleCompletion(id: target.id)

        XCTAssertEqual(store.overdueCount(now: now), 0)
    }

    func testOnlyPendingOneIsExcludedAmongOverdue() throws {
        let pending = try todo(due: (2026, 11, 25))
        let other = try todo(due: (2026, 11, 24))
        let store = try makeStore([pending, other])

        store.toggleCompletion(id: pending.id)

        XCTAssertEqual(store.overdueCount(now: now), 1)
    }

    // MARK: - ヘルパー

    private func todo(
        title: String = "Todo",
        due: (Int, Int, Int)? = nil,
        completed: Bool = false
    ) throws -> Todo {
        let dueDate = try due.map { CalendarDay(try date($0.0, $0.1, $0.2, 9, 0), calendar: calendar) }
        return Todo(
            title: title,
            dueDate: dueDate,
            createdAt: try date(2026, 11, 20, 9, 0),
            completedAt: completed ? try date(2026, 11, 25, 10, 0) : nil)
    }

    private func makeStore(_ todos: [Todo]) throws -> TodoStore {
        let fileURL = directory.appendingPathComponent("todos.json")
        try Persistence.encode(todos).write(to: fileURL)
        let fixedNow = try XCTUnwrap(now)
        return TodoStore(
            persistence: Persistence(directory: directory, saveDelay: 10),
            now: { fixedNow },
            calendar: calendar,
            scheduleTimer: { _, _ in {} })
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }
}
