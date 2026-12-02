import XCTest

@testable import LocalTodo

/// 複数の選択に対する、完了（Space）と削除（⌘⌫）のテスト。
/// 複数件の操作が、1回の取り消し・やり直しで全件戻る・やり直せることを確かめる。
/// 時間は偽のタイマーを進めて作る。
@MainActor
final class TodoStoreMultiSelectionTests: XCTestCase {
    private var directory: URL!
    private var timer: FakeGraceTimer!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoStoreMultiSelectionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        timer = FakeGraceTimer(start: try date(2026, 11, 26, 12, 0, 0))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 複数件の完了（Issue のケース）

    func testToggleCompletionOfThreeMakesAllPendingAtOnce() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])

        store.toggleCompletion(ids: [a.id, b.id, c.id])

        XCTAssertEqual(Set(store.pendingToggles.keys), [a.id, b.id, c.id])
        XCTAssertTrue([a, b, c].allSatisfy { store.isShownCompleted(id: $0.id) })
        // 確定するまでは、一覧も完了日時も変えない
        XCTAssertEqual(store.inboxTodos.count, 3)
        XCTAssertTrue(store.todos.allSatisfy { $0.completedAt == nil })
    }

    func testPendingOfThreeMovesToArchiveTogetherAfterGraceInterval() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id, c.id])

        timer.advance(by: 2.9)
        XCTAssertEqual(store.inboxTodos.count, 3)
        timer.advance(by: 0.1)

        XCTAssertTrue(store.inboxTodos.isEmpty)
        XCTAssertEqual(Set(store.archivedTodos.map(\.id)), [a.id, b.id, c.id])
        XCTAssertTrue(store.pendingToggles.isEmpty)
    }

    func testToggleCompletionOfThreeUsesOneGraceTimer() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])

        store.toggleCompletion(ids: [a.id, b.id, c.id])

        XCTAssertEqual(timer.activeCount, 1)
    }

    func testToggleCompletionOfThreeAgainClearsAllPending() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id, c.id])

        store.toggleCompletion(ids: [a.id, b.id, c.id])
        timer.advance(by: 10)

        XCTAssertTrue(store.pendingToggles.isEmpty)
        XCTAssertEqual(store.inboxTodos.count, 3)
        XCTAssertFalse(store.canUndo)
    }

    func testToggleCompletionOfArchivedThreeReturnsAllToInbox() throws {
        let completed = try date(2026, 11, 25, 10, 0, 0)
        let (a, b, c) = (
            Todo(title: "A", completedAt: completed), Todo(title: "B", completedAt: completed),
            Todo(title: "C", completedAt: completed)
        )
        let store = try makeStore([a, b, c])

        store.toggleCompletion(ids: [a.id, b.id, c.id])
        timer.advance(by: 3)

        XCTAssertTrue(store.archivedTodos.isEmpty)
        XCTAssertEqual(Set(store.inboxTodos.map(\.id)), [a.id, b.id, c.id])
    }

    // MARK: - 複数件の完了の取り消し・やり直し（Issue のケース）

    func testUndoOfCompletingThreeRestoresAllInOneUndo() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id, c.id])
        timer.advance(by: 3)

        store.undo()

        XCTAssertEqual(Set(store.inboxTodos.map(\.id)), [a.id, b.id, c.id])
        XCTAssertTrue(store.archivedTodos.isEmpty)
        XCTAssertFalse(store.canUndo)
    }

    func testRedoOfCompletingThreeCompletesAllInOneRedo() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id, c.id])
        timer.advance(by: 3)

        store.undo()
        store.redo()

        XCTAssertTrue(store.inboxTodos.isEmpty)
        XCTAssertEqual(Set(store.archivedTodos.map(\.id)), [a.id, b.id, c.id])
        XCTAssertFalse(store.canRedo)
    }

    func testUndoDuringPendingOfThreeCommitsThenUndoesAllThree() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id, c.id])

        store.undo()

        XCTAssertEqual(Set(store.inboxTodos.map(\.id)), [a.id, b.id, c.id])
        XCTAssertTrue(store.pendingToggles.isEmpty)
        XCTAssertEqual(timer.activeCount, 0)
    }

    func testUndoOfCompletingThreeLeavesEarlierEntryAlone() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(id: a.id)
        timer.advance(by: 3)
        store.toggleCompletion(ids: [b.id, c.id])
        timer.advance(by: 3)

        store.undo()

        XCTAssertNotNil(store.todos.first { $0.id == a.id }?.completedAt)
        XCTAssertEqual(Set(store.inboxTodos.map(\.id)), [b.id, c.id])
        XCTAssertTrue(store.canUndo)
    }

    // MARK: - 取り消しのメニュー名（Issue のケース）

    func testUndoNameOfCompletingOneStaysComplete() throws {
        let a = Todo(title: "A")
        let store = try makeStore([a])

        store.toggleCompletion(ids: [a.id])
        timer.advance(by: 3)

        XCTAssertEqual(store.undoActionName, "完了")
    }

    func testUndoNameOfCompletingThreeHasCount() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])

        store.toggleCompletion(ids: [a.id, b.id, c.id])
        timer.advance(by: 3)

        XCTAssertEqual(store.undoActionName, "3件の完了")
    }

    func testUndoNameOfCompletingTwoHasCount() throws {
        let (a, b) = (Todo(title: "A"), Todo(title: "B"))
        let store = try makeStore([a, b])

        store.toggleCompletion(ids: [a.id, b.id])
        timer.advance(by: 3)

        XCTAssertEqual(store.undoActionName, "2件の完了")
    }

    func testRedoNameOfCompletingThreeHasCount() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id, c.id])
        timer.advance(by: 3)

        store.undo()

        XCTAssertEqual(store.redoActionName, "3件の完了")
    }

    func testPendingActionNameOfThreeHasCount() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])

        store.toggleCompletion(ids: [a.id, b.id, c.id])

        XCTAssertEqual(store.pendingActionName, "3件の完了")
    }

    func testPendingActionNameOfOneStaysComplete() throws {
        let a = Todo(title: "A")
        let store = try makeStore([a])

        store.toggleCompletion(ids: [a.id])

        XCTAssertEqual(store.pendingActionName, "完了")
    }

    // MARK: - 複数件の完了（境目）

    func testToggleCompletionWithEmptyIDsDoesNothing() throws {
        let store = try makeStore([Todo(title: "A")])

        store.toggleCompletion(ids: [])

        XCTAssertTrue(store.pendingToggles.isEmpty)
        XCTAssertEqual(timer.activeCount, 0)
        XCTAssertFalse(store.canUndo)
    }

    func testToggleCompletionIgnoresUnknownIDs() throws {
        let a = Todo(title: "A")
        let store = try makeStore([a])

        store.toggleCompletion(ids: [a.id, UUID()])
        timer.advance(by: 3)

        XCTAssertEqual(store.archivedTodos.map(\.id), [a.id])
        XCTAssertEqual(store.undoActionName, "完了")
    }

    func testToggleCompletionOfOnlyUnknownIDsDoesNothing() throws {
        let store = try makeStore([Todo(title: "A")])

        store.toggleCompletion(ids: [UUID(), UUID()])

        XCTAssertTrue(store.pendingToggles.isEmpty)
        XCTAssertEqual(timer.activeCount, 0)
    }

    func testToggleCompletionOfTwoLeavesOthersUntouched() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])

        store.toggleCompletion(ids: [a.id, b.id])
        timer.advance(by: 3)

        XCTAssertEqual(store.inboxTodos.map(\.id), [c.id])
    }

    func testBatchToggleRestartsGraceInterval() throws {
        let (a, b) = (Todo(title: "A"), Todo(title: "B"))
        let store = try makeStore([a, b])
        store.toggleCompletion(id: a.id)
        timer.advance(by: 2)

        store.toggleCompletion(ids: [b.id])
        timer.advance(by: 2)
        XCTAssertTrue(store.archivedTodos.isEmpty)
        timer.advance(by: 1)

        XCTAssertEqual(Set(store.archivedTodos.map(\.id)), [a.id, b.id])
    }

    // MARK: - 複数件の削除（Issue のケース）

    func testDeleteOfThreeRemovesAllThree() throws {
        let (a, b, c, d) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"), Todo(title: "D"))
        let store = try makeStore([a, b, c, d])

        store.delete(ids: [a.id, b.id, c.id])

        XCTAssertEqual(store.todos.map(\.id), [d.id])
    }

    func testUndoOfDeletingThreeRestoresAllInOneUndoAtOriginalPositions() throws {
        // 作成日時が同じなので、並びは配列の順で決まる
        let created = try date(2026, 11, 25, 9, 0, 0)
        let (a, b, c, d, e) = (
            Todo(title: "A", createdAt: created), Todo(title: "B", createdAt: created),
            Todo(title: "C", createdAt: created), Todo(title: "D", createdAt: created),
            Todo(title: "E", createdAt: created)
        )
        let store = try makeStore([a, b, c, d, e])
        let inboxBefore = store.inboxTodos.map(\.id)

        // 離れた3件（B・C・E）を消す
        store.delete(ids: [b.id, c.id, e.id])
        store.undo()

        XCTAssertEqual(store.todos.map(\.id), [a.id, b.id, c.id, d.id, e.id])
        XCTAssertEqual(store.inboxTodos.map(\.id), inboxBefore)
        XCTAssertFalse(store.canUndo)
    }

    func testRedoOfDeletingThreeRemovesAllInOneRedo() throws {
        let (a, b, c, d) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"), Todo(title: "D"))
        let store = try makeStore([a, b, c, d])

        store.delete(ids: [a.id, b.id, c.id])
        store.undo()
        store.redo()

        XCTAssertEqual(store.todos.map(\.id), [d.id])
        XCTAssertFalse(store.canRedo)
    }

    func testUndoNameOfDeletingOneStaysDelete() throws {
        let a = Todo(title: "A")
        let store = try makeStore([a])

        store.delete(ids: [a.id])

        XCTAssertEqual(store.undoActionName, "削除")
    }

    func testUndoNameOfDeletingThreeHasCount() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])

        store.delete(ids: [a.id, b.id, c.id])

        XCTAssertEqual(store.undoActionName, "3件の削除")
    }

    // MARK: - 複数件の削除（境目）

    func testDeleteWithEmptyIDsRegistersNothing() throws {
        let store = try makeStore([Todo(title: "A")])

        store.delete(ids: [])

        XCTAssertFalse(store.canUndo)
        XCTAssertEqual(store.todos.count, 1)
    }

    func testDeleteOfOnlyUnknownIDsRegistersNothing() throws {
        let store = try makeStore([Todo(title: "A")])

        store.delete(ids: [UUID(), UUID()])

        XCTAssertFalse(store.canUndo)
        XCTAssertEqual(store.todos.count, 1)
    }

    func testDeleteIgnoresUnknownIDAndStaysOneUndoEntry() throws {
        let (a, b) = (Todo(title: "A"), Todo(title: "B"))
        let store = try makeStore([a, b])

        store.delete(ids: [a.id, UUID(), b.id])
        store.undo()

        XCTAssertEqual(store.todos.map(\.id), [a.id, b.id])
        XCTAssertFalse(store.canUndo)
    }

    func testDeletingTwoBatchesTakesTwoUndos() throws {
        let (a, b, c, d) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"), Todo(title: "D"))
        let store = try makeStore([a, b, c, d])
        store.delete(ids: [a.id, b.id])
        store.delete(ids: [c.id, d.id])

        store.undo()

        XCTAssertEqual(store.todos.map(\.id), [c.id, d.id])
    }

    func testDeleteOfPendingTodosRemovesThemFromPending() throws {
        let (a, b, c) = (Todo(title: "A"), Todo(title: "B"), Todo(title: "C"))
        let store = try makeStore([a, b, c])
        store.toggleCompletion(ids: [a.id, b.id])

        store.delete(ids: [a.id, b.id])
        timer.advance(by: 10)

        XCTAssertTrue(store.pendingToggles.isEmpty)
        XCTAssertEqual(store.todos.map(\.id), [c.id])
    }

    func testUndoOfDeletingPendingTodosBringsThemBackNotCompleted() throws {
        let (a, b) = (Todo(title: "A"), Todo(title: "B"))
        let store = try makeStore([a, b])
        store.toggleCompletion(ids: [a.id, b.id])
        store.delete(ids: [a.id, b.id])

        store.undo()
        timer.advance(by: 10)

        XCTAssertEqual(store.todos.map(\.id), [a.id, b.id])
        XCTAssertTrue(store.todos.allSatisfy { $0.completedAt == nil })
    }

    func testDeleteOfArchivedTodosKeepsCompletedAtOnUndo() throws {
        let completed = try date(2026, 11, 25, 10, 0, 0)
        let a = Todo(title: "A", createdAt: try date(2026, 11, 24, 9, 0, 0), completedAt: completed)
        let b = Todo(title: "B", createdAt: try date(2026, 11, 24, 9, 0, 0), completedAt: completed)
        let store = try makeStore([a, b])

        store.delete(ids: [a.id, b.id])
        store.undo()

        XCTAssertEqual(store.todos, [a, b])
    }

    // MARK: - ヘルパー

    private var fileURL: URL {
        directory.appendingPathComponent("todos.json")
    }

    private func makeStore(_ todos: [Todo]) throws -> TodoStore {
        try Persistence.encode(todos).write(to: fileURL)
        return TodoStore(
            persistence: Persistence(directory: directory, saveDelay: 10),
            now: { [timer] in timer?.now ?? .now },
            scheduleTimer: { [timer] delay, action in
                timer?.schedule(after: delay, action) ?? {}
            })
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

/// 時間を進めたら動く偽のタイマー。`now` も同じ時間で進む。
@MainActor
private final class FakeGraceTimer {
    private struct Entry {
        let id: Int
        let fireAt: TimeInterval
        let action: () -> Void
    }

    private let start: Date
    private var elapsed: TimeInterval = 0
    private var entries: [Entry] = []
    private var nextID = 0

    init(start: Date) {
        self.start = start
    }

    var now: Date {
        start.addingTimeInterval(elapsed)
    }

    /// 予約されていて、まだ動いても取り消されてもいないものの数。
    var activeCount: Int {
        entries.count
    }

    func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) -> () -> Void {
        let id = nextID
        nextID += 1
        entries.append(Entry(id: id, fireAt: elapsed + delay, action: action))
        return { [weak self] in
            MainActor.assumeIsolated {
                self?.entries.removeAll { $0.id == id }
            }
        }
    }

    /// 時間を進め、期限が来たものを早い順に動かす。
    func advance(by seconds: TimeInterval) {
        let target = elapsed + seconds
        while let next = entries.filter({ $0.fireAt <= target + 1e-9 }).min(by: { $0.fireAt < $1.fireAt }) {
            elapsed = max(elapsed, next.fireAt)
            entries.removeAll { $0.id == next.id }
            next.action()
        }
        elapsed = target
    }
}
