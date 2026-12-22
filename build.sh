#!/bin/bash
# Builds "build/R Highlighter.app" for Intel and Apple silicon, then runs its checks.
# Needs Apple's command line tools: xcode-select --install
set -euo pipefail
cd "$(dirname "$0")"

app="build/R Highlighter.app"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

for arch in x86_64 arm64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" Sources/*.swift -o "$work/$arch"
done

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "$work/x86_64" "$work/arm64" -output "$app/Contents/MacOS/RHighlighter"
cp Info.plist "$app/Contents/Info.plist"
cp style.json "$app/Contents/Resources/style.json"
codesign --force --sign - "$app"

"$app/Contents/MacOS/RHighlighter" --test
ditto -c -k --keepParent "$app" "build/R Highlighter.zip"
echo "Built $app"
