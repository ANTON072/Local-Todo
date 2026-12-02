import XCTest

@testable import LocalTodo

final class PersistenceSaveCallbackTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PersistenceSaveCallbackTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // 読み取り専用のままだと消せないので、権限を戻す
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try? FileManager.default.removeItem(at: directory)
    }

    func testSaveSuccessCallbackIsCalledOnMainThread() {
        let succeeded = expectation(description: "成功が知らされる")
        var calledOnMain = false
        let persistence = Persistence(directory: directory, saveDelay: 0)
        persistence.onSaveSuccess = {
            calledOnMain = Thread.isMainThread
            succeeded.fulfill()
        }

        persistence.saveNow([Todo(title: "保存する")])

        wait(for: [succeeded], timeout: 1)
        XCTAssertTrue(calledOnMain)
    }

    func testSaveSuccessCallbackIsCalledForScheduledSave() {
        let succeeded = expectation(description: "予約した保存の成功が知らされる")
        let persistence = Persistence(directory: directory, saveDelay: 0.05)
        persistence.onSaveSuccess = { succeeded.fulfill() }

        persistence.scheduleSave([Todo(title: "予約")])

        wait(for: [succeeded], timeout: 2)
    }

    func testSaveSuccessCallbackIsNotCalledOnFailure() throws {
        // 保存先を読み取り専用にして、書き込めなくする
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        let failed = expectation(description: "保存の失敗が知らされる")
        let notCalled = expectation(description: "成功は知らされない")
        notCalled.isInverted = true
        let persistence = Persistence(directory: directory, saveDelay: 0) { _ in
            failed.fulfill()
        }
        persistence.onSaveSuccess = { notCalled.fulfill() }

        persistence.saveNow([Todo(title: "保存できない")])

        wait(for: [failed, notCalled], timeout: 0.5)
    }

    func testSaveErrorCallbackIsNotCalledOnSuccess() {
        let notCalled = expectation(description: "失敗は知らされない")
        notCalled.isInverted = true
        let succeeded = expectation(description: "成功が知らされる")
        let persistence = Persistence(directory: directory, saveDelay: 0) { _ in
            notCalled.fulfill()
        }
        persistence.onSaveSuccess = { succeeded.fulfill() }

        persistence.saveNow([Todo(title: "保存する")])

        wait(for: [succeeded, notCalled], timeout: 0.5)
    }
}
