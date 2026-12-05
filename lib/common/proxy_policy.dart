class ProxyPolicy {
  const ProxyPolicy(this.filter, this.removedByGroup, this.reservedNames);

  final ProxyNameFilter filter;
  final Map<String, Set<String>> removedByGroup;
  final Set<String> reservedNames;

  bool get isEmpty => filter.keywords.isEmpty && removedByGroup.isEmpty;

  void applyTo(Map<String, dynamic> config) => applyProxyPolicy(
    config,
    filter: filter,
    removedByGroup: removedByGroup,
    reservedNames: reservedNames,
  );
}

class ProxyNameFilter {
  ProxyNameFilter(String text)
    : keywords = text
          .split(RegExp(r'\r\n?|\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toSet();

  final Set<String> keywords;
  late final List<String> _folded = keywords
      .map((word) => word.toLowerCase())
      .toList();

  bool matches(String name) {
    final folded = name.toLowerCase();
    return _folded.any(folded.contains);
  }
}

String _regexLiteral(String value) => RegExp.escape(
  value,
).replaceAll('`', r'\x60').replaceAll('\n', r'\n').replaceAll('\r', r'\r');

String _exclusions(Object? original, List<String> patterns) => [
  if (original is String && original.isNotEmpty) original,
  ...patterns,
].join('`');

void applyProxyPolicy(
  Map<String, dynamic> config, {
  required ProxyNameFilter filter,
  required Map<String, Set<String>> removedByGroup,
  required Set<String> reservedNames,
}) {
  if (filter.keywords.isEmpty && removedByGroup.isEmpty) return;
  final proxies = config['proxies'];
  final groups = config['proxy-groups'];
  final rawGroups = groups is List ? groups.whereType<Map>().toList() : <Map>[];
  final protected = {
    ...reservedNames,
    for (final group in rawGroups)
      if (group['name'] case final String name) name,
  };
  final keywords = filter.keywords.map(_regexLiteral).join('|');
  final builtins = protected.toList();
  final String? keywordPattern = keywords.isEmpty
      ? null
      : '(?i)\\A(?!(?:${builtins.map(_regexLiteral).join('|')})\\z)[\\s\\S]*(?:$keywords)';
  if (keywordPattern != null) {
    if (config['proxy-providers'] case final Map providers) {
      config['proxy-providers'] = {
        for (final entry in providers.entries)
          entry.key: switch (entry.value) {
            final Map provider => {
              ...provider,
              'mg-exclude-final-names': _exclusions(
                provider['mg-exclude-final-names'],
                [keywordPattern],
              ),
            },
            final value => value,
          },
      };
    }
    if (proxies is List) {
      config['proxies'] = [
        for (final node in proxies)
          if (node case {
            'name': final String name,
          } when !protected.contains(name) && filter.matches(name))
            {'name': name, 'type': 'reject'}
          else
            node,
      ];
    }
  }
  if (!rawGroups.any((group) => group['name'] == 'GLOBAL')) {
    final exact = _exactExclusion(
      removedByGroup['GLOBAL'] ?? const {},
      protected,
    );
    if (keywordPattern != null || exact != null) {
      config['mg-global-exclude-filter'] = _exclusions(
        config['mg-global-exclude-filter'],
        [?keywordPattern, ?exact],
      );
    }
  }
  if (rawGroups.isEmpty) return;
  config['proxy-groups'] = [
    for (final group in rawGroups)
      _policyGroup(
        group,
        removedByGroup[group['name']] ?? const {},
        keywordPattern,
        filter,
        protected,
      ),
  ];
}

Map _policyGroup(
  Map group,
  Set<String> removed,
  String? pattern,
  ProxyNameFilter filter,
  Set<String> protected,
) {
  if (removed.isEmpty && pattern == null) return group;
  final exact = _exactExclusion(removed, protected);
  if (exact == null && pattern == null) return group;
  final fallback = group['empty-fallback'];
  return {
    ...group,
    'exclude-filter': _exclusions(group['exclude-filter'], [?pattern, ?exact]),
    if (fallback == null ||
        (fallback is String &&
            !protected.contains(fallback) &&
            (removed.contains(fallback) || filter.matches(fallback))))
      'empty-fallback': 'REJECT',
  };
}

String? _exactExclusion(Set<String> removed, Set<String> protected) {
  final names = removed
      .where((name) => !protected.contains(name))
      .map(_regexLiteral)
      .join('|');
  return names.isEmpty ? null : '\\A(?:$names)\\z';
}
