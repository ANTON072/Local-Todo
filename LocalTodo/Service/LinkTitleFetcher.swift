import Foundation
import LinkPresentation

/// タイトルの URL の判定と抜き出し（状態を持たない関数）と、ページのタイトルの取得。
enum LinkTitleFetcher {
    /// ページのタイトルを取得する関数。取れなかったときは throw する（`TodoStore` に渡して、テストでは偽物にする）。
    typealias PageTitleFetcher = @Sendable (URL) async throws -> String

    /// 取得できなかったことを表す（タイトルがなかった場合）。
    struct NoPageTitleError: Error {}

    /// 取得を打ち切るまでの秒数。
    static let fetchTimeout: TimeInterval = 10

    /// `LinkPresentation` でページのタイトルを取得する。オフライン・打ち切り・エラー・タイトルなしは throw する。
    /// ブラウザのログイン状態（Cookie）は使わないので、ログインが要るページは本物のタイトルを取れない。
    static let fetchPageTitle: PageTitleFetcher = { url in
        let provider = LPMetadataProvider()
        provider.timeout = fetchTimeout
        return try await withCheckedThrowingContinuation { continuation in
            provider.startFetchingMetadata(for: url) { metadata, error in
                if let title = metadata?.title {
                    continuation.resume(returning: title)
                } else {
                    continuation.resume(throwing: error ?? NoPageTitleError())
                }
            }
        }
    }

    /// 取れなかったときにタイトルにするドメイン名。`host` を小文字にして、先頭の `www.` だけを外す。
    /// ポート・ユーザー情報は含めない。`m.` やサブドメインは別のサイトのことがあるので外さない。
    /// 日本語ドメインは punycode のまま（まれで、標準の関数だけでは戻しにくい。リンクは URL のまま残る）。
    static func domainName(of url: URL) -> String {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return url.absoluteString }
        return host.hasPrefix("www.") && host.count > 4 ? String(host.dropFirst(4)) : host
    }

    /// 追加リンクの表示名の初期値（ページのタイトルが取れるまで、取れなければそのまま使う）。
    /// 「ドメイン名/最後のパス要素」。クエリ・フラグメント・末尾のスラッシュは除き、パスがなければドメイン名だけ。
    static func initialDisplayName(of url: URL) -> String {
        let domain = domainName(of: url)
        guard let last = url.pathComponents.last(where: { $0 != "/" }) else { return domain }
        return "\(domain)/\(last)"
    }

    /// タイトルから抜き出した URL と、そのあとのタイトル。
    struct ExtractedLink: Equatable {
        /// 抜き出した URL。URL がなければ nil。
        let url: URL?
        let title: String
        /// タイトル全体が URL だったか（ページのタイトルを取得して置き換える対象か）。
        var isWholeTitle = false
    }

    /// タイトルの中の最初の URL を抜き出す。URL がなければ、`url` は nil で、`title` は入力そのまま。
    ///
    /// - タイトル全体が URL のときは、`title` も URL のまま（#23 でページのタイトルに置き換える）。
    /// - 一部が URL のときは、その URL と直後の空白（連続する分すべて。改行も含む）を取り除き、
    ///   前後の空白を取ったものを `title` にする。2つ目以降の URL は文字として残す
    ///   （タイトルのリンクは1件に1つまで。残しておけば、あとから追加リンクに写せる）。
    static func extract(from text: String) -> ExtractedLink {
        let source = text as NSString
        guard let match = webLinkRanges(in: text).first else { return ExtractedLink(url: nil, title: text) }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if (source.substring(with: match.range)) == trimmed {
            return ExtractedLink(url: match.url, title: trimmed, isWholeTitle: true)
        }

        var end = match.range.location + match.range.length
        while end < source.length, isWhitespace(source.character(at: end)) { end += 1 }
        let rest = NSMutableString(string: text)
        rest.deleteCharacters(in: NSRange(location: match.range.location, length: end - match.range.location))
        return ExtractedLink(url: match.url, title: (rest as String).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 詳細ペインのリンク欄に書かれた文字列を URL にする。
    /// 前後の空白を除いた全体が1つの `http(s)://` の URL のときだけ URL を返し、
    /// それ以外（スキームなし・`ftp`・文字が混ざる）は nil。
    static func parseLinkField(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = webLinkRanges(in: trimmed).first,
            (trimmed as NSString).substring(with: match.range) == trimmed
        else { return nil }
        return match.url
    }

    /// ブラウザに渡してよい URL か。`file:` や `mailto:` を開くと、ファイルやメールアプリが起動してしまうので、
    /// 保存されていた値が別のスキームでも開かないように、開く直前にも確かめる。
    static func isOpenable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// URL とみなすのは、書かれた文字が `http://` か `https://` で始まるものだけ。
    /// `NSDataDetector` は `example.com` のようなドメインだけの文字、メール、`ftp`・`file`・`tel` も
    /// 検出するが、`main.rs` のようなファイル名らしい文字列をリンクにしたり、`file:` を開いたりしないため、
    /// スキームを書いたものに限る。範囲（`NSRange`）は、渡した文字列全体での UTF-16 のオフセット。
    /// タイトルの抜き出し・リンク欄の判定・ディスクリプションの装飾が、同じ規則を使う。
    static func webLinkRanges(in text: String) -> [(range: NSRange, url: URL)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let source = text as NSString
        return detector.matches(in: text, range: NSRange(location: 0, length: source.length)).compactMap { match in
            guard let url = match.url, isOpenable(url) else { return nil }
            let written = source.substring(with: match.range).lowercased()
            guard written.hasPrefix("http://") || written.hasPrefix("https://") else { return nil }
            return (match.range, url)
        }
    }

    private static func isWhitespace(_ character: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(character) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }
}
