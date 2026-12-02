import XCTest

@testable import LocalTodo

/// タグの名前の変更・統合・削除、と件数（`TodoStore`）のテスト。
@MainActor
final class TodoStoreTagRenameTests: XCTestCase {
    private var directory: URL!

    /// 保存・読み込みで丸められない日時
    private let created = Date(timeIntervalSince1970: 1_700_000_000)
    private let completed = Date(timeIntervalSince1970: 1_700_001_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TodoStoreTagRenameTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 名前の変更（Issue のケース）

    func testRenameChangesAllTodosIncludingArchive() throws {
        let a = todo("a", ["仕事"])
        let b = todo("b", ["仕事"])
        let archived = todo("c", ["仕事"], completed: true)
        let store = try makeStore([a, b, archived])

        store.renameTag(from: "仕事", to: "業務")

        XCTAssertEqual(tags(store), [["業務"], ["業務"], ["業務"]])
    }

    func testRenameKeepsOtherFieldsOfTodo() throws {
        let a = Todo(
            title: "企画書", titleURL: URL(string: "https://example.com"), descriptionText: "メモ",
            tags: ["仕事"], createdAt: created)
        let archived = Todo(title: "c", tags: ["仕事"], createdAt: created, completedAt: completed)
        let store = try makeStore([a, archived])

        store.renameTag(from: "仕事", to: "業務")

        var expectedA = a
        expectedA.tags = ["業務"]
        var expectedArchived = archived
        expectedArchived.tags = ["業務"]
        XCTAssertEqual(store.todos, [expectedA, expectedArchived])
    }

    func testRenameCaseOnlyChangeAlignsAllSpellings() throws {
        let store = try makeStore([todo("a", ["Work"]), todo("b", ["work"])])

        store.renameTag(from: "work", to: "WORK")

        XCTAssertEqual(tags(store), [["WORK"], ["WORK"]])
    }

    func testRenameCaseOnlyChangeIsNotMergeAndNamedRename() throws {
        let store = try makeStore([todo("a", ["Work"]), todo("b", ["work"])])

        store.renameTag(from: "work", to: "WORK")

        XCTAssertEqual(store.undoActionName, "タグの名前の変更")
    }

    func testRenameCaseOnlyChangeOfSingleTodo() throws {
        let store = try makeStore([todo("a", ["Work"])])

        store.renameTag(from: "Work", to: "work")

        XCTAssertEqual(tags(store), [["work"]])
    }

    func testMergeUsesSpellingOfExistingTag() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["読書"])])

        store.renameTag(from: "仕事", to: "読書")

        XCTAssertEqual(tags(store), [["読書"], ["読書"]])
    }

    func testMergeDiscardsTypedCaseAndUsesExistingSpelling() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["Reading"])])

        store.renameTag(from: "仕事", to: "reading")

        XCTAssertEqual(tags(store), [["Reading"], ["Reading"]])
    }

    func testMergeKeepsSingleTagWhenTodoHasBothAtPositionOfEarlier() throws {
        let store = try makeStore([todo("a", ["仕事", "読書"])])

        store.renameTag(from: "仕事", to: "読書")

        XCTAssertEqual(tags(store), [["読書"]])
    }

    func testMergeWhenTodoHasBothInReverseOrderKeepsOneTag() throws {
        let store = try makeStore([todo("a", ["読書", "仕事"])])

        store.renameTag(from: "仕事", to: "読書")

        XCTAssertEqual(tags(store), [["読書"]])
    }

    func testMergePutsTagAtEarlierPositionWhenTodoHasBoth() throws {
        // [仕事, A, 読書] で 仕事 を 読書 に変える。先にあった 仕事 の位置に 読書 が来る
        let store = try makeStore([todo("a", ["仕事", "A", "読書"])])

        store.renameTag(from: "仕事", to: "読書")

        XCTAssertEqual(tags(store), [["読書", "A"]])
    }

    func testMergeWhenExistingTagIsEarlierKeepsItsPosition() throws {
        // [A, 読書, B, 仕事] で 仕事 を 読書 に変える。先にあった 読書 の位置に残る
        let store = try makeStore([todo("a", ["A", "読書", "B", "仕事"])])

        store.renameTag(from: "仕事", to: "読書")

        XCTAssertEqual(tags(store), [["A", "読書", "B"]])
    }

    func testMergeIsNamedMerge() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["読書"])])

        store.renameTag(from: "仕事", to: "読書")

        XCTAssertEqual(store.undoActionName, "タグの統合")
    }

    func testMergeWithSpellingDifferingByCaseIsNamedMerge() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["Reading"])])

        store.renameTag(from: "仕事", to: "reading")

        XCTAssertEqual(store.undoActionName, "タグの統合")
    }

    func testRenameKeepsPositionAmongOtherTags() throws {
        let store = try makeStore([todo("a", ["A", "仕事", "B"])])

        store.renameTag(from: "仕事", to: "Z")

        XCTAssertEqual(tags(store), [["A", "Z", "B"]])
    }

    func testRenameUnknownTagChangesNothingAndAddsNoHistory() throws {
        let a = Todo(title: "a", tags: ["仕事"], createdAt: created)
        let store = try makeStore([a])

        store.renameTag(from: "読書", to: "本")

        XCTAssertEqual(store.todos, [a])
        XCTAssertFalse(store.canUndo)
    }

    func testRenameToExactlySameNameChangesNothingAndAddsNoHistory() throws {
        let a = Todo(title: "a", tags: ["仕事"], createdAt: created)
        let store = try makeStore([a])

        store.renameTag(from: "仕事", to: "仕事")

        XCTAssertEqual(store.todos, [a])
        XCTAssertFalse(store.canUndo)
    }

    func testUndoRenameRestoresAllTagsInOneStep() throws {
        let store = try makeStore([todo("a", ["Work"]), todo("b", ["work"]), todo("c", ["work"], completed: true)])
        store.renameTag(from: "work", to: "WORK")

        store.undo()

        XCTAssertEqual(tags(store), [["Work"], ["work"], ["work"]])
        XCTAssertFalse(store.canUndo)
    }

    func testRedoRenameAppliesAgain() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["仕事"], completed: true)])
        store.renameTag(from: "仕事", to: "業務")
        store.undo()

        store.redo()

        XCTAssertEqual(tags(store), [["業務"], ["業務"]])
        XCTAssertEqual(store.undoActionName, "タグの名前の変更")
    }

    func testUndoRenameDoesNotTouchTagAddedToAnotherTodoWithoutHistory() throws {
        let a = todo("a", ["仕事"])
        let b = todo("b", ["急ぎ"])
        let store = try makeStore([a, b])
        store.renameTag(from: "仕事", to: "業務")
        var edited = store.todos[1]
        edited.tags.append("新規")
        store.update(edited, registersUndo: false)

        store.undo()

        XCTAssertEqual(tags(store), [["仕事"], ["急ぎ", "新規"]])
    }

    func testUndoMergeRestoresBothTagsPerTodo() throws {
        let store = try makeStore([
            todo("a", ["仕事"]),
            todo("b", ["読書"]),
            todo("c", ["仕事", "読書"]),
            todo("d", ["読書", "仕事"], completed: true),
        ])
        store.renameTag(from: "仕事", to: "読書")

        store.undo()

        XCTAssertEqual(tags(store), [["仕事"], ["読書"], ["仕事", "読書"], ["読書", "仕事"]])
        XCTAssertFalse(store.canUndo)
    }

    func testRedoMergeAppliesAgain() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["読書"]), todo("c", ["仕事", "読書"])])
        store.renameTag(from: "仕事", to: "読書")
        store.undo()

        store.redo()

        XCTAssertEqual(tags(store), [["読書"], ["読書"], ["読書"]])
        XCTAssertEqual(store.undoActionName, "タグの統合")
    }

    // MARK: - 名前の変更（境目）

    func testRenameLeavesTodosWithoutTheTagUntouched() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["読書"]), todo("c", [])])

        store.renameTag(from: "仕事", to: "業務")

        XCTAssertEqual(tags(store), [["業務"], ["読書"], []])
    }

    func testRenameDoesNotTreatFullWidthLettersAsSameTag() throws {
        let store = try makeStore([todo("a", ["Ｗork"]), todo("b", ["work"])])

        store.renameTag(from: "work", to: "業務")

        XCTAssertEqual(tags(store), [["Ｗork"], ["業務"]])
    }

    func testRenameIsSingleUndoStepForManyTodos() throws {
        let store = try makeStore((0..<5).map { todo("t\($0)", ["仕事"]) })

        store.renameTag(from: "仕事", to: "業務")

        XCTAssertEqual(store.undoActionName, "タグの名前の変更")
        store.undo()
        XCTAssertFalse(store.canUndo)
    }

    func testRenameReturnsResultingSpellingForRename() throws {
        let store = try makeStore([todo("a", ["仕事"])])

        XCTAssertEqual(store.renameTag(from: "仕事", to: "業務"), "業務")
    }

    func testRenameReturnsExistingSpellingForMerge() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["Reading"])])

        XCTAssertEqual(store.renameTag(from: "仕事", to: "reading"), "Reading")
    }

    func testRenameReturnsNilWhenNothingChanges() throws {
        let store = try makeStore([todo("a", ["仕事"])])

        XCTAssertNil(store.renameTag(from: "読書", to: "本"))
    }

    // MARK: - 削除（Issue のケース）

    func testDeleteRemovesTagFromAllTodosAndKeepsTodos() throws {
        let store = try makeStore([
            todo("a", ["仕事"]), todo("b", ["仕事"]), todo("c", ["仕事"], completed: true),
        ])

        store.deleteTag("仕事")

        XCTAssertEqual(store.todos.map(\.title), ["a", "b", "c"])
        XCTAssertEqual(tags(store), [[], [], []])
    }

    func testDeleteRemovesMixedSpellings() throws {
        let store = try makeStore([todo("a", ["Work"]), todo("b", ["work"])])

        store.deleteTag("WORK")

        XCTAssertEqual(tags(store), [[], []])
    }

    func testDeleteKeepsOtherTags() throws {
        let store = try makeStore([todo("a", ["A", "仕事", "B"])])

        store.deleteTag("仕事")

        XCTAssertEqual(tags(store), [["A", "B"]])
    }

    func testUndoDeleteRestoresOriginalSpellings() throws {
        let store = try makeStore([
            todo("a", ["A", "Work"]), todo("b", ["work", "B"]), todo("c", ["WORK"], completed: true),
        ])
        store.deleteTag("work")

        store.undo()

        XCTAssertEqual(tags(store), [["A", "Work"], ["work", "B"], ["WORK"]])
        XCTAssertFalse(store.canUndo)
    }

    func testRedoDeleteRemovesAgain() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["仕事"], completed: true)])
        store.deleteTag("仕事")
        store.undo()

        store.redo()

        XCTAssertEqual(tags(store), [[], []])
    }

    func testDeleteIsNamedTagDeletion() throws {
        let store = try makeStore([todo("a", ["仕事"])])

        store.deleteTag("仕事")

        XCTAssertEqual(store.undoActionName, "タグの削除")
    }

    func testDeleteUnknownTagChangesNothingAndAddsNoHistory() throws {
        let a = Todo(title: "a", tags: ["仕事"], createdAt: created)
        let store = try makeStore([a])

        store.deleteTag("読書")

        XCTAssertEqual(store.todos, [a])
        XCTAssertFalse(store.canUndo)
    }

    // MARK: - 削除（境目）

    func testDeleteKeepsOtherFieldsOfTodo() throws {
        let a = Todo(
            title: "企画書", titleURL: URL(string: "https://example.com"), descriptionText: "メモ",
            tags: ["仕事", "急ぎ"], createdAt: created)
        let store = try makeStore([a])

        store.deleteTag("仕事")

        var expected = a
        expected.tags = ["急ぎ"]
        XCTAssertEqual(store.todos, [expected])
    }

    func testDeleteDoesNotChangeTodoWithoutTheTag() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["読書"])])

        store.deleteTag("仕事")

        XCTAssertEqual(tags(store), [[], ["読書"]])
    }

    // MARK: - 件数

    func testUsageCountsAllAndArchived() throws {
        let store = try makeStore([
            todo("a", ["仕事"]), todo("b", ["仕事"]), todo("c", ["仕事"]),
            todo("d", ["仕事"], completed: true), todo("e", ["仕事"], completed: true),
            todo("f", ["読書"]),
        ])

        let usage = store.tagUsage("仕事")

        XCTAssertEqual(usage.total, 5)
        XCTAssertEqual(usage.archived, 2)
    }

    func testUsageCountsTodoWithBothSpellingsOnce() throws {
        let store = try makeStore([todo("a", ["Work", "work"])])

        let usage = store.tagUsage("work")

        XCTAssertEqual(usage.total, 1)
    }

    func testUsageCountsMixedSpellingsAcrossTodos() throws {
        let store = try makeStore([todo("a", ["Work"]), todo("b", ["work"], completed: true)])

        let usage = store.tagUsage("WORK")

        XCTAssertEqual(usage.total, 2)
        XCTAssertEqual(usage.archived, 1)
    }

    func testUsageArchivedIsZeroWhenNoneArchived() throws {
        let store = try makeStore([todo("a", ["仕事"]), todo("b", ["仕事"])])

        let usage = store.tagUsage("仕事")

        XCTAssertEqual(usage.total, 2)
        XCTAssertEqual(usage.archived, 0)
    }

    func testUsageIsZeroForUnknownTag() throws {
        let store = try makeStore([todo("a", ["仕事"])])

        let usage = store.tagUsage("読書")

        XCTAssertEqual(usage.total, 0)
        XCTAssertEqual(usage.archived, 0)
    }

    func testUsageIgnoresPendingCompletion() throws {
        // 件数の「アーカイブ」は、完了している（completedAt がある）Todo の数。保留中の見た目には左右されない
        let a = todo("a", ["仕事"])
        let store = try makeStore([a, todo("b", ["仕事"], completed: true)])
        store.toggleCompletion(id: a.id)

        let usage = store.tagUsage("仕事")

        XCTAssertEqual(usage.total, 2)
        XCTAssertEqual(usage.archived, 1)
    }

    // MARK: - ヘルパー

    private func todo(_ title: String, _ tags: [String], completed: Bool = false) -> Todo {
        Todo(title: title, tags: tags, createdAt: created, completedAt: completed ? completedDate : nil)
    }

    private var completedDate: Date { completed }

    private func tags(_ store: TodoStore) -> [[String]] {
        store.todos.map(\.tags)
    }

    private func makeStore(_ todos: [Todo]) throws -> TodoStore {
        try Persistence.encode(todos).write(to: directory.appendingPathComponent("todos.json"))
        return TodoStore(persistence: Persistence(directory: directory, saveDelay: 0.05))
    }
}
