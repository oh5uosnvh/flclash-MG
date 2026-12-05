part of '../action.dart';

extension ProxyPolicyAction on ProfilesAction {
  Future<void> setCustomProxySortEnabled(bool enabled) => _managedWrites.run(
    () => _writeProxyPolicySetting('sortEnabled', '$enabled', reapply: false),
  );

  Future<void> setCustomProxyFilterEnabled(bool enabled) => _managedWrites.run(
    () => _writeProxyPolicySetting('filterEnabled', '$enabled', reapply: true),
  );

  Future<void> _writeProxyPolicySetting(
    String key,
    String value, {
    required bool reapply,
    int? profileId,
  }) async {
    final previous = await preferences.getManagedSetting(key);
    if (value == previous) return;
    if (profileId != null) _requireCurrentProxyGroupProfile(profileId);
    if (!await preferences.setManagedSetting(key, value)) {
      throw const FormatException('Could not save proxy settings.');
    }
    void invalidate() {
      if (profileId == null) {
        invalidateCustomProxyPolicy(_managedRef);
      } else {
        _managedRef.invalidate(proxyGroupRemovalsProvider(profileId));
      }
    }

    if (reapply) {
      _managedRef.read(proxiesActionProvider.notifier).cancelDelayTests();
    }
    invalidate();
    if (!reapply ||
        !_managedRef.read(initProvider) ||
        (profileId != null &&
            _managedRef.read(currentProfileIdProvider) != profileId)) {
      return;
    }
    final setup = _managedRef.read(setupActionProvider.notifier);
    if (await setup.fullSetup()) return;
    if (!await preferences.setManagedSetting(key, previous ?? '')) {
      throw const FormatException(
        'Could not restore the prior proxy settings.',
      );
    }
    invalidate();
    await setup.fullSetup();
    throw const FormatException('Could not apply proxy settings.');
  }

  void _requireCurrentProxyGroupProfile(int id) {
    final sync = _managedRef.read(coreStateSyncProvider);
    if (_managedRef.read(currentProfileIdProvider) != id ||
        _managedRef.read(profilesProvider).getProfile(id) == null ||
        sync.applying ||
        (_managedRef.read(initProvider) && sync.profileId != id)) {
      throw const FormatException(
        'Wait for the current profile to finish applying.',
      );
    }
  }

  Future<Set<String>> _previewGroupProxies(
    int id,
    String groupName, {
    bool timeoutsOnly = false,
  }) async {
    _requireCurrentProxyGroupProfile(id);
    final filter = await _managedRef.read(proxyKeywordFilterProvider.future);
    final removed = await _managedRef.read(
      proxyGroupRemovalsProvider(id).future,
    );
    _requireCurrentProxyGroupProfile(id);
    final groups = _managedRef.read(groupsProvider);
    final group = groups.getGroup(groupName);
    if (group == null) throw const FormatException('The proxy group changed.');
    if (timeoutsOnly &&
        (_managedRef.read(delayTestingGroupsProvider).contains(groupName) ||
            _managedRef.read(pendingDelayTestsProvider).isNotEmpty)) {
      throw const FormatException('Wait for the delay tests to finish.');
    }
    final testUrl = _managedRef.read(realTestUrlProvider(group.testUrl));
    final delays = _managedRef.read(delayDataSourceProvider)[testUrl];
    return {
      for (final node in group.all)
        if (isEditableProxyGroupNode(node, groups) &&
            !filter.matches(node.name) &&
            !(removed[groupName]?.contains(node.name) ?? false) &&
            (!timeoutsOnly || delays?[node.name] == delayTimedOutValue))
          node.name,
    };
  }

  Future<void> _deleteGroupProxies(
    int id,
    String groupName,
    Set<String> names, {
    required bool requireAll,
    required bool timeoutsOnly,
  }) => _managedWrites.run(() async {
    if (names.isEmpty) return;
    final previous = await _managedRef.read(
      proxyGroupRemovalsProvider(id).future,
    );
    final candidates = await _previewGroupProxies(
      id,
      groupName,
      timeoutsOnly: timeoutsOnly,
    );
    if ((requireAll && !setEquals(candidates, names)) ||
        !candidates.containsAll(names)) {
      throw const FormatException(
        'The proxies changed. Confirm deletion again.',
      );
    }
    final next = {
      ...previous,
      groupName: {...?previous[groupName], ...names},
    };
    await _writeProxyPolicySetting(
      proxyRemovedSettingKey(id),
      jsonEncode({
        for (final entry in next.entries) entry.key: entry.value.toList(),
      }),
      reapply: true,
      profileId: id,
    );
  });
}
