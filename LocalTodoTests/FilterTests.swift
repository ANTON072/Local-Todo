import XCTest

@testable import LocalTodo

/// フィルタ（期限の範囲とキーワード）のテスト。
/// 「今日」は 2026/11/26（木）12:00 の Asia/Tokyo。今週は日曜 11/22 から土曜 11/28 まで。
@MainActor
final class FilterTests: XCTestCase {
    private var directory: URL!
    private var calendar: Calendar!
    private var now: Date!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FilterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        self.calendar = calendar
        now = try date(2026, 11, 26, 12, 0)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 期限の範囲：1つずつ（Issue のケース）

    func testOverdueRangeMatchesYesterdayAndEarlier() throws {
        let filter = TodoFilter(dueRanges: [.overdue])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 25))))
        XCTAssertTrue(matches(filter, try todo(due: (2020, 1, 1))))
    }

    func testOverdueRangeDoesNotMatchTodayTomorrowOrNoDueDate() throws {
        let filter = TodoFilter(dueRanges: [.overdue])

        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 27))))
        XCTAssertFalse(matches(filter, try todo(due: nil)))
    }

    func testTodayRangeMatchesOnlyToday() throws {
        let filter = TodoFilter(dueRanges: [.today])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 25))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 27))))
        XCTAssertFalse(matches(filter, try todo(due: nil)))
    }

    func testNoDueDateRangeMatchesOnlyTodosWithoutDueDate() throws {
        let filter = TodoFilter(dueRanges: [.noDueDate])

        XCTAssertTrue(matches(filter, try todo(due: nil)))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 25))))
    }

    // MARK: - 今週の境界（今日を含む週の日曜から土曜まで）

    func testThisWeekIncludesSunday() throws {
        XCTAssertTrue(matches(TodoFilter(dueRanges: [.thisWeek]), try todo(due: (2026, 11, 22))))
    }

    func testThisWeekIncludesSaturday() throws {
        XCTAssertTrue(matches(TodoFilter(dueRanges: [.thisWeek]), try todo(due: (2026, 11, 28))))
    }

    func testThisWeekIncludesTodayAndPastDaysOfTheWeek() throws {
        let filter = TodoFilter(dueRanges: [.thisWeek])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 25))))
    }

    func testThisWeekExcludesPreviousSaturdayAndNextSunday() throws {
        let filter = TodoFilter(dueRanges: [.thisWeek])

        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 21))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 29))))
    }

    func testThisWeekExcludesNoDueDate() throws {
        XCTAssertFalse(matches(TodoFilter(dueRanges: [.thisWeek]), try todo(due: nil)))
    }

    /// 日曜が週の始まり。日曜に今週が切り替わる。
    func testThisWeekOnSundayStartsThatDay() throws {
        let filter = TodoFilter(dueRanges: [.thisWeek])
        let sunday = try date(2026, 11, 29, 12, 0)

        XCTAssertTrue(filter.matches(try todo(due: (2026, 11, 29)), now: sunday, calendar: calendar))
        XCTAssertTrue(filter.matches(try todo(due: (2026, 12, 5)), now: sunday, calendar: calendar))
        XCTAssertFalse(filter.matches(try todo(due: (2026, 11, 28)), now: sunday, calendar: calendar))
    }

    /// 土曜が週の終わり。今日が土曜でも、その週の日曜から土曜までが今週になる。
    func testThisWeekOnSaturdayCoversWholeWeek() throws {
        let filter = TodoFilter(dueRanges: [.thisWeek])
        let saturday = try date(2026, 11, 28, 12, 0)

        XCTAssertTrue(filter.matches(try todo(due: (2026, 11, 22)), now: saturday, calendar: calendar))
        XCTAssertTrue(filter.matches(try todo(due: (2026, 11, 28)), now: saturday, calendar: calendar))
        XCTAssertFalse(filter.matches(try todo(due: (2026, 11, 29)), now: saturday, calendar: calendar))
    }

    /// 週が月をまたぐ（11/29 日〜12/5 土）。
    func testThisWeekAcrossMonthEnd() throws {
        let filter = TodoFilter(dueRanges: [.thisWeek])
        let tuesday = try date(2026, 12, 1, 12, 0)

        XCTAssertTrue(filter.matches(try todo(due: (2026, 11, 29)), now: tuesday, calendar: calendar))
        XCTAssertTrue(filter.matches(try todo(due: (2026, 12, 5)), now: tuesday, calendar: calendar))
        XCTAssertFalse(filter.matches(try todo(due: (2026, 11, 28)), now: tuesday, calendar: calendar))
        XCTAssertFalse(filter.matches(try todo(due: (2026, 12, 6)), now: tuesday, calendar: calendar))
    }

    /// 土曜の 23:59 から日曜の 0:00 になると、今週が次の週に切り替わる。
    func testThisWeekSwitchesAtSundayMidnight() throws {
        let filter = TodoFilter(dueRanges: [.thisWeek])
        let target = try todo(due: (2026, 11, 28))
        let justBeforeMidnight = try date(2026, 11, 28, 23, 59)
        let midnight = try date(2026, 11, 29, 0, 0)

        XCTAssertTrue(filter.matches(target, now: justBeforeMidnight, calendar: calendar))
        XCTAssertFalse(filter.matches(target, now: midnight, calendar: calendar))
    }

    // MARK: - 期限の範囲：組み合わせ（Issue のケース）

    func testMultipleRangesAreOr() throws {
        let filter = TodoFilter(dueRanges: [.today, .thisWeek])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 28))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 21))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 29))))
        XCTAssertFalse(matches(filter, try todo(due: nil)))
    }

    func testOverdueAndNoDueDateAreOr() throws {
        let filter = TodoFilter(dueRanges: [.overdue, .noDueDate])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 25))))
        XCTAssertTrue(matches(filter, try todo(due: nil)))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(due: (2026, 11, 27))))
    }

    func testAllRangesMatchEveryTodo() throws {
        let filter = TodoFilter(dueRanges: [.overdue, .today, .thisWeek, .noDueDate])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 25))))
        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 26))))
        XCTAssertTrue(matches(filter, try todo(due: (2026, 11, 28))))
        XCTAssertTrue(matches(filter, try todo(due: nil)))
    }

    /// 今週より後の期限は、どの範囲にも当てはまらない。
    func testDueDateAfterThisWeekMatchesNoSingleRange() throws {
        let far = try todo(due: (2026, 11, 29))

        for range in [TodoFilter.DueRange.overdue, .today, .thisWeek, .noDueDate] {
            XCTAssertFalse(matches(TodoFilter(dueRanges: [range]), far), "\(range)")
        }
    }

    func testNoRangesMeansNoCondition() throws {
        let filter = TodoFilter(dueRanges: [])

        XCTAssertTrue(matches(filter, try todo(due: (2026, 12, 4))))
        XCTAssertTrue(matches(filter, try todo(due: nil)))
    }

    // MARK: - キーワード（Issue のケース）

    func testKeywordMatchesTitle() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "牛乳"), try todo(title: "牛乳を買う")))
    }

    func testKeywordMatchesDescription() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "締切"), try todo(title: "資料", description: "来週の締切に注意")))
    }

    func testKeywordDoesNotMatchWhenNeitherContains() throws {
        XCTAssertFalse(matches(TodoFilter(keyword: "牛乳"), try todo(title: "資料", description: "メモ")))
    }

    func testKeywordIgnoresCase() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "abc"), try todo(title: "ABC を送る")))
        XCTAssertTrue(matches(TodoFilter(keyword: "ABC"), try todo(title: "abc を送る")))
    }

    func testKeywordIgnoresFullWidthAndHalfWidthForLetters() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "abc"), try todo(title: "ＡＢＣ")))
        XCTAssertTrue(matches(TodoFilter(keyword: "ＡＢＣ"), try todo(title: "abc")))
    }

    func testKeywordIgnoresFullWidthAndHalfWidthForDigits() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "123"), try todo(title: "１２３番")))
        XCTAssertTrue(matches(TodoFilter(keyword: "１２３"), try todo(title: "123番")))
    }

    func testKeywordIgnoresHalfWidthKatakana() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "ﾒｰﾙ"), try todo(title: "メールを返す")))
        XCTAssertTrue(matches(TodoFilter(keyword: "メール"), try todo(title: "ﾒｰﾙを返す")))
    }

    func testKeywordIgnoresFullWidthAndHalfWidthInDescription() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "abc"), try todo(title: "x", description: "ＡＢＣ")))
    }

    func testKeywordWithSpaceSeparatedWordsRequiresAll() throws {
        let filter = TodoFilter(keyword: "牛乳 卵")

        XCTAssertTrue(matches(filter, try todo(title: "牛乳と卵")))
        XCTAssertFalse(matches(filter, try todo(title: "牛乳だけ")))
        XCTAssertFalse(matches(filter, try todo(title: "卵だけ")))
    }

    func testKeywordWordsMayBeInTitleAndDescriptionSeparately() throws {
        let filter = TodoFilter(keyword: "牛乳 締切")

        XCTAssertTrue(matches(filter, try todo(title: "牛乳", description: "締切は明日")))
    }

    func testKeywordWordOrderDoesNotMatter() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "卵 牛乳"), try todo(title: "牛乳と卵")))
    }

    func testKeywordSeparatedByFullWidthSpaceRequiresAll() throws {
        let filter = TodoFilter(keyword: "牛乳　卵")

        XCTAssertTrue(matches(filter, try todo(title: "牛乳と卵")))
        XCTAssertFalse(matches(filter, try todo(title: "牛乳だけ")))
    }

    func testKeywordWithRepeatedSpacesAndSurroundingSpacesIsSameAsSingle() throws {
        let filter = TodoFilter(keyword: "  牛乳   卵  ")

        XCTAssertTrue(matches(filter, try todo(title: "牛乳と卵")))
        XCTAssertFalse(matches(filter, try todo(title: "牛乳だけ")))
    }

    func testKeywordDoesNotMatchTags() throws {
        let tagged = try todo(title: "資料", tags: ["仕事"])

        XCTAssertFalse(matches(TodoFilter(keyword: "仕事"), tagged))
    }

    func testKeywordWithHashDoesNotMatchTags() throws {
        let tagged = try todo(title: "資料", tags: ["仕事"])

        XCTAssertFalse(matches(TodoFilter(keyword: "#仕事"), tagged))
    }

    func testKeywordStillMatchesTitleTextWhenTodoHasTags() throws {
        let tagged = try todo(title: "仕事の資料", tags: ["仕事"])

        XCTAssertTrue(matches(TodoFilter(keyword: "資料"), tagged))
    }

    func testWhitespaceOnlyKeywordIsNoCondition() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "   "), try todo(title: "なんでも")))
        XCTAssertTrue(matches(TodoFilter(keyword: "　 \t"), try todo(title: "なんでも")))
    }

    func testEmptyKeywordIsNoCondition() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: ""), try todo(title: "なんでも")))
    }

    func testKeywordMatchesPartOfWord() throws {
        XCTAssertTrue(matches(TodoFilter(keyword: "乳を"), try todo(title: "牛乳を買う")))
    }

    // MARK: - 期限の範囲とキーワードの AND（Issue のケース）

    func testRangeAndKeywordRequireBoth() throws {
        let filter = TodoFilter(dueRanges: [.today], keyword: "牛乳")

        XCTAssertTrue(matches(filter, try todo(title: "牛乳", due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(title: "牛乳", due: (2026, 11, 27))))
        XCTAssertFalse(matches(filter, try todo(title: "卵", due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(title: "卵", due: (2026, 11, 27))))
    }

    func testWhitespaceKeywordWithRangeUsesOnlyRange() throws {
        let filter = TodoFilter(dueRanges: [.today], keyword: "  ")

        XCTAssertTrue(matches(filter, try todo(title: "なんでも", due: (2026, 11, 26))))
        XCTAssertFalse(matches(filter, try todo(title: "なんでも", due: (2026, 11, 27))))
    }

    func testEmptyFilterMatchesEverything() throws {
        XCTAssertTrue(matches(TodoFilter(), try todo(title: "なんでも", due: (2026, 12, 4))))
        XCTAssertTrue(matches(TodoFilter(), try todo(title: "", due: nil)))
    }

    // MARK: - 条件なしの判定

    func testIsEmptyForDefaultFilter() {
        XCTAssertTrue(TodoFilter().isEmpty)
    }

    func testIsEmptyForWhitespaceOnlyKeyword() {
        XCTAssertTrue(TodoFilter(keyword: " 　 ").isEmpty)
    }

    func testIsNotEmptyWithRange() {
        XCTAssertFalse(TodoFilter(dueRanges: [.overdue]).isEmpty)
    }

    func testIsNotEmptyWithKeyword() {
        XCTAssertFalse(TodoFilter(keyword: "a").isEmpty)
    }

    // MARK: - 保存した値の復元（@AppStorage）

    func testDueRangesRestoreFromStoredValue() {
        let ranges: Set<TodoFilter.DueRange> = [.overdue, .thisWeek]

        XCTAssertEqual(TodoFilter.DueRange.set(storedValue: TodoFilter.DueRange.storedValue(of: ranges)), ranges)
    }

    func testEmptyDueRangesRestoreFromStoredValue() {
        XCTAssertEqual(TodoFilter.DueRange.set(storedValue: TodoFilter.DueRange.storedValue(of: [])), [])
    }

    func testAllDueRangesRestoreFromStoredValue() {
        let all: Set<TodoFilter.DueRange> = [.overdue, .today, .thisWeek, .noDueDate]

        XCTAssertEqual(TodoFilter.DueRange.set(storedValue: TodoFilter.DueRange.storedValue(of: all)), all)
    }

    func testEmptyStoredStringRestoresNoRanges() {
        XCTAssertEqual(TodoFilter.DueRange.set(storedValue: ""), [])
    }

    func testUnknownStoredStringRestoresNoRanges() {
        XCTAssertEqual(TodoFilter.DueRange.set(storedValue: "unknown"), [])
    }

    /// 未知の値は、その部分だけ条件なしに戻す。知っている部分は残す。
    func testUnknownPartIsDroppedAndKnownPartIsKept() {
        let stored = TodoFilter.DueRange.storedValue(of: [.today])
        let mixed = stored + "," + "unknown"

        XCTAssertEqual(TodoFilter.DueRange.set(storedValue: mixed), [.today])
    }

    // MARK: - TodoStore での絞り込み

    func testInboxTodosAreFilteredByRange() throws {
        let overdue = try todo(title: "A", due: (2026, 11, 25))
        let today = try todo(title: "B", due: (2026, 11, 26))
        let none = try todo(title: "C", due: nil)
        let store = try makeStore([overdue, today, none])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(dueRanges: [.overdue, .noDueDate]))

        XCTAssertEqual(shown.map(\.id), [overdue.id, none.id])
    }

    func testInboxTodosKeepSortOrderWhenFiltered() throws {
        let late = try todo(title: "牛乳 遅", due: (2026, 11, 29))
        let early = try todo(title: "牛乳 早", due: (2026, 11, 27))
        let other = try todo(title: "卵", due: (2026, 11, 28))
        let store = try makeStore([late, other, early])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"))

        XCTAssertEqual(shown.map(\.id), [early.id, late.id])
    }

    func testInboxTodosWithEmptyFilterAreSameAsUnfiltered() throws {
        let a = try todo(title: "A", due: (2026, 11, 25))
        let b = try todo(title: "B", due: nil)
        let store = try makeStore([a, b])

        XCTAssertEqual(
            store.inboxTodos(order: .dueDate, filter: TodoFilter()).map(\.id),
            store.inboxTodos(order: .dueDate).map(\.id))
    }

    func testInboxTodosAreEmptyWhenNothingMatches() throws {
        let store = try makeStore([try todo(title: "A"), try todo(title: "B")])

        XCTAssertTrue(store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "存在しない")).isEmpty)
    }

    func testInboxFilterDoesNotIncludeArchivedTodos() throws {
        let done = try todo(title: "牛乳", completed: true)
        let store = try makeStore([done])

        XCTAssertTrue(store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳")).isEmpty)
    }

    func testPendingInboxTodoThatMatchesStaysInFilteredInbox() throws {
        let target = try todo(title: "牛乳")
        let store = try makeStore([target])
        store.toggleCompletion(id: target.id)

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"))

        XCTAssertEqual(shown.map(\.id), [target.id])
        XCTAssertNotNil(store.pendingToggles[target.id])
    }

    func testPendingInboxTodoThatDoesNotMatchIsNotInFilteredInbox() throws {
        let target = try todo(title: "卵")
        let store = try makeStore([target])
        store.toggleCompletion(id: target.id)

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"))

        XCTAssertTrue(shown.isEmpty)
        // 保留の状態はそのまま
        XCTAssertNotNil(store.pendingToggles[target.id])
    }

    func testArchivedTodosAreFilteredByKeyword() throws {
        let milk = try todo(title: "牛乳", completed: true)
        let egg = try todo(title: "卵", completed: true)
        let store = try makeStore([milk, egg])

        let shown = store.archivedTodos(filter: TodoFilter(keyword: "牛乳"))

        XCTAssertEqual(shown.map(\.id), [milk.id])
    }

    func testArchivedTodosWithKeywordMatchDescription() throws {
        let target = try todo(title: "資料", description: "牛乳の件", completed: true)
        let store = try makeStore([target])

        XCTAssertEqual(store.archivedTodos(filter: TodoFilter(keyword: "牛乳")).map(\.id), [target.id])
    }

    func testArchivedTodosWithEmptyFilterAreSameAsUnfiltered() throws {
        let a = try todo(title: "A", completed: true)
        let b = try todo(title: "B", completed: true)
        let store = try makeStore([a, b])

        XCTAssertEqual(
            store.archivedTodos(filter: TodoFilter()).map(\.id),
            store.archivedTodos.map(\.id))
    }

    func testArchivedFilterDoesNotIncludeInboxTodos() throws {
        let inbox = try todo(title: "牛乳")
        let store = try makeStore([inbox])

        XCTAssertTrue(store.archivedTodos(filter: TodoFilter(keyword: "牛乳")).isEmpty)
    }

    // MARK: - 完全削除の対象（Issue のケース）

    func testPermanentDeleteOfFilteredArchiveRemovesAllMatchingAndKeepsOthers() throws {
        let milk1 = try todo(title: "牛乳1", completed: true)
        let milk2 = try todo(title: "牛乳2", completed: true)
        let egg = try todo(title: "卵", completed: true)
        let inbox = try todo(title: "牛乳 Inbox")
        let store = try makeStore([milk1, egg, milk2, inbox])

        let targets = store.archivedTodos(filter: TodoFilter(keyword: "牛乳")).map(\.id)
        store.permanentlyDelete(ids: targets)

        XCTAssertEqual(Set(targets), [milk1.id, milk2.id])
        XCTAssertEqual(Set(store.todos.map(\.id)), [egg.id, inbox.id])
    }

    func testPermanentDeleteTargetsIncludePendingArchivedTodo() throws {
        let pending = try todo(title: "牛乳1", completed: true)
        let settled = try todo(title: "牛乳2", completed: true)
        let store = try makeStore([pending, settled])
        // アーカイブで戻すチェックを入れた保留中
        store.toggleCompletion(id: pending.id)
        XCTAssertNotNil(store.pendingToggles[pending.id])

        let targets = store.archivedTodos(filter: TodoFilter(keyword: "牛乳")).map(\.id)

        XCTAssertEqual(Set(targets), [pending.id, settled.id])
        store.permanentlyDelete(ids: targets)
        XCTAssertTrue(store.todos.isEmpty)
        XCTAssertTrue(store.pendingToggles.isEmpty)
    }

    func testPermanentDeleteTargetsAreEmptyWhenNothingMatches() throws {
        let store = try makeStore([try todo(title: "卵", completed: true)])

        XCTAssertTrue(store.archivedTodos(filter: TodoFilter(keyword: "牛乳")).isEmpty)
    }

    // MARK: - 選択（条件を変えて見えなくなった Todo は外す）

    func testSelectionDropsTodosHiddenByFilterAndKeepsVisibleOnes() throws {
        let milk = try todo(title: "牛乳")
        let egg = try todo(title: "卵")
        let store = try makeStore([milk, egg])
        var selection = TodoSelection([milk.id, egg.id])

        let visible = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳")).map(\.id)
        selection.retainVisible(visible)

        XCTAssertEqual(selection.ids, [milk.id])
    }

    // MARK: - フィルタ対象外（残す ID）

    func testInboxKeepsNonMatchingTodoWhoseIDIsInKeepSet() throws {
        let milk = try todo(title: "牛乳")
        let egg = try todo(title: "卵")
        let store = try makeStore([milk, egg])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), keeping: [egg.id])

        XCTAssertEqual(Set(shown.map(\.id)), [milk.id, egg.id])
    }

    func testInboxDoesNotIncludeNonMatchingTodoWhoseIDIsNotInKeepSet() throws {
        let milk = try todo(title: "牛乳")
        let egg = try todo(title: "卵")
        let other = try todo(title: "資料")
        let store = try makeStore([milk, egg, other])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), keeping: [egg.id])

        XCTAssertFalse(shown.map(\.id).contains(other.id))
    }

    func testInboxDoesNotDuplicateMatchingTodoInKeepSet() throws {
        let milk = try todo(title: "牛乳")
        let store = try makeStore([milk])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), keeping: [milk.id])

        XCTAssertEqual(shown.map(\.id), [milk.id])
    }

    func testInboxKeepsNonMatchingTodoOutOfRange() throws {
        let tomorrow = try todo(title: "A", due: (2026, 11, 27))
        let store = try makeStore([tomorrow])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(dueRanges: [.today]), keeping: [tomorrow.id])

        XCTAssertEqual(shown.map(\.id), [tomorrow.id])
    }

    func testInboxWithEmptyKeepSetIsSameAsWithoutKeepSet() throws {
        let milk = try todo(title: "牛乳")
        let egg = try todo(title: "卵")
        let store = try makeStore([milk, egg])
        let filter = TodoFilter(keyword: "牛乳")

        XCTAssertEqual(
            store.inboxTodos(order: .dueDate, filter: filter, keeping: []).map(\.id),
            store.inboxTodos(order: .dueDate, filter: filter).map(\.id))
    }

    func testInboxIgnoresUnknownIDInKeepSet() throws {
        let milk = try todo(title: "牛乳")
        let store = try makeStore([milk])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), keeping: [UUID()])

        XCTAssertEqual(shown.map(\.id), [milk.id])
    }

    /// 残す ID に入れても、アーカイブの Todo は Inbox に出ない。
    func testInboxDoesNotKeepArchivedTodoInKeepSet() throws {
        let done = try todo(title: "卵", completed: true)
        let store = try makeStore([done])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), keeping: [done.id])

        XCTAssertTrue(shown.isEmpty)
    }

    /// 残した Todo も並び順に従って並ぶ（末尾に追い出されない）。
    func testInboxKeptTodoFollowsSortOrder() throws {
        let late = try todo(title: "牛乳", due: (2026, 11, 29))
        let keptEarly = try todo(title: "卵", due: (2026, 11, 27))
        let store = try makeStore([late, keptEarly])

        let shown = store.inboxTodos(order: .dueDate, filter: TodoFilter(keyword: "牛乳"), keeping: [keptEarly.id])

        XCTAssertEqual(shown.map(\.id), [keptEarly.id, late.id])
    }

    func testArchiveKeepsNonMatchingTodoWhoseIDIsInKeepSet() throws {
        let milk = try todo(title: "牛乳", completed: true)
        let egg = try todo(title: "卵", completed: true)
        let store = try makeStore([milk, egg])

        let shown = store.archivedTodos(filter: TodoFilter(keyword: "牛乳"), keeping: [egg.id])

        XCTAssertEqual(Set(shown.map(\.id)), [milk.id, egg.id])
    }

    func testArchiveDoesNotIncludeNonMatchingTodoWhoseIDIsNotInKeepSet() throws {
        let milk = try todo(title: "牛乳", completed: true)
        let egg = try todo(title: "卵", completed: true)
        let other = try todo(title: "資料", completed: true)
        let store = try makeStore([milk, egg, other])

        let shown = store.archivedTodos(filter: TodoFilter(keyword: "牛乳"), keeping: [egg.id])

        XCTAssertFalse(shown.map(\.id).contains(other.id))
    }

    func testArchiveDoesNotDuplicateMatchingTodoInKeepSet() throws {
        let milk = try todo(title: "牛乳", completed: true)
        let store = try makeStore([milk])

        let shown = store.archivedTodos(filter: TodoFilter(keyword: "牛乳"), keeping: [milk.id])

        XCTAssertEqual(shown.map(\.id), [milk.id])
    }

    func testArchiveDoesNotKeepInboxTodoInKeepSet() throws {
        let inbox = try todo(title: "卵")
        let store = try makeStore([inbox])

        XCTAssertTrue(store.archivedTodos(filter: TodoFilter(keyword: "牛乳"), keeping: [inbox.id]).isEmpty)
    }

    // MARK: - フィルタ対象外かどうかの判定

    func testIsOutsideFilterTrueForKeptNonMatchingTodo() throws {
        let egg = try todo(title: "卵")

        XCTAssertTrue(isOutside(TodoFilter(keyword: "牛乳"), egg, keeping: [egg.id]))
    }

    func testIsOutsideFilterFalseForKeptMatchingTodo() throws {
        let milk = try todo(title: "牛乳")

        XCTAssertFalse(isOutside(TodoFilter(keyword: "牛乳"), milk, keeping: [milk.id]))
    }

    func testIsOutsideFilterFalseForNotKeptNonMatchingTodo() throws {
        let egg = try todo(title: "卵")

        XCTAssertFalse(isOutside(TodoFilter(keyword: "牛乳"), egg, keeping: []))
    }

    func testIsOutsideFilterFalseForNotKeptMatchingTodo() throws {
        let milk = try todo(title: "牛乳")

        XCTAssertFalse(isOutside(TodoFilter(keyword: "牛乳"), milk, keeping: []))
    }

    func testIsOutsideFilterFalseWhenFilterIsEmpty() throws {
        let egg = try todo(title: "卵")

        XCTAssertFalse(isOutside(TodoFilter(), egg, keeping: [egg.id]))
    }

    func testIsOutsideFilterUsesDueRange() throws {
        let tomorrow = try todo(title: "A", due: (2026, 11, 27))

        XCTAssertTrue(isOutside(TodoFilter(dueRanges: [.today]), tomorrow, keeping: [tomorrow.id]))
    }

    /// 編集で条件に合うようになったら、残す ID に入っていても対象外ではなくなる。
    func testIsOutsideFilterBecomesFalseWhenEditedToMatch() throws {
        var egg = try todo(title: "卵")
        let filter = TodoFilter(keyword: "牛乳")
        XCTAssertTrue(isOutside(filter, egg, keeping: [egg.id]))

        egg.title = "牛乳"

        XCTAssertFalse(isOutside(filter, egg, keeping: [egg.id]))
    }

    // MARK: - アーカイブの完全削除の対象（フィルタ対象外を含まない）

    func testPermanentDeleteTargetsExcludeKeptNonMatchingTodos() throws {
        let milk = try todo(title: "牛乳", completed: true)
        let kept = try todo(title: "卵", completed: true)
        let store = try makeStore([milk, kept])
        let filter = TodoFilter(keyword: "牛乳")

        // 一覧にはフィルタ対象外の行も出るが、完全削除の対象は条件に合うものだけ
        XCTAssertEqual(Set(store.archivedTodos(filter: filter, keeping: [kept.id]).map(\.id)), [milk.id, kept.id])
        let targets = store.archivedTodos(filter: filter).map(\.id)
        store.permanentlyDelete(ids: targets)

        XCTAssertEqual(targets, [milk.id])
        XCTAssertEqual(store.todos.map(\.id), [kept.id])
    }

    func testPermanentDeleteTargetsIncludeAllMatchingWhenKeptTodoExists() throws {
        let milk1 = try todo(title: "牛乳1", completed: true)
        let milk2 = try todo(title: "牛乳2", completed: true)
        let kept = try todo(title: "卵", completed: true)
        let store = try makeStore([milk1, kept, milk2])

        let targets = store.archivedTodos(filter: TodoFilter(keyword: "牛乳")).map(\.id)

        XCTAssertEqual(Set(targets), [milk1.id, milk2.id])
    }

    // MARK: - タグのフィルタ（Issue のケース）

    func testSingleTagMatchesOnlyTodosWithThatTag() throws {
        let filter = TodoFilter(tags: ["仕事"])

        XCTAssertTrue(matches(filter, try todo(tags: ["仕事"])))
        XCTAssertTrue(matches(filter, try todo(tags: ["急ぎ", "仕事"])))
        XCTAssertFalse(matches(filter, try todo(tags: ["買い物"])))
    }

    func testMultipleTagsRequireAll() throws {
        let filter = TodoFilter(tags: ["仕事", "急ぎ"])

        XCTAssertTrue(matches(filter, try todo(tags: ["仕事", "急ぎ"])))
        XCTAssertTrue(matches(filter, try todo(tags: ["急ぎ", "買い物", "仕事"])))
        XCTAssertFalse(matches(filter, try todo(tags: ["仕事"])))
        XCTAssertFalse(matches(filter, try todo(tags: ["急ぎ"])))
    }

    func testTagMatchingIgnoresAsciiCase() throws {
        XCTAssertTrue(matches(TodoFilter(tags: ["work"]), try todo(tags: ["Work"])))
        XCTAssertTrue(matches(TodoFilter(tags: ["Work"]), try todo(tags: ["work"])))
    }

    func testTodoWithoutTagsDoesNotMatchWhenTagIsSelected() throws {
        XCTAssertFalse(matches(TodoFilter(tags: ["仕事"]), try todo(tags: [])))
    }

    func testTagFilterCombinesWithRangeAndKeywordByAnd() throws {
        let filter = TodoFilter(dueRanges: [.today], keyword: "資料", tags: ["仕事"])

        XCTAssertTrue(matches(filter, try todo(title: "資料", due: (2026, 11, 26), tags: ["仕事"])))
        XCTAssertFalse(matches(filter, try todo(title: "資料", due: (2026, 11, 26), tags: ["買い物"])))
        XCTAssertFalse(matches(filter, try todo(title: "資料", due: (2026, 11, 27), tags: ["仕事"])))
        XCTAssertFalse(matches(filter, try todo(title: "卵", due: (2026, 11, 26), tags: ["仕事"])))
    }

    // MARK: - タグのフィルタ（境目）

    func testTwoSelectedTagsThatAreTheSameTagCountAsOne() throws {
        let filter = TodoFilter(tags: ["Work", "work"])

        XCTAssertTrue(matches(filter, try todo(tags: ["WORK"])))
        XCTAssertFalse(matches(filter, try todo(tags: ["急ぎ"])))
    }

    func testTagMatchingDoesNotTreatFullWidthLettersAsSame() throws {
        XCTAssertFalse(matches(TodoFilter(tags: ["work"]), try todo(tags: ["ｗork"])))
    }

    func testTagMatchingIsExactNotPartial() throws {
        XCTAssertFalse(matches(TodoFilter(tags: ["仕"]), try todo(tags: ["仕事"])))
        XCTAssertFalse(matches(TodoFilter(tags: ["仕事"]), try todo(tags: ["仕"])))
    }

    func testEmptyTagsMeansNoCondition() throws {
        XCTAssertTrue(matches(TodoFilter(tags: []), try todo(tags: [])))
        XCTAssertTrue(matches(TodoFilter(tags: []), try todo(tags: ["仕事"])))
    }

    func testInboxTodosAreFilteredByTags() throws {
        let both = try todo(title: "A", tags: ["仕事", "急ぎ"])
        let one = try todo(title: "B", tags: ["仕事"])
        let none = try todo(title: "C")
        let store = try makeStore([both, one, none])

        XCTAssertEqual(store.inboxTodos(order: .dueDate, filter: TodoFilter(tags: ["仕事"])).map(\.id).count, 2)
        XCTAssertEqual(
            store.inboxTodos(order: .dueDate, filter: TodoFilter(tags: ["仕事", "急ぎ"])).map(\.id), [both.id])
    }

    func testArchivedTodosAreFilteredByTags() throws {
        let work = try todo(title: "A", tags: ["仕事"], completed: true)
        let other = try todo(title: "B", tags: ["買い物"], completed: true)
        let store = try makeStore([work, other])

        XCTAssertEqual(store.archivedTodos(filter: TodoFilter(tags: ["仕事"])).map(\.id), [work.id])
    }

    func testIsOutsideFilterUsesTags() throws {
        let other = try todo(title: "A", tags: ["買い物"])

        XCTAssertTrue(isOutside(TodoFilter(tags: ["仕事"]), other, keeping: [other.id]))
    }

    // MARK: - タグと isEmpty・hasKeyword

    func testIsNotEmptyWithOnlyTags() {
        XCTAssertFalse(TodoFilter(tags: ["仕事"]).isEmpty)
    }

    func testIsEmptyWithoutTagsKeywordAndRanges() {
        XCTAssertTrue(TodoFilter(dueRanges: [], keyword: "", tags: []).isEmpty)
    }

    func testHasKeywordIgnoresTags() {
        XCTAssertFalse(TodoFilter(tags: ["仕事"]).hasKeyword)
    }

    func testHasKeywordOrTagsIsTrueForKeywordOnly() {
        XCTAssertTrue(TodoFilter(keyword: "牛乳").hasKeywordOrTags)
    }

    func testHasKeywordOrTagsIsTrueForTagsOnly() {
        XCTAssertTrue(TodoFilter(tags: ["仕事"]).hasKeywordOrTags)
    }

    func testHasKeywordOrTagsIsFalseForRangesOnly() {
        XCTAssertFalse(TodoFilter(dueRanges: [.today]).hasKeywordOrTags)
    }

    func testHasKeywordOrTagsIsFalseForWhitespaceKeywordAndNoTags() {
        XCTAssertFalse(TodoFilter(keyword: "  ").hasKeywordOrTags)
    }

    func testHasKeywordOrTagsIsFalseForEmptyFilter() {
        XCTAssertFalse(TodoFilter().hasKeywordOrTags)
    }

    // MARK: - タグの保存値

    func testStoredValueRoundTripsTags() {
        let filter = TodoFilter(dueRanges: [.today], keyword: "牛乳", tags: ["仕事", "急ぎ"])

        XCTAssertEqual(TodoFilter(storedValue: filter.storedValue), filter)
    }

    func testStoredValueRoundTripsTagsOnly() {
        let filter = TodoFilter(tags: ["Work"])

        XCTAssertEqual(TodoFilter(storedValue: filter.storedValue), filter)
    }

    func testStoredValueRoundTripsTagsWithCommaAndSpace() {
        let filter = TodoFilter(tags: ["a,b", "c d"])

        XCTAssertEqual(TodoFilter(storedValue: filter.storedValue), filter)
    }

    /// タグの欄がない古い保存値は、タグなしで読み、キーワードと期限の範囲は残す。
    func testOldStoredValueWithoutTagsKeepsKeywordAndRanges() {
        let old = #"{"dueRanges":"today,thisWeek","keyword":"牛乳"}"#

        let filter = TodoFilter(storedValue: old)

        XCTAssertEqual(filter.tags, [])
        XCTAssertEqual(filter.keyword, "牛乳")
        XCTAssertEqual(filter.dueRanges, [.today, .thisWeek])
    }

    func testEmptyStoredValueRestoresEmptyFilter() {
        XCTAssertEqual(TodoFilter(storedValue: ""), TodoFilter())
    }

    func testBrokenStoredValueRestoresEmptyFilter() {
        XCTAssertEqual(TodoFilter(storedValue: "壊れた"), TodoFilter())
    }

    // MARK: - アーカイブの完全削除の対象（タグ）

    func testPermanentDeleteTargetsWithTagsOnlyAreAllMatchingAndExcludeKept() throws {
        let work1 = try todo(title: "A", tags: ["仕事"], completed: true)
        let work2 = try todo(title: "B", tags: ["仕事"], completed: true)
        let kept = try todo(title: "C", tags: ["買い物"], completed: true)
        let store = try makeStore([work1, kept, work2])
        let filter = TodoFilter(tags: ["仕事"])

        // 一覧には「フィルタ対象外」の行も出るが、完全削除の対象は条件に合うものだけ
        XCTAssertEqual(
            Set(store.archivedTodos(filter: filter, keeping: [kept.id]).map(\.id)), [work1.id, work2.id, kept.id])
        let targets = store.archivedTodos(filter: filter).map(\.id)
        store.permanentlyDelete(ids: targets)

        XCTAssertEqual(Set(targets), [work1.id, work2.id])
        XCTAssertEqual(store.todos.map(\.id), [kept.id])
    }

    // MARK: - ヘルパー

    private func isOutside(_ filter: TodoFilter, _ todo: Todo, keeping: Set<Todo.ID>) -> Bool {
        filter.isOutsideFilter(todo, keeping: keeping, now: now, calendar: calendar)
    }

    private func matches(_ filter: TodoFilter, _ todo: Todo) -> Bool {
        filter.matches(todo, now: now, calendar: calendar)
    }

    private func todo(
        title: String = "Todo",
        description: String = "",
        due: (Int, Int, Int)? = nil,
        tags: [String] = [],
        completed: Bool = false
    ) throws -> Todo {
        let dueDate = try due.map { CalendarDay(try date($0.0, $0.1, $0.2, 9, 0), calendar: calendar) }
        return Todo(
            title: title,
            descriptionText: description,
            dueDate: dueDate,
            tags: tags,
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
