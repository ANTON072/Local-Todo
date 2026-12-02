/// 新規追加の入力欄で ⌘Enter を押したときの動き。
enum NewTodoInput {
    /// store に追加し、入力欄に残す文字列を返す。
    /// 追加できたら空にする。空白だけで追加できなかったら、打った文字を残す。
    static func submit(_ text: String, to store: TodoStore) -> String {
        submitAdding(text, to: store).text
    }

    /// `submit` と同じ。追加した Todo の ID も返す（追加できなかったら nil）。
    /// フィルタ中に追加した Todo を、条件に合わなくても一覧に残すために、ビューが使う。
    /// `tags` は、フィルタで選んでいるタグ。新しい Todo に自動で付ける。
    static func submitAdding(
        _ text: String, to store: TodoStore, tags: [String] = []
    ) -> (text: String, added: Todo.ID?) {
        guard let todo = store.add(title: text, selectedTags: tags) else { return (text, nil) }
        return ("", todo.id)
    }
}
