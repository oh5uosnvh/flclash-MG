import 'profile_search.dart';

/// Returns original indices. Classification fixes membership before stacking
/// numbered families and exact spellings within each block.
List<int> groupProfileOrder(List<String> names) {
  final labels = [
    for (final name in names)
      normalizeProfileSearchText(name.trim()).toLowerCase(),
  ];
  final claimed = List.filled(labels.length, false);
  final blocks = <int, List<int>>{};
  void claim(List<int> members) {
    blocks[members.first] = members;
    for (final i in members) {
      claimed[i] = true;
    }
  }

  final terms = labels.map(_hanTerms).toList();
  final owners = <String, Set<int>>{};
  for (var i = 0; i < terms.length; i++) {
    for (final term in terms[i]) {
      (owners[term] ??= {}).add(i);
    }
  }
  for (var i = 0; i < terms.length; i++) {
    if (claimed[i]) continue;
    var bestCount = 1;
    var bestLength = 0;
    Set<int>? best;
    // Terms arrive in first-position order, which breaks the final tie.
    for (final term in terms[i]) {
      final matches = owners[term]!;
      if (matches.length < 2 || matches.length < bestCount) continue;
      final length = term.runes.length;
      if (matches.length == bestCount && length <= bestLength) continue;
      best = matches;
      bestCount = matches.length;
      bestLength = length;
    }
    if (best == null) continue;
    final members = best.toList();
    claim(members);
    for (final member in members) {
      for (final term in terms[member]) {
        owners[term]!.remove(member);
      }
    }
  }

  final buckets = <(bool, String), Map<int, _Signature>>{};
  for (var i = 0; i < labels.length; i++) {
    if (claimed[i]) continue;
    final signature = _Signature(labels[i]);
    if (!signature.exactEligible && !signature.latinEligible) continue;
    // Both equal eligible families and bounded prefixes share their first
    // two compact characters. Non-Latin candidates need the full exact key.
    final bucket = signature.latinEligible
        ? (true, signature.folded.substring(0, 2))
        : (false, signature.exact);
    (buckets[bucket] ??= {})[i] = signature;
  }
  for (final candidates in buckets.values) {
    for (final initial in candidates.entries) {
      if (claimed[initial.key]) continue;
      final neighbors = candidates.entries.where(
        (row) => !claimed[row.key] && initial.value.related(row.value),
      );
      _Signature? shortest;
      var count = 0;
      for (final row in neighbors) {
        count++;
        if (shortest == null || row.value.length < shortest.length) {
          shortest = row.value;
        }
      }
      if (count < 2 || shortest == null) continue;
      final anchor = shortest;
      final members = [
        for (final row in candidates.entries)
          if (!claimed[row.key] && anchor.related(row.value)) row.key,
      ];
      if (members.length >= 2) claim(members);
    }
  }
  return [
    for (var i = 0; i < labels.length; i++)
      if (blocks[i] case final members?)
        ..._stack(labels, members)
      else if (!claimed[i])
        i,
  ];
}

final _descriptors = RegExp(
  '魔改|机场|网络|配置|订阅|直连|检测|备用|节点|自建|聚合|高速|流量|到期|套餐|剩余|专线|加速器?|vpn|cloud|network',
);
final _hanRun = RegExp(r'\p{Script=Han}{2,}', unicode: true);

Set<String> _hanTerms(String label) {
  final terms = <String>{};
  for (final match in _hanRun.allMatches(label.replaceAll(_descriptors, ' '))) {
    final run = match[0]!.runes.toList();
    for (var start = 0; start < run.length - 1; start++) {
      for (var end = start + 2; end <= run.length && end <= start + 24; end++) {
        terms.add(String.fromCharCodes(run, start, end));
      }
    }
  }
  return terms;
}

final _nonAlnum = RegExp(r'[^\p{L}\p{Nd}]+', unicode: true);
final _letter = RegExp(r'\p{L}', unicode: true);
final _latin = RegExp('[a-z]');
final _leadingAlnum = RegExp(r'^[\p{L}\p{Nd}]+', unicode: true);
final _familySuffix = RegExp(r'(?:vpn|cloud|network|机场|网络|云)$');
final _repeated = RegExp(r'([a-z])\1+');
final _sequenceSuffix = RegExp(r'[\s_#.\-]*(?:v|no\.?)?[0-9]{1,4}$');

String _compact(String label) => label.replaceAll(_nonAlnum, '');
String _squeeze(String text) => text.replaceAllMapped(_repeated, (m) => m[1]!);
bool _hasTwo(RegExp letters, String text) =>
    letters.allMatches(text).skip(1).isNotEmpty;

class _Signature {
  _Signature(this.exact);

  final String exact;
  late final bool exactEligible = _hasTwo(
    _letter,
    exact.replaceAll(_descriptors, ''),
  );
  late final String folded = _squeeze(_compact(exact));
  late final int length = folded.runes.length;
  late final String family = _squeeze(
    (_leadingAlnum.firstMatch(exact)?[0] ?? '').replaceFirst(_familySuffix, ''),
  );
  late final bool latinEligible =
      _hasTwo(_latin, family) && !_descriptors.hasMatch(family);

  bool related(_Signature other) {
    if (exact == other.exact) return exactEligible;
    if (!latinEligible || !other.latinEligible) return false;
    if (family == other.family) return true;
    if ((length - other.length).abs() > 4) return false;
    return length <= other.length
        ? other.folded.startsWith(folded)
        : folded.startsWith(other.folded);
  }
}

Iterable<int> _stack(List<String> labels, List<int> members) {
  final stacks = <String, Map<String, List<int>>>{};
  for (final i in members) {
    final label = labels[i];
    final compact = _compact(label);
    final exact = compact.isEmpty ? label : compact;
    final stem = _compact(label.replaceFirst(_sequenceSuffix, ''));
    final family = _hasTwo(_letter, stem) ? stem : exact;
    ((stacks[family] ??= {})[exact] ??= []).add(i);
  }
  return stacks.values.expand((family) => family.values.expand((rows) => rows));
}
