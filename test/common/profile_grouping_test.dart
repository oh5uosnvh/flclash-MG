import 'dart:math';

import 'package:fl_clash/common/profile_grouping.dart';
import 'package:test/test.dart';

void main() {
  const cases = <(String, List<String>, List<int>)>[
    ('empty input', [], []),
    ('single name', ['ikuuu'], [0]),
    (
      'places a block at its first slot and leaves other rows in order',
      ['Aster', 'ikuuu', 'Birch', 'Cedar', 'Dahlia', 'ikuuu-backup.yaml'],
      [0, 1, 5, 2, 3, 4],
    ),
    (
      'duplicate names remain different indices',
      ['ikuuu', '花云', 'ikuuu', '花云', 'ikuuu'],
      [0, 2, 4, 1, 3],
    ),
    (
      'finds common Chinese brands without needing a bare brand label',
      ['魔改·饿饭✘BB', '魔改·黑石', '饿饭CC云', '自建·黑石'],
      [0, 2, 1, 3],
    ),
    (
      'descriptor removal separates the Han runs rather than joining them',
      ['花魔改云', '无关', '花云', '花·云', '花VPN云', '花加速器云'],
      [0, 1, 2, 3, 4, 5],
    ),
    (
      'repeating adjacent descriptors never creates a brand',
      ['甲高速专线', '路人', '乙高速专线', '自建聚合直连', '检测直连'],
      [0, 1, 2, 3, 4],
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
      'treats a direct Han substring at any edge or middle as evidence',
      ['花云', '薯条', '花云桥', '白花云', '淡花云树', '花云风车'],
      [0, 2, 3, 4, 5, 1],
    ),
    (
      'more unclaimed owners take priority over token length',
      ['银河花云木桥', '365', '银河花云木桥备份', '花云', '花云备用'],
      [0, 2, 3, 4, 1],
    ),
    (
      'longer token wins an equal owner count before position matters',
      ['蓝猫·灰海豚', '蓝猫', '灰海豚'],
      [0, 2, 1],
    ),
    (
      'earlier token wins equal coverage and length; no transitive union',
      ['黑石·蓝猫', '蓝猫', '黑石', '蓝猫直连', '黑石机场'],
      [0, 2, 4, 1, 3],
    ),
    (
      'counts owners, not repeated occurrences within an owner',
      ['黑石黑石蓝猫', '黑石', '蓝猫备用', '蓝猫'],
      [0, 2, 3, 1],
    ),
    (
      'later anchors count only owners not claimed by earlier anchors',
      ['飞猪', '蓝猫黑石', '飞猪蓝猫', '黑石', '飞猪蓝猫节点', '蓝猫', '黑石机场'],
      [0, 2, 4, 1, 3, 6, 5],
    ),
    (
      'Chinese membership takes precedence over the English family',
      ['ikuuu', '花云', 'IKUUU 花云', 'iku-network'],
      [0, 3, 1, 2],
    ),
    (
      'counts supplementary Han code points as one character each',
      ['𠮷云', '薯条', '周末𠮷云收藏', '𠮷', '365', '𠮷'],
      [0, 2, 1, 3, 4, 5],
    ),
    (
      'eligible mixed-script exact names keep internal punctuation',
      ['易.X', '无关', '易X', '易.Ｘ', '易Y', '易ｘ'],
      [0, 3, 1, 2, 5, 4],
    ),
    (
      'NFKC, trim and lowercase recognize ligatures and mathematical letters',
      ['　𝓕ﬁ猫 A　', '中间', 'ＦＦＩ猫-B'],
      [0, 2, 1],
    ),
    (
      'accented decomposed and composed spellings share an English family',
      ['ÉTOILE.yaml.TXT', 'Zèbre', 'e\u0301toile_01.YML'],
      [0, 2, 1],
    ),
    (
      'requires two letters after descriptor removal even for exact names',
      [
        'A',
        '易vpn',
        '365',
        '机场',
        ' ',
        'A',
        '易VPN',
        '３６５',
        '机场',
        ' ',
        '🔥',
        '🔥',
      ],
      [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11],
    ),
    (
      'two Latin letters permit variants; a letter and a digit do not',
      ['ZX', '365', 'zx-v2', 'A7', '88', 'a7 backup', '88-clash'],
      [0, 2, 1, 3, 4, 5, 6],
    ),
    (
      'numeric providers and leading decorations are not independent keys',
      ['365-01', '薯条', '02－３６５', '365', '365 VIP', 'Clash365', '365'],
      [0, 1, 2, 3, 4, 5, 6],
    ),
    (
      'matches family suffixes once and squeezes repeated Latin letters',
      [
        'iKuuuVPN_first',
        'other',
        'ikucloud-very-long-backup',
        'ikuu网络',
        'ikuuu云',
      ],
      [0, 2, 3, 4, 1],
    ),
    (
      'a descriptor left inside a family excludes loose English matching',
      ['vpnBlue-v1', '隔开', 'vpnblue-v2', 'ikvpncloud-1', 'ikvpncloud-2'],
      [0, 1, 2, 3, 4],
    ),
    (
      'a difference of four compact characters passes and five fails',
      ['ab', '无关', 'ab12345', 'ab1234'],
      [0, 3, 1, 2],
    ),
    (
      'matches the shortest directly related anchor, never a prefix chain',
      ['ab1234', '无关', 'ab12345678', 'ab'],
      [0, 3, 1, 2],
    ),
    (
      'equal-length canonical candidates use the one seen first',
      ['ab1234-long', '无关', 'ab1234', 'ab1234-2', 'ab-1234', 'ab-extra'],
      [0, 2, 4, 3, 1, 5],
    ),
    (
      'changing that input order can change the chosen family',
      ['ab1234-long', '无关', 'ab-1234', 'ab1234-2', 'ab1234', 'ab-extra'],
      [0, 2, 4, 3, 5, 1],
    ),
    (
      'rescans all remaining rows against the chosen shortest anchor',
      ['abxy', '无关', 'abzw', 'ab'],
      [0, 2, 3, 1],
    ),
    (
      'does not mine English tokens from arbitrary positions or substrings',
      [
        'blue / ikuuu / compact',
        '花云',
        'orange（ikuuu）spare',
        'Nordline',
        'line',
      ],
      [0, 1, 2, 3, 4],
    ),
    (
      'a leading English family tolerates multiple or stacked extensions',
      ['ikuuu.yaml.TXT', '花云', 'IKUUU.json', 'ikuuu.conf', 'ikuuu.YmL'],
      [0, 2, 3, 4, 1],
    ),
    (
      'shared words after different English brands cannot bridge them',
      ['Orchid archive', 'Peony', 'Orchid', 'Peony archive', 'Orchid copy'],
      [0, 2, 4, 1, 3],
    ),
    (
      'keeps blank, emoji and punctuation-only names independent',
      ['', 'ikuuu', ' ', '💫', '---', 'ikuuu backup', '', '.', '💫'],
      [0, 1, 5, 2, 3, 4, 6, 7, 8],
    ),
    (
      'shared quota, speed and numeric fragments never link brands',
      ['Aster 100GB', 'Cedar 2.5 Gbps', 'Birch 100 GB', 'Dahlia 2.5Gbps'],
      [0, 1, 2, 3],
    ),
    (
      'stacks numbered families then exact keys, not numeric sort order',
      [
        '星河A 加速 02',
        '无关',
        '星河B加速',
        '星河Ａ-加速01',
        '星河A加速02',
        '星河A加速#v12',
        '星河A加速_NO.3',
        '星河A加速no4',
        '星河A加速.5',
        '星河A加速-6',
        '星河B加速#10',
      ],
      [0, 4, 3, 5, 6, 7, 8, 9, 2, 10, 1],
    ),
    (
      'number stacking recognizes non-Latin stems and preserves repeated rows',
      ['花云02', '花云备份', '花云03', '花云-02', '花云02'],
      [0, 3, 4, 2, 1],
    ),
    (
      'a compact duplicate key alone cannot move a row across categories',
      ['易.X', '无关', '易X', '易.X'],
      [0, 3, 1, 2],
    ),
  ];
  for (final (label, names, expected) in cases) {
    test(label, () => _expectOrder(names, expected));
  }

  test(
    'overlap belongs to the first direct Han class in the current input',
    () {
      const names = ['ab-X', '黑石', 'ab/蓝猫', '黑石蓝猫'];
      _expectOrder(names, [0, 2, 1, 3]);
      _expectOrder([names[0], names[2], names[1], names[3]], [0, 1, 3, 2]);
    },
  );

  test('a common Han token is capped at 24 code points', () {
    final left = '乙' * 24;
    final right = '甲' * 25;
    _expectOrder(['$left·$right', right, left], [0, 2, 1]);
  });

  test('shuffled unrelated classes follow an independent stacking oracle', () {
    const rows = <(String, int, int, int)>[
      ('花云 A02', 0, 0, 0),
      ('花云Ａ-02', 0, 0, 0),
      ('花云 A01', 0, 0, 1),
      ('花云 B03', 0, 1, 2),
      ('花云', 0, 2, 3),
      ('ikuuu', 1, 0, 0),
      ('ＩＫＵＵＵ', 1, 0, 0),
      ('iku-v2', 1, 1, 1),
      ('iku_no.3', 1, 1, 2),
      ('薯条', 2, 0, 0),
      ('订阅薯条', 2, 1, 1),
      ('薯条', 2, 0, 0),
      ('365', 3, 0, 0),
      ('', 4, 0, 0),
      ('', 5, 0, 0),
      ('365', 6, 0, 0),
    ];
    final random = Random(0x36b);
    for (var round = 0; round < 180; round++) {
      final shuffled = rows.toList()..shuffle(random);
      final indices = List.generate(rows.length, (i) => i);
      final expected = [
        for (final c in shuffled.map((r) => r.$2).toSet())
          for (final f
              in shuffled.where((r) => r.$2 == c).map((r) => r.$3).toSet())
            for (final e
                in shuffled
                    .where((r) => r.$2 == c && r.$3 == f)
                    .map((r) => r.$4)
                    .toSet())
              ...indices.where(
                (i) =>
                    shuffled[i].$2 == c &&
                    shuffled[i].$3 == f &&
                    shuffled[i].$4 == e,
              ),
      ];
      final names = shuffled.map((r) => r.$1).toList();
      _expectOrder(names, expected);
      _expectOrder(expected.map((i) => names[i]).toList(), indices);
    }
  });
}

void _expectOrder(List<String> names, List<int> expected) {
  final frozen = List<String>.unmodifiable(names);
  final order = groupProfileOrder(frozen);
  expect(order, expected, reason: '$names');
  expect(order.toList()..sort(), List.generate(names.length, (i) => i));
  expect(groupProfileOrder(frozen), order);
}
