import Foundation

/// サイドバーで選ぶ、Inbox かアーカイブか。タグはここに入れない（タグはどちらにもかかるフィルタ。#18）。
enum TodoListKind: Hashable, CaseIterable {
    case inbox
    case archive

    /// `@AppStorage` に保存する文字列。
    var storedValue: String {
        switch self {
        case .inbox: "inbox"
        case .archive: "archive"
        }
    }

    /// 起動時に保存値から戻す。空や未知の値（初回起動など）は Inbox にする。
    init(storedValue: String) {
        self = Self.allCases.first { $0.storedValue == storedValue } ?? .inbox
    }

    var title: String {
        switch self {
        case .inbox: "Inbox"
        case .archive: "アーカイブ"
        }
    }

    var systemImage: String {
        switch self {
        case .inbox: "tray"
        case .archive: "archivebox"
        }
    }

    /// アーカイブに直接 Todo を足す操作はないので、入力欄は Inbox にだけ出す。
    var showsNewTodoField: Bool {
        self == .inbox
    }

    func todos(
        in store: TodoStore, order: InboxSortOrder = .dueDate, filter: TodoFilter = TodoFilter(),
        keeping: Set<Todo.ID> = [], now: Date? = nil
    ) -> [Todo] {
        switch self {
        case .inbox: store.inboxTodos(order: order, filter: filter, keeping: keeping, now: now)
        case .archive: store.archivedTodos(filter: filter, keeping: keeping, now: now)
        }
    }

    /// 一覧に見えている行の ID を、表示順に返す。Inbox を期限日順で並べているときは、
    /// 畳んだ見出しの中の行を含めない。作成日順とアーカイブには見出しがないので、全行が見える。
    func visibleTodoIDs(
        in store: TodoStore, order: InboxSortOrder, collapsedHeadings: Set<DueHeading>, now: Date,
        filter: TodoFilter = TodoFilter(), keeping: Set<Todo.ID> = []
    ) -> [Todo.ID] {
        guard self == .inbox, order == .dueDate else {
            return todos(in: store, order: order, filter: filter, keeping: keeping, now: now).map(\.id)
        }
        return store.inboxSections(now: now, filter: filter, keeping: keeping)
            .filter { !collapsedHeadings.contains($0.heading) }
            .flatMap { $0.todos.map(\.id) }
    }
}
