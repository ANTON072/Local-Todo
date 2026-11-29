import SwiftUI

/// 選んだ Todo を編集するフォーム。保存ボタンはなく、変更は自動で保存する。
///
/// 選んだ Todo が変わるたびに作り直す（呼ぶ側で `.id(todoID)` を付ける）。
/// 作り直すとき、古い側の `onDisappear` で打ちかけのタイトルを確定するので、
/// 確定した変更は元の Todo に入り、新しく選んだ Todo には入らない。
struct TodoDetailView: View {
    let store: TodoStore
    let todoID: Todo.ID

    var body: some View {
        if let todo = store.todos.first(where: { $0.id == todoID }) {
            TodoForm(store: store, todo: todo)
        } else {
            DetailPlaceholder()
        }
    }
}

/// 何も選んでいないとき（と、選択中の Todo が消えたとき）の表示。
struct DetailPlaceholder: View {
    var body: some View {
        Text("Todo を選択してください")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TodoForm: View {
    let store: TodoStore
    let todo: Todo

    @State private var titleDraft: String
    /// タイトル欄に最後に合わせた（初期値・確定・取り消しや取得結果の反映）文字列。`titleDraft` と違えば、打った（未確定）。
    @State private var titleBase: String
    @State private var linkDraft: String
    /// リンク欄に最後に合わせた（初期値・確定・取り消しの反映）文字列。`linkDraft` と違えば、打った（未確定）。
    @State private var linkBase: String
    @FocusState private var isTitleFocused: Bool
    @FocusState private var isLinkFocused: Bool

    init(store: TodoStore, todo: Todo) {
        self.store = store
        self.todo = todo
        _titleDraft = State(initialValue: todo.title)
        _titleBase = State(initialValue: todo.title)
        _linkDraft = State(initialValue: todo.titleURL?.absoluteString ?? "")
        _linkBase = State(initialValue: todo.titleURL?.absoluteString ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            field("タイトル") { titleField }
            field("タイトルのリンク") { linkField }
            field("期限日") { DueDateField(store: store, todo: todo) }
            field("追加リンク") { ExtraLinksField(store: store, todo: todo) }
            field("ディスクリプション", fillsHeight: true) { descriptionField }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // 取り消し・やり直しや、ページのタイトルの取得でタイトルが変わったとき、打っていなければ欄の表示も合わせる
        // （フォーカスが残っていても合わせる。古い表示のまま確定し直すと、取得したタイトルが URL に戻るため）
        .onChange(of: todo.title) {
            if !isTitleEdited { syncTitleDraft() }
        }
        // タイトルの確定や取り消し・やり直しでリンクが変わったとき、打っていなければ欄の表示も合わせる
        .onChange(of: todo.titleURL) {
            if !isLinkEdited { syncLinkDraft() }
        }
        // 一覧で別の Todo を選んだとき、詳細ペインを隠したときも、フォーカスが外れたとみなして確定する
        .onDisappear {
            commitTitle()
            commitLink()
        }
        // ⌘Q で終了するときは onDisappear もフォーカスの変化も確実には起きない。
        // App 側の終了時の保存（saveNow）と通知を受ける順が決まっていないので、確定したあと自分でも書き切る
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            commitTitle()
            commitLink()
            store.saveNow()
        }
    }

    private func field<Content: View>(
        _ label: String, fillsHeight: Bool = false, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            content()
        }
        .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .top)
    }

    // 長いタイトルは折り返して全体を見せる（一覧の行は「…」で切っている）。
    // #19 で TaggedTextField に置き換えるまでのつなぎ。
    private var titleField: some View {
        TextField("", text: $titleDraft, axis: .vertical)
            .textFieldStyle(.plain)
            .focused($isTitleFocused)
            .padding(8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isTitleFocused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
            }
            .onChange(of: isTitleFocused) {
                if !isTitleFocused { commitTitle() }
            }
            // Enter だけでは何もしない（改行も入れない）。日本語入力の変換確定と区別するため。
            // 変換中は、確定の Enter を入力欄に渡す
            .onKeyPress(.return, phases: .down) { press in
                guard !isComposingText else { return .ignored }
                if press.modifiers.contains(.command) { commitTitle() }
                return .handled
            }
            .onKeyPress(.escape, phases: .down) { _ in
                guard !isComposingText else { return .ignored }
                syncTitleDraft()
                return .handled
            }
    }

    /// タイトルのリンクの欄。URL を貼る・書き換える・消せる。確定はフォーカスが外れたときと ⌘Enter。
    /// `http(s)://` で始まる URL でなければ確定せず、欄を今の値に戻す。空にして確定するとリンクを外す。
    private var linkField: some View {
        HStack(spacing: 6) {
            TextField("", text: $linkDraft, prompt: Text("https://…"))
                .textFieldStyle(.plain)
                .focused($isLinkFocused)
                .padding(8)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isLinkFocused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
                }
                .onChange(of: isLinkFocused) {
                    if !isLinkFocused { commitLink() }
                }
                // フォーカスが入ったとき、欄の表示が古ければ（タイトルの確定でリンクが変わっていたとき）合わせる
                .onChange(of: isLinkFocused) {
                    if isLinkFocused, !isLinkEdited { syncLinkDraft() }
                }
                .onKeyPress(.return, phases: .down) { press in
                    guard !isComposingText else { return .ignored }
                    if press.modifiers.contains(.command) { commitLink() }
                    return .handled
                }
                .onKeyPress(.escape, phases: .down) { _ in
                    guard !isComposingText else { return .ignored }
                    syncLinkDraft()
                    return .handled
                }
            if let url = todo.openableTitleURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                }
                .buttonStyle(.plain)
                .help("ブラウザで開く")
                .accessibilityLabel("リンクを開く")
            }
        }
    }

    private var descriptionField: some View {
        TextEditor(text: descriptionBinding)
            .font(.body)
            .scrollContentBackground(.hidden)
            .padding(4)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
            .overlay(alignment: .topLeading) {
                if todo.descriptionText.isEmpty {
                    Text("ディスクリプションを追加")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .allowsHitTesting(false)
                }
            }
    }

    /// 1文字打つたびに store へ入れる。手は加えない。ファイルへの書き込みは store が待ってまとめる。
    private var descriptionBinding: Binding<String> {
        Binding(
            get: { todo.descriptionText },
            set: { newValue in
                var updated = todo
                updated.descriptionText = newValue
                // 打鍵は入力欄の標準の取り消しに任せ、取り消しの履歴には載せない
                store.update(updated, registersUndo: false)
            }
        )
    }

    /// タイトル欄に打った（未確定の）文字があるか。
    private var isTitleEdited: Bool {
        titleDraft != titleBase
    }

    /// 欄を今のタイトルに合わせる。
    private func syncTitleDraft() {
        titleDraft = todo.title
        titleBase = todo.title
    }

    /// 打った文字を確定し、結果（整えたあとの文字列）を欄に戻す。空で確定できなかったときは元のタイトルに戻る。
    /// 打っていないときは何もしない。取得したタイトルが欄に合わされる前に確定し直すと、
    /// 古い URL で上書きして、再び取得してしまうため。
    private func commitTitle() {
        guard isTitleEdited else { return }
        let shown = store.commitTitle(id: todo.id, text: titleDraft)
        titleDraft = shown
        titleBase = shown
    }

    /// リンク欄に打った（未確定の）文字があるか。
    private var isLinkEdited: Bool {
        linkDraft != linkBase
    }

    /// 欄を今のリンクに合わせる。
    private func syncLinkDraft() {
        let current = todo.titleURL?.absoluteString ?? ""
        linkDraft = current
        linkBase = current
    }

    /// 打った文字を確定し、結果を欄に戻す。URL でなかったときは、今のリンクに戻る。
    /// 打っていないときは何もしない。タイトルの確定でリンクが変わったあとに、古い表示で上書きしないため
    /// （⌘Q や詳細ペインを閉じるときは、タイトルの確定のすぐあとにここが呼ばれ、欄の表示はまだ古い）。
    private func commitLink() {
        guard isLinkEdited else { return }
        let shown = store.commitTitleURL(id: todo.id, text: linkDraft)
        linkDraft = shown
        linkBase = shown
    }

    /// 日本語入力で変換中（未確定の文字がある）か。変換中の Enter・Esc は、入力欄に任せる。
    private var isComposingText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}

/// 期限日の欄。期限なしなら「期限日を追加」だけ、期限があれば日付ボタンと × を並べる。
/// 「今日」ボタンは置かない。カレンダーは今日を選んだ状態で開くので、今日はそのままクリックすればよい。
private struct DueDateField: View {
    let store: TodoStore
    let todo: Todo

    @State private var isCalendarShown = false

    var body: some View {
        HStack(spacing: 8) {
            if let dueDate = todo.dueDate {
                Button(dueDate.label) { isCalendarShown = true }
                    .popover(isPresented: $isCalendarShown, arrowEdge: .bottom) { calendarPopover }
                Spacer(minLength: 0)
                Button {
                    store.removeDueDate(id: todo.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("期限日を外す")
                .accessibilityLabel("期限日を外す")
            } else {
                Button("期限日を追加") { isCalendarShown = true }
                    .popover(isPresented: $isCalendarShown, arrowEdge: .bottom) { calendarPopover }
                Spacer(minLength: 0)
            }
        }
    }

    /// 開くたびに作り直されるので、選ばれた日は、期限があればその日、なければ今日になる。
    private var calendarPopover: some View {
        let today = CalendarDay(.now, calendar: store.calendar)
        return MonthCalendar(selected: todo.dueDate ?? today, today: today, calendar: store.calendar) { day in
            store.setDueDay(id: todo.id, day: day)
            isCalendarShown = false
        }
        .padding(12)
    }
}
