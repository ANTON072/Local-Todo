import Foundation
import Observation

/// Inbox の、1つの見出しとそこに入る Todo。
struct DueSection: Identifiable, Equatable {
    let heading: DueHeading
    let todos: [Todo]

    var id: DueHeading { heading }
}

/// Todo の状態を持つただ1つの場所。ビューは一覧を受け取り、ここの操作を呼ぶだけにする。
///
/// 起動時に `Persistence` から全件を読み、以降はメモリ上の `todos` を正とする。
/// 操作はメインスレッドから呼ぶ（`Persistence` の決まりに合わせる）。
@Observable
final class TodoStore {
    /// 持っている順は、加わった順。一覧の並べ替えで、日時が同じときの順に使う。
    private(set) var todos: [Todo]
    /// 起動時にどこから読んだか。
    let loadSource: Persistence.LoadSource
    /// 起動時に知らせる読み込みの結果。知らせなくてよいとき（`file`・`noFile`）は nil。
    var loadAlert: LoadAlert? { LoadAlert(loadSource: loadSource) }
    /// 保存の失敗を知らせるアラートに出す、システムのエラーの説明。アラートを出さないときは nil。
    /// OK で閉じたら `dismissSaveFailureAlert` で nil に戻す。
    private(set) var saveFailureMessage: String?
    /// 保留中の Todo。値は、完了のチェックを入れた（アーカイブでは外した）時刻。
    /// 確定するまで `completedAt` と一覧は変えず、見た目だけを切り替える。
    private(set) var pendingToggles: [Todo.ID: Date] = [:]

    /// 完了の確定、Inbox に戻す、削除で一覧が変わったことをビューに知らせる。
    /// 取り消し・やり直しも含む。追加や編集、フィルタの変更には反応しない。
    private(set) var listMembershipRevision = 0

    /// 保留を確定するまでの猶予。最後の操作から数える。
    static let graceInterval: TimeInterval = 3

    /// 「何秒後にこの処理を動かすか」を受け取り、取り消す関数を返す。メインスレッドで動かす。
    typealias Scheduler = (TimeInterval, @escaping () -> Void) -> () -> Void

    /// 本物のタイマー。メインキューで動かす。
    static let mainQueueScheduler: Scheduler = { delay, action in
        let item = DispatchWorkItem(block: action)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return { item.cancel() }
    }

    /// 取り消せるか・やり直せるかと、その操作の名前（メニューの表示に使う）。
    /// `UndoManager` は観測できないので、変わるたびにここへ写す。
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var undoActionName = ""
    private(set) var redoActionName = ""

    /// 取り消しの履歴。入力欄の文字の取り消しとは別に持つ（アプリを閉じると消える）。
    /// 操作ごとに1つのまとまりにするため、イベントごとの自動のまとめは使わない。
    @ObservationIgnored let undoManager: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }()

    @ObservationIgnored private let persistence: Persistence
    /// 保存の失敗を、続く間は1回だけ知らせるための記録。
    @ObservationIgnored private var saveAlertTracker = SaveAlertTracker()
    @ObservationIgnored private let now: () -> Date
    /// 期限日の「今日」を決めるカレンダー（タイムゾーン）。テストで差し替える。
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored private let scheduleTimer: Scheduler
    @ObservationIgnored private var cancelGraceTimer: (() -> Void)?
    @ObservationIgnored private let fetchPageTitle: LinkTitleFetcher.PageTitleFetcher

    /// - Parameters:
    ///   - persistence: 保存先。テストでは一時フォルダのものを渡す。保存の失敗を受け取るため、
    ///     `onSaveError` をこの TodoStore が差し替える。
    ///   - now: 今の時刻。テストで差し替える。
    ///   - calendar: 期限日の「今日」を決めるカレンダー。テストで差し替える。
    ///   - scheduleTimer: 保留を確定するまでの猶予を数えるタイマー。テストでは、時間を進めたら動く偽物を渡す。
    ///   - fetchPageTitle: URL のページのタイトルを取得する関数。テストでは、結果を返す偽物を渡す。
    init(
        persistence: Persistence,
        now: @escaping () -> Date = { .now },
        calendar: Calendar = .current,
        scheduleTimer: @escaping Scheduler = TodoStore.mainQueueScheduler,
        fetchPageTitle: @escaping LinkTitleFetcher.PageTitleFetcher = LinkTitleFetcher.fetchPageTitle
    ) {
        self.persistence = persistence
        self.now = now
        self.calendar = calendar
        self.scheduleTimer = scheduleTimer
        self.fetchPageTitle = fetchPageTitle
        let result = persistence.load()
        todos = result.todos
        loadSource = result.source
        persistence.onSaveError = { [weak self] error in
            guard let self, saveAlertTracker.saveFailed() else { return }
            saveFailureMessage = error.localizedDescription
        }
        persistence.onSaveSuccess = { [weak self] in
            self?.saveAlertTracker.saveSucceeded()
        }
    }

    // MARK: - 一覧

    /// 期限日の早い順。期限なしは末尾。同じ期限日の中は、作成日時の新しい順。
    /// 作成日時も同じなら、あとから加わったもの（配列で後ろにあるもの）を上にする。
    var inboxTodos: [Todo] {
        inboxTodos(order: .dueDate)
    }

    /// 並び順を指定した Inbox。作成日順は、期限日と関係なく作成日時の新しい順
    /// （同じなら、あとから加わったものを上にする）。
    ///
    /// `filter` に合うものと、`keeping` の ID（条件に合わなくても残す。「フィルタ対象外」）だけを返す。
    /// 選択はビューが持つので、ストアは渡された ID を含めるだけにする。
    /// 「今日」は `now`（なければストアの時計）で決める。
    func inboxTodos(
        order: InboxSortOrder, filter: TodoFilter = TodoFilter(), keeping: Set<Todo.ID> = [], now: Date? = nil
    ) -> [Todo] {
        let today = now ?? self.now()
        let active = todos.enumerated().filter {
            !$0.element.isArchived
                && (keeping.contains($0.element.id) || filter.matches($0.element, now: today, calendar: calendar))
        }
        switch order {
        case .dueDate:
            return active.sorted { lhs, rhs in
                switch (lhs.element.dueDate, rhs.element.dueDate) {
                case (let lhsDay?, let rhsDay?) where lhsDay != rhsDay: return lhsDay < rhsDay
                case (.some, .none): return true
                case (.none, .some): return false
                default: return Self.isNewer(lhs, than: rhs)
                }
            }.map(\.element)
        case .createdAt:
            return active.sorted(by: Self.isNewer).map(\.element)
        }
    }

    private static func isNewer(_ lhs: (offset: Int, element: Todo), than rhs: (offset: Int, element: Todo)) -> Bool {
        let (lhsDate, rhsDate) = (lhs.element.createdAt, rhs.element.createdAt)
        return lhsDate != rhsDate ? lhsDate > rhsDate : lhs.offset > rhs.offset
    }

    /// Inbox を見出しで区切ったもの。見出しは「期限切れ」「今日」「明日以降」「期限なし」の順で、
    /// Todo が1件もない見出しは含めない。「今日」は `now` で決める（呼ぶたびに取り直す）。
    func inboxSections(now: Date, filter: TodoFilter = TodoFilter(), keeping: Set<Todo.ID> = []) -> [DueSection] {
        let grouped = Dictionary(grouping: inboxTodos(order: .dueDate, filter: filter, keeping: keeping, now: now)) {
            $0.dueHeading(now: now, calendar: calendar)
        }
        return DueHeading.allCases.compactMap { heading in
            grouped[heading].map { DueSection(heading: heading, todos: $0) }
        }
    }

    /// 期限切れバッジに出す件数。Inbox の Todo のうち、期限日が昨日以前で、見た目で完了していないもの。
    /// 保留中（完了のチェックを入れたもの）は見た目が完了なので数えない。フィルタには左右されない。
    func overdueCount(now: Date? = nil) -> Int {
        let today = CalendarDay(now ?? self.now(), calendar: calendar)
        return todos.filter { todo in
            !todo.isArchived && pendingToggles[todo.id] == nil && (todo.dueDate.map { $0 < today } ?? false)
        }.count
    }

    /// サイドバーのタグ一覧。`kind`（Inbox かアーカイブ）の Todo のタグと、それを持つ Todo の件数。
    /// 同じタグ（`TagParser.isSameTag`）は1つにまとめ、名前は配列で先にある Todo の書き方にする。
    /// タグ専用のデータは持たず、Todo のタグから毎回集計する。使われなくなったタグは自然に消える。
    /// 件数はフィルタにも保留中にも左右されない。名前順（`localizedStandardCompare`）。
    /// `filter.tags`（フィルタで選んでいるタグ）は、持つ Todo がなくなっても、件数0で残す。
    func tagList(kind: TodoListKind, filter: TodoFilter) -> [TagCount] {
        let archived = kind == .archive
        let selected = filter.tags
        var groups: [(name: String, count: Int)] = []
        for todo in todos where todo.isArchived == archived {
            var seen: Set<Int> = []
            for tag in todo.tags {
                if let index = groups.firstIndex(where: { TagParser.isSameTag($0.name, tag) }) {
                    if seen.insert(index).inserted { groups[index].count += 1 }
                } else {
                    groups.append((tag, 1))
                    seen.insert(groups.count - 1)
                }
            }
        }
        for name in selected where !groups.contains(where: { TagParser.isSameTag($0.name, name) }) {
            groups.append((name, 0))
        }
        return
            groups
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { TagCount(name: $0.name, count: $0.count) }
    }

    /// 完了日時の新しい順。
    var archivedTodos: [Todo] {
        archivedTodos(filter: TodoFilter())
    }

    /// `filter` に合うアーカイブの Todo と、`keeping` の ID（条件に合わなくても残す）。
    /// 保留中（アーカイブで「戻す」のチェックを入れたもの）も、まだアーカイブにあるので含める。
    func archivedTodos(filter: TodoFilter, keeping: Set<Todo.ID> = [], now: Date? = nil) -> [Todo] {
        let today = now ?? self.now()
        return sortedNewestFirst(
            todos.filter {
                $0.isArchived && (keeping.contains($0.id) || filter.matches($0, now: today, calendar: calendar))
            },
            by: { $0.completedAt ?? .distantPast })
    }

    /// 日時が同じなら、あとから加わったもの（配列で後ろにあるもの）を上にする。
    private func sortedNewestFirst(_ todos: [Todo], by date: (Todo) -> Date) -> [Todo] {
        todos.enumerated()
            .sorted { lhs, rhs in
                let (lhsDate, rhsDate) = (date(lhs.element), date(rhs.element))
                return lhsDate != rhsDate ? lhsDate > rhsDate : lhs.offset > rhs.offset
            }
            .map(\.element)
    }

    // MARK: - 操作

    /// タイトルの前後の空白（改行を含む）を除き、途中の改行を半角スペースにして追加する。
    /// 続いた改行（`\r\n` や空の行）は1つのスペースにまとめる。タイトルは1行で表示するため。
    /// タイトルの `#タグ` は取り除いてタグにする（`titleAndTags(from:)`）。
    /// `selectedTags`（フィルタで選んでいるタグ）は、入力に書いたタグの後ろに足す。
    /// 入力のタグと同じ（`TagParser.isSameTag`）ものは足さず、先に出た入力の書き方を残す。
    /// - Returns: 追加した Todo。除いたあと（タグを取り除いたあとも）に空なら追加せず nil を返す。
    ///   足すタグがあっても、タイトルが空になる入力は追加しない。
    @discardableResult
    func add(title: String, selectedTags: [String] = []) -> Todo? {
        guard let parsed = titleParts(from: title) else { return nil }
        var tags = parsed.tags
        for name in selectedTags where !tags.contains(where: { TagParser.isSameTag($0, name) }) {
            tags.append(name)
        }
        let todo = Todo(title: parsed.title, titleURL: parsed.link, tags: tags, createdAt: now())
        todos.append(todo)
        save()
        recordUndo("追加", [.add(todo, at: todos.count - 1)])
        if parsed.isLinkWholeTitle { startFetchingTitle(id: todo.id, url: parsed.link, title: todo.title) }
        return todo
    }

    /// 詳細ペインのタイトル欄に打たれた文字列を、`add(title:)` と同じ整え方でタイトルにする。
    /// 整えたあとが空なら確定しない（空のタイトルの Todo は一覧で見えなくなるため）。
    /// タイトルの `#タグ` は取り除き、その Todo がすでに持つタグの後ろに足す（置き換えない）。
    /// タイトルに URL があれば、タイトルのリンクをその URL に置き換える（なければ今のリンクのまま）。
    /// 整えたあとのタイトルが今と同じで、足すタグもなく、リンクも変わらないなら、置き換えも保存もしない
    /// （フォーカスが外れるたびに呼ばれるので、何も変えていない操作で保存や取り消しの履歴を増やさない）。
    /// - Returns: 欄に出す文字列。確定したら新しいタイトル、確定しなかったら今のタイトル。
    ///   ID の Todo がなければ何も変えず、整えた文字列（空なら空文字列）を返す。
    @discardableResult
    func commitTitle(id: Todo.ID, text: String) -> String {
        let parsed = titleParts(from: text)
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return parsed?.title ?? "" }
        let current = todos[index].title
        // 何も編集していない（整えたあとが今のタイトルと同じ）なら、何もしない。
        // 抽出し直すと、タイトルに残した2つ目の URL が、リンクを置き換えてしまうため
        // （全体が URL のタイトルは、リンク欄で外したリンクが復活してしまう）。
        guard Self.normalizedTitle(text) != current else { return current }
        guard let parsed else { return current }
        let tags =
            todos[index].tags
            + parsed.tags.filter { new in
                !todos[index].tags.contains { TagParser.isSameTag($0, new) }
            }
        let link = parsed.link ?? todos[index].titleURL
        guard parsed.title != current || tags != todos[index].tags || link != todos[index].titleURL else {
            return current
        }
        let before = todos[index]
        todos[index].title = parsed.title
        todos[index].tags = tags
        todos[index].titleURL = link
        save()
        recordUndo("タイトルの編集", [.edit(before: before, after: todos[index])])
        if parsed.isLinkWholeTitle { startFetchingTitle(id: id, url: link, title: parsed.title) }
        return parsed.title
    }

    // MARK: - ページのタイトルの取得

    /// タイトル全体が URL の Todo について、裏でページのタイトルを取得し、結果が返ったら置き換える。
    /// 入力を待たせない。きっかけは、追加と、タイトルの確定のときだけ（リンク欄の変更・起動時の再取得はしない）。
    private func startFetchingTitle(id: Todo.ID, url: URL?, title: String) {
        guard let url else { return }
        let fetch = fetchPageTitle
        Task { @MainActor [weak self] in
            let fetched = try? await fetch(url)
            self?.applyFetchedTitle(id: id, url: url, urlTitle: title, fetched: fetched)
        }
    }

    /// 取得した結果でタイトルを置き換える。置き換える前に、Todo が消えている・タイトルが URL のままではなくなった
    /// （ユーザーが書き換えた）・リンクが別の URL に変わった、のどれかなら、結果を捨てる。
    ///
    /// 取得した文字列は、前後の空白を除き、途中の改行を半角スペースにするだけで、そのまま使う。
    /// `TagParser` や URL の抜き出しには通さない（`Pull Request #69` の `#69` をタグにしないため）。
    /// 取れなかったとき（失敗・整えたあとが空）は、ドメイン名にする。どの失敗も同じ扱い。
    ///
    /// 取り消しの履歴には載せない。数秒あとに裏で起きるので、載せると、その時点でユーザーが
    /// 取り消していた操作の「やり直し」が消えるため。
    private func applyFetchedTitle(id: Todo.ID, url: URL, urlTitle: String, fetched: String?) {
        guard let index = todos.firstIndex(where: { $0.id == id }),
            todos[index].title == urlTitle, todos[index].titleURL == url
        else { return }
        todos[index].title = fetched.flatMap(Self.normalizedTitle) ?? LinkTitleFetcher.domainName(of: url)
        save()
    }

    /// 入力された文字列を、タイトルと、そこから取り出したタグ・タイトルのリンクにする。
    /// タイトルは `normalizedTitle` で整えたあと、`TagParser` で `#タグ` を、続けて
    /// `LinkTitleFetcher` で URL を取り除く。タグを先に取るのは、`https://x.com #仕事` のように、
    /// タグを取ったあとが「タイトル全体が URL」になる入力を、追加できるようにするため
    /// （URL を先に取ると、残りがタグだけになってタイトルが空になる）。
    /// 取り除いたあとのタイトルが空なら nil（空のタイトルの Todo は一覧で見えないため）。
    ///
    /// タグは、全 Todo（アーカイブも含む）にすでにある同じタグの書き方にそろえる。
    /// 複数の書き方があれば、配列で先にある Todo の書き方にする。1回の入力の中の重複は、
    /// 最初に出た書き方を残す。
    private func titleParts(from text: String) -> (
        title: String, tags: [String], link: URL?, isLinkWholeTitle: Bool
    )? {
        guard let normalized = Self.normalizedTitle(text) else { return nil }
        let parsed = TagParser.parse(normalized)
        guard !parsed.title.isEmpty else { return nil }
        var known = todos.flatMap(\.tags)
        var tags: [String] = []
        for name in parsed.names {
            let canonical = known.first { TagParser.isSameTag($0, name) } ?? name
            if !known.contains(canonical) { known.append(canonical) }
            if !tags.contains(where: { TagParser.isSameTag($0, canonical) }) { tags.append(canonical) }
        }
        let extracted = LinkTitleFetcher.extract(from: parsed.title)
        return (extracted.title, tags, extracted.url, extracted.isWholeTitle)
    }

    // MARK: - タイトルのリンク

    /// 取り消しのメニューに出す、タイトルのリンクの変更の名前。
    static let titleLinkActionName = "リンクの編集"

    /// 詳細ペインのリンク欄に書かれた文字列で、タイトルのリンクを変える。
    /// - 空（空白だけも）：リンクを外す。
    /// - `http(s)://` の URL：リンクをその URL にする。
    /// - それ以外：何も変えない。
    /// 変わらなければ、保存も取り消しの履歴もしない。1回の変更を1件の取り消しにする。
    /// - Returns: 欄に出す文字列。変えたら新しいリンク（外したら空）、変えなかったら今のリンク。
    @discardableResult
    func commitTitleURL(id: Todo.ID, text: String) -> String {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return "" }
        let current = todos[index].titleURL
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let new: URL?
        if trimmed.isEmpty {
            new = nil
        } else if let url = LinkTitleFetcher.parseLinkField(trimmed) {
            new = url
        } else {
            return current?.absoluteString ?? ""
        }
        guard new != current else { return current?.absoluteString ?? "" }
        let before = todos[index]
        todos[index].titleURL = new
        save()
        recordUndo(Self.titleLinkActionName, [.edit(before: before, after: todos[index])])
        return new?.absoluteString ?? ""
    }

    // MARK: - 追加リンク

    static let addLinkActionName = "追加リンクの追加"
    static let removeLinkActionName = "追加リンクの削除"
    static let renameLinkActionName = "追加リンクの表示名の編集"

    /// 詳細ペインの入力欄に書かれた文字列で、追加リンクを末尾に足す。
    /// `http(s)://` で始まる1つの URL だけを受け付け、それ以外は何もしない。同じ URL を重ねて足してもよい。
    /// 表示名は、まず「ドメイン名/最後のパス要素」にして、裏でページのタイトルを取得して置き換える。
    /// - Returns: 足したら true。
    @discardableResult
    func addLink(id todoID: Todo.ID, text: String) -> Bool {
        guard let index = todos.firstIndex(where: { $0.id == todoID }),
            let url = LinkTitleFetcher.parseLinkField(text)
        else { return false }
        let before = todos[index]
        let link = TodoLink(url: url, displayName: LinkTitleFetcher.initialDisplayName(of: url))
        todos[index].links.append(link)
        save()
        recordUndo(Self.addLinkActionName, [.edit(before: before, after: todos[index])])
        startFetchingLinkName(todoID: todoID, link: link)
        return true
    }

    // MARK: - タグ欄

    static let addTagsActionName = "タグの追加"
    static let removeTagActionName = "タグの削除"

    /// タグ欄に打たれた文字列から、タグを足す。1回の操作を1件として取り消しの履歴に載せる（語が複数でも1件）。
    /// 読み取りは `TagParser.parseList`。すでに持つタグと同じ語や、入力の中の重複は足さない。
    /// 書き方は、既存のタグ（全 Todo）にあればそれに、なければ入力で先に出たものにそろえる。
    /// 足すものがなければ、保存も取り消しの履歴もしない。
    /// - Returns: 入力欄に残す文字列（タグにできなかった語）。ID の Todo がなければ、入力そのまま。
    @discardableResult
    func commitTags(id: Todo.ID, text: String) -> String {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return text }
        let parsed = TagParser.parseList(text)
        var known = todos.flatMap(\.tags)
        var tags = todos[index].tags
        for name in parsed.names {
            let canonical = known.first { TagParser.isSameTag($0, name) } ?? name
            known.append(canonical)
            if !tags.contains(where: { TagParser.isSameTag($0, canonical) }) { tags.append(canonical) }
        }
        guard tags != todos[index].tags else { return parsed.rest }
        let before = todos[index]
        todos[index].tags = tags
        save()
        recordUndo(Self.addTagsActionName, [.edit(before: before, after: todos[index])])
        return parsed.rest
    }

    /// タグを外す。持っていなければ何もしない。
    func removeTag(id: Todo.ID, name: String) {
        guard let index = todos.firstIndex(where: { $0.id == id }),
            todos[index].tags.contains(where: { TagParser.isSameTag($0, name) })
        else { return }
        let before = todos[index]
        todos[index].tags.removeAll { TagParser.isSameTag($0, name) }
        save()
        recordUndo(Self.removeTagActionName, [.edit(before: before, after: todos[index])])
    }

    // MARK: - タグの名前の変更・統合・削除（サイドバーのタグ一覧）

    static let renameTagActionName = "タグの名前の変更"
    static let mergeTagActionName = "タグの統合"
    static let deleteTagActionName = "タグの削除"

    /// そのタグと同じ（`TagParser.isSameTag`）タグを持つ Todo の件数。アーカイブの件数も返す。
    /// 1件の Todo が `Work` と `work` の両方を持っていても1件と数える。
    func tagUsage(_ name: String) -> TagUsage {
        let owners = todos.filter { todo in todo.tags.contains { TagParser.isSameTag($0, name) } }
        return TagUsage(total: owners.count, archived: owners.filter(\.isArchived).count)
    }

    /// `old` を `new` に変えると統合になるとき、統合先（もとからあるタグの書き方）。統合にならなければ nil。
    /// 統合になるのは、`new` が `old` とは別の（`isSameTag` でない）、すでにあるタグと同じときだけ。
    /// 大文字小文字だけが違う変更（`Work` を `WORK`）は、統合ではなく書き方をそろえる操作。
    func mergeTarget(renaming old: String, to new: String) -> String? {
        guard !TagParser.isSameTag(old, new) else { return nil }
        return todos.lazy.flatMap(\.tags).first { TagParser.isSameTag($0, new) }
    }

    /// タグの名前を変える。アーカイブを含むすべての Todo の、`old` と同じタグが対象。
    ///
    /// - `new` が `old` と大文字小文字だけが違うときは、全 Todo の書き方を `new` にそろえる。
    /// - `new` が別のタグと同じときは、そのタグに統合する。書き方は、もとからあったタグのものにする。
    /// - 1つの Todo が両方のタグを持っていたら1つにし、位置は先にあった側にする。ほかのタグの並びは変えない。
    ///
    /// 1回の操作を1件として取り消しの履歴に載せる。`new` の検査は呼ぶ側（`TagNameInput`）が済ませている前提。
    /// - Returns: 変えたあとのタグの書き方（フィルタを合わせるために使う）。対象がなければ nil（何もしない）。
    @discardableResult
    func renameTag(from old: String, to new: String) -> String? {
        guard todos.contains(where: { $0.tags.contains { TagParser.isSameTag($0, old) } }) else { return nil }
        let merged = mergeTarget(renaming: old, to: new)
        let final = merged ?? new
        var mutations: [Mutation] = []
        for index in todos.indices {
            let before = todos[index]
            guard before.tags.contains(where: { TagParser.isSameTag($0, old) }) else { continue }
            var tags: [String] = []
            var placed = false
            for tag in before.tags {
                if TagParser.isSameTag(tag, old) || TagParser.isSameTag(tag, final) {
                    if !placed { tags.append(final) }
                    placed = true
                } else {
                    tags.append(tag)
                }
            }
            guard tags != before.tags else { continue }
            todos[index].tags = tags
            mutations.append(.edit(before: before, after: todos[index]))
        }
        guard !mutations.isEmpty else { return final }
        save()
        recordUndo(merged == nil ? Self.renameTagActionName : Self.mergeTagActionName, mutations)
        return final
    }

    /// タグを、アーカイブを含むすべての Todo から外す。Todo は消さない。持つ Todo がなければ何もしない。
    /// 1回の操作を1件として取り消しの履歴に載せる。
    func deleteTag(_ name: String) {
        var mutations: [Mutation] = []
        for index in todos.indices {
            let before = todos[index]
            guard before.tags.contains(where: { TagParser.isSameTag($0, name) }) else { continue }
            todos[index].tags.removeAll { TagParser.isSameTag($0, name) }
            mutations.append(.edit(before: before, after: todos[index]))
        }
        guard !mutations.isEmpty else { return }
        save()
        recordUndo(Self.deleteTagActionName, mutations)
    }

    /// 最後のタグを外す（タグ欄が空のときのバックスペース）。タグがなければ何もしない。
    func removeLastTag(id: Todo.ID) {
        guard let last = todos.first(where: { $0.id == id })?.tags.last else { return }
        removeTag(id: id, name: last)
    }

    /// 追加リンクを外す。見つからなければ何もしない。
    func removeLink(id todoID: Todo.ID, linkID: TodoLink.ID) {
        guard let index = todos.firstIndex(where: { $0.id == todoID }),
            todos[index].links.contains(where: { $0.id == linkID })
        else { return }
        let before = todos[index]
        todos[index].links.removeAll { $0.id == linkID }
        save()
        recordUndo(Self.removeLinkActionName, [.edit(before: before, after: todos[index])])
    }

    /// 追加リンクの表示名を書き換える。前後の空白を除き、改行は半角スペースにする。
    /// 空になるときと、変わらないときは、元の表示名のまま（保存も取り消しの履歴もしない）。
    /// - Returns: 欄に出す表示名。
    @discardableResult
    func commitLinkName(id todoID: Todo.ID, linkID: TodoLink.ID, text: String) -> String {
        guard let index = todos.firstIndex(where: { $0.id == todoID }),
            let position = todos[index].links.firstIndex(where: { $0.id == linkID })
        else { return "" }
        let current = todos[index].links[position].displayName
        guard let name = Self.normalizedTitle(text), name != current else { return current }
        let before = todos[index]
        todos[index].links[position].displayName = name
        save()
        recordUndo(Self.renameLinkActionName, [.edit(before: before, after: todos[index])])
        return name
    }

    /// 追加した直後の表示名（`link.displayName`）を、裏で取得したページのタイトルに置き換える。入力を待たせない。
    private func startFetchingLinkName(todoID: Todo.ID, link: TodoLink) {
        let fetch = fetchPageTitle
        Task { @MainActor [weak self] in
            let fetched = try? await fetch(link.url)
            self?.applyFetchedLinkName(todoID: todoID, link: link, fetched: fetched)
        }
    }

    /// 取得したタイトルで表示名を置き換える。追加リンクが消えている・表示名が書き換えられている・URL が変わっている
    /// のどれかなら、結果を捨てる。取れなかったときは、初期値のままにする。
    /// 取り消しの履歴には載せない（数秒あとに裏で起きるので、載せると、やり直しの履歴が消えるため）。
    private func applyFetchedLinkName(todoID: Todo.ID, link: TodoLink, fetched: String?) {
        guard let index = todos.firstIndex(where: { $0.id == todoID }),
            let position = todos[index].links.firstIndex(where: { $0.id == link.id }),
            todos[index].links[position].displayName == link.displayName,
            todos[index].links[position].url == link.url,
            let name = fetched.flatMap(Self.normalizedTitle)
        else { return }
        todos[index].links[position].displayName = name
        save()
    }

    /// 前後の空白と改行を除き、途中の改行（続いたものは1つにまとめて）を半角スペースにする。空なら nil。
    private static func normalizedTitle(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\R+", with: " ", options: .regularExpression)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 同じ ID の Todo と置き換える。見つからなければ何もしない。
    /// 完了日時は受け取った値を無視して元の値を保つ（完了・戻すは専用の操作にする。#7）。
    /// - Parameter registersUndo: 取り消しの履歴に載せるか。ディスクリプションの打鍵は、
    ///   入力欄の標準の取り消しに任せるので、false にする。
    func update(_ todo: Todo, registersUndo: Bool = true) {
        guard let index = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        let before = todos[index]
        var updated = todo
        updated.completedAt = before.completedAt
        todos[index] = updated
        save()
        if registersUndo, before != updated {
            recordUndo("編集", [.edit(before: before, after: updated)])
        }
    }

    // MARK: - 期限日

    /// 取り消しのメニューに出す、期限日の変更の名前。
    static let dueDateActionName = "期限日の編集"

    /// カレンダーで日を選ぶ。1回の操作を1件として取り消しの履歴に載せる。
    func setDueDay(id: Todo.ID, day: CalendarDay) {
        setDueDate(id: id, to: day)
    }

    /// × で期限を外す。
    func removeDueDate(id: Todo.ID) {
        setDueDate(id: id, to: nil)
    }

    /// 変わらなければ（今と同じ日を選んだときなど）何もせず、取り消しの履歴にも載せない。
    private func setDueDate(id: Todo.ID, to dueDate: CalendarDay?) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].dueDate != dueDate else { return }
        let before = todos[index]
        todos[index].dueDate = dueDate
        save()
        recordUndo(Self.dueDateActionName, [.edit(before: before, after: todos[index])])
    }

    /// Inbox かアーカイブかを問わず1件を取り除く。見つからなければ何もしない。
    func delete(id: Todo.ID) {
        delete(ids: [id])
    }

    /// 複数件をまとめて取り除き、1回の操作として取り消しの履歴に載せる。見つからない ID は無視し、
    /// 1件も見つからなければ何もしない。保留中なら保留から外す（消した Todo に完了日時を書かないため）。
    func delete(ids: some Collection<Todo.ID>) {
        // 後ろから取り除く（取り消しは逆の順に当てるので、元の位置にそのまま戻る）
        let targets = todos.enumerated().filter { ids.contains($0.element.id) }.reversed()
        guard !targets.isEmpty else { return }
        var mutations: [Mutation] = []
        var changedPending = false
        for (index, _) in targets {
            let removed = todos.remove(at: index)
            if pendingToggles.removeValue(forKey: removed.id) != nil { changedPending = true }
            mutations.append(.delete(removed, at: index))
        }
        if changedPending { restartGraceTimer() }
        listMembershipRevision += 1
        save()
        recordUndo(Self.countedName("削除", count: mutations.count), mutations)
    }

    /// アーカイブの Todo を完全に取り除く（元に戻せない）。取り消しの履歴には載せない。
    /// Inbox の Todo と、見つからない ID は取り除かない。1件も対象がなければ何もしない。
    /// 保留中（アーカイブで「戻す」のチェックを入れて、猶予が終わっていないもの）も対象で、保留から外す。
    ///
    /// 履歴にあるその Todo への古い操作は、消さずに残す。取り消すときは、見つからない Todo を飛ばす
    /// （`apply`）ので、Todo は戻らず、ほかの Todo にも影響しない（履歴は1段分進む）。
    func permanentlyDelete(ids: some Collection<Todo.ID>) {
        let before = todos.count
        todos.removeAll { $0.isArchived && ids.contains($0.id) }
        guard todos.count != before else { return }
        let removedPending = pendingToggles.keys.filter { id in !todos.contains { $0.id == id } }
        for id in removedPending { pendingToggles.removeValue(forKey: id) }
        if !removedPending.isEmpty { restartGraceTimer() }
        listMembershipRevision += 1
        save()
    }

    /// 取り消しの名前。複数件のときは「3件の削除」のように件数を付ける。
    private static func countedName(_ name: String, count: Int) -> String {
        count > 1 ? "\(count)件の\(name)" : name
    }

    // MARK: - 完了とアーカイブ（保留）

    /// 完了のチェックを入れる（アーカイブでは外す）。猶予の間にもう一度呼ぶと保留から外れる。
    /// 最後の操作（外した場合も）から `graceInterval` たつと、保留中のものをまとめて確定する。
    /// 見つからなければ何もしない。
    func toggleCompletion(id: Todo.ID) {
        guard todos.contains(where: { $0.id == id }) else { return }
        if pendingToggles.removeValue(forKey: id) == nil {
            pendingToggles[id] = now()
        }
        restartGraceTimer()
    }

    /// 複数件の完了のチェックを、まとめて入れる（外す）。1件ずつ `toggleCompletion(id:)` を呼ぶのと同じで、
    /// 猶予は全件で共通になる（全件を同じ時刻に確定する）。
    func toggleCompletion(ids: some Collection<Todo.ID>) {
        let targets = todos.map(\.id).filter { ids.contains($0) }
        guard !targets.isEmpty else { return }
        let checkedAt = now()
        for id in targets {
            if pendingToggles.removeValue(forKey: id) == nil { pendingToggles[id] = checkedAt }
        }
        restartGraceTimer()
    }

    /// 見た目の上で完了か。保留中なら、持っている状態（`isArchived`）と逆になる。
    /// 見つからなければ false。
    func isShownCompleted(id: Todo.ID) -> Bool {
        guard let todo = todos.first(where: { $0.id == id }) else { return false }
        return todo.isArchived != (pendingToggles[id] != nil)
    }

    /// 保留中のものを確定したときの取り消しの名前。保留中のものがなければ空文字列。
    /// 保留中は、取り消すと先に確定されるので、メニューの表示名にこれを使う。
    var pendingActionName: String {
        var completes = false
        var restores = false
        var count = 0
        for id in pendingToggles.keys {
            guard let todo = todos.first(where: { $0.id == id }) else { continue }
            count += 1
            if todo.isArchived { restores = true } else { completes = true }
        }
        return count > 0
            ? Self.completionActionName(completes: completes, restores: restores, count: count) : ""
    }

    private static func completionActionName(completes: Bool, restores: Bool, count: Int) -> String {
        // 完了と戻すが混ざるのは、チェックを別々に入れたときだけ（Space でまとめた選択は同じ一覧の行）。
        // 混ざったときは、件数を付けない
        completes && restores ? "完了と戻す" : countedName(completes ? "完了" : "戻す", count: count)
    }

    /// 保留中のものをまとめて確定する。Inbox の Todo にはチェックした時刻を完了日時として入れ、
    /// アーカイブの Todo は完了日時を外して Inbox へ戻す。
    private func commitPending() {
        cancelGraceTimer?()
        cancelGraceTimer = nil
        guard !pendingToggles.isEmpty else { return }
        var mutations: [Mutation] = []
        var completes = false
        var restores = false
        // チェックした順に並べる（同じ時刻のときの順を決めておく）
        for (id, checkedAt) in pendingToggles.sorted(by: { $0.value < $1.value }) {
            guard let index = todos.firstIndex(where: { $0.id == id }) else { continue }
            let before = todos[index]
            if before.isArchived { restores = true } else { completes = true }
            todos[index].completedAt = before.isArchived ? nil : checkedAt
            mutations.append(.edit(before: before, after: todos[index]))
        }
        pendingToggles = [:]
        save()
        if !mutations.isEmpty {
            listMembershipRevision += 1
            recordUndo(
                Self.completionActionName(completes: completes, restores: restores, count: mutations.count),
                mutations)
        }
    }

    /// 猶予を最後の操作から数え直す。保留が空ならタイマーを止める。
    private func restartGraceTimer() {
        cancelGraceTimer?()
        cancelGraceTimer = nil
        guard !pendingToggles.isEmpty else { return }
        cancelGraceTimer = scheduleTimer(Self.graceInterval) { [weak self] in
            self?.commitPending()
        }
    }

    // MARK: - 取り消し

    /// 1つの操作が行った変更。取り消しはこれを逆向きに、やり直しは順向きに当てる。
    /// 取り消し・やり直しの前に、あとから消えた Todo があっても、残りだけを戻す。
    private enum Mutation {
        case add(Todo, at: Int)
        case delete(Todo, at: Int)
        /// 変わった項目だけを当てる（あとから別の項目を直していても、その直しを巻き込まない）。
        case edit(before: Todo, after: Todo)

        var changesListMembership: Bool {
            switch self {
            case .add: false
            case .delete: true
            case .edit(let before, let after): before.isArchived != after.isArchived
            }
        }
    }

    /// 直前の操作を取り消す。保留中のものがあれば、先に確定する（いま押した完了をすぐ取り消せるように）。
    func undo() {
        commitPending()
        guard undoManager.canUndo else { return }
        undoManager.undo()
        refreshUndoState()
    }

    /// 取り消した操作をやり直す。保留中のものがあれば、先に確定する。
    func redo() {
        commitPending()
        guard undoManager.canRedo else { return }
        undoManager.redo()
        refreshUndoState()
    }

    /// 操作を行ったあとに呼び、取り消しの履歴に載せる。
    private func recordUndo(_ name: String, _ mutations: [Mutation]) {
        registerStep(mutations, name: name, isForward: true)
    }

    /// `isForward` が true なら、いま順向きに行ったところで、取り消しを登録する。
    /// 取り消しの中から呼ばれたときは、UndoManager が自動でやり直しの側に積む。
    private func registerStep(_ mutations: [Mutation], name: String, isForward: Bool) {
        let opensGroup = !undoManager.isUndoing && !undoManager.isRedoing
        if opensGroup { undoManager.beginUndoGrouping() }
        undoManager.registerUndo(withTarget: self) { store in
            let applied = store.apply(mutations, forward: !isForward)
            store.registerStep(applied, name: name, isForward: !isForward)
        }
        undoManager.setActionName(name)
        if opensGroup { undoManager.endUndoGrouping() }
        refreshUndoState()
    }

    /// 変更を当てる。Todo を取り除くときは、そのときの Todo（取り消しの履歴に載らない更新を含む）を
    /// 取っておき、次に登録する取り消し・やり直しに使えるよう、作り直した変更を返す。
    ///
    /// 当てられなかった変更（Todo が完全削除で消えているなど）は、返す変更に含めない。含めると、
    /// 反対向きの操作で、消えたはずの Todo が戻ってしまう（追加を取り消せずに飛ばしたあと、やり直しで追加される）。
    @discardableResult
    private func apply(_ mutations: [Mutation], forward: Bool) -> [Mutation] {
        var result = mutations
        var skipped: Set<Int> = []
        // 取り消しは、行ったのと逆の順に当てる
        for position in forward ? Array(mutations.indices) : mutations.indices.reversed() {
            switch (mutations[position], forward) {
            case (.add(let todo, let index), true), (.delete(let todo, let index), false):
                guard !todos.contains(where: { $0.id == todo.id }) else {
                    skipped.insert(position)
                    continue
                }
                todos.insert(todo, at: min(index, todos.count))
            case (.add(let todo, _), false):
                guard let index = remove(id: todo.id) else {
                    skipped.insert(position)
                    continue
                }
                result[position] = .add(index.todo, at: index.position)
            case (.delete(let todo, _), true):
                guard let index = remove(id: todo.id) else {
                    skipped.insert(position)
                    continue
                }
                result[position] = .delete(index.todo, at: index.position)
            case (.edit(let before, let after), _):
                guard let index = todos.firstIndex(where: { $0.id == before.id }) else {
                    skipped.insert(position)
                    continue
                }
                let (from, to) = forward ? (before, after) : (after, before)
                todos[index] = todos[index].applying(to, changedFrom: from)
                if from.completedAt != to.completedAt { pendingToggles.removeValue(forKey: before.id) }
            }
        }
        restartGraceTimer()
        save()
        let applied = result.enumerated().filter { !skipped.contains($0.offset) }.map(\.element)
        if applied.contains(where: \.changesListMembership) { listMembershipRevision += 1 }
        return applied
    }

    /// 取り除いた Todo と、取り除いた位置。保留中なら保留から外す。なければ nil。
    private func remove(id: Todo.ID) -> (todo: Todo, position: Int)? {
        guard let position = todos.firstIndex(where: { $0.id == id }) else { return nil }
        pendingToggles.removeValue(forKey: id)
        return (todos.remove(at: position), position)
    }

    private func refreshUndoState() {
        canUndo = undoManager.canUndo
        canRedo = undoManager.canRedo
        undoActionName = undoManager.undoActionName
        redoActionName = undoManager.redoActionName
    }

    // MARK: - 保存

    /// 保留中のものを先に確定してから、すぐに保存し、終わるまで待つ。アプリの終了時に使う。
    func saveNow() {
        commitPending()
        persistence.saveNow(todos)
    }

    private func save() {
        persistence.scheduleSave(todos)
    }

    /// 保存の失敗のアラートを閉じる。
    func dismissSaveFailureAlert() {
        saveFailureMessage = nil
    }

    /// todos.json を置くフォルダ。
    var storageDirectory: URL { persistence.directory }
}

/// サイドバーのタグ一覧の1行。
/// タグを持つ Todo の件数（`TodoStore.tagUsage`）。
struct TagUsage: Equatable {
    let total: Int
    let archived: Int
}

struct TagCount: Equatable, Identifiable {
    let name: String
    let count: Int
    var id: String { name }
}
