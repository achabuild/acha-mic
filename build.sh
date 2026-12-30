#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p build
stage=$(mktemp -d build/.stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app="$stage/Acha Mic.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Info.plist "$app/Contents/"
cp Resources/* "$app/Contents/Resources/"

sdk=${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}
version=$(xcrun --sdk "$sdk" --show-sdk-version)
flags=()
if (( ${version%%.*} < 26 )) || [[ "${EXTERNAL_ONLY:-0}" == 1 ]]; then
  flags+=(-D EXTERNAL_ONLY)
  echo "External voice only (macOS SDK $version)."
fi
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -sdk "$sdk" "${flags[@]}" -O Sources/*.swift -o "$app/Contents/MacOS/AchaMic"

identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" && "${ADHOC:-0}" != 1 ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:|Developer ID Application:/{print $2; exit}' || true)
fi
sign_args=()
if [[ "$identity" == "Developer ID Application:"* ]]; then
  sign_args+=(--options runtime --timestamp)
fi
codesign --force --sign "${identity:--}" "${sign_args[@]}" "$app"
codesign --verify --deep --strict "$app"
if [[ -e "build/Acha Mic.app" ]]; then mv "build/Acha Mic.app" "$stage/old.app"; fi
mv "$app" build/
echo "Built: build/Acha Mic.app"
