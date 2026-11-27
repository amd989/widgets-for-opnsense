#!/usr/bin/env bash
# Builds "Widgets for OPNsense.app" for macOS 13+: the Swift menu bar app with opnsense-widgetsd
# (the same daemon as on Linux) bundled in Contents/MacOS. Signed ad hoc, for this Mac.
#
# Usage: macos/build.sh [--install]
#   ARCH=arm64|x86_64   target architecture (default: this Mac's)
#   --install           copy the app to /Applications and (re)start it
#
# Output: macos/dist/Widgets for OPNsense.app
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
arch=${ARCH:-$(uname -m)}
case $arch in
  arm64) rid=osx-arm64 ;;
  x86_64) rid=osx-x64 ;;
  *) echo "Unsupported ARCH: $arch" >&2; exit 1 ;;
esac

name="Widgets for OPNsense"
dist=$here/dist
# Assemble and sign on the system disk: on exFAT (external drives) macOS keeps signature metadata
# in ._ files, which break the signature.
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app=$stage/$name.app
contents=$app/Contents

# Version from the latest v* tag (v1.2.3 -> 1.2.3), build number from the commit count.
version=$(git -C "$root" describe --tags --match 'v*' --abbrev=0 2>/dev/null | sed 's/^v//' || true)
version=${version:-0.0.0}
build=$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 0)

echo "Building $name $version ($build) for $arch"
mkdir -p "$contents/MacOS" "$contents/Resources" "$dist"

echo "Publishing opnsense-widgetsd ($rid)"
dotnet publish "$root/src/OPNsenseWidgets.Linux/OPNsenseWidgets.Linux.csproj" \
  -c Release -r "$rid" -o "$stage/daemon" --nologo -v quiet
install -m755 "$stage/daemon/opnsense-widgetsd" "$contents/MacOS/opnsense-widgetsd"

echo "Compiling the app"
# [!.]* skips the ._ metadata files macOS writes on exFAT volumes.
swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
  -o "$contents/MacOS/OPNsenseWidgets" "$here"/Sources/[!.]*.swift

cp "$here/Info.plist" "$contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $build" "$contents/Info.plist"
cp "$here/AppIcon.icns" "$contents/Resources/AppIcon.icns"

echo "Signing (ad hoc)"
codesign --force --sign - "$contents/MacOS/opnsense-widgetsd"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

rm -rf "$dist/$name.app"
ditto --norsrc --noextattr --noqtn "$app" "$dist/$name.app"
echo "Built: $dist/$name.app"

if [[ ${1:-} == "--install" ]]; then
  target="/Applications/$name.app"
  osascript -e "tell application id \"md.alejandro.opnsense-widgets\" to quit" 2>/dev/null || true
  for _ in {1..30}; do pgrep -xq OPNsenseWidgets || break; sleep 0.2; done
  rm -rf "$target"
  ditto "$app" "$target"   # from the signed copy on the system disk
  open "$target"
  echo "Installed: $target"
fi
