import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maofan_router/data/prefs_store.dart';
import 'package:maofan_router/data/router_store.dart';
import 'package:maofan_router/main.dart';
import 'package:maofan_router/views/login_view.dart';
import 'package:maofan_router/views/settings_view.dart';

const _releasePage =
    'https://github.com/liuayueeryuan0313/MyWRT/releases/tag/1.7.1.261224.3';
const _apk = 'https://example.org/MyWRT-arm64.apk';
const _ipa = 'https://example.org/MyWRT-unsigned.ipa';

class _TestPrefs extends PrefsStore {
  _TestPrefs() : super.inMemory();

  final openedUrls = <String>[];

  @override
  Future<({String versionName, int versionCode})> getPackageInfo() async =>
      (versionName: '1.7.0', versionCode: 28);

  @override
  Future<bool> openUrl(String url) async {
    openedUrls.add(url);
    return true;
  }
}


void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('iPhone login opens the offline router with safe area insets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    addTearDown(tester.view.reset);
    final prefs = PrefsStore.inMemory();
    await prefs.setString('language', 'zh_CN');
    final store = RouterStore(prefs: prefs);
    addTearDown(store.dispose);
    await store.init();
    await tester.pumpWidget(MaofanRouterApp(store: store));
    expect(find.byType(LoginView), findsOneWidget);
    final demo = find.text('测试模式');
    expect(demo.hitTestable(), findsOneWidget);
    expect(find.text('连接').hitTestable(), findsOneWidget);
    await tester.tap(demo);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(store.activeProfile?.isDemo, isTrue);
    expect(find.byType(RouterShell), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox.shrink());
    store.stopPolling();
  }, variant: ios);

  test('shared releases parse legacy Android tags and platform-specific assets', () {
    final release = AppReleaseInfo.fromGithubJson({
      'tag_name': '1.7.1.261224.3',
      'html_url': _releasePage,
      'published_at': '2026-12-24T15:03:46Z',
      'body': '# Updates\n- Fixes',
      'assets': [
        {'name': 'MyWRT-arm64.apk', 'browser_download_url': _apk},
        {'name': 'MyWRT-x86.apk', 'browser_download_url': 'https://example.org/x86.apk'},
      ],
    })!;
    expect(release.version, '1.7.1.261224.3');
    expect(release.apkDownloadUrl, _apk);
    expect(release.ipaDownloadUrl, isNull);
    expect(release.notes, ['Updates', 'Fixes']);
    expect(release.publishedDate, '2026-12-24');

    final combined = AppReleaseInfo.fromGithubJson({
      'tag_name': 'v1.7.2',
      'assets': [
        {'name': 'MyWRT-arm64.apk', 'browser_download_url': _apk},
        {'name': 'MyWRT-simulator.ipa', 'browser_download_url': 'https://example.org/simulator.ipa'},
        {'name': 'MyWRT-development.ipa', 'browser_download_url': 'https://example.org/development.ipa'},
        {'name': 'MyWRT-unsigned.ipa', 'browser_download_url': _ipa},
      ],
    })!;
    expect(combined.version, '1.7.2');
    expect(combined.apkDownloadUrl, _apk);
    expect(combined.ipaDownloadUrl, _ipa);

    final noAssets = AppReleaseInfo.fromGithubJson({'tag_name': '1.7.2'})!;
    expect(noAssets.ipaDownloadUrl, isNull);
    expect(noAssets.apkDownloadUrl, isNull);
    expect(AppReleaseInfo.fromGithubJson({'tag_name': 'nightly'}), isNull);
    expect(AppReleaseInfo.fromGithubJson({}), isNull);
  });

  test('iOS compares common release versions and Android keeps date/build ordering', () {
    int iOS(String release, String current) =>
        RouterStore.compareAppReleaseVersions(
          release, current, platform: TargetPlatform.iOS);
    expect(iOS('1.7.1.261224.3', '1.7.0'), greaterThan(0));
    expect(iOS('1.7.1.261224.3', '1.7.1'), 0);
    expect(iOS('1.7.1.261224.3', '1.7.1.261224.3'), 0);
    expect(iOS('1.7.1.261224.4', '1.7.1.261224.3'), greaterThan(0));
    expect(iOS('v1.7.2', '1.7.1'), greaterThan(0));
    expect(iOS('v1.7.2', '1.7.2'), 0);
    expect(iOS('1.7.1', '1.7.2'), lessThan(0));
    expect(iOS('1.10.0', '1.9.0'), greaterThan(0));
    expect(
      RouterStore.compareAppReleaseVersions(
        '1.7.1.261224.3', '1.7.1.261224(2)',
        platform: TargetPlatform.android,
      ),
      greaterThan(0),
    );
  });

  testWidgets('iOS automatically and manually checks the shared release, never offers an APK', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    var requests = 0;
    var fail = false;
    AppReleaseInfo? release = const AppReleaseInfo(
      version: '1.7.1.261224.3',
      tagName: '1.7.1.261224.3',
      htmlUrl: _releasePage,
      apkDownloadUrl: _apk,
    );
    final prefs = _TestPrefs();
    await prefs.setString('language', 'zh_CN');
    final store = RouterStore(
      prefs: prefs,
      appReleaseFetcher: () async {
        requests++;
        if (fail) throw StateError('offline');
        return release;
      },
    );
    addTearDown(store.dispose);
    await store.init();
    await tester.pump();
    expect(store.autoCheckAppUpdate, isTrue);
    expect(requests, 1);
    expect(store.hasAppUpdate, isTrue);
    expect(store.latestAppReleaseHasIOSPackage, isFalse);

    await tester.pumpWidget(MaofanRouterApp(store: store));
    Navigator.of(tester.element(find.byType(LoginView))).push(
      PageRouteBuilder<void>(pageBuilder: (_, _, _) => AboutPage(store: store)),
    );
    await tester.pumpAndSettle();
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('每次打开自动检查更新'), findsOneWidget);
    expect(find.text('新版本 v1.7.1.261224.3'), findsOneWidget);
    expect(find.text('该版本暂未提供 iOS 安装包。'), findsOneWidget);
    expect(find.text('下载 IPA'), findsNothing);
    expect(find.text('前往下载'), findsNothing);
    await tester.ensureVisible(find.text('发布页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发布页'));
    await tester.pump();
    expect(prefs.openedUrls, [_releasePage]);

    await tester.ensureVisible(find.text('立即检查'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('立即检查'));
    await tester.pumpAndSettle();
    expect(requests, 2);
    await tester.pump(const Duration(seconds: 5));

    release = const AppReleaseInfo(
      version: '1.7.2',
      tagName: 'v1.7.2',
      htmlUrl: _releasePage,
      apkDownloadUrl: _apk,
      ipaDownloadUrl: _ipa,
    );
    await store.checkAppUpdate();
    await tester.pump();
    expect(store.latestAppReleaseHasIOSPackage, isTrue);
    expect(find.text('下载 IPA'), findsOneWidget);
    expect(find.text('前往下载'), findsNothing);
    expect(find.text('iOS 安装包需要有效的签名和设备授权，下载后请按发布说明安装。'), findsOneWidget);
    await tester.ensureVisible(find.text('下载 IPA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载 IPA'));
    await tester.pump();
    expect(prefs.openedUrls, [_releasePage, _ipa]);

    fail = true;
    final result = await store.checkAppUpdate();
    expect(result.ok, isFalse);
    expect(store.appUpdateCheckError, contains('offline'));
    await tester.pump();
    expect(find.textContaining('检查更新失败'), findsOneWidget);
    expect(store.checkingAppUpdate, isFalse);

    fail = false;
    release = null;
    expect((await store.checkAppUpdate()).ok, isFalse);
    expect(store.appUpdateCheckError, contains('无法获取最新版本信息'));

    release = const AppReleaseInfo(version: '1.7.0', tagName: 'v1.7.0');
    expect((await store.checkAppUpdate()).hasUpdate, isFalse);
    expect(store.appUpdateCheckError, isNull);
    await tester.pump();
    expect((await store.checkAppUpdate()).message, '当前已是最新版本 (v1.7.0)');
    await tester.pump();
    expect(find.text('下载 IPA'), findsNothing);

    await store.setAutoCheckAppUpdate(false);
    expect(prefs.getBool('autoCheckAppUpdate', fallback: true), isFalse);
    final before = requests;
    final second = RouterStore(prefs: prefs, appReleaseFetcher: () async {
      requests++;
      return release;
    });
    addTearDown(second.dispose);
    await second.init();
    expect(second.autoCheckAppUpdate, isFalse);
    expect(requests, before);
    await second.setAutoCheckAppUpdate(true);
    expect(requests, before + 1);
    expect(second.autoCheckAppUpdate, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: ios);
}
