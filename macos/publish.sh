#!/usr/bin/env bash
# Builds a signed .pkg of the Mac app for the Mac App Store: universal, sandboxed. Upload it with
# Transporter, or let the release workflow do it (STORE.md).
#
# Needs, in the keychain:
#   - "Apple Distribution" (signs the app)
#   - "3rd Party Mac Developer Installer" (signs the .pkg)
# and a Mac App Store provisioning profile for md.alejandro.opnsense-widgets named "$PROFILE".
#
# Usage: macos/publish.sh [BUILD]          build number; each upload needs a higher one
#        macos/publish.sh --sandbox-test   the same app signed ad hoc under another bundle id, to
#                                          run in the sandbox here without a profile
#   DISPLAY_VERSION=1.2.3   overrides the version from the latest tag
#   PROFILE=...             profile name (default "Widgets for OPNsense Mac App Store")
#
# Output: macos/dist/WidgetsForOPNsense-<version>.pkg
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
stage=$(mktemp -d)   # on the system disk, see build.sh
trap 'rm -rf "${stage:?}"' EXIT
app="$stage/Widgets for OPNsense.app"
source "$here/common.sh"

test_build=false
if [[ ${1:-} == "--sandbox-test" ]]; then test_build=true; shift; fi

dist=$here/dist
version=$(app_version)
build=${1:-$(date +%y%m%d).$((10#$(date +%H%M)))}
profile_name=${PROFILE:-Widgets for OPNsense Mac App Store}

if $test_build; then
  key=-
else
  # Check everything before the long build.
  key=$(security find-identity -v -p codesigning | grep -o '"Apple Distribution: [^"]*"' | head -1 | tr -d '"' || true)
  installer=$(security find-identity -v | grep -o '"3rd Party Mac Developer Installer: [^"]*"' | head -1 | tr -d '"' || true)
  if [[ -z $key ]]; then
    echo "No Apple Distribution certificate in the keychain (Xcode > Settings > Accounts > Manage Certificates)." >&2
    exit 1
  fi
  if [[ -z $installer ]]; then
    echo "No \"3rd Party Mac Developer Installer\" certificate in the keychain (Manage Certificates > + > Mac Installer Distribution)." >&2
    exit 1
  fi

  profile=
  for file in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/"*.provisionprofile \
              "$HOME/Library/MobileDevice/Provisioning Profiles/"*.provisionprofile; do
    [[ -f $file ]] || continue
    security cms -D -i "$file" > "$stage/profile.plist" 2>/dev/null || continue
    if [[ $(plutil -extract Name raw -o - "$stage/profile.plist") == "$profile_name" ]]; then
      profile=$file
      break
    fi
  done
  if [[ -z $profile ]]; then
    echo "No provisioning profile named \"$profile_name\" (see macos/STORE.md, One-time setup)." >&2
    exit 1
  fi

  app_id=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:com.apple.application-identifier" "$stage/profile.plist")
  team=$(plutil -extract TeamIdentifier.0 raw -o - "$stage/profile.plist")
  if [[ $app_id != "$team.$bundle_id" ]]; then
    echo "Profile \"$profile_name\" is for $app_id, not $bundle_id." >&2
    exit 1
  fi
fi

echo "Building $name $version ($build), Apple silicon and Intel"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$dist"
for arch in arm64 x86_64; do
  publish_daemon "$arch" "$app/Contents/MacOS/opnsense-widgetsd-$arch"
done
compile_app arm64 x86_64
add_resources "$version" "$build"

# What Xcode would add: App Store Connect checks which SDK and Xcode built the app.
plist=$app/Contents/Info.plist
sdk=$(xcrun --sdk macosx --show-sdk-version)
sdk_build=$(xcrun --sdk macosx --show-sdk-build-version)
xcode_build=$(xcodebuild -version | awk '/Build version/ {print $3}')
# 27.2 -> 2720, 26.4.1 -> 2641
xcode=$(xcodebuild -version | awk '/^Xcode/ {split($2, v, "."); printf "%02d%d%d", v[1], v[2], v[3]}')
for entry in "BuildMachineOSBuild=$(sw_vers -buildVersion)" DTCompiler=com.apple.compilers.llvm.clang.1_0 \
             "DTPlatformBuild=$sdk_build" DTPlatformName=macosx "DTPlatformVersion=$sdk" \
             "DTSDKBuild=$sdk_build" "DTSDKName=macosx$sdk" "DTXcode=$xcode" "DTXcodeBuild=$xcode_build"; do
  plutil -insert "${entry%%=*}" -string "${entry#*=}" "$plist"
done

cp "$here/App.entitlements" "$stage/app.entitlements"
if $test_build; then
  bundle_id=$bundle_id.sandbox-test
  plutil -replace CFBundleIdentifier -string "$bundle_id" "$plist"
else
  /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $app_id" \
    -c "Add :com.apple.developer.team-identifier string $team" "$stage/app.entitlements"
  cp "$profile" "$app/Contents/embedded.provisionprofile"
fi
xattr -cr "$app"   # App Store Connect refuses quarantined files (a downloaded profile is one)
chmod -R u+rw,go+r "$app"

echo "Signing"
for arch in arm64 x86_64; do
  codesign --force --sign "$key" --identifier "$bundle_id.daemon" \
    --entitlements "$here/Daemon.entitlements" "$app/Contents/MacOS/opnsense-widgetsd-$arch"
done
codesign --force --sign "$key" --entitlements "$stage/app.entitlements" "$app"

echo "Checking the app"
codesign --verify --deep --strict "$app"
if [[ $(lipo -archs "$app/Contents/MacOS/OPNsenseWidgets" | tr ' ' '\n' | sort | xargs) != "arm64 x86_64" ]]; then
  echo "The app is not universal." >&2
  exit 1
fi
# Every program in the bundle must be sandboxed.
for binary in "$app" "$app"/Contents/MacOS/opnsense-widgetsd-*; do
  entitlements=$(codesign -d --entitlements - --xml "$binary" 2>/dev/null)
  if [[ $entitlements != *com.apple.security.app-sandbox* ]]; then
    echo "Not sandboxed: $binary" >&2
    exit 1
  fi
done

if $test_build; then
  out=$(mktemp -d)/app   # not cleaned up: it is the result
  ditto "$app" "$out/$name.app"
  echo "Built: $out/$name.app"
  echo "Run it on its own port: \"$out/$name.app/Contents/MacOS/OPNsenseWidgets\" -port 47821"
  exit 0
fi

pkg=$dist/WidgetsForOPNsense-$version.pkg
# On the system disk first: productbuild crashes writing to an exFAT volume (BOMStream overflow).
productbuild --component "$app" /Applications --sign "$installer" "$stage/app.pkg"
pkgutil --check-signature "$stage/app.pkg" > /dev/null
cp -X "$stage/app.pkg" "$pkg"
echo "Done: $pkg (build $build)"
