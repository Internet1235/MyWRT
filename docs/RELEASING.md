# Unified Android and iOS releases

MyWRT uses one repository and one release page for both apps. The shared
source is under `lib/` and `packages/`; native runners are under `android/`
and `ios/`. Do not fork release histories by platform.

## Versioning

Use one public release label for Android and iOS and keep the numeric build
number increasing. The source version in `pubspec.yaml` may use a date and
revision suffix. For example, `1.7.3-270101.1+39` maps to public label
`1.7.3.270101.1`, the three-component iOS system marketing version
`1.7.3` and build number `39`. The Android manifest uses the existing date
and revision formatting and an ABI-specific offset to its internal version
code. About shows the common release label on both platforms.

The iOS build script uses the source version by default. For a local test
only, `IOS_BUILD_NAME` and `IOS_BUILD_NUMBER` can override the iOS artifact
without changing the shared source. The script verifies the resulting
system version, build number and full public label before packaging.

A source-only commit does not create, replace or publish a release. Existing
release tags and attached packages remain associated with their original
source revision. See [Releases](https://github.com/liuayueeryuan0313/MyWRT/releases)
for what is downloadable now.

## Prepare and publish

- Build and test both platforms from the intended source revision:

  ```sh
  flutter pub get --enforce-lockfile
  flutter analyze lib test
  flutter test --timeout=60s
  flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
  # On macOS with Xcode:
  ./tool/build_ios.sh
  ```

- Attach architecture-specific APKs and the unsigned iOS IPA to the same
  GitHub Release with the exact corresponding source, including bundled
  Prism UI and its GPL-3.0 license and notices. Verify file integrity locally.
- Never publish personal development-signed IPAs, provisioning profiles,
  signing keys, local configuration, credentials, diagnostic captures or
  generated build caches.
- An unsigned IPA requires signing and device authorization before
  installation; it is not an App Store or TestFlight installation.
- Check that both assets and corresponding source download publicly and
  that the versions match before declaring a release complete.

Both applications query the same latest stable release. iOS compares
the complete release labels when both are available; it falls back to the
three-component marketing version when a legacy build has only that
version. Android retains its existing version ordering and offers a
compatible APK when available. When the newer release has no compatible
installation package, the application provides the release page instead;
iOS never offers an APK.

See [the iOS build guide](../ios/README.md) and
[the Chinese release guide](../ios/RELEASING.zh-CN.md).
