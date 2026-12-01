import 'dart:convert';

import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/common/managed_conversion_script.dart';
import 'package:yaml/yaml.dart';

typedef _Node = Map<String, dynamic>;

class ManagedNodeInput {
  const ManagedNodeInput({required this.nodes, required this.skipped});

  final List<Map<String, dynamic>> nodes;
  final int skipped;
}

/// Reads local node definitions. [convertNative] receives one share link at a
/// time so a native parse failure can be counted without discarding other lines.
Future<ManagedNodeInput> readManagedNodeInput(
  String text,
  Future<List<Map<String, dynamic>>> Function(String contents) convertNative, {
  ManagedConversionScript script = ManagedConversionScript.empty,
  ManagedConversionRuntime? runtime,
}) async {
  final reader = _InputReader(convertNative, script, runtime);
  await reader.readText(text, 0);
  if (runtime == null || reader.nodes.isEmpty) {
    return ManagedNodeInput(nodes: reader.nodes, skipped: reader.skipped);
  }
  final transformed = await runtime.convertNodes(reader.nodes);
  final valid = <_Node>[];
  var invalid = 0;
  for (final node in transformed) {
    final copy = _copyMap(node);
    if (copy != null && _validNode(copy)) {
      valid.add(copy);
    } else {
      invalid++;
    }
  }
  return ManagedNodeInput(
    nodes: valid,
    skipped:
        reader.skipped +
        invalid +
        (reader.nodes.length > transformed.length
            ? reader.nodes.length - transformed.length
            : 0),
  );
}

ManagedConversionScript parseManagedConversionScript(String text) =>
    ManagedConversionScript.parse(
      text,
      supportedSchemes: {..._nativeSchemes, 'xhttp', 'heysocks'},
    );

String migrateManagedConversionRules(String source, String yaml) {
  final data = parseManagedConversionScript(yaml).migrationData;
  if (data == null) return source;
  const marker = 'const legacyRules = null;';
  if (!source.contains(marker)) {
    throw const FormatException('Conversion rule migration is unavailable.');
  }
  return source.replaceFirst(
    marker,
    'const legacyRules = JSON.parse(${jsonEncode(jsonEncode(data))});',
  );
}

const _maxWrappers = 8;
const _wrapperKeys = {
  'proxies',
  'outbounds',
  'nodes',
  'links',
  'data',
  'payload',
  'subscription',
  'result',
};
const _routingTypes = {
  'selector',
  'urltest',
  'direct',
  'block',
  'dns',
  'reject',
};
const _nativeSchemes = {
  'ss',
  'ssr',
  'vmess',
  'vless',
  'trojan',
  'hysteria',
  'hysteria2',
  'hy2',
  'hysteria2+realm',
  'hy2+realm',
  'tuic',
  'anytls',
  'mierus',
  'http',
  'https',
  'socks',
  'socks5',
  'socks5h',
  'x365',
};
final _linkPrefix = RegExp(r'^([a-z][a-z0-9+.-]*)://', caseSensitive: false);
final _base64Text = RegExp(r'^[A-Za-z0-9+/_-]+={0,2}$');
final _section = RegExp(
  r'^\[([a-z_][a-z_0-9-]*)\]\s*(?:[;#].*)?$',
  caseSensitive: false,
);
final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]');
final _badHost = RegExp(r'''[\s/@?#,\[\]\\<>"'=]''');
final _digits = RegExp(r'^\d+$');

String _cleanText(String text) =>
    text.trim().replaceFirst(RegExp(r'^\uFEFF+'), '').trim();

String? _decodeText(String encoded) {
  final compact = encoded.replaceAll(RegExp(r'[ \t\r\n]+'), '');
  if (!_base64Text.hasMatch(compact)) return null;
  try {
    return utf8.decode(base64.decode(base64.normalize(compact)));
  } on FormatException {
    return null;
  }
}

Object? _document(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    try {
      return loadYaml(text);
    } on YamlException {
      return null;
    }
  }
}

class _InputReader {
  _InputReader(this.convertNative, this.script, this.runtime);

  final Future<List<_Node>> Function(String contents) convertNative;
  final ManagedConversionScript script;
  final ManagedConversionRuntime? runtime;
  final nodes = <_Node>[];
  int skipped = 0;

  Future<void> readText(String source, int depth) async {
    final text = _cleanText(source);
    if (text.isEmpty) return;
    if (depth >= _maxWrappers) {
      skipped++;
      return;
    }
    final lines = const LineSplitter().convert(text);
    final first = lines
        .firstWhere((line) => !_comment(line.trim()), orElse: () => '')
        .trim();
    if (!_linkPrefix.hasMatch(first) &&
        !_qxLine.hasMatch(first) &&
        !_section.hasMatch(first)) {
      final document = _document(text);
      if (document is Map ||
          document is List ||
          (document is String &&
              (text.startsWith('"') || text.startsWith("'")))) {
        await readValue(document, depth + 1);
        return;
      }
      final decoded = _decodeText(text);
      if (decoded != null && _looksLikeInput(decoded)) {
        await readText(decoded, depth + 1);
        return;
      }
    }
    String? section;
    final batch = <String>[];
    var batchSize = 0;
    for (final raw in lines) {
      final line = _cleanText(raw);
      if (_comment(line)) continue;
      final header = _section.firstMatch(line);
      if (header != null) {
        section = header[1]!.toLowerCase();
        continue;
      }
      if (section != null && section != 'server_local') continue;
      if (runtime == null) {
        await readLine(line);
        continue;
      }
      if (_controls.hasMatch(line.replaceAll('\t', ''))) {
        skipped++;
        continue;
      }
      if (batch.isNotEmpty && batchSize + line.length > 256 * 1024) {
        await _readScriptBatch(batch);
        batch.clear();
        batchSize = 0;
      }
      batch.add(line);
      batchSize += line.length;
    }
    if (batch.isNotEmpty) await _readScriptBatch(batch);
  }

  Future<void> _readScriptBatch(List<String> batch) async {
    final results = await runtime!.convertLinks([
      for (final line in batch) ManagedConversionRuntime.link(line),
    ]);
    for (final result in results) {
      if (result.link case (:final text, scheme: _)) {
        await readLine(text);
      } else {
        final node = result.node;
        addNode(node == null ? null : _copyMap(node));
      }
    }
  }

  Future<void> readValue(
    Object? value,
    int depth, {
    bool outbound = false,
  }) async {
    if (depth >= _maxWrappers) {
      skipped++;
      return;
    }
    if (value is List) {
      for (final Object? item in value) {
        await readValue(item, depth + 1, outbound: outbound);
      }
    } else if (value is Map) {
      if (value.containsKey('type')) {
        final node = _copyMap(value);
        if (node == null) {
          skipped++;
        } else {
          addNode(
            outbound ||
                    node.containsKey('server_port') ||
                    (node.containsKey('tag') && !node.containsKey('name'))
                ? _singBox(node)
                : _normalizeFlatXhttp(node),
          );
        }
        return;
      }
      var found = false;
      for (final key in _wrapperKeys) {
        if (!value.containsKey(key)) continue;
        found = true;
        await readValue(value[key], depth + 1, outbound: key == 'outbounds');
      }
      if (!found) skipped++;
    } else if (value is String && value.trim().isNotEmpty) {
      await readText(value, depth + 1);
    } else {
      skipped++;
    }
  }

  void addNode(_Node? node) {
    final transformed = node == null ? null : script.apply(node);
    if (transformed != null && (runtime != null || _validNode(transformed))) {
      nodes.add(transformed);
    } else {
      skipped++;
    }
  }

  Future<void> readLine(String line) async {
    try {
      if (_controls.hasMatch(line.replaceAll('\t', ''))) {
        skipped++;
        return;
      }
      final incoming = _linkPrefix.firstMatch(line)?[1]?.toLowerCase();
      if (incoming == null) {
        addNode(_quantumult(line));
        return;
      }
      final scheme = script.linkAliases[incoming] ?? incoming;
      final rewritten = scheme == incoming
          ? line
          : '$scheme${line.substring(incoming.length)}';
      final link = scheme == 'vless' && runtime == null
          ? _escapeX365Marker(rewritten)
          : rewritten;
      final uri = Uri.tryParse(link);
      final query = uri?.queryParametersAll;
      final envelope = query?['_clash_opts'];
      if (envelope != null) {
        addNode(_privateNode(scheme, uri!, envelope));
        return;
      }
      if (scheme == 'xhttp' || scheme == 'heysocks') {
        addNode(uri == null || runtime != null ? null : _blackstoneUri(uri));
        return;
      }
      if (!_nativeSchemes.contains(scheme) ||
          ((scheme == 'http' || scheme == 'https') &&
              !_hasHttpProxyEndpoint(link, scheme))) {
        skipped++;
        return;
      }
      final nativeLink = scheme == 'x365'
          ? 'vless${link.substring(scheme.length)}'
          : link;
      final converted = await convertNative(nativeLink);
      if (converted.isEmpty) {
        skipped++;
        return;
      }
      for (final entry in converted) {
        final node = _copyMap(entry);
        if (node != null && scheme == 'x365') node['type'] = 'x365';
        if (node != null && scheme == 'trojan' && query != null) {
          _restoreTrojanFields(node, query);
        }
        if (node != null &&
            _nonempty(node['name']) == null &&
            _validHost(node['server']) &&
            _port(node['port']) != null) {
          node['name'] = '${node['server']}:${node['port']}';
        }
        addNode(node);
      }
    } on Object {
      // Parser and native exceptions can include the original input.
      skipped++;
    }
  }
}

bool _comment(String line) =>
    line.isEmpty ||
    line.startsWith('#') ||
    line.startsWith(';') ||
    line.startsWith('//');

bool _looksLikeInput(String input) {
  final text = _cleanText(input);
  if (text.startsWith('[') ||
      text.startsWith('{') ||
      text.startsWith('---') ||
      text.startsWith('- ')) {
    return true;
  }
  return const LineSplitter().convert(text).any((raw) {
    final line = raw.trim();
    return _linkPrefix.hasMatch(line) ||
        _qxLine.hasMatch(line) ||
        _wrapperKeys.any((key) => line.startsWith('$key:')) ||
        line.startsWith('type:');
  });
}

_Node? _copyMap(Map<dynamic, dynamic> source) {
  try {
    return _copyValue(source, 0, [50000]) as _Node;
  } on FormatException {
    return null;
  }
}

Object? _copyValue(Object? value, int depth, List<int> budget) {
  if (depth > 32 || --budget[0] < 0) throw const FormatException();
  if (value is Map) {
    final copy = <String, dynamic>{};
    for (final entry in value.entries) {
      final Object? key = entry.key;
      if (key is! String) throw const FormatException();
      copy[key] = _copyValue(entry.value, depth + 1, budget);
    }
    return copy;
  }
  if (value is List) {
    return [
      for (final Object? item in value) _copyValue(item, depth + 1, budget),
    ];
  }
  if (value == null ||
      value is String ||
      value is bool ||
      value is int ||
      (value is double && value.isFinite)) {
    return value;
  }
  throw const FormatException();
}

String? _nonempty(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

final _flatXhttpUuid = RegExp(
  r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}(?:(#|%23)x365)?$',
  caseSensitive: false,
);

_Node _normalizeFlatXhttp(_Node node) {
  // Flat exports use `type` for the transport; Clash reserves it for Blackstone.
  final uuid = _nonempty(node['uuid']);
  final marker = uuid == null ? null : _flatXhttpUuid.firstMatch(uuid);
  if (_nonempty(node['type'])?.toLowerCase() != 'xhttp' ||
      _nonempty(node['security'])?.toLowerCase() != 'reality' ||
      marker == null ||
      _nonempty(node['pbk']) == null ||
      const {
        'auth',
        'password',
        'sess',
        'fake-net',
        'fake-net-tcp',
        'gateway',
        'gateway-server',
        'gateway-port',
      }.any(node.containsKey)) {
    return node;
  }
  final result = Map<String, dynamic>.of(node)
    ..['type'] = 'vless'
    ..['network'] = 'xhttp'
    ..['tls'] = true
    ..['udp'] ??= true
    ..['uuid'] = marker[1] == null ? uuid : '${uuid!.substring(0, 36)}#x365'
    ..remove('security');
  final reality = <String, dynamic>{'public-key': result.remove('pbk')};
  if (result.containsKey('sid')) reality['short-id'] = result.remove('sid');
  result['reality-opts'] ??= reality;
  final xhttp = <String, dynamic>{};
  for (final key in ['path', 'host', 'mode']) {
    if (result.containsKey(key)) xhttp[key] = result.remove(key);
  }
  result['xhttp-opts'] ??= xhttp;
  for (final (alias, key) in [
    ('sni', 'servername'),
    ('fp', 'client-fingerprint'),
    ('packetEncoding', 'packet-encoding'),
  ]) {
    if (result.containsKey(alias)) {
      final value = result.remove(alias);
      if (value != '') result[key] ??= value;
    }
  }
  return result;
}

bool _validHost(Object? value) =>
    value is String &&
    value.isNotEmpty &&
    !_badHost.hasMatch(value) &&
    !_controls.hasMatch(value);

int? _port(Object? value) {
  final port = switch (value) {
    final int number => number,
    final String text when _digits.hasMatch(text) => int.tryParse(text),
    _ => null,
  };
  return port != null && port >= 1 && port <= 65535 ? port : null;
}

bool _validNode(_Node node) {
  final type = _nonempty(node['type'])?.toLowerCase();
  final name = _nonempty(node['name']);
  if (type == null ||
      name == null ||
      _controls.hasMatch(name) ||
      _routingTypes.contains(type) ||
      !_nodeType.hasMatch(type)) {
    return false;
  }
  final Object? server = node['server'];
  final host =
      server is String && server.startsWith('[') && server.endsWith(']')
      ? server.substring(1, server.length - 1)
      : server;
  final hasEndpoint = _validHost(host) && _port(node['port']) != null;
  bool has(String field) => _nonempty(node[field]) != null;
  return switch (type) {
    'wireguard' => has('private-key') && (hasEndpoint || node['peers'] is List),
    'xhttp' =>
      hasEndpoint ||
          _endpoint(node['gateway']) != null ||
          (_validHost(node['gateway-server']) &&
              _port(node['gateway-port']) != null) ||
          _gatewayName.hasMatch(name),
    'hysteria' ||
    'hysteria2' => _validHost(host) && (hasEndpoint || has('ports')),
    'ss' => hasEndpoint && has('password') && has('cipher'),
    'ssr' =>
      hasEndpoint &&
          has('password') &&
          has('cipher') &&
          has('obfs') &&
          has('protocol'),
    'vmess' => hasEndpoint && has('uuid') && has('cipher'),
    'vless' || 'x365' => hasEndpoint && has('uuid'),
    'trojan' || 'anytls' => hasEndpoint && has('password'),
    'snell' => hasEndpoint && has('psk'),
    'tuic' => hasEndpoint && (has('token') || (has('uuid') && has('password'))),
    'mieru' =>
      _validHost(host) &&
          (hasEndpoint || has('port-range')) &&
          has('username') &&
          has('password'),
    _ => hasEndpoint,
  };
}

final _nodeType = RegExp(r'^[a-z][a-z0-9-]*$');
final _gatewayName = RegExp(r'-(?:[^\s-]*[.:][^\s-]*)-\d+$');
final _endpointPattern = RegExp(r'^(?:\[([^\[\]]+)\]|([^:\[\]]+)):(\d+)$');

(String, int)? _endpoint(Object? value) {
  if (value is! String) return null;
  final match = _endpointPattern.firstMatch(value);
  final host = match?[1] ?? match?[2];
  final port = _port(match?[3]);
  return host != null &&
          _validHost(host) &&
          port != null &&
          (!host.contains(':') || Uri.tryParse('http://[$host]:$port') != null)
      ? (host, port)
      : null;
}

bool _hasHttpProxyEndpoint(String link, String scheme) {
  final remainder = link.substring(scheme.length + 3);
  final end = remainder.indexOf(RegExp(r'[/#?]'));
  final authority = end < 0 ? remainder : remainder.substring(0, end);
  final endpoint = authority.substring(authority.lastIndexOf('@') + 1);
  return _endpoint(endpoint) != null;
}

final _rawX365Marker = RegExp(
  r'^(vless://[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})(#x365)@([^/?#]+)(?=[/?#]|$)',
  caseSensitive: false,
);

String _escapeX365Marker(String line) {
  final match = _rawX365Marker.firstMatch(line);
  if (match == null || _endpoint(match[3]) == null) return line;
  final marker = match[1]!.length;
  return line.replaceRange(marker, marker + 1, '%23');
}

String? _fragmentName(Uri uri) {
  final fragment = uri.fragment;
  String name;
  try {
    name = Uri.decodeComponent(fragment);
  } on FormatException {
    return _nonempty(fragment);
  }
  return _nonempty(_controls.hasMatch(name) ? fragment : name);
}

_Node? _privateNode(String scheme, Uri uri, List<String> values) {
  if (!const {
        'xhttp',
        'x365',
        'oppa',
        'sslhop',
        'ninja',
        'trojan',
        'vless',
      }.contains(scheme) ||
      values.length != 1 ||
      values.single.length > 262144) {
    return null;
  }
  final decoded = _decodeText(values.single);
  final Object? raw = decoded == null ? null : jsonDecode(decoded);
  if (raw is! Map) return null;
  final node = _copyMap(raw);
  if (node?['type'] != scheme) return null;
  if (scheme == 'trojan' &&
      !node!.containsKey('mpw') &&
      !node.containsKey('npw')) {
    return null;
  }
  if (scheme == 'vless' &&
      (node!['network'] != 'xhttp' ||
          !(_nonempty(node['uuid'])?.toLowerCase().endsWith('#x365') ??
              false))) {
    return null;
  }
  if (_fragmentName(uri) case final String name) node!['name'] = name;
  return node;
}

_Node? _blackstoneUri(Uri uri) {
  if (!uri.hasPort ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  final hey = uri.scheme == 'heysocks';
  final query = <String, List<String>>{};
  for (final entry in uri.queryParametersAll.entries) {
    final key = hey
        ? switch (entry.key) {
            'sni' => 'servername',
            'client-fingerprint' => 'fp',
            final key => key.replaceAll('_', '-'),
          }
        : entry.key;
    final previous = query[key];
    if (entry.value.length != 1 ||
        (previous != null && previous.single != entry.value.single)) {
      return null;
    }
    query[key] = entry.value;
  }
  const fields = {
    'gateway',
    'cipher',
    'password',
    'sess',
    'auth',
    'padding-len',
    'fake-net-tcp',
    'fake-net-udp',
    'uuid',
    'servername',
    'fp',
    'udp',
    'tls',
    'udp-over-tcp',
    'udp-over-tcp-version',
    'path',
    'host',
    'mode',
  };
  if (query.entries.any(
    (entry) => !fields.contains(entry.key) || (hey && entry.key == 'gateway'),
  )) {
    return null;
  }
  return {
    'type': 'xhttp',
    'name': _fragmentName(uri) ?? '${uri.host}:${uri.port}',
    'server': uri.host,
    'port': uri.port,
    if (hey)
      'gateway':
          '${uri.host.contains(':') ? '[${uri.host}]' : uri.host}:${uri.port}',
    for (final key in const [
      'gateway',
      'cipher',
      'password',
      'sess',
      'auth',
      'padding-len',
      'uuid',
      'servername',
    ])
      if (query[key] case [final String value]) key: value,
    if (query['fp'] case [final String value]) 'client-fingerprint': value,
    if (query.keys.any(const {'fake-net-tcp', 'fake-net-udp'}.contains))
      'fake-net': {
        if (query['fake-net-tcp'] case [final String value]) 'tcp': value,
        if (query['fake-net-udp'] case [final String value]) 'udp': value,
      },
    if (hey && !query.containsKey('udp') && query.containsKey('udp-over-tcp'))
      'udp': _flag(query['udp-over-tcp']!.single),
    for (final key in const ['udp', 'tls', 'udp-over-tcp'])
      if (query[key] case [final String value]) key: _flag(value),
    if (query['udp-over-tcp-version'] case [final String value])
      'udp-over-tcp-version': int.parse(value),
    if (query.keys.any(const {'path', 'host', 'mode'}.contains))
      'xhttp-opts': {
        for (final key in const ['path', 'host', 'mode'])
          if (query[key] case [final String value]) key: value,
      },
  };
}

void _restoreTrojanFields(_Node node, Map<String, List<String>> query) {
  for (final key in const ['mpw', 'npw', 'smux']) {
    final values = query[key];
    if (values == null) continue;
    if (values.length != 1) throw const FormatException();
    if (key == 'smux') {
      final Object? raw = jsonDecode(values.single);
      final map = raw is Map ? _copyMap(raw) : null;
      if (map == null) throw const FormatException();
      node[key] = map;
    } else {
      node[key] = values.single;
    }
  }
}

bool _flag(String text) => switch (text.toLowerCase()) {
  'true' || '1' => true,
  'false' || '0' => false,
  _ => throw const FormatException(),
};

// Format reference: sub-store-org/Sub-Store, parsers/peggy/qx.js (AGPL-3.0).
final _qxLine = RegExp(
  r'^([a-z][a-z0-9-]*)\s*=\s*([^,]+)(?:,(.*))?$',
  caseSensitive: false,
);
final _qxKey = RegExp(r'\s*([a-z][a-z0-9_-]*)\s*=\s*', caseSensitive: false);
final _httpObfs = {'http', 'http-simple', 'http-post'};

Map<String, String> _qxOptions(String text) {
  final result = <String, String>{};
  var offset = 0;
  while (offset < text.length) {
    final match = _qxKey.matchAsPrefix(text, offset);
    if (match == null) throw const FormatException();
    final key = match[1]!.toLowerCase();
    var end = match.end;
    String value;
    if (end < text.length && (text[end] == '"' || text[end] == "'")) {
      final quote = text[end++];
      final buffer = StringBuffer();
      while (end < text.length && text[end] != quote) {
        if (text[end] == '\\' &&
            end + 1 < text.length &&
            (text[end + 1] == quote || text[end + 1] == '\\')) {
          end++;
        }
        buffer.write(text[end++]);
      }
      if (end == text.length) throw const FormatException();
      end++;
      while (end < text.length && text[end].trim().isEmpty) {
        end++;
      }
      if (end < text.length && text[end] != ',') throw const FormatException();
      value = buffer.toString();
    } else {
      end = text.indexOf(',', match.end);
      if (const {
        'password',
        'salamander-password',
        'gecko-password',
        'tls-alpn',
        'port-hopping',
      }.contains(key)) {
        while (end != -1 && _qxKey.matchAsPrefix(text, end + 1) == null) {
          end = text.indexOf(',', end + 1);
        }
      }
      if (end == -1) end = text.length;
      value = text.substring(match.end, end).trim();
    }
    if (result.containsKey(key)) throw const FormatException();
    result[key] = value;
    offset = end + 1;
  }
  return result;
}

_Node? _quantumult(String line) {
  final match = _qxLine.firstMatch(line);
  final endpoint = _endpoint(match?[2]?.trim());
  if (match == null || endpoint == null) return null;
  final type = switch (match[1]!.toLowerCase()) {
    'shadowsocks' || 'ss' => 'ss',
    'hy2' => 'hysteria2',
    'https' => 'http',
    final type => type,
  };
  final opts = _qxOptions(match[3] ?? '');
  final node = <String, dynamic>{
    'type': type,
    'name': opts.remove('tag') ?? '${endpoint.$1}:${endpoint.$2}',
    'server': endpoint.$1,
    'port': endpoint.$2,
  };
  void field(String key, [String? target]) {
    final value = opts.remove(key);
    if (value != null) node[target ?? key] = value;
  }

  void flag(String key, String target) {
    final value = opts.remove(key);
    if (value != null) node[target] = _flag(value);
  }

  opts.remove('server-check-url');
  flag('udp-relay', 'udp');
  flag('fast-open', 'tfo');
  final obfs = opts.remove('obfs')?.toLowerCase();
  final obfsHost = opts.remove('obfs-host');
  final obfsPath = opts.remove('obfs-uri');
  final overTls = opts.remove('over-tls');
  final tls = overTls == null ? null : _flag(overTls);
  switch (type) {
    case 'ss':
      field('password');
      field('method', 'cipher');
      final ssr = opts.remove('ssr-protocol');
      if (ssr != null) {
        if (obfs == null || tls == true || obfsPath != null) return null;
        node['type'] = 'ssr';
        node['protocol'] = ssr;
        node['obfs'] = obfs;
        if (obfsHost != null) node['obfs-param'] = obfsHost;
        field('ssr-protocol-param', 'protocol-param');
      } else if (obfs == 'tls' || _httpObfs.contains(obfs)) {
        if (tls == true || obfsPath != null) return null;
        node['plugin'] = 'obfs';
        node['plugin-opts'] = {
          'mode': obfs == 'tls' ? 'tls' : 'http',
          'host': ?obfsHost,
        };
      } else if (obfs == 'ws' || obfs == 'wss') {
        if (tls != null && tls != (obfs == 'wss')) return null;
        node['plugin'] = 'v2ray-plugin';
        node['plugin-opts'] = {
          'mode': 'websocket',
          if (obfs == 'wss') 'tls': true,
          'host': ?obfsHost,
          'path': ?obfsPath,
        };
      } else if ((obfs != null && obfs != 'none') ||
          tls == true ||
          obfsHost != null ||
          obfsPath != null) {
        return null;
      }
      final udpTcp = opts.remove('udp-over-tcp');
      if (udpTcp != null) {
        if (udpTcp == 'false') {
          node['udp-over-tcp'] = false;
        } else if (ssr == null && (udpTcp == 'sp.v1' || udpTcp == 'sp.v2')) {
          node['udp-over-tcp'] = true;
          node['udp-over-tcp-version'] = udpTcp == 'sp.v1' ? 1 : 2;
        } else {
          return null;
        }
      }
    case 'vmess' ||
        'vless' ||
        'trojan' ||
        'http' ||
        'socks5' ||
        'anytls' ||
        'hysteria2':
      final isV = type == 'vmess' || type == 'vless';
      final forceTls =
          type == 'trojan' ||
          type == 'anytls' ||
          type == 'hysteria2' ||
          match[1]!.toLowerCase() == 'https';
      if (forceTls && tls == false) return null;
      if (isV) {
        field('password', 'uuid');
        final method = opts.remove('method');
        if (type == 'vmess') {
          node['cipher'] = method == 'chacha20-ietf-poly1305'
              ? 'chacha20-poly1305'
              : method ?? 'none';
          final aead = opts.remove('aead');
          node['alterId'] = aead == null || _flag(aead) ? 0 : 1;
        } else {
          if (method != null && method != 'none') return null;
          field('flow');
          final vlessFlow = opts.remove('vless-flow');
          if (vlessFlow != null) {
            if (node.containsKey('flow')) return null;
            node['flow'] = vlessFlow;
          }
        }
      } else {
        field('password');
      }
      if (type == 'http' || type == 'socks5') field('username');
      if (type == 'hysteria2') {
        final salamander = opts.remove('salamander-password');
        final gecko = opts.remove('gecko-password');
        final method = salamander != null
            ? 'salamander'
            : gecko != null
            ? 'gecko'
            : obfs;
        final password = opts.remove('obfs-password');
        if (method != null) {
          if (!const {'salamander', 'gecko'}.contains(method) ||
              (obfs != null && obfs != method) ||
              (salamander != null && gecko != null) ||
              (password != null && (salamander != null || gecko != null))) {
            return null;
          }
          final secret = salamander ?? gecko ?? password;
          if (secret == null || utf8.encode(secret).length < 4) return null;
          node['obfs'] = method;
          node['obfs-password'] = secret;
        } else if (password != null) {
          return null;
        }
        if (obfsHost != null ||
            obfsPath != null ||
            _nonempty(node['password']) == null) {
          return null;
        }
        field('download-bandwidth', 'down');
        field('upload-bandwidth', 'up');
        field('port-hopping', 'ports');
        field('port-hopping-interval', 'hop-interval');
      } else if ((isV || type == 'trojan') && (obfs == 'ws' || obfs == 'wss')) {
        if (tls != null && tls != (obfs == 'wss')) return null;
        if (forceTls && obfs == 'ws') return null;
        node['network'] = 'ws';
        node['ws-opts'] = {
          'path': ?obfsPath,
          if (obfsHost != null) 'headers': {'Host': obfsHost},
        };
      } else if (isV && _httpObfs.contains(obfs)) {
        node['network'] = 'http';
        node['http-opts'] = {
          if (obfsPath != null) 'path': [obfsPath],
          if (obfsHost != null)
            'headers': {
              'Host': [obfsHost],
            },
        };
      } else if ((obfs != null && obfs != 'none' && obfs != 'over-tls') ||
          obfsPath != null ||
          (obfsHost != null && obfs != 'over-tls')) {
        return null;
      }
      final publicKey = _takeAlias(
        opts,
        'reality-base64-pubkey',
        'reality-public-key',
      );
      final shortId = _takeAlias(
        opts,
        'reality-hex-shortid',
        'reality-short-id',
      );
      final reality = publicKey != null || shortId != null;
      if (reality) {
        if ((!isV && type != 'trojan') ||
            _nonempty(publicKey) == null ||
            tls == false ||
            obfs == 'ws') {
          return null;
        }
        node['reality-opts'] = {'public-key': publicKey, 'short-id': ?shortId};
      }
      final useTls =
          forceTls ||
          reality ||
          obfs == 'wss' ||
          obfs == 'over-tls' ||
          tls == true;
      if (obfs == 'over-tls' && tls == false) return null;
      if (useTls) {
        node['tls'] = true;
        final sni =
            _takeAlias(opts, 'tls-host', 'sni') ??
            (obfs == 'over-tls' ? obfsHost : null);
        if (sni != null) {
          if (type == 'socks5') return null;
          node[isV ? 'servername' : 'sni'] = sni;
        }
        final verification = opts.remove('tls-verification');
        final skipVerify = opts.remove('skip-cert-verify');
        if (verification != null && skipVerify != null) return null;
        if (verification != null) {
          node['skip-cert-verify'] = !_flag(verification);
        }
        if (skipVerify != null) node['skip-cert-verify'] = _flag(skipVerify);
        field('tls-cert-sha256', 'fingerprint');
        if (type != 'http' && type != 'socks5') {
          field('tls-fingerprint', 'client-fingerprint');
          final alpn = opts.remove('tls-alpn');
          if (alpn != null) node['alpn'] = _alpn(alpn);
        }
      }
    default:
      return null;
  }
  return opts.isEmpty ? node : null;
}

String? _takeAlias(Map<String, String> opts, String primary, String alias) {
  final first = opts.remove(primary);
  final second = opts.remove(alias);
  if (first != null && second != null) throw const FormatException();
  return first ?? second;
}

List<String> _alpn(String value) {
  final protocols = value
      .split(RegExp(r'[,|]'))
      .map((part) => part.trim())
      .toList();
  if (protocols.any((part) => part.isEmpty || _controls.hasMatch(part))) {
    throw const FormatException();
  }
  return protocols;
}

_Node? _singBox(_Node source) {
  final fields = _Fields(source);
  try {
    final type = switch (fields.string('type')) {
      'shadowsocks' => 'ss',
      'shadowsocksr' => 'ssr',
      'socks' => 'socks5',
      'hysteria2' => 'hysteria2',
      final value => value,
    };
    const keys = {
      'ss': {'password', 'method'},
      'ssr': {
        'password',
        'method',
        'obfs',
        'obfs_param',
        'protocol',
        'protocol_param',
      },
      'vmess': {
        'uuid',
        'security',
        'alter_id',
        'packet_encoding',
        'global_padding',
        'authenticated_length',
      },
      'vless': {'uuid', 'flow', 'packet_encoding'},
      'trojan': {'password'},
      'anytls': {
        'password',
        'idle_session_check_interval',
        'idle_session_timeout',
        'min_idle_session',
      },
      'hysteria2': {'password', 'up_mbps', 'down_mbps'},
      'tuic': {
        'uuid',
        'password',
        'congestion_control',
        'udp_relay_mode',
        'zero_rtt_handshake',
      },
      'http': {'username', 'password', 'headers'},
      'socks5': {'username', 'password'},
    };
    final supported = keys[type];
    if (supported == null) return null;
    final server = fields.string('server');
    final port = _port(fields.take('server_port'));
    if (port == null || !_validHost(server)) return null;
    final node = <String, dynamic>{
      'type': type,
      'name': fields.string('tag') ?? '$server:$port',
      'server': server,
      'port': port,
      if (type == 'vmess') ...{'cipher': 'auto', 'alterId': 0},
    };
    const aliases = {
      'method': 'cipher',
      'security': 'cipher',
      'alter_id': 'alterId',
      'up_mbps': 'up',
      'down_mbps': 'down',
      'congestion_control': 'congestion-controller',
      'zero_rtt_handshake': 'reduce-rtt',
    };
    for (final key in supported) {
      final value = fields.take(key);
      if (value == null) continue;
      final target = aliases[key] ?? key.replaceAll('_', '-');
      node[target] = switch (key) {
        'up_mbps' ||
        'down_mbps' when value is int && value > 0 => '$value Mbps',
        'alter_id' ||
        'min_idle_session' when value is int && value >= 0 => value,
        'global_padding' ||
        'authenticated_length' ||
        'zero_rtt_handshake' when value is bool => value,
        'headers' when value is Map && _validHeaders(value) => value,
        'password' ||
        'method' ||
        'username' ||
        'uuid' ||
        'security' ||
        'flow' ||
        'obfs' ||
        'obfs_param' ||
        'protocol' ||
        'protocol_param' ||
        'idle_session_check_interval' ||
        'idle_session_timeout' ||
        'congestion_control' ||
        'udp_relay_mode' ||
        'packet_encoding' when value is String => value,
        _ => throw const FormatException(),
      };
    }
    final network = fields.string('network');
    if (network != null && network.isNotEmpty) {
      if (network != 'tcp') return null;
      node['udp'] = false;
    } else if (type != 'http') {
      node['udp'] = true;
    }
    final tfo = fields.boolean('tcp_fast_open');
    if (tfo != null) node['tfo'] = tfo;
    if (type == 'socks5') {
      final version = fields.string('version');
      if (version != null && version != '5') return null;
    }
    if (type == 'hysteria2') {
      final obfs = fields.child('obfs');
      if (obfs != null) {
        final method = obfs.string('type');
        final password = obfs.string('password');
        if (!const {'salamander', 'gecko'}.contains(method) ||
            _nonempty(password) == null ||
            !obfs.done) {
          return null;
        }
        node['obfs'] = method;
        node['obfs-password'] = password;
      }
    }
    final transport = fields.child('transport');
    if (transport != null) {
      if (!const {'vmess', 'vless', 'trojan'}.contains(type)) return null;
      _singBoxTransport(transport, type!, node);
    }
    final tls = fields.child('tls');
    if (tls != null) {
      if (!const {
        'vmess',
        'vless',
        'trojan',
        'http',
        'hysteria2',
        'tuic',
        'anytls',
      }.contains(type)) {
        return null;
      }
      _singBoxTls(tls, type!, node);
    }
    if (const {'trojan', 'hysteria2', 'tuic', 'anytls'}.contains(type) &&
        node['tls'] != true) {
      return null;
    }
    final multiplex = fields.child('multiplex');
    if (multiplex != null &&
        (multiplex.boolean('enabled') == true || !multiplex.done)) {
      return null;
    }
    return fields.done ? node : null;
  } on FormatException {
    return null;
  }
}

void _singBoxTransport(_Fields transport, String type, _Node node) {
  final network = transport.string('type');
  switch (network) {
    case 'ws' || 'httpupgrade':
      final host = network == 'httpupgrade' ? transport.string('host') : null;
      final path = transport.string('path');
      final headers = transport.child('headers')?.remaining ?? {};
      if (!_validHeaders(headers) ||
          (host != null &&
              headers.keys.any((key) => key.toLowerCase() == 'host'))) {
        throw const FormatException();
      }
      final early = network == 'ws'
          ? transport.integer('max_early_data')
          : null;
      final earlyHeader = network == 'ws'
          ? transport.string('early_data_header_name')
          : null;
      node['network'] = network;
      node['ws-opts'] = {
        'path': ?path,
        if (headers.isNotEmpty || host != null)
          'headers': {...headers, 'Host': ?host},
        'max-early-data': ?early,
        'early-data-header-name': ?earlyHeader,
      };
    case 'grpc':
      final service = transport.string('service_name');
      node['network'] = 'grpc';
      node['grpc-opts'] = {'grpc-service-name': ?service};
    default:
      throw const FormatException();
  }
  if (!transport.done || (type == 'trojan' && network == 'httpupgrade')) {
    throw const FormatException();
  }
}

bool _validHeaders(Map<dynamic, dynamic> headers) => headers.values.every(
  (value) =>
      value is String ||
      (value is List &&
          value.isNotEmpty &&
          value.every((item) => item is String)),
);

void _singBoxTls(_Fields tls, String type, _Node node) {
  if (tls.boolean('enabled') != true) {
    if (!tls.done) throw const FormatException();
    return;
  }
  node['tls'] = true;
  final serverName = tls.string('server_name');
  if (serverName != null) {
    node[type == 'vmess' || type == 'vless' ? 'servername' : 'sni'] =
        serverName;
  }
  final insecure = tls.boolean('insecure');
  if (insecure != null) node['skip-cert-verify'] = insecure;
  final alpn = tls.take('alpn');
  if (alpn != null) {
    if (type == 'http' ||
        alpn is! List ||
        alpn.any((item) => _nonempty(item) == null)) {
      throw const FormatException();
    }
    node['alpn'] = alpn;
  }
  final utls = tls.child('utls');
  if (utls != null) {
    if (utls.boolean('enabled') == true) {
      if (type == 'http' || type == 'hysteria2' || type == 'tuic') {
        throw const FormatException();
      }
      node['client-fingerprint'] = utls.string('fingerprint') ?? 'chrome';
    }
    if (!utls.done) throw const FormatException();
  }
  final reality = tls.child('reality');
  if (reality != null) {
    if (reality.boolean('enabled') == true) {
      final publicKey = reality.string('public_key');
      final shortId = reality.string('short_id');
      if (!const {'vmess', 'vless', 'trojan'}.contains(type) ||
          _nonempty(publicKey) == null) {
        throw const FormatException();
      }
      node['reality-opts'] = {'public-key': publicKey, 'short-id': ?shortId};
    }
    if (!reality.done) throw const FormatException();
  }
  if (!tls.done) throw const FormatException();
}

class _Fields {
  _Fields(_Node value) : remaining = Map.of(value);

  final _Node remaining;

  bool get done => remaining.isEmpty;

  Object? take(String key) => remaining.remove(key);

  T? _take<T>(String key) {
    final value = take(key);
    if (value == null || value is T) return value as T?;
    throw const FormatException();
  }

  String? string(String key) => _take<String>(key);
  bool? boolean(String key) => _take<bool>(key);
  int? integer(String key) => _take<int>(key);
  _Fields? child(String key) {
    final value = _take<_Node>(key);
    return value == null ? null : _Fields(value);
  }
}
