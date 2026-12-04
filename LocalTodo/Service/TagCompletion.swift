import Foundation

/// 入力欄で `#` を打ったときに出す、タグの候補の計算。状態を持たない関数だけで、ビューに依存しない。
/// `TaggedTextField`（`NSTextView`）が、打つたびに呼ぶ。
enum TagCompletion {
    /// カーソルがある、タグの入力中の語。
    struct Word: Equatable {
        /// 語全体の範囲。`#` から、次の空白の手前（なければ文末）まで。選んだとき、これを置き換える。
        /// カーソルが語の途中にあっても、語全体を置き換えるため、カーソルの後ろも含める。
        let range: NSRange
        /// `#` の直後からカーソルまで。候補を絞るのに使う（`#` だけなら空）。
        let query: String
    }

    /// 候補を選んだあとの文字列とカーソルの位置（UTF-16）。
    struct Replacement: Equatable {
        let text: String
        let cursor: Int
    }

    /// 候補の最大の件数。
    static let maxCandidates = 8

    /// `cursor`（UTF-16 の位置）がある、タグの入力中の語。ないときは nil。
    ///
    /// 語の始まり（`#` か `＃`）は、直前が文頭か空白のものだけ。`C#` のような語の途中の `#` や、
    /// URL の中の `#`、`##` で始まるものは、`TagParser` と同じくタグにならないので、nil にする。
    static func currentWord(in text: String, cursor: Int) -> Word? {
        let source = text as NSString
        guard cursor >= 0, cursor <= source.length else { return nil }
        var start = cursor
        while start > 0, !TagParser.isWhitespace(source.character(at: start - 1)) { start -= 1 }
        guard start < source.length, TagParser.isTagMark(source.character(at: start)), start < cursor else {
            return nil
        }
        if TagParser.urlRanges(in: text).contains(where: { NSLocationInRange(start, $0) }) { return nil }
        if start + 1 < source.length, TagParser.isTagMark(source.character(at: start + 1)) { return nil }
        var end = cursor
        while end < source.length, !TagParser.isWhitespace(source.character(at: end)) { end += 1 }
        return Word(
            range: NSRange(location: start, length: end - start),
            query: source.substring(with: NSRange(location: start + 1, length: cursor - start - 1)))
    }

    /// `word` で前方一致する既存のタグ。名前順で、`maxCandidates` 件まで。
    ///
    /// - Parameters:
    ///   - allTags: 既存のタグ（アーカイブも含む全 Todo）。同じタグ（`TagParser.isSameTag`）は、先にある書き方で1つにする。
    ///   - ownedTags: 候補から外すタグ。詳細ペインで、その Todo がすでに持つタグ。
    /// 前方一致は、`isSameTag` と同じく、半角英字の大文字・小文字を区別しない。
    /// 入力中の語と同じタグと、同じ文の中にすでにあるタグは、補う文字がない・重ねて付けても意味がないので外す。
    static func candidates(
        for word: Word, in text: String, allTags: [String], ownedTags: [String] = []
    ) -> [String] {
        let parsed = TagParser.parse(text)
        let typed = parsed.names.enumerated().compactMap { index, name -> String? in
            parsed.ranges[index].location == word.range.location ? nil : name
        }
        let folded = TagParser.foldASCIICase(word.query)
        var unique: [String] = []
        for name in allTags where !unique.contains(where: { TagParser.isSameTag($0, name) }) { unique.append(name) }
        return
            unique
            .filter { name in
                TagParser.foldASCIICase(name).hasPrefix(folded)
                    && !TagParser.isSameTag(name, word.query)
                    && !typed.contains { TagParser.isSameTag($0, name) }
                    && !ownedTags.contains { TagParser.isSameTag($0, name) }
            }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .prefix(maxCandidates)
            .map { $0 }
    }

    /// 候補 `name` を選んだあとの文字列。`word` の範囲全体を `#名前` に置き換え、続けて打てるよう空白を添える。
    /// 直後がすでに空白なら、足さない（空白が2つにならないように）。カーソルは、その空白の後ろに置く。
    /// 語の始まりが `＃` なら、`＃` のままにする。
    static func replace(_ word: Word, with name: String, in text: String) -> Replacement {
        let source = text as NSString
        let mark = source.substring(with: NSRange(location: word.range.location, length: 1))
        let end = word.range.location + word.range.length
        let hasSpaceAfter = end < source.length && TagParser.isWhitespace(source.character(at: end))
        let inserted = mark + name + (hasSpaceAfter ? "" : " ")
        let result = source.replacingCharacters(in: word.range, with: inserted)
        let cursor = word.range.location + (inserted as NSString).length + (hasSpaceAfter ? 1 : 0)
        return Replacement(text: result, cursor: cursor)
    }
}
