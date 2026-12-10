import 'package:fl_clash/common/profile_search.dart';
import 'package:test/test.dart';

void main() {
  test('NFKC preserves case and composes across code points', () {
    expect(normalizeProfileSearchText('𝒞𝓸𝕜𝖊ℂℓ𝑜𝓊𝒹'), 'CokeCloud');
    expect(normalizeProfileSearchText('Ａﬃ①　Ⅳ'), 'Affi1 IV');
    expect(normalizeProfileSearchText('e\u0301 ｶﾞ 가'), 'é ガ 가');
    expect(normalizeProfileSearchText('𝚨𝛂'), 'Αα');
  });

  const cases = <(String, String, bool)>[
    (r'^ＣｏｋｅCloud．\D$', 'CokeCloud.X', true),
    (r'^ＣｏｋｅCloud．\D$', 'CokeCloud.7', false),
    (r'^ＣｏｋｅCloud．\D$', 'CokeCloudAX', false),
    (r'^［Ａ］＋＼$', '[A]+\\', true),
    (r'^[Ａ－Ｃ]$', '-', true),
    (r'^[Ａ－Ｃ]$', 'B', false),
    (r'^[Ａ-Ｃ]$', 'B', true),
    (r'^Ａ\p{Script=Han}+$', 'A花', true),
    (r'^(?<Ａ>Ｃ)\k<Ａ>２$', 'CC2', true),
    (r'^(Ｃ)\1２$', 'CC2', true),
    (r'^(?=Ｃ)Ｃ$', 'C', true),
    (r'^ﬁ+$', 'fifi', true),
    (r'^ﬁ+$', 'fii', false),
    (r'^[ﬁ]$', 'f', false),
    ('^Cafe\u0301\$', 'Café', true),
    (r'^\p{Script=Common}$', '𝐀', true),
    (r'^[Ｚ-ａ]$', 'Ｚ', true),
    (r'^[z-Ａ]$', 'z', true),
  ];
  for (final (query, label, expected) in cases) {
    test('$query matches $label: $expected', () {
      expect(ProfileSearchPattern.tryParse(query)!.hasMatch(label), expected);
    });
  }

  test('invalid raw regex is never repaired by normalization', () {
    for (final query in ['[', r'\', '[Ａ-Z]', r'\p{not_a_property}']) {
      expect(ProfileSearchPattern.tryParse(query), isNull, reason: query);
    }
  });
}
