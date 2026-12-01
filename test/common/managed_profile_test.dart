import 'package:fl_clash/common/managed_profile.dart';
import 'package:test/test.dart';

ManagedProfileConfig _proxy(String name, int id, [String type = 'ss']) => {
  'name': name,
  'type': type,
  'server': 'node-$id.invalid',
  'port': 443,
};

List<ManagedProfileConfig> _entries(ManagedProfileConfig config, String key) =>
    (config[key] as List)
        .map((item) => Map<String, Object?>.from(item as Map))
        .toList();

List<String> _names(ManagedProfileConfig config) => _entries(
  config,
  'proxies',
).map((proxy) => proxy['name']! as String).toList();

Map<Object?, Object?> _group(ManagedProfileConfig config, String name) =>
    _entries(
      config,
      'proxy-groups',
    ).singleWhere((group) => group['name'] == name);

void main() {
  test('adds a mapped flag without changing any of the original name', () {
    final mapping = ManagedRegionMapping.defaults;
    for (final (name, expected) in const [
      ('HK-01', '🇭🇰 HK-01'),
      ('东京 02', '🇯🇵 东京 02'),
      ('  HK-03  ', '🇭🇰   HK-03  '),
      ('HK 🇺🇸 backup', 'HK 🇺🇸 backup'),
      ('HK 🏳️‍🌈', 'HK 🏳️‍🌈'),
      ('HK 🏴󠁧󠁢󠁳󠁣󠁴󠁿', 'HK 🏴󠁧󠁢󠁳󠁣󠁴󠁿'),
      ('HK 剩余流量', 'HK 剩余流量'),
      ('hk.example.com', 'hk.example.com'),
      ('Unmapped-77', 'Unmapped-77'),
    ]) {
      expect(mapping.addMissingFlag(name), expected);
      expect(mapping.addMissingFlag(expected), expected);
    }
  });

  test('honors custom aliases and leaves entries with no flag alone', () {
    final mapping = ManagedRegionMapping.parse(
      regionAliasesYaml: '{West: [edgewest], East: [edgeeast]}',
      regionFlagsYaml: '{West: 🇫🇷, 未知: 🌐}',
    );
    expect(mapping.addMissingFlag('edgewest-01'), '🇫🇷 edgewest-01');
    expect(mapping.addMissingFlag('edgeeast-01'), 'edgeeast-01');
  });

  test('defaults validate and produce a usable empty profile', () {
    const ManagedProfileSettings().validate();
    final text = buildManagedProfileYaml();
    final original = parseManagedProfileYaml(defaultManagedProfileTemplateYaml);
    final config = parseManagedProfileYaml(text);
    expect(config['proxies'], isEmpty);
    expect(_entries(config, 'proxy-groups'), hasLength(16));
    expect(config['rules'], original['rules']);
    expect((config['rules'] as List).last, 'MATCH,🐟 漏网之鱼');
    expect(config['rule-providers'], original['rule-providers']);
    expect(config['rule-providers'], hasLength(20));
    expect(config['dns'], original['dns']);
    expect(_group(config, '🚀 节点选择'), containsPair('empty-fallback', 'REJECT'));
    expect(_group(config, '🚀 节点选择')['proxies'], ['REJECT']);
    expect(_group(config, '📲 Telegram')['proxies'], ['🚀 节点选择']);
    expect(_group(config, '🎯 全球直连')['proxies'], ['DIRECT']);
  });

  test('validates all four YAML settings with field errors', () {
    for (final settings in [
      const ManagedProfileSettings(templateYaml: 'proxy-groups: [oops]'),
      const ManagedProfileSettings(
        templateYaml: '''
proxy-groups: [{name: Foo, type: select, filter: '['}]
''',
      ),
      const ManagedProfileSettings(templateYaml: 'rules: [true]'),
      const ManagedProfileSettings(regionAliasesYaml: '香港: HK'),
      const ManagedProfileSettings(regionAliasesYaml: '{香港: [HK], 韩国: [hk]}'),
      const ManagedProfileSettings(regionFlagsYaml: '香港: HK'),
      const ManagedProfileSettings(regionFlagsYaml: '{A: 🇭🇰, B: 🇭🇰}'),
      const ManagedProfileSettings(regionSortOrderYaml: '[香港, 香港]'),
    ]) {
      expect(settings.validate, throwsFormatException);
    }
  });

  test('keeps the full source data and source sort order', () {
    final aliases = parseManagedProfileYaml(
      defaultManagedProfileRegionAliasesYaml,
    );
    final flags = parseManagedProfileYaml(defaultManagedProfileRegionFlagsYaml);
    expect(aliases, hasLength(197));
    expect(aliases.values.expand((value) => value as List), hasLength(1776));
    expect(flags, hasLength(198));
    expect(flags.keys.toSet(), {...aliases.keys, '未知'});
    expect(flags['未知'], '🌐');
    expect(aliases['匈牙利'], ['匈牙利', 'HU', 'HUN', 'Hungary', '布达佩斯', 'Budapest']);
    expect(
      defaultManagedProfileRegionSortOrderYaml.trim().split('\n'),
      hasLength(36),
    );
    final config = appendManagedProfile(
      proxies: [
        _proxy('🇭🇷', 1),
        _proxy('BUSINESS', 2),
        _proxy('氹仔07', 3),
        _proxy('SG', 4),
        _proxy('HK', 5),
      ],
    );
    expect(_names(config), [
      '🇭🇰香港',
      'BUSINESS',
      '🇸🇬新加坡',
      '🇭🇷克罗地亚',
      '🇲🇴澳门 07',
    ]);
  });

  test(
    'resolves shared aliases in source order and prefers longer matches',
    () {
      for (final (alias, name) in [
        ('圣何塞', '🇺🇸美国'),
        ('伦敦', '🇬🇧英国'),
        ('林堡', '🇳🇱荷兰'),
        ('哈密尔顿', '🇨🇦加拿大'),
        ('纽卡斯尔', '🇦🇺澳大利亚'),
        ('圣多明各', '🇪🇨厄瓜多尔'),
        ('金斯敦', '🇻🇨圣文森特'),
        ('巴布亚新几内亚03', '🇵🇬巴布亚新几内亚 03'),
        ('刚果(金)7', '🇨🇩刚果(金) 07'),
      ]) {
        expect(_names(appendManagedProfile(proxies: [_proxy(alias, 1)])), [
          name,
        ]);
      }
    },
  );

  test('ten same-region entries get consecutive local names', () {
    final config = appendManagedProfile(
      proxies: [for (var i = 1; i <= 10; i++) _proxy('香港', i)],
    );
    final names = [
      for (var i = 1; i <= 10; i++) '🇭🇰香港 ${i.toString().padLeft(2, '0')}',
    ];
    expect(_names(config), names);
    expect(_group(config, '🚀 节点选择')['proxies'], names);
  });

  test('region document can be changed independently of flags and sorting', () {
    const settings = ManagedProfileSettings(
      regionAliasesYaml: '{West: [Alfa]}',
    );
    expect(
      _names(
        appendManagedProfile(settings: settings, proxies: [_proxy('Alfa', 1)]),
      ),
      ['West'],
    );
  });
  test('normalizes aliases, uses text before flags, and sorts stably', () {
    final config = appendManagedProfile(
      proxies: [
        _proxy('BUSINESS', 1),
        _proxy('US West', 2),
        _proxy('🇯🇵HK', 3),
        _proxy('SG27', 4),
        _proxy('香港', 5),
        _proxy('🇯🇵', 6),
        _proxy('JP Osaka Premium', 7),
      ],
    );
    expect(_names(config), [
      'BUSINESS',
      '🇭🇰香港 01',
      '🇭🇰香港 02',
      '🇸🇬新加坡 27',
      '🇯🇵日本',
      '🇯🇵 JP Osaka Premium',
      '🇺🇸 US West',
    ]);
  });

  test('sorts region nodes globally through fixed information slots', () {
    const quota = '🇺🇸 香港 88.5 GB';
    const reset = 'SG 距离下次重置：3 天';
    const expiration = 'US 2030-04-22';
    const url = 'https://jp.example.invalid';
    const domain = '🇯🇵 jp.example.invalid';
    const site = 'US Official Site';
    final config = appendManagedProfile(
      proxies: [
        _proxy(quota, 1),
        _proxy('US West', 2),
        _proxy(reset, 3),
        _proxy('JP Osaka Premium', 4),
        _proxy(expiration, 5),
        _proxy('HK', 6),
        _proxy(url, 7),
        _proxy('SG', 8),
        _proxy(domain, 9),
        _proxy('BUSINESS', 10),
        _proxy('日本 softbank|勿跑大流量', 11),
        _proxy(site, 12),
      ],
    );
    final names = [
      quota,
      '🇭🇰香港',
      reset,
      '🇸🇬新加坡',
      expiration,
      '🇯🇵 JP Osaka Premium',
      url,
      '🇯🇵 日本 softbank|勿跑大流量',
      domain,
      'BUSINESS',
      '🇺🇸 US West',
      site,
    ];
    expect(_names(config), names);
    expect(_group(config, '🚀 节点选择')['proxies'], names);
  });

  test('custom aliases, flags and sort order replace defaults', () {
    const settings = ManagedProfileSettings(
      regionAliasesYaml: '{West: [Alfa], East: [Beta]}',
      regionFlagsYaml: '{West: 🇫🇷, East: 🇯🇵}',
      regionSortOrderYaml: '[East, 未知, West]',
    );
    final config = appendManagedProfile(
      settings: settings,
      proxies: [_proxy('Alfa', 1), _proxy('Beta', 2), _proxy('HK', 3)],
    );
    expect(_names(config), ['🇯🇵East', '🇫🇷West', 'HK']);
  });

  test('reserves raw, existing and built-in names when numbering', () {
    final config = appendManagedProfile(
      proxies: [
        _proxy('Edge', 1),
        _proxy('1-Edge', 2),
        _proxy('Edge', 3),
        _proxy('HK', 4),
        _proxy('HK 01', 5),
        _proxy('HK', 6),
        _proxy('DIRECT', 7),
        _proxy('🚀 节点选择', 8),
      ],
    );
    final names = [
      '2-Edge',
      '1-Edge',
      '3-Edge',
      '🇭🇰香港 02',
      '🇭🇰香港 01',
      '🇭🇰香港 03',
      '1-DIRECT',
      '1-🚀 节点选择',
    ];
    expect(_names(config), names);
    final current = parseManagedProfileYaml(encodeManagedProfileYaml(config));
    final appended = appendManagedProfile(
      current: current,
      proxies: [_proxy('Edge', 9), _proxy('Edge', 10), _proxy('HK', 11)],
    );
    expect(_names(appended), [...names, '4-Edge', '5-Edge', '🇭🇰香港 04']);
  });

  test('template injection preserves explicit members and provider config', () {
    const settings = ManagedProfileSettings(
      templateYaml: '''
proxy-providers:
  local: {type: file, path: ./test.yaml}
proxy-groups:
  - {name: 🚀 节点选择, type: select, proxies: [Other, DIRECT]}
  - {name: Other, type: select, proxies: [DIRECT]}
  - {name: Filtered, type: url-test, filter: '(?i)hk|香港', exclude-filter: Private, exclude-type: trojan}
  - {name: Everything, type: select, include-all: true, proxies: [Other]}
  - {name: File, type: select, use: [local]}
rules: ["AND,((DOMAIN,example.invalid),(NETWORK,TCP)),Other", "MATCH,🚀 节点选择"]
''',
    );
    final config = appendManagedProfile(
      settings: settings,
      proxies: [
        _proxy('HK', 1),
        _proxy('HK Private', 2),
        _proxy('HK Premium', 3, 'trojan'),
        _proxy('JPN', 4),
      ],
    );
    final names = _names(config);
    expect(_group(config, '🚀 节点选择')['proxies'], ['Other', 'DIRECT', ...names]);
    expect(_group(config, 'Other')['proxies'], ['DIRECT']);
    expect(_group(config, 'Filtered')['proxies'], ['🇭🇰香港']);
    expect(_group(config, 'Everything')['proxies'], ['Other']);
    expect(_group(config, 'Everything')['include-all'], isTrue);
    expect(_group(config, 'File')['use'], ['local']);
    expect(
      config['rules'],
      parseManagedProfileYaml(settings.templateYaml)['rules'],
    );
  });

  test('extends the default eligible selector on consecutive appends', () {
    const settings = ManagedProfileSettings(
      templateYaml: '''
proxy-groups:
  - {name: Choose, type: select, proxies: [DIRECT]}
  - {name: Static, type: select, proxies: [REJECT]}
rules: ["MATCH,Choose"]
''',
    );
    final first = appendManagedProfile(
      settings: settings,
      proxies: [_proxy('HK', 1)],
    );
    final second = appendManagedProfile(
      current: first,
      proxies: [_proxy('SG', 2)],
    );
    expect(_group(second, 'Choose')['proxies'], ['DIRECT', ..._names(second)]);
    expect(_group(second, 'Static')['proxies'], ['REJECT']);
    expect(second['rules'], ['MATCH,Choose']);
  });

  test('append keeps anchors and group order across a YAML round trip', () {
    const settings = ManagedProfileSettings(
      templateYaml: '''
proxy-groups:
  - {name: Choose, type: select, proxies: [DIRECT, Static]}
  - {name: Static, type: select, proxies: [DIRECT]}
rules: ["MATCH,Choose"]
''',
    );
    const quota = 'US 剩余流量';
    const unknown = 'BUSINESS';
    const site = '日本官网';
    final saved = buildManagedProfileYaml(
      settings: settings,
      proxies: [
        _proxy('US West', 1),
        _proxy(quota, 2),
        _proxy('JP', 3),
        _proxy(unknown, 4),
      ],
    );
    final config = parseManagedProfileYaml(
      buildManagedProfileYaml(
        previousYaml: saved,
        settings: settings,
        proxies: [
          _proxy(site, 5),
          _proxy('HK', 6),
          _proxy(quota, 7),
          _proxy('SG', 8),
        ],
      ),
    );
    final names = [
      '🇭🇰香港',
      quota,
      '🇸🇬新加坡',
      unknown,
      site,
      '🇯🇵日本',
      '1-$quota',
      '🇺🇸 US West',
    ];
    expect(_names(config), names);
    expect(_entries(config, 'proxy-groups').map((group) => group['name']), [
      'Choose',
      'Static',
    ]);
    expect(_group(config, 'Choose')['proxies'], ['DIRECT', 'Static', ...names]);
    expect(_group(config, 'Static')['proxies'], ['DIRECT']);
    expect(
      appendManagedProfile(current: config, proxies: [], settings: settings),
      config,
    );
  });

  test('round-trips MG fields and rewrites an unambiguous dialer', () {
    final mg = {
      ..._proxy('Worker', 1, 'oppa'),
      'dialer-proxy': 'HK',
      'oppa-opts': {
        'channels': [1, '01'],
        'enabled': true,
        'key': 'test-only',
      },
      'custom extension': {'data': 'line 1\nline 2'},
    };
    final parsed = parseManagedProfileYaml(
      buildManagedProfileYaml(proxies: [mg, _proxy('HK', 2)]),
    );
    final worker = _entries(parsed, 'proxies').first;
    expect(worker, {...mg, 'dialer-proxy': '🇭🇰香港'});
    expect(mg['dialer-proxy'], 'HK');
    expect(
      () =>
          appendManagedProfile(proxies: [mg, _proxy('HK', 2), _proxy('HK', 3)]),
      throwsFormatException,
    );
  });

  test('appending leaves saved encoded names and exact references intact', () {
    const legacy = '%F0%9F%87%AD%F0%9F%87%B0%20HK';
    final current = parseManagedProfileYaml('''
proxies:
  - {name: '$legacy', type: ss}
  - {name: Worker, type: ss, dialer-proxy: '$legacy'}
proxy-groups:
  - {name: Main, type: select, proxies: ['$legacy', Worker], default-selected: '$legacy'}
rules: ['MATCH,$legacy']
''');
    final config = appendManagedProfile(
      current: current,
      proxies: [_proxy('🇭🇰 HK', 1)],
    );
    expect(_names(config), unorderedEquals(['🇭🇰香港', legacy, 'Worker']));
    expect(_group(config, 'Main')['proxies'], unorderedEquals(_names(config)));
    expect(_group(config, 'Main')['default-selected'], legacy);
    final worker = _entries(
      config,
      'proxies',
    ).singleWhere((proxy) => proxy['name'] == 'Worker');
    expect(worker['dialer-proxy'], legacy);
    expect(config['rules'], current['rules']);
    expect(
      () => removeManagedProfileProxies(current: config, names: [legacy]),
      throwsFormatException,
    );
  });

  test('append pins names already used by explicit template references', () {
    const settings = ManagedProfileSettings(
      templateYaml: '''
proxy-groups: [{name: Main, type: select, proxies: [JP, DIRECT]}]
rules: ["DOMAIN,test.invalid,HK", "MATCH,Main"]
''',
    );
    final config = appendManagedProfile(
      settings: settings,
      proxies: [_proxy('HK', 1), _proxy('JP', 2)],
    );
    expect(_names(config), ['HK', 'JP']);
    expect(_group(config, 'Main')['proxies'], ['DIRECT', 'HK', 'JP']);
    expect(config['rules'], ['DOMAIN,test.invalid,HK', 'MATCH,Main']);
  });

  test(
    'removes ordinary group members and preserves survivors and other refs',
    () {
      final previous = parseManagedProfileYaml('''
proxies:
  - {name: A, type: ss}
  - {name: B, type: ss}
proxy-groups:
  - {name: Chain, type: select, proxies: [A, List, B]}
  - {name: List, type: select, proxies: [A], include-all-proxies: true, empty-fallback: REJECT}
  - {name: Empty, type: select, proxies: [A], empty-fallback: DIRECT}
rules: ["MATCH,Chain"]
''');
      final config = removeManagedProfileProxies(
        current: previous,
        names: ['A', 'missing'],
      );
      expect(_names(config), ['B']);
      expect(_group(config, 'Chain')['proxies'], ['List', 'B']);
      expect(_group(config, 'List')['proxies'], isEmpty);
      expect(_group(config, 'List')['empty-fallback'], 'REJECT');
      expect(_group(config, 'Empty')['proxies'], ['DIRECT']);
      expect(config['rules'], previous['rules']);
      expect(_names(previous), ['A', 'B']);
    },
  );

  test('rejects deletion of rule, relay, fallback, or dialer dependencies', () {
    final config = parseManagedProfileYaml('''
proxies:
  - {name: Entry, type: ss}
  - {name: RuleTarget, type: ss}
  - {name: SubTarget, type: ss}
  - {name: Hop, type: ss}
  - {name: Worker, type: ss, dialer-proxy: Entry}
  - {name: Fallback, type: ss}
  - {name: ProviderTarget, type: ss}
  - {name: QuotedTarget, type: ss}
proxy-groups:
  - {name: Relayed, type: relay, proxies: [Hop, DIRECT]}
  - {name: Main, type: select, proxies: [Worker], empty-fallback: Fallback}
proxy-providers:
  local: {type: file, override: {dialer-proxy: ProviderTarget}}
rules:
  - 'IP-CIDR,192.0.2.0/24,RuleTarget,no-resolve'
  - 'URL-REGEX,"example.invalid/a,b",QuotedTarget,no-resolve'
  - 'MATCH,Main'
sub-rules:
  nested: ["AND,((DOMAIN,x.invalid),(NETWORK,TCP)),SubTarget"]
''');
    for (final name in [
      'Entry',
      'RuleTarget',
      'SubTarget',
      'Hop',
      'Fallback',
      'ProviderTarget',
      'QuotedTarget',
    ]) {
      expect(
        () => removeManagedProfileProxies(current: config, names: [name]),
        throwsFormatException,
        reason: name,
      );
    }
    final result = removeManagedProfileProxies(
      current: config,
      names: ['Worker', 'Entry'],
    );
    expect(_names(result), isNot(contains('Entry')));
    expect(_names(result), isNot(contains('Worker')));
    expect(_group(result, 'Main')['proxies'], ['Fallback']);
  });
}
