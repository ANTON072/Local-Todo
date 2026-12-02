import SwiftUI

/// 詳細ペインのタグ欄。持っているタグをチップで並べ、後ろに1行の入力欄を置く。
/// `#` なしの語（`仕事 読書`）も受け付ける。読み取りの規則は `TagParser.parseList`。
///
/// - 入力欄は、フォーカスが外れたときと ⌘Enter で確定する。⌘Enter のあともフォーカスは残す（続けて打てる）。
/// - タグにできなかった語は入力欄に残す。Esc で入力欄を空にする。別の Todo を選ぶ・詳細ペインを隠す・終了するときは、
///   残った語を捨てる（タグにできる語は確定する）。
/// - 入力欄が空のときのバックスペースで、最後のチップをすぐ外す（取り消しで戻せる）。
struct TagEditor: View {
    let store: TodoStore
    let undoRouter: UndoRouter
    let todo: Todo

    @State private var draft = ""
    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !todo.tags.isEmpty {
                ChipFlow(spacing: 6) {
                    ForEach(todo.tags, id: \.self) { tag in chip(tag) }
                }
            }
            inputField
        }
        .onChange(of: draft) { updateRouter() }
        .onChange(of: isFocused) {
            updateRouter()
            if !isFocused { commitDraft() }
        }
        // 別の Todo を選んだとき、詳細ペインを隠したとき、⌘Q で終了するときも、打ちかけのタグを確定する
        .onDisappear {
            commitDraft()
            undoRouter.isTagFieldEmptyAndFocused = false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            commitDraft()
            store.saveNow()
        }
    }

    private var inputField: some View {
        TaggedTextField(
            text: $draft, placeholder: "#タグ（⌘Enter で追加）", wraps: false,
            allTags: { store.todos.flatMap(\.tags) }, ownedTags: { todo.tags },
            isFocused: $isFocused,
            onCommit: { commitDraft() },
            onEscape: { draft = "" },
            onDeleteWhenEmpty: { isKeyRepeat in
                if Self.shouldRemoveLastTag(text: draft, isKeyRepeat: isKeyRepeat, hasMarkedText: false) {
                    store.removeLastTag(id: todo.id)
                }
            }
        )
        .padding(8)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(isFocused ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
        }
    }

    private func chip(_ tag: String) -> some View {
        Button {
            store.removeTag(id: todo.id, name: tag)
        } label: {
            HStack(spacing: 4) {
                Text("#\(tag)")
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .font(.caption)
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.accentColor.opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("#\(tag)を外す")
    }

    /// 入力欄の中身を確定し、タグにできなかった語だけを欄に戻す。空のときは何もしない。
    private func commitDraft() {
        guard !draft.isEmpty else { return }
        let rest = store.commitTags(id: todo.id, text: draft)
        if rest != draft { draft = rest }
    }

    /// バックスペースで最後のチップを外すか。欄が空で、キーリピートでも変換中でもないときだけ。
    /// 打った文字を長押しで消しているとき、空になった瞬間に続けてチップまで消えないようにするため。
    static func shouldRemoveLastTag(text: String, isKeyRepeat: Bool, hasMarkedText: Bool) -> Bool {
        text.isEmpty && !isKeyRepeat && !hasMarkedText
    }

    private func updateRouter() {
        undoRouter.isTagFieldEmptyAndFocused = isFocused && draft.isEmpty
    }
}

/// 幅に収まらなくなったら折り返して並べる。
private struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (subview, origin) in zip(subviews, result.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), origins)
    }
}
