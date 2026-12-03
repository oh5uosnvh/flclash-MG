import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/managed_profile.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/app_paths.dart';
import '../helpers/core_mocks.dart';
import '../helpers/test_profiles.dart';

const _original = '''
proxies:
  - {name: '🇭🇰 A', type: ss}
  - {name: B, type: ss}
  - {name: C, type: ss}
  - {name: '剩余流量：10 GB', type: ss}
proxy-groups:
  - {name: Main, type: select, proxies: ['🇭🇰 A', B, DIRECT]}
  - {name: Only, type: select, proxies: [C]}
rules: ['MATCH,Main']
''';
const _a = '🇭🇰 A';
const _info = '剩余流量：10 GB';
const _url = 'https://example.invalid/generate_204';
const _otherUrl = 'https://other.invalid/generate_204';

class _RecordingSetup extends SetupAction {
  int calls = 0;

  @override
  Future<bool> fullSetup() async {
    calls++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory home;
  late ProviderContainer container;
  late CoreMocks mocks;
  late Profile profile;
  late File file;
  late ProfilesAction action;
  late _RecordingSetup setup;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('managed-deletion-');
    await useAppPaths(home);
    mocks = coreMocks();
    when(() => mocks.api.validateConfig(any())).thenAnswer((_) async => []);
    profile = Profile.normal(label: 'Managed').copyWith(
      type: ProfileType.managed,
      selectedMap: {'Main': _a, 'Only': 'C', 'Other': 'DIRECT'},
    );
    file = await profile.file;
    await file.create(recursive: true);
    await file.writeAsString(_original);
    setup = _RecordingSetup();
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        coreHandlerProvider.overrideWithValue(mocks.controller),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    container.listen(currentProfileIdProvider, (_, _) {});
    container.listen(patchClashConfigProvider, (_, _) {});
    container.read(patchClashConfigProvider.notifier).value =
        const PatchClashConfig(testUrl: _url);
    action = container.read(profilesActionProvider.notifier);
  });

  tearDown(() async {
    container.dispose();
    await home.delete(recursive: true);
  });

  List<Object?> groupNames(ManagedProfileConfig config, String group) =>
      (config['proxy-groups'] as List).singleWhere(
            (entry) => (entry as Map)['name'] == group,
          )['proxies']
          as List<Object?>;

  void activate() {
    container.read(currentProfileIdProvider.notifier).value = profile.id;
    container.read(coreStateSyncProvider).applyEnded(profile.id);
  }

  void record(String name, int value, {String url = _url}) => container
      .read(delayDataSourceProvider.notifier)
      .setDelay(Delay(name: name, url: url, value: value));

  test(
    'clear removes only saved removable names and repairs empty groups',
    () async {
      container.read(currentProfileIdProvider.notifier).value = profile.id;
      final names = await action.previewManagedProxyNames(profile.id);
      expect(names, unorderedEquals([_a, 'B', 'C']));
      expect(() => names.add('new'), throwsUnsupportedError);
      when(() => mocks.api.validateConfig(any())).thenAnswer((
        invocation,
      ) async {
        final candidate = File(invocation.positionalArguments.single as String);
        final config = parseManagedProfileYaml(await candidate.readAsString());
        expect(groupNames(config, 'Only'), ['REJECT']);
        expect(await file.readAsString(), _original);
        return [];
      });
      await action.deleteManagedProxies(profile.id, names, requireAll: true);
      final saved = parseManagedProfileYaml(await file.readAsString());
      expect((saved['proxies'] as List).map((e) => (e as Map)['name']), [
        _info,
      ]);
      expect(groupNames(saved, 'Main'), ['DIRECT']);
      expect(groupNames(saved, 'Only'), ['REJECT']);
      expect(saved['rules'], ['MATCH,Main']);
      expect(container.read(profilesProvider).single.selectedMap, {
        'Other': 'DIRECT',
      });
      expect(setup.calls, 1);
      verify(() => mocks.api.validateConfig(any())).called(1);
    },
  );

  test(
    'clear rejects stale added and missing names; selected never widens',
    () async {
      final snapshot = await action.previewManagedProxyNames(profile.id);
      final added = _original.replaceFirst(
        'proxy-groups:',
        '  - {name: New, type: ss}\nproxy-groups:',
      );
      await file.writeAsString(added);
      await expectLater(
        action.deleteManagedProxies(profile.id, snapshot, requireAll: true),
        throwsFormatException,
      );
      expect(await file.readAsString(), added);
      final requested = {_a};
      final deletion = action.deleteManagedProxies(profile.id, requested);
      requested.add('New');
      await deletion;
      expect(await action.previewManagedProxyNames(profile.id), {
        'B',
        'C',
        'New',
      });
      final previous = await file.readAsString();
      await expectLater(
        action.deleteManagedProxies(profile.id, {
          ...snapshot,
          'New',
        }, requireAll: true),
        throwsFormatException,
      );
      await expectLater(
        action.deleteManagedProxies(profile.id, {_info}),
        throwsFormatException,
      );
      expect(await file.readAsString(), previous);
      expect(setup.calls, 0);
    },
  );

  test(
    'clear keeps hard dependencies and deletes confirmed dialer chains',
    () async {
      const legacy = '''
proxies:
  - {name: Worker, type: ss, dialer-proxy: Entry}
  - {name: Entry, type: ss}
  - {name: Hop, type: ss, dialer-proxy: Tunnel}
  - {name: Tunnel, type: ss, dialer-proxy: Root}
  - {name: Root, type: ss}
  - {name: PASS-RULE, type: ss}
proxy-groups:
  - {name: Relayed, type: relay, proxies: [Hop, DIRECT]}
  - {name: Main, type: select, include-all-proxies: true, proxies: [Worker]}
rules: ['MATCH,Main']
''';
      await file.writeAsString(legacy);
      final confirmed = await action.previewManagedProxyNames(profile.id);
      expect(confirmed, {'Worker', 'Entry'});
      await expectLater(
        action.deleteManagedProxies(profile.id, {'Entry'}),
        throwsFormatException,
      );
      await expectLater(
        action.deleteManagedProxies(profile.id, {'Hop'}),
        throwsFormatException,
      );
      expect(await file.readAsString(), legacy);
      await action.deleteManagedProxies(
        profile.id,
        confirmed,
        requireAll: true,
      );
      expect(await action.previewManagedProxyNames(profile.id), isEmpty);
      final saved = parseManagedProfileYaml(await file.readAsString());
      expect(groupNames(saved, 'Relayed'), ['Hop', 'DIRECT']);
      expect(groupNames(saved, 'Main'), isEmpty);
      expect((saved['proxies'] as List).map((e) => (e as Map)['name']), [
        'Hop',
        'Tunnel',
        'Root',
        'PASS-RULE',
      ]);
    },
  );

  test(
    'timeout intersects raw group leaves with stored definitions and readings',
    () async {
      activate();
      for (final name in [
        _a,
        'B',
        'C',
        _info,
        'DIRECT',
        'Main',
        'Provider-only',
      ]) {
        record(name, delayTimedOutValue);
      }
      record('B', 42, url: _otherUrl);
      record('C', delayTimedOutValue, url: _otherUrl);
      final scope = {_a, 'B', _info, 'DIRECT', 'Main', 'Provider-only'};
      final preview = action.previewManagedTimeouts(
        profile.id,
        groupMembers: scope,
        groupTestUrl: _otherUrl,
      );
      scope.add('C');
      expect(await preview, isEmpty);
      scope.remove('C');
      final confirmed = await action.previewManagedTimeouts(
        profile.id,
        groupMembers: scope,
      );
      expect(confirmed, {_a, 'B'});
      expect(await action.previewManagedTimeouts(profile.id), {_a, 'C'});
      expect(
        await action.previewManagedTimeouts(profile.id, groupMembers: {}),
        isEmpty,
      );
      scope.remove('C');
      final deletion = action.deleteManagedTimeouts(
        profile.id,
        confirmed,
        groupMembers: scope,
      );
      scope.add('C');
      await deletion;
      expect(await action.previewManagedProxyNames(profile.id), {'C'});
    },
  );

  test(
    'timeout changes during core validation abort before replacing YAML',
    () async {
      activate();
      record(_a, delayTimedOutValue);
      final validating = Completer<void>();
      final validated = Completer<List<IssueInfo>>();
      when(() => mocks.api.validateConfig(any())).thenAnswer((_) {
        validating.complete();
        return validated.future;
      });
      final result = action.deleteManagedTimeouts(
        profile.id,
        {_a},
        groupMembers: {_a},
      );
      final check = expectLater(result, throwsFormatException);
      await validating.future;
      record(_a, 20);
      validated.complete([]);
      await check;
      expect(await file.readAsString(), _original);
      expect(setup.calls, 0);
    },
  );

  test(
    'timeout rejects unapplied, applying, or pending-test profiles',
    () async {
      await expectLater(
        action.previewManagedTimeouts(profile.id),
        throwsFormatException,
      );
      activate();
      final sync = container.read(coreStateSyncProvider)..applyStarted();
      await expectLater(
        action.previewManagedTimeouts(profile.id),
        throwsFormatException,
      );
      sync.applyEnded(profile.id);
      container
          .read(pendingDelayTestsProvider.notifier)
          .apply(acquired: ['pending']);
      await expectLater(
        action.deleteManagedTimeouts(profile.id, {}),
        throwsFormatException,
      );
      expect(await file.readAsString(), _original);
    },
  );

  test(
    'core rejection and removed profiles cannot edit the stored YAML',
    () async {
      when(() => mocks.api.validateConfig(any())).thenAnswer(
        (_) async => const [IssueInfo(message: 'invalid generated config')],
      );
      await expectLater(
        action.deleteManagedProxies(profile.id, {_a}),
        throwsFormatException,
      );
      expect(await file.readAsString(), _original);
      final profiles = container.read(profilesProvider.notifier);
      when(() => mocks.api.validateConfig(any())).thenAnswer((_) async {
        await profiles.del(profile.id);
        return [];
      });
      await expectLater(
        action.deleteManagedProxies(profile.id, {_a}),
        throwsFormatException,
      );
      expect(await file.readAsString(), _original);
      await expectLater(
        action.previewManagedProxyNames(profile.id),
        throwsFormatException,
      );
      profiles.put(profile.copyWith(type: ProfileType.file, url: _url));
      await expectLater(
        action.deleteManagedProxies(profile.id, {_a}),
        throwsFormatException,
      );
      expect(await file.readAsString(), _original);
    },
  );

  test(
    'local file edits preserve unrelated YAML and remain file profiles',
    () async {
      profile = profile.copyWith(type: ProfileType.file);
      container.read(profilesProvider.notifier).put(profile);
      activate();
      const unknown = '''# retain exact unknown YAML
x-future: &future {mode: 'on', value: 00042}
x-use: *future
''';
      await file.writeAsString('$_original$unknown');
      final previousEvaluator = scriptEvaluator;
      addTearDown(() => scriptEvaluator = previousEvaluator);
      scriptEvaluator = ({required script, required config}) async => config;
      when(() => mocks.api.validateProxies(any())).thenAnswer((_) async => {});
      final imported = await action.importManagedNodes(profile.id, '''
proxies:
  - {name: New, type: http, server: example.invalid, port: 8080}
''');
      expect(imported, (imported: 1, skipped: 0));
      final appended = await file.readAsString();
      expect(appended, endsWith(unknown));
      expect(appended, contains("  - {name: '🇭🇰 A', type: ss}"));
      expect(groupNames(parseManagedProfileYaml(appended), 'Main'), [
        _a,
        'B',
        'DIRECT',
        'New',
      ]);

      record(_a, delayTimedOutValue);
      final timedOut = await action.previewManagedTimeouts(
        profile.id,
        groupMembers: {_a, 'B'},
      );
      expect(timedOut, {_a});
      await action.deleteManagedTimeouts(
        profile.id,
        timedOut,
        groupMembers: {_a, 'B'},
      );
      final afterTimeout = await file.readAsString();
      expect(afterTimeout, endsWith(unknown));
      expect(groupNames(parseManagedProfileYaml(afterTimeout), 'Main'), [
        'B',
        'DIRECT',
        'New',
      ]);
      expect(await action.previewManagedProxyNames(profile.id), {
        'B',
        'C',
        'New',
      });
      expect(container.read(profilesProvider).single.type, ProfileType.file);
      expect(setup.calls, 2);
    },
  );

  test('local import adds a selector when the file has no groups', () async {
    profile = profile.copyWith(type: ProfileType.file);
    container.read(profilesProvider.notifier).put(profile);
    await file.writeAsString("rules: ['MATCH,DIRECT']\n");
    final previousEvaluator = scriptEvaluator;
    addTearDown(() => scriptEvaluator = previousEvaluator);
    scriptEvaluator = ({required script, required config}) async => config;
    when(() => mocks.api.validateProxies(any())).thenAnswer((_) async => {});
    await action.importManagedNodes(profile.id, '''
proxies:
  - {name: New, type: http, server: example.invalid, port: 8080}
''');
    final saved = parseManagedProfileYaml(await file.readAsString());
    expect(groupNames(saved, 'Proxies'), ['New']);
    expect(saved['rules'], ['MATCH,DIRECT']);
  });

  test('local clear all repairs empty groups with core validation', () async {
    profile = profile.copyWith(type: ProfileType.file);
    container.read(profilesProvider.notifier).put(profile);
    final names = await action.previewManagedProxyNames(profile.id);
    await action.deleteManagedProxies(profile.id, names, requireAll: true);
    final saved = parseManagedProfileYaml(await file.readAsString());
    expect(groupNames(saved, 'Main'), ['DIRECT']);
    expect(groupNames(saved, 'Only'), ['REJECT']);
    expect((saved['proxies'] as List).single['name'], _info);
    expect(saved['rules'], ['MATCH,Main']);
    verify(() => mocks.api.validateConfig(any())).called(1);
  });

  test(
    'all mutation entry points reject a URL even on a managed profile',
    () async {
      final profiles = container.read(profilesProvider.notifier);
      for (final type in [
        ProfileType.url,
        ProfileType.file,
        ProfileType.managed,
      ]) {
        profiles.put(profile.copyWith(type: type, url: _url));
        await expectLater(
          action.importManagedNodes(profile.id, 'ignored'),
          throwsFormatException,
        );
        await expectLater(
          action.previewManagedProxyNames(profile.id),
          throwsFormatException,
        );
        await expectLater(
          action.deleteManagedProxies(profile.id, {_a}),
          throwsFormatException,
        );
        await expectLater(
          action.deleteManagedTimeouts(profile.id, {_a}),
          throwsFormatException,
        );
      }
      expect(await file.readAsString(), _original);
      verifyNever(() => mocks.api.validateConfig(any()));
    },
  );

  test(
    'armored age source bytes are preserved and return a dedicated error',
    () async {
      container
          .read(profilesProvider.notifier)
          .put(profile.copyWith(type: ProfileType.file));
      const encrypted = '-----BEGIN AGE ENCRYPTED FILE-----\nopaque\n';
      await file.writeAsString(encrypted);
      final encryptionError = throwsA(isA<EncryptedProxyEditException>());
      await expectLater(
        action.importManagedNodes(profile.id, 'ignored'),
        encryptionError,
      );
      await expectLater(
        action.previewManagedProxyNames(profile.id),
        encryptionError,
      );
      await expectLater(
        action.deleteManagedProxies(profile.id, {_a}),
        encryptionError,
      );
      expect(await file.readAsString(), encrypted);
      verifyNever(() => mocks.api.validateConfig(any()));
    },
  );

  test(
    'switching profiles or acquiring a remote source aborts before writing',
    () async {
      activate();
      final profiles = container.read(profilesProvider.notifier);
      final current = container.read(currentProfileIdProvider.notifier);
      final remote = Profile.normal(url: _url);
      profiles.put(remote);
      for (final change in <void Function()>[
        () => current.value = remote.id,
        () => profiles.put(profile.copyWith(url: _url)),
      ]) {
        current.value = profile.id;
        profiles.put(profile);
        when(() => mocks.api.validateConfig(any())).thenAnswer((_) async {
          change();
          return [];
        });
        await expectLater(
          action.deleteManagedProxies(profile.id, {_a}),
          throwsFormatException,
        );
        expect(await file.readAsString(), _original);
        expect(setup.calls, 0);
      }
    },
  );
}
