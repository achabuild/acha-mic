#!/bin/zsh
set -eu
cd "${0:A:h}"
dir=${1:-/Applications}
src="build/Acha Mic.app"
dest="$dir/Acha Mic.app"
codesign --verify --deep --strict "$src"
if [[ "$dir" == /Applications ]] && pgrep -x AchaMic >/dev/null; then
  echo "请先退出 Acha Mic 再更新。Quit Acha Mic before updating." >&2
  exit 1
fi
if [[ -e "$dest" ]]; then
  [[ ! -L "$dest" && $(plutil -extract CFBundleIdentifier raw "$dest/Contents/Info.plist") == com.achabuild.achamic ]] ||
    { echo "Unrecognized destination: $dest" >&2; exit 1; }
fi
mkdir -p "$dir"
stage=$(mktemp -d "$dir/.achamic.XXXXXXXX")
cleanup() {
  if [[ -d "$stage/old.app" && ! -e "$dest" ]]; then
    mv "$stage/old.app" "$dest" || return 1
  fi
  rm -rf "$stage"
}
trap cleanup EXIT
ditto "$src" "$stage/new.app"
codesign --verify --deep --strict "$stage/new.app"
if [[ -e "$dest" ]]; then mv "$dest" "$stage/old.app"; fi
mv "$stage/new.app" "$dest"
echo "Installed: $dest"
