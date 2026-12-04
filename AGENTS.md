# Local Todo

## ドキュメント

- 設計と仕様はコードベースに書く。コードから読み解けない事項（なぜそう作ったか）は ADR か GLOSSARY.md に書き、簡単な内容はソースコードのコメントにする。
- ドキュメントは次のものだけにする。
  - ADR（docs/adr）：なぜそう作ったか
  - GLOSSARY.md：用語
  - TODO.md：未決事項。決まったら ADR かコードに移して消す。
  - README.md：このアプリが何か、使う人向けの説明
- コードが「何をするか」の正本で、ADR は「なぜ」だけを持つ。コードから読み解ける記述は ADR に書かず、残っていれば本文から消してよい。
- 決めたことが変わったときは、新しい ADR を書き、古い案を Considered Options に「やっていたが、〜のためにやめた」と残して、古い ADR を削除する。履歴は git が持つ。
- 「戻しにくい」「文脈なしでは意外」「本当のトレードオフがあった」の3つを満たさなくなった ADR も削除する。
- ADR の先頭に status は書かない。既存の ADR に付いている status は、その ADR を触るときに外す。

## Issue

- 実装のタスクは GitHub の Issue に書き、本文は .github/ISSUE_TEMPLATE/task.md の形にする。1つの PR が5ファイル程度の変更で済む大きさに切る。
- Issue を詰め終わったら、決めたことを Issue の本文に反映する。書き換える前に、変える箇所をユーザーに見せる。test-writer は Issue の本文を読んでテストを書くので、ケースと期待値がはっきりするように書く。

## grill-with-docs

- `mattpocock-skills:grill-with-docs` が `Skill` ツールで `grilling` と `domain-modeling` を呼ぶよう指示していて、そのツールが使えない場合は、同じプラグインの両スキルを直接読んで従う。プラグイン内のパスは `skills/productivity/grilling/SKILL.md` と `skills/engineering/domain-modeling/SKILL.md`。
- Issue の取得と更新には `gh` を使う。用語はルートの `GLOSSARY.md`、設計の判断は `docs/adr/` に記録する。

## コードの検査

Swift のファイルを編集したら、PR を出す前に `make check` を実行し、リントの指摘をなくしてテストを通す。hook では自動実行しないので、毎回自分で実行する。

## 用語

GLOSSARY.md の用語を使う。Avoid に挙がった言葉は使わない。

## レビューの指針

PR のレビュー（Codex の初回レビューと、`make re-review` の再レビュー）は、次に沿って行う。指摘は日本語で書く。

指摘にすること：

- 挙動の誤り、境界値の取りこぼし、クラッシュやデータの消失につながるもの
- 決めごと（この文書・GLOSSARY.md・ADR・Issue の「やること」「やらないこと」）との食い違い
- 変更に対してテストが足りず、誤りを見逃すおそれがあるもの

指摘にしないこと：

- 書式の好み。フォーマットとリントは `make check`（swift-format）で検査している。
- 確信の持てない推測。指摘がなければ、ないと答えてよい。

1件の指摘には、何が問題か、どんな入力や状態で何が起きるか、どう直すとよいかを短く書く。
