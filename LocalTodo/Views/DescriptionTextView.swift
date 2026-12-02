import AppKit
import SwiftUI

/// ディスクリプションの入力欄。`TextEditor` の代わりに `NSTextView` を使う。
/// `TextEditor` は、編集中の文字の一部（URL）だけをクリックできるリンクにできないため。
///
/// 書かれた `http(s)` の URL を、リンクの色と下線にする。装飾は表示だけで、保存するのは文字列だけ。
/// URL は ⌘クリックでブラウザで開く。普通のクリックはカーソルを置くだけ。
struct DescriptionTextView: NSViewRepresentable {
    /// 表示する文字列。外から変わったとき（アプリ全体の取り消しなど）は、中身を差し替える。
    let text: String
    /// 打つたびに呼ぶ。
    let onChange: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChange: onChange)
    }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1 を使う。URL の位置を文字単位で調べる（`layoutManager`）ため
        let textView = LinkTextView(usingTextLayoutManager: false)
        textView.delegate = context.coordinator
        textView.isRichText = false  // 貼り付けても、保存するのは文字列だけ
        textView.importsGraphics = false
        // URL の見た目は自前の判定（`LinkTitleFetcher.webLinkRanges(in:)`）で付ける。
        // 標準のリンク検出や `.link` 属性は、普通のクリックでも開いてしまう
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.string = text
        textView.decorate()

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.onChange = onChange
        guard let textView = scrollView.documentView as? LinkTextView else { return }
        // 自分の打鍵で戻ってきた同じ文字列では、何もしない（カーソル位置を動かさない）。
        // 変換中は触らない（未確定の文字が消えるため）
        guard textView.string != text, !textView.hasMarkedText() else { return }
        context.coordinator.isReplacing = true
        defer { context.coordinator.isReplacing = false }
        let selection = textView.selectedRange()
        textView.string = text
        let length = (text as NSString).length
        let location = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        textView.decorate()
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: (String) -> Void
        /// 外から差し替えている最中か。差し替えを打鍵として store に返さないため。
        var isReplacing = false
        /// この入力欄だけの取り消しの履歴。ウィンドウの履歴を使うと、別の Todo に切り替えたあとも
        /// 前の Todo の履歴が残ってしまう。入力欄は Todo ごとに作り直されるので、履歴も一緒に捨てられる。
        private let undo = UndoManager()

        init(onChange: @escaping (String) -> Void) {
            self.onChange = onChange
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            undo
        }

        func textDidChange(_ notification: Notification) {
            guard !isReplacing, let textView = notification.object as? LinkTextView else { return }
            textView.decorate()
            onChange(textView.string)
        }
    }
}

/// URL に装飾を付け、⌘クリックで開く `NSTextView`。
final class LinkTextView: NSTextView {
    /// 今の文字列にある URL。`decorate()` で更新する。
    private var links: [(range: NSRange, url: URL)] = []
    private static let hoverHint = "⌘クリックで開く"

    private var baseFont: NSFont { .preferredFont(forTextStyle: .body) }

    /// 文字全体を基本の見た目に戻してから、URL をリンクの色と下線にする。
    /// 変換中の文字（未確定）は装飾しない。確定すると `textDidChange` から呼び直される。
    func decorate() {
        guard !hasMarkedText(), let storage = textStorage else { return }
        links = LinkTitleFetcher.webLinkRanges(in: string)
        let full = NSRange(location: 0, length: storage.length)
        // 属性だけを変える。文字は変えないので、取り消しの履歴は壊れない
        storage.beginEditing()
        storage.addAttributes([.font: baseFont, .foregroundColor: NSColor.textColor], range: full)
        storage.removeAttribute(.underlineStyle, range: full)
        for link in links {
            storage.addAttributes(
                [
                    .foregroundColor: NSColor.linkColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ], range: link.range)
        }
        storage.endEditing()
        // リンクの直後に打つ文字が、リンクの見た目を引き継がないようにする
        typingAttributes = [.font: baseFont, .foregroundColor: NSColor.textColor]
    }

    /// 欄の中の点にある URL。URL の文字の上にあるときだけ返す（行末の余白は含めない）。
    private func link(at point: NSPoint) -> URL? {
        guard let layoutManager, let textContainer else { return nil }
        let origin = textContainerOrigin
        let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard layoutManager.numberOfGlyphs > 0 else { return nil }
        var fraction: CGFloat = 0
        let glyph = layoutManager.glyphIndex(for: local, in: textContainer, fractionOfDistanceThroughGlyph: &fraction)
        let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
        guard rect.contains(local) else { return nil }
        let index = layoutManager.characterIndexForGlyph(at: glyph)
        return links.first { NSLocationInRange(index, $0.range) }?.url
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if event.modifierFlags.contains(.command), let url = link(at: point), LinkTitleFetcher.isOpenable(url) {
            NSWorkspace.shared.open(url)
            return
        }
        super.mouseDown(with: event)
    }

    // MARK: ツールチップとカーソル

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self && area.userInfo?["hover"] != nil {
            removeTrackingArea(area)
        }
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self,
                userInfo: ["hover": true]))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        refreshHover(modifiers: event.modifierFlags)
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        refreshHover(modifiers: event.modifierFlags)
    }

    /// URL の上ではツールチップを出し、⌘を押している間だけカーソルを指の形にする。
    private func refreshHover(modifiers: NSEvent.ModifierFlags) {
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let isOverLink = link(at: point) != nil
        toolTip = isOverLink ? Self.hoverHint : nil
        if isOverLink, modifiers.contains(.command) {
            NSCursor.pointingHand.set()
        }
    }
}
