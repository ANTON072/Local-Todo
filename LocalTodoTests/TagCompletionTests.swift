import XCTest

@testable import LocalTodo

/// タグの候補の判定（入力中の語・候補の絞り込み・置き換え）のテスト。
/// 位置はすべて `NSRange`／UTF-16 の位置で渡す（`NSTextView` に合わせる）。
final class TagCompletionTests: XCTestCase {
    /// 既存のタグ。アーカイブも含む全 Todo のタグを、Todo の並び順に並べたもの。
    private let existing = ["仕事", "仕入れ", "Work", "買い物"]

    private func word(_ text: String, cursor: Int) -> TagCompletion.Word? {
        TagCompletion.currentWord(in: text, cursor: cursor)
    }

    private func candidates(
        _ query: String, text: String? = nil, all: [String]? = nil, owned: [String] = []
    ) -> [String] {
        let typed = text ?? "#" + query
        // 入力の末尾にカーソルがある想定
        let current = word(typed, cursor: (typed as NSString).length)!
        return TagCompletion.candidates(
            for: current, in: typed, allTags: all ?? existing, ownedTags: owned)
    }

    // MARK: - 入力中の語（Issue のケース）

    func testWordAtEnd() {
        let text = "企画書 #仕"
        let result = word(text, cursor: 6)

        XCTAssertEqual(result?.query, "仕")
        XCTAssertEqual(result?.range, NSRange(location: 4, length: 2))
    }

    func testHashOnlyIsEmptyWord() {
        let result = word("企画書 #", cursor: 5)

        XCTAssertEqual(result?.query, "")
        XCTAssertEqual(result?.range, NSRange(location: 4, length: 1))
    }

    func testNoHashIsNoWord() {
        XCTAssertNil(word("企画書", cursor: 3))
    }

    func testHashAfterLetterIsNoWord() {
        XCTAssertNil(word("C#", cursor: 2))
    }

    func testHashInsideURLIsNoWord() {
        let text = "https://example.com/#top"

        XCTAssertNil(word(text, cursor: (text as NSString).length))
    }

    func testFullWidthHash() {
        let result = word("＃仕", cursor: 2)

        XCTAssertEqual(result?.query, "仕")
        XCTAssertEqual(result?.range, NSRange(location: 0, length: 2))
    }

    func testCursorInMiddleOfWordUsesTextUpToCursorAndWholeRange() {
        let result = word("企画書 #仕事", cursor: 6)

        XCTAssertEqual(result?.query, "仕")
        XCTAssertEqual(result?.range, NSRange(location: 4, length: 3))
    }

    // MARK: - 入力中の語（境目）

    func testCursorBeforeHashIsNoWord() {
        XCTAssertNil(word("企画書 #仕", cursor: 4))
    }

    func testCursorAfterSpaceIsNoWord() {
        XCTAssertNil(word("#仕 ", cursor: 3))
    }

    func testWordEndsAtFollowingSpace() {
        let result = word("#仕 事", cursor: 2)

        XCTAssertEqual(result?.query, "仕")
        XCTAssertEqual(result?.range, NSRange(location: 0, length: 2))
    }

    func testWordAtStartOfText() {
        let result = word("#仕", cursor: 2)

        XCTAssertEqual(result?.query, "仕")
        XCTAssertEqual(result?.range, NSRange(location: 0, length: 2))
    }

    func testWordAfterNewline() {
        let result = word("資料\n#仕", cursor: 5)

        XCTAssertEqual(result?.query, "仕")
        XCTAssertEqual(result?.range, NSRange(location: 3, length: 2))
    }

    func testWordAfterFullWidthSpace() {
        let result = word("資料　#仕", cursor: 5)

        XCTAssertEqual(result?.query, "仕")
    }

    func testSecondTagIsTheCurrentWord() {
        let result = word("#仕事 #買", cursor: 6)

        XCTAssertEqual(result?.query, "買")
        XCTAssertEqual(result?.range, NSRange(location: 4, length: 2))
    }

    func testEmptyTextIsNoWord() {
        XCTAssertNil(word("", cursor: 0))
    }

    // MARK: - 候補（Issue のケース）

    func testPrefixMatchSortedByName() {
        // 漢字の並びは環境のロケールで変わるので、順序は `localizedStandardCompare` と等しいことを確かめる
        let result = candidates("仕")
        XCTAssertEqual(Set(result), ["仕入れ", "仕事"])
        XCTAssertEqual(result, result.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    func testPrefixMatchIgnoresASCIICase() {
        XCTAssertEqual(candidates("wo"), ["Work"])
    }

    func testEmptyQueryReturnsAll() {
        let result = candidates("")

        XCTAssertEqual(result.count, 4)
        XCTAssertEqual(Set(result), Set(existing))
    }

    func testFullyTypedTagIsExcluded() {
        XCTAssertEqual(candidates("買い物"), [])
    }

    func testNoMatchReturnsEmpty() {
        XCTAssertEqual(candidates("x"), [])
    }

    func testTagAlreadyInSentenceIsExcluded() {
        XCTAssertEqual(candidates("仕", text: "#仕事 #仕"), ["仕入れ"])
    }

    func testTagAlreadyOwnedByTodoIsExcluded() {
        XCTAssertEqual(candidates("", owned: ["買い物"]).contains("買い物"), false)
        XCTAssertEqual(candidates("", owned: ["買い物"]).count, 3)
    }

    func testDuplicateByCaseKeepsFirstSpelling() {
        XCTAssertEqual(candidates("", all: ["Work", "work"]), ["Work"])
    }

    func testDuplicateByCaseKeepsFirstSpellingWhenLowercaseFirst() {
        XCTAssertEqual(candidates("", all: ["work", "Work"]), ["work"])
    }

    func testLimitsToEightCandidates() {
        let tags = (1...10).map { String(format: "t%02d", $0) }

        XCTAssertEqual(candidates("", all: tags), (1...8).map { String(format: "t%02d", $0) })
    }

    // MARK: - 候補（境目）

    func testExactlyEightCandidatesAreAllShown() {
        let tags = (1...8).map { String(format: "t%02d", $0) }

        XCTAssertEqual(candidates("", all: tags).count, 8)
    }

    func testNineCandidatesAreCutToEight() {
        let tags = (1...9).map { String(format: "t%02d", $0) }

        XCTAssertEqual(candidates("", all: tags).count, 8)
    }

    func testLimitIsAppliedAfterSorting() {
        // 配列で後ろにあっても、名前順で先頭なら残る
        let tags = (2...10).map { String(format: "t%02d", $0) } + ["t01"]

        XCTAssertEqual(candidates("", all: tags).first, "t01")
    }

    func testNoTagsReturnsEmpty() {
        XCTAssertEqual(candidates("", all: []), [])
    }

    func testTypedTagMatchedIgnoringCaseIsExcluded() {
        XCTAssertEqual(candidates("work"), [])
    }

    func testTypedTagExcludedButLongerTagStays() {
        // `仕事` と打ち終えても、`仕事術` のような前方一致する別のタグは残る
        XCTAssertEqual(candidates("仕事", all: ["仕事", "仕事術"]), ["仕事術"])
    }

    func testQueryDoesNotMatchInTheMiddle() {
        XCTAssertEqual(candidates("事"), [])
    }

    func testFullWidthLetterIsNotCaseFolded() {
        XCTAssertEqual(candidates("ｗ", all: ["Ｗork", "work"]), [])
    }

    func testMidWordCursorOffersOtherTags() {
        // `#仕|事` のとき、カーソルまでの `仕` で絞る
        let text = "#仕事"
        let current = word(text, cursor: 2)!
        let result = TagCompletion.candidates(for: current, in: text, allTags: existing, ownedTags: [])

        XCTAssertTrue(result.contains("仕入れ"))
    }

    // MARK: - 置き換え（Issue のケース）

    func testReplaceAtEndAddsSpace() {
        let text = "企画書 #仕"
        let current = word(text, cursor: 6)!
        let result = TagCompletion.replace(current, with: "仕事", in: text)

        XCTAssertEqual(result.text, "企画書 #仕事 ")
        XCTAssertEqual(result.cursor, 8)
    }

    func testReplaceDoesNotDoubleExistingSpace() {
        let text = "企画書 #仕 メモ"
        let current = word(text, cursor: 6)!
        let result = TagCompletion.replace(current, with: "仕事", in: text)

        XCTAssertEqual(result.text, "企画書 #仕事 メモ")
        // 足さなかった空白（もとからある空白）の後ろ
        XCTAssertEqual(result.cursor, 8)
    }

    func testReplaceWholeWordWhenCursorInMiddle() {
        let text = "企画書 #仕事"
        let current = word(text, cursor: 6)!
        let result = TagCompletion.replace(current, with: "仕入れ", in: text)

        XCTAssertEqual(result.text, "企画書 #仕入れ ")
        XCTAssertEqual(result.cursor, 9)
    }

    // MARK: - 置き換え（境目）

    func testReplaceHashOnly() {
        let text = "#"
        let current = word(text, cursor: 1)!
        let result = TagCompletion.replace(current, with: "Work", in: text)

        XCTAssertEqual(result.text, "#Work ")
        XCTAssertEqual(result.cursor, 6)
    }

    func testReplaceKeepsFullWidthHash() {
        let text = "＃仕"
        let current = word(text, cursor: 2)!
        let result = TagCompletion.replace(current, with: "仕事", in: text)

        XCTAssertEqual(result.text, "＃仕事 ")
    }

    func testReplaceUsesCandidateSpelling() {
        let text = "#wo"
        let current = word(text, cursor: 3)!
        let result = TagCompletion.replace(current, with: "Work", in: text)

        XCTAssertEqual(result.text, "#Work ")
    }

    func testReplaceKeepsTextBeforeAndAfter() {
        let text = "前 #仕 後"
        let current = word(text, cursor: 4)!
        let result = TagCompletion.replace(current, with: "仕事", in: text)

        XCTAssertEqual(result.text, "前 #仕事 後")
        XCTAssertEqual(result.cursor, 6)
    }

    func testReplaceBeforeNewlineDoesNotAddSpace() {
        // 直後が改行（空白類）のときも、空白は足さない
        let text = "#仕\n次"
        let current = word(text, cursor: 2)!
        let result = TagCompletion.replace(current, with: "仕事", in: text)

        XCTAssertEqual(result.text, "#仕事\n次")
    }
}
