#!/bin/sh
# Read-only checks for a native development bundle or both slices of a release candidate.
set -eu
cd "$(dirname "$0")/.."
app="$1"
info="$app/Contents/Info.plist"
case "$#" in
  1) architectures="$(uname -m)" ;;
  2) [ "$2" = --universal ] || exit 2; architectures="arm64 x86_64" ;;
  *) exit 2 ;;
esac

check_field() {
  actual="$(plutil -extract "$1" raw -o - "$info")"
  [ "$actual" = "$2" ] || { echo "Unexpected $1: $actual" >&2; exit 1; }
}
plutil -lint -s "$info"
check_field CFBundleIdentifier dev.usagebuddy.app
check_field CFBundleName UsageBuddy
check_field CFBundleDisplayName UsageBuddy
check_field CFBundleExecutable UsageBuddy
check_field CFBundleShortVersionString "$(cat VERSION)"
check_field CFBundleVersion "$(cat BUILD_NUMBER)"
check_field LSMinimumSystemVersion 14.0
check_field CFBundleIconFile AppIcon.icns
check_field LSUIElement true
cmp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cmp LICENSE "$app/Contents/Resources/LICENSE"
codesign --verify --strict --deep --all-architectures "$app"
for name in UsageBuddy UsageBuddyClaude; do
  bin="$app/Contents/MacOS/$name"
  [ -x "$bin" ]
  codesign --verify --strict --all-architectures "$bin"
  for arch in $architectures; do
    xcrun lipo "$bin" -verify_arch "$arch"
    xcrun vtool -arch "$arch" -show-build "$bin" | grep -Eq 'minos 14\.0$'
    codesign -d --arch "$arch" --verbose=4 "$bin" 2>&1 | grep -Eq 'flags=.*runtime'
  done
done
echo "Verified UsageBuddy $(cat VERSION) ($(cat BUILD_NUMBER)), $architectures"
