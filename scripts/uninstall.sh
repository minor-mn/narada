#!/bin/sh
# Narada を消す。
#   curl -fsSL https://raw.githubusercontent.com/minor-mn/narada/main/scripts/uninstall.sh | sh
# アプリだけを消す。プレイリストなどの設定ファイルは残す。
set -eu
app=/Applications/Narada.app
data="$HOME/Library/Application Support/com.example.narada"

rm -rf "$app"
echo "アンインストールしました。プレイリストなどのデータ（$data）は残してあります。"
