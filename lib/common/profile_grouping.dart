/// Returns original indices in stable blocks of probable provider variants.
/// Blocks follow their first members; members keep their relative input order.
List<int> groupProfileOrder(List<String> names) {
  final tokens = names.map(_providerTokens).toList();
  final numericAnchors = {
    for (final (words, numbers) in tokens)
      if (words.isEmpty &&
          numbers.length == 1 &&
          numbers.single.runes.length >= 3)
        numbers.single,
  };
  final candidates = [
    for (final (words, numbers) in tokens)
      if (words.isEmpty)
        numbers
      else
        {...words, ...numbers.where(numericAnchors.contains)},
  ];
  final anchors = {
    for (final keys in candidates)
      if (keys.length == 1) keys.single,
  };
  final directSupport = _support(candidates);
  final hanAnchorLengths = {
    for (final key in anchors)
      if (_han.hasMatch(key)) key.runes.length,
  };
  for (final keys in candidates) {
    if (keys.length != 1) continue;
    final key = keys.single;
    if (!_han.hasMatch(key) || directSupport[key]!.length > 1) continue;
    keys.addAll(_embeddedHanAnchors(key, anchors, hanAnchorLengths));
  }

  // Co-occurring identifiers can describe one provider. Competing, non-equivalent
  // identifiers do not provide a safe assignment, even through a chain of names.
  final groupsBySupport = <String, String>{};
  final groupForKey = <String, String>{};
  for (final entry in _support(candidates).entries) {
    if (entry.value.length < 2) continue;
    groupForKey[entry.key] = groupsBySupport.putIfAbsent(
      entry.value.join(','),
      () => entry.key,
    );
  }

  final assigned = <(bool, String), List<int>>{};
  final blocks = <List<int>>[];
  for (var i = 0; i < candidates.length; i++) {
    final keys = candidates[i].where(groupForKey.containsKey);
    final anchored = keys.where(anchors.contains);
    final groups = (anchored.isEmpty ? keys : anchored)
        .map((key) => groupForKey[key]!)
        .toSet();
    if (candidates[i].isEmpty) {
      blocks.add([i]);
      continue;
    }
    final assignment = groups.length == 1
        ? (true, groups.single)
        : (false, (candidates[i].toList()..sort()).join('|'));
    assigned
        .putIfAbsent(assignment, () {
          final block = <int>[];
          blocks.add(block);
          return block;
        })
        .add(i);
  }
  return [for (final block in blocks) ...block];
}

Map<String, List<int>> _support(List<Set<String>> candidates) {
  final owners = <String, List<int>>{};
  for (var i = 0; i < candidates.length; i++) {
    for (final key in candidates[i]) {
      (owners[key] ??= []).add(i);
    }
  }
  return owners;
}

Iterable<String> _embeddedHanAnchors(
  String term,
  Set<String> anchors,
  Set<int> lengths,
) sync* {
  // Require an observed whole identifier and context on both sides; a shared
  // Chinese prefix or suffix often belongs to two different providers.
  final runes = term.runes.toList();
  for (final length in lengths) {
    for (var start = 2; start + length <= runes.length - 2; start++) {
      final key = String.fromCharCodes(runes, start, start + length);
      if (anchors.contains(key)) yield key;
    }
  }
}

final _extensions = RegExp(r'(?:\.(?:yaml|yml|json|conf|ini|toml|txt|list))+$');
final _toolLabels = RegExp(
  r'(?<![a-z0-9])(?:sing[\s_\p{Pd}]+box|'
  r'clash[\s_\p{Pd}]+(?:meta|verge(?:[\s_\p{Pd}]+rev)?)|'
  r'sub[\s_\p{Pd}]+store)(?![a-z0-9])',
  unicode: true,
);
final _date = RegExp(
  r'(?<![0-9])(?:19|20)[0-9]{2}(?:'
  r'[-./_年](?:0?[1-9]|1[0-2])(?:'
  r'[-./_月](?:0?[1-9]|[12][0-9]|3[01])日?|月)?|'
  r'(?:0[1-9]|1[0-2])(?:0[1-9]|[12][0-9]|3[01]))(?![0-9])',
);
final _quota = RegExp(
  r'(?<![a-z0-9])[0-9]+(?:\.[0-9]+)?[\s_-]*(?:[kmgt]i?b|mbps|gbps)'
  r'(?![a-z0-9])',
);
final _version = RegExp(
  r'(?<![a-z0-9])(?:version|ver|rev|v)[-_ ]*[0-9]+(?:\.[0-9]+)*(?![a-z0-9])',
);
final _year = RegExp(r'^(?:19|20)[0-9]{2}$');
final _parts = RegExp(
  r'\p{Script=Han}+|(?:(?!\p{Script=Han})[\p{L}\p{M}\p{Nd}])+',
  unicode: true,
);
final _han = RegExp(r'^\p{Script=Han}+$', unicode: true);
final _meaningful = RegExp(r'[\p{L}\p{Nd}]', unicode: true);
final _digits = RegExp(r'^\p{Nd}+$', unicode: true);
final _shortAlphanumeric = RegExp(r'^(?:[a-z][0-9]|[0-9][a-z])$');

const _latinDecorations =
    'configuration|subscription|subscribe|clashverge|shadowrocket|'
    'profiles?|configs?|official|premium|standard|backup|mihomo|'
    'singbox|substore|mirror|clash';
const _latinLabels =
    'default|main|local|remote|online|global|test|trial|new|old|'
    'copy|bak|cfg|sub|subs|vip|svip|basic|plus|pro|max|free|stable|'
    'custom|normal|public|private|export|import|fast|speed|highspeed|'
    'provider|providers|airport|renewal|update|latest|'
    'node|nodes|proxy|proxies|vpn|cloud|network|server|servers|'
    'version|ver|rev|v2ray|v2rayn|v2rayng|surge|stash|'
    'yaml|yml|json|conf|ini|toml|txt|list|'
    'com|net|org|io|win|cn|hk|jp|us|uk|sg|tw|kr|de|fr|ca|au';
const _hanLabels =
    '官方订阅|官方訂閱|高速线路|高速線路|默认配置|預設配置|'
    '订阅链接|訂閱連結|订阅地址|訂閱地址|测试版|測試版|体验版|體驗版|'
    '标准版|標準版|正式版|高级版|高級版|专业版|專業版|免费版|免費版|'
    '新加坡|配置文件|国内|國內|国际|國際|香港|台湾|台灣|日本|美国|美國|'
    '韩国|韓國|英国|英國|德国|德國|广州|廣州|深圳|'
    '机场|機場|订阅|訂閱|配置|备份|備份|备用|備用|官方|试用|試用|'
    '测试|測試|节点|節點|线路|線路|免费|免費|高级|高級|标准|標準|'
    '套餐|专线|專線|默认|預設|更新|最新|旧版|舊版|新版|'
    '主用|自用|镜像|鏡像|本地|远程|遠端|副本|导入|匯入|'
    '规则|規則|代理|网络|網路|高速|服务|服務|专用|專用|版本';
final _generic = {..._latinLabels.split('|'), ..._hanLabels.split('|')};
final _latinGeneric = RegExp('^(?:$_latinDecorations)\$');
const _plans = 'svip|vip|plus|pro';
final _latinPrefix = RegExp(
  '^(?:$_latinDecorations|(?:$_plans)(?=[0-9]{3,}\$))',
);
final _latinSuffix = RegExp('(?:$_latinDecorations|$_plans)\$');
final _latinIndexPrefix = RegExp(
  r'^(?:(?:version|ver|rev|v)[0-9]+|[0-9]{1,2})(?=[a-z])',
);
final _latinIndexSuffix = RegExp(
  r'(?<=[a-z0-9])(?:(?:version|ver|rev|v)[0-9]+|'
  r'(?<=[a-z])(?:[0-9]{1,2}|(?:19|20)[0-9]{2}))$',
);
final _hanEdges = RegExp('^(?:$_hanLabels)|(?:$_hanLabels|版)\$');

(Set<String>, Set<String>) _providerTokens(String name) {
  final folded = String.fromCharCodes(
    name.runes.map(
      (rune) => rune >= 0xff01 && rune <= 0xff5e ? rune - 0xfee0 : rune,
    ),
  ).toLowerCase().trim();
  final text = folded
      .replaceFirst(_extensions, '')
      .replaceAll(_toolLabels, ' ')
      .replaceAll(_date, ' ')
      .replaceAll(_quota, ' ')
      .replaceAll(_version, ' ');
  final lexical = <String>{};
  final numeric = <String>{};
  var numericLength = 0;
  for (final match in _parts.allMatches(text)) {
    final key = _providerStem(match[0]!);
    final length = _meaningful.allMatches(key).length;
    if (length < 2) continue;
    if (_digits.hasMatch(key)) {
      if (_year.hasMatch(key) || length < numericLength) continue;
      if (length > numericLength) numeric.clear();
      numericLength = length;
      numeric.add(key);
    } else {
      lexical.add(key);
    }
  }
  return (lexical, numeric);
}

String _providerStem(String term) {
  final isHan = _han.hasMatch(term);
  while (true) {
    if (_generic.contains(term) || _latinGeneric.hasMatch(term)) return '';
    if (_shortAlphanumeric.hasMatch(term)) return term;
    var trimmed = isHan
        ? term.replaceAll(_hanEdges, '')
        : term.replaceFirst(_latinSuffix, '').replaceFirst(_latinPrefix, '');
    if (!isHan && trimmed == term) {
      final withoutIndex = term
          .replaceFirst(_latinIndexSuffix, '')
          .replaceFirst(_latinIndexPrefix, '');
      if (_meaningful.allMatches(withoutIndex).length >= 2) {
        trimmed = withoutIndex;
      }
    }
    if (trimmed == term) return term;
    term = trimmed;
  }
}
