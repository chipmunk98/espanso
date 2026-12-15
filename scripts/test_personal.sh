#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
c++ -std=c++14 -Wall -Wextra -Werror espanso-detect/src/mac/layout_chord_test.cpp -o "$tmp/chord"
"$tmp/chord"
rustc --edition=2021 --test espanso-engine/src/autocorrect.rs -o "$tmp/basic"
"$tmp/basic"
cat > "$tmp/text.rs" <<EOF
#[path = "$PWD/espanso-engine/src/autocorrect.rs"]
mod autocorrect;
#[path = "$PWD/espanso-engine/src/personal_text.rs"]
mod personal_text;
EOF
rustc --edition=2021 --test "$tmp/text.rs" -o "$tmp/text"
"$tmp/text"
swiftc -swift-version 5 personal-macos/Grammar.swift personal-macos/tests/GrammarTests.swift -o "$tmp/grammar"
"$tmp/grammar"
