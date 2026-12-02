import Foundation

/// 一覧で選んでいる Todo の集まり。0件・1件・複数件のどれもありうる。
///
/// クリックや ↑↓ の動き（⌘クリック・⇧クリック・⇧↑↓ など）は、`List` の標準の複数選択に任せる。
/// ここには、標準の動きでは足りない、見えている行だけを選ぶ決まりと、選択の件数による出し分けを置く。
struct TodoSelection: Equatable {
    private(set) var ids: Set<Todo.ID>

    init(_ ids: Set<Todo.ID> = []) {
        self.ids = ids
    }

    /// ⌘A。見えている行（畳んだ見出しの中の行を含まない）だけを選ぶ。今の選択は置き換える。
    mutating func selectAll(in visibleIDs: [Todo.ID]) {
        ids = Set(visibleIDs)
    }

    /// 見えなくなった行（見出しを畳んだ・確定で一覧から消えた）を外す。ほかの選択は残す。
    mutating func retainVisible(_ visibleIDs: [Todo.ID]) {
        ids.formIntersection(visibleIDs)
    }

    mutating func clear() {
        ids = []
    }

    /// 詳細ペインに出す Todo。選択が1件のときだけ。0件と2件以上は、プレースホルダーにする。
    var detailTodoID: Todo.ID? {
        ids.count == 1 ? ids.first : nil
    }

    /// 右クリックした行に対する操作の対象。選択の中の行なら選択全体、選択の外の行ならその1件だけ
    /// （Finder と同じ）。選択は変えない。
    func contextMenuTargets(rightClicked id: Todo.ID) -> Set<Todo.ID> {
        ids.contains(id) ? ids : [id]
    }

    /// ⌘O で開くタイトルのリンク。選択が1件で、その Todo に開けるリンクがあるときだけ
    /// （複数件のときに、いくつものタブが一斉に開かないように）。
    func openableTitleURL(in store: TodoStore) -> URL? {
        guard let id = detailTodoID else { return nil }
        return store.todos.first { $0.id == id }?.openableTitleURL
    }
}

/// 画面の種類（Inbox かアーカイブか）と、その一覧での選択。⌘N や ⌘1／⌘2 での切り替え方を決める。
struct ListState: Equatable {
    var kind: TodoListKind
    var selection: TodoSelection

    /// ⌘N。アーカイブには入力欄がないので、Inbox に切り替える（アーカイブでの選択は外す）。
    /// Inbox のときは選択をそのままにする。
    mutating func beginNewTodo() {
        switchTo(.inbox)
    }

    /// ⌘1／⌘2。別の一覧へ移ったら選択を外す。同じ一覧なら選択を保つ。
    mutating func switchTo(_ newKind: TodoListKind) {
        guard newKind != kind else { return }
        kind = newKind
        selection.clear()
    }
}

/// 完全削除の確認ダイアログの本文と、右クリックのメニューの文言。
enum PermanentDeleteConfirmation {
    static func message(count: Int) -> String {
        count == 1
            ? "この Todo を完全に削除します。元に戻せません。"
            : "\(count) 件を完全に削除します。元に戻せません。"
    }

    static func menuTitle(count: Int) -> String {
        count > 1 ? "選択した \(count) 件を完全に削除" : "完全に削除"
    }
}
