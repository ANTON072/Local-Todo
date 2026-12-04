import SwiftUI

/// 一覧の上に置く、フィルタの帯。左にキーワード欄、Inbox のときだけ右に「期限」メニュー。
/// 選んだ期限の範囲とタグは、その下にチップで並べる。キーワードはキーワード欄の文字そのものが表示なので、チップにしない。
struct FilterBar: View {
    @Binding var filter: TodoFilter
    /// 期限の範囲は Inbox だけ。
    let showsDueRanges: Bool
    var isSearchFocused: FocusState<Bool>.Binding
    /// キーワード欄で Esc を押したとき。キーワードを空にしたあと、一覧へフォーカスを戻すのは呼んだ側に任せる。
    let onExitSearch: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                searchField
                if showsDueRanges { dueRangeMenu }
            }
            if hasChips { chips }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("キーワード（⌘F）", text: $filter.keyword)
                .textFieldStyle(.plain)
                .focused(isSearchFocused)
                .onKeyPress(.escape, phases: .down) { _ in
                    filter.keyword = ""
                    onExitSearch()
                    return .handled
                }
            if !filter.keyword.isEmpty {
                Button {
                    filter.keyword = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("キーワードを消す")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(
                    isSearchFocused.wrappedValue ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: 1)
        }
    }

    private var dueRangeMenu: some View {
        Menu {
            ForEach(TodoFilter.DueRange.allCases, id: \.self) { range in
                Toggle(range.label, isOn: binding(for: range))
            }
        } label: {
            Label("期限", systemImage: "calendar")
        }
        .menuIndicator(.visible)
        .fixedSize()
        .help("期限の範囲で絞る（複数選ぶと、どれかに当てはまるものを出す）")
    }

    /// 期限の範囲は Inbox だけ。タグは Inbox とアーカイブの両方。
    private var hasChips: Bool {
        (showsDueRanges && !filter.dueRanges.isEmpty) || !filter.tags.isEmpty
    }

    private var chips: some View {
        HStack(spacing: 6) {
            if showsDueRanges {
                ForEach(TodoFilter.DueRange.allCases.filter(filter.dueRanges.contains), id: \.self) { range in
                    chip(range.label, removeLabel: "\(range.label)を外す") { filter.dueRanges.remove(range) }
                }
            }
            ForEach(filter.tags, id: \.self) { name in
                chip("#\(name)", removeLabel: "#\(name)を外す", isTag: true) { filter.removeTag(name) }
            }
        }
    }

    private func chip(_ title: String, removeLabel: String, isTag: Bool = false, onRemove: @escaping () -> Void)
        -> some View
    {
        Button(action: onRemove) {
            let label = HStack(spacing: 4) {
                Text(title)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            if isTag {
                label.modifier(TagChipStyle())
            } else {
                label.background(Color.accentColor.opacity(0.15), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(removeLabel)
    }

    private func binding(for range: TodoFilter.DueRange) -> Binding<Bool> {
        Binding(
            get: { filter.dueRanges.contains(range) },
            set: { isOn in
                if isOn { filter.dueRanges.insert(range) } else { filter.dueRanges.remove(range) }
            })
    }
}
