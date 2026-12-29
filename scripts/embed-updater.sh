#!/bin/sh
# Puts the updater and Sparkle into a build that has somewhere to update
# from. Xcode can't: Sparkle has no Catalyst version for it to embed.
set -eu

app="$TARGET_BUILD_DIR/$WRAPPER_NAME/Contents"
rm -rf "$app/PlugIns/Updater.plugin" "$app/Frameworks/Sparkle.framework"
[ -n "${SHELF_UPDATE_FEED:-}" ] || exit 0
[ -n "${SHELF_UPDATE_KEY:-}" ] || { echo "error: SHELF_UPDATE_KEY is empty, so this build could not trust its own updates"; exit 1; }

products="$BUILD_DIR/$CONFIGURATION"
sparkle="$app/Frameworks/Sparkle.framework"
mkdir -p "$app/PlugIns" "$app/Frameworks"
ditto "$products/Updater.plugin/" "$app/PlugIns/Updater.plugin"
# An archive puts a second Sparkle inside the plug-in.
rm -rf "$app/PlugIns/Updater.plugin/Contents/Frameworks"
ditto "$products/Sparkle.framework" "$sparkle"
# Shelf may use the network itself, so it needs no helper to download.
rm -rf "$sparkle/Versions/B/XPCServices/Downloader.xpc"
# Headers are for building against.
for part in Headers PrivateHeaders Modules; do rm -rf "${sparkle:?}/$part" "$sparkle/Versions/B/$part"; done

# From the inside out: each signature covers what is inside it.
sign() { codesign --force --options runtime ${OTHER_CODE_SIGN_FLAGS:-} --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$@"; }
sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
sign "$sparkle/Versions/B/Autoupdate"
sign "$sparkle/Versions/B/Updater.app"
sign "$sparkle"
sign "$app/PlugIns/Updater.plugin"
