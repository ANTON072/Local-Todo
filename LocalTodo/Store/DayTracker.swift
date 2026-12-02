import Foundation
import Observation

/// 2つの時刻のあいだで、日付が変わったか。
enum DayChange {
    /// `calendar` のタイムゾーンでの日付が違えば変わった。時計が戻って前の日になったときも、変わったとする。
    static func hasChanged(from: Date, to: Date, calendar: Calendar) -> Bool {
        CalendarDay(from, calendar: calendar) != CalendarDay(to, calendar: calendar)
    }
}

/// 「いま何日か」を持つ。日付が変わったときだけ `now` を取り直し、それを読んでいるビューを描き直させる。
///
/// 見出し・期限の強調・行の期限の文字・フィルタの期限の範囲・期限切れバッジは、どれも「今日」で決まる。
/// 画面を描くたびに `.now` を取り直すだけだと、アプリを開いたまま日付が変わっても、何かを操作するまで古いままになる。
/// 日付だけが決め手なので、`now` は日付が変わった時点の時刻のままでよい。
@Observable
final class DayTracker {
    /// 最後に日付が変わったと分かった時点の時刻。
    private(set) var now: Date

    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let clock: () -> Date

    init(calendar: Calendar, clock: @escaping () -> Date = { .now }) {
        self.calendar = calendar
        self.clock = clock
        now = clock()
    }

    /// 日付が変わっていれば `now` を取り直す。変わっていなければ何もしない（スリープからの復帰でも呼ぶため）。
    /// 変わったかどうかを返す。
    @discardableResult
    func refreshIfDayChanged() -> Bool {
        let current = clock()
        guard DayChange.hasChanged(from: now, to: current, calendar: calendar) else { return false }
        now = current
        return true
    }
}
