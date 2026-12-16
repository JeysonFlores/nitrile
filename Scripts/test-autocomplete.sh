#!/bin/bash
# Run after an opt-in Debug build, passing its derived data directory.
set -euo pipefail
data=$(cd "${1:?Pass the -derivedDataPath used for the Debug build}" && pwd)
cd "$(dirname "$0")/.."
lib="$data/Build/Intermediates.noindex/Nitrile.build/Debug/Nitrile.build/TexCompletion"
app="$data/Build/Products/Debug/Nitrile.app"
export TEXLAB="$app/Contents/Helpers/texlab"
swift test --package-path Autocomplete --disable-automatic-resolution
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
testapp="$work/EditorTest.app"
mkdir -p "$testapp/Contents/MacOS" "$testapp/Contents/Helpers"
cp "$TEXLAB" "$testapp/Contents/Helpers/"
swiftc -D NITRILE_AUTOCOMPLETE -I "$lib" -L "$lib" -lTexCompletion \
    Nitrile/Domain/Diagnostics.swift Nitrile/Features/Editor/*.swift Nitrile/Infrastructure/Completion/*.swift Tests/Completion/main.swift -o "$testapp/Contents/MacOS/Test"
"$testapp/Contents/MacOS/Test"
rm "$testapp/Contents/Helpers/texlab"
"$testapp/Contents/MacOS/Test" --missing
