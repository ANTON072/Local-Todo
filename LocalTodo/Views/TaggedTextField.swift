import AppKit
import SwiftUI

/// `#タグ` を強調し、`#` を打つとタグの候補を出す入力欄。`NSTextView` を包む。
/// SwiftUI の `TextField` では、文字の一部にだけ色を付けられないため。
///
/// - 入力のたびに `TagParser` で `#タグ` の範囲を求め、アクセントカラーを付ける。タグチップと同じ色にして、
///   「タグになる」ことが分かるようにする。装飾は表示だけで、保存するのは文字列だけ。
/// - ⌘Enter で `onCommit` を呼ぶ。Enter だけでは何もしない（改行も入れない）。日本語入力の変換確定の Enter で、
///   誤って登録されないようにするため。変換中のキーは、日本語入力に任せる。
/// - 候補は、開いた直後は何も選ばない。↓ で選び始め、↑↓ で動かす。Tab・Enter は、候補を選んでいるときだけ
///   候補に使う（選んでいなければ、Tab は次の欄へ、Enter は何もしない）。Esc は、候補が開いているあいだは候補を閉じるだけ。
///   候補を選ぶと、`#仕` が `#仕事 ` になる。
/// - 変換中も、未確定の文字を入力中の語に含めて候補を出す。ただし、候補をキーで選べるのは確定したあと
///   （変換中の ↑↓・Enter・Tab は日本語入力のもの）。
struct TaggedTextField: NSViewRepresentable {
    @Binding var text: String
    /// 欄が空のときに薄く出す文字。
    var placeholder = ""
    /// 長い文字を折り返して、高さを伸ばすか。false なら1行のまま、横にスクロールする。
    var wraps = false
    /// 候補にする既存のタグ。打つたびに呼ぶ（アーカイブも含む全 Todo のタグ）。
    var allTags: () -> [String] = { [] }
    /// 候補から外すタグ。詳細ペインで、その Todo がすでに持つタグ。
    var ownedTags: () -> [String] = { [] }
    /// 欄にフォーカスがあるか。外から true にすると欄にフォーカスを移し、false にすると外す。
    @Binding var isFocused: Bool
    /// ⌘Enter。
    var onCommit: () -> Void = {}
    /// 候補が閉じているときの Esc。
    var onEscape: () -> Void = {}
    /// 欄が空のときのバックスペース。引数はキーリピート（長押し）かどうか。
    var onDeleteWhenEmpty: ((_ isKeyRepeat: Bool) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1 を使う。高さを求める（`layoutManager`）ため
        let textView = TaggedNSTextView(usingTextLayoutManager: false)
        textView.coordinator = context.coordinator
        textView.delegate = context.coordinator
        textView.isRichText = false  // 貼り付けても、保存するのは文字列だけ
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.placeholder = placeholder
        configureWrapping(textView)
        textView.string = text
        textView.decorate()

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let textView = scrollView.documentView as? TaggedNSTextView else { return }
        textView.placeholder = placeholder
        configureWrapping(textView)

        // 自分の打鍵で戻ってきた同じ文字列では、何もしない（カーソル位置を動かさない）。
        // 変換中は触らない（未確定の文字が消えるため）
        if textView.string != text, !textView.hasMarkedText() {
            coordinator.isReplacing = true
            let selection = textView.selectedRange()
            textView.string = text
            let length = (text as NSString).length
            let location = min(selection.location, length)
            textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
            textView.decorate()
            coordinator.isReplacing = false
            coordinator.refreshCandidates()
        }

        // 外からのフォーカスの要求。欄の状態と食い違うときだけ動かす
        let hasFocus = textView.window?.firstResponder === textView
        if isFocused != hasFocus {
            DispatchQueue.main.async {
                guard let window = textView.window else { return }
                if isFocused, window.firstResponder !== textView {
                    window.makeFirstResponder(textView)
                } else if !isFocused, window.firstResponder === textView {
                    window.makeFirstResponder(nil)
                }
            }
        }
    }

    /// 折り返すときは、欄の幅で折り返して縦に伸ばす。折り返さないときは1行で、横に伸ばす。
    private func configureWrapping(_ textView: TaggedNSTextView) {
        guard let container = textView.textContainer else { return }
        if wraps {
            textView.isHorizontallyResizable = false
            container.widthTracksTextView = true
        } else {
            textView.isHorizontallyResizable = true
            container.widthTracksTextView = false
            container.containerSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let textView = nsView.documentView as? TaggedNSTextView,
            let layoutManager = textView.layoutManager, let container = textView.textContainer
        else { return nil }
        let lineHeight = ceil(layoutManager.defaultLineHeight(for: textView.baseFont))
        guard wraps else { return CGSize(width: proposal.width ?? 100, height: lineHeight) }
        let width = max(proposal.width ?? 200, 1)
        container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container).height
        return CGSize(width: width, height: max(lineHeight, ceil(used)))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TaggedTextField
        /// 外から差し替えている最中か。差し替えを打鍵として返さないため。
        var isReplacing = false
        /// この入力欄だけの取り消しの履歴。ウィンドウの履歴を使うと、別の Todo に切り替えたあとも
        /// 前の Todo の履歴が残ってしまう。入力欄は Todo ごとに作り直されるので、履歴も一緒に捨てられる。
        private let undo = UndoManager()
        private var popup: CandidatePopup?
        private var word: TagCompletion.Word?
        private(set) var candidates: [String] = []
        private(set) var selectedIndex: Int?
        /// Esc で閉じたあと、次の入力まで開き直さない。
        private var isDismissed = false

        init(_ parent: TaggedTextField) {
            self.parent = parent
        }

        var isPopupOpen: Bool { !candidates.isEmpty }

        func undoManager(for view: NSTextView) -> UndoManager? {
            undo
        }

        func textDidChange(_ notification: Notification) {
            guard !isReplacing, let textView = notification.object as? TaggedNSTextView else { return }
            textView.decorate()
            isDismissed = false
            parent.text = textView.string
            refreshCandidates()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            refreshCandidates()
        }

        func focusChanged(_ focused: Bool) {
            if !focused { closePopup() }
            if parent.isFocused != focused { parent.isFocused = focused }
        }

        // MARK: 候補

        /// カーソルの位置の語から、候補を出し直す。変換中も、未確定の文字を含めて出す。
        func refreshCandidates() {
            guard !isReplacing, let textView = currentTextView, textView.window?.firstResponder === textView else {
                return closePopup()
            }
            let selection = textView.selectedRange()
            guard !isDismissed, selection.length == 0,
                let word = TagCompletion.currentWord(in: textView.string, cursor: selection.location)
            else { return closePopup() }
            let found = TagCompletion.candidates(
                for: word, in: textView.string, allTags: parent.allTags(), ownedTags: parent.ownedTags())
            guard !found.isEmpty else { return closePopup() }
            if found != candidates { selectedIndex = nil }
            self.word = word
            candidates = found
            showPopup(under: selection.location)
        }

        weak var scrollViewTextView: TaggedNSTextView?

        private var currentTextView: TaggedNSTextView? { scrollViewTextView }

        private func showPopup(under location: Int) {
            guard let textView = currentTextView else { return }
            if popup == nil {
                popup = CandidatePopup(owner: textView) { [weak self] index in _ = self?.pick(at: index) }
            }
            popup?.show(names: candidates, selected: selectedIndex, characterIndex: location)
        }

        func closePopup() {
            popup?.close()
            popup = nil
            candidates = []
            selectedIndex = nil
            word = nil
        }

        /// Esc で候補を閉じる。次の入力まで開き直さない。
        func dismissPopup() {
            isDismissed = true
            closePopup()
        }

        /// ↓ なら true、↑ なら false。動かしたら true を返す。
        func moveSelection(down: Bool) -> Bool {
            guard isPopupOpen else { return false }
            let count = candidates.count
            switch (selectedIndex, down) {
            case (nil, true): selectedIndex = 0
            case (nil, false): return false
            case (let index?, true): selectedIndex = (index + 1) % count
            case (let index?, false): selectedIndex = (index - 1 + count) % count
            }
            popup?.show(
                names: candidates, selected: selectedIndex,
                characterIndex: currentTextView?.selectedRange().location ?? 0)
            return true
        }

        /// 選んでいる候補を入れる。選んでいなければ false。
        func pickSelected() -> Bool {
            guard let index = selectedIndex else { return false }
            return pick(at: index)
        }

        /// 候補を入れる。クリックで選んだときも、これを使う。
        func pick(at index: Int) -> Bool {
            guard candidates.indices.contains(index), let word,
                let textView = currentTextView
            else { return false }
            let result = TagCompletion.replace(word, with: candidates[index], in: textView.string)
            closePopup()
            // 語の範囲だけを置き換える（欄全体を置き換えると、取り消しの履歴が粗くなる）
            let before = textView.string as NSString
            let insertedLength = (result.text as NSString).length - (before.length - word.range.length)
            let inserted = (result.text as NSString).substring(
                with: NSRange(location: word.range.location, length: insertedLength))
            if textView.shouldChangeText(in: word.range, replacementString: inserted) {
                textView.replaceCharacters(in: word.range, with: inserted)
                textView.setSelectedRange(NSRange(location: result.cursor, length: 0))
                textView.didChangeText()
            }
            return true
        }
    }
}

/// クリックを受けるラベル。パネルは非アクティブのままなので、欄のフォーカスは動かない。
private final class ClickableLabel: NSTextField {
    var onClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// 候補を、カーソルの下に出す小さなパネル。キー入力は取らず（欄のフォーカスを奪わない）、クリックで候補を選べる。
private final class CandidatePopup {
    let owner: TaggedNSTextView
    private let panel: NSPanel
    private let stack = NSStackView()
    private let onPick: (Int) -> Void

    init(owner: TaggedNSTextView, onPick: @escaping (Int) -> Void) {
        self.owner = owner
        self.onPick = onPick
        panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        stack.wantsLayer = true
        stack.layer?.cornerRadius = 8
        stack.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        stack.layer?.borderWidth = 1
        stack.layer?.borderColor = NSColor.separatorColor.cgColor
        panel.contentView = stack
    }

    func show(names: [String], selected: Int?, characterIndex: Int) {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, name) in names.enumerated() {
            let label = ClickableLabel(labelWithString: "#\(name)")
            label.onClick = { [onPick] in onPick(index) }
            label.font = .systemFont(ofSize: NSFont.systemFontSize)
            label.textColor = index == selected ? .white : .labelColor
            label.wantsLayer = true
            label.layer?.cornerRadius = 4
            label.layer?.backgroundColor = index == selected ? NSColor.controlAccentColor.cgColor : nil
            label.translatesAutoresizingMaskIntoConstraints = false
            label.heightAnchor.constraint(equalToConstant: 22).isActive = true
            stack.addArrangedSubview(label)
        }
        let size = stack.fittingSize
        let caret = owner.screenRect(forCharacterAt: characterIndex)
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(NSPoint(x: caret.minX, y: caret.minY - 4))
        if panel.parent == nil { owner.window?.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
    }

    func close() {
        owner.window?.removeChildWindow(panel)
        panel.orderOut(nil)
    }
}

/// `#タグ` を強調し、候補のキー操作を受ける `NSTextView`。
final class TaggedNSTextView: NSTextView {
    weak var coordinator: TaggedTextField.Coordinator? {
        didSet { coordinator?.scrollViewTextView = self }
    }
    var placeholder = "" {
        didSet { needsDisplay = true }
    }

    var baseFont: NSFont { .preferredFont(forTextStyle: .body) }

    /// ライト `#A100FF`、ダーク `#BE82FF`。タグチップ（アクセントカラー）と同じ色。
    private static let tagColor = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0xBE / 255, green: 0x82 / 255, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0xA1 / 255, green: 0, blue: 1, alpha: 1)
    }

    /// 文字全体を基本の見た目に戻してから、`#タグ` を強調する。
    /// 変換中の文字（未確定）は装飾しない。確定すると `textDidChange` から呼び直される。
    func decorate() {
        guard !hasMarkedText(), let storage = textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        // 属性だけを変える。文字は変えないので、取り消しの履歴は壊れない
        storage.beginEditing()
        storage.addAttributes([.font: baseFont, .foregroundColor: NSColor.textColor], range: full)
        for range in TagParser.parse(string).ranges {
            storage.addAttribute(.foregroundColor, value: Self.tagColor, range: range)
        }
        storage.endEditing()
        // タグの直後に打つ文字が、タグの色を引き継がないようにする
        typingAttributes = [.font: baseFont, .foregroundColor: NSColor.textColor]
    }

    /// 文字の位置の、画面上の矩形。候補を出す場所に使う。
    func screenRect(forCharacterAt index: Int) -> NSRect {
        firstRect(forCharacterRange: NSRange(location: index, length: 0), actualRange: nil)
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { coordinator?.focusChanged(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { coordinator?.focusChanged(false) }
        return accepted
    }

    override func keyDown(with event: NSEvent) {
        // 変換中のキーは、日本語入力のもの
        guard !hasMarkedText(), let coordinator else { return super.keyDown(with: event) }
        let command = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 36, 76:  // Return, Enter
            // ⌘Enter は、候補を選んでいても確定を優先する。候補を入れるのは、⌘ なしの Enter だけ
            if command {
                coordinator.closePopup()
                coordinator.parent.onCommit()
            } else {
                _ = coordinator.pickSelected()
            }
        // Enter だけでは何もしない（改行も入れない）
        case 48:  // Tab
            if coordinator.pickSelected() { return }
            if event.modifierFlags.contains(.shift) {
                window?.selectPreviousKeyView(self)
            } else {
                window?.selectNextKeyView(self)
            }
        case 53:  // Esc
            if coordinator.isPopupOpen {
                coordinator.dismissPopup()
            } else {
                coordinator.parent.onEscape()
            }
        case 51 where string.isEmpty && coordinator.parent.onDeleteWhenEmpty != nil:  // Delete（バックスペース）
            coordinator.parent.onDeleteWhenEmpty?(event.isARepeat)
        case 125 where !command:  // ↓
            if !coordinator.moveSelection(down: true) { super.keyDown(with: event) }
        case 126 where !command:  // ↑
            if !coordinator.moveSelection(down: false) { super.keyDown(with: event) }
        default:
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !hasMarkedText(), !placeholder.isEmpty else { return }
        placeholder.draw(
            at: textContainerOrigin,
            withAttributes: [.font: baseFont, .foregroundColor: NSColor.placeholderTextColor])
    }
}
