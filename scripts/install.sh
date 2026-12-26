#!/bin/sh
# Narada をインストールする。
#   curl -fsSL https://raw.githubusercontent.com/minor-mn/narada/main/scripts/install.sh | sh
# 横に Narada.app がなければ（curl から動かしたとき）、最新の Release の zip を取ってきて、その中の install.sh を動かす。
# 横に Narada.app があれば（zip の中）、アプリを /Applications に置いて、ダウンロードの隔離を外す。
set -eu
here=$(dirname "$0")

if [ ! -d "$here/Narada.app" ]; then
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  echo "ダウンロードしています…"
  curl -fsSL -o "$work/narada.zip" https://github.com/minor-mn/narada/releases/latest/download/narada.zip
  ditto -x -k "$work/narada.zip" "$work"
  sh "$work/narada/install.sh"
  exit
fi

cd "$here"
app=/Applications/Narada.app

rm -rf "$app"
cp -R Narada.app "$app"
xattr -dr com.apple.quarantine "$app"
echo "インストールしました。「アプリケーション」フォルダーの Narada から起動できます。"
