import 'package:fl_clash/common/preferences.dart';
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

  test('filter keywords only apply after the opt-in switch is set', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final action = container.read(profilesActionProvider.notifier);
    await action.writeManagedSetting('filter', '[Ad]');
    expect(
      (await container.read(
        proxyKeywordFilterProvider.future,
      )).matches(_ad.name),
      isFalse,
    );
    await action.setCustomProxyFilterEnabled(true);
    expect(
      (await container.read(
        proxyKeywordFilterProvider.future,
      )).matches(_ad.name),
      isTrue,
    );
    await action.setCustomProxyFilterEnabled(false);
    expect(
      (await container.read(
        proxyKeywordFilterProvider.future,
      )).matches(_ad.name),
      isFalse,
    );
  });
}
