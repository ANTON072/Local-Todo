# PR の初回レビューは GitHub 上の Codex に任せ、再レビューは手元の Claude Code に残す

PR の初回レビューは、PR のコメントに `@codex review` と投稿して、GitHub 上の Codex にレビューさせる。Codex Pro プランを契約したので、PR のレビューを Codex に任せられる。レビューは Codex が自分で走らせるので、手元の Claude Code の枠を初回レビューで使わずに済み、コードを書いたセッションとは別のところで見る、という狙いも保てる。

直したあとの確かめ（`make re-review`）は、既定では手元の Claude Code（`code-reviewer`）が行う。コメント1件ごとに Codex を呼ぶと利用枠の消費が増えるため。Codex で開発するときは、Claude Code への切り替えなしで対応を続けられるよう、手元の別の Codex セッションを選べる。

- **セッションは毎回新しく作る**：レビュアーは、コードを書いたセッションとは別の新しいセッションで動かす。書いた側の文脈を持ち込まず、別の目で見るため。指摘1件と差分を見せれば判定できるので、前のセッションを `--resume` で続けず、セッションIDを覚える仕組みも持たない。
- **レビュアーは読むだけ**：`git show` などの読むためのコマンドだけを許し、判定は JSON で返させる。結果は表示するだけで、PR には何も書かない。書き込みの権限をレビュアーに渡さずに済む。

- **投稿と待ちはスキルが行う**：implement-issue が PR を出したあとに `@codex review` を投稿し、`scripts/wait-codex.sh` で Codex のレビューがつくまで待つ。1回の依頼で最後まで進めるため（docs/adr/0006-one-skill-from-implementation-to-review.md）。投稿は1つの PR につき1回だけにする。コードを書いたセッションが Codex を呼ぶので、気に入らないレビューをやり直せてしまい、PR 全体をもう一度レビューすると新しい指摘が出て終わらなくなるおそれもあるため。
- **待つ処理はスクリプトにする**：Codex は非同期でレビューを投稿する。待つ処理をスキルの手順に書くと、確認の間隔と上限が毎回ぶれる。スクリプトなら、投稿より後の Codex の投稿を決まった間隔で確かめ、「指摘あり」「指摘なし」「時間切れ」のどれかを返せる。
- **`make review` と `scripts/review.sh` はなくす**：Codex が使えない日（利用上限など）は、スキルが止まってユーザーに聞く。手動の代替も、自動のフォールバックも持たない。1人で作るアプリで、使わない経路を保つ手間に見合わないため。`code-reviewer` は再レビューが使うので残す。
- **レビューの決まりは `AGENTS.md` の1か所に書く**：Codex は `AGENTS.md` を読む。`CLAUDE.md` は `AGENTS.md` へのシンボリックリンクにして、Claude Code も同じ内容を読む。Codex と `code-reviewer` が別の基準で見ると、Codex の指摘を再レビューが範囲外と判定するなど、食い違うおそれがある。`code-reviewer` は、決まりを `AGENTS.md` から読む。git はシンボリックリンクの中身を持たないので、読み先は `CLAUDE.md` ではなく `AGENTS.md` にする。

## Considered Options

- 手元の Claude Code の `make review` で初回レビューを行う（以前の形）：Codex Pro を契約したので、手元の枠を初回レビューで使う理由がなくなった。
- PR を出したところでスキルを止め、人が `@codex review` を投稿する：Codex を呼ぶ時機は人が握れる。ただ、一連のフローが2回の依頼に分かれる。
- 待たずに、投稿したら止める：同じく2回の依頼に分かれる。
- `make review` を残し、Codex が取れないときのフォールバックにする：分岐が増える。Codex が使えない日は、ユーザーが判断して頼めば足りる。
- 再レビューも Codex に任せる：Codex の費用が、コメントの件数に比例して増える。
- 再レビューを CI（GitHub Actions）の Claude Code で行う：API キーの管理と Actions の分数が要る。1人で作るアプリでは、手元で走らせれば足りる。
- 再レビューを GitHub Copilot で行う（以前の形）：Copilot のクレジットはほかのプロジェクトとも分け合っていて、PR ごとの自動レビューは1回で約100クレジットを使うため、月の途中で上限に届き、レビューが走らない PR が出た。

## Consequences

- Codex は PR に「Codex Review Summary」のコメントを1つ作り、レビューが終わるとその中の状態（`codex-review-state` の `status`・`commit_sha`・`has_any_findings`）を書き換える。`scripts/wait-codex.sh` はこの状態が今のコミットについて `completed` になるのを待つ。指摘がなければ、完了時に「Didn't find any major issues」という受領コメントが付く。指摘があれば、行コメントで付く。Codex の投稿の形は変わりうるので、判定が外れたら `wait-codex.sh` を直す。
- 行のスレッドにならない Codex の通常コメントは、`address-review-comment` では扱えない。implement-issue は本文をユーザーに見せ、1件ずつ直すかどうかを聞く。直したものは PR へのコメントで知らせる。
