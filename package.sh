#!/bin/zsh
set -eu
cd "${0:A:h}"
src="build/Acha Mic.app"
codesign --verify --deep --strict "$src"
version=$(plutil -extract CFBundleShortVersionString raw "$src/Contents/Info.plist")
stage=$(mktemp -d build/.image.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
ditto "$src" "$stage/Acha Mic.app"
ln -s /Applications "$stage/Applications"
image="build/Acha-Mic-$version-arm64.dmg"
hdiutil create -quiet -ov -volname "Acha Mic" -srcfolder "$stage" -format UDZO "$image"
hdiutil verify -quiet "$image"
echo "Created $image (local image, not notarized by this script)."
