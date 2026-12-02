import 'dart:math';

import 'package:fl_clash/common/profile_grouping.dart';
import 'package:test/test.dart';

void main() {
  group('groupProfileOrder', () {
    const cases = <(String, List<String>, List<int>)>[
      ('empty input', [], []),
      ('single name', ['ikuuu'], [0]),
      (
        'moves positions 2 and 6 together without reordering other profiles',
        ['Aster', 'ikuuu', 'Birch', 'Cedar', 'Dahlia', 'ikuuu-backup.yaml'],
        [0, 1, 5, 2, 3, 4],
      ),
      (
        'interleaved groups are anchored at their first member',
        ['独狼', '薯条备份', '365', 'IKUUU', 'ikuuu-pro', '薯条', '365 copy'],
        [0, 1, 5, 2, 6, 3, 4],
      ),
      (
        'duplicate names remain different indices',
        ['ikuuu', '花云', 'ikuuu', '花云', 'ikuuu'],
        [0, 2, 4, 1, 3],
      ),
      (
        'handles fullwidth letters, digits, punctuation and spaces',
        ['　【ＩＫｕＵＵ】．ＹＭＬ　', '３６５－ＶＩＰ', 'ikuuu', '365'],
        [0, 2, 1, 3],
      ),
      (
        'case-folds accented Latin and preserves letter runs',
        ['ÉTOILE.yaml', 'Zèbre', 'étoile_01.YML'],
        [0, 2, 1],
      ),
      (
        'recognizes more than one extension and stacked extensions',
        ['ikuuu.yaml.TXT', '花云', 'IKUUU.json', 'ikuuu.conf', 'ikuuu.YmL'],
        [0, 2, 3, 4, 1],
      ),
      (
        'does not treat extensions or generic-only duplicates as evidence',
        ['.yaml', '花云', '.YML', 'yaml.yml', '配置文件', '365', '配置文件'],
        [0, 1, 2, 3, 4, 5, 6],
      ),
      (
        'matches known decorations attached at both ends',
        ['ClashIKUUU', '薯条', 'ikuuuSubscription', 'backupIKUUUProfile'],
        [0, 2, 3, 1],
      ),
      (
        'matches adjacent Chinese decorations without word separators',
        ['官方订阅花云', '365', '花云标准版', '私人配置文件', '备用花云备份'],
        [0, 2, 4, 1, 3],
      ),
      (
        'matches traditional decorations around an unchanged brand',
        ['訂閱薯条備份.yml', '365', '官方薯条標準版', '薯条'],
        [0, 2, 3, 1],
      ),
      (
        'finds delimited identifiers in the middle without a bare name',
        ['blue / ikuuu / compact', '花云', 'orange（ikuuu）spare'],
        [0, 2, 1],
      ),
      (
        'finds an observed Chinese identifier inside a longer Chinese run',
        ['银河花云木桥', '365', '花云.yaml', '春日花云收藏'],
        [0, 2, 3, 1],
      ),
      (
        'counts supplementary Han code points as one character each',
        ['𠮷云', '薯条', '周末𠮷云收藏', '𠮷', '365', '𠮷'],
        [0, 2, 1, 3, 4, 5],
      ),
      (
        'does not infer a provider from one letter, Han character or digit',
        ['A', '花', '7', 'A.yaml', '官方花', '7-copy', '😉', '🟣', '😉'],
        [0, 1, 2, 3, 4, 5, 6, 7, 8],
      ),
      (
        'accepts complete distinctive two-character identifiers',
        ['ZX', '365', 'zx-v2', 'A7', '88', 'a7 backup', '88-clash'],
        [0, 2, 1, 3, 5, 4, 6],
      ),
      (
        'strips attached and separated indexes, versions and dates',
        [
          '01ikuuu',
          '花云',
          'ikuuu02',
          'IKUUUv3',
          'v4ikuuu',
          'ikuuu2024-08-31',
          'ikuuu-20250530-v2.1',
          '06_ikuuu_2026年11月07日',
        ],
        [0, 2, 3, 4, 5, 6, 7, 1],
      ),
      (
        'keeps numeric providers when dates or short counters are present',
        ['365-01', '薯条', '02－３６５', '365-2026-03-12', '365-v3.4'],
        [0, 2, 3, 4, 1],
      ),
      (
        'keeps numeric providers next to recognized attached decorations',
        ['365VIP', '花云', '订阅365官方', 'Clash365', 'vip365', '365v2'],
        [0, 2, 3, 4, 5, 1],
      ),
      (
        'does not drop digits inside distinct alphanumeric identifiers',
        ['ABC365', '365', 'ABC366', 'ABC365 backup', '3650', '365 VIP'],
        [0, 3, 1, 5, 2, 4],
      ),
      (
        'does not group identical dates, years or common version tags',
        [
          '2025',
          '花云',
          '2025 copy',
          '2025-05-30',
          '20250530',
          '2025年5月30日',
          '2025-11',
          '365',
          '2025年11月',
          'v7.40',
          '薯条',
          'rev 7.40',
        ],
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
      ),
      (
        'ignores generic labels in Chinese and Latin',
        [
          'Aster Clash Verge Rev 官方订阅 2025',
          'Cedar sing-box default VPN 香港',
          '普罗 机场 专线 备用 节点',
          'Birch Clash Verge Rev 官方订阅 2025',
          'Dahlia sing‑box default VPN 香港',
          '玉龙 机场 专线 备用 节点',
        ],
        [0, 1, 2, 3, 4, 5],
      ),
      (
        'does not group profiles by common quota or connection speed',
        ['Aster 100GB', 'Cedar 2.5 Gbps', 'Birch 100 GB', 'Dahlia 2.5Gbps'],
        [0, 1, 2, 3],
      ),
      (
        'does not use a numeric provider as a bridge into a lexical group',
        ['365 ＋ 薯条', '365', '薯条', '365 VIP', '薯条备份'],
        [0, 1, 3, 2, 4],
      ),
      (
        'does not glue pieces across punctuation',
        ['i-kuuu', 'ikuuu', '花·云', '花云', '3-65', '365'],
        [0, 1, 2, 3, 4, 5],
      ),
      (
        'does not use arbitrary Latin partial words',
        ['Nordline', 'Amber', 'Nordlink', 'line', 'Northline', 'link'],
        [0, 1, 2, 3, 4, 5],
      ),
      (
        'does not join ordinary Chinese brands by a shared edge',
        ['花云', '薯条', '花云桥', '白花云', '淡花云树', '花云风车'],
        [0, 1, 2, 3, 4, 5],
      ),
      (
        'repeated longer Han identifiers outrank partial anchors',
        ['银河花云木桥', '365', '银河花云木桥备份', '花云', '花云备用'],
        [0, 2, 1, 3, 4],
      ),
      (
        'normalizes blank and punctuation-only input without grouping it',
        ['', 'ikuuu', ' ', '💫', '---', 'ikuuu backup', '', '.'],
        [0, 1, 5, 2, 3, 4, 6, 7],
      ),
      (
        'does not let a two-provider bridge swallow either group',
        ['ikuuu / 花云', '花云', 'ikuuu', '花云备用', 'ikuuu备份'],
        [0, 1, 3, 2, 4],
      ),
      (
        'keeps duplicate bridges together without merging their providers',
        ['花云 + ikuuu', '花云', 'ikuuu', 'ikuuu / 花云', '花云备用'],
        [0, 3, 1, 4, 2],
      ),
      (
        'rejects a Han run that contains two competing anchors',
        ['两个花云和薯条提供', '薯条', '花云', '薯条备份', '花云备用'],
        [0, 1, 3, 2, 4],
      ),
      (
        'does not let repeated context create a second cross-provider group',
        ['Orchid archive', 'Peony', 'Orchid', 'Peony archive', 'Orchid copy'],
        [0, 2, 4, 1, 3],
      ),
      (
        'does not merge an unanchored transitive chain',
        ['orchid peony', '365', 'peony iris', '花云', 'iris aster'],
        [0, 1, 2, 3, 4],
      ),
      (
        'supports multiword providers with identical occurrence sets',
        ['orchid peony', '365', 'orchid-peony v2', 'peony/orchid backup'],
        [0, 2, 3, 1],
      ),
    ];

    for (final (label, names, expected) in cases) {
      test(label, () => _expectOrder(names, expected));
    }

    test(
      'stable provider blocks agree with an independent shuffled oracle',
      () {
        const families = [
          ['ikuuu', 'ＩＫＵＵＵ', 'backupIKUUU', 'ikuuu-0301.yml', 'ikuuu02'],
          ['花云', '花云备用', '官方花云', '花云02.yaml', '银河花云木桥'],
          ['薯条', '订阅薯条', '薯条香港', '02 - 薯条', '薯条标准版'],
          ['365', '３６５', '365-07', 'vip365', '365-2026-06-05'],
          ['ZX', 'zx02.json', 'zx pro', '【ＺＸ】', '01zx'],
        ];
        final random = Random(0x36b);
        for (var round = 0; round < 180; round++) {
          final rows = <(String, int)>[
            for (var i = 0; i < families.length; i++)
              for (final name in families[i]) (name, i),
            ('ikuuu / 花云', -1),
            ('3650', -2),
            ('Nordline', -3),
            ('', -4),
            ('', -5),
            ('0365', -6),
            ('/ 薯条 / 3650', -7),
          ]..shuffle(random);
          final blocks = <int, List<int>>{};
          for (var i = 0; i < rows.length; i++) {
            (blocks[rows[i].$2] ??= []).add(i);
          }
          _expectOrder(
            [for (final (name, _) in rows) name],
            blocks.values.expand((block) => block).toList(),
            reason: 'shuffle $round: $rows',
          );
        }
      },
    );

    test('mixed names produce a deterministic, idempotent permutation', () {
      const pool = [
        '',
        ' ',
        '!!!',
        '🔥',
        '007',
        '7',
        '365',
        '365-04',
        '3650',
        'IKUUU',
        'ClashIKUUU',
        'ikuuu / 花云',
        '罗曼 ikuuu 小屋',
        '花云',
        '周末花云备份收藏',
        '月光花云剧院',
        '花云镜像',
        '花云星河',
        '薯条',
        '薯条2025年5月30日',
        'Ａ７',
        'a7备份',
        'café',
        'cafe\u0301',
        'provider',
        'Orchid Archive',
        'Peony Archive',
        'Peony',
        'Orchid',
        'Orchid / Peony',
        'peony orchid',
        'Orchid Aster',
        'Aster Birch',
        'default',
        '机场',
        'sing-box',
        'v2.5',
        '2025.06.02',
        '𠮷云',
      ];
      final random = Random(0xf10c);
      for (var round = 0; round < 300; round++) {
        final names = List.generate(
          random.nextInt(55),
          (_) => pool[random.nextInt(pool.length)],
        );
        final order = groupProfileOrder(names);
        final identity = List.generate(names.length, (i) => i);
        final reason = 'sample $round: $names';
        expect(order.toList()..sort(), identity, reason: reason);
        expect(groupProfileOrder(names), order, reason: reason);
        expect(
          groupProfileOrder(order.map((i) => names[i]).toList()),
          identity,
          reason: reason,
        );
        if (order.isNotEmpty) expect(order.first, 0, reason: reason);
      }
    });
  });
}

void _expectOrder(List<String> names, List<int> expected, {String? reason}) {
  final copy = List<String>.of(names);
  final order = groupProfileOrder(List<String>.unmodifiable(names));
  expect(order, expected, reason: reason);
  expect(names, copy, reason: reason);
  final reordered = [for (final i in order) names[i]];
  expect(
    groupProfileOrder(reordered),
    List.generate(names.length, (i) => i),
    reason: reason,
  );
}
