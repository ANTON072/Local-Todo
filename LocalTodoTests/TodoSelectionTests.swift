import XCTest

@testable import LocalTodo

/// 複数の選択のロジックのテスト。キーやクリックの受け取りはビューの仕事で、ここでは
/// 「見えている行の並び」を渡したときに選択がどう変わるかだけを確かめる。
/// 見えている行は、畳んだ見出しの中の行を含まない並びで渡す。
@MainActor
final class TodoSelectionTests: XCTestCase {
    private var directory: URL!
    private var calendar: Calendar!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoSelectionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        self.calendar = calendar
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let a = UUID()
    private let b = UUID()
    private let c = UUID()
    private let d = UUID()
    private let e = UUID()

    private var rows: [Todo.ID] { [a, b, c, d, e] }

    // MARK: - 件数

    func testNewSelectionIsEmpty() {
        XCTAssertTrue(TodoSelection().ids.isEmpty)
    }

    func testClearEmptiesSelection() {
        var selection = TodoSelection([a, b])

        selection.clear()

        XCTAssertTrue(selection.ids.isEmpty)
    }

    // MARK: - ⌘A

    func testSelectAllSelectsEveryVisibleRow() {
        var selection = TodoSelection()

        selection.selectAll(in: rows)

        XCTAssertEqual(selection.ids, Set(rows))
    }

    func testSelectAllExcludesRowsHiddenByCollapsedHeading() {
        var selection = TodoSelection()

        selection.selectAll(in: [a, d, e])

        XCTAssertEqual(selection.ids, [a, d, e])
    }

    func testSelectAllReplacesSelectionOutsideVisibleRows() {
        // 畳んだ見出しの行 b が選択に残っていても、全選択は見えている行だけにする
        var selection = TodoSelection([b])

        selection.selectAll(in: [a, d, e])

        XCTAssertEqual(selection.ids, [a, d, e])
    }

    func testSelectAllWithNoRowsSelectsNothing() {
        var selection = TodoSelection([a])

        selection.selectAll(in: [])

        XCTAssertTrue(selection.ids.isEmpty)
    }

    func testSelectAllOnSingleRowSelectsIt() {
        var selection = TodoSelection()

        selection.selectAll(in: [c])

        XCTAssertEqual(selection.ids, [c])
    }

    // MARK: - 見出しを畳んだとき・行が消えたとき

    func testRetainVisibleDropsOnlyRowsNoLongerVisible() {
        var selection = TodoSelection([a, b, d])

        // b が畳んだ見出しに入った
        selection.retainVisible([a, d, e])

        XCTAssertEqual(selection.ids, [a, d])
    }

    func testRetainVisibleKeepsSelectionWhenAllStillVisible() {
        var selection = TodoSelection([a, b])

        selection.retainVisible(rows)

        XCTAssertEqual(selection.ids, [a, b])
    }

    func testRetainVisibleEmptiesSelectionWhenNoneVisible() {
        var selection = TodoSelection([b, c])

        selection.retainVisible([a, d, e])

        XCTAssertTrue(selection.ids.isEmpty)
    }

    func testRetainVisibleOnEmptySelectionStaysEmpty() {
        var selection = TodoSelection()

        selection.retainVisible(rows)

        XCTAssertTrue(selection.ids.isEmpty)
    }

    func testCollapsingHeadingDropsOnlyRowsInsideItFromSelection() throws {
        let overdue = Todo(title: "切れ", dueDate: day(2026, 11, 20))
        let today1 = Todo(title: "今日1", dueDate: day(2026, 11, 26))
        let today2 = Todo(title: "今日2", dueDate: day(2026, 11, 26))
        let none = Todo(title: "なし")
        let store = try makeStore([overdue, today1, today2, none])
        var selection = TodoSelection([overdue.id, today1.id, today2.id, none.id])

        let visible = TodoListKind.inbox.visibleTodoIDs(
            in: store, order: .dueDate, collapsedHeadings: [.today], now: now)
        selection.retainVisible(visible)

        XCTAssertEqual(selection.ids, [overdue.id, none.id])
    }

    // MARK: - 見えている行（畳んだ見出し）

    func testVisibleRowsExcludeCollapsedHeadingRows() throws {
        let overdue = Todo(title: "切れ", dueDate: day(2026, 11, 20))
        let today = Todo(title: "今日", dueDate: day(2026, 11, 26))
        let later = Todo(title: "明日以降", dueDate: day(2026, 11, 30))
        let none = Todo(title: "なし")
        let store = try makeStore([overdue, today, later, none])

        let visible = TodoListKind.inbox.visibleTodoIDs(
            in: store, order: .dueDate, collapsedHeadings: [.today, .noDueDate], now: now)

        XCTAssertEqual(visible, [overdue.id, later.id])
    }

    func testVisibleRowsKeepDisplayOrderWhenNothingCollapsed() throws {
        let today = Todo(title: "今日", dueDate: day(2026, 11, 26))
        let overdue = Todo(title: "切れ", dueDate: day(2026, 11, 20))
        let none = Todo(title: "なし")
        let store = try makeStore([today, overdue, none])

        let visible = TodoListKind.inbox.visibleTodoIDs(
            in: store, order: .dueDate, collapsedHeadings: [], now: now)

        XCTAssertEqual(visible, [overdue.id, today.id, none.id])
    }

    func testVisibleRowsIsEmptyWhenEveryHeadingIsCollapsed() throws {
        let today = Todo(title: "今日", dueDate: day(2026, 11, 26))
        let none = Todo(title: "なし")
        let store = try makeStore([today, none])

        let visible = TodoListKind.inbox.visibleTodoIDs(
            in: store, order: .dueDate, collapsedHeadings: Set(DueHeading.allCases), now: now)

        XCTAssertTrue(visible.isEmpty)
    }

    func testVisibleRowsIgnoreCollapsedHeadingsInCreatedAtOrder() throws {
        // 作成日順には見出しがないので、畳んだ見出しは関係なく全行が見える
        let today = Todo(title: "今日", dueDate: day(2026, 11, 26), createdAt: now)
        let none = Todo(title: "なし", createdAt: now.addingTimeInterval(-60))
        let store = try makeStore([today, none])

        let visible = TodoListKind.inbox.visibleTodoIDs(
            in: store, order: .createdAt, collapsedHeadings: [.today, .noDueDate], now: now)

        XCTAssertEqual(visible, [today.id, none.id])
    }

    func testVisibleRowsOfArchiveIgnoreCollapsedHeadings() throws {
        let done1 = Todo(title: "済1", completedAt: now.addingTimeInterval(-60))
        let done2 = Todo(title: "済2", dueDate: day(2026, 11, 26), completedAt: now.addingTimeInterval(-120))
        let inbox = Todo(title: "Inbox")
        let store = try makeStore([done1, done2, inbox])

        let visible = TodoListKind.archive.visibleTodoIDs(
            in: store, order: .dueDate, collapsedHeadings: [.today, .noDueDate], now: now)

        XCTAssertEqual(visible, [done1.id, done2.id])
    }

    func testSelectAllOnInboxWithCollapsedHeadingSelectsOnlyVisibleRows() throws {
        let overdue = Todo(title: "切れ", dueDate: day(2026, 11, 20))
        let today = Todo(title: "今日", dueDate: day(2026, 11, 26))
        let none = Todo(title: "なし")
        let store = try makeStore([overdue, today, none])
        var selection = TodoSelection()

        selection.selectAll(
            in: TodoListKind.inbox.visibleTodoIDs(
                in: store, order: .dueDate, collapsedHeadings: [.today], now: now))

        XCTAssertEqual(selection.ids, [overdue.id, none.id])
    }

    // MARK: - 保留中のあいだ残り、動いたら空になる

    func testSelectionStaysWhilePendingThenEmptiesAfterMovingToArchive() throws {
        let timer = FakeTimer()
        let (x, y) = (Todo(title: "X"), Todo(title: "Y"))
        let store = try makeStore([x, y], timer: timer)
        var selection = TodoSelection([x.id, y.id])

        store.toggleCompletion(ids: Array(selection.ids))
        selection.retainVisible(
            TodoListKind.inbox.visibleTodoIDs(in: store, order: .dueDate, collapsedHeadings: [], now: now))
        XCTAssertEqual(selection.ids, [x.id, y.id])

        timer.fire()
        selection.retainVisible(
            TodoListKind.inbox.visibleTodoIDs(in: store, order: .dueDate, collapsedHeadings: [], now: now))
        XCTAssertTrue(selection.ids.isEmpty)
    }

    // MARK: - 詳細ペインに出す Todo

    func testDetailTodoIDIsNilWithNoSelection() {
        XCTAssertNil(TodoSelection().detailTodoID)
    }

    func testDetailTodoIDIsTheOneSelectedTodo() {
        XCTAssertEqual(TodoSelection([b]).detailTodoID, b)
    }

    func testDetailTodoIDIsNilWithTwoSelected() {
        XCTAssertNil(TodoSelection([a, b]).detailTodoID)
    }

    func testDetailTodoIDIsNilWithManySelected() {
        XCTAssertNil(TodoSelection([a, b, c, d, e]).detailTodoID)
    }

    // MARK: - ⌘O の可否

    func testOpenTitleLinkIsAvailableForOneSelectedTodoWithLink() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a"))
        let todo = Todo(title: "リンクあり", titleURL: url)
        let store = try makeStore([todo])

        XCTAssertEqual(TodoSelection([todo.id]).openableTitleURL(in: store), url)
    }

    func testOpenTitleLinkIsUnavailableForOneSelectedTodoWithoutLink() throws {
        let todo = Todo(title: "リンクなし")
        let store = try makeStore([todo])

        XCTAssertNil(TodoSelection([todo.id]).openableTitleURL(in: store))
    }

    func testOpenTitleLinkIsUnavailableWithNoSelection() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a"))
        let store = try makeStore([Todo(title: "リンクあり", titleURL: url)])

        XCTAssertNil(TodoSelection().openableTitleURL(in: store))
    }

    func testOpenTitleLinkIsUnavailableWithTwoSelectedEvenIfBothHaveLinks() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a"))
        let first = Todo(title: "A", titleURL: url)
        let second = Todo(title: "B", titleURL: url)
        let store = try makeStore([first, second])

        XCTAssertNil(TodoSelection([first.id, second.id]).openableTitleURL(in: store))
    }

    func testOpenTitleLinkIsUnavailableWithTwoSelectedWhenOnlyOneHasLink() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a"))
        let linked = Todo(title: "A", titleURL: url)
        let plain = Todo(title: "B")
        let store = try makeStore([linked, plain])

        XCTAssertNil(TodoSelection([linked.id, plain.id]).openableTitleURL(in: store))
    }

    func testOpenTitleLinkIsUnavailableForNonWebScheme() throws {
        let url = try XCTUnwrap(URL(string: "file:///etc/hosts"))
        let todo = Todo(title: "ファイル", titleURL: url)
        let store = try makeStore([todo])

        XCTAssertNil(TodoSelection([todo.id]).openableTitleURL(in: store))
    }

    func testOpenTitleLinkIsUnavailableForUnknownID() throws {
        let store = try makeStore([Todo(title: "A")])

        XCTAssertNil(TodoSelection([UUID()]).openableTitleURL(in: store))
    }

    func testOpenTitleLinkWorksForArchivedTodo() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/done"))
        let todo = Todo(title: "済み", titleURL: url, completedAt: now)
        let store = try makeStore([todo])

        XCTAssertEqual(TodoSelection([todo.id]).openableTitleURL(in: store), url)
    }

    // MARK: - ⌘N（アーカイブでは Inbox に切り替える）

    func testNewTodoInArchiveSwitchesToInboxAndClearsSelection() {
        var state = ListState(kind: .archive, selection: TodoSelection([a, b]))

        state.beginNewTodo()

        XCTAssertEqual(state.kind, .inbox)
        XCTAssertTrue(state.selection.ids.isEmpty)
    }

    func testNewTodoInArchiveClearsSingleSelectionToo() {
        var state = ListState(kind: .archive, selection: TodoSelection([a]))

        state.beginNewTodo()

        XCTAssertEqual(state.kind, .inbox)
        XCTAssertNil(state.selection.detailTodoID)
    }

    func testNewTodoInInboxKeepsSelection() {
        var state = ListState(kind: .inbox, selection: TodoSelection([a, b]))

        state.beginNewTodo()

        XCTAssertEqual(state.kind, .inbox)
        XCTAssertEqual(state.selection.ids, [a, b])
    }

    func testNewTodoInArchiveWithEmptySelectionSwitchesToInbox() {
        var state = ListState(kind: .archive, selection: TodoSelection())

        state.beginNewTodo()

        XCTAssertEqual(state.kind, .inbox)
    }

    // MARK: - ⌘1／⌘2

    func testSwitchingToArchiveFromInboxClearsSelection() {
        var state = ListState(kind: .inbox, selection: TodoSelection([a, b]))

        state.switchTo(.archive)

        XCTAssertEqual(state.kind, .archive)
        XCTAssertTrue(state.selection.ids.isEmpty)
    }

    func testSwitchingToInboxFromArchiveClearsSelection() {
        var state = ListState(kind: .archive, selection: TodoSelection([a]))

        state.switchTo(.inbox)

        XCTAssertEqual(state.kind, .inbox)
        XCTAssertTrue(state.selection.ids.isEmpty)
    }

    func testSwitchingToSameListKeepsSelection() {
        var state = ListState(kind: .inbox, selection: TodoSelection([a, b]))

        state.switchTo(.inbox)

        XCTAssertEqual(state.selection.ids, [a, b])
    }

    // MARK: - ヘルパー

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 12)) ?? .now
    }

    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> CalendarDay {
        CalendarDay(
            calendar.date(from: DateComponents(year: year, month: month, day: dayOfMonth, hour: 12)) ?? .now,
            calendar: calendar)
    }

    private func makeStore(_ todos: [Todo], timer: FakeTimer? = nil) throws -> TodoStore {
        try Persistence.encode(todos).write(to: directory.appendingPathComponent("todos.json"))
        let now = self.now
        return TodoStore(
            persistence: Persistence(directory: directory, saveDelay: 10),
            now: { now },
            calendar: calendar,
            scheduleTimer: { delay, action in
                timer?.schedule(action) ?? {}
            })
    }
}

/// 予約された処理を、`fire()` で動かす偽のタイマー。
@MainActor
private final class FakeTimer {
    private var actions: [() -> Void] = []

    func schedule(_ action: @escaping () -> Void) -> () -> Void {
        actions = [action]
        return { [weak self] in
            MainActor.assumeIsolated { self?.actions = [] }
        }
    }

    func fire() {
        let pending = actions
        actions = []
        for action in pending { action() }
    }
}
