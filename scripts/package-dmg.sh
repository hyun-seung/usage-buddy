#!/bin/sh
# No implicit signing identity, external submission, publish or install.
set -eu
cd "$(dirname "$0")/.."
case "$#" in
  0) mode=--local ;;
  1) mode="$1" ;;
  *) exit 2 ;;
esac
case "$mode" in
  --local) suffix="-local" ;;
  --notarize)
    : "${DEVELOPER_ID_APPLICATION:?Set the full Developer ID Application signing identity}"
    : "${NOTARY_PROFILE:?Set the notarytool Keychain profile name}"
    case "$DEVELOPER_ID_APPLICATION" in
      "Developer ID Application: "*) ;;
      *) echo 'Expected a Developer ID Application identity.' >&2; exit 2 ;;
    esac
    security find-identity -v -p codesigning | grep -Fq "\"$DEVELOPER_ID_APPLICATION\"" || {
      echo 'No matching valid signing identity.' >&2; exit 1;
    }
    suffix="" ;;
  *) echo "Usage: sh scripts/package-dmg.sh [--local|--notarize]" >&2; exit 2 ;;
esac
mkdir -p .build/dist
work="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
root="$work/root"
mount="$work/volume"
mkdir "$root" "$mount"
mounted=false
cleanup() {
  if [ "$mounted" = true ]; then
    hdiutil detach "$mount" -quiet || { echo "Detach manually: $mount" >&2; return; }
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
sh scripts/build-app.sh --universal "$root"
app="$root/UsageBuddy.app"
file="UsageBuddy-$(cat VERSION)-$(cat BUILD_NUMBER)-universal$suffix.dmg"
image="$work/$file"
if [ "$mode" = --notarize ]; then
  for target in "$app/Contents/MacOS/UsageBuddyClaude" "$app"; do
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$target"
  done
fi
sh scripts/verify-app.sh "$app" --universal
ln -s /Applications "$root/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname UsageBuddy -srcfolder "$root" "$image"
if [ "$mode" = --notarize ]; then
  codesign --timestamp -s "$DEVELOPER_ID_APPLICATION" -i dev.usagebuddy.dmg "$image"
  xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait --output-format plist > "$work/result.plist"
  if [ "$(plutil -extract status raw -o - "$work/result.plist")" != "Accepted" ]; then
    echo "Not accepted. Check notarytool log for this submission:" >&2
    plutil -extract id raw -o - "$work/result.plist" >&2
    exit 1
  fi
  xcrun stapler staple "$image"
  xcrun stapler validate "$image"
  codesign --verify --strict "$image"
  spctl --assess --type open --context context:primary-signature "$image"
fi
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image"
mounted=true
[ "$(readlink "$mount/Applications")" = /Applications ]
diff -qr "$app" "$mount/UsageBuddy.app"
sh scripts/verify-app.sh "$mount/UsageBuddy.app" --universal
hdiutil detach -quiet "$mount"
mounted=false
(cd "$work" && shasum -a 256 "$file" > "$file.sha256" && shasum -a 256 -c "$file.sha256")
mv "$image" "$image.sha256" .build/dist/
echo "Created .build/dist/$file"
