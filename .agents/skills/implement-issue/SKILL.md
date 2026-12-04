---
name: implement-issue
description: GitHub の Issue 1件を実装する。別のセッションでのテスト作成、make check、PR の作成、レビューコメントへの対応まで進める。Issue の URL や番号を指定して実装を頼まれたときに使う。
---

# Issue の実装

[実装手順](../../../.claude/skills/implement-issue/SKILL.md)を読み、次の箇所を読み替えて進める。

## 手順2〜5のテスト作成と取り込み

Issue の「やること」にテストファイルが挙がっている場合は、手順1を終えた時点の `HEAD` から、実装を始める前に別の worktree を作る。`mktemp -d` が返した絶対パスを `TEST_WORKTREE` に入れ、`git worktree add --detach "$TEST_WORKTREE" HEAD` を実行する。親セッションで `gh issue view` から取得した Issue のタイトルと本文を一時ファイルに保存し、その絶対パスを `ISSUE_TEXT` に入れる。

`<番号>` を実際の Issue 番号に置き換えて、次のコマンドを起動する。作業ツリーのパスと Issue の本文だけを渡し、実装案や親の会話は渡さない。コマンドが動いている間に、元の作業ツリーで手順3を進める。

```bash
codex exec --cd "$TEST_WORKTREE" --ephemeral --disable memories --sandbox workspace-write \
  -c 'approval_policy="never"' \
  'Issue #<番号> のテストを書いてください。この worktree の .codex/agents/test-writer.toml の developer_instructions に従ってください。Issue のタイトルと本文は標準入力から読み、gh は実行しないでください。シェルはこの worktree 内のファイルの検索と読み取りに使えます。変更は LocalTodoTests/ の該当ファイルだけにしてください。' \
  < "$ISSUE_TEXT"
```

CLI の既定モデルをアカウントで利用できない場合は、`--model <モデル名>` をプロンプトの前に指定する。コマンドが失敗したときはログと変更を確認し、原因を解消して同じ実装前のコミットから再開する。

正常終了したら手順4・5に従い、報告と変更ファイルを確認してからテストを取り込む。`TEST_WORKTREE` は detached worktree なので、取り込みを確認したあとに worktree だけを片づける。

## 手順11のレビュー対応

未解決のスレッドごとに、同じセッションと作業ツリーで [Codex 用の address-review-comment](../address-review-comment/SKILL.md) を読み、その手順を実行する。
