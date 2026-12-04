import XCTest

@testable import LocalTodo

final class PersistenceAlertTests: XCTestCase {
    // MARK: - 読み込みの結果

    func testFileShowsNoAlert() {
        XCTAssertNil(LoadAlert(loadSource: .file))
    }

    func testNoFileShowsNoAlert() {
        XCTAssertNil(LoadAlert(loadSource: .noFile))
    }

    func testBackupShowsBackupAlert() {
        XCTAssertEqual(LoadAlert(loadSource: .backup), .backup)
    }

    func testUnreadableShowsUnreadableAlert() {
        XCTAssertEqual(LoadAlert(loadSource: .unreadable), .unreadable)
    }

    // MARK: - 保存の結果の列

    func testRepeatedFailuresShowAlertOnlyOnce() {
        XCTAssertEqual(alerts(for: [.failure, .failure, .failure]), [true, false, false])
    }

    func testFailureAfterSuccessShowsAlertAgain() {
        XCTAssertEqual(alerts(for: [.failure, .success, .failure]), [true, false, true])
    }

    func testSuccessBeforeFirstFailureStillShowsAlert() {
        XCTAssertEqual(alerts(for: [.success, .failure]), [false, true])
    }

    func testFailureAfterConsecutiveSuccessesShowsAlertOnce() {
        XCTAssertEqual(
            alerts(for: [.failure, .success, .success, .failure, .failure]),
            [true, false, false, true, false])
    }

    // MARK: - ヘルパー

    private enum SaveResult {
        case success
        case failure
    }

    /// 保存の結果を順に渡し、そのたびにアラートを出すかを返す。
    private func alerts(for results: [SaveResult]) -> [Bool] {
        var tracker = SaveAlertTracker()
        return results.map {
            switch $0 {
            case .failure: return tracker.saveFailed()
            case .success:
                tracker.saveSucceeded()
                return false
            }
        }
    }
}
