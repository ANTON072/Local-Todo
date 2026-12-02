import XCTest

@testable import LocalTodo

/// アーカイブの完全削除のテスト。完全削除は取り消しの履歴に載せない。
/// 時間は偽のタイマーを進めて作る。
@MainActor
final class TodoStorePermanentDeleteTests: XCTestCase {
    private var directory: URL!
    private var timer: FakeGraceTimer!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoStorePermanentDeleteTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        timer = FakeGraceTimer(start: try date(2026, 11, 26, 12, 0, 0))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 消せる（Issue のケース）

    func testPermanentlyDeleteRemovesOneArchivedTodo() throws {
        let done = try archived("済1")
        let other = try archived("済2")
        let store = try makeStore([done, other])

        store.permanentlyDelete(ids: [done.id])

        XCTAssertEqual(store.todos.map(\.id), [other.id])
        XCTAssertEqual(store.archivedTodos.map(\.id), [other.id])
    }

    func testPermanentlyDeleteRemovesSeveralArchivedTodos() throws {
        let a = try archived("済1")
        let b = try archived("済2")
        let c = try archived("済3")
        let store = try makeStore([a, b, c])

        store.permanentlyDelete(ids: [a.id, c.id])

        XCTAssertEqual(store.todos.map(\.id), [b.id])
    }

    func testPermanentlyDeleteIsSavedToFile() throws {
        let a = try archived("済1")
        let b = try archived("済2")
        let store = try makeStore([a, b])

        store.permanentlyDelete(ids: [a.id])
        store.saveNow()

        let saved = try Persistence.decode(Data(contentsOf: fileURL))
        XCTAssertEqual(saved.map(\.id), [b.id])
    }

    func testPermanentlyDeleteDoesNotRemoveInboxTodo() throws {
        let inbox = Todo(title: "Inbox")
        let done = try archived("済み")
        let store = try makeStore([inbox, done])

        store.permanentlyDelete(ids: [inbox.id])

        XCTAssertEqual(store.todos.map(\.id), [inbox.id, done.id])
    }

    func testPermanentlyDeleteWithUnknownIDChangesNothing() throws {
        let done = try archived("済み")
        let store = try makeStore([done])

        store.permanentlyDelete(ids: [UUID()])

        XCTAssertEqual(store.todos.map(\.id), [done.id])
    }

    func testPermanentlyDeleteWithEmptyIDsChangesNothing() throws {
        let done = try archived("済み")
        let store = try makeStore([done])

        store.permanentlyDelete(ids: [] as [Todo.ID])

        XCTAssertEqual(store.todos.map(\.id), [done.id])
    }

    // MARK: - 消せる（境目）

    func testPermanentlyDeleteWithInboxAndArchivedIDsRemovesOnlyArchived() throws {
        let inbox = Todo(title: "Inbox")
        let done = try archived("済み")
        let store = try makeStore([inbox, done])

        store.permanentlyDelete(ids: [inbox.id, done.id, UUID()])

        XCTAssertEqual(store.todos.map(\.id), [inbox.id])
    }

    func testPermanentlyDeleteOfAllArchivedLeavesArchiveEmptyAndInboxIntact() throws {
        let inbox = Todo(title: "Inbox")
        let a = try archived("済1")
        let b = try archived("済2")
        let store = try makeStore([a, inbox, b])

        store.permanentlyDelete(ids: [a.id, b.id])

        XCTAssertTrue(store.archivedTodos.isEmpty)
        XCTAssertEqual(store.inboxTodos.map(\.id), [inbox.id])
    }

    func testPermanentlyDeleteWithDuplicatedIDsRemovesOnce() throws {
        let a = try archived("済1")
        let b = try archived("済2")
        let store = try makeStore([a, b])

        store.permanentlyDelete(ids: [a.id, a.id])

        XCTAssertEqual(store.todos.map(\.id), [b.id])
    }

    // MARK: - 取り消しの履歴に載らない（Issue のケース）

    func testPermanentlyDeleteLeavesUndoNameUnchanged() throws {
        let done = try archived("済み")
        let store = try makeStore([done])
        store.add(title: "A")
        XCTAssertEqual(store.undoActionName, "追加")

        store.permanentlyDelete(ids: [done.id])

        XCTAssertTrue(store.canUndo)
        XCTAssertEqual(store.undoActionName, "追加")
    }

    func testPermanentlyDeleteWithNoHistoryLeavesNothingToUndo() throws {
        let done = try archived("済み")
        let store = try makeStore([done])

        store.permanentlyDelete(ids: [done.id])

        XCTAssertFalse(store.canUndo)
    }

    func testPermanentlyDeleteKeepsRedoHistory() throws {
        let done = try archived("済み")
        let store = try makeStore([done])
        store.add(title: "A")
        store.undo()
        XCTAssertTrue(store.canRedo)

        store.permanentlyDelete(ids: [done.id])

        XCTAssertTrue(store.canRedo)
        XCTAssertEqual(store.redoActionName, "追加")
    }

    // MARK: - 完全削除のあとの ⌘Z（Issue のケース）

    func testUndoAfterPermanentDeleteSkipsOldOperationOnThatTodoAndDoesNotRestoreIt() throws {
        let todo = Todo(title: "A")
        let store = try makeStore([todo])
        store.toggleCompletion(id: todo.id)
        timer.advance(by: 3)
        XCTAssertEqual(store.undoActionName, "完了")
        store.permanentlyDelete(ids: [todo.id])

        store.undo()

        XCTAssertTrue(store.todos.isEmpty)
    }

    func testUndoAfterPermanentDeleteDoesNotAffectOtherTodos() throws {
        let a = Todo(title: "A")
        let b = Todo(title: "B")
        let store = try makeStore([a, b])
        store.commitTitle(id: b.id, text: "B 改")
        store.toggleCompletion(id: a.id)
        timer.advance(by: 3)
        store.permanentlyDelete(ids: [a.id])

        // 1回目：A の完了の取り消しは飛ばす。B のタイトルはそのまま
        store.undo()

        XCTAssertEqual(store.todos.map(\.title), ["B 改"])
    }

    func testUndoAfterPermanentDeleteConsumesOneStepOfHistory() throws {
        let a = Todo(title: "A")
        let b = Todo(title: "B")
        let store = try makeStore([a, b])
        store.commitTitle(id: b.id, text: "B 改")
        store.toggleCompletion(id: a.id)
        timer.advance(by: 3)
        store.permanentlyDelete(ids: [a.id])

        store.undo()
        // 2回目で、はじめて B のタイトルの編集が戻る
        store.undo()

        XCTAssertEqual(store.todos.map(\.title), ["B"])
        XCTAssertFalse(store.canUndo)
    }

    func testRedoAfterSkippedUndoDoesNotRestoreDeletedTodo() throws {
        let todo = Todo(title: "A")
        let store = try makeStore([todo])
        store.toggleCompletion(id: todo.id)
        timer.advance(by: 3)
        store.permanentlyDelete(ids: [todo.id])

        store.undo()
        store.redo()

        XCTAssertTrue(store.todos.isEmpty)
    }

    // MARK: - 保留中（Issue のケース）

    func testPermanentlyDeletingPendingArchivedTodoRemovesItFromPending() throws {
        let done = try archived("済み")
        let store = try makeStore([done])
        store.toggleCompletion(id: done.id)
        XCTAssertNotNil(store.pendingToggles[done.id])

        store.permanentlyDelete(ids: [done.id])

        XCTAssertNil(store.pendingToggles[done.id])
        XCTAssertTrue(store.todos.isEmpty)
    }

    func testPermanentlyDeletedPendingTodoDoesNotComeBackAfterGrace() throws {
        let done = try archived("済み")
        let store = try makeStore([done])
        store.toggleCompletion(id: done.id)
        store.permanentlyDelete(ids: [done.id])

        timer.advance(by: 10)

        XCTAssertTrue(store.todos.isEmpty)
        XCTAssertTrue(store.inboxTodos.isEmpty)
        XCTAssertTrue(store.archivedTodos.isEmpty)
        XCTAssertFalse(store.canUndo)
    }

    func testPermanentlyDeletingPendingTodoKeepsOtherPendingTodo() throws {
        let a = try archived("済1")
        let b = try archived("済2")
        let store = try makeStore([a, b])
        store.toggleCompletion(id: a.id)
        store.toggleCompletion(id: b.id)

        store.permanentlyDelete(ids: [a.id])
        timer.advance(by: 3)

        // 残った B は、いつもどおり確定して Inbox に戻る
        XCTAssertEqual(store.inboxTodos.map(\.id), [b.id])
        XCTAssertNil(store.todos.first?.completedAt)
    }

    // MARK: - Inbox の右クリックと同じ決まりでの削除

    func testDeleteOfRightClickTargetsInsideSelectionIsOneUndo() throws {
        let a = Todo(title: "A")
        let b = Todo(title: "B")
        let c = Todo(title: "C")
        let store = try makeStore([a, b, c])
        let selection = TodoSelection([a.id, b.id])

        store.delete(ids: selection.contextMenuTargets(rightClicked: a.id))
        XCTAssertEqual(store.todos.map(\.id), [c.id])
        store.undo()

        XCTAssertEqual(store.todos.map(\.id), [a.id, b.id, c.id])
    }

    // MARK: - ヘルパー

    private var fileURL: URL {
        directory.appendingPathComponent("todos.json")
    }

    /// 保存で細かい桁が落ちても比べられるよう、整数秒の日時にする。
    private func archived(_ title: String) throws -> Todo {
        Todo(
            title: title, createdAt: try date(2026, 11, 25, 9, 0, 0), completedAt: try date(2026, 11, 25, 10, 0, 0))
    }

    /// Codex の指摘：追加 → 完了 → 完全削除のあと、取り消し2回・やり直し2回で、完全削除した Todo が復活した。
    /// 取り消しで飛ばした操作を、やり直しの側に積み直していたため。
    func testPermanentlyDeletedTodoIsNotRevivedByUndoRedoOfItsAdd() throws {
        let store = try makeStore([])
        let added = try XCTUnwrap(store.add(title: "X"))
        store.toggleCompletion(id: added.id)
        timer.advance(by: 3)
        store.permanentlyDelete(ids: [added.id])

        store.undo()
        store.undo()
        store.redo()
        store.redo()

        XCTAssertFalse(store.todos.contains { $0.id == added.id })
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
