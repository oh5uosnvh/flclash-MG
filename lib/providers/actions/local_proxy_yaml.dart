part of '../action.dart';

String _appendLocalProxies((String, List<ManagedProfileConfig>) input) {
  final (text, incoming) = input;
  final config = parseManagedProfileYaml(text);
  final editor = YamlEditor(text);
  const proxyPath = ['proxies'];
  final proxies = _localList(editor, config, proxyPath);
  final groups = _localList(editor, config, const ['proxy-groups']);
  final taken = {
    ...reservedCustomProxyNames,
    for (final entry in [...proxies, ...groups]) _localEntryName(entry),
  };
  final existing = taken.toSet();
  final names = <String, List<String>>{};
  final added = <ManagedProfileConfig>[];
  for (final node in incoming) {
    final original = node['name'] as String;
    final name = freeProxyName(original, taken);
    (names[original] ??= []).add(name);
    added.add({...node, 'name': name});
  }
  for (final node in added) {
    final targets = names[node['dialer-proxy']];
    if (targets == null) continue;
    if (targets.length != 1 || existing.contains(node['dialer-proxy'])) {
      throw const FormatException('An imported dialer-proxy is ambiguous.');
    }
    node['dialer-proxy'] = targets.single;
  }
  if (proxies.isEmpty) {
    editor.update(proxyPath, added);
  } else {
    editor.spliceList(proxyPath, proxies.length, 0, added);
  }

  // Keep the existing routing and make imports visible in a plain selector.
  final index = groups.indexWhere((entry) {
    final group = _localEffectiveMap(entry);
    return group['type'] == 'select' &&
        group['hidden'] != true &&
        group['include-all'] != true &&
        group['include-all-proxies'] != true &&
        (group['filter'] == null || group['filter'] == '') &&
        (group['exclude-filter'] == null || group['exclude-filter'] == '') &&
        (group['exclude-type'] == null || group['exclude-type'] == '') &&
        !(group.containsKey('proxies') &&
            !(entry as YamlMap).containsKey('proxies'));
  });
  if (index >= 0) {
    final group = groups[index] as YamlMap;
    final members = [for (final node in added) node['name']];
    final path = ['proxy-groups', index, 'proxies'];
    final previous = group['proxies'];
    if (previous is YamlList && previous.isNotEmpty) {
      editor.spliceList(path, previous.length, 0, members);
    } else {
      editor.update(path, members);
    }
  } else if (groups.isEmpty) {
    editor.update(
      const ['proxy-groups'],
      [
        {
          'name': freeProxyName('Proxies', taken),
          'type': 'select',
          'proxies': [
            for (final proxy in proxies) _localEntryName(proxy),
            for (final node in added) node['name'],
          ],
        },
      ],
    );
  }
  return editor.toString();
}

String _removeLocalProxies((String, Set<String>) input) {
  final (text, removed) = input;
  final config = parseManagedProfileYaml(text);
  final repaired = removeManagedProfileProxies(current: config, names: removed);
  final editor = YamlEditor(text);
  const proxyPath = ['proxies'];
  final proxies = _localList(editor, config, proxyPath);
  _dropLocalEntries(editor, proxyPath, [
    for (final entry in proxies) removed.contains(_localEntryName(entry)),
  ], const []);

  final groups = _localList(editor, config, const ['proxy-groups']);
  final repairedGroups = repaired['proxy-groups']! as List;
  for (final (index, entry) in groups.indexed) {
    final group = _localEffectiveMap(entry);
    final members = group['proxies'];
    if (members is! List || !members.any(removed.contains)) continue;
    if (!(entry as YamlMap).containsKey('proxies')) {
      throw const FormatException('Cannot edit inherited group members.');
    }
    final next = repairedGroups[index] as ManagedProfileConfig;
    _dropLocalEntries(
      editor,
      ['proxy-groups', index, 'proxies'],
      [for (final member in members) removed.contains(member)],
      next['proxies']! as List,
    );
    if (group['empty-fallback'] != next['empty-fallback']) {
      editor.update([
        'proxy-groups',
        index,
        'empty-fallback',
      ], next['empty-fallback']);
    }
  }
  return editor.toString();
}

void _dropLocalEntries(
  YamlEditor editor,
  List<Object> path,
  List<bool> remove,
  List<Object?> whenEmpty,
) {
  if (whenEmpty.isNotEmpty && remove.every((entry) => entry)) {
    editor.spliceList(path, 0, remove.length, whenEmpty);
    return;
  }
  for (var index = remove.length - 1; index >= 0; index--) {
    if (remove[index]) editor.remove([...path, index]);
  }
}

List<YamlNode> _localList(
  YamlEditor editor,
  ManagedProfileConfig config,
  List<String> path,
) {
  final value = editor.parseAt(path, orElse: () => wrapAsYamlNode(null));
  if (value is YamlList) return value.nodes;
  if (config[path.single] == null) return const [];
  throw const FormatException('Cannot edit an inherited proxy list.');
}

Object? _localField(Object? entry, String key) {
  if (entry is! Map) return null;
  if (entry.containsKey(key)) return entry[key];
  final merge = entry['<<'];
  for (final source in merge is List ? merge : [merge]) {
    final value = _localField(source, key);
    if (value != null) return value;
  }
  return null;
}

ManagedProfileConfig _localEffectiveMap(YamlNode entry) => {
  for (final key in [
    'type',
    'hidden',
    'include-all',
    'include-all-proxies',
    'filter',
    'exclude-filter',
    'exclude-type',
    'proxies',
    'empty-fallback',
  ])
    key: ?_localField(entry, key),
};

String _localEntryName(YamlNode entry) => _localField(entry, 'name')! as String;
