import SwiftUI

struct TodoListView: View {
    let store: TodoStore
    let undoRouter: UndoRouter
    let kind: TodoListKind
    /// Inbox の並び順。アーカイブでは使わない。
    let sortOrder: InboxSortOrder

    /// 選択。ウィンドウの外（メニューの ⌘N など）から動かす値を `focusNewTodoRequest` で受ける。
    @Binding var selection: Set<Todo.ID>
    /// 増えるたびに、新規入力欄へフォーカスを移す（⌘N）。
    let focusNewTodoRequest: Int
    /// 今の一覧のフィルタ。Inbox とアーカイブで別々の値を、呼んだ側が渡す。
    @Binding var filter: TodoFilter
    /// 増えるたびに、キーワード欄へフォーカスを移す（⌘F）。
    let focusSearchRequest: Int
    /// 「今日」を決める時刻。日付が変わると、呼んだ側（`DayTracker`）が新しい値を渡す。
    let now: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inputText = ""
    /// フィルタ中に追加して、条件に合わなくても一覧に残している Todo（選択には入れない）。
    @State private var kept = KeptTodos()
    /// 新規入力欄にフォーカスがあるか（`TaggedTextField` と双方向）。
    @State private var isInputFocused = false
    @FocusState private var isListFocused: Bool
    @FocusState private var isSearchFocused: Bool
    /// 完全削除の確認を出している Todo。nil なら確認は出していない（確認のあいだも選択は変えない）。
    @State private var pendingPermanentDeletion: Set<Todo.ID>?
    /// 畳んでいる見出し。`DueHeading` の文字列をカンマでつないで保存し、次の起動でも保つ。
    @AppStorage("collapsedDueHeadings") private var collapsedRaw = ""

    var body: some View {
        VStack(spacing: 0) {
            if kind.showsNewTodoField {
                newTodoField
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            }
            FilterBar(
                filter: $filter, showsDueRanges: kind == .inbox, isSearchFocused: $isSearchFocused,
                onExitSearch: { isListFocused = true })
            if !kind.showsNewTodoField {
                emptyArchiveBar
            }
            List(selection: $selection) {
                if showsHeadings {
                    ForEach(store.inboxSections(now: now, filter: filter, keeping: keptIDs)) { section in
                        Section {
                            if !collapsedHeadings.contains(section.heading) {
                                ForEach(section.todos) { todo in row(todo) }
                            }
                        } header: {
                            sectionHeader(section)
                        }
                    }
                } else {
                    ForEach(shownTodos) { todo in row(todo) }
                }
            }
            .overlay {
                if shownTodos.isEmpty {
                    emptyList
                        .transition(.opacity)
                }
            }
            .animation(rowAnimation, value: store.listMembershipRevision)
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(Self.listBackground)
            .focused($isListFocused)
            // 入力欄にフォーカスがあるときは、入力欄の標準の ⌘⌫（行頭まで消す）のままにするため、一覧のキー入力で受ける
            // `.onKeyPress(.delete)` は ⌘⌫ で呼ばれないので、すべてのキーを受けて、届いた文字（⌫）で確かめる
            .onKeyPress(phases: .down) { press in
                guard press.characters == Self.deleteCharacter, press.modifiers.contains(.command),
                    !selection.isEmpty
                else { return .ignored }
                switch kind {
                case .inbox:
                    store.delete(ids: selection)
                    selection = []
                case .archive:
                    // 元に戻せないので、確認してから消す
                    pendingPermanentDeletion = selection
                }
                return .handled
            }
            // ⌘A は見えている行だけを選ぶ（畳んだ見出しの中の行は選ばない）。入力欄では標準の全選択のままにするため、
            // 一覧のキー入力で受ける
            .onKeyPress(characters: ["a"], phases: .down) { press in
                guard press.modifiers == .command else { return .ignored }
                var selected = TodoSelection(selection)
                selected.selectAll(in: visibleIDs)
                selection = selected.ids
                return .handled
            }
            // 入力欄の空白の入力を邪魔しないよう、これも一覧のキー入力で受ける
            .onKeyPress(.space, phases: .down) { press in
                guard press.modifiers.isEmpty, !selection.isEmpty else { return .ignored }
                store.toggleCompletion(ids: selection)
                return .handled
            }
        }
        .navigationTitle(kind.title)
        .confirmationDialog(
            PermanentDeleteConfirmation.message(count: pendingPermanentDeletion?.count ?? 0),
            isPresented: Binding(
                get: { pendingPermanentDeletion != nil },
                set: { if !$0 { pendingPermanentDeletion = nil } }),
            titleVisibility: .visible
        ) {
            Button("完全に削除", role: .destructive) {
                if let ids = pendingPermanentDeletion { store.permanentlyDelete(ids: ids) }
                pendingPermanentDeletion = nil
                selection = []
            }
            // Return だけで消えないよう、キャンセルを既定のボタンにする
            Button("キャンセル", role: .cancel) { pendingPermanentDeletion = nil }
                .keyboardShortcut(.defaultAction)
        }
        .onChange(of: kind) {
            selection = []
            kept.listChanged()
        }
        // 選択を動かしたら、選択に入っていない追加分は、フィルタ対象外の表示を終える
        .onChange(of: selection) {
            kept.selectionChanged(to: selection)
        }
        // 確定でこの一覧から消えた行を選んでいたら、選択を外す
        .onChange(of: shownTodos.map(\.id)) { _, ids in
            let remaining = selection.intersection(ids)
            if remaining != selection { selection = remaining }
        }
        // 条件を変えたら、条件に合わなくなった行は、選択からも外して一覧から消す（フィルタ対象外は残さない）。
        // 畳んだ見出しの中に入った行は、見えないので選択から外す
        .onChange(of: filter) {
            let matching = Set(kind.todos(in: store, order: sortOrder, filter: filter, now: now).map(\.id))
            let remaining = kept.filterChanged(selection: selection, matchingIDs: matching)
            if remaining != selection { selection = remaining }
            retainVisibleSelection()
        }
        // 日付が変わって、畳んだ見出しに入った行は、見えないので選択から外す
        .onChange(of: today) {
            retainVisibleSelection()
        }
        // ⌘F：キーワード欄へ
        .onChange(of: focusSearchRequest) {
            DispatchQueue.main.async { isSearchFocused = true }
        }
        // ⌘N：新規入力欄へ。Inbox への切り替えは呼んだ側がしているので、欄が出てからフォーカスを移す
        .onChange(of: focusNewTodoRequest) {
            DispatchQueue.main.async { isInputFocused = true }
        }
        // 操作の結果で Todo が畳んだ見出しに入った（追加・期限日の変更・取り消し・やり直しなど）ときは、
        // その見出しを開いて、行が隠れないようにする。畳むのはユーザー自身の操作のときだけ。
        .onChange(of: headingSnapshot) { old, new in
            guard old.isInbox, new.isInbox, old.filter == new.filter, old.today == new.today else { return }
            var opened = collapsedHeadings
            for (id, heading) in new.headings where old.headings[id] != heading {
                opened.remove(heading)
            }
            guard opened != collapsedHeadings else { return }
            if old.listMembershipRevision != new.listMembershipRevision {
                withAnimation(rowAnimation) { collapsedHeadings = opened }
            } else {
                collapsedHeadings = opened
            }
        }
        // 作成日順で選んだ Todo が、期限日順に戻したとき畳んだ見出しに入ると、行が隠れたまま
        // 詳細ペインで編集できてしまう。畳んだとき（toggleCollapsed）と同じく、選択を外す。
        .onChange(of: sortOrder) {
            retainVisibleSelection()
        }
        .onAppear {
            isInputFocused = kind.showsNewTodoField
        }
        // 新規入力欄が空でフォーカスされているあいだ、⌘Z は TodoStore の取り消しに渡す（UndoRouter）
        .onChange(of: isInputFocused) { updateRouter() }
        .onChange(of: inputText) { updateRouter() }
    }

    /// 条件に合わなくても一覧に残す Todo の ID。今の選択と、フィルタ中に追加した Todo。
    private var keptIDs: Set<Todo.ID> {
        kept.ids(selection: selection)
    }

    /// 今の一覧に、フィルタを通して並べた Todo（フィルタ対象外の行を含む）。
    private var shownTodos: [Todo] {
        kind.todos(in: store, order: sortOrder, filter: filter, keeping: keptIDs, now: now)
    }

    private var emptyList: some View {
        VStack(spacing: 8) {
            Image(systemName: filter.isEmpty ? kind.systemImage : "magnifyingglass")
                .font(.title)
                .accessibilityHidden(true)
            Text(filter.isEmpty ? "Todo はありません" : "条件に合う Todo はありません")
        }
        .foregroundStyle(.secondary)
        .allowsHitTesting(false)
    }

    /// 行が続けて出入りしても、操作がもたついて感じられない長さにする。
    private var rowAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.2)
    }

    /// アーカイブの上に置く、完全削除するボタン。キーワードかタグで絞っているときは、条件に合う件だけを消す。
    /// フィルタ対象外の行は、元に戻せない完全削除に巻き込まないよう、数えず、消さない。
    /// 0件のときは押せなくする（場所を動かさないため）。
    private var emptyArchiveBar: some View {
        let matching = store.archivedTodos(filter: filter, now: now)
        return HStack {
            Spacer()
            Button(
                filter.hasKeywordOrTags ? "条件に合う \(matching.count) 件を完全に削除" : "アーカイブを空にする",
                role: .destructive
            ) {
                pendingPermanentDeletion = Set(matching.map(\.id))
            }
            .disabled(matching.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 新規入力欄の1行の高さ（`TaggedTextField` は1行のとき、この高さで置く）。
    private static let inputLineHeight = ceil(NSFont.preferredFont(forTextStyle: .body).boundingRectForFont.height)

    /// ⌫ のキーで届く文字。
    private static let deleteCharacter = "\u{7F}"

    /// 一覧に見えている行（畳んだ見出しの中の行を含まない）。
    private var visibleIDs: [Todo.ID] {
        kind.visibleTodoIDs(
            in: store, order: sortOrder, collapsedHeadings: collapsedHeadings, now: now, filter: filter,
            keeping: keptIDs)
    }

    /// 見えなくなった行を選択から外す。
    private func retainVisibleSelection() {
        var selected = TodoSelection(selection)
        selected.retainVisible(visibleIDs)
        if selected.ids != selection { selection = selected.ids }
    }

    /// 見出しは、Inbox を期限日順で並べているときだけ出す。
    private var showsHeadings: Bool {
        kind == .inbox && sortOrder == .dueDate
    }

    private func row(_ todo: Todo) -> some View {
        let isChecked = store.isShownCompleted(id: todo.id)
        let emphasis = dueEmphasis(of: todo, isChecked: isChecked)
        return TodoRowView(
            todo: todo, isChecked: isChecked, dueEmphasis: emphasis, now: now,
            isOutsideFilter: filter.isOutsideFilter(todo, keeping: keptIDs, now: now, calendar: store.calendar),
            onToggle: { store.toggleCompletion(id: todo.id) }
        )
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .listRowSeparator(.hidden)
        .listRowBackground(card(isSelected: selection.contains(todo.id), showsPastDueBar: emphasis == .pastDue))
        // ダブルクリックでリンクを開く。SwiftUI のジェスチャー（`simultaneousGesture` など）は、行のクリックを奪って
        // 選択できなくなる（タグつきの行や、テキストの上）ので、AppKit のイベントで見る。
        // ⌘クリックは複数選択に使うので、リンクを開く操作には使わない
        .background(
            SelectionHighlightRemover(onDoubleClick: {
                if let url = todo.openableTitleURL { NSWorkspace.shared.open(url) }
            })
        )
        .contextMenu {
            // 選択の中の行なら選択全体、外の行ならその1件だけが対象（選択は変えない）
            let targets = TodoSelection(selection).contextMenuTargets(rightClicked: todo.id)
            switch kind {
            case .inbox:
                Button(targets.count > 1 ? "選択した \(targets.count) 件を削除" : "削除", role: .destructive) {
                    store.delete(ids: targets)
                }
            case .archive:
                Button(PermanentDeleteConfirmation.menuTitle(count: targets.count), role: .destructive) {
                    pendingPermanentDeletion = targets
                }
            }
        }
    }

    /// 期限の強調は Inbox の行だけ。完了にした行（保留中を含む）には付けない。
    private func dueEmphasis(of todo: Todo, isChecked: Bool) -> TodoRowView.DueEmphasis {
        guard kind == .inbox, !isChecked else { return .none }
        return TodoRowView.DueEmphasis(heading: todo.dueHeading(now: now, calendar: store.calendar))
    }

    /// 見出し。左の矢印と見出しをクリックすると、畳む・開くを切り替える。横に、いま出ている行の数を出す。
    private func sectionHeader(_ section: DueSection) -> some View {
        let isCollapsed = collapsedHeadings.contains(section.heading)
        return Button {
            toggleCollapsed(section)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .frame(width: 12)
                Text(section.heading.label)
                    .font(.subheadline.weight(.semibold))
                Text("\(section.todos.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(section.heading.label)、\(section.todos.count)件、\(isCollapsed ? "畳んでいる" : "開いている")")
    }

    /// 畳むとき、その見出しの中の Todo を選択から外す（隠れた行に Space や ⌘⌫ が効かないようにするため）。
    /// 見出しの外の選択は残す。
    private func toggleCollapsed(_ section: DueSection) {
        var collapsed = collapsedHeadings
        if collapsed.contains(section.heading) {
            collapsed.remove(section.heading)
        } else {
            collapsed.insert(section.heading)
            let hidden = Set(section.todos.map(\.id))
            selection.subtract(hidden)
        }
        collapsedHeadings = collapsed
    }

    private var collapsedHeadings: Set<DueHeading> {
        get { Set(collapsedRaw.split(separator: ",").compactMap { DueHeading(rawValue: String($0)) }) }
        nonmutating set {
            collapsedRaw = DueHeading.allCases.filter(newValue.contains).map(\.rawValue).joined(separator: ",")
        }
    }

    /// どの Todo がどの見出しにいるか。見出しの移り変わりを見つけるために使う。
    private struct HeadingSnapshot: Equatable {
        let isInbox: Bool
        let headings: [Todo.ID: DueHeading]
        /// フィルタを変えて現れた行は、見出しが変わったのではないので、畳んだ見出しを開かない。
        let filter: TodoFilter
        /// 日付が変わって見出しが移った行も、操作の結果ではないので、畳んだ見出しを開かない。
        let today: CalendarDay
        let listMembershipRevision: Int
    }

    private var today: CalendarDay {
        CalendarDay(now, calendar: store.calendar)
    }

    private var headingSnapshot: HeadingSnapshot {
        var headings: [Todo.ID: DueHeading] = [:]
        if showsHeadings {
            for section in store.inboxSections(now: now, filter: filter, keeping: keptIDs) {
                for todo in section.todos { headings[todo.id] = section.heading }
            }
        }
        return HeadingSnapshot(
            isInbox: showsHeadings, headings: headings, filter: filter, today: today,
            listMembershipRevision: store.listMembershipRevision)
    }

    /// 行を1件ずつ浮かせるカード。上下にすき間を空けて、隣の行と区切る。
    /// 選んだ行は、カードにアクセントカラーを薄く重ね、縁を細く引く。塗りつぶすと色が強すぎるため
    /// （macOS の選択の背景は SelectionHighlightRemover で消している）。
    /// 期限切れの行は、左端に赤い細いバーを付ける。
    private func card(isSelected: Bool, showsPastDueBar: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return
            shape
            .fill(Self.cardBackground)
            .overlay {
                if isSelected {
                    shape.fill(Color.accentColor.opacity(0.12))
                    shape.strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1)
                }
            }
            .overlay(alignment: .leading) {
                if showsPastDueBar {
                    Rectangle().fill(Color.red).frame(width: 3)
                }
            }
            // バーがカードの丸い角からはみ出さないよう、重ねたものまとめてカードの形で切る
            .clipShape(shape)
            .shadow(color: .black.opacity(0.08), radius: 1.5, y: 1)
            .padding(.vertical, 3)
            .padding(.horizontal, 10)
    }

    /// カードの後ろのブルーグレー。カードより暗くして、カードを浮かせる。
    private static let listBackground = dynamicColor(
        light: NSColor(srgbRed: 0.93, green: 0.95, blue: 0.97, alpha: 1),
        dark: NSColor(srgbRed: 0.09, green: 0.10, blue: 0.12, alpha: 1))

    /// カードの色。ダークでは、システムのコントロールの背景色だと背景とほぼ同じ明るさになり
    /// カードが溶けるので、背景より一段明るいブルーグレーにする。
    private static let cardBackground = dynamicColor(
        light: .white,
        dark: NSColor(srgbRed: 0.17, green: 0.18, blue: 0.21, alpha: 1))

    private static func dynamicColor(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            })
    }

    private func updateRouter() {
        undoRouter.isNewTodoFieldEmptyAndFocused = isInputFocused && inputText.isEmpty
    }

    private var newTodoField: some View {
        HStack(spacing: 6) {
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
            TaggedTextField(
                text: $inputText, placeholder: "新しい Todo（⌘Enter で追加）", wraps: false,
                allTags: { store.todos.flatMap(\.tags) }, isFocused: $isInputFocused,
                onCommit: {
                    let result = NewTodoInput.submitAdding(inputText, to: store, tags: filter.tags)
                    inputText = result.text
                    if let added = result.added { kept.add(added) }
                },
                // Esc：一覧へフォーカスを戻す（選択はそのまま残る）
                onEscape: {
                    isInputFocused = false
                    isListFocused = true
                }
            )
            .frame(height: Self.inputLineHeight)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isInputFocused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
        }
    }
}

/// List の土台の NSTableView を探し、macOS が描く選択の背景を消す。
/// 選択の背景がカードの外にはみ出し、白いカードの上で選択中の白い文字が見えなくなるため、
/// 選択はカードの色で表す。選択そのもの（クリック・↑↓）は List のまま使う。
private struct SelectionHighlightRemover: NSViewRepresentable {
    /// 行の上でのダブルクリック。クリックそのものは消費しないので、行の選択には影響しない。
    let onDoubleClick: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDoubleClick: onDoubleClick)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            var current = view.superview
            while let candidate = current {
                if let tableView = candidate as? NSTableView {
                    tableView.selectionHighlightStyle = .none
                    return
                }
                current = candidate.superview
            }
        }
        context.coordinator.startMonitoring(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onDoubleClick = onDoubleClick
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stopMonitoring()
    }

    final class Coordinator {
        var onDoubleClick: () -> Void
        private var monitor: Any?

        init(onDoubleClick: @escaping () -> Void) {
            self.onDoubleClick = onDoubleClick
        }

        /// 自分の枠の中でのダブルクリックを見張る。イベントはそのまま通す。
        func startMonitoring(_ view: NSView) {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) {
                [weak self, weak view] event in
                if let self, let view, event.clickCount == 2, event.window === view.window,
                    !view.isHiddenOrHasHiddenAncestor
                {
                    let point = view.convert(event.locationInWindow, from: nil)
                    if view.bounds.contains(point) { onDoubleClick() }
                }
                return event
            }
        }

        func stopMonitoring() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        deinit { stopMonitoring() }
    }
}
