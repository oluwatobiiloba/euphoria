#!/bin/zsh
# Builds Euphoria.app into ./build. Needs Xcode 27 and XcodeGen (brew install xcodegen).
#   Tools/build.sh                 Release build
#   CONFIGURATION=Debug Tools/build.sh
set -euo pipefail
cd "${0:A:h}/.."
config="${CONFIGURATION:-Release}"

# To sign with a certificate, put its SHA-1 hash in .signing-identity (git ignores it). The hashes are in:
#   security find-identity -v -p codesigning
# With one, macOS can tell that a new build is still the same app, and keeps its permission to control the music apps.
signing=()
if [[ -s .signing-identity ]]; then
  identity="$(<.signing-identity)"
  team="$(security find-certificate -a -Z -p | awk -v h="$identity" '/^SHA-1 hash:/{on=($3==h)} on' | openssl x509 -noout -subject -nameopt multiline | awk '/organizationalUnitName/{print $3}')"
  signing=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$identity" "DEVELOPMENT_TEAM=$team")
fi

xcodegen generate --quiet
xcodebuild -project Euphoria.xcodeproj -scheme Euphoria -configuration "$config" \
  -derivedDataPath build/DerivedData -destination 'platform=macOS,arch=arm64' -quiet "${signing[@]}" build

# Move, don't copy: macOS registers every copy of the wallpaper it finds, and could load an old one.
products="$PWD/build/DerivedData/Build/Products/$config"
helper=Contents/Helpers/EuphoriaWallpaper.app
hash() { codesign -dvvv "$1/Contents/Extensions/EuphoriaWallpaper.appex" 2>&1 | grep '^CDHash=' || true; }
new="$products/Euphoria.app" old=build/Euphoria.app
pluginkit -r "$products/EuphoriaWallpaper.app/Contents/Extensions/EuphoriaWallpaper.appex" 2>/dev/null || true
pluginkit -r "$new/$helper/Contents/Extensions/EuphoriaWallpaper.appex" 2>/dev/null || true
rm -rf "$products/EuphoriaWallpaper.app" "$products/EuphoriaWallpaper.appex"
if [[ -d "$old/$helper" && -n "$(hash "$old/$helper")" && "$(hash "$old/$helper")" == "$(hash "$new/$helper")" ]]; then
  # The wallpaper hasn't changed, so leave it where it is: replacing it would stop it.
  rsync -a --delete --exclude "/$helper" "$new/" "$old/"
  rm -rf "$new"
  echo "Built $PWD/$old. The wallpaper is unchanged and can stay on."
else
  rm -rf "$old"
  mv "$new" "$old"
  echo "Built $PWD/$old with a new wallpaper. Open it to load that: the desktop goes dark for a few seconds."
fi
