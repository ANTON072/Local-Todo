import SwiftUI

struct TodoRowView: View {
    let todo: Todo
    /// 見た目の上で完了か（保留中は、持っている状態と逆）。
    let isChecked: Bool
    /// 期限日の強調。Inbox の、まだ完了にしていない行だけに付ける（アーカイブと保留中には付けない）。
    var dueEmphasis: DueEmphasis = .none
    /// 「今日」を決める時刻。日付が変わったときに、行の期限の文字を書き直すため、呼んだ側から受け取る。
    var now: Date = .now
    /// フィルタの条件に合わないのに、直前の操作の結果を見失わないよう残している行か（「フィルタ対象外」）。
    var isOutsideFilter = false
    let onToggle: () -> Void

    /// 期限日の強調の種類。見出しの「期限切れ」「今日」に対応する。
    enum DueEmphasis {
        case none
        case pastDue
        case today

        init(heading: DueHeading) {
            switch heading {
            case .beforeToday: self = .pastDue
            case .today: self = .today
            case .afterToday, .noDueDate: self = .none
            }
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                checkbox
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isChecked ? "未完了に戻す" : "完了にする")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(todo.title)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .strikethrough(isChecked)
                        .foregroundStyle(isChecked ? .secondary : .primary)
                    if let url = todo.openableTitleURL {
                        // 長いタイトルが「…」で切れても、↗ は残す。普通のクリックは行の選択で、
                        // リンクは ↗・ダブルクリック・⌘O で開く
                        Button {
                            NSWorkspace.shared.open(url)
                        } label: {
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .help("ブラウザで開く")
                        .accessibilityLabel("リンクを開く")
                    }
                    if isOutsideFilter {
                        Spacer(minLength: 4)
                        Text("フィルタ対象外")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize()
                    }
                }
                let dueText = todo.dueDateRowText(now: now, calendar: .current)
                if dueText != nil || !todo.links.isEmpty || !todo.tags.isEmpty {
                    // 期限日のあとに、タグのチップを続ける。1行に収まらない分は右端で切る
                    // （折り返さないので、行の高さは1行か2行のどちらかになる）。
                    HStack(spacing: 6) {
                        if let dueText {
                            // 年をまたいだら書き方が変わるが、一覧は日付が変わるたびに描き直さないので、
                            // 年越しの瞬間だけ古い書き方が残る。次に描き直されたときに直る
                            HStack(spacing: 3) {
                                if dueEmphasis == .pastDue {
                                    Image(systemName: "exclamationmark.circle.fill")
                                }
                                Text(dueText)
                            }
                            .font(.caption)
                            .foregroundStyle(dueStyle)
                        }
                        if !todo.links.isEmpty {
                            Label("\(todo.links.count)", systemImage: "link")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("追加リンク \(todo.links.count) 件")
                        }
                        ForEach(todo.tags, id: \.self) { tag in
                            tagChip(tag)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    // 親から提案された幅を受け入れる領域（minWidth: 0）を作ってから切る。
                    // 指定しないと、枠がチップ列の幅まで広がり、右端で切れず、行の幅にも響く
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .clipped()
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func tagChip(_ tag: String) -> some View {
        Text("#\(tag)")
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .modifier(TagChipStyle())
    }

    private var dueStyle: Color {
        switch dueEmphasis {
        case .none: .secondary
        case .pastDue: .red
        case .today: .orange
        }
    }

    /// 完了は紫の塗りつぶし丸に白いチェック、未完了は空の丸。
    private var checkbox: some View {
        ZStack {
            if isChecked {
                Circle().fill(Color.accentColor)
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle().strokeBorder(Color(nsColor: .tertiaryLabelColor), lineWidth: 1.5)
            }
        }
        .frame(width: 18, height: 18)
        .contentShape(Circle())
    }
}

/// 一覧、詳細ペインのタグ欄、フィルタに出すタグチップの配色。
struct TagChipStyle: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Color.accentColor)
            .background(Color.accentColor.opacity(colorScheme == .dark ? 0.2 : 0.12), in: Capsule())
    }
}
