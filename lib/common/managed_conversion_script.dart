import 'dart:convert';

import 'package:yaml/yaml.dart';

const defaultManagedConversionScriptYaml = '''
# Local import rules. Saved changes apply to the next import.
# link-aliases maps an alternate scheme to a built-in share-link scheme.
# Example: {vendor-anytls: anytls}
# Rules run in order. Match by type, name-contains, or both.
# Each rule can copy, remove, or set top-level Clash node fields.
# Example rule:
#   - match: {type: anytls, name-contains: "Example"}
#     copy: {tls-server-name: sni}
#     remove: [tls-server-name]
#     set: {udp: true}
version: 1
link-aliases: {}
node-rules: []
''';

final _scheme = RegExp(r'^[a-z][a-z0-9+.-]{0,39}$');
final _field = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]{0,79}$');

final class ManagedConversionScript {
  const ManagedConversionScript._(this.linkAliases, this._rules);

  static const empty = ManagedConversionScript._({}, []);
  static const maxBytes = 64 * 1024;

  final Map<String, String> linkAliases;
  final List<_NodeRule> _rules;

  factory ManagedConversionScript.parse(
    String text, {
    required Set<String> supportedSchemes,
  }) {
    if (text.length > maxBytes || utf8.encode(text).length > maxBytes) {
      throw const FormatException('Conversion rules exceed 64 KiB.');
    }
    if (text.trim().isEmpty) return empty;
    final Object? document;
    try {
      document = loadYaml(text);
    } on YamlException catch (error) {
      final mark = error.span?.start;
      throw FormatException(
        mark == null
            ? 'Invalid conversion YAML.'
            : 'Invalid conversion YAML at line ${mark.line + 1}, column ${mark.column + 1}.',
      );
    } on StackOverflowError {
      throw const FormatException('Conversion YAML is nested too deeply.');
    }
    final root = _map(document, 'Conversion script');
    _knownKeys(root, {'version', 'link-aliases', 'node-rules'}, 'Script');
    if (root['version'] is! int || root['version'] != 1) {
      throw const FormatException('Conversion script requires version: 1.');
    }

    final aliases = <String, String>{};
    if (root.containsKey('link-aliases')) {
      final map = _map(root['link-aliases'], 'link-aliases');
      for (final entry in map.entries) {
        final value = entry.value;
        if (!_scheme.hasMatch(entry.key) ||
            supportedSchemes.contains(entry.key) ||
            value is! String ||
            !supportedSchemes.contains(value)) {
          throw const FormatException(
            'Use a new lowercase alias for an existing share-link scheme.',
          );
        }
        aliases[entry.key] = value;
      }
    }

    final rules = <_NodeRule>[];
    if (root.containsKey('node-rules')) {
      final value = root['node-rules'];
      if (value is! List || value.length > 32) {
        throw const FormatException(
          'node-rules must be a list of up to 32 rules.',
        );
      }
      final budget = _LiteralBudget();
      for (final (index, Object? definition) in value.indexed) {
        final location = 'Rule ${index + 1}';
        rules.add(_NodeRule.parse(definition, location, budget));
      }
    }
    return ManagedConversionScript._(
      Map.unmodifiable(aliases),
      List.unmodifiable(rules),
    );
  }

  Map<String, Object?>? get migrationData {
    if (linkAliases.isEmpty && _rules.isEmpty) return null;
    return {
      'aliases': linkAliases,
      'rules': [
        for (final rule in _rules)
          {
            'type': rule.type,
            'nameContains': rule.nameContains,
            'copy': rule.copy,
            'remove': rule.remove.toList(),
            'set': rule.set,
          },
      ],
    };
  }

  Map<String, dynamic> apply(Map<String, dynamic> node) {
    var output = node;
    // Untouched nodes keep their original maps. Copy only when a rule matches.
    for (final rule in _rules) {
      if (!rule.matches(output)) continue;
      if (identical(output, node)) output = Map.of(node);
      for (final entry in rule.copy.entries) {
        if (!output.containsKey(entry.value) && output.containsKey(entry.key)) {
          output[entry.value] = output[entry.key];
        }
      }
      for (final field in rule.remove) {
        output.remove(field);
      }
      output.addAll(rule.set);
    }
    return output;
  }
}

final class _NodeRule {
  const _NodeRule(
    this.type,
    this.nameContains,
    this.copy,
    this.remove,
    this.set,
  );

  final String? type;
  final String? nameContains;
  final Map<String, String> copy;
  final Set<String> remove;
  final Map<String, Object?> set;

  factory _NodeRule.parse(
    Object? value,
    String location,
    _LiteralBudget budget,
  ) {
    final rule = _map(value, location);
    _knownKeys(rule, {'match', 'copy', 'remove', 'set'}, location);
    final match = _map(rule['match'], '$location match');
    _knownKeys(match, {'type', 'name-contains'}, '$location match');
    if (match.isEmpty) {
      throw FormatException('$location requires a type or name-contains.');
    }
    final type = match['type'];
    final name = match['name-contains'];
    if (match.containsKey('type') &&
        (type is! String || !_scheme.hasMatch(type))) {
      throw FormatException('$location type must be a lowercase node type.');
    }
    if (match.containsKey('name-contains') &&
        (name is! String || name.trim().isEmpty || name.length > 256)) {
      throw FormatException('$location name-contains requires nonempty text.');
    }

    final copy = <String, String>{};
    if (rule.containsKey('copy')) {
      final fields = _map(rule['copy'], '$location copy');
      for (final field in fields.entries) {
        final source = _fieldName(field.key, location);
        final target = _fieldName(field.value, location);
        copy[source] = target;
      }
    }
    final remove = <String>{};
    if (rule.containsKey('remove')) {
      final fields = rule['remove'];
      if (fields is! List || fields.length > 64) {
        throw FormatException(
          '$location remove requires a list of field names.',
        );
      }
      for (final Object? field in fields) {
        remove.add(_fieldName(field, location));
      }
    }
    final set = <String, Object?>{};
    if (rule.containsKey('set')) {
      final fields = _map(rule['set'], '$location set');
      for (final field in fields.entries) {
        set[_fieldName(field.key, location)] = budget.copy(field.value, 0);
      }
    }
    if (copy.isEmpty && remove.isEmpty && set.isEmpty) {
      throw FormatException(
        '$location requires a copy, remove, or set action.',
      );
    }
    return _NodeRule(
      type as String?,
      (name as String?)?.toLowerCase(),
      copy,
      remove,
      set,
    );
  }

  bool matches(Map<String, dynamic> node) {
    final Object? nodeType = node['type'];
    final Object? nodeName = node['name'];
    return (type == null ||
            (nodeType is String && nodeType.toLowerCase() == type)) &&
        (nameContains == null ||
            (nodeName is String &&
                nodeName.toLowerCase().contains(nameContains!)));
  }
}

Map<String, Object?> _map(Object? value, String location) {
  if (value is! Map || value.length > 64) {
    throw FormatException('$location requires a mapping of up to 64 keys.');
  }
  final result = <String, Object?>{};
  for (final entry in value.entries) {
    final Object? key = entry.key;
    if (key is! String) {
      throw FormatException('$location requires text keys.');
    }
    result[key] = entry.value;
  }
  return result;
}

void _knownKeys(Map<String, Object?> value, Set<String> keys, String location) {
  if (value.keys.any((key) => !keys.contains(key))) {
    throw FormatException('$location has an unknown option.');
  }
}

String _fieldName(Object? value, String location) {
  if (value is! String || !_field.hasMatch(value)) {
    throw FormatException('$location has an invalid field name.');
  }
  return value;
}

final class _LiteralBudget {
  int remaining = 1024;

  Object? copy(Object? value, int depth) {
    if (depth > 8 || --remaining < 0) {
      throw const FormatException('Conversion rule values are too complex.');
    }
    if (value is Map) {
      final map = _map(value, 'set value');
      return Map<String, Object?>.unmodifiable({
        for (final entry in map.entries)
          entry.key: copy(entry.value, depth + 1),
      });
    }
    if (value is List) {
      return List<Object?>.unmodifiable([
        for (final Object? item in value) copy(item, depth + 1),
      ]);
    }
    if (value is String && value.length <= 4096 ||
        value == null ||
        value is bool ||
        value is int ||
        value is double && value.isFinite) {
      return value;
    }
    throw const FormatException('A conversion rule value is invalid.');
  }
}
