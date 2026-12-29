#!/bin/sh
# Writes the appcast.xml that tells installed copies of Shelf about a release.
# Attach it to the GitHub release beside Shelf.zip: each copy asks the newest
# release for this file.
#
#     scripts/appcast.sh build/1.2/Shelf.zip
#
# The zip is signed with the update key in this Mac's Keychain (account
# "shelf"). SIGN_UPDATE is
# Sparkle's own tool, found in Xcode's packages if it is not given.
set -eu

zip="$1"
releases="${RELEASES:-https://github.com/Luqman2003/shelf-mac/releases/download}"
tool="${SIGN_UPDATE:-$(find ~/Library/Developer/Xcode/DerivedData/Shelf-*/SourcePackages/artifacts/sparkle -path '*/bin/sign_update' 2>/dev/null | head -1)}"
[ -x "$tool" ] || { echo "No sign_update. Open the project in Xcode once, or set SIGN_UPDATE." >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ditto -x -k "$zip" "$work"
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$work/Shelf.app/Contents/Info.plist"; }
version="$(info CFBundleShortVersionString)"
build="$(info CFBundleVersion)"
minimum="$(info LSMinimumSystemVersion)"
# sparkle:edSignature="…" length="…"
if [ -n "${KEY_FILE:-}" ]; then
  signature="$("$tool" --ed-key-file "$KEY_FILE" "$zip")"
else
  signature="$("$tool" --account shelf "$zip")"
fi

cat > "$(dirname "$zip")/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Shelf for Mac</title>
    <item>
      <title>Shelf $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <enclosure url="$releases/v$version/Shelf.zip" type="application/octet-stream" $signature/>
    </item>
  </channel>
</rss>
XML
echo "Shelf $version ($build): $(dirname "$zip")/appcast.xml"
