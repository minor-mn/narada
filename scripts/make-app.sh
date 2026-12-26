#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

# バージョンは git のタグから決める（v1.2.3 なら 1.2.3）。タグがなければ pubspec.yaml の値を使う。
tag=$(git describe --tags --exact-match 2>/dev/null || git describe --tags --abbrev=0 2>/dev/null || true)
version=${tag#v}

if [ -n "$version" ]; then
  flutter build macos --release --build-name="$version"
else
  flutter build macos --release
fi

echo "build/macos/Build/Products/Release/Narada.app"
