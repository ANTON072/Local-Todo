import XCTest

@testable import LocalTodo

/// フィルタ中に追加した Todo を、条件に合わなくても一覧に残す状態の遷移のテスト。
final class KeptTodosTests: XCTestCase {
    private let selected = UUID()
    private let other = UUID()
    private let added = UUID()

    func testAddingKeepsTheTodoWithoutChangingTheSelection() {
        var kept = KeptTodos()
        let selection: Set<Todo.ID> = [selected]

        kept.add(added)

        XCTAssertEqual(kept.ids(selection: selection), [selected, added])
        XCTAssertEqual(selection, [selected])
    }

    func testKeptIDsAreOnlySelectionWhenNothingWasAdded() {
        XCTAssertEqual(KeptTodos().ids(selection: [selected]), [selected])
    }

    func testAddedTodoStaysWhileTheSelectionKeepsIt() {
        var kept = KeptTodos()
        kept.add(added)

        kept.selectionChanged(to: [added, selected])

        XCTAssertEqual(kept.ids(selection: []), [added])
    }

    func testAddedTodoIsDroppedWhenAnotherRowIsSelected() {
        var kept = KeptTodos()
        kept.add(added)

        kept.selectionChanged(to: [other])

        XCTAssertEqual(kept.ids(selection: [other]), [other])
    }

    func testAddedTodoIsDroppedWhenSelectionIsCleared() {
        var kept = KeptTodos()
        kept.add(added)

        kept.selectionChanged(to: [])

        XCTAssertTrue(kept.ids(selection: []).isEmpty)
    }

    func testSeveralAddedTodosStayWhileSelectionDoesNotChange() {
        var kept = KeptTodos()
        let second = UUID()
        kept.add(added)
        kept.add(second)

        XCTAssertEqual(kept.ids(selection: []), [added, second])
    }

    func testChangingTheListDropsAddedTodos() {
        var kept = KeptTodos()
        kept.add(added)

        kept.listChanged()

        XCTAssertTrue(kept.ids(selection: []).isEmpty)
    }

    func testChangingTheFilterDropsAddedTodosAndKeepsOnlyMatchingSelection() {
        var kept = KeptTodos()
        kept.add(added)

        let selection = kept.filterChanged(selection: [selected, other], matchingIDs: [selected])

        XCTAssertEqual(selection, [selected])
        XCTAssertTrue(kept.ids(selection: []).isEmpty)
    }
}
