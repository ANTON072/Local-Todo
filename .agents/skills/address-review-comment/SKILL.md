---
name: address-review-comment
description: GitHub の PR の行に付いたレビューコメント1件に対応する。修正、別の Codex セッションでの再レビュー、make check、コミット、push、返信と resolve まで進める。コメントの URL や ID を指定して対応を頼まれたときに使う。
---

# レビューコメントへの対応

[レビュー対応手順](../../../.claude/skills/address-review-comment/SKILL.md)を読み、手順3の再レビューでは次のコマンドを使う。`<コメントID>` は実際の ID に置き換える。

```bash
make re-review COMMENT=<コメントID> REVIEWER=codex
```

再レビューは読み取り専用の新しい Codex セッションで行う。「解決」「未解決」に応じた対応と、その後の `make check`、コミット、push、`make resolve` は共通の手順に従う。CLI の既定モデルをアカウントで利用できない場合は、`LOCALTODO_CODEX_MODEL=<モデル名>` を `make` に渡す。
