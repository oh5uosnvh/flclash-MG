import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/database/database.dart' as db;
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/route_state.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/database.dart';
import '../helpers/test_profiles.dart';

Group _group(String name, List<Proxy> all) =>
    Group(type: GroupType.Selector, name: name, all: all);

class _ThrowingGroupsDto extends ProxyGroupsDto {
  const _ThrowingGroupsDto();

  @override
  List<GroupInfo> get groups => throw const FormatException('bad groups dto');
}

Profile _selectedProfile(String proxyName) => Profile(
  id: 1,
  autoUpdateDuration: Duration.zero,
  selectedMap: {'Proxy': proxyName},
);

ProviderInfo _providerInfo(String name, {int count = 1}) => ProviderInfo(
  name: name,
  type: ProviderKindDto.proxy,
  vehicleType: 'HTTP',
  count: count,
  path: '',
  updatedAt: DateTime.utc(2026).millisecondsSinceEpoch,
);

ExternalProvider _provider(String name, {int count = 1}) =>
    providerOf(_providerInfo(name, count: count));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;

  setUpAll(() async {
    loadAppLocalizations(const Locale('en'));
  });

  setUp(() => mocks = coreMocks());

  ProviderContainer buildContainer({Profile? profile}) {
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(() => TestProfiles([?profile])),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile?.id),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  ProxiesAction actionOf(ProviderContainer container) =>
      container.read(proxiesActionProvider.notifier);

  ProviderContainer runningContainer() {
    final container = buildContainer();
    container.read(initProvider.notifier).value = true;
    container.read(runTimeProvider.notifier).value = 1;
    return container;
  }

  const proxyListing = ProxyGroupsDto(
    order: ['Proxy', 'Direct'],
    groups: [
      GroupInfo(
        name: 'Proxy',
        type: 'Selector',
        now: 'HK-01',
        all: ['HK-01'],
        testUrl: '',
        hidden: false,
        icon: '',
        emptyFallback: '',
      ),
      GroupInfo(
        name: 'Direct',
        type: 'Direct',
        testUrl: '',
        hidden: false,
        icon: '',
        emptyFallback: '',
      ),
    ],
    nodes: [NodeInfo(name: 'HK-01', type: 'ss')],
  );

  group('updateGroups', () {
    void told(ProviderContainer container, ProxyGroupsDto listing) =>
        container.read(proxyWorkerProvider).apply(DecodedProxiesReset(listing));

    ProxyGroupsDto listingOf(
      String group,
      List<String> members, {
      String type = 'Selector',
    }) => ProxyGroupsDto(
      order: [group],
      groups: [
        GroupInfo(
          name: group,
          type: type,
          now: members.first,
          all: members,
          testUrl: '',
          hidden: false,
          icon: '',
          emptyFallback: '',
        ),
      ],
      nodes: [for (final name in members) NodeInfo(name: name, type: 'ss')],
    );

    List<String> namesIn(ProviderContainer container) => [
      for (final group in container.read(groupsProvider)) group.name,
    ];

    test('publishes the groups of the listing the watch holds', () async {
      final container = buildContainer();
      told(container, proxyListing);

      await actionOf(container).updateGroups();

      expect(namesIn(container), ['Proxy']);
      expect(
        container.read(groupsProvider).single.all.map((proxy) => proxy.name),
        ['HK-01'],
      );
    });

    test(
      'a restarted Core with no config yet leaves the groups shown',
      () async {
        final container = buildContainer();
        told(container, proxyListing);
        await actionOf(container).updateGroups();

        told(container, const ProxyGroupsDto());
        await actionOf(container).updateGroups();

        expect(namesIn(container), ['Proxy']);
      },
    );

    test('keeps a smart group', () async {
      final container = buildContainer();
      told(container, listingOf('S', ['a'], type: 'Smart'));

      await actionOf(container).updateGroups();

      expect(container.read(groupsProvider).single.type, GroupType.Smart);
    });

    test('sorts by the delays measured when it sorts by delay', () async {
      final container = buildContainer();
      told(container, listingOf('Proxy', ['Slow', 'Fast']));
      container
          .read(proxiesStyleSettingProvider.notifier)
          .update((state) => state.copyWith(sortType: ProxiesSortType.delay));
      final testUrl = container.read(patchClashConfigProvider).testUrl;
      container.read(delayDataSourceProvider.notifier)
        ..setDelay(Delay(url: testUrl, name: 'Slow', value: 300))
        ..setDelay(Delay(url: testUrl, name: 'Fast', value: 40));

      await actionOf(container).updateGroups();

      expect(container.read(groupsProvider).single.all.map((p) => p.name), [
        'Fast',
        'Slow',
      ]);
    });

    test('an older listing never lands on a newer one', () async {
      final container = buildContainer();
      final action = actionOf(container);
      told(
        container,
        listingOf('Older', [for (var i = 0; i < 100000; i++) 'node-$i']),
      );
      final older = action.updateGroups();
      told(container, listingOf('Newer', ['a']));

      await Future.wait([older, action.updateGroups()]);

      expect(namesIn(container), ['Newer']);
    });

    test(
      'a call ends with its build while more keep being asked for',
      () async {
        final container = buildContainer();
        final action = actionOf(container);
        var churning = true;
        var published = 0;
        container.listen(groupsProvider, (_, _) {
          published++;
          if (churning) {
            told(container, listingOf('Round$published', ['a']));
            unawaited(action.updateGroups());
          }
        });
        told(container, listingOf('First', ['a']));
        final first = action.updateGroups();
        final second = action.updateGroups();

        await first.timeout(const Duration(seconds: 5));
        expect(published, 1);
        await second.timeout(const Duration(seconds: 5));
        expect(published, 2);

        churning = false;
        await action.updateGroups();
      },
    );

    test('the requests made during a build share the next one', () async {
      final container = buildContainer();
      final action = actionOf(container);
      final published = <List<String>>[];
      container.listen(
        groupsProvider,
        (_, groups) => published.add([for (final group in groups) group.name]),
      );
      told(container, listingOf('First', ['a']));
      final first = action.updateGroups();
      told(container, listingOf('Second', ['a']));
      final second = action.updateGroups();
      told(container, listingOf('Third', ['a']));

      await Future.wait([first, second, action.updateGroups()]);

      expect(published, [
        ['First'],
        ['Third'],
      ]);
    });

    test('a core status change alone does not clear the groups', () {
      final container = buildContainer();
      actionOf(container);
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      container.read(groupsProvider.notifier).value = [
        _group('Stale', const []),
      ];

      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;

      expect(container.read(groupsProvider).map((group) => group.name), [
        'Stale',
      ]);
    });

    test(
      'an apply error does not hang updateGroups and recovers on the next reset',
      () async {
        final container = buildContainer();
        final action = actionOf(container);
        told(container, listingOf('Initial', ['a']));
        await action.updateGroups();
        expect(namesIn(container), ['Initial']);

        told(container, const _ThrowingGroupsDto());
        await action.updateGroups().timeout(const Duration(seconds: 2));
        expect(namesIn(container), ['Initial']);

        container
            .read(proxyWorkerProvider)
            .apply(
              const ProxiesChanged(
                ProxyDelta(
                  order: ['Partial'],
                  groups: [
                    GroupInfo(
                      name: 'Partial',
                      type: 'Selector',
                      now: 'p',
                      all: ['p'],
                      testUrl: '',
                      hidden: false,
                      icon: '',
                      emptyFallback: '',
                    ),
                  ],
                  nodes: [NodeInfo(name: 'p', type: 'ss')],
                ),
              ),
            );
        await action.updateGroups().timeout(const Duration(seconds: 2));
        expect(namesIn(container), ['Initial']);

        told(container, listingOf('Recovered', ['r']));
        await action.updateGroups().timeout(const Duration(seconds: 2));
        expect(namesIn(container), ['Recovered']);
      },
    );
  });

  group('changeProxy', () {
    setUp(() {
      when(
        () => mocks.api.selectProxy(any(), any()),
      ).thenAnswer((_) async => (changed: true, seq: 1));
      when(mocks.api.closeConnections).thenAnswer((_) async {});
      when(mocks.api.resetNetwork).thenAnswer((_) async {});
    });

    test('closes connections when enabled', () async {
      final container = runningContainer();
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        closeConnections: true,
      );

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      verify(() => mocks.api.selectProxy('Proxy', 'HK-01')).called(1);
      verify(mocks.api.closeConnections).called(1);
      verifyNever(mocks.api.resetNetwork);
    });

    test('resets connections instead when the setting is off', () async {
      final container = buildContainer();
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        closeConnections: false,
      );

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      verify(mocks.api.resetNetwork).called(1);
      verifyNever(mocks.api.closeConnections);
    });

    test('a failing connection reset does not fail the switch', () async {
      when(mocks.api.closeConnections).thenThrow(
        const CoreMethodException(
          code: 'transport_disconnected',
          message: 'Core RPC client is closed',
        ),
      );
      final container = buildContainer(profile: _selectedProfile('HK-00'));
      container.read(appSettingProvider.notifier).value = const AppSettingProps(
        closeConnections: true,
      );

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      verify(mocks.api.closeConnections).called(1);
      expect(container.read(currentProfileProvider)?.selectedMap, {
        'Proxy': 'HK-01',
      });
      expect(container.read(routeTrackerProvider).picks, 1);
    });

    test('skips the connection reset when the switch itself fails', () async {
      when(
        () => mocks.api.selectProxy(any(), any()),
      ).thenThrow(StateError('core down'));
      final container = runningContainer();

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      verifyNever(mocks.api.closeConnections);
      verifyNever(mocks.api.resetNetwork);
    });

    test(
      'skips the connection reset when the Core reports no change',
      () async {
        when(
          () => mocks.api.selectProxy(any(), any()),
        ).thenAnswer((_) async => (changed: false, seq: 1));
        final container = runningContainer();

        await actionOf(
          container,
        ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

        verifyNever(mocks.api.closeConnections);
        verifyNever(mocks.api.resetNetwork);
        expect(container.read(routeTrackerProvider).picks, 0);
      },
    );

    test('rolls the selection back when the Core refuses the switch', () async {
      when(() => mocks.api.selectProxy(any(), any())).thenThrow(
        const CoreMethodException(
          code: 'not_found',
          message: 'proxy not exist',
        ),
      );
      final container = buildContainer(profile: _selectedProfile('HK-00'));

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      verifyNever(mocks.api.closeConnections);
      expect(container.read(currentProfileProvider)?.selectedMap, {
        'Proxy': 'HK-00',
      });
    });

    test('commits the selection the Core accepted', () async {
      final container = buildContainer(profile: _selectedProfile('HK-00'));

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      expect(container.read(currentProfileProvider)?.selectedMap, {
        'Proxy': 'HK-01',
      });
    });

    test('rolls the selection back when the switch fails', () async {
      when(
        () => mocks.api.selectProxy(any(), any()),
      ).thenThrow(StateError('core down'));
      final container = buildContainer(profile: _selectedProfile('HK-00'));

      await actionOf(
        container,
      ).changeProxy(groupName: 'Proxy', proxyName: 'HK-01');

      expect(container.read(currentProfileProvider)?.selectedMap, {
        'Proxy': 'HK-00',
      });
    });

    test(
      'rolls back to the last selection the Core applied, not the last tap',
      () async {
        when(
          () => mocks.api.selectProxy(any(), any()),
        ).thenThrow(StateError('core down'));
        final container = buildContainer(profile: _selectedProfile('HK-00'));
        final action = actionOf(container);

        action.changeProxyDebounce('Proxy', 'HK-01');
        action.changeProxyDebounce('Proxy', 'HK-02');
        expect(container.read(currentProfileProvider)?.selectedMap, {
          'Proxy': 'HK-02',
        });

        await action.changeProxy(groupName: 'Proxy', proxyName: 'HK-02');

        expect(container.read(currentProfileProvider)?.selectedMap, {
          'Proxy': 'HK-00',
        });
        debouncer.cancel((FunctionTag.changeProxy, 'Proxy'));
      },
    );
  });

  group('updateProvider', () {
    test(
      'stores the refreshed provider and clears the updating flag',
      () async {
        final refreshedInfo = _providerInfo('geo', count: 5);
        final refreshed = providerOf(refreshedInfo);
        final release = Completer<void>();
        when(
          () => mocks.api.updateProvider('geo'),
        ).thenAnswer((_) => release.future);
        when(
          () => mocks.api.provider('geo'),
        ).thenAnswer((_) async => refreshedInfo);
        final container = buildContainer();
        container.read(providersProvider.notifier).value = [_provider('geo')];

        final update = actionOf(
          container,
        ).updateProvider(_provider('geo'), showLoading: true);

        expect(container.read(isUpdatingProvider('provider_geo')), isTrue);

        release.complete();
        await update;

        expect(container.read(providersProvider), [refreshed]);
        expect(container.read(isUpdatingProvider('provider_geo')), isFalse);
      },
    );

    testWidgets('the stale sweep does not interrupt the provider update', (
      tester,
    ) async {
      final refreshedInfo = _providerInfo('geo', count: 8);
      final refreshed = providerOf(refreshedInfo);
      final release = Completer<void>();
      when(
        () => mocks.api.updateProvider('geo'),
      ).thenAnswer((_) => release.future);
      when(
        () => mocks.api.provider('geo'),
      ).thenAnswer((_) async => refreshedInfo);
      final container = buildContainer();
      container.read(updatingActionProvider.notifier);
      container.read(providersProvider.notifier).value = [_provider('geo')];

      final update = actionOf(
        container,
      ).updateProvider(_provider('geo'), showLoading: true);

      await tester.pump(updatingStaleTimeout + updatingSweepInterval);

      expect(container.read(isUpdatingProvider('provider_geo')), isFalse);

      release.complete();

      await update;
      expect(container.read(providersProvider), [refreshed]);

      await tester.pump(Duration.zero);
    });

    testWidgets('a core disconnect clears the provider updating state', (
      tester,
    ) async {
      final release = Completer<void>();
      when(
        () => mocks.api.updateProvider('geo'),
      ).thenAnswer((_) => release.future);
      when(
        () => mocks.api.provider('geo'),
      ).thenAnswer((_) async => _providerInfo('geo'));
      final container = buildContainer();
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;

      final update = actionOf(
        container,
      ).updateProvider(_provider('geo'), showLoading: true);

      expect(container.read(isUpdatingProvider('provider_geo')), isTrue);

      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      await tester.pump();

      expect(container.read(isUpdatingProvider('provider_geo')), isFalse);

      release.complete();
      await update;
      await tester.pump(Duration.zero);
    });

    test('surfaces the core error without storing a provider', () async {
      when(() => mocks.api.updateProvider('geo')).thenThrow(
        const CoreMethodException(code: 'rejected', message: 'update failed'),
      );
      final container = buildContainer();

      await expectLater(
        actionOf(container).updateProvider(_provider('geo'), showLoading: true),
        throwsA(isA<CoreMethodException>()),
      );

      expect(container.read(providersProvider), isEmpty);
      expect(container.read(isUpdatingProvider('provider_geo')), isFalse);
      verifyNever(() => mocks.api.provider(any()));
    });

    test('clears the updating flag when core throws', () async {
      when(() => mocks.api.updateProvider('geo')).thenThrow(StateError('boom'));
      final container = buildContainer();

      await expectLater(
        actionOf(container).updateProvider(_provider('geo'), showLoading: true),
        throwsStateError,
      );

      expect(container.read(isUpdatingProvider('provider_geo')), isFalse);
    });
  });

  group('sideLoadExternalProvider', () {
    test('stores the provider after a successful side load', () async {
      final refreshedInfo = _providerInfo('rules', count: 3);
      final refreshed = providerOf(refreshedInfo);
      final release = Completer<void>();
      when(
        () => mocks.api.sideLoadProvider('rules', 'payload'),
      ).thenAnswer((_) => release.future);
      when(
        () => mocks.api.provider('rules'),
      ).thenAnswer((_) async => refreshedInfo);
      final container = buildContainer();
      container.read(providersProvider.notifier).value = [_provider('rules')];

      final sideLoad = actionOf(container).sideLoadExternalProvider(
        _provider('rules'),
        'payload',
        showLoading: true,
      );

      expect(container.read(isUpdatingProvider('provider_rules')), isTrue);

      release.complete();
      await sideLoad;

      expect(container.read(providersProvider), [refreshed]);
      expect(container.read(isUpdatingProvider('provider_rules')), isFalse);
    });

    test('surfaces the core error and skips the refresh', () async {
      when(() => mocks.api.sideLoadProvider('rules', 'bad')).thenThrow(
        const CoreMethodException(code: 'rejected', message: 'invalid payload'),
      );
      final container = buildContainer();

      await expectLater(
        actionOf(container).sideLoadExternalProvider(_provider('rules'), 'bad'),
        throwsA(isA<CoreMethodException>()),
      );
      verifyNever(() => mocks.api.provider(any()));
    });
  });

  group('addToLocalProxies', () {
    const hongKong = CustomProxy(
      id: 5,
      definition: {'name': 'HK', 'type': 'ss', 'server': 'hk.example.com'},
    );

    late db.Database testDatabase;

    setUp(() async {
      testDatabase = useTestDatabase();
      await testDatabase.customProxies.put(hongKong.toCompanion('a0'));
    });

    test(
      'adds the running proxy after the app proxies, without its dialer',
      () async {
        when(() => mocks.api.proxyDefinition('SG')).thenAnswer(
          (_) async => {
            'name': 'SG',
            'type': 'ss',
            'server': 'sg.example.com',
            'dialer-proxy': 'Relay',
          },
        );

        await actionOf(buildContainer()).addToLocalProxies('SG');

        final proxies = await testDatabase.customProxiesDao.query().get();
        expect([for (final proxy in proxies) proxy.name], ['HK', 'SG']);
        expect(proxies.last.definition, {
          'name': 'SG',
          'type': 'ss',
          'server': 'sg.example.com',
        });
      },
    );

    test('adds nothing for a proxy an app proxy already holds', () async {
      when(
        () => mocks.api.proxyDefinition('Hong Kong'),
      ).thenAnswer((_) async => {...hongKong.definition, 'name': 'Hong Kong'});

      await actionOf(buildContainer()).addToLocalProxies('Hong Kong');

      expect(await testDatabase.customProxiesDao.query().get(), [
        hongKong.copyWith(order: 'a0'),
      ]);
    });

    test('names a proxy the running config does not define', () async {
      when(
        () => mocks.api.proxyDefinition('Gone'),
      ).thenAnswer((_) async => null);

      await expectLater(
        actionOf(buildContainer()).addToLocalProxies('Gone'),
        throwsA(
          isA<MessageException>().having(
            (error) => error.message,
            'message',
            currentAppLocalizations.customIssueMissingProxies('Gone'),
          ),
        ),
      );
    });
  });

  group('current profile mutations', () {
    test('updateCurrentGroupName writes the new group onto the profile', () {
      final profile = Profile.normal(label: 'p');
      final container = buildContainer(profile: profile);

      actionOf(container).updateCurrentGroupName('Proxy');

      expect(container.read(profilesProvider).single.currentGroupName, 'Proxy');
    });

    test('updateCurrentGroupName is a no-op for the same group', () {
      final profile = Profile.normal(
        label: 'p',
      ).copyWith(currentGroupName: 'Proxy');
      final container = buildContainer(profile: profile);

      actionOf(container).updateCurrentGroupName('Proxy');

      expect(container.read(profilesProvider).single, same(profile));
    });

    test('updateCurrentUnfoldSet is a no-op without a current profile', () {
      final container = buildContainer();

      expect(
        () => actionOf(container).updateCurrentUnfoldSet({'Proxy'}),
        returnsNormally,
      );
      expect(container.read(profilesProvider), isEmpty);
    });

    test('updateCurrentUnfoldSet stores the set on the current profile', () {
      final profile = Profile.normal(label: 'p');
      final container = buildContainer(profile: profile);

      actionOf(container).updateCurrentUnfoldSet({'Proxy', 'Auto'});

      expect(container.read(profilesProvider).single.unfoldSet, {
        'Proxy',
        'Auto',
      });
    });
  });
}
