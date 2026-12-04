# Local Todo

自分の Mac の中だけで動く、シンプルな Todo アプリ。

- 使うのは自分1人。データは Mac の外に出さず、共有もしない。通信するのは、貼った URL のページタイトルを取得するときだけ（docs/adr/0013-fetch-page-title-over-network.md）。
- UI は日本語のみ。
- 一番大事にするのは「きびきび動く」こと。思いついたらすぐ書け、すぐ消せる。
- リストは Inbox 1つだけ。完了した Todo はアーカイブに移る。

作らないと決めた機能とその理由は docs/adr/0009-what-not-to-build.md にある。

## 環境のセットアップ

macOS 14 以上の Mac が必要。

1. App Store から Xcode を入れて一度起動し、追加コンポーネントの導入と利用規約への同意を済ませる。
2. コマンドラインのツールが Xcode を使うように切り替える（パスワードを聞かれる）。

   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```

   `xcodebuild -version` で Xcode のバージョンが出れば済んでいる。
3. XcodeGen を入れる。`LocalTodo.xcodeproj` は `project.yml` から生成するもので、リポジトリには入れていない。

   ```bash
   brew install xcodegen
   ```

4. リポジトリのルートで `LocalTodo.xcodeproj` を生成する。

   ```bash
   make generate
   ```

5. テストが通ることを確かめる。

   ```bash
   make test
   ```

開発中にアプリを起動するときは、`LocalTodo.xcodeproj` を Xcode で開いて実行（⌘R）する。`project.yml` を変えたら `make generate` で生成し直す。

## ビルドして ~/Applications に置く

Xcode を開かずに起動できるよう、Release ビルドを `~/Applications/LocalTodo.app` に置く。管理者でなくても置けるよう、`/Applications` ではなくユーザーのフォルダにする。環境のセットアップ（上の 1〜3）が済んでいればよい。

```bash
make install
```

`xcodegen generate` → `xcodebuild`（Release）→ `~/Applications` へコピー、の順に進む。起動中のアプリは終了してから置き換え、すでにある `~/Applications/LocalTodo.app` はゴミ箱に移す（`trash` コマンドが要る。`brew install trash`）。署名はアドホックなので、初回の起動で Gatekeeper に止められたら、Finder で右クリックして「開く」を選ぶ。データは開発中のものと同じ場所を使う（下の「データの場所とバックアップ」）。

## 開発の進め方

Codex または Claude Code で、Issue 1件ずつ次の順に進める（docs/adr/0006-one-skill-from-implementation-to-review.md）。Codex で実装やレビュー対応を進める場合は、別セッションを起動できるよう、ログイン済みの `codex` CLI を `PATH` に入れておく。

1. **Issue を詰める**：下の手順で公式プラグイン版の `grill-with-docs` を呼び出し、質問に答える。決めたことは Issue の本文に反映される。ADR・GLOSSARY.md の変更はコミットされずに残り、次の実装の PR に入る。
2. **実装からレビュー対応まで**：「この Issue を実装して <Issue の URL>」と頼む。implement-issue スキルが、次の順に進める。途中で判断が要れば、その場で聞かれる。
   - ブランチを切る
   - テストを書く（実装とは別のエージェントが先に書く）
   - 実装する
   - `make check`
   - PR を出す
   - Codex にレビューさせる（PR に `@codex review` と投稿し、`make wait-codex` でレビューがつくまで待つ）
   - レビューコメントに1件ずつ対応する（直したあとの再レビューは、実装に使ったツールの別セッションで行う）
3. **マージ**：PR の中身を見て、人がマージする。

組織の設定で、`make` や `git push` を実行するたびに確認を求められる。その場で答える。

マージ前に自分でレビューコメントを付けたときは、「このコメントを対応して <コメントの URL>」と頼む（address-review-comment スキル）。

## スキル

`grill-with-docs` は [Matt Pocock の公式プラグイン](https://github.com/mattpocock/skills#installation-30-second-setup)からインストールできる。

```bash
# Codex
codex plugin marketplace add mattpocock/skills
codex plugin add mattpocock-skills@mattpocock

# Claude Code
claude plugin install mattpocock-skills@claude-plugins-official
```

| スキル | 呼び方 | 内容 |
|---|---|---|
| grill-with-docs | Codex は `$mattpocock-skills:grill-with-docs <Issue の URL>`、Claude Code は `/mattpocock-skills:grill-with-docs <Issue の URL>` | Issue を質問で詰め、必要に応じて ADR・GLOSSARY.md に記録する |
| implement-issue | Codex は `$implement-issue <Issue の URL>`。Claude Code では「この Issue を実装して <URL>」 | ブランチを切るところから、PR を出し、レビューコメントに対応するところまで進める |
| address-review-comment | Codex は `$address-review-comment <コメントの URL>`。Claude Code では「このコメントに対応して <URL>」 | レビューコメント1件を、修正・再レビュー・push・resolve まで片づける |

## 開発で使うコマンド

| コマンド | 内容 |
|---|---|
| `make check` | フォーマット → リント → テストを順に実行する。PR を出す前に使う |
| `make format` | Swift のファイルを `.swift-format` の規則で書き換える |
| `make lint` | Swift のファイルが規則に合っているか調べる |
| `make test` | `LocalTodo.xcodeproj` を生成し直してから単体テストを実行する |
| `make generate` | `project.yml` から `LocalTodo.xcodeproj` を生成する |
| `make install` | Release ビルドして `~/Applications/LocalTodo.app` に置く（`scripts/install.sh`） |
| `make wait-codex PR=<PR>` | PR に `@codex review` と投稿したあと、Codex のレビューがつくまで待つ |
| `make re-review COMMENT=<コメント>` | レビューコメント1件への修正を、手元の Claude Code に再レビューさせる。Codex を使う場合は `REVIEWER=codex`、CLI の既定モデルを変更する場合は `LOCALTODO_CODEX_MODEL=<モデル名>` を付ける |

## データの場所とバックアップ

Todo は次のフォルダの `todos.json` に保存する。アプリはサンドボックスで動くので、`~/Library/Application Support` ではなく、アプリのコンテナの中になる。

```
~/Library/Containers/com.anton072.LocalTodo/Data/Library/Application Support/LocalTodo/
```

同じフォルダの `todos.backup.json` は、アプリを起動して最初に保存したときの、前回までの状態。アーカイブの完全削除などを間違えたときは、ここから戻せる。

1. アプリを終了する
2. Finder で上のフォルダを開き（Finder で ⇧⌘G を押してパスを貼る）、`todos.json` を別の場所に移す
3. `todos.backup.json` を複製し、名前を `todos.json` に変える
4. アプリを起動する

間違えたあとにアプリを起動し直して何か操作すると、その時点の状態でバックアップが取り直され、間違える前の状態は残らない。間違いに気づいたら、起動し直す前に戻すこと。

`todos.corrupt-<日時>.json` は、起動時に読めなかった `todos.json` を退避したもの。このときアプリは `todos.backup.json` から読み込んで起動する。
