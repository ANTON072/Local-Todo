import SwiftUI

/// 一覧の上に置く、フィルタの帯。左にキーワード欄、Inbox のときだけ右に「期限」メニュー。
/// 選んだ期限の範囲は、その下にチップで並べる。キーワードはキーワード欄の文字そのものが表示なので、チップにしない。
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
            if showsDueRanges, !filter.dueRanges.isEmpty { chips }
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

    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(TodoFilter.DueRange.allCases.filter(filter.dueRanges.contains), id: \.self) { range in
                Button {
                    filter.dueRanges.remove(range)
                } label: {
                    HStack(spacing: 4) {
                        Text(range.label)
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(range.label)を外す")
            }
        }
    }

    private func binding(for range: TodoFilter.DueRange) -> Binding<Bool> {
        Binding(
            get: { filter.dueRanges.contains(range) },
            set: { isOn in
                if isOn { filter.dueRanges.insert(range) } else { filter.dueRanges.remove(range) }
            })
    }
}
