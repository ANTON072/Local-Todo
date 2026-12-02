import Foundation

/// サイドバーの名前の変更で打たれた文字列の検査。状態を持たない。
enum TagNameValidator {
    enum Result: Equatable {
        /// 使える名前（先頭の `#`／`＃` を外したあと）。
        case valid(String)
        /// 今の名前と完全に同じ（大文字小文字も含めて）。何も変えない。
        case unchanged
        case invalid(Reason)
    }

    enum Reason: Equatable {
        case empty
        case containsWhitespace
        case containsHash

        /// 入力欄の下に出す理由。
        var message: String {
            switch self {
            case .empty: "空にできません"
            case .containsWhitespace, .containsHash: "空白や # は使えません"
            }
        }
    }

    /// 先頭の `#`／`＃` は1つだけ外す。空になる名前、空白を含む名前、`#`／`＃` を含む名前は使えない
    /// （`TagParser.parseList` と同じ規則）。
    static func validate(_ input: String, current: String) -> Result {
        var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = name.first, first == "#" || first == "＃" { name.removeFirst() }
        if name.isEmpty { return .invalid(.empty) }
        if name.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }) {
            return .invalid(.containsWhitespace)
        }
        if name.contains(where: { $0 == "#" || $0 == "＃" }) { return .invalid(.containsHash) }
        return name == current ? .unchanged : .valid(name)
    }
}
