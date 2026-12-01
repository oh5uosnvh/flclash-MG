part of '../action.dart';

const _managedDefaults = {
  'template': defaultManagedProfileTemplateYaml,
  'regions': defaultManagedProfileRegionAliasesYaml,
  'flags': defaultManagedProfileRegionFlagsYaml,
  'sort': defaultManagedProfileRegionSortOrderYaml,
};

ManagedProfileSettings _managedSettings(Map<String, String> values) =>
    ManagedProfileSettings(
      templateYaml: values['template']!,
      regionAliasesYaml: values['regions']!,
      regionFlagsYaml: values['flags']!,
      regionSortOrderYaml: values['sort']!,
    );

extension ManagedProfilesAction on ProfilesAction {
  Future<String> readManagedSetting(String key) async {
    if (key == 'script') {
      final custom = await preferences.getManagedSetting(
        'conversionJavaScript',
      );
      if (custom != null && custom.trim().isNotEmpty) return custom;
      final source = await rootBundle.loadString(managedConversionAsset);
      if (custom != null) return source;
      final former = await preferences.getManagedSetting('script');
      return former == null
          ? source
          : migrateManagedConversionRules(source, former);
    }
    final fallback = _managedDefaults[key];
    if (fallback == null) throw ArgumentError.value(key);
    return await preferences.getManagedSetting(key) ?? fallback;
  }

  Future<Map<String, String>> _readManagedSettings() async => {
    for (final key in _managedDefaults.keys) key: await readManagedSetting(key),
  };

  Future<void> writeManagedSetting(
    String key,
    String text,
  ) => _managedWrites.run(() async {
    if (key == 'script') {
      final resetting = text.trim().isEmpty;
      final value = resetting
          ? await rootBundle.loadString(managedConversionAsset)
          : text;
      await ManagedConversionRuntime(value, scriptEvaluator).validate();
      if (!await preferences.setManagedSetting(
        'conversionJavaScript',
        resetting ? '' : value,
      )) {
        throw const FormatException('Could not save conversion JavaScript.');
      }
      return;
    }
    if (!_managedDefaults.containsKey(key)) throw ArgumentError.value(key);
    _requireManagedSize(text);
    final value = text.trim().isEmpty ? _managedDefaults[key]! : text;
    final values = await _readManagedSettings();
    values[key] = value;
    final settings = _managedSettings(values);
    settings.validate();
    if (key == 'template') {
      await _validateManagedYaml(buildManagedProfileYaml(settings: settings));
    }
    if (!await preferences.setManagedSetting(key, value)) {
      throw const FormatException('Could not save template settings.');
    }
    if (key == 'regions' || key == 'flags') {
      _managedRef.invalidate(importedRegionMappingProvider);
    }
  });

  Future<int> createManagedProfile(String label) =>
      _managedWrites.run(() async => _createManaged(label));

  Future<({int imported, int skipped})> createManagedProfileWithNodes(
    String label,
    String text,
  ) => _managedWrites.run(() async {
    final result = await _parseManagedNodes(text);
    await _createManaged(label, result.nodes);
    return (imported: result.nodes.length, skipped: result.skipped);
  });

  Future<int> _createManaged(
    String label, [
    List<Map<String, dynamic>> proxies = const [],
  ]) async {
    final ref = _managedRef;
    final name = label.trim();
    if (name.isEmpty) throw const FormatException('Enter a profile name.');
    final settings = _managedSettings(await _readManagedSettings());
    final text = buildManagedProfileYaml(settings: settings, proxies: proxies);
    await _validateManagedYaml(text);
    final profile = Profile.normal(label: name).copyWith(
      type: ProfileType.managed,
      autoUpdate: false,
      lastUpdateDate: clock.now(),
    );
    final file = await _managedFile(profile.id);
    await file.writeAsStringAtomically(text);
    try {
      await ref.read(profilesProvider.notifier).putAndWait(profile);
    } catch (_) {
      await file.safeDelete();
      rethrow;
    }
    ref.read(currentProfileIdProvider.notifier).value = profile.id;
    return profile.id;
  }

  Future<({int imported, int skipped})> importManagedNodes(
    int profileId,
    String text,
  ) => _managedWrites.run(() async {
    _requireManagedProfile(profileId);
    final result = await _parseManagedNodes(text);
    final file = await _managedFile(profileId);
    final previous = await file.readAsString();
    final settings = _managedSettings(await _readManagedSettings());
    final next = buildManagedProfileYaml(
      proxies: result.nodes,
      settings: settings,
      previousYaml: previous,
    );
    await _saveManagedEdit(profileId, file, previous, next);
    return (imported: result.nodes.length, skipped: result.skipped);
  });

  Future<ManagedNodeInput> _parseManagedNodes(String text) async {
    _requireManagedSize(text);
    final runtime = ManagedConversionRuntime(
      await readManagedSetting('script'),
      scriptEvaluator,
    );
    final input = await readManagedNodeInput(text, (link) async {
      final decoded = await _core.decodeShareLinks([link]);
      return decoded.single;
    }, runtime: runtime);
    final valid = <Map<String, dynamic>>[];
    var skipped = input.skipped;
    for (var offset = 0; offset < input.nodes.length; offset += 64) {
      final batch = input.nodes.skip(offset).take(64).toList();
      final invalid = await _core.validateProxies(batch);
      for (final (index, node) in batch.indexed) {
        if (invalid.containsKey(index)) {
          skipped++;
        } else {
          valid.add(node);
        }
      }
    }
    if (valid.isEmpty) {
      throw const FormatException('No supported nodes were found.');
    }
    return ManagedNodeInput(nodes: valid, skipped: skipped);
  }

  Future<Set<String>> previewManagedTimeouts(int profileId) async {
    _requireManagedProfile(profileId);
    final file = await _managedFile(profileId);
    final config = parseManagedProfileYaml(await file.readAsString());
    return _managedTimeouts(profileId, config);
  }

  Future<void> deleteManagedTimeouts(int profileId, Set<String> confirmed) =>
      _managedWrites.run(() async {
        _requireManagedProfile(profileId);
        final file = await _managedFile(profileId);
        final previous = await file.readAsString();
        final config = parseManagedProfileYaml(previous);
        void checkConfirmed() {
          final names = _managedTimeouts(profileId, config);
          if (!setEquals(names, confirmed)) {
            throw const FormatException(
              'Delay results changed. Confirm deletion again.',
            );
          }
        }

        checkConfirmed();
        if (confirmed.isEmpty) return;
        final next = removeManagedProfileProxies(
          current: config,
          names: confirmed,
        );
        await _saveManagedEdit(
          profileId,
          file,
          previous,
          encodeManagedProfileYaml(next),
          beforeWrite: checkConfirmed,
          removedNames: confirmed,
        );
      });

  Profile _requireManagedProfile(int id) {
    final profile = _managedRef.read(profilesProvider).getProfile(id);
    if (profile == null || !profile.isManaged) {
      throw const FormatException('Select an independent profile first.');
    }
    return profile;
  }

  Set<String> _managedTimeouts(int id, ManagedProfileConfig config) {
    final ref = _managedRef;
    final sync = ref.read(coreStateSyncProvider);
    if (ref.read(currentProfileIdProvider) != id ||
        sync.profileId != id ||
        sync.applying ||
        ref.read(pendingDelayTestsProvider).isNotEmpty) {
      throw const FormatException(
        'Wait for the profile and delay tests to finish.',
      );
    }
    final names = <String>{};
    final readings = ref.read(delayDataSourceProvider).values;
    final proxies = config['proxies'];
    if (proxies is List) {
      for (final node in proxies) {
        if (node is! Map || node['name'] is! String) continue;
        final name = node['name'] as String;
        final values = readings.map((byName) => byName[name]);
        if (values.contains(delayTimedOutValue) &&
            !values.any((v) => v != null && v > 0)) {
          names.add(name);
        }
      }
    }
    return names;
  }

  Future<void> _saveManagedEdit(
    int id,
    File file,
    String previous,
    String next, {
    void Function()? beforeWrite,
    Set<String> removedNames = const {},
  }) async {
    final ref = _managedRef;
    if (next == previous) return;
    await _validateManagedYaml(next);
    _requireManagedProfile(id);
    if (await file.readAsString() != previous) {
      throw const FormatException('The profile changed. Try again.');
    }
    beforeWrite?.call();
    await file.writeAsStringAtomically(next);
    final profile = ref.read(profilesProvider).getProfile(id);
    if (profile == null) {
      await file.safeDelete();
      throw const FormatException('The profile was removed.');
    }
    ref
        .read(profilesProvider.notifier)
        .put(
          profile.copyWith(
            lastUpdateDate: clock.now(),
            selectedMap: removedNames.isEmpty
                ? profile.selectedMap
                : {
                    for (final entry in profile.selectedMap.entries)
                      if (!removedNames.contains(entry.value))
                        entry.key: entry.value,
                  },
          ),
        );
    ref.invalidate(clashConfigProvider(id));
    if (ref.read(currentProfileIdProvider) == id) {
      await ref.read(setupActionProvider.notifier).fullSetup();
    }
  }

  Future<void> _validateManagedYaml(String text) async {
    if (await _core.validateConfigWithData(utf8.encode(text)) != null) {
      throw const FormatException(
        'The generated YAML did not pass core validation.',
      );
    }
  }
}

Future<File> _managedFile(int id) async =>
    File(await appPath.getProfilePath('$id'));

void _requireManagedSize(String text) {
  const limit = 4 * 1024 * 1024;
  if (text.length > limit || utf8.encode(text).length > limit) {
    throw const FormatException('Input exceeds 4 MiB.');
  }
}
