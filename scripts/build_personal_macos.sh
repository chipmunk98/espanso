#!/usr/bin/env bash
# Local development build, not a notarised release or an installer.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "A Mac with Xcode CLT and Rust is required." >&2; exit 1; }
command -v cargo >/dev/null
xcrun --find swiftc >/dev/null
cargo build -p espanso --release --no-default-features --features modulo,native-tls,personal-autocorrect --bin espanso --bin personal-correct
bash scripts/create_bundle.sh target/release/espanso
app=target/mac/Espanso.app
helper="$app/Contents/Helpers/PersonalCorrector.app"
mkdir -p "$helper/Contents/MacOS" "$helper/Contents/Resources"
cp personal-macos/Info.plist "$helper/Contents/Info.plist"
cp target/release/personal-correct "$helper/Contents/Resources/personal-correct"
xcrun swiftc -swift-version 5 -O -target "$(uname -m)-apple-macosx12.0" \
  personal-macos/Grammar.swift personal-macos/Settings.swift personal-macos/SafeDraft.swift personal-macos/main.swift \
  -framework AppKit -framework ApplicationServices -framework Carbon \
  -o "$helper/Contents/MacOS/PersonalCorrector"
cp LICENSE "$app/Contents/Resources/LICENSE.txt"
codesign --force --sign - "$helper/Contents/Resources/personal-correct"
codesign --force --sign - "$helper"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "Local build: $app"
if [[ "${1:-}" == --dmg ]]; then
  staging=$(mktemp -d)
  trap 'rm -rf -- "$staging"' EXIT
  ditto "$app" "$staging/Espanso.app"
  ln -s /Applications "$staging/Applications"
  hdiutil create -ov -volname "Espanso Personal Development" -srcfolder "$staging" \
    -format UDZO target/mac/Espanso-Personal-dev.dmg
  echo "Development DMG: target/mac/Espanso-Personal-dev.dmg"
fi
