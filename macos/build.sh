#!/usr/bin/env bash
# Builds "Widgets for OPNsense.app" for macOS 13+: the Swift menu bar app with opnsense-widgetsd
# (the same daemon as on Linux) bundled in Contents/MacOS. Signed ad hoc and not sandboxed, for
# this Mac; publish.sh builds the Mac App Store package.
#
# Usage: macos/build.sh [--install]
#   ARCH=arm64|x86_64   target architecture (default: this Mac's)
#   --install           copy the app to /Applications and (re)start it
#
# Output: macos/dist/Widgets for OPNsense.app
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
# Assemble and sign on the system disk: on exFAT (external drives) macOS keeps signature metadata
# in ._ files, which break the signature.
stage=$(mktemp -d)
trap 'rm -rf "${stage:?}"' EXIT
app="$stage/Widgets for OPNsense.app"
source "$here/common.sh"

arch=${ARCH:-$(uname -m)}
dist=$here/dist
version=$(app_version)
build=$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 0)

echo "Building $name $version ($build) for $arch"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$dist"
publish_daemon "$arch" "$app/Contents/MacOS/opnsense-widgetsd"
compile_app "$arch"
add_resources "$version" "$build"

echo "Signing (ad hoc)"
codesign --force --sign - "$app/Contents/MacOS/opnsense-widgetsd"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

rm -rf "${dist:?}/${name:?}.app"
ditto --norsrc --noextattr --noqtn "$app" "$dist/$name.app"
echo "Built: $dist/$name.app"

if [[ ${1:-} == "--install" ]]; then
  target="/Applications/${name:?}.app"
  osascript -e "tell application id \"$bundle_id\" to quit" 2>/dev/null || true
  for _ in {1..30}; do pgrep -xq OPNsenseWidgets || break; sleep 0.2; done
  rm -rf "${target:?}"
  ditto "$app" "$target"   # from the signed copy on the system disk
  open "$target"
  echo "Installed: $target"
fi
