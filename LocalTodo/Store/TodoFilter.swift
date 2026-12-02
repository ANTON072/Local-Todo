import Foundation

/// 一覧を絞る条件。条件どうしは AND。空の条件は「その条件では絞らない」。
struct TodoFilter: Equatable {
    /// フィルタの条件の1つ「期限の範囲」。Inbox だけで使う。
    /// 4つは互いに重ならない（今週は、今日と期限切れを含まない）。
    enum DueRange: String, CaseIterable {
        case overdue
        case today
        case thisWeek
        case noDueDate

        var label: String {
            switch self {
            case .overdue: "期限切れ"
            case .today: "今日"
            case .thisWeek: "今週"
            case .noDueDate: "期限なし"
            }
        }

        /// `@AppStorage` に保つ形。範囲の名前をカンマでつなぐ。
        static func storedValue(of ranges: Set<DueRange>) -> String {
            allCases.filter(ranges.contains).map(\.rawValue).joined(separator: ",")
        }

        /// 保存値から戻す。読めない部分（空・未知の名前）だけを捨て、知っている部分は残す。
        static func set(storedValue: String) -> Set<DueRange> {
            Set(storedValue.split(separator: ",").compactMap { DueRange(rawValue: String($0)) })
        }

        /// 今週に入る日数。明日から数えて、今日+7日まで。
        static let thisWeekDays = 7

        func contains(_ dueDate: CalendarDay?, now: Date, calendar: Calendar) -> Bool {
            guard let dueDate else { return self == .noDueDate }
            let today = CalendarDay(now, calendar: calendar)
            switch self {
            case .overdue: return dueDate < today
            case .today: return dueDate == today
            case .thisWeek: return today < dueDate && dueDate <= Self.lastDayOfThisWeek(from: today, calendar: calendar)
            case .noDueDate: return false
            }
        }

        /// 今週の最後の日（今日+7日）。月や年をまたぐので、日付の計算はカレンダーに任せる。
        private static func lastDayOfThisWeek(from today: CalendarDay, calendar: Calendar) -> CalendarDay {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            let start = today.date(calendar: calendar)
            let last = gregorian.date(byAdding: .day, value: thisWeekDays, to: start) ?? start
            return CalendarDay(last, calendar: calendar)
        }
    }

    /// 選んだ期限の範囲。どれかに当てはまればよい（OR）。空なら期限では絞らない。
    var dueRanges: Set<DueRange> = []
    /// 入力したままの文字。照合のときに、空白で区切って全語を含むものを探す。
    var keyword = ""

    /// 効いている条件がないか。空白だけのキーワードは条件にしない。
    var isEmpty: Bool {
        dueRanges.isEmpty && !hasKeyword
    }

    /// キーワードが効いているか。アーカイブの「表示中の n 件を完全に削除」の出し分けに使う。
    var hasKeyword: Bool {
        !Self.terms(of: keyword).isEmpty
    }

    func matches(_ todo: Todo, now: Date, calendar: Calendar) -> Bool {
        matchesDueRange(todo, now: now, calendar: calendar) && matchesKeyword(todo)
    }

    private func matchesDueRange(_ todo: Todo, now: Date, calendar: Calendar) -> Bool {
        dueRanges.isEmpty || dueRanges.contains { $0.contains(todo.dueDate, now: now, calendar: calendar) }
    }

    /// タイトルとディスクリプションを合わせた文字の中に、どの語も含まれるか。タグは対象にしない。
    private func matchesKeyword(_ todo: Todo) -> Bool {
        let terms = Self.terms(of: keyword)
        guard !terms.isEmpty else { return true }
        let text = Self.normalized(todo.title + "\n" + todo.descriptionText)
        return terms.allSatisfy { text.contains($0) }
    }

    /// 空白（全角を含む）で区切った語。大文字小文字と全角半角は同じものとして扱う。
    private static func terms(of keyword: String) -> [String] {
        normalized(keyword).components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
}

// `@AppStorage` に保つ形。JSON の文字列にする。読めない値は条件なし、未知の期限の範囲はその分だけ捨てる。
extension TodoFilter {
    private struct Stored: Codable {
        var dueRanges: String
        var keyword: String
    }

    init(storedValue: String) {
        guard let data = storedValue.data(using: .utf8),
            let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        dueRanges = DueRange.set(storedValue: stored.dueRanges)
        keyword = stored.keyword
    }

    var storedValue: String {
        let stored = Stored(dueRanges: DueRange.storedValue(of: dueRanges), keyword: keyword)
        guard let data = try? JSONEncoder().encode(stored) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
