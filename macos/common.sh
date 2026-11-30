# Shared by build.sh (local install) and publish.sh (Mac App Store). Sourced, not run.
# Set by the caller: $here (macos/), $app (the bundle being assembled), $stage (scratch folder).

root=$(cd "$here/.." && pwd)
name="Widgets for OPNsense"
bundle_id=md.alejandro.opnsense-widgets

# 1.2.3: DISPLAY_VERSION (the release workflow's, from the tag), else the latest v* tag.
app_version() {
  local version=${DISPLAY_VERSION:-}
  if [[ -z $version ]]; then
    version=$(git -C "$root" describe --tags --match 'v*' --abbrev=0 2>/dev/null | sed -E 's/^v//; s/-.*//' || true)
  fi
  echo "${version:-0.0.0}"
}

# publish_daemon ARCH DESTINATION. The daemon is a .NET single-file program, so one per architecture.
# libSkiaSharp stays out (it would be unpacked to disk and loaded from there): it only draws the
# Windows fallback cards.
publish_daemon() {
  local rid
  case $1 in
    arm64) rid=osx-arm64 ;;
    x86_64) rid=osx-x64 ;;
    *) echo "Unsupported architecture: $1" >&2; return 1 ;;
  esac
  echo "Publishing opnsense-widgetsd ($rid)"
  dotnet publish "$root/src/OPNsenseWidgets.Linux/OPNsenseWidgets.Linux.csproj" \
    -c Release -r "$rid" -o "$stage/daemon-$1" --nologo -v quiet -clp:ErrorsOnly \
    -p:IncludeNativeLibrariesForSelfExtract=false -p:DebugType=none
  install -m755 "$stage/daemon-$1/opnsense-widgetsd" "$2"
}

# compile_app ARCH... (a universal binary for more than one)
compile_app() {
  local arch slices=()
  for arch in "$@"; do
    echo "Compiling the app ($arch)"
    # [!.]* skips the ._ metadata files macOS writes on exFAT volumes.
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
      -o "$stage/OPNsenseWidgets-$arch" "$here"/Sources/[!.]*.swift
    slices+=("$stage/OPNsenseWidgets-$arch")
  done
  lipo -create "${slices[@]}" -output "$app/Contents/MacOS/OPNsenseWidgets"
}

# add_resources VERSION BUILD
add_resources() {
  cp "$here/Info.plist" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $1" -c "Set :CFBundleVersion $2" "$app/Contents/Info.plist"
  cp "$here/AppIcon.icns" "$here/PrivacyInfo.xcprivacy" "$app/Contents/Resources/"
}
