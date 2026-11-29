import SwiftUI

/// 詳細ペインの追加リンクの欄。一覧と、URL を足す入力欄。
/// 入力欄は、フォーカスが外れたときと ⌘Enter で確定する。URL でなければ足さず、文字を残す。
struct ExtraLinksField: View {
    let store: TodoStore
    let todo: Todo

    @State private var draft = ""
    @FocusState private var isDraftFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(todo.links) { link in
                ExtraLinkRow(store: store, todoID: todo.id, link: link)
            }
            TextField("", text: $draft, prompt: Text("https://…"))
                .textFieldStyle(.plain)
                .focused($isDraftFocused)
                .padding(8)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            isDraftFocused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
                }
                .onChange(of: isDraftFocused) {
                    if !isDraftFocused { commitDraft() }
                }
                .onKeyPress(.return, phases: .down) { press in
                    guard !isComposingText else { return .ignored }
                    if press.modifiers.contains(.command) { commitDraft() }
                    return .handled
                }
        }
        // 別の Todo を選んだとき、詳細ペインを隠したとき、⌘Q で終了するときも、打ちかけの URL を確定する
        .onDisappear { commitDraft() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            commitDraft()
            store.saveNow()
        }
    }

    private func commitDraft() {
        if store.addLink(id: todo.id, text: draft) { draft = "" }
    }

    /// 日本語入力で変換中（未確定の文字がある）か。変換中の Enter は、入力欄に任せる。
    private var isComposingText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}

/// 追加リンク1件の行。クリックでブラウザを開き、ダブルクリックで表示名を書き換える。右クリックでコピー・削除。
private struct ExtraLinkRow: View {
    let store: TodoStore
    let todoID: Todo.ID
    let link: TodoLink

    @State private var isEditing = false
    @State private var nameDraft = ""
    /// 編集を始めたときの表示名。`nameDraft` と違えば、打った。
    @State private var nameBase = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "link")
                .foregroundStyle(.secondary)
            if isEditing {
                TextField("", text: $nameDraft)
                    .textFieldStyle(.roundedBorder)
                    .focused($isNameFocused)
                    .onChange(of: isNameFocused) {
                        if !isNameFocused { commitName() }
                    }
                    .onKeyPress(.return, phases: .down) { press in
                        guard !isComposingText else { return .ignored }
                        if press.modifiers.contains(.command) { commitName() }
                        return .handled
                    }
                    .onKeyPress(.escape, phases: .down) { _ in
                        guard !isComposingText else { return .ignored }
                        isEditing = false
                        return .handled
                    }
            } else {
                Text(link.displayName)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .gesture(TapGesture(count: 2).onEnded(startEditing).exclusively(before: TapGesture().onEnded(open)))
                    .help(link.url.absoluteString)
            }
        }
        .contextMenu {
            Button("URL をコピー") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(link.url.absoluteString, forType: .string)
            }
            Button("削除", role: .destructive) {
                store.removeLink(id: todoID, linkID: link.id)
            }
        }
        // 詳細ペインを隠す・別の Todo を選ぶときは、書きかけの表示名を確定する
        .onDisappear { if isEditing { commitName() } }
        // ⌘Q で終了するときは onDisappear もフォーカスの変化も確実には起きないので、確定して書き切る
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            commitName()
            store.saveNow()
        }
    }

    private func open() {
        // 保存されていた値が別のスキームでも、ブラウザに渡さない
        guard LinkTitleFetcher.isOpenable(link.url) else { return }
        NSWorkspace.shared.open(link.url)
    }

    private func startEditing() {
        nameDraft = link.displayName
        nameBase = link.displayName
        isEditing = true
        isNameFocused = true
    }

    /// 書き換えを確定する。空にしたときは、元の表示名のままにする。
    /// 打っていないときは何もしない。編集中にページのタイトルが取得されていても、古い入力値で上書きしないため。
    private func commitName() {
        guard isEditing else { return }
        isEditing = false
        guard nameDraft != nameBase else { return }
        store.commitLinkName(id: todoID, linkID: link.id, text: nameDraft)
    }

    private var isComposingText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }
}
