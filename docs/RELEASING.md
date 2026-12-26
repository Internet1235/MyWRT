# Unified Android and iOS releases

MyWRT uses one repository and one release page for both apps. The shared
source is under `lib/` and `packages/`; native runners are under `android/`
and `ios/`. Do not fork release histories by platform.

## Current release

The existing tag `1.7.1.261224.3` remains unchanged. Its Android APKs remain
unchanged. The corresponding iOS release displays `1.7.1.261224.3` in About.
The Apple bundle has the required three-component marketing version `1.7.1`,
iOS build number `29`, and the complete public release label in
`MyWRTReleaseVersion`.

```sh
flutter pub get --enforce-lockfile
flutter analyze lib test
flutter test --timeout=60s
IOS_BUILD_NUMBER=29 ./tool/build_ios.sh
```

For subsequent versions, use a shared three-component public release version
such as `1.7.2`. Keep platform build numbers independently increasing; see
[the iOS build guide](../ios/README.md) and
[the Chinese release guide](../ios/RELEASING.zh-CN.md).

## Publish

- Build and test both platforms from the intended source revision. For
  Android, use `flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64`.
- Attach architecture-specific APKs and the unsigned iOS IPA to the same
  GitHub Release, with SHA-256 checksums and the exact corresponding source
  (including bundled Prism UI and its GPL-3.0 license and notices).
- Never publish personal development-signed IPAs, provisioning profiles,
  signing keys, local configuration, credentials, or generated build caches.
- An unsigned IPA must be signed for the intended iOS device before it can
  be installed; the download is not an App Store or TestFlight installation.
- Check that both assets and corresponding source download publicly and
  that the versions match before declaring a release complete.

Both applications query the same latest stable release. On iOS, legacy
Android date and revision suffixes are not part of the update ordering.
When an IPA is not attached to a newer release, iOS shows a release-only notice
rather than offering an APK. Android continues using its existing APK updater.
