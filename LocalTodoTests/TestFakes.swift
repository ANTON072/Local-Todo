import Foundation

/// 時間を進めたら動く偽のタイマー。`now` も同じ時間で進む。
@MainActor
final class FakeGraceTimer {
    private struct Entry {
        let id: Int
        let fireAt: TimeInterval
        let action: () -> Void
    }

    private let start: Date
    private var elapsed: TimeInterval = 0
    private var entries: [Entry] = []
    private var nextID = 0
    /// 直近に予約された待ち時間。
    private(set) var lastDelay: TimeInterval?

    init(start: Date) {
        self.start = start
    }

    var now: Date {
        start.addingTimeInterval(elapsed)
    }

    /// 予約されていて、まだ動いても取り消されてもいないものの数。
    var activeCount: Int {
        entries.count
    }

    func schedule(after delay: TimeInterval, _ action: @escaping () -> Void) -> () -> Void {
        let id = nextID
        nextID += 1
        lastDelay = delay
        entries.append(Entry(id: id, fireAt: elapsed + delay, action: action))
        return { [weak self] in
            MainActor.assumeIsolated {
                self?.entries.removeAll { $0.id == id }
            }
        }
    }

    /// 時間を進め、期限が来たものを早い順に動かす。動かす間に増えたものも、期限が来ていれば動かす。
    func advance(by seconds: TimeInterval) {
        let target = elapsed + seconds
        while let next = entries.filter({ $0.fireAt <= target + 1e-9 }).min(by: { $0.fireAt < $1.fireAt }) {
            elapsed = max(elapsed, next.fireAt)
            entries.removeAll { $0.id == next.id }
            next.action()
        }
        elapsed = target
    }
}

/// ページタイトルの取得の偽物。要求を記録し、テストが好きなときに結果（成功・失敗）を返す。
@MainActor
final class FakePageTitleFetcher {
    struct Failure: Error {}

    private(set) var requests: [URL] = []
    private var continuations: [CheckedContinuation<String, Error>] = []

    func fetch(_ url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            requests.append(url)
            continuations.append(continuation)
        }
    }

    func succeed(_ index: Int, with title: String) {
        continuations[index].resume(returning: title)
    }

    func fail(_ index: Int) {
        continuations[index].resume(throwing: Failure())
    }

    /// 要求が `count` 件になるまで待つ（最大およそ2秒）。
    func waitForRequests(_ count: Int) async {
        for _ in 0..<200 where requests.count < count {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
