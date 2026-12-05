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
      sortRegions: false,
    );

extension ManagedProfilesAction on ProfilesAction {
  Future<String> readManagedSetting(String key) async {
    if (key == 'filter') return await preferences.getManagedSetting(key) ?? '';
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
    if (key == 'filter') {
      _requireManagedSize(text);
      if (ProxyNameFilter(
            text,
          ).keywords.fold<int>(0, (n, word) => n + word.length + 1) >
          16000) {
        throw const FormatException('The proxy filter is too long.');
      }
      await _writeProxyPolicySetting(
        key,
        text,
        reapply: await preferences.getManagedSetting('filterEnabled') == 'true',
      );
      return;
    }
    if (key == 'script') {
      final resetting = text.trim().isEmpty;
      final value = resetting
          ? await rootBundle.loadString(managedConversionAsset)
          : text;
      await ManagedConversionRuntime(value, runProfileScript).validate();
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
    if (key == 'sort') _managedRef.invalidate(customProxyRanksProvider);
  });

  Future<int> createManagedProfile(String label) =>
      _managedWrites.run(() async => _createManaged(label));

  Future<({int imported, int skipped})> createManagedProfileWithNodes(
    String label,
    String text, {
    bool requireNoCurrentProfile = false,
  }) => _managedWrites.run(() async {
    void checkCurrent() {
      if (requireNoCurrentProfile &&
          _managedRef.read(currentProfileIdProvider) != null) {
        throw const FormatException('The current profile changed.');
      }
    }

    checkCurrent();
    final result = await _parseManagedNodes(text);
    await _createManaged(
      label,
      result.nodes,
      requireNoCurrentProfile ? checkCurrent : null,
    );
    return (imported: result.nodes.length, skipped: result.skipped);
  });

  Future<int> _createManaged(
    String label, [
    List<Map<String, dynamic>> proxies = const [],
    void Function()? checkCurrent,
  ]) async {
    final ref = _managedRef;
    final name = label.trim();
    if (name.isEmpty) throw const FormatException('Enter a profile name.');
    final settings = _managedSettings(await _readManagedSettings());
    final text = buildManagedProfileYaml(settings: settings, proxies: proxies);
    await _validateManagedYaml(text);
    checkCurrent?.call();
    final profile = Profile.normal(label: name).copyWith(
      type: ProfileType.managed,
      autoUpdate: false,
      lastUpdateDate: clock.now(),
    );
    final file = await _managedFile(profile.id);
    await file.writeAsStringAtomically(text);
    try {
      checkCurrent?.call();
      await ref.read(profilesProvider.notifier).putAndWait(profile);
    } catch (_) {
      await file.safeDelete();
      rethrow;
    }
    if (checkCurrent == null || ref.read(currentProfileIdProvider) == null) {
      ref.read(currentProfileIdProvider.notifier).value = profile.id;
    }
    return profile.id;
  }

  Future<({int imported, int skipped})> importManagedNodes(
    int profileId,
    String text,
  ) {
    final requireTarget = _proxyEditTarget(profileId);
    return _managedWrites.run(() async {
      requireTarget();
      final profile = requireTarget();
      final file = await _managedFile(profileId);
      final previous = await _readProxyEditYaml(file);
      final result = await _parseManagedNodes(text);
      final next = profile.isManaged
          ? buildManagedProfileYaml(
              proxies: result.nodes,
              settings: _managedSettings(await _readManagedSettings()),
              previousYaml: previous,
            )
          : await compute(_appendLocalProxies, (previous, result.nodes));
      await _saveManagedEdit(
        profileId,
        file,
        previous,
        next,
        beforeWrite: () => requireTarget(),
      );
      return (imported: result.nodes.length, skipped: result.skipped);
    });
  }

  Future<ManagedNodeInput> _parseManagedNodes(String text) async {
    _requireManagedSize(text);
    final runtime = ManagedConversionRuntime(
      await readManagedSetting('script'),
      runProfileScript,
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

  Future<Set<String>> previewManagedTimeouts(
    int profileId, {
    Set<String>? groupMembers,
    String? groupTestUrl,
  }) async {
    final members = groupMembers == null
        ? null
        : Set<String>.unmodifiable(groupMembers);
    final config = await _readManagedDeletionConfig(profileId);
    return Set.unmodifiable(
      _managedTimeouts(profileId, config, members, groupTestUrl),
    );
  }

  Future<void> deleteManagedTimeouts(
    int profileId,
    Set<String> confirmed, {
    Set<String>? groupMembers,
    String? groupTestUrl,
  }) {
    final members = groupMembers == null
        ? null
        : Set<String>.unmodifiable(groupMembers);
    return _deleteManagedProxySelection(
      profileId,
      confirmed,
      candidates: (config) =>
          _managedTimeouts(profileId, config, members, groupTestUrl),
      requireAll: true,
      changedMessage: 'Delay results changed. Confirm deletion again.',
    );
  }

  Future<Set<String>> previewManagedProxyNames(int profileId) async =>
      managedRemovableProxyNames(await _readManagedDeletionConfig(profileId));

  Future<void> deleteManagedProxies(
    int profileId,
    Set<String> confirmed, {
    bool requireAll = false,
  }) => _deleteManagedProxySelection(
    profileId,
    confirmed,
    candidates: managedRemovableProxyNames,
    requireAll: requireAll,
    changedMessage: 'The proxies changed. Confirm deletion again.',
  );

  Future<ManagedProfileConfig> _readManagedDeletionConfig(int id) async {
    _requireProxyEditProfile(id);
    final file = await _managedFile(id);
    final text = await _readProxyEditYaml(file);
    _requireProxyEditProfile(id);
    return parseManagedProfileYaml(text);
  }

  Future<void> _deleteManagedProxySelection(
    int id,
    Set<String> confirmed, {
    required Set<String> Function(ManagedProfileConfig) candidates,
    required bool requireAll,
    required String changedMessage,
  }) {
    final snapshot = Set<String>.unmodifiable(confirmed);
    final requireTarget = _proxyEditTarget(id);
    return _managedWrites.run(() async {
      final profile = requireTarget();
      final file = await _managedFile(id);
      final previous = await _readProxyEditYaml(file);
      requireTarget();
      final config = parseManagedProfileYaml(previous);
      void checkConfirmed() {
        final available = candidates(config);
        if (requireAll
            ? !setEquals(available, snapshot)
            : !available.containsAll(snapshot)) {
          throw FormatException(changedMessage);
        }
      }

      checkConfirmed();
      if (snapshot.isEmpty) return;
      final next = profile.isManaged
          ? encodeManagedProfileYaml(
              removeManagedProfileProxies(current: config, names: snapshot),
            )
          : await compute(_removeLocalProxies, (previous, snapshot));
      await _saveManagedEdit(
        id,
        file,
        previous,
        next,
        beforeWrite: () {
          requireTarget();
          checkConfirmed();
        },
        removedNames: snapshot,
      );
    });
  }

  Profile Function() _proxyEditTarget(int id) {
    final initial = _managedRef.read(profilesProvider).getProfile(id);
    final currentId = _managedRef.read(currentProfileIdProvider);
    return () {
      final profile = _requireProxyEditProfile(id);
      if ((currentId != null && currentId != id) ||
          _managedRef.read(currentProfileIdProvider) != currentId ||
          profile.type != initial?.type) {
        throw const FormatException('The proxy edit target changed.');
      }
      return profile;
    };
  }

  Profile _requireProxyEditProfile(int id) {
    final profile = _managedRef.read(profilesProvider).getProfile(id);
    if (profile == null || !profile.canEditProxyNodes) {
      throw const FormatException('Select a local YAML profile first.');
    }
    return profile;
  }

  Set<String> _managedTimeouts(
    int id,
    ManagedProfileConfig config,
    Set<String>? groupMembers,
    String? groupTestUrl,
  ) {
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
    final names = managedRemovableProxyNames(config);
    if (groupMembers != null) {
      return {
        for (final name in groupMembers)
          if (names.contains(name) &&
              ref.read(delayProvider(proxyName: name, testUrl: groupTestUrl)) ==
                  delayTimedOutValue)
            name,
      };
    }
    final readings = ref.read(delayDataSourceProvider).values;
    return {
      for (final name in names)
        if (readings.any((byName) => byName[name] == delayTimedOutValue) &&
            !readings.any((byName) => (byName[name] ?? 0) > 0))
          name,
    };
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
    await file.writeAsStringAtomically(
      next,
      beforeReplace: () async {
        if (await file.readAsString() != previous) {
          throw const FormatException('The profile changed. Try again.');
        }
        _requireProxyEditProfile(id);
        beforeWrite?.call();
      },
    );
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

class EncryptedProxyEditException implements Exception {
  const EncryptedProxyEditException();
}

Future<String> _readProxyEditYaml(File file) async {
  if (await file.isAgeEncrypted) throw const EncryptedProxyEditException();
  return file.readAsString();
}

Future<File> _managedFile(int id) async =>
    File(await appPath.getProfilePath('$id'));

void _requireManagedSize(String text) {
  const limit = 4 * 1024 * 1024;
  if (text.length > limit || utf8.encode(text).length > limit) {
    throw const FormatException('Input exceeds 4 MiB.');
  }
}
