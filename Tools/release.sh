#!/bin/zsh
# Builds a signed, notarized disk image of Euphoria for a GitHub release, in build/release. It publishes nothing, and it
# leaves the Euphoria in build/ and the wallpaper alone.
#
# One-time setup (needs a paid Apple Developer Program membership):
#   1. Xcode → Settings → Accounts → Manage Certificates → + → "Developer ID Application".
#   2. Make an app-specific password at account.apple.com, then store it for notarytool:
#        xcrun notarytool store-credentials euphoria-notary --apple-id <your Apple ID> --team-id <TEAM ID>
#
# Then:  Tools/release.sh
#   NOTARY_PROFILE=name   keychain profile from step 2 (default: euphoria-notary)
#   SKIP_NOTARIZE=1       sign only, for a quick local check
set -euo pipefail
cd "${0:A:h}/.."

profile="${NOTARY_PROFILE:-euphoria-notary}"
out=build/release
rm -rf "$out" # so that a failed run leaves nothing that looks finished
# Built and signed out of Spotlight's sight: macOS registers every wallpaper it finds, and could load this one.
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="$work/Euphoria.app"

identity_line=$(security find-identity -v -p codesigning | grep -m1 '"Developer ID Application' || true)
if [[ -z "$identity_line" ]]; then
  echo "No Developer ID Application certificate in the keychain. See the setup steps at the top of this script." >&2
  exit 1
fi
identity=$(sed -E 's/^ *[0-9]+\) ([0-9A-F]{40}) .*/\1/' <<< "$identity_line")
version=$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' project.yml)
echo "Euphoria $version, signing as: $(sed -E 's/.*"(.*)"/\1/' <<< "$identity_line")"

xcodegen generate --quiet
xcodebuild -project Euphoria.xcodeproj -scheme Euphoria -configuration Release -derivedDataPath "$work/DerivedData" \
  -destination 'platform=macOS,arch=arm64' -quiet CODE_SIGNING_ALLOWED=NO build
ditto "$work/DerivedData/Build/Products/Release/Euphoria.app" "$app"

helper="$app/Contents/Helpers/EuphoriaWallpaper.app"

# The programs carry debugging notes with the full paths of the source files, and so the name of whoever built them.
listener="$app/Contents/Frameworks/EuphoriaNowPlaying.dylib"
programs=("$app/Contents/MacOS/Euphoria" "$listener" "$helper/Contents/MacOS/EuphoriaWallpaper" "$helper/Contents/Extensions/EuphoriaWallpaper.appex/Contents/MacOS/EuphoriaWallpaper")
strip -S -x "${programs[@]}"
if grep -a -q -F -e "$HOME" -e "$work" "${programs[@]}"; then
  echo "A program still contains a path from this Mac, so I stopped." >&2
  exit 1
fi

# From the inside out: the updater, the Now Playing helper, the wallpaper, the small app that holds it, then Euphoria.
sign() { codesign --force --timestamp --options runtime --sign "$identity" "$@"; }
sparkle="$app/Contents/Frameworks/Sparkle.framework"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices" # only sandboxed apps need these
sign "$sparkle/Versions/B/Autoupdate"
sign "$sparkle/Versions/B/Updater.app"
sign "$sparkle"
sign "$listener"
sign --entitlements Wallpaper/EuphoriaWallpaper.entitlements "$helper/Contents/Extensions/EuphoriaWallpaper.appex"
sign "$helper"
sign --entitlements App/Euphoria.entitlements "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# A long upload can be cut off, so it gets three tries. Apple turning the app down is not retried.
notarize() {
  local try log="$work/notary.txt"
  for try in 1 2 3; do
    if xcrun notarytool submit "$1" --keychain-profile "$profile" --wait 2>&1 | tee "$log" && grep -q "status: Accepted" "$log"; then return; fi
    if grep -q "status: Invalid\|status: Rejected" "$log"; then break; fi
    echo "The upload didn't finish (try $try of 3)." >&2
    sleep 10
  done
  echo "Not notarized, so I stopped." >&2
  return 1
}

# Before the slow part, so that a problem shows at once. dmgbuild lays out the window without opening Finder.
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install -q --disable-pip-version-check dmgbuild==1.6.5 ds-store==1.3.1 mac-alias==2.2.2
mkdir "$work/art"
swift Tools/dmg/background.swift "$work/art"

if [[ -z "${SKIP_NOTARIZE:-}" ]]; then
  ditto -c -k --keepParent "$app" "$work/notarize.zip"
  echo "Sending to Apple for notarization. This usually takes a few minutes."
  notarize "$work/notarize.zip"
  xcrun stapler staple "$app"
  spctl --assess --type execute --verbose=2 "$app"
fi

name="Euphoria-$version.dmg"
"$work/venv/bin/dmgbuild" -s Tools/dmg/settings.py -D app="$app" -D art="$work/art" Euphoria "$work/$name"
codesign --force --timestamp --sign "$identity" "$work/$name"
if [[ -z "${SKIP_NOTARIZE:-}" ]]; then
  echo "Sending the disk image to Apple."
  notarize "$work/$name"
  xcrun stapler staple "$work/$name"
  spctl --assess --type open --context context:primary-signature --verbose=2 "$work/$name"
fi

mkdir -p "$out"
mv "$work/$name" "$out/$name"
(cd "$out" && shasum -a 256 "$name" | tee "$name.sha256")

# What installed copies read to find this version. It goes online last, once the disk image can be downloaded.
[[ -n "${SKIP_NOTARIZE:-}" ]] || Tools/appcast.sh "$out/$name" "$work/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
echo "Ready: $PWD/$out/$name"
