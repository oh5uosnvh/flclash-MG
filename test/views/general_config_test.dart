import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/config/general.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [profilesProvider.overrideWith(TestProfiles.new)],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(1000, 3000);
  });

  tearDown(() => container.dispose());

  Future<void> pumpGeneralView(WidgetTester tester, {Locale? locale}) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(locale: locale, child: const GeneralView()),
      ),
    );
    await tester.pumpAndSettle();
  }

  PatchClashConfig config() => container.read(patchClashConfigProvider);

  testWidgets('keeps the update settings off the requests group', (
    tester,
  ) async {
    await pumpGeneralView(tester);
    final l = currentAppLocalizations;

    expect(find.widgetWithText(ListHeader, l.requests), findsOneWidget);
    expect(find.text(l.userAgent), findsOneWidget);
    expect(find.text(l.checkCertificate), findsOneWidget);
    expect(find.text(l.checkCertificateDesc), findsOneWidget);
    expect(find.text(l.autoCheckUpdate), findsNothing);
    expect(find.text(l.updateChannel), findsNothing);
  });

  testWidgets(
    'connection toggles set effective overrides without duplicate rows',
    (tester) async {
      await pumpGeneralView(tester);
      final l = currentAppLocalizations;

      expect(find.text(l.tcpConcurrent), findsOneWidget);
      expect(find.text(l.unifiedDelay), findsOneWidget);
      expect(find.text(l.testUrl), findsOneWidget);
      expect(find.text(l.delayTestTimeout), findsOneWidget);
      double rowY(String label) => tester.getCenter(find.text(label)).dy;
      expect(rowY(l.testUrl), lessThan(rowY(l.delayTestTimeout)));
      expect(rowY(l.delayTestTimeout), lessThan(rowY(l.unifiedDelay)));
      expect(rowY(l.unifiedDelay), lessThan(rowY(l.tcpConcurrent)));

      await tester.tap(find.text(l.unifiedDelay));
      await tester.pumpAndSettle();

      expect(
        config().generalOverrideKeys,
        contains(GeneralOverrideKey.unifiedDelay),
      );
      expect(config().unifiedDelay, isFalse);
      expect(find.text(l.unifiedDelay), findsOneWidget);
    },
  );

  testWidgets('sets the delay test concurrency in the connection group', (
    tester,
  ) async {
    await pumpGeneralView(tester, locale: const Locale('zh'));
    final l = currentAppLocalizations;
    final row = find.widgetWithText(ListRow, '并发测试');
    double rowY(Finder finder) => tester.getCenter(finder).dy;
    expect(row, findsOneWidget);
    expect(
      rowY(find.widgetWithText(ListHeader, l.connection)),
      lessThan(rowY(row)),
    );
    expect(rowY(find.text(l.delayTestTimeout)), lessThan(rowY(row)));
    expect(rowY(row), lessThan(rowY(find.text(l.unifiedDelay))));
    expect(find.descendant(of: row, matching: find.text('12')), findsOneWidget);

    await tester.tap(find.text('并发测试'));
    await tester.pumpAndSettle();
    final menu = find.byType(PopupMenu);
    expect(tester.widget<PopupMenu>(menu).items.map((item) => item.label), [
      '12',
      '24',
      '36',
      '64',
    ]);
    await tester.tap(find.descendant(of: menu, matching: find.text('64')));
    await tester.pumpAndSettle();

    expect(container.read(appSettingProvider).delayTestConcurrency, 64);
    expect(find.descendant(of: row, matching: find.text('64')), findsOneWidget);
  });

  testWidgets('removing an override resets its value', (tester) async {
    container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) => state.copyWith(
            ipv6: true,
            generalOverrideKeys: {GeneralOverrideKey.ipv6},
          ),
        );
    await pumpGeneralView(tester);
    final l = currentAppLocalizations;
    expect(find.text('IPv6'), findsOneWidget);
    expect(find.textContaining(l.ipv6Desc), findsOneWidget);

    await tester.tap(find.byTooltip(l.remove));
    await tester.pumpAndSettle();

    expect(config().generalOverrideKeys, isEmpty);
    expect(config().ipv6, defaultClashConfig.ipv6);
    expect(find.text('IPv6'), findsNothing);
  });

  testWidgets('cross-origin access shows with the controller, on by '
      'default, and turns off', (tester) async {
    await pumpGeneralView(tester);
    final l = currentAppLocalizations;
    expect(find.text(l.externalControllerCors), findsNothing);
    expect(find.textContaining(l.externalControllerCorsDesc), findsNothing);

    await tester.tap(find.text(l.externalController));
    await tester.pumpAndSettle();
    expect(find.text(l.externalControllerCors), findsOneWidget);
    expect(find.textContaining(l.externalControllerCorsDesc), findsOneWidget);
    expect(config().externalControllerCors, isTrue);

    await tester.tap(find.text(l.externalControllerCors));
    await tester.pumpAndSettle();
    expect(config().externalControllerCors, isFalse);
  });

  testWidgets('the test URL takes only a URL', (tester) async {
    container
        .read(patchClashConfigProvider.notifier)
        .update(
          (state) =>
              state.copyWith(generalOverrideKeys: {GeneralOverrideKey.testUrl}),
        );
    await pumpGeneralView(tester);
    final l = currentAppLocalizations;

    await tester.tap(find.text(l.testUrl));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not a url');
    await tester.tap(find.text(l.submit));
    await tester.pumpAndSettle();
    expect(find.text(l.urlTip(l.testUrl)), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'https://probe.test/204');
    await tester.tap(find.text(l.submit));
    await tester.pumpAndSettle();
    expect(config().testUrl, 'https://probe.test/204');
  });
}
