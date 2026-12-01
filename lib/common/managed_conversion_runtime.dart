import 'dart:convert';

const managedConversionAsset = 'assets/scripts/managed_conversion.js';
const managedConversionMaxBytes = 256 * 1024;

typedef ManagedScriptEvaluator =
    Future<String> Function({required String script, required String config});

typedef ManagedLink = ({String text, String? scheme});
typedef ManagedNode = Map<String, dynamic>;

final class ManagedConversionRuntime {
  const ManagedConversionRuntime(this.source, this.evaluate);

  final String source;
  final ManagedScriptEvaluator evaluate;

  static final _scheme = RegExp(
    r'^([a-z][a-z0-9+.-]*)://',
    caseSensitive: false,
  );
  static final _controls = RegExp(r'[\x00-\x08\x0a-\x1f\x7f-\x9f]');

  static ManagedLink link(String text) =>
      (text: text, scheme: _scheme.firstMatch(text)?[1]?.toLowerCase());

  Future<void> validate() async {
    if (source.length > managedConversionMaxBytes ||
        utf8.encode(source).length > managedConversionMaxBytes) {
      throw const FormatException('Conversion script exceeds 256 KiB.');
    }
    await convertLinks([link('http://example.invalid:8080#Example')]);
    await convertNodes([
      {
        'type': 'http',
        'name': 'Example',
        'server': 'example.invalid',
        'port': 8080,
      },
    ]);
  }

  /// Each slot can rewrite a line, emit a node, or discard it with null.
  Future<List<({ManagedLink? link, ManagedNode? node})>> convertLinks(
    List<ManagedLink> links,
  ) async {
    final data = await _run('links', [
      for (final link in links) {'text': link.text, 'scheme': link.scheme},
    ]);
    if (data.length != links.length) throw _badResult('links');
    return [
      for (final item in data)
        switch (item) {
          null => (link: null, node: null),
          {'node': final ManagedNode node} => (link: null, node: node),
          {'text': final String text}
              when text.trim().isNotEmpty && !_controls.hasMatch(text) =>
            (link: link(text.trim()), node: null),
          _ => throw _badResult('links'),
        },
    ];
  }

  Future<List<ManagedNode>> convertNodes(List<ManagedNode> nodes) async {
    final data = await _run('nodes', nodes);
    return [
      for (final item in data)
        if (item is ManagedNode) item else throw _badResult('nodes'),
    ];
  }

  Future<List<Object?>> _run(String phase, List<Object?> items) async {
    final String result;
    try {
      result = await evaluate(
        script: source,
        config: jsonEncode({'phase': phase, phase: items}),
      );
    } catch (_) {
      // Script errors may include original share links or proxy credentials.
      throw FormatException('Conversion JavaScript failed in $phase.');
    }
    if (result.length > 16 * 1024 * 1024) throw _badResult(phase);
    final Object? decoded;
    try {
      decoded = jsonDecode(result);
    } on FormatException {
      throw _badResult(phase);
    }
    if (decoded is Map && decoded[phase] is List<Object?>) {
      return decoded[phase] as List<Object?>;
    }
    throw _badResult(phase);
  }

  static FormatException _badResult(String phase) =>
      FormatException('Conversion JavaScript returned invalid $phase.');
}
