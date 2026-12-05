import 'package:fl_clash/common/proxy_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keywords are empty by default and otherwise match literal text', () {
    expect(ProxyNameFilter(' \n\r\n').matches('anything'), isFalse);
    final filter = ProxyNameFilter(' promo. \r\n[Trial]\n');
    expect(filter.matches('SG PROMO. 01'), isTrue);
    expect(filter.matches('SG [trial]'), isTrue);
    expect(filter.matches('PromoX trial'), isFalse);
  });

  test('effective policy preserves rules and excludes a node in one group', () {
    final source = <String, dynamic>{
      'proxies': [
        {'name': 'promo. 01', 'type': 'ss'},
        {'name': 'HK`01', 'type': 'ss'},
      ],
      'proxy-groups': [
        {
          'name': 'A',
          'type': 'select',
          'proxies': ['HK`01'],
          'exclude-filter': 'Existing',
        },
        {
          'name': 'B',
          'type': 'select',
          'proxies': ['HK`01'],
        },
      ],
      'proxy-providers': {
        'sub': {'type': 'http', 'exclude-filter': 'Before'},
      },
      'rules': ['MATCH,A'],
    };
    final effective = {...source};
    ProxyPolicy(
      ProxyNameFilter('promo.'),
      {
        'A': {'HK`01'},
      },
      {'DIRECT', 'REJECT'},
    ).applyTo(effective);
    final [first as Map, second as Map] = effective['proxy-groups'] as List;
    expect(first['exclude-filter'], startsWith('Existing`'));
    expect(first['exclude-filter'], endsWith(r'\A(?:HK\x6001)\z'));
    expect(second['exclude-filter'], isNot(contains('HK')));
    expect(first['empty-fallback'], 'REJECT');
    expect(effective['proxies'][0], {'name': 'promo. 01', 'type': 'reject'});
    expect(source['proxies'][0]['type'], 'ss');
    expect(effective['proxy-providers']['sub']['exclude-filter'], 'Before');
    expect(
      effective['proxy-providers']['sub']['mg-exclude-final-names'],
      contains(r'promo\.'),
    );
    expect(effective['mg-global-exclude-filter'], contains(r'promo\.'));
    expect(effective['rules'], ['MATCH,A']);
  });
}
