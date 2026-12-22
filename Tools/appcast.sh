#!/bin/zsh
# appcast.sh <disk image> <Sparkle's sign_update>   Writes appcast.xml, which installed copies of Euphoria read to
# find the newest version. Commit and push it only after the disk image is on the GitHub release page: from then
# on, Euphoria offers it to people. What's new comes from CHANGES.md.
#
# The signature is made with Euphoria's update key, in the login keychain under "Private key for signing Sparkle
# updates". Keep a copy of that key somewhere safe: installed copies accept no update without it.
set -euo pipefail
cd "${0:A:h}/.."
image="$1" sign="$2"
value() { awk -F'"' -v name="$1:" '$1 ~ "^ *" name { print $2; exit }' project.yml; }
version=$(value MARKETING_VERSION) build=$(value CURRENT_PROJECT_VERSION) system=$(value MACOSX_DEPLOYMENT_TARGET)
changes=$(awk -v version="$version" '/^## /{ on = ($2 == version); next } on && /^- /{ sub(/^- /, ""); print "          <li>" $0 "</li>" }' CHANGES.md)
[[ -n "$changes" ]] || { echo "CHANGES.md says nothing about $version, so I stopped." >&2; exit 1; }
signature=$("$sign" "$image") # sparkle:edSignature="…" length="…"
[[ "$signature" == sparkle:edSignature=\"*\"\ length=\"$(stat -f %z "$image")\" ]] || { echo "The disk image could not be signed for updates: $signature" >&2; exit 1; }
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Euphoria</title>
    <item>
      <title>Euphoria $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$system</sparkle:minimumSystemVersion>
      <description><![CDATA[
        <ul>
$changes
        </ul>
        <p>Your desktop goes dark for a few seconds while the new wallpaper loads.</p>
      ]]></description>
      <enclosure url="https://github.com/oluwatobiiloba/euphoria/releases/download/v$version/${image:t}" type="application/octet-stream" $signature />
    </item>
  </channel>
</rss>
XML
xmllint --noout appcast.xml
echo "Ready: $PWD/appcast.xml. Push it after publishing the release."
