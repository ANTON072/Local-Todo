#!/usr/bin/env bash
# Release ビルドして /Applications/LocalTodo.app に置く。
# 使い方: scripts/install.sh（リポジトリのどこから実行してもよい）
set -euo pipefail

cd "$(dirname "$0")/.."

dest="/Applications/LocalTodo.app"
derived_data="build/install"
built_app="${derived_data}/Build/Products/Release/LocalTodo.app"

xcodegen generate
xcodebuild build \
	-project LocalTodo.xcodeproj \
	-scheme LocalTodo \
	-configuration Release \
	-destination 'platform=macOS' \
	-derivedDataPath "$derived_data"

# 起動中のアプリを上書きすると壊れるので、先に終了を頼む。
osascript -e 'tell application id "com.anton072.LocalTodo" to quit' >/dev/null 2>&1 || true

# 古いビルドが混ざらないよう、いったん消してからコピーする。
# rm は使わず trash に移す（グローバルの決まり）。なければ rm -rf に頼らず止める。
if [ -e "$dest" ]; then
	if command -v trash >/dev/null 2>&1; then
		trash "$dest"
	else
		echo "${dest} がすでにあります。trash コマンドがないので、手で消してから再実行してください。" >&2
		exit 1
	fi
fi
ditto "$built_app" "$dest"

echo "${dest} に配置しました。"
