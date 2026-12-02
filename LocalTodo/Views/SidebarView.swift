import SwiftUI

struct SidebarView: View {
    @Binding var selection: TodoListKind
    /// Inbox の横に出す、期限切れの件数。0件のときは出さない。
    let overdueCount: Int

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
        }
        .navigationSplitViewColumnWidth(min: 160, ideal: 180)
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
