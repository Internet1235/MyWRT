# MyWRT iOS

The development target supports iPhone and iPad running iOS 15 or later. The app shares the Flutter UI, offline demo and router clients with Android. The Android and iOS clients check the same GitHub Releases feed. iOS only offers an IPA when one is attached; it shows a release-only notice otherwise. Router package and plugin updates are unaffected.

[双平台发布与检查更新建议](RELEASING.zh-CN.md)

## Build an unsigned IPA

Use macOS with Xcode and Flutter 3.50.1 (Dart 3.14). Run from the repository root.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
flutter pub get --enforce-lockfile
flutter analyze lib test
flutter test --timeout=60s
./tool/build_ios.sh
```

The script builds in a temporary directory to keep file-provider metadata out of the frameworks. It strips the Android date suffix from the system marketing version, preserves the full shared release label in `MyWRTReleaseVersion` (shown in About), and preserves the numeric build number. For example, `1.7.1-261224.3+27` with `IOS_BUILD_NUMBER=29` produces `build/ios/ipa/MyWRT-1.7.1.261224.3-29-unsigned.ipa`, with system version 1.7.1 and shared release version 1.7.1.261224.3. Sign the app before installing it on a physical device. To test update detection without changing the shared source version, run `IOS_BUILD_NAME=1.7.0 IOS_BUILD_NUMBER=28 ./tool/build_ios.sh`. This override changes only the iOS artifact.

## Run in Xcode

Use a checkout outside cloud-synced folders if Xcode reports a Finder metadata error. Run `flutter pub get` and `flutter build ios --config-only --debug --no-codesign`. Keep the Runner marketing version and full release label aligned with `pubspec.yaml` for direct Xcode builds. Open `ios/Runner.xcworkspace`. For a device, select your development team under **Runner → Signing & Capabilities** and use a bundle identifier available to that team. The default is `com.maofan.mywrt`. Keep local team and provisioning settings out of shared commits.

For an offline smoke test, tap **Test Mode** in the upper-right corner of the login screen. No router credentials are required. The Swift tests in `RunnerTests` target iOS 17 or later and can be run with Product → Test.

## Device checks

- Connect to a router that you manage. Confirm the local network prompt, login and live dashboard refresh. Check recovery after denying access and then enabling it in Settings.
- Save a test profile and verify auto-login across restarts. Disable password saving, sign out, and confirm the password is no longer filled in.
- Import a disposable SSH key using Files. Verify the original file remains intact. Test copying a small file in both directions, canceling the picker, and opening it again.
- Check the terminal keyboard, background and foreground transitions, landscape orientation and iPad layout.

`RouterBridge.swift` implements the `maofan_router/prefs` channel. Ordinary preferences use namespaced UserDefaults keys. `RouterCredentials.swift` uses the iOS Keychain for secrets. System file imports use sandbox copies, and exports accept regular files from the app's temporary directory.

## Native tab navigation

After the first successful login or demo session, long-press the MyWRT Home Screen icon for the four tab shortcuts. With a hardware keyboard, use ⌘1 through ⌘4 in tab order. The iOS scene sends stable tab IDs through `mywrt/navigation`. A cold launch waits for the authenticated Flutter shell before delivering the selected tab. If an editor or a modal route is active, navigation is ignored to protect unsaved changes.

On iOS, NavigationDock hosts a UITabBar. UIKit provides its glass and selection effects on iOS 26 and later, and its standard appearance on earlier versions. Flutter supplies the labels, icons, theme colors and selected page. The bar stays expanded during scrolling. The Swift controller registers keyboard commands and the scene supplies selection feedback for page swipes. Test a background shortcut and a cold launch separately. Check haptic feedback on an iPhone.

## System interactions

- Tap the status bar to return to the top of the active tab. This leaves other tabs, sheets, and dashboard editing alone. Flutter supplies the tap event. The controller keeps a single scroll view eligible to receive it.
- Long-press an editable field to open the system edit menu on supported iOS versions. Read-only fields retain the Prism menu.
- In the Home Wi-Fi card, open the QR code, select a network and long-press the code. Confirm the warning to open the iOS share sheet. The image contains the network credentials. MyWRT creates it in memory and does not automatically send it or save it to Photos. The share sheet uses a local preview and anchors to the visible code on iPad.
- Backgrounding replaces the app switcher snapshot with the launch screen. Returning to the app restores the current route and scroll position.
