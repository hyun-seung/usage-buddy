#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
minimum_os=14.0
if [ "$#" -eq 0 ]; then
  app_dir="$PWD/.build/UsageBuddy.app"
  architectures="$(uname -m)"
elif [ "$#" -eq 2 ] && [ "$1" = --universal ] && [ -d "$2" ]; then
  app_dir="$2/UsageBuddy.app"
  [ ! -e "$app_dir" ] && [ ! -L "$app_dir" ] || { echo 'Bundle already exists' >&2; exit 2; }
  architectures="arm64 x86_64"
else
  echo "Usage: sh scripts/build-app.sh [--universal empty-directory]" >&2
  exit 2
fi
app_version="$(cat VERSION)"
case "$app_version" in *[!0-9.]*) echo "Invalid VERSION" >&2; exit 1;; esac
app_build="$(cat BUILD_NUMBER)"
if ! printf '%s\n' "$app_version" | /usr/bin/grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  printf '%s\n' 'Invalid VERSION: expected X.Y.Z' >&2
  exit 1
fi
case "$app_build" in ''|*[!0-9]*) printf '%s\n' 'Invalid BUILD_NUMBER: expected a positive integer' >&2; exit 1;; esac
if [ "$app_build" -lt 1 ]; then
  printf '%s\n' 'Invalid BUILD_NUMBER: expected a positive integer' >&2
  exit 1
fi
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources" "$PWD/.build/module-cache"
cp Resources/AppIcon.icns "$app_dir/Contents/Resources/AppIcon.icns"
cp LICENSE "$app_dir/Contents/Resources/LICENSE"
work="$(mktemp -d "$PWD/.build/compile.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT

compile() {
  executable="$1"
  shift
  for arch in $architectures; do
    xcrun swiftc -swift-version 6 -warnings-as-errors -module-cache-path "$PWD/.build/module-cache" \
      -target "$arch-apple-macosx$minimum_os" -Xlinker -fatal_warnings -file-prefix-map "$PWD=." \
      "$@" -o "$work/$executable-$arch"
  done
  if [ "$architectures" = "arm64 x86_64" ]; then
    xcrun lipo -create "$work/$executable-arm64" "$work/$executable-x86_64" -output "$app_dir/Contents/MacOS/$executable"
  else
    mv "$work/$executable-$architectures" "$app_dir/Contents/MacOS/$executable"
  fi
}
if [ "$architectures" = "arm64 x86_64" ]; then
  set -- -O -whole-module-optimization
else
  set --
fi
compile UsageBuddy "$@" Sources/UsageBuddy/*.swift
compile UsageBuddyClaude "$@" Sources/UsageBuddy/ClaudeBridge.swift Sources/ClaudeStatus/main.swift
cat > "$app_dir/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.usagebuddy.app</string>
<key>CFBundleName</key><string>UsageBuddy</string>
<key>CFBundleDisplayName</key><string>UsageBuddy</string>
<key>CFBundleExecutable</key><string>UsageBuddy</string>
<key>CFBundleIconFile</key><string>AppIcon.icns</string>
<key>LSMinimumSystemVersion</key><string>$minimum_os</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$app_version</string>
<key>CFBundleVersion</key><string>$app_build</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint -s "$app_dir/Contents/Info.plist"
codesign --force --sign - --options runtime "$app_dir/Contents/MacOS/UsageBuddyClaude"
codesign --force --sign - --options runtime "$app_dir"
codesign --verify --deep --strict "$app_dir"
printf '%s\n' "$app_dir"
