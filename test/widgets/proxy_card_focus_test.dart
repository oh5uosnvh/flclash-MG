import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/host_scaffold.dart';
import '../helpers/preferences.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'https://example.com/generate_204';

class _RecordingProxiesAction extends ProxiesAction {
  static final List<String> tested = [];
  static final List<(String, String)> selected = [];

  @override
  void changeProxyDebounce(String groupName, String proxyName) {
    selected.add((groupName, proxyName));
  }

  @override
  Future<void> proxyDelayTest(Proxy proxy, [String? testUrl]) async {
    tested.add(proxy.name);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ProviderContainer container;

  setUp(() async {
    await mockPreferences();
    _RecordingProxiesAction.tested.clear();
    _RecordingProxiesAction.selected.clear();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(TestProfiles.new),
        proxiesActionProvider.overrideWith(_RecordingProxiesAction.new),
        delayDataSourceProvider.overrideWithBuild(
          (_, _) => {
            _testUrl: {'proxy 0': 123, 'proxy 1': 456, 'edgewest-01': 789},
          },
        ),
      ],
    );
    globalState.container = container;
    container.read(viewSizeProvider.notifier).value = const Size(900, 600);
  });

  tearDown(() => container.dispose());

  Future<void> pumpCards(
    WidgetTester tester,
    ProxyCardType type, {
    List<Proxy> proxies = const [
      Proxy(name: 'proxy 0', type: 'Shadowsocks'),
      Proxy(name: 'proxy 1', type: 'Shadowsocks'),
    ],
  }) async {
    tester.view.physicalSize = const Size(900, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: TestApp(
          homeBuilder: (child) => HostScaffold(body: child),
          child: Column(
            children: [
              for (final (index, proxy) in proxies.indexed)
                SizedBox(
                  height: 120,
                  child: ProxyCard(
                    key: ValueKey('proxy $index'),
                    groupName: 'group',
                    testUrl: _testUrl,
                    proxy: proxy,
                    groupType: GroupType.Selector,
                    type: type,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> focusCard(WidgetTester tester, int index) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context?.findAncestorWidgetOfExactType<ProxyCard>()?.key ==
          ValueKey('proxy $index')) {
        return;
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    fail('proxy card $index was not reachable by tab');
  }

  testWidgets('every profile shows flags and actions use raw node names', (
    tester,
  ) async {
    await tester.runAsync(
      () => mockPreferences({
        'managedProfile.regions': '{West: [edgewest]}',
        'managedProfile.flags': '{West: 🇫🇷}',
      }),
    );
    const profile = Profile(id: 1, autoUpdateDuration: Duration.zero);
    final profiles = container.read(profilesProvider.notifier);
    profiles.put(profile);
    container.read(currentProfileIdProvider.notifier).value = profile.id;
    await tester.runAsync(
      () => container.read(importedRegionMappingProvider.future),
    );

    const raw = 'edgewest-01';
    const alreadyFlagged = 'edgewest 🇯🇵 backup';
    const decorated = '🇫🇷 $raw';
    await pumpCards(
      tester,
      ProxyCardType.standard,
      proxies: const [
        Proxy(name: raw, type: 'Shadowsocks'),
        Proxy(name: alreadyFlagged, type: 'Shadowsocks'),
      ],
    );
    expect(find.text(decorated, findRichText: true), findsOneWidget);
    expect(find.text(alreadyFlagged, findRichText: true), findsOneWidget);

    await tester.tap(find.text(decorated, findRichText: true));
    expect(_RecordingProxiesAction.selected, [('group', raw)]);
    await tester.tap(find.text('789 ms'));
    expect(_RecordingProxiesAction.tested, [raw]);

    for (final type in ProfileType.values) {
      profiles.put(profile.copyWith(type: type));
      await tester.pumpAndSettle();
      expect(find.text(decorated, findRichText: true), findsOneWidget);
      expect(find.text(alreadyFlagged, findRichText: true), findsOneWidget);
    }

    container.read(currentProfileIdProvider.notifier).value = null;
    await tester.pumpAndSettle();
    expect(find.text(decorated, findRichText: true), findsOneWidget);

    await tester.runAsync(() async {
      await container
          .read(profilesActionProvider.notifier)
          .writeManagedSetting('flags', '{West: 🇸🇬}');
      await container.read(importedRegionMappingProvider.future);
    });
    await tester.pumpAndSettle();
    expect(find.text('🇸🇬 $raw', findRichText: true), findsOneWidget);
    expect(find.text(decorated, findRichText: true), findsNothing);
  });

  testWidgets('native subscription nodes keep raw search and group identity', (
    tester,
  ) async {
    const raw = 'HK-01';
    const nested = 'JP fallback';
    final groups = groupsOf(
      const ProxyGroupsDto(
        order: ['group', nested],
        groups: [
          GroupInfo(
            name: 'group',
            type: 'Selector',
            all: [raw, nested],
            testUrl: _testUrl,
            hidden: false,
            icon: '',
            emptyFallback: 'REJECT',
          ),
          GroupInfo(
            name: nested,
            type: 'Fallback',
            all: [raw],
            now: raw,
            testUrl: _testUrl,
            hidden: true,
            icon: '',
            emptyFallback: 'REJECT',
          ),
        ],
        nodes: [
          NodeInfo(name: raw, type: 'Shadowsocks', provider: 'subscription'),
        ],
      ),
    );
    container.read(groupsProvider.notifier).value = groups;
    final profile = Profile.normal(url: 'https://example.com/subscription');
    container.read(profilesProvider.notifier).put(profile);
    container.read(currentProfileIdProvider.notifier).value = profile.id;
    await tester.runAsync(
      () => container.read(importedRegionMappingProvider.future),
    );

    await pumpCards(tester, ProxyCardType.loose, proxies: groups.first.all);

    expect(find.text('🇭🇰 $raw', findRichText: true), findsOneWidget);
    expect(find.text(nested, findRichText: true), findsOneWidget);
    expect(
      find.text('Fallback(🇭🇰 $raw)', findRichText: true),
      findsOneWidget,
    );
    expect(container.read(importedProxyDisplayNameProvider(nested)), nested);
    final matches = container.read(
      filterGroupsStateProvider('hk-01 shadowsocks'),
    );
    expect(matches.value.single.all.single.name, raw);
    expect(matches.value.single.all.single.providerName, 'subscription');
    await tester.tap(find.text('🇭🇰 $raw', findRichText: true));
    expect(_RecordingProxiesAction.selected, [('group', raw)]);
  });

  test(
    'invalid custom flag settings fall back to the built-in mapping',
    () async {
      await mockPreferences({'managedProfile.flags': '{broken'});
      await container.read(importedRegionMappingProvider.future);

      expect(
        container.read(importedProxyDisplayNameProvider('HK-01')),
        '🇭🇰 HK-01',
      );
    },
  );

  for (final type in ProxyCardType.values) {
    testWidgets('arrow right from a ${type.name} proxy card focuses its '
        'delay control', (tester) async {
      await pumpCards(tester, type);

      for (var index = 0; index < 2; index++) {
        await focusCard(tester, index);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();

        final focusNode = FocusManager.instance.primaryFocus;
        expect(focusNode, isA<SkipTraversalFocusNode>());
        expect(
          find.descendant(
            of: find.byWidget(focusNode!.context!.widget),
            matching: find.text(index == 0 ? '123 ms' : '456 ms'),
          ),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('tab walks card to card without stopping on the delay control', (
    tester,
  ) async {
    await pumpCards(tester, ProxyCardType.standard);

    await focusCard(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    final context = FocusManager.instance.primaryFocus?.context;
    expect(
      context?.findAncestorWidgetOfExactType<ProxyCard>()?.key,
      const ValueKey('proxy 1'),
    );
  });

  testWidgets('enter on the delay control runs the delay test', (tester) async {
    await pumpCards(tester, ProxyCardType.standard);

    await focusCard(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isA<SkipTraversalFocusNode>());

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(_RecordingProxiesAction.tested, ['proxy 0']);
  });
}
