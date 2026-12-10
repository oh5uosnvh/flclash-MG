part of '../action.dart';

extension ProxyPolicyAction on ProfilesAction {
  Future<void> setProxyPolicyEnabled(
    ProxyPolicyKind kind,
    bool enabled, {
    required int? profileId,
  }) {
    return _managedWrites.run(() async {
      final before = await ProxyPolicyScope.load(
        kind,
        preferences.getManagedSetting,
      );
      final after = before.withEnabled(enabled, profileId);
      if (identical(before, after)) return;
      await _writePolicySettings(
        {kind.scopeKey: after.encode()},
        reapply: () {
          final id = _managedRef.read(currentProfileIdProvider);
          return kind == ProxyPolicyKind.filter &&
              before.enabled(id) != after.enabled(id);
        },
      );
    });
  }

  Future<void> _writePolicyTemplate(
    ProxyPolicyKind kind,
    String text,
    bool? global,
  ) async {
    final before = await ProxyPolicyScope.load(
      kind,
      preferences.getManagedSetting,
    );
    final after = global == null
        ? before
        : before.withGlobal(global, _managedRef.read(currentProfileIdProvider));
    final textChanged =
        text != (await preferences.getManagedSetting(kind.name) ?? '');
    await _writePolicySettings(
      {
        kind.name: text,
        if (!identical(before, after)) kind.scopeKey: after.encode(),
      },
      reapply: () {
        final id = _managedRef.read(currentProfileIdProvider);
        return kind == ProxyPolicyKind.filter &&
            (before.enabled(id) != after.enabled(id) ||
                (after.enabled(id) && textChanged));
      },
    );
  }

  Future<void> _writePolicySettings(
    Map<String, String> changes, {
    required bool Function() reapply,
    int? removalProfileId,
  }) async {
    final previous = <String, String?>{};
    void invalidate() {
      if (removalProfileId == null) {
        invalidateCustomProxyPolicy(_managedRef);
      } else {
        _managedRef.invalidate(proxyGroupRemovalsProvider(removalProfileId));
      }
    }

    var applied = false;
    try {
      for (final entry in changes.entries) {
        final old = await preferences.getManagedSetting(entry.key);
        if (old == entry.value) continue;
        if (removalProfileId != null)
          _requireCurrentProxyGroupProfile(removalProfileId);
        previous[entry.key] = old;
        if (!await preferences.setManagedSetting(entry.key, entry.value)) {
          throw const FormatException('Could not save proxy settings.');
        }
      }
      if (previous.isEmpty) return;
      invalidate();
      if (!reapply()) return;
      _managedRef.read(proxiesActionProvider.notifier).cancelDelayTests();
      if (!_managedRef.read(initProvider)) return;
      applied = true;
      if (!await _managedRef.read(setupActionProvider.notifier).fullSetup()) {
        throw const FormatException('Could not apply proxy settings.');
      }
    } catch (_) {
      for (final entry in previous.entries.toList().reversed) {
        if (!await preferences.setManagedSetting(entry.key, entry.value)) {
          throw const FormatException(
            'Could not restore the prior proxy settings.',
          );
        }
      }
      invalidate();
      if (applied)
        await _managedRef.read(setupActionProvider.notifier).fullSetup();
      rethrow;
    }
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
    final filter = await _managedRef.read(
      proxyKeywordFilterProvider(id).future,
    );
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
    await _writePolicySettings(
      {
        proxyRemovedSettingKey(id): jsonEncode({
          for (final entry in next.entries) entry.key: entry.value.toList(),
        }),
      },
      reapply: () => _managedRef.read(currentProfileIdProvider) == id,
      removalProfileId: id,
    );
  });
}
