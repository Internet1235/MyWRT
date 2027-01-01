#!/bin/bash
# Build an unsigned device IPA without copying cloud file-provider metadata into frameworks.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
version=$(awk '/^version:/ { print $2; exit }' pubspec.yaml)
base=${version%%[-+]*}
name=${IOS_BUILD_NAME:-$base}
number=${IOS_BUILD_NUMBER:-${version##*+}}
release="$name"
# Legacy pubspec versions use an Android date suffix; the published tag uses
# dots. The iOS marketing version remains a legal x.y.z triple.
if [[ "$name" = "$base" ]]; then
  release="${version%%+*}"
  release="${release/-/.}"
fi
if ! [[ "$name" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$number" =~ ^[0-9]+$ &&
        "$release" =~ ^[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)*$ ]]; then
  echo "Expected an x.y.z version and numeric build number in pubspec.yaml" >&2
  exit 1
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/mywrt-ios.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/source"
rsync -a --exclude='.dart_tool/' --exclude='build/' --exclude='xcuserdata/' \
  --exclude='ephemeral/' --exclude='Generated.xcconfig' --exclude='flutter_export_environment.sh' \
  --exclude='Pods/' --exclude='.symlinks/' --exclude='GeneratedPluginRegistrant.*' \
  assets ios lib packages pubspec.yaml pubspec.lock .metadata "$work/source/"
cd "$work/source"
# Xcode also defines a marketing version for direct IDE builds. Override the
# temporary plist so an explicit IOS_BUILD_NAME affects the actual artifact.
plutil -replace CFBundleShortVersionString -string "$name" ios/Runner/Info.plist
plutil -replace MyWRTReleaseVersion -string "$release" ios/Runner/Info.plist
flutter pub get --enforce-lockfile
flutter build ios --no-pub --release --no-codesign --build-name="$name" --build-number="$number"
app=build/ios/iphoneos/Runner.app
test -x "$app/Runner"
test -f "$app/Frameworks/App.framework/App"
test -f "$app/Frameworks/Flutter.framework/Flutter"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")" = "$name"
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$number"
test "$(plutil -extract MyWRTReleaseVersion raw "$app/Info.plist")" = "$release"
test ! -e "$app/embedded.mobileprovision"
# Remove Xcode debug-map entries containing machine-specific compilation paths.
# Keep executable instructions and runtime symbols intact.
xcrun strip -S "$app/Runner"

mkdir "$work/Payload"
cp -R "$app" "$work/Payload/"
cd "$work"
# Normalize archive permissions independently of the local SDK cache's umask.
chmod -R u+rwX,go+rX Payload
for executable in Runner Frameworks/App.framework/App Frameworks/Flutter.framework/Flutter; do
  chmod 755 "Payload/Runner.app/$executable"
  xcrun lipo -verify_arch arm64 "Payload/Runner.app/$executable"
done
ipa="MyWRT-$release-$number-unsigned.ipa"
zip -qry "$ipa" Payload
unzip -tq "$ipa"
mkdir -p "$root/build/ios/ipa"
mv "$ipa" "$root/build/ios/ipa/"
echo "Unsigned IPA — $root/build/ios/ipa/$ipa"
