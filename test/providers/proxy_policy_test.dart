import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/common/proxy_policy_scope.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_profiles.dart';

const _jp = Proxy(name: 'JP 01', type: 'ss');
const _hk = Proxy(name: 'HK 01', type: 'ss', providerName: 'Remote');
const _ad = Proxy(name: 'HK [Ad]', type: 'ss');
const _direct = Proxy(name: 'DIRECT', type: 'Direct');
const _groups = [
  Group(name: 'A', type: GroupType.Selector, all: [_jp, _hk, _ad, _direct]),
  Group(name: 'B', type: GroupType.Selector, all: [_hk]),
];

class _RejectOnce extends SetupAction {
  var applies = 0;

  @override
  Future<bool> fullSetup() async => ++applies > 1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await preferences.rebind();
  });

  for (final type in [ProfileType.url, ProfileType.file, ProfileType.managed]) {
    test('$type keeps group removals independent and persistent', () async {
      final profile = Profile(
        id: 5,
        type: type,
        autoUpdateDuration: Duration.zero,
      );
      ProviderContainer build() {
        final container = ProviderContainer(
          overrides: [
            currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
            profilesProvider.overrideWith(() => TestProfiles([profile])),
            groupsProvider.overrideWithBuild((_, _) => _groups),
          ],
        );
        addTearDown(container.dispose);
        return container;
      }

      final container = build();
      final action = container.read(profilesActionProvider.notifier);
      expect(await action.previewGroupProxyNames(5, 'A'), {
        'JP 01',
        'HK 01',
        'HK [Ad]',
      });
      await action.deleteGroupProxies(5, 'A', {'HK 01'});
      final reopened = build();
      expect(await reopened.read(proxyGroupRemovalsProvider(5).future), {
        'A': {'HK 01'},
      });
      expect(
        await reopened
            .read(profilesActionProvider.notifier)
            .previewGroupProxyNames(5, 'A'),
        {'JP 01', 'HK [Ad]'},
      );
      expect(
        await reopened
            .read(profilesActionProvider.notifier)
            .previewGroupProxyNames(5, 'B'),
        {'HK 01'},
      );
    });
  }

  ProviderContainer build(int id) {
    final container = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => id),
        groupsProvider.overrideWithBuild((_, _) => _groups),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('a failed filter apply restores both scope and keyword text', () async {
    final setup = _RejectOnce();
    final c = ProviderContainer(
      overrides: [
        currentProfileIdProvider.overrideWithBuild((_, _) => 5),
        initProvider.overrideWithBuild((_, _) => true),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(c.dispose);
    await preferences.setManagedSetting('filterEnabled', 'true');
    await preferences.setManagedSetting('filter', 'old');
    final action = c.read(profilesActionProvider.notifier);
    await expectLater(
      action.writeManagedSetting('filter', 'new', global: false),
      throwsFormatException,
    );
    expect(setup.applies, 2);
    expect(await preferences.getManagedSetting('filter'), 'old');
    expect(
      await preferences.getManagedSetting(ProxyPolicyKind.filter.scopeKey),
      isNull,
    );
    expect(
      (await c.read(proxyKeywordFilterProvider(8).future)).matches('old'),
      isTrue,
    );
  });

  for (final kind in ProxyPolicyKind.values) {
    test(
      '${kind.name} keeps local choices and shares with future profiles',
      () async {
        final first = build(5);
        final current = first.listen(currentProfileIdProvider, (_, _) {});
        addTearDown(current.close);
        final action = first.read(profilesActionProvider.notifier);
        final text = await action.readManagedSetting(kind.name);
        final other = kind == ProxyPolicyKind.sort
            ? ProxyPolicyKind.filter
            : ProxyPolicyKind.sort;
        Future<ProxyPolicyScope> read() =>
            first.read(proxyPolicyScopeProvider(kind).future);
        Future<void> set(bool value) => action.setProxyPolicyEnabled(
          kind,
          value,
          profileId: first.read(currentProfileIdProvider),
        );
        final enabled = kind == ProxyPolicyKind.sort
            ? customProxySortEnabledProvider
            : customProxyFilterEnabledProvider;
        expect((await read()).global, isFalse);
        await set(true);
        expect((await read()).enabled(5), isTrue);
        expect(first.read(enabled), isTrue);
        first.read(currentProfileIdProvider.notifier).value = 8;
        expect(first.read(enabled), isFalse);
        first.read(currentProfileIdProvider.notifier).value = 5;
        await action.writeManagedSetting(kind.name, text, global: true);
        final shared = await read();
        expect(shared.enabled(8), isTrue);
        expect(shared.enabled(99), isTrue);
        expect(
          (await first.read(proxyPolicyScopeProvider(other).future)).global,
          isFalse,
        );
        first.read(currentProfileIdProvider.notifier).value = 8;
        await set(false);
        expect((await read()).enabled(5), isFalse);
        final reopened = build(99);
        final restored = await reopened.read(
          proxyPolicyScopeProvider(kind).future,
        );
        expect(restored.global, isTrue);
        expect(restored.enabled(99), isFalse);
        await reopened
            .read(profilesActionProvider.notifier)
            .writeManagedSetting(kind.name, text, global: false);
        final locals = await reopened.read(
          proxyPolicyScopeProvider(kind).future,
        );
        expect(locals.enabled(5), isTrue);
        expect(locals.enabled(8), isFalse);
        expect(locals.enabled(99), isFalse);
      },
    );
    for (final legacy in [true, false]) {
      test(
        '${kind.name} retains the legacy global $legacy across migration',
        () async {
          await preferences.setManagedSetting(kind.legacyKey, '$legacy');
          final container = build(5);
          final initial = await container.read(
            proxyPolicyScopeProvider(kind).future,
          );
          expect(initial.global, isTrue);
          expect(initial.enabled(8), legacy);
          await container
              .read(profilesActionProvider.notifier)
              .setProxyPolicyEnabled(kind, !legacy, profileId: 5);
          final restored = await build(
            8,
          ).read(proxyPolicyScopeProvider(kind).future);
          expect(restored.global, isTrue);
          expect(restored.enabled(8), !legacy);
        },
      );
    }
  }

  test(
    'keyword filtering resolves the requested profile, not the active one',
    () async {
      final container = build(5);
      final action = container.read(profilesActionProvider.notifier);
      await action.writeManagedSetting('filter', '[Ad]');
      Future<bool> hidden(int id) async => (await container.read(
        proxyKeywordFilterProvider(id).future,
      )).matches(_ad.name);
      expect(await hidden(5), isFalse);
      await action.setProxyPolicyEnabled(
        ProxyPolicyKind.filter,
        true,
        profileId: 5,
      );
      expect(await hidden(5), isTrue);
      expect(await hidden(8), isFalse);
      await action.writeManagedSetting('filter', '[Ad]', global: true);
      expect(await hidden(8), isTrue);
      await action.writeManagedSetting('filter', '[Ad]', global: false);
      expect(await hidden(8), isFalse);
    },
  );
}
