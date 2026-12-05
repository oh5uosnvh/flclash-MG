import 'package:fl_clash/common/managed_region_data.dart';
import 'package:fl_clash/common/managed_template_defaults.dart';
import 'package:fl_clash/common/yaml_writer.dart';
import 'package:yaml/yaml.dart';

export 'package:fl_clash/common/managed_region_data.dart'
    show
        defaultManagedProfileRegionAliasesYaml,
        defaultManagedProfileRegionFlagsYaml,
        defaultManagedProfileRegionSortOrderYaml;
export 'package:fl_clash/common/managed_template_defaults.dart'
    show defaultManagedProfileTemplateYaml;

typedef ManagedProfileConfig = Map<String, Object?>;

Map<String, int> managedRegionRanks(String text) {
  final order = _strings(_load(text, 'region sort order'), 'region sort order');
  final ranks = <String, int>{};
  for (final region in order) {
    if (ranks.containsKey(region)) {
      throw const FormatException('Sort order must list distinct regions.');
    }
    ranks[region] = ranks.length;
  }
  return ranks;
}

final class ManagedProfileSettings {
  const ManagedProfileSettings({
    this.templateYaml = defaultManagedProfileTemplateYaml,
    this.regionAliasesYaml = defaultManagedProfileRegionAliasesYaml,
    this.regionFlagsYaml = defaultManagedProfileRegionFlagsYaml,
    this.regionSortOrderYaml = defaultManagedProfileRegionSortOrderYaml,
    this.sortRegions = true,
  });

  final String templateYaml;
  final String regionAliasesYaml;
  final String regionFlagsYaml;
  final String regionSortOrderYaml;
  final bool sortRegions;

  void validate() => _ManagedSettings.parse(this);
}

ManagedProfileConfig parseManagedProfileYaml(String text) =>
    _readMap(text, 'profile');

String encodeManagedProfileYaml(ManagedProfileConfig config) =>
    writeYaml(config);

/// Uses the template for a new profile. Existing profiles retain their config.
ManagedProfileConfig appendManagedProfile({
  ManagedProfileConfig? current,
  required Iterable<Map<String, Object?>> proxies,
  ManagedProfileSettings settings = const ManagedProfileSettings(),
}) => _build(current, proxies, _ManagedSettings.parse(settings));

/// The largest set of saved proxy definitions that may be removed together.
Set<String> managedRemovableProxyNames(ManagedProfileConfig config) {
  final proxies = {
    for (final proxy in _maps(config, 'proxies')) _name(proxy): proxy,
  };
  if (proxies.isEmpty) return const {};
  final groups = _maps(config, 'proxy-groups');
  final protected = {
    ..._builtins,
    for (final name in proxies.keys)
      if (_isInformationName(name)) name,
    for (final group in groups) _name(group),
    ..._externalProxyReferences(config, groups),
  };
  final pending = protected.where(proxies.containsKey).toList();
  while (pending.isNotEmpty) {
    if (proxies[pending.removeLast()]?['dialer-proxy'] case final String dialer
        when protected.add(dialer) && proxies.containsKey(dialer)) {
      pending.add(dialer);
    }
  }
  return Set.unmodifiable(
    proxies.keys.where((name) => !protected.contains(name)),
  );
}

/// Removes exact saved names. Throws [FormatException] for a required proxy.
ManagedProfileConfig removeManagedProfileProxies({
  required ManagedProfileConfig current,
  required Iterable<String> names,
}) => _remove(current, names.toSet());

String buildManagedProfileYaml({
  Iterable<Map<String, Object?>> proxies = const [],
  ManagedProfileSettings settings = const ManagedProfileSettings(),
  String? previousYaml,
  Iterable<String> removeNames = const [],
}) {
  final current = previousYaml == null
      ? null
      : removeManagedProfileProxies(
          current: parseManagedProfileYaml(previousYaml),
          names: removeNames,
        );
  return encodeManagedProfileYaml(
    appendManagedProfile(
      current: current,
      proxies: proxies,
      settings: settings,
    ),
  );
}

const _builtins = {
  'DIRECT',
  'REJECT',
  'REJECT-DROP',
  'REJECT-NO-DROP',
  'REJECT-TINYGIF',
  'REJECT-IMG',
  'REJECT-DICT',
  'REJECT-ARRAY',
  'REJECT-200',
  'REJECT-VIDEO',
  'PASS',
  'PASS-RULE',
  'COMPATIBLE',
  'GLOBAL',
};

const _namedGroups = {
  '🚀 节点选择',
  '📲 Telegram',
  '📺 YouTube',
  '🇬 谷歌服务',
  '🐦 Twitter',
  '📘 Facebook',
  '📸 Instagram',
  '🎵 TikTok',
  '🎥 Netflix',
  '🤖 OpenAI',
  '🍎 苹果服务',
  'Ⓜ️ 微软服务',
  '🌍 国外媒体',
  '🐟 漏网之鱼',
};

const _fallback = 'REJECT';
const _defaultGroup = '🚀 节点选择';
const _unknown = '未知';
const _sharedRegionAliases = {
  '圣何塞': {'美国', '哥斯达黎加'},
  '伦敦': {'英国', '加拿大'},
  '林堡': {'荷兰', '比利时'},
  '哈密尔顿': {'加拿大', '新西兰'},
  '纽卡斯尔': {'澳大利亚', '南非'},
  '圣多明各': {'厄瓜多尔', '多米尼加'},
  '金斯敦': {'圣文森特', '牙买加'},
};
final _flagPattern = RegExp(r'[\u{1F1E6}-\u{1F1FF}]{2}', unicode: true);
final _existingFlag = RegExp(
  r'[\u{1F1E6}-\u{1F1FF}]{2}|[\u{1F38C}\u{1F3C1}\u{1F3F3}\u{1F3F4}\u{1F6A9}]',
  unicode: true,
);
final _countryFlag = RegExp(r'^[\u{1F1E6}-\u{1F1FF}]{2}$', unicode: true);
final _word = RegExp(r'\p{L}+', unicode: true);
final _ideographs = RegExp(r'[\u3400-\u9FFF]', unicode: true);
final _digit = RegExp(r'[0-9]');
final _numericSuffix = RegExp(r'^[0-9]+$');
final _regionNumber = RegExp(r'^(.+?)[\s_/#-]*([0-9]+)$');
final _infoTitle = RegExp(
  r'\d+(?:\.\d+)?\s*[kmgt]i?b\b|\d{4}[-/年]\d{1,2}[-/月]\d{1,2}|'
  r'剩余流量|总流量|已用流量|可用流量|已用|到期|过期|重置|有效期|距离|剩余时间|'
  r'官网|网站|网址|套餐|账户|公告|客服|'
  r'\b(?:bandwidth|quota|used|(?:remaining|total|used)\s+(?:traffic|data)|'
  r'(?:traffic|data)\s+remaining|expir(?:es?|ed|y|ation)|reset|'
  r'official\s+site|website)\b|https?://\S+|\bwww\.[a-z0-9]',
  caseSensitive: false,
);
final _siteTitle = RegExp(
  r'^[^\p{L}\p{N}]*(?:\d+-[^\p{L}\p{N}]*)?'
  r'(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+'
  r'(?:com|top|net|org|io|xyz|cn|app|site|online|vip|cc|me|invalid)'
  r'(?::\d+)?(?:[/?#]\S*)?$',
  caseSensitive: false,
  unicode: true,
);

bool _isInformationName(String name) =>
    _infoTitle.hasMatch(name) ||
    _siteTitle.hasMatch(name.replaceAll(_flagPattern, '').trim());

ManagedProfileConfig _readMap(String text, String field) =>
    _map(_load(text, field), field);

Object? _load(String text, String field) {
  try {
    return loadYaml(text);
  } on YamlException catch (error) {
    final location = error.span?.start;
    final line = location == null ? '' : ' at line ${location.line + 1}';
    throw FormatException('Invalid YAML in $field$line.');
  }
}

ManagedProfileConfig _map(Object? value, String field) {
  if (value is! Map) throw FormatException('$field must be a mapping.');
  final result = <String, Object?>{};
  final merge = value['<<'];
  for (final MapEntry(:key, :value) in value.entries) {
    if (key is! String) {
      throw FormatException('$field must have string keys.');
    }
    if (key != '<<') result[key] = value;
  }
  if (merge != null) {
    for (final base in merge is List ? merge : [merge]) {
      for (final MapEntry(:key, :value) in _map(base, field).entries) {
        result.putIfAbsent(key, () => value);
      }
    }
  }
  return result;
}

List<Object?> _list(Object? value, String field) {
  if (value is List) return List<Object?>.of(value);
  throw FormatException('$field must be a list.');
}

String _text(Object? value, String field) {
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException('$field must be a non-empty string.');
}

List<String> _strings(Object? value, String field) => [
  for (final item in _list(value, field)) _text(item, field),
];

List<ManagedProfileConfig> _maps(ManagedProfileConfig config, String field) => [
  if (config[field] != null)
    for (final item in _list(config[field], field)) _map(item, field),
];

String _name(ManagedProfileConfig entry) => _text(entry['name'], 'name');

String _words(String text) =>
    _word.allMatches(text.toLowerCase()).map((match) => match[0]).join(' ');

final class ManagedRegionMapping {
  ManagedRegionMapping._(this._aliases, this._flags);

  static final defaults = ManagedRegionMapping.parse();

  final Map<String, String> _aliases;
  final Map<String, String> _flags;

  factory ManagedRegionMapping.parse({
    String regionAliasesYaml = defaultManagedProfileRegionAliasesYaml,
    String regionFlagsYaml = defaultManagedProfileRegionFlagsYaml,
  }) {
    final regions = _readMap(regionAliasesYaml, 'region aliases');
    final aliases = <String, String>{};
    for (final MapEntry(key: region, :value) in regions.entries) {
      final entries = _strings(value, 'region aliases');
      if (region.isEmpty || region.trim() != region || region == _unknown) {
        throw const FormatException('Invalid canonical region name.');
      }
      for (final alias in [region, ...entries]) {
        final key = _words(alias);
        if (key.isEmpty) {
          throw const FormatException('Region aliases must contain letters.');
        }
        final existing = aliases.putIfAbsent(key, () => region);
        final shared = _sharedRegionAliases[key];
        if (existing != region &&
            !(shared != null &&
                shared.contains(existing) &&
                shared.contains(region))) {
          throw const FormatException(
            'A region alias maps to multiple regions.',
          );
        }
      }
    }
    final flags = <String, String>{};
    final usedFlags = <String>{};
    for (final MapEntry(key: region, :value) in _readMap(
      regionFlagsYaml,
      'region flags',
    ).entries) {
      if (value is! String ||
          !(_countryFlag.hasMatch(value) ||
              region == _unknown && value == '🌐') ||
          !usedFlags.add(value)) {
        throw const FormatException('Region flags must be unique flag emoji.');
      }
      // Settings are edited separately. A region can be added or removed
      // without requiring simultaneous changes to the other documents.
      if (regions.containsKey(region)) {
        flags[region] = value;
      }
    }
    return ManagedRegionMapping._(aliases, flags);
  }

  String addMissingFlag(String name) {
    if (_existingFlag.hasMatch(name)) return name;
    final flag = _flags[regionOf(name)];
    return flag == null ? name : '$flag $name';
  }

  String? regionOf(String name) {
    if (_isInformationName(name)) return null;
    final words = _words(name);
    final exact = _aliases[words];
    if (exact != null) return exact;
    final padded = ' $words ';
    String? best;
    var length = 0;
    for (final MapEntry(key: alias, value: region) in _aliases.entries) {
      if (alias.length <= length) continue;
      final matches = _ideographs.hasMatch(alias)
          ? words.contains(alias)
          : padded.contains(' $alias ');
      if (matches) {
        best = region;
        length = alias.length;
      }
    }
    if (best != null) return best;
    for (final Match flag in _flagPattern.allMatches(name)) {
      for (final MapEntry(key: region, value: emoji) in _flags.entries) {
        if (emoji == flag[0]) return region;
      }
    }
    return null;
  }

  String displayName(String original, String? region) {
    if (region == null) return original;
    final core = original.replaceAll(_flagPattern, '').trim();
    final only =
        core.isEmpty ||
        _aliases[_words(core)] == region && !_digit.hasMatch(core);
    final numbered = _regionNumber.firstMatch(core);
    final String label;
    if (only) {
      label = region;
    } else if (numbered != null && _aliases[_words(numbered[1]!)] == region) {
      label = '$region ${numbered[2]!.padLeft(2, '0')}';
    } else {
      label = core;
    }
    final flag = _flags[region];
    if (flag == null) return label;
    final isCanonical =
        only || numbered != null && _aliases[_words(numbered[1]!)] == region;
    return isCanonical ? '$flag$label' : '$flag $label';
  }
}

final class _ManagedSettings {
  _ManagedSettings(this.template, this.mapping, this.ranks);

  final ManagedProfileConfig template;
  final ManagedRegionMapping mapping;
  final Map<String, int> ranks;

  factory _ManagedSettings.parse(ManagedProfileSettings settings) {
    final template = _readMap(settings.templateYaml, 'template');
    _validateTemplate(template);
    final mapping = ManagedRegionMapping.parse(
      regionAliasesYaml: settings.regionAliasesYaml,
      regionFlagsYaml: settings.regionFlagsYaml,
    );
    final ranks = managedRegionRanks(settings.regionSortOrderYaml);
    return _ManagedSettings(
      template,
      mapping,
      settings.sortRegions ? ranks : const {},
    );
  }

  int rank(String region) => ranks[region] ?? ranks.length;
}

void _validateTemplate(ManagedProfileConfig config) {
  final groups = _maps(config, 'proxy-groups');
  _groupNames(groups);
  for (final group in groups) {
    _text(group['type'], 'proxy group type');
    _members(group);
    _providerMembers(group);
    _GroupFilter(group);
  }
  final proxyNames = <String>{};
  for (final proxy in _maps(config, 'proxies')) {
    if (!proxyNames.add(_name(proxy))) {
      throw const FormatException('Template proxy names must be unique.');
    }
    _text(proxy['type'], 'proxy type');
  }
  _rules(config);
}

Set<String> _groupNames(List<ManagedProfileConfig> groups) {
  final names = <String>{};
  for (final group in groups) {
    final name = _name(group);
    if (_builtins.contains(name) || !names.add(name)) {
      throw const FormatException(
        'Proxy group names must be unique and non-reserved.',
      );
    }
  }
  return names;
}

List<String> _members(ManagedProfileConfig group) => group['proxies'] != null
    ? _strings(group['proxies'], 'group proxies')
    : const [];

List<String> _providerMembers(ManagedProfileConfig group) =>
    group.containsKey('use')
    ? _strings(group['use'], 'group providers')
    : const [];

final class _Node {
  _Node(this.proxy, _ManagedSettings settings, {required bool retained})
    : raw = _name(proxy),
      region = settings.mapping.regionOf(_name(proxy)) {
    name = retained ? raw : settings.mapping.displayName(raw, region);
  }

  final ManagedProfileConfig proxy;
  final String raw;
  final String? region;
  late String name;
}

ManagedProfileConfig _build(
  ManagedProfileConfig? current,
  Iterable<ManagedProfileConfig> incoming,
  _ManagedSettings settings,
) {
  final config = current ?? settings.template;
  final groups = _maps(config, 'proxy-groups');
  if (groups.isEmpty) groups.add({'name': _defaultGroup, 'type': 'select'});
  final groupNames = _groupNames(groups);
  final taken = {..._builtins, ...groupNames};
  final previous = [
    for (final proxy in _maps(config, 'proxies'))
      _Node(proxy, settings, retained: true),
  ];
  for (final node in previous) {
    if (!taken.add(node.name)) {
      throw const FormatException(
        'Existing proxy names must be unique and non-reserved.',
      );
    }
  }
  final added = [
    for (final proxy in incoming) _Node({...proxy}, settings, retained: false),
  ];
  final byRaw = <String, List<_Node>>{};
  for (final node in added) {
    (byRaw[node.raw] ??= []).add(node);
  }

  // External policies and explicit group members can name an imported proxy.
  final pinned = <_Node>{};
  for (final name in {
    ..._policyReferences(config, groups),
    for (final node in previous)
      if (node.proxy['dialer-proxy'] case final String dialer) dialer,
    for (final group in groups) ..._members(group),
  }) {
    if (taken.contains(name)) continue;
    final targets = byRaw[name];
    if (targets == null) continue;
    if (targets.length != 1) {
      throw const FormatException(
        'A template reference matches multiple incoming proxies.',
      );
    }
    final target = targets.single;
    target.name = name;
    pinned.add(target);
    taken.add(name);
  }

  final numberedRegions = <String>{};
  for (final node in previous) {
    final region = node.region;
    if (region == null) continue;
    final base = settings.mapping.displayName(region, region);
    if (node.name.startsWith('$base ') &&
        _numericSuffix.hasMatch(node.name.substring(base.length + 1))) {
      numberedRegions.add(base);
    }
  }
  final counts = <String, int>{};
  for (final node in added) {
    if (!pinned.contains(node)) {
      counts.update(node.name, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  final reserved = {...counts.keys, ...byRaw.keys, ...taken};
  final nextNumbers = <String, int>{};
  for (final node in added) {
    if (pinned.contains(node)) continue;
    final base = node.name;
    if (counts[base] == 1 &&
        !taken.contains(base) &&
        !numberedRegions.contains(base)) {
      taken.add(base);
      continue;
    }
    final region = node.region;
    final regionBase = region == null
        ? null
        : settings.mapping.displayName(region, region);
    final flag = _flagPattern.matchAsPrefix(base);
    final prefixEnd = flag == null ? 0 : flag.end;
    final core = base.substring(prefixEnd).trimLeft();
    final prefix = flag == null ? '' : '${flag[0]} ';
    var number = nextNumbers[base] ?? 1;
    do {
      node.name = base == regionBase
          ? '$base ${number.toString().padLeft(2, '0')}'
          : '$prefix$number-$core';
      number++;
    } while (reserved.contains(node.name) || taken.contains(node.name));
    nextNumbers[base] = number;
    taken.add(node.name);
  }

  final oldNames = {
    ..._builtins,
    ...groupNames,
    for (final node in previous) node.raw,
  };
  final nodes = [...previous, ...added];
  final regionSlots = [
    for (final (index, node) in nodes.indexed)
      if (settings.ranks.isNotEmpty && node.region != null) index,
  ];
  final sortedSlots = [...regionSlots]
    ..sort((left, right) {
      final rank = settings
          .rank(nodes[left].region!)
          .compareTo(settings.rank(nodes[right].region!));
      return rank == 0 ? left.compareTo(right) : rank;
    });
  final sortedNodes = [for (final index in sortedSlots) nodes[index]];
  for (final (index, slot) in regionSlots.indexed) {
    nodes[slot] = sortedNodes[index];
  }
  final retained = previous.toSet();
  final proxies = [
    for (final node in nodes)
      _emitProxy(node, oldNames, byRaw, retained: retained.contains(node)),
  ];
  return {
    ...config,
    'proxies': proxies,
    'proxy-groups': _inject(groups, proxies, _hasProviderDefinitions(config)),
  };
}

ManagedProfileConfig _emitProxy(
  _Node node,
  Set<String> oldNames,
  Map<String, List<_Node>> byRaw, {
  required bool retained,
}) {
  final proxy = {...node.proxy, 'name': node.name};
  final reference = proxy['dialer-proxy'];
  if (reference is! String) return proxy;
  final matches = byRaw[reference];
  if (matches == null || retained) {
    return proxy;
  }
  if (matches.length != 1 || oldNames.contains(reference)) {
    throw const FormatException(
      'An incoming dialer-proxy reference is ambiguous.',
    );
  }
  proxy['dialer-proxy'] = matches.single.name;
  return proxy;
}

final class _GroupFilter {
  _GroupFilter(ManagedProfileConfig group)
    : include = _pattern(group, 'filter'),
      exclude = _pattern(group, 'exclude-filter'),
      excludedTypes = _excludedTypes(group) {
    for (final key in [
      'include-all',
      'include-all-proxies',
      'include-all-providers',
    ]) {
      if (group.containsKey(key) && group[key] is! bool) {
        throw FormatException('$key must be a boolean.');
      }
    }
  }

  final List<RegExp> include;
  final List<RegExp> exclude;
  final Set<String> excludedTypes;

  static List<RegExp> _pattern(ManagedProfileConfig group, String key) {
    final value = group[key];
    if (!group.containsKey(key) || value == '') return const [];
    try {
      return [
        for (final part in _text(value, key).split('`'))
          if (part.isNotEmpty) _compileFilter(part),
      ];
    } on FormatException {
      throw FormatException('Invalid proxy group $key.');
    }
  }

  static Set<String> _excludedTypes(ManagedProfileConfig group) {
    if (!group.containsKey('exclude-type') || group['exclude-type'] == '') {
      return {};
    }
    return _text(
      group['exclude-type'],
      'exclude-type',
    ).toLowerCase().split('|').map((type) => type.trim()).toSet();
  }

  bool matches(ManagedProfileConfig proxy) {
    final name = _name(proxy);
    final type = proxy['type'];
    return (include.isEmpty ||
            include.any((pattern) => pattern.hasMatch(name))) &&
        !exclude.any((pattern) => pattern.hasMatch(name)) &&
        !(type is String && excludedTypes.contains(type.toLowerCase()));
  }
}

bool _autoGroup(ManagedProfileConfig group) =>
    group['type'] != 'relay' &&
    (_namedGroups.contains(_name(group)) ||
        group['include-all'] == true ||
        group['include-all-proxies'] == true ||
        (group['filter'] != null && group['filter'] != '') ||
        (group['exclude-filter'] != null && group['exclude-filter'] != ''));

final _leadingFilterFlags = RegExp(r'^\(\?([ims]+)\)');

RegExp _compileFilter(String pattern) {
  final flags = _leadingFilterFlags.matchAsPrefix(pattern);
  return RegExp(
    flags == null ? pattern : '(?${flags[1]}:${pattern.substring(flags.end)})',
    unicode: true,
  );
}

bool _hasProviderDefinitions(ManagedProfileConfig config) {
  return config['proxy-providers'] is Map &&
      (config['proxy-providers'] as Map).isNotEmpty;
}

bool _nativeAuto(ManagedProfileConfig group) =>
    group['include-all'] == true || group['include-all-proxies'] == true;

bool _hasProviders(ManagedProfileConfig group, bool hasDefinitions) =>
    _providerMembers(group).isNotEmpty ||
    hasDefinitions &&
        (group['include-all'] == true ||
            group['include-all-providers'] == true);

List<ManagedProfileConfig> _inject(
  List<ManagedProfileConfig> groups,
  List<ManagedProfileConfig> proxies,
  bool hasProviders,
) {
  final select = groups.any(_autoGroup)
      ? -1
      : groups.indexWhere(
          (group) =>
              group['type'] == 'select' && !_hasProviders(group, hasProviders),
        );
  return [
    for (final (index, group) in groups.indexed)
      _injectGroup(
        group,
        proxies,
        hasProviders,
        automatic: index == select || _autoGroup(group),
      ),
  ];
}

ManagedProfileConfig _injectGroup(
  ManagedProfileConfig group,
  List<ManagedProfileConfig> proxies,
  bool hasProviders, {
  required bool automatic,
}) {
  if (group['type'] == 'relay') return group;
  final filter = _GroupFilter(group);
  // Concord expands include-all itself, and would append manual copies again.
  if (_nativeAuto(group)) return group;
  final explicit = _members(group);
  if (!automatic &&
      (explicit.isNotEmpty || _hasProviders(group, hasProviders))) {
    return group;
  }
  final generated = automatic
      ? [
          for (final proxy in proxies)
            if (filter.matches(proxy)) _name(proxy),
        ]
      : const <String>[];
  final fallback = _groupFallback(group);
  final hadGeneratedFallback =
      group['empty-fallback'] == fallback &&
      explicit.length == 1 &&
      explicit.single == fallback;
  // Reorder existing eligible nodes together with the fresh imports, while
  // retaining explicit policies and members outside the group's filter.
  final generatedNames = generated.toSet();
  final members = [
    for (final name in explicit)
      if (!generatedNames.contains(name) &&
          (!hadGeneratedFallback || generated.isEmpty))
        name,
    ...generated,
  ];
  return {
    ...group,
    if (generated.isEmpty &&
        explicit.isEmpty &&
        !_hasProviders(group, hasProviders)) ...{
      'empty-fallback': fallback,
      'proxies': [fallback],
    } else
      'proxies': members,
  };
}

String _groupFallback(ManagedProfileConfig group) {
  final fallback = group['empty-fallback'];
  return fallback is String && fallback.isNotEmpty ? fallback : _fallback;
}

List<String> _rules(ManagedProfileConfig config) => [
  if (config.containsKey('rules')) ..._strings(config['rules'], 'rules'),
  if (config.containsKey('sub-rules'))
    for (final rules in _map(config['sub-rules'], 'sub-rules').values)
      ..._strings(rules, 'sub-rules'),
];

final _quotedRulePolicy = RegExp(r'^[^,]+, *".*?" *,([^,]+)');

String? _rulePolicy(String rule) {
  final fields = rule.split(',').map((field) => field.trim()).toList();
  return switch (fields.first.toUpperCase()) {
    'SUB-RULE' => null,
    'MATCH' => fields.elementAtOrNull(1),
    'AND' ||
    'OR' ||
    'NOT' ||
    'DOMAIN-REGEX' ||
    'PROCESS-NAME-REGEX' ||
    'PROCESS-PATH-REGEX' => fields.length >= 3 ? fields.last : null,
    'URL-REGEX' || 'USER-AGENT' =>
      _quotedRulePolicy.firstMatch(rule)?[1]?.trim() ??
          fields.elementAtOrNull(2),
    _ => fields.elementAtOrNull(2),
  };
}

Iterable<String> _providerDialers(ManagedProfileConfig config) sync* {
  if (!config.containsKey('proxy-providers')) return;
  for (final entry in _map(
    config['proxy-providers'],
    'proxy-providers',
  ).values) {
    if (entry is Map) {
      if (entry['override'] case {'dialer-proxy': final String name}) {
        yield name;
      }
      if (entry['proxy'] case final String name) yield name;
    }
  }
}

Set<String> _policyReferences(
  ManagedProfileConfig config,
  List<ManagedProfileConfig> groups,
) => {
  for (final rule in _rules(config))
    if (_rulePolicy(rule) case final String policy) policy,
  ..._providerDialers(config),
  for (final group in groups)
    for (final key in ['default-selected', 'empty-fallback'])
      if (group[key] case final String policy) policy,
};

Set<String> _externalProxyReferences(
  ManagedProfileConfig config,
  List<ManagedProfileConfig> groups,
) => {
  ..._policyReferences(config, groups),
  for (final group in groups)
    if (group['type'] == 'relay') ..._members(group),
};

ManagedProfileConfig _remove(ManagedProfileConfig config, Set<String> names) {
  if (names.isEmpty) return {...config};
  final proxies = _maps(config, 'proxies');
  final removed = {
    for (final proxy in proxies)
      if (names.contains(_name(proxy))) _name(proxy),
  };
  if (removed.isEmpty) return {...config};
  final groups = _maps(config, 'proxy-groups');
  final kept = proxies
      .where((proxy) => !removed.contains(_name(proxy)))
      .toList();
  final required = {
    ..._externalProxyReferences(config, groups),
    for (final proxy in kept)
      if (proxy['dialer-proxy'] case final String dialer) dialer,
  };
  if (removed.any(required.contains)) {
    throw const FormatException(
      'A selected proxy is still referenced by a rule, group, or dialer.',
    );
  }
  final hasProviders = _hasProviderDefinitions(config);
  return {
    ...config,
    'proxies': kept,
    'proxy-groups': [
      for (final group in groups)
        if (_members(group).any(removed.contains) ||
            (_members(group).isEmpty &&
                _nativeAuto(group) &&
                !_hasProviders(group, hasProviders)))
          _removeMembers(group, removed, hasProviders)
        else
          group,
    ],
  };
}

ManagedProfileConfig _removeMembers(
  ManagedProfileConfig group,
  Set<String> removed,
  bool hasProviders,
) {
  final kept = _members(
    group,
  ).where((name) => !removed.contains(name)).toList();
  final needsFallback = kept.isEmpty && !_hasProviders(group, hasProviders);
  final automatic = _nativeAuto(group);
  final fallback = _groupFallback(group);
  return {
    ...group,
    if (needsFallback) 'empty-fallback': fallback,
    'proxies': needsFallback && !automatic ? [fallback] : kept,
  };
}
