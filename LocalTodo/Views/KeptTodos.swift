import Foundation

/// フィルタの条件に合わなくても、一覧に残す Todo（「フィルタ対象外」）のうち、
/// 選択に入れずに残すもの。フィルタ中に追加した Todo がこれにあたる。
/// 入力欄で打ち続けられるよう、追加しても選択は動かさない。
///
/// 選択中の Todo も一覧に残すが、それは選択の正本（ビューの `selection`）に任せ、ここでは持たない。
struct KeptTodos: Equatable {
    private(set) var addedIDs: Set<Todo.ID> = []

    /// 一覧に残す Todo の ID。今の選択と、追加した Todo。
    func ids(selection: Set<Todo.ID>) -> Set<Todo.ID> {
        selection.union(addedIDs)
    }

    /// フィルタ中に追加した Todo を残す。
    mutating func add(_ id: Todo.ID) {
        addedIDs.insert(id)
    }

    /// 選択が変わった。選択に入っていない追加分は、「フィルタ対象外」の表示を終える。
    mutating func selectionChanged(to selection: Set<Todo.ID>) {
        addedIDs.formIntersection(selection)
    }

    /// Inbox とアーカイブを切り替えた。追加分は残さない。
    mutating func listChanged() {
        addedIDs = []
    }

    /// フィルタの条件を変えた。追加分は残さず、選択のうち条件に合うものだけを返す
    /// （条件に合わなくなった行は、選択からも外して一覧から消す。#14 のとおり）。
    /// - Parameter matchingIDs: 新しい条件に合う Todo の ID（「フィルタ対象外」を含めない）。
    mutating func filterChanged(selection: Set<Todo.ID>, matchingIDs: Set<Todo.ID>) -> Set<Todo.ID> {
        addedIDs = []
        return selection.intersection(matchingIDs)
    }
}
