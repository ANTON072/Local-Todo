import XCTest

@testable import LocalTodo

/// 完全削除まわりの、ビューから取り出した判定のテスト。
/// 確認ダイアログの本文と、右クリックの対象（Inbox・アーカイブ共通）を確かめる。
final class PermanentDeleteLogicTests: XCTestCase {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()
    private let d = UUID()

    // MARK: - 確認ダイアログの本文

    func testConfirmationMessageForOneTodo() {
        XCTAssertEqual(
            PermanentDeleteConfirmation.message(count: 1), "この Todo を完全に削除します。元に戻せません。")
    }

    func testConfirmationMessageForTwoTodos() {
        XCTAssertEqual(PermanentDeleteConfirmation.message(count: 2), "2 件を完全に削除します。元に戻せません。")
    }

    func testConfirmationMessageForManyTodos() {
        XCTAssertEqual(PermanentDeleteConfirmation.message(count: 12), "12 件を完全に削除します。元に戻せません。")
    }

    // MARK: - 右クリックのメニューの文言

    func testMenuTitleForOneTodo() {
        XCTAssertEqual(PermanentDeleteConfirmation.menuTitle(count: 1), "完全に削除")
    }

    func testMenuTitleForTwoTodos() {
        XCTAssertEqual(PermanentDeleteConfirmation.menuTitle(count: 2), "選択した 2 件を完全に削除")
    }

    // MARK: - 右クリックの対象

    func testRightClickInsideSelectionTargetsWholeSelection() {
        let selection = TodoSelection([a, b, c])

        XCTAssertEqual(selection.contextMenuTargets(rightClicked: b), [a, b, c])
    }

    func testRightClickOutsideSelectionTargetsOnlyThatRow() {
        let selection = TodoSelection([a, b])

        XCTAssertEqual(selection.contextMenuTargets(rightClicked: d), [d])
    }

    func testRightClickWithEmptySelectionTargetsOnlyThatRow() {
        XCTAssertEqual(TodoSelection().contextMenuTargets(rightClicked: a), [a])
    }

    func testRightClickOnTheOnlySelectedRowTargetsIt() {
        XCTAssertEqual(TodoSelection([a]).contextMenuTargets(rightClicked: a), [a])
    }

    func testRightClickOnOtherRowThanSingleSelectionTargetsOnlyClickedRow() {
        XCTAssertEqual(TodoSelection([a]).contextMenuTargets(rightClicked: b), [b])
    }

    func testRightClickDoesNotChangeSelection() {
        let selection = TodoSelection([a, b])

        _ = selection.contextMenuTargets(rightClicked: d)

        XCTAssertEqual(selection.ids, [a, b])
    }
}
