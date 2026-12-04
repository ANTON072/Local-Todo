import SwiftUI

@main
struct LocalTodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: TodoStore
    @State private var undoRouter = UndoRouter()
    @AppStorage(DetailPane.storageKey) private var showsDetailPane = true
    @AppStorage(Appearance.storageKey) private var storedAppearance = ""
    @FocusedValue(\.selectedTitleLink) private var selectedTitleLink
    @FocusedValue(\.listCommands) private var listCommands

    init() {
        let directory: URL
        do {
            directory = try Persistence.applicationSupportDirectory()
        } catch {
            // 保存先がなければ、何を追加しても残らない。黙って動き続けるより、理由を残して落とす
            fatalError("保存先のフォルダ（Application Support）を用意できない: \(error)")
        }
        let store = TodoStore(persistence: Persistence(directory: directory))
        _store = State(initialValue: store)
        // 予約中の保存（0.5 秒待ち）を待たずに、終了前に書き切る。
        // ウィンドウを閉じると終了するので、ビューではなくここで受ける（ビューは先に消えている）
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            store.saveNow()
        }
    }

    var body: some Scene {
        // WindowGroup ではなく Window にして、ウィンドウを1つに限る（「新規ウィンドウ」も出ない）
        Window("LocalTodo", id: "main") {
            ContentView(store: store, undoRouter: undoRouter)
                .preferredColorScheme(appearance.wrappedValue.colorScheme)
        }
        .commands {
            // 入力欄にフォーカスがあるあいだは入力欄の取り消しに任せ、それ以外は TodoStore の取り消しにつなぐ
            CommandGroup(replacing: .undoRedo) {
                Button(undoTitle) {
                    if undoRouter.routesToStore { store.undo() } else { undoRouter.sendToTextField(undo: true) }
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!canUndo)
                Button(redoTitle) {
                    if undoRouter.routesToStore { store.redo() } else { undoRouter.sendToTextField(undo: false) }
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!canRedo)
            }
            CommandGroup(replacing: .newItem) {
                // アーカイブには入力欄がないので、Inbox に切り替えてから入力欄へ移る（ContentView が受ける）
                Button("新規 Todo") { listCommands?.newTodo() }
                    .keyboardShortcut("n", modifiers: .command)
                    .disabled(listCommands == nil)
                // 選んだ行にタイトルのリンクがあるときだけ押せる（ContentView が選択に合わせて渡す）
                Button("タイトルのリンクを開く") {
                    if let selectedTitleLink { NSWorkspace.shared.open(selectedTitleLink) }
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(selectedTitleLink == nil)
            }
            CommandGroup(after: .textEditing) {
                Button("キーワードを入力") { listCommands?.focusSearch() }
                    .keyboardShortcut("f", modifiers: .command)
                    .disabled(listCommands == nil)
            }
            CommandGroup(after: .sidebar) {
                Button("Inbox") { listCommands?.show(.inbox) }
                    .keyboardShortcut("1", modifiers: .command)
                    .disabled(listCommands == nil)
                Button("アーカイブ") { listCommands?.show(.archive) }
                    .keyboardShortcut("2", modifiers: .command)
                    .disabled(listCommands == nil)
                Button(showsDetailPane ? "詳細ペインを隠す" : "詳細ペインを表示") {
                    showsDetailPane.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                Picker("外観", selection: appearance) {
                    ForEach(Appearance.allCases, id: \.self) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }
}

extension LocalTodoApp {
    /// 文字列で保存し、読めない値はシステムにする。
    private var appearance: Binding<Appearance> {
        Binding(
            get: { Appearance(storedValue: storedAppearance) },
            set: { storedAppearance = $0.storedValue }
        )
    }

    // 保留中のものは、取り消し・やり直しの前に確定されて取り消せるので、履歴が空でも取り消せる
    private var canUndo: Bool {
        undoRouter.routesToStore
            ? store.canUndo || !store.pendingToggles.isEmpty : undoRouter.textCanUndo
    }

    // 保留中にやり直すと、先に確定した完了が新しい操作になり、やり直しの履歴が消えるので、やり直せない
    private var canRedo: Bool {
        undoRouter.routesToStore ? store.canRedo && store.pendingToggles.isEmpty : undoRouter.textCanRedo
    }

    /// 保留中は、取り消すと先に確定されるので、その名前を出す（履歴の先頭の操作ではない）。
    private var undoTitle: String {
        guard undoRouter.routesToStore else { return "取り消す" }
        let name = store.pendingToggles.isEmpty ? store.undoActionName : store.pendingActionName
        return name.isEmpty ? "取り消す" : "\(name)を取り消す"
    }

    private var redoTitle: String {
        guard undoRouter.routesToStore, store.canRedo, store.pendingToggles.isEmpty, !store.redoActionName.isEmpty
        else { return "やり直す" }
        return "\(store.redoActionName)をやり直す"
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // ウィンドウが1つだけなので、閉じたらアプリも終了する
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

/// 選んでいる行のタイトルのリンク（開けるものだけ）。⌘O のメニューが押せるかを決めるのに使う。
private struct SelectedTitleLinkKey: FocusedValueKey {
    typealias Value = URL
}

extension FocusedValues {
    fileprivate var selectedTitleLink: URL? {
        get { self[SelectedTitleLinkKey.self] }
        set { self[SelectedTitleLinkKey.self] = newValue }
    }
}

/// 一覧への操作（⌘N・⌘1／⌘2）。メニューから、ContentView が持つ画面の状態へ届ける。
///
/// ContentView の body が評価されるたびに作り直すので、Equatable にして「常に同じ」と答える。
/// クロージャが触るのは `@State` / `@AppStorage` の保存場所で、作り直しても同じものを指す。
/// Equatable でないと、ウィンドウのレイアウトのたびに「変わった」とみなされ、
/// アプリ全体のシーンの更新（メニューの組み直し）が走って、拡縮やドラッグが重くなる。
struct ListCommands: Equatable {
    let newTodo: () -> Void
    let show: (TodoListKind) -> Void
    let focusSearch: () -> Void

    static func == (lhs: ListCommands, rhs: ListCommands) -> Bool { true }
}

private struct ListCommandsKey: FocusedValueKey {
    typealias Value = ListCommands
}

extension FocusedValues {
    fileprivate var listCommands: ListCommands? {
        get { self[ListCommandsKey.self] }
        set { self[ListCommandsKey.self] = newValue }
    }
}

enum DetailPane {
    /// 詳細ペインの表示／非表示を `@AppStorage` で保つキー。初めて起動したときは表示する。
    static let storageKey = "showsDetailPane"
}

enum ViewState {
    /// 選んでいた画面（`TodoListKind.storedValue`）を `@AppStorage` で保つキー。
    static let listKindKey = "listKind"
    /// Inbox の並び順（`InboxSortOrder.storedValue`）を `@AppStorage` で保つキー。
    static let sortOrderKey = "inboxSortOrder"
    /// Inbox とアーカイブのフィルタ（`TodoFilter.storedValue`）を `@AppStorage` で保つキー。別々に持つ。
    static let inboxFilterKey = "inboxFilter"
    static let archiveFilterKey = "archiveFilter"
}

private struct ContentView: View {
    let store: TodoStore
    let undoRouter: UndoRouter

    init(store: TodoStore, undoRouter: UndoRouter) {
        self.store = store
        self.undoRouter = undoRouter
        _dayTracker = State(initialValue: DayTracker(calendar: store.calendar))
        _showsLoadAlert = State(initialValue: store.loadAlert != nil)
    }

    /// 選んでいた画面と Inbox の並び順。文字列で保存し、読めない値は既定値（Inbox・期限日順）にする。
    @AppStorage(ViewState.listKindKey) private var storedListKind = ""
    @AppStorage(ViewState.sortOrderKey) private var storedSortOrder = ""
    @AppStorage(ViewState.inboxFilterKey) private var storedInboxFilter = ""
    @AppStorage(ViewState.archiveFilterKey) private var storedArchiveFilter = ""
    @State private var selection: Set<Todo.ID> = []
    /// 「いま何日か」。日付が変わったときだけ更新し、見出しや期限切れバッジを取り直させる。
    @State private var dayTracker: DayTracker
    /// 増えるたびに新規入力欄へ移る（⌘N）。
    @State private var newTodoRequest = 0
    /// 増えるたびにキーワード欄へ移る（⌘F）。
    @State private var searchRequest = 0
    @AppStorage(DetailPane.storageKey) private var showsDetailPane = true
    /// 起動時の読み込みの結果のアラート。起動時に1回だけ出す。
    @State private var showsLoadAlert: Bool

    private var selectedTitleLink: URL? {
        TodoSelection(selection).openableTitleURL(in: store)
    }

    private var listCommands: ListCommands {
        ListCommands(
            newTodo: {
                var state = ListState(kind: listKind.wrappedValue, selection: TodoSelection(selection))
                state.beginNewTodo()
                listKind.wrappedValue = state.kind
                selection = state.selection.ids
                newTodoRequest += 1
            },
            show: { kind in
                var state = ListState(kind: listKind.wrappedValue, selection: TodoSelection(selection))
                state.switchTo(kind)
                listKind.wrappedValue = state.kind
                selection = state.selection.ids
            },
            focusSearch: { searchRequest += 1 })
    }

    /// 今の一覧のフィルタ。アーカイブには期限の範囲がないので、キーワードとタグだけを持つ。
    private var filter: Binding<TodoFilter> {
        switch listKind.wrappedValue {
        case .inbox:
            Binding(
                get: { TodoFilter(storedValue: storedInboxFilter) },
                set: { storedInboxFilter = $0.storedValue })
        case .archive:
            Binding(
                get: { Self.archiveFilter(from: TodoFilter(storedValue: storedArchiveFilter)) },
                set: { storedArchiveFilter = Self.archiveFilter(from: $0).storedValue })
        }
    }

    /// Inbox とアーカイブの両方のフィルタを書き換える（タグの名前の変更・削除で、選んでいるタグを合わせる）。
    private func updateStoredFilters(_ change: (inout TodoFilter) -> Void) {
        var inbox = TodoFilter(storedValue: storedInboxFilter)
        change(&inbox)
        storedInboxFilter = inbox.storedValue
        var archive = Self.archiveFilter(from: TodoFilter(storedValue: storedArchiveFilter))
        change(&archive)
        storedArchiveFilter = archive.storedValue
    }

    private static func archiveFilter(from filter: TodoFilter) -> TodoFilter {
        TodoFilter(keyword: filter.keyword, tags: filter.tags)
    }

    private var listKind: Binding<TodoListKind> {
        Binding(
            get: { TodoListKind(storedValue: storedListKind) },
            set: { storedListKind = $0.storedValue }
        )
    }

    private var saveFailureShown: Binding<Bool> {
        Binding(
            get: { store.saveFailureMessage != nil },
            set: { if !$0 { store.dismissSaveFailureAlert() } }
        )
    }

    private var sortOrder: Binding<InboxSortOrder> {
        Binding(
            get: { InboxSortOrder(storedValue: storedSortOrder) },
            set: { storedSortOrder = $0.storedValue }
        )
    }

    var body: some View {
        // 詳細ペインは右だけを隠せるよう、3列目ではなく inspector にする（NavigationSplitView は右の列だけを隠せない）
        NavigationSplitView {
            SidebarView(
                selection: listKind, overdueCount: store.overdueCount(now: dayTracker.now),
                tags: store.tagList(kind: listKind.wrappedValue, filter: filter.wrappedValue),
                selectedTags: filter.wrappedValue.tags,
                onToggleTag: { name in
                    var updated = filter.wrappedValue
                    updated.toggleTag(name)
                    filter.wrappedValue = updated
                },
                impact: { store.tagUsage($0) },
                mergeTarget: { store.mergeTarget(renaming: $0, to: $1) },
                onRenameTag: { old, new in
                    // フィルタは Inbox とアーカイブの両方で、変えたあとの書き方に合わせる（取り消しでは戻さない）
                    guard let final = store.renameTag(from: old, to: new) else { return }
                    updateStoredFilters { $0.renameTag(old, to: final) }
                },
                onDeleteTag: { name in
                    store.deleteTag(name)
                    updateStoredFilters { $0.removeTag(name) }
                })
        } detail: {
            TodoListView(
                store: store, undoRouter: undoRouter, kind: listKind.wrappedValue,
                sortOrder: sortOrder.wrappedValue, selection: $selection,
                focusNewTodoRequest: newTodoRequest, filter: filter, focusSearchRequest: searchRequest,
                now: dayTracker.now
            )
            .inspector(isPresented: $showsDetailPane) {
                Group {
                    // 詳細ペインは、選択が1件のときだけ出す（0件と複数件はプレースホルダー）
                    if let id = TodoSelection(selection).detailTodoID {
                        // 選択が変わるたびに作り直し、打ちかけのタイトルを元の Todo に確定させる
                        TodoDetailView(store: store, undoRouter: undoRouter, todoID: id)
                            .id(id)
                    } else {
                        DetailPlaceholder()
                    }
                }
                .inspectorColumnWidth(min: 260, ideal: 300, max: 500)
            }
        }
        .toolbar {
            // アーカイブは完了日時の新しい順で固定なので、並び順の切り替えは Inbox のときだけ出す
            if listKind.wrappedValue == .inbox {
                ToolbarItem {
                    Picker("並び順", selection: sortOrder) {
                        ForEach(InboxSortOrder.allCases, id: \.self) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    .pickerStyle(.segmented)
                    .help("Inbox の並び順を切り替える")
                }
            }
            ToolbarItem {
                Button {
                    showsDetailPane.toggle()
                } label: {
                    Label("詳細ペイン", systemImage: "sidebar.right")
                }
                .help("詳細ペインを表示／隠す（⌥⌘I）")
            }
        }
        .alert(
            store.loadAlert?.title ?? "", isPresented: $showsLoadAlert, presenting: store.loadAlert
        ) { _ in
            Button("フォルダを Finder で表示") {
                NSWorkspace.shared.activateFileViewerSelecting([store.storageDirectory])
            }
            Button("OK") {}
        } message: { alert in
            Text(alert.message(path: store.storageDirectory.path))
        }
        .alert("保存できませんでした", isPresented: saveFailureShown) {
            Button("OK") {}
        } message: {
            Text(
                "変更をファイルに書き込めませんでした。このままアプリを終了すると、直近の変更が失われるおそれがあります。\n"
                    + (store.saveFailureMessage ?? ""))
        }
        .focusedSceneValue(\.selectedTitleLink, selectedTitleLink)
        .focusedSceneValue(\.listCommands, listCommands)
        .frame(minWidth: 800, minHeight: 500)
        // 日付が変わったら「今日」を取り直す。スリープ中に日付をまたいだときは、復帰で確かめる
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            dayTracker.refreshIfDayChanged()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            dayTracker.refreshIfDayChanged()
        }
        // フォーカスの場所が変わったことを、⌘Z をどこへ渡すかの判断に反映する
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didUpdateNotification)) { _ in
            undoRouter.refresh()
        }
    }
}
