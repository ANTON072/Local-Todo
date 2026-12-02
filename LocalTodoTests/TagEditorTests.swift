import XCTest

@testable import LocalTodo

/// 詳細ペインのタグ欄（`TagEditor`）の、確定・外す操作（`TodoStore`）・バックスペースの判定・
/// ⌘Z の渡し先（`UndoRouter`）のテスト。
@MainActor
final class TagEditorTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TagEditorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - 確定（Issue のケース）

    func testCommitHashedWordsAddsBothTagsAndEmptiesField() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "#仕事 #読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
        XCTAssertEqual(remaining, "")
    }

    func testCommitWordsWithoutHashAddsBothTags() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "仕事 読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
        XCTAssertEqual(remaining, "")
    }

    func testCommitMixedHashAndPlainWords() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "#仕事 読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
        XCTAssertEqual(remaining, "")
    }

    func testCommitFullWidthMarkAndFullWidthSpace() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "＃仕事\u{3000}読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
        XCTAssertEqual(remaining, "")
    }

    func testCommitKeepsLoneHashInFieldAndAddsOtherWord() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "仕事 #")

        XCTAssertEqual(store.todos.first?.tags, ["仕事"])
        XCTAssertEqual(remaining, "#")
    }

    func testCommitWordWithTrailingHashAddsNothingAndKeepsIt() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "C#")

        XCTAssertEqual(store.todos.first?.tags, [])
        XCTAssertEqual(remaining, "C#")
        XCTAssertFalse(store.canUndo)
    }

    func testCommitDoubleHashWordStaysAndOtherWordIsAdded() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "##牛乳 仕事")

        XCTAssertEqual(store.todos.first?.tags, ["仕事"])
        XCTAssertEqual(remaining, "##牛乳")
    }

    func testCommitEmptyTextDoesNothing() throws {
        let todo = Todo(title: "x", tags: ["仕事"], createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "")

        XCTAssertEqual(store.todos.first, todo)
        XCTAssertEqual(remaining, "")
        XCTAssertFalse(store.canUndo)
    }

    func testCommitWhitespaceOnlyDoesNothing() throws {
        let todo = Todo(title: "x", tags: ["仕事"], createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: " \u{3000}\n ")

        XCTAssertEqual(store.todos.first, todo)
        XCTAssertTrue(remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertFalse(store.canUndo)
    }

    func testCommitSameTagWithDifferentCaseKeepsOwnedSpelling() throws {
        let todo = Todo(title: "x", tags: ["Work"], createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        store.commitTags(id: todo.id, text: "work")

        XCTAssertEqual(store.todos.first?.tags, ["Work"])
        XCTAssertFalse(store.canUndo)
    }

    func testCommitDuplicateInInputKeepsFirstSpelling() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        store.commitTags(id: todo.id, text: "A a")

        XCTAssertEqual(store.todos.first?.tags, ["A"])
    }

    func testCommitOwnedTagEmptiesFieldAndAddsNothing() throws {
        let todo = Todo(title: "x", tags: ["仕事"], createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "#仕事")

        XCTAssertEqual(store.todos.first, todo)
        XCTAssertEqual(remaining, "")
        XCTAssertFalse(store.canUndo)
    }

    // MARK: - 確定（境目）

    func testCommitAppendsAfterExistingTags() throws {
        let todo = Todo(title: "x", tags: ["仕事"])
        let store = try makeStore([todo])

        store.commitTags(id: todo.id, text: "読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
    }

    func testCommitSplitsOnNewline() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "仕事\n読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
        XCTAssertEqual(remaining, "")
    }

    func testCommitIgnoresSurroundingAndRepeatedWhitespace() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        store.commitTags(id: todo.id, text: "  仕事   読書  ")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
    }

    func testCommitStripsOnlyOneLeadingHash() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        store.commitTags(id: todo.id, text: "#仕事")

        XCTAssertEqual(store.todos.first?.tags, ["仕事"])
        XCTAssertFalse(store.todos.first?.tags.contains("#仕事") ?? true)
    }

    func testCommitWordWithHashInMiddleStaysInField() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "a#b")

        XCTAssertEqual(store.todos.first?.tags, [])
        XCTAssertEqual(remaining, "a#b")
    }

    func testCommitFullWidthDoubleHashWordStays() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "＃＃牛乳")

        XCTAssertEqual(store.todos.first?.tags, [])
        XCTAssertEqual(remaining, "＃＃牛乳")
    }

    func testCommitHashThenFullWidthHashWordStays() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "#＃牛乳")

        XCTAssertEqual(store.todos.first?.tags, [])
        XCTAssertEqual(remaining, "#＃牛乳")
    }

    func testCommitKeepsUntaggableWordsInOriginalOrder() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])

        let remaining = store.commitTags(id: todo.id, text: "C# 仕事 ##a")

        XCTAssertEqual(store.todos.first?.tags, ["仕事"])
        let words = remaining.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        XCTAssertEqual(words, ["C#", "##a"])
    }

    func testCommitDoesNotTouchOtherTodos() throws {
        let todo = Todo(title: "x")
        let other = Todo(title: "y", tags: ["家"], createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo, other])

        store.commitTags(id: todo.id, text: "仕事")

        XCTAssertEqual(store.todos.last, other)
    }

    func testCommitForUnknownIDChangesNothing() throws {
        let todo = Todo(title: "x", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        store.commitTags(id: UUID(), text: "仕事")

        XCTAssertEqual(store.todos, [todo])
        XCTAssertFalse(store.canUndo)
    }

    func testCommitDoesNotChangeTitle() throws {
        let todo = Todo(title: "企画書")
        let store = try makeStore([todo])

        store.commitTags(id: todo.id, text: "仕事")

        XCTAssertEqual(store.todos.first?.title, "企画書")
    }

    // MARK: - 外す（Issue のケース）

    func testRemoveTagRemovesOnlyThatTag() throws {
        let todo = Todo(title: "x", tags: ["仕事", "読書", "家"])
        let store = try makeStore([todo])

        store.removeTag(id: todo.id, name: "読書")

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "家"])
    }

    func testRemoveLastTagRemovesLastChip() throws {
        let todo = Todo(title: "x", tags: ["仕事", "読書"])
        let store = try makeStore([todo])

        store.removeLastTag(id: todo.id)

        XCTAssertEqual(store.todos.first?.tags, ["仕事"])
    }

    // MARK: - 外す（境目）

    func testRemoveLastTagOnTodoWithoutTagsDoesNothing() throws {
        let todo = Todo(title: "x", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        store.removeLastTag(id: todo.id)

        XCTAssertEqual(store.todos.first, todo)
        XCTAssertFalse(store.canUndo)
    }

    func testRemoveUnknownTagDoesNothing() throws {
        let todo = Todo(title: "x", tags: ["仕事"], createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let store = try makeStore([todo])

        store.removeTag(id: todo.id, name: "読書")

        XCTAssertEqual(store.todos.first, todo)
        XCTAssertFalse(store.canUndo)
    }

    func testRemoveLastTagTwiceRemovesBothInOrder() throws {
        let todo = Todo(title: "x", tags: ["仕事", "読書"])
        let store = try makeStore([todo])

        store.removeLastTag(id: todo.id)
        store.removeLastTag(id: todo.id)

        XCTAssertEqual(store.todos.first?.tags, [])
    }

    // MARK: - 取り消し（Issue のケース）

    func testUndoAfterAddingMultipleWordsRestoresAllAtOnce() throws {
        let todo = Todo(title: "x", tags: ["家"])
        let store = try makeStore([todo])
        store.commitTags(id: todo.id, text: "#仕事 #読書")

        store.undo()

        XCTAssertEqual(store.todos.first?.tags, ["家"])
        XCTAssertFalse(store.canUndo)
    }

    func testRedoAfterUndoOfAddingTagsAppliesAllAgain() throws {
        let todo = Todo(title: "x")
        let store = try makeStore([todo])
        store.commitTags(id: todo.id, text: "仕事 読書")
        store.undo()

        store.redo()

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
    }

    func testUndoAfterRemovingTagRestoresItInSamePosition() throws {
        let todo = Todo(title: "x", tags: ["仕事", "読書", "家"])
        let store = try makeStore([todo])
        store.removeTag(id: todo.id, name: "読書")

        store.undo()

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書", "家"])
        XCTAssertFalse(store.canUndo)
    }

    func testUndoAfterRemovingLastTagRestoresIt() throws {
        let todo = Todo(title: "x", tags: ["仕事", "読書"])
        let store = try makeStore([todo])
        store.removeLastTag(id: todo.id)

        store.undo()

        XCTAssertEqual(store.todos.first?.tags, ["仕事", "読書"])
    }

    // MARK: - バックスペースの判定

    func testBackspaceOnEmptyFieldRemovesLastTag() {
        XCTAssertTrue(TagEditor.shouldRemoveLastTag(text: "", isKeyRepeat: false, hasMarkedText: false))
    }

    func testBackspaceKeyRepeatDoesNotRemoveTag() {
        XCTAssertFalse(TagEditor.shouldRemoveLastTag(text: "", isKeyRepeat: true, hasMarkedText: false))
    }

    func testBackspaceWithTextDoesNotRemoveTag() {
        XCTAssertFalse(TagEditor.shouldRemoveLastTag(text: "a", isKeyRepeat: false, hasMarkedText: false))
    }

    func testBackspaceWhileComposingDoesNotRemoveTag() {
        XCTAssertFalse(TagEditor.shouldRemoveLastTag(text: "", isKeyRepeat: false, hasMarkedText: true))
    }

    func testBackspaceWithOnlyWhitespaceDoesNotRemoveTag() {
        // 空白だけでも「文字がある」ので、1文字消すだけ
        XCTAssertFalse(TagEditor.shouldRemoveLastTag(text: " ", isKeyRepeat: false, hasMarkedText: false))
    }

    // MARK: - ⌘Z の渡し先

    func testUndoRouterRoutesToStoreWhenTagFieldIsEmptyAndFocused() {
        let router = UndoRouter()
        router.isEditingText = true
        router.isTagFieldEmptyAndFocused = true

        XCTAssertTrue(router.routesToStore)
    }

    func testUndoRouterRoutesToTextWhenTagFieldHasText() {
        let router = UndoRouter()
        router.isEditingText = true
        router.isTagFieldEmptyAndFocused = false

        XCTAssertFalse(router.routesToStore)
    }

    func testUndoRouterTagFieldFlagDoesNotAffectNewTodoFieldRouting() {
        let router = UndoRouter()
        router.isEditingText = true
        router.isNewTodoFieldEmptyAndFocused = true
        router.isTagFieldEmptyAndFocused = false

        XCTAssertTrue(router.routesToStore)
    }

    func testUndoRouterRoutesToStoreWhenNotEditingText() {
        let router = UndoRouter()
        router.isEditingText = false

        XCTAssertTrue(router.routesToStore)
    }

    // MARK: - ヘルパー

    private func makeStore(_ todos: [Todo]) throws -> TodoStore {
        try Persistence.encode(todos).write(to: directory.appendingPathComponent("todos.json"))
        return TodoStore(persistence: Persistence(directory: directory, saveDelay: 0.05))
    }
}
