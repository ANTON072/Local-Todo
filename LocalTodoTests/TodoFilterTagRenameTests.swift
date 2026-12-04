import XCTest

@testable import LocalTodo

/// タグの名前の変更・削除にともなう、フィルタ（`TodoFilter.tags`）の更新のテスト。
/// Inbox とアーカイブの両方のフィルタに同じ操作を当てるので、2つの値で確かめる。
final class TodoFilterTagRenameTests: XCTestCase {
    private func filter(_ tags: [String]) -> TodoFilter {
        var filter = TodoFilter()
        filter.tags = tags
        return filter
    }

    // MARK: - 名前の変更

    func testRenameReplacesSelectedTagAndKeepsItSelected() {
        var inbox = filter(["仕事"])

        inbox.renameTag("仕事", to: "業務")

        XCTAssertEqual(inbox.tags, ["業務"])
        XCTAssertTrue(inbox.isTagSelected("業務"))
    }

    func testRenameMergeWithAlreadySelectedTagKeepsOne() {
        var inbox = filter(["仕事", "読書"])

        inbox.renameTag("仕事", to: "読書")

        XCTAssertEqual(inbox.tags, ["読書"])
    }

    func testDeleteRemovesSelectedTagFromBothFilters() {
        var inbox = filter(["仕事"])
        var archive = filter(["仕事", "読書"])

        inbox.removeTag("仕事")
        archive.removeTag("仕事")

        XCTAssertEqual(inbox.tags, [])
        XCTAssertEqual(archive.tags, ["読書"])
    }

    // MARK: - 名前の変更（境目）

    func testRenameKeepsOtherSelectedTagsAndOrder() {
        var inbox = filter(["A", "仕事", "B"])

        inbox.renameTag("仕事", to: "Z")

        XCTAssertEqual(inbox.tags, ["A", "Z", "B"])
    }

    func testRenameMatchesSelectedTagIgnoringAsciiCase() {
        var inbox = filter(["Work"])

        inbox.renameTag("work", to: "業務")

        XCTAssertEqual(inbox.tags, ["業務"])
    }

    func testRenameCaseOnlyChangeUsesNewSpelling() {
        var inbox = filter(["Work"])

        inbox.renameTag("Work", to: "WORK")

        XCTAssertEqual(inbox.tags, ["WORK"])
    }

    func testRenameUnselectedTagChangesNothing() {
        var inbox = filter(["読書"])

        inbox.renameTag("仕事", to: "業務")

        XCTAssertEqual(inbox.tags, ["読書"])
    }

    func testRenameKeepsOtherConditions() {
        var inbox = filter(["仕事"])
        inbox.keyword = "企画"
        inbox.dueRanges = [.today]

        inbox.renameTag("仕事", to: "業務")

        XCTAssertEqual(inbox.keyword, "企画")
        XCTAssertEqual(inbox.dueRanges, [.today])
    }

    func testRemoveUnselectedTagChangesNothing() {
        var archive = filter(["読書"])

        archive.removeTag("仕事")

        XCTAssertEqual(archive.tags, ["読書"])
    }
}
