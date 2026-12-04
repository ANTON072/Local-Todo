import SwiftUI

struct SidebarView: View {
    @Binding var selection: TodoListKind
    /// Inbox の横に出す、期限切れの件数。0件のときは出さない。
    let overdueCount: Int
    /// タグ一覧。今の画面の Todo から集計したもの（`TodoStore.tagList`）。
    let tags: [TagCount]
    /// フィルタで選んでいるタグ。
    let selectedTags: [String]
    /// タグの行を押したとき。選択と解除を切り替える。
    let onToggleTag: (String) -> Void
    /// タグを持つ Todo の件数（アーカイブを含む全体）。名前の変更・削除の影響範囲を見せるために使う。
    let impact: (String) -> TagUsage
    /// 名前を変えると統合になるとき、統合先のタグの書き方。ならなければ nil。
    let mergeTarget: (_ old: String, _ new: String) -> String?
    /// 名前の変更を確定する。
    let onRenameTag: (_ old: String, _ new: String) -> Void
    /// タグの削除を確定する。
    let onDeleteTag: (String) -> Void

    var body: some View {
        List(selection: optionalSelection) {
            ForEach(TodoListKind.allCases, id: \.self) { kind in
                HStack {
                    Label(kind.title, systemImage: kind.systemImage)
                    if kind == .inbox, overdueCount > 0 {
                        Spacer()
                        overdueBadge
                    }
                }
                .tag(kind)
            }
            if !tags.isEmpty {
                Section("タグ") {
                    ForEach(tags) { tag in
                        TagRow(
                            tag: tag, isSelected: isSelected(tag), onToggle: { onToggleTag(tag.name) },
                            impact: impact, mergeTarget: mergeTarget, onRename: onRenameTag,
                            onDelete: onDeleteTag)
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 320)
    }

    private func isSelected(_ tag: TagCount) -> Bool {
        selectedTags.contains { TagParser.isSameTag($0, tag.name) }
    }

    private var overdueBadge: some View {
        Text("\(overdueCount)")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.red, in: Capsule())
            .accessibilityLabel("期限切れ \(overdueCount) 件")
    }

    /// List の選択は nil を取りうるが、どちらか一方を必ず選んでおくため、nil は受け付けない。
    private var optionalSelection: Binding<TodoListKind?> {
        Binding(
            get: { selection },
            set: { newValue in
                if let newValue { selection = newValue }
            }
        )
    }
}

/// タグ一覧の1行。押すと選択と解除を切り替え、右クリックで「名前を変更」「削除」を出す。
/// `List` の選択（Inbox・アーカイブ）には含めない。
private struct TagRow: View {
    let tag: TagCount
    let isSelected: Bool
    let onToggle: () -> Void
    let impact: (String) -> TagUsage
    let mergeTarget: (String, String) -> String?
    let onRename: (String, String) -> Void
    let onDelete: (String) -> Void

    @State private var isRenaming = false
    @State private var isConfirmingDelete = false

    var body: some View {
        Button(action: onToggle) {
            HStack {
                Label("#\(tag.name)", systemImage: isSelected ? "checkmark.circle.fill" : "tag")
                    .labelStyle(.titleAndIcon)
                Spacer()
                Text("\(tag.count)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("#\(tag.name)、\(tag.count)件")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button("名前を変更") { isRenaming = true }
            Button("削除", role: .destructive) { isConfirmingDelete = true }
        }
        .popover(isPresented: $isRenaming, arrowEdge: .trailing) {
            TagRenamePopover(
                name: tag.name, impact: impact(tag.name), mergeTarget: mergeTarget,
                onRename: { newName in
                    isRenaming = false
                    onRename(tag.name, newName)
                })
        }
        .alert("#\(tag.name) を削除", isPresented: $isConfirmingDelete) {
            Button("削除", role: .destructive) { onDelete(tag.name) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(Self.deleteMessage(name: tag.name, impact: impact(tag.name)))
        }
    }

    /// 「#仕事 を 5 件の Todo から外します（うちアーカイブ 2 件）。Todo は消えません。」
    static func deleteMessage(name: String, impact: TagUsage) -> String {
        "#\(name) を \(impact.total) 件の Todo から外します\(archivedNote(impact))。Todo は消えません。"
    }

    /// アーカイブが0件のときは出さない。
    static func archivedNote(_ impact: TagUsage) -> String {
        impact.archived > 0 ? "（うちアーカイブ \(impact.archived) 件）" : ""
    }
}

/// 名前の変更の入力。確定は Enter か「変更」、取り消しは Esc かポップオーバーの外のクリック。
private struct TagRenamePopover: View {
    let name: String
    let impact: TagUsage
    let mergeTarget: (String, String) -> String?
    let onRename: (String) -> Void

    @State private var draft: String

    init(
        name: String, impact: TagUsage, mergeTarget: @escaping (String, String) -> String?,
        onRename: @escaping (String) -> Void
    ) {
        self.name = name
        self.impact = impact
        self.mergeTarget = mergeTarget
        self.onRename = onRename
        _draft = State(initialValue: name)
    }

    private var input: TagNameValidator.Result {
        TagNameValidator.validate(draft, current: name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                TextField("", text: $draft, prompt: Text("タグの名前"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                    .onSubmit(commit)
                Button("変更", action: commit)
                    .disabled(validName == nil)
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(isInvalid ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
    }

    private var validName: String? {
        if case .valid(let new) = input { return new }
        return nil
    }

    private var isInvalid: Bool {
        if case .invalid = input { return true }
        return false
    }

    /// 不正なときはその理由。そうでなければ、反映先の件数と、統合になるときはその予告。
    private var detail: String {
        if case .invalid(let reason) = input { return reason.message }
        var text = "\(impact.total) 件に反映\(TagRow.archivedNote(impact))"
        if let new = validName, let target = mergeTarget(name, new) {
            text += "／#\(target) に統合します"
        }
        return text
    }

    private func commit() {
        guard let new = validName else { return }
        onRename(new)
    }
}
