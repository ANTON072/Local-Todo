import Foundation

/// 一覧を絞る条件。条件どうしは AND。空の条件は「その条件では絞らない」。
struct TodoFilter: Equatable {
    /// フィルタの条件の1つ「期限の範囲」。Inbox だけで使う。
    /// 今週は、今日を含む週の日曜から土曜まで。過ぎた日も入るので、期限切れ・今日と重なる。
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

        func contains(_ dueDate: CalendarDay?, now: Date, calendar: Calendar) -> Bool {
            guard let dueDate else { return self == .noDueDate }
            let today = CalendarDay(now, calendar: calendar)
            switch self {
            case .overdue: return dueDate < today
            case .today: return dueDate == today
            case .thisWeek:
                let week = Self.thisWeek(of: today, calendar: calendar)
                return week.start <= dueDate && dueDate <= week.end
            case .noDueDate: return false
            }
        }

        /// 今日を含む週の、日曜と土曜。月や年をまたぐので、日付の計算はカレンダーに任せる。
        /// 週の始まりは、地域の設定によらず日曜にする。
        private static func thisWeek(of today: CalendarDay, calendar: Calendar) -> (
            start: CalendarDay, end: CalendarDay
        ) {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            let todayStart = today.date(calendar: calendar)
            let daysSinceSunday = gregorian.component(.weekday, from: todayStart) - 1
            let sunday = gregorian.date(byAdding: .day, value: -daysSinceSunday, to: todayStart) ?? todayStart
            let saturday = gregorian.date(byAdding: .day, value: 6, to: sunday) ?? sunday
            return (CalendarDay(sunday, calendar: calendar), CalendarDay(saturday, calendar: calendar))
        }
    }

    /// 選んだ期限の範囲。どれかに当てはまればよい（OR）。空なら期限では絞らない。
    var dueRanges: Set<DueRange> = []
    /// 入力したままの文字。照合のときに、空白で区切って全語を含むものを探す。
    var keyword = ""
    /// 選んだタグ。すべてを持つ Todo だけが合う（AND）。同じタグかどうかは `TagParser.isSameTag` で決める。
    /// 選んだ順に並べ、同じタグは重ねない（`toggleTag`）。
    var tags: [String] = []

    /// 効いている条件がないか。空白だけのキーワードは条件にしない。
    var isEmpty: Bool {
        dueRanges.isEmpty && !hasKeyword && tags.isEmpty
    }

    /// キーワードが効いているか。
    var hasKeyword: Bool {
        !Self.terms(of: keyword).isEmpty
    }

    /// キーワードかタグが効いているか。アーカイブの「条件に合う n 件を完全に削除」の出し分けに使う
    /// （アーカイブには期限の範囲がない）。
    var hasKeywordOrTags: Bool {
        hasKeyword || !tags.isEmpty
    }

    /// そのタグを選んでいるか。
    func isTagSelected(_ name: String) -> Bool {
        tags.contains { TagParser.isSameTag($0, name) }
    }

    /// そのタグの選択と解除を切り替える。選ぶときは末尾に足す。
    mutating func toggleTag(_ name: String) {
        if isTagSelected(name) {
            removeTag(name)
        } else {
            tags.append(name)
        }
    }

    /// そのタグを外す。選んでいなければ何もしない。
    mutating func removeTag(_ name: String) {
        tags.removeAll { TagParser.isSameTag($0, name) }
    }

    /// 選んでいるタグの名前を、変えたあとの名前に置き換える。選んだ位置は変えない。
    /// 統合で、すでに選んでいる別のタグと同じ名前になるときは、1つにする。選んでいなければ何もしない。
    mutating func renameTag(_ old: String, to new: String) {
        guard isTagSelected(old) else { return }
        var renamed: [String] = []
        for tag in tags {
            if TagParser.isSameTag(tag, old) || TagParser.isSameTag(tag, new) {
                if !renamed.contains(where: { TagParser.isSameTag($0, new) }) { renamed.append(new) }
            } else {
                renamed.append(tag)
            }
        }
        tags = renamed
    }

    func matches(_ todo: Todo, now: Date, calendar: Calendar) -> Bool {
        matchesDueRange(todo, now: now, calendar: calendar) && matchesKeyword(todo) && matchesTags(todo)
    }

    /// 「フィルタ対象外」か。`keeping` に入っていて、条件に合わない Todo だけが真になる。
    /// 一覧の行に「フィルタ対象外」と出すかどうかの判定に使う。
    func isOutsideFilter(_ todo: Todo, keeping: Set<Todo.ID>, now: Date, calendar: Calendar) -> Bool {
        keeping.contains(todo.id) && !matches(todo, now: now, calendar: calendar)
    }

    private func matchesDueRange(_ todo: Todo, now: Date, calendar: Calendar) -> Bool {
        dueRanges.isEmpty || dueRanges.contains { $0.contains(todo.dueDate, now: now, calendar: calendar) }
    }

    /// 選んだタグをすべて持つか。選んでいなければ、タグでは絞らない。
    private func matchesTags(_ todo: Todo) -> Bool {
        tags.allSatisfy { selected in todo.tags.contains { TagParser.isSameTag($0, selected) } }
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
        /// 古い保存値にはない。ないときはタグなしとして読む。
        var tags: [String]?
    }

    init(storedValue: String) {
        guard let data = storedValue.data(using: .utf8),
            let stored = try? JSONDecoder().decode(Stored.self, from: data)
        else { return }
        dueRanges = DueRange.set(storedValue: stored.dueRanges)
        keyword = stored.keyword
        tags = stored.tags ?? []
    }

    var storedValue: String {
        let stored = Stored(dueRanges: DueRange.storedValue(of: dueRanges), keyword: keyword, tags: tags)
        guard let data = try? JSONEncoder().encode(stored) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
