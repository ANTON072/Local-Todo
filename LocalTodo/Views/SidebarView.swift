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
                    ForEach(tags) { tag in tagRow(tag) }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 160, ideal: 180)
    }

    /// 行を押すたびに、そのタグの選択と解除を切り替える。`List` の選択（Inbox・アーカイブ）には含めない。
    private func tagRow(_ tag: TagCount) -> some View {
        let isSelected = selectedTags.contains { TagParser.isSameTag($0, tag.name) }
        return Button {
            onToggleTag(tag.name)
        } label: {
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
