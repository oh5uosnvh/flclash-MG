part of '../state.dart';

final proxyPolicyScopeProvider =
    FutureProvider.family<ProxyPolicyScope, ProxyPolicyKind>(
      (ref, kind) => ProxyPolicyScope.load(kind, preferences.getManagedSetting),
    );

bool _currentPolicyEnabled(Ref ref, ProxyPolicyKind kind) {
  final id = ref.watch(currentProfileIdProvider);
  return ref.watch(proxyPolicyScopeProvider(kind)).value?.enabled(id) ?? false;
}

final customProxySortEnabledProvider = Provider<bool>(
  (ref) => _currentPolicyEnabled(ref, ProxyPolicyKind.sort),
);
final customProxyFilterEnabledProvider = Provider<bool>(
  (ref) => _currentPolicyEnabled(ref, ProxyPolicyKind.filter),
);

final proxyKeywordFilterProvider = FutureProvider.autoDispose
    .family<ProxyNameFilter, int?>((ref, id) async {
      final scope = await ref.watch(
        proxyPolicyScopeProvider(ProxyPolicyKind.filter).future,
      );
      return ProxyNameFilter(
        scope.enabled(id)
            ? await preferences.getManagedSetting('filter') ?? ''
            : '',
      );
    });

String proxyRemovedSettingKey(int id) => 'groupRemovals.$id';

bool isEditableProxyGroupNode(Proxy node, List<Group> groups) =>
    !reservedCustomProxyNames.contains(node.name) &&
    GroupTypeExtension.getGroupType(node.type) == null &&
    groups.getGroup(node.name) == null;

final proxyGroupRemovalsProvider = FutureProvider.autoDispose
    .family<Map<String, Set<String>>, int>((ref, id) async {
      final text = await preferences.getManagedSetting(
        proxyRemovedSettingKey(id),
      );
      if (text == null || text.isEmpty) return const {};
      try {
        final data = jsonDecode(text);
        return data is Map
            ? {
                for (final entry in data.entries)
                  if (entry.key is String && entry.value is List)
                    entry.key as String: (entry.value as List)
                        .whereType<String>()
                        .toSet(),
              }
            : const {};
      } on FormatException {
        return const {};
      }
    });

void invalidateCustomProxyPolicy(Ref ref) {
  ref.invalidate(proxyPolicyScopeProvider);
  ref.invalidate(proxyKeywordFilterProvider);
  ref.invalidate(customProxyRanksProvider);
}

final customProxyRanksProvider = FutureProvider<Map<String, int>>((ref) async {
  final text = await preferences.getManagedSetting('sort');
  try {
    return managedRegionRanks(text ?? defaultManagedProfileRegionSortOrderYaml);
  } on FormatException {
    return managedRegionRanks(defaultManagedProfileRegionSortOrderYaml);
  }
});

final policyGroupsProvider = Provider<List<Group>>((ref) {
  final groups = ref.watch(groupsProvider);
  final profileId = ref.watch(currentProfileIdProvider);
  final filter = ref.watch(proxyKeywordFilterProvider(profileId)).value;
  final removed = profileId == null
      ? null
      : ref.watch(proxyGroupRemovalsProvider(profileId)).value;
  final sorted = ref.watch(customProxySortEnabledProvider);
  final mapping = sorted
      ? ref.watch(importedRegionMappingProvider).value
      : null;
  final ranks = sorted ? ref.watch(customProxyRanksProvider).value : null;
  if ((filter == null || filter.keywords.isEmpty) &&
      (removed == null || removed.isEmpty) &&
      (mapping == null || ranks == null)) {
    return groups;
  }
  final groupNames = {for (final group in groups) group.name};
  final regionByName = <String, String?>{};
  return [
    for (final group in groups)
      group.copyWith(
        all: _applyGroupPresentation(
          group,
          groupNames,
          filter,
          removed?[group.name],
          mapping,
          ranks,
          regionByName,
        ),
      ),
  ];
});

List<Proxy> _applyGroupPresentation(
  Group group,
  Set<String> groupNames,
  ProxyNameFilter? filter,
  Set<String>? removed,
  ManagedRegionMapping? mapping,
  Map<String, int>? ranks,
  Map<String, String?> regions,
) {
  final nodes = [
    for (final proxy in group.all)
      if (groupNames.contains(proxy.name) ||
          reservedCustomProxyNames.contains(proxy.name) ||
          (!(removed?.contains(proxy.name) ?? false) &&
              !(filter?.matches(proxy.name) ?? false)))
        proxy,
  ];
  if (mapping == null || ranks == null) return nodes;
  final indices = <int>[];
  final ordered = <({Proxy node, int rank, int order})>[];
  for (final (index, node) in nodes.indexed) {
    if (groupNames.contains(node.name) ||
        reservedCustomProxyNames.contains(node.name)) {
      continue;
    }
    final region = regions.putIfAbsent(
      node.name,
      () => mapping.regionOf(node.name),
    );
    final rank = ranks[region];
    if (rank == null) continue;
    indices.add(index);
    ordered.add((node: node, rank: rank, order: index));
  }
  ordered.sort(
    (a, b) => a.rank == b.rank
        ? a.order.compareTo(b.order)
        : a.rank.compareTo(b.rank),
  );
  for (final (index, slot) in indices.indexed) {
    nodes[slot] = ordered[index].node;
  }
  return nodes;
}

final importedRegionMappingProvider = FutureProvider<ManagedRegionMapping?>((
  ref,
) async {
  final (aliases, flags) = await (
    preferences.getManagedSetting('regions'),
    preferences.getManagedSetting('flags'),
  ).wait;
  if (aliases == null && flags == null) return ManagedRegionMapping.defaults;
  try {
    return ManagedRegionMapping.parse(
      regionAliasesYaml: aliases ?? defaultManagedProfileRegionAliasesYaml,
      regionFlagsYaml: flags ?? defaultManagedProfileRegionFlagsYaml,
    );
  } on FormatException {
    return ManagedRegionMapping.defaults;
  }
});

final importedProxyDisplayNameProvider = Provider.autoDispose
    .family<String, String>((ref, name) {
      if (name.isEmpty || reservedCustomProxyNames.contains(name)) return name;
      final isGroup = ref.watch(
        groupsProvider.select((groups) => groups.getGroup(name) != null),
      );
      if (isGroup) return name;
      final mapping = ref.watch(importedRegionMappingProvider).value;
      return mapping?.addMissingFlag(name) ?? name;
    });

@riverpod
GroupsState currentGroupsState(Ref ref) {
  final mode = ref.watch(
    patchClashConfigProvider.select((state) => state.mode),
  );
  final groups = ref.watch(policyGroupsProvider);
  final shown = switch (mode) {
    Mode.direct => const <Group>[],
    Mode.global => groups,
    Mode.rule => groups.where((item) => item.hidden == false),
  };
  return GroupsState(value: shown.map(_withoutSelection).toList());
}

Group _withoutSelection(Group group) {
  final all = group.all.any(_hasSelection)
      ? [
          for (final proxy in group.all)
            _hasSelection(proxy) ? proxy.copyWith(now: '') : proxy,
        ]
      : group.all;
  return group.copyWith(now: '', all: all);
}

bool _hasSelection(Proxy proxy) => proxy.now?.isNotEmpty ?? false;

@riverpod
ProxyState proxyState(Ref ref) {
  final suspend = ref.watch(suspendProvider);
  final isStart = ref.watch(runTimeProvider.select((state) => state != null));
  final systemProxySelector = ref.watch(
    networkSettingProvider.select(
      (state) => SystemProxySelectorState(
        systemProxy: state.systemProxy,
        bypassDomain: state.bypassDomain,
        pacScript: state.pacMode ? state.pacScript : null,
      ),
    ),
  );
  final mixedPort = ref.watch(
    patchClashConfigProvider.select((state) => state.mixedPort),
  );
  final moduleBypass = ref.watch(mitmModuleNetworkProvider).value?.bypassDomain;
  return ProxyState(
    isStart: suspend ? false : isStart,
    systemProxy: systemProxySelector.systemProxy,
    bassDomain:
        moduleBypass?.applyTo(systemProxySelector.bypassDomain) ??
        systemProxySelector.bypassDomain,
    port: mixedPort,
    pacScript: systemProxySelector.pacScript,
  );
}

/// Watching the delay map instead would drop nodes one probe at a time, and
/// reading it on any other rebuild would drop them whenever something
/// unrelated changed mid-test.
@riverpod
DelayMap delaysAtLastTestBatch(Ref ref) {
  ref.watch(sortNumProvider);
  ref.listen(delayDataSourceProvider.select((state) => state.isEmpty), (
    _,
    isEmpty,
  ) {
    if (isEmpty) ref.invalidateSelf();
  });
  return {
    for (final entry in ref.read(delayDataSourceProvider).entries)
      entry.key: {...entry.value},
  };
}

@riverpod
GroupsState visibleGroupsState(Ref ref) {
  return _hideTimeoutProxies(ref, ref.watch(currentGroupsStateProvider));
}

GroupsState _hideTimeoutProxies(Ref ref, GroupsState groups) {
  final hideTimeoutProxies = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.hideTimeoutProxies),
  );
  if (!hideTimeoutProxies) {
    return groups;
  }
  return groups.copyWith(
    value: computeHideTimeout(
      groups: groups.value,
      allGroups: ref.watch(groupsProvider),
      delayMap: ref.watch(delaysAtLastTestBatchProvider),
      selectedMap: ref.watch(selectedMapProvider),
      defaultTestUrl: ref.watch(realTestUrlProvider()),
    ),
  );
}

/// Searches before hiding, so a group whose matches all timed out keeps them,
/// and with them its delay test, instead of dropping out of the results.
@riverpod
GroupsState filterGroupsState(Ref ref, String query) {
  final searchQuery = SearchQuery(query);
  if (searchQuery.isEmpty) {
    return ref.watch(visibleGroupsStateProvider);
  }
  final currentGroups = ref.watch(currentGroupsStateProvider);
  final matches = <Proxy, bool>{};
  final groups = currentGroups.value
      .map((group) {
        return group.copyWith(
          all: group.all
              .where(
                (proxy) =>
                    matches[proxy] ??= searchQuery.matches(proxy.searchFields),
              )
              .toList(),
        );
      })
      .where((group) => group.all.isNotEmpty)
      .toList();
  return _hideTimeoutProxies(ref, currentGroups.copyWith(value: groups));
}

@riverpod
ProxiesListState proxiesListState(Ref ref) {
  final query = ref.watch(queryProvider(QueryTag.proxies));
  final currentGroups = ref.watch(filterGroupsStateProvider(query));
  final currentUnfoldSet = ref.watch(unfoldSetProvider);
  final cardType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.cardType),
  );
  return ProxiesListState(
    groups: currentGroups.value,
    currentUnfoldSet: currentUnfoldSet,
    proxyCardType: cardType,
  );
}

@riverpod
ProxiesTabState proxiesTabState(Ref ref) {
  final query = ref.watch(queryProvider(QueryTag.proxies));
  final currentGroups = ref.watch(filterGroupsStateProvider(query));
  final currentGroupName = ref.watch(
    currentProfileProvider.select((state) => state?.currentGroupName),
  );
  final cardType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.cardType),
  );
  return ProxiesTabState(
    groups: currentGroups.value,
    currentGroupName: currentGroupName,
    proxyCardType: cardType,
  );
}

@riverpod
bool isStart(Ref ref) {
  return ref.watch(runTimeProvider.select((state) => state != null));
}

@riverpod
ProxiesTabControllerState proxiesTabControllerState(Ref ref) {
  return ref.watch(
    proxiesTabStateProvider.select(
      (state) => ProxiesTabControllerState(
        groupNames: state.groups.map((group) => group.name).toList(),
        currentGroupName: state.currentGroupName,
      ),
    ),
  );
}

@riverpod
bool currentGroupDelayTesting(Ref ref) {
  final currentGroupName = ref.watch(
    proxiesTabControllerStateProvider.select((state) => state.currentGroupName),
  );
  return ref.watch(
    delayTestingGroupsProvider.select(
      (state) => state.contains(currentGroupName),
    ),
  );
}

@riverpod
String realTestUrl(Ref ref, [String? testUrl]) {
  final currentTestUrl = ref.watch(
    patchClashConfigProvider.select((state) => state.testUrl),
  );
  return testUrl.takeFirstValid([currentTestUrl]);
}

@riverpod
int? delay(Ref ref, {required String proxyName, String? testUrl}) {
  final currentTestUrl = ref.watch(realTestUrlProvider(testUrl));
  final proxyState = ref.watch(realSelectedProxyStateProvider(proxyName));
  final effectiveTestUrl = proxyState.testUrl.takeFirstValid([currentTestUrl]);
  final effectiveProxyName = proxyState.proxyName;
  return ref.watch(
    delayDataSourceProvider.select(
      (state) => state[effectiveTestUrl]?[effectiveProxyName],
    ),
  );
}

@riverpod
DelayTestPhase? delayTestPhase(
  Ref ref, {
  required String proxyName,
  String? testUrl,
}) {
  final currentTestUrl = ref.watch(realTestUrlProvider(testUrl));
  final proxyState = ref.watch(realSelectedProxyStateProvider(proxyName));
  final effectiveTestUrl = proxyState.testUrl.takeFirstValid([currentTestUrl]);
  final key = delayTestKey(effectiveTestUrl, proxyState.proxyName);
  return ref.watch(pendingDelayTestsProvider.select((state) => state[key]));
}

@riverpod
Map<String, String> selectedMap(Ref ref) {
  final selectedMap = ref.watch(
    currentProfileProvider.select((state) => state?.selectedMap ?? {}),
  );
  return selectedMap;
}

@riverpod
Set<String> unfoldSet(Ref ref) {
  final unfoldSet = ref.watch(
    currentProfileProvider.select((state) => state?.unfoldSet ?? {}),
  );
  return unfoldSet;
}

@riverpod
SelectedProxyState realSelectedProxyState(Ref ref, String proxyName) {
  final groups = ref.watch(groupsProvider);
  final selectedMap = ref.watch(selectedMapProvider);
  return computeRealSelectedProxyState(
    proxyName,
    groups: groups,
    selectedMap: selectedMap,
  );
}

@riverpod
String? proxyName(Ref ref, String groupName) {
  final proxyName = ref.watch(
    selectedMapProvider.select((state) => state[groupName]),
  );
  return proxyName;
}

@riverpod
String? selectedProxyName(Ref ref, String groupName) {
  final proxyName = ref.watch(proxyNameProvider(groupName));
  final group = ref.watch(
    groupsProvider.select((state) => state.getGroup(groupName)),
  );
  return group?.getCurrentSelectedName(proxyName ?? '');
}

@riverpod
({bool isProxies, int sortNum, ProxiesSortType sortType}) needUpdateGroups(
  Ref ref,
) {
  final isProxies = ref.watch(
    currentPageLabelProvider.select((state) => state == PageLabel.proxies),
  );
  final sortNum = ref.watch(sortNumProvider);
  final sortType = ref.watch(
    proxiesStyleSettingProvider.select((state) => state.sortType),
  );
  return (isProxies: isProxies, sortNum: sortNum, sortType: sortType);
}
