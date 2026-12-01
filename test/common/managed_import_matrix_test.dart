import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/common/managed_node_input.dart';
import 'package:fl_clash/common/managed_profile.dart';
import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:test/test.dart';

typedef _Map = Map<String, dynamic>;

const _seed = 0x4d47c0de;
const _copies = 8;
const _uuid = '00000000-0000-4000-8000-000000000001';
const _front = 'front.example.invalid';
final _session = List.filled(68, 'ab').join();
const _realityKey = 'SHbG8EvyDdqrc-BMXJTMtSwVPS7mVZGHN0SjL1yYa1I';
const _wait = Duration(seconds: 10);
const _all = '🚀 节点选择';
const _filtered = 'Matrix Filter';
const _settings = ManagedProfileSettings(
  regionAliasesYaml: '{}',
  regionFlagsYaml: '{}',
  regionSortOrderYaml: '[]',
  templateYaml:
      '''
proxy-groups:
  - {name: $_all, type: select, proxies: [DIRECT]}
  - {name: $_filtered, type: select, filter: '^MX-edge-'}
  - {name: Matrix Static, type: select, proxies: [REJECT]}
rules: ['MATCH,$_all']
''',
);

final class _Row {
  const _Row(this.type, this.fields, this.link, {this.local = false});

  final String type;
  final _Map fields;
  final String Function(_Fixture)? link;
  final bool local;
}

String _url64(String text) => base64Url.encode(utf8.encode(text)).split('=')[0];

final _rows = <String, _Row>{
  'ss-obfs': _Row(
    'ss',
    {
      'cipher': 'aes-128-gcm',
      'password': 'matrix-pw',
      'plugin': 'obfs',
      'plugin-opts': {'mode': 'tls', 'host': _front},
    },
    (f) =>
        'ss://${_url64('aes-128-gcm:matrix-pw')}@${f.authority}'
        '?plugin=obfs-local%3Bobfs%3Dtls%3Bobfs-host%3D$_front#${f.fragment}',
  ),
  'ssr': _Row(
    'ssr',
    {
      'cipher': 'aes-128-cfb',
      'password': 'matrix-pw',
      'protocol': 'origin',
      'obfs': 'plain',
    },
    (f) =>
        'ssr://${_url64('${f.authority}:origin:aes-128-cfb:plain:'
        '${_url64('matrix-pw')}/?remarks=${_url64(f.name)}')}',
  ),
  'vmess-ws': _Row(
    'vmess',
    {
      'uuid': _uuid,
      'cipher': 'auto',
      'tls': true,
      'network': 'ws',
      'ws-opts': {
        'path': '/matrix-ws',
        'headers': {'Host': _front},
        'max-early-data': 1024,
        'early-data-header-name': 'Sec-WebSocket-Protocol',
      },
    },
    (f) =>
        'vmess://${base64.encode(utf8.encode(jsonEncode({'v': '2', 'ps': f.name, 'add': f.host, 'port': 443, 'id': _uuid, 'aid': 0, 'net': 'ws', 'tls': 'tls', 'host': _front, 'path': '/matrix-ws?ed=1024'})))}',
  ),
  'vmess-grpc': _Row('vmess', {
    'uuid': _uuid,
    'cipher': 'auto',
    'network': 'grpc',
    'tls': true,
    'grpc-opts': {'grpc-service-name': 'matrix-vmess'},
  }, (f) => f.vmess('grpc', 'matrix-vmess')),
  'vmess-h2': _Row('vmess', {
    'uuid': _uuid,
    'cipher': 'auto',
    'network': 'h2',
    'tls': true,
    'h2-opts': {
      'path': '/matrix-vmess',
      'host': [_front],
    },
  }, (f) => f.vmess('h2', '/matrix-vmess')),
  'vless-ws': _Row('vless', {
    'uuid': _uuid,
    'network': 'ws',
    'tls': true,
    'ws-opts': {
      'path': '/matrix-vless',
      'headers': {'Host': _front},
    },
  }, (f) => f.vless('type=ws&security=tls&path=%2Fmatrix-vless&host=$_front')),
  'vless-grpc': _Row('vless', {
    'uuid': _uuid,
    'network': 'grpc',
    'tls': true,
    'grpc-opts': {'grpc-service-name': 'matrix-vless'},
  }, (f) => f.vless('type=grpc&security=tls&serviceName=matrix-vless')),
  'vless-tcp': _Row('vless', {
    'uuid': _uuid,
    'network': 'tcp',
    'tls': true,
    'flow': 'xtls-rprx-vision',
    'servername': _front,
  }, (f) => f.vless('security=tls&sni=$_front&flow=xtls-rprx-vision')),
  'vless-http': _Row(
    'vless',
    {
      'uuid': _uuid,
      'network': 'http',
      'http-opts': {
        'method': 'GET',
        'path': ['/matrix-http'],
        'headers': {
          'Host': [_front],
        },
      },
    },
    (f) => f.vless(
      'type=tcp&headerType=http&method=GET&path=%2Fmatrix-http&host=$_front',
    ),
  ),
  'vless-h2': _Row('vless', {
    'uuid': _uuid,
    'network': 'h2',
    'tls': true,
    'h2-opts': {
      'path': '/matrix-h2',
      'host': [_front],
    },
  }, (f) => f.vless('type=http&security=tls&path=%2Fmatrix-h2&host=$_front')),
  'vless-upgrade': _Row('vless', {
    'uuid': _uuid,
    'network': 'httpupgrade',
    'ws-opts': {
      'path': '/matrix-up',
      'headers': {'Host': _front},
      'v2ray-http-upgrade-fast-open': true,
    },
  }, (f) => f.vless('type=httpupgrade&path=%2Fmatrix-up&host=$_front&ed=1')),
  'vless-xhttp': _Row(
    'vless',
    {
      'uuid': _uuid,
      'network': 'xhttp',
      'tls': true,
      'xhttp-opts': {'path': '/matrix-x', 'host': _front, 'mode': 'stream-one'},
    },
    (f) => f.vless(
      'type=xhttp&security=tls&path=%2Fmatrix-x&host=$_front&mode=stream-one',
    ),
  ),
  'flat-reality': _Row(
    'vless',
    {
      'uuid': _uuid,
      'network': 'xhttp',
      'tls': true,
      'servername': _front,
      'client-fingerprint': 'chrome',
      'reality-opts': {'public-key': _realityKey, 'short-id': '00a1'},
      'xhttp-opts': {'path': '/flat', 'host': _front, 'mode': 'stream-one'},
    },
    (f) => f.vless(
      'type=xhttp&security=reality&sni=$_front&fp=chrome&pbk=$_realityKey&sid=00a1&path=%2Fflat&host=$_front&mode=stream-one',
    ),
  ),
  'flat-x365': _Row(
    'vless',
    {
      'uuid': '$_uuid#x365',
      'network': 'xhttp',
      'tls': true,
      'servername': _front,
      'client-fingerprint': 'chrome',
      'reality-opts': {'public-key': _realityKey, 'short-id': '00a1'},
      'xhttp-opts': {'path': '/flat', 'host': _front, 'mode': 'packet-up'},
    },
    (f) => f.vless(
      'type=xhttp&security=reality&sni=$_front&fp=chrome&pbk=$_realityKey&sid=00a1&path=%2Fflat&host=$_front&mode=packet-up',
      user: '$_uuid#x365',
    ),
  ),
  'x365-marker': _Row(
    'vless',
    {
      'uuid': '$_uuid#x365',
      'network': 'xhttp',
      'tls': true,
      'xhttp-opts': {'path': '/matrix-365', 'mode': 'packet-up'},
    },
    (f) => f.vless(
      'type=xhttp&security=tls&path=%2Fmatrix-365&mode=packet-up',
      user: '$_uuid#x365',
    ),
  ),
  'x365-direct': _Row(
    'x365',
    {
      'uuid': _uuid,
      'network': 'grpc',
      'grpc-opts': {'grpc-service-name': 'matrix-365'},
    },
    (f) =>
        'x365://$_uuid@${f.authority}?type=grpc&serviceName=matrix-365#${f.fragment}',
  ),
  'trojan-grpc': _Row(
    'trojan',
    {
      'password': 'matrix-pw',
      'network': 'grpc',
      'sni': _front,
      'grpc-opts': {'grpc-service-name': 'matrix-service'},
      'alpn': ['h2'],
    },
    (f) =>
        'trojan://matrix-pw@${f.authority}'
        '?type=grpc&serviceName=matrix-service&sni=$_front&alpn=h2#${f.fragment}',
  ),
  'viewturbo': _Row(
    'ss',
    {'cipher': 'chacha20-ietf-poly1305', 'password': 'matrix-pw#VT'},
    (f) =>
        'ss://${_url64('chacha20-ietf-poly1305:matrix-pw#VT')}@${f.authority}#${f.fragment}',
  ),
  'shanlian': _Row(
    'anytls',
    {'password': '${_session.substring(0, 64)}#SL', 'sni': _front},
    (f) =>
        'anytls://${_session.substring(0, 64)}%23SL@${f.authority}?sni=$_front#${f.fragment}',
  ),
  'fastup': _Row(
    'trojan',
    {'password': 'matrix-pw#fastup', 'mpw': 'matrix-mpw', 'sni': _front},
    (f) =>
        'trojan://matrix-pw%23fastup@${f.authority}?mpw=matrix-mpw&sni=$_front#${f.fragment}',
  ),
  'hysteria': _Row(
    'hysteria',
    {'protocol': 'udp', 'up': '10', 'down': '20', 'sni': _front},
    (f) =>
        'hysteria://${f.authority}?protocol=udp&up=10&down=20&peer=$_front#${f.fragment}',
  ),
  'hy2-hop': _Row(
    'hysteria2',
    {
      'password': 'matrix-pw',
      'ports': '443,8443-8445',
      'sni': _front,
      'obfs': 'salamander',
      'obfs-password': 'matrix-obfs',
    },
    (f) =>
        'hy2://matrix-pw@${f.authority},8443-8445/'
        '?sni=$_front&obfs=salamander&obfs-password=matrix-obfs#${f.fragment}',
  ),
  'tuic': _Row(
    'tuic',
    {
      'uuid': _uuid,
      'password': 'matrix-pw',
      'alpn': ['h3'],
      'congestion-controller': 'bbr',
      'udp-relay-mode': 'native',
    },
    (f) =>
        'tuic://$_uuid:matrix-pw@${f.authority}'
        '?alpn=h3&congestion_control=bbr&udp_relay_mode=native#${f.fragment}',
  ),
  'anytls': _Row('anytls', {
    'password': 'matrix-pw',
    'sni': _front,
    'udp': true,
  }, (f) => 'anytls://matrix-pw@${f.authority}?sni=$_front#${f.fragment}'),
  'mieru': _Row(
    'mieru',
    {'username': 'fixture', 'password': 'matrix-pw', 'transport': 'TCP'},
    (f) =>
        'mierus://fixture:matrix-pw@${f.host}?port=443&protocol=TCP#${f.fragment}',
  ),
  'https': _Row('http', {
    'username': 'fixture',
    'password': 'matrix-pw',
    'tls': true,
  }, (f) => 'https://fixture:matrix-pw@${f.authority}#${f.fragment}'),
  'socks5': _Row('socks5', {
    'username': 'fixture',
    'password': 'matrix-pw',
  }, (f) => 'socks5h://fixture:matrix-pw@${f.authority}#${f.fragment}'),
  'blackstone': _Row(
    'xhttp',
    {
      'cipher': 'aes-128-ctr',
      'auth': 'ff',
      'sess': _session,
      'udp-over-tcp': true,
      'xhttp-opts': {'path': '/legacy'},
    },
    (f) =>
        'xhttp://${f.authority}?cipher=aes-128-ctr&auth=ff'
        '&sess=$_session&udp-over-tcp=1&path=%2Flegacy#${f.fragment}',
    local: true,
  ),
  'heysocks': _Row(
    'xhttp',
    {
      'udp': true,
      'udp-over-tcp': true,
      'udp-over-tcp-version': 2,
      'auth': 'ff',
      'fake-net': {'tcp': _session, 'udp': '00'},
    },
    (f) =>
        'heysocks://[${f.host}]:443?udp_over_tcp=1&udp_over_tcp_version=2'
        '&fake_net_tcp=$_session&fake_net_udp=00&auth=ff#${f.fragment}',
    local: true,
  ),
  'ninja-ws': _Row(
    'ninja',
    {
      'method': 'aes-128-gcm',
      'password': 'matrix-pw',
      'node_password': 'matrix-node-pw',
      'network': 'ws',
      'tls': true,
      'ws-opts': {
        'path': '/matrix-ninja',
        'headers': {'Host': _front},
      },
    },
    (f) =>
        'ninja://${f.authority}?_clash_opts=${_url64(jsonEncode(f.json))}#${f.fragment}',
    local: true,
  ),
};

final class _Fixture {
  _Fixture(this.label, this.id, this.edge) : row = _rows[label]!;

  final String label;
  final int id;
  final bool edge;
  final _Row row;

  String get name => 'MX-${edge ? 'edge' : 'base'}-$label-$id 节点>>';
  String get host => label == 'heysocks'
      ? '2001:db8::${(id + 1).toRadixString(16)}'
      : 'node-$id.example.invalid';
  String get authority => '$host:443';
  String get fragment => Uri.encodeComponent(name);
  String vmess(String network, String path) =>
      'vmess://${base64.encode(utf8.encode(jsonEncode({'v': '2', 'ps': name, 'add': host, 'port': 443, 'id': _uuid, 'aid': 0, 'net': network, 'tls': 'tls', 'host': _front, 'path': path})))}';

  String vless(String query, {String user = _uuid}) =>
      'vless://$user@$authority?$query#$fragment';

  _Map get json => {
    'name': name,
    'type': row.type,
    'server': host,
    'port': 443,
    ...row.fields,
    if (label == 'heysocks') 'gateway': '[$host]:443',
  };

  _Map get jsonInput => switch (label) {
    'flat-reality' || 'flat-x365' => {
      'name': name,
      'type': 'xhttp',
      'server': host,
      'port': 443,
      'uuid': label == 'flat-x365' ? '$_uuid%23x365' : _uuid,
      'security': 'reality',
      'encryption': 'none',
      'sni': _front,
      'fp': 'chrome',
      'pbk': _realityKey,
      'sid': '00a1',
      'packetEncoding': 'xudp',
      ...row.fields['xhttp-opts'] as _Map,
    },
    _ => json,
  };

  String get linkName => label == 'mieru' ? '$name:443/TCP' : name;
  String get link => row.link!(this);
}

Future<String> _evaluate({
  required String script,
  required String config,
}) async {
  final dir = await Directory.systemTemp.createTemp('mg-matrix-js-');
  try {
    final file = await File('${dir.path}/convert.js').writeAsString('''
$script
console.log(JSON.stringify(main(JSON.parse(${jsonEncode(config)}))));
''');
    final result = await Process.run(
      Platform.environment['MG_TEST_JS'] ?? 'node',
      [file.path],
    );
    if (result.exitCode != 0) {
      throw StateError('JS runner exited ${result.exitCode}');
    }
    return result.stdout as String;
  } finally {
    await dir.delete(recursive: true);
  }
}

// Apply builds outbounds without starting the engine or running health checks.
final class _Concord {
  _Concord(this.socket, this.executable) : bytes = StreamIterator(socket);

  final Socket socket;
  final String executable;
  final StreamIterator<Uint8List> bytes;
  final List<int> buffer = [];
  int requestId = 0;

  static Future<_Concord> launch(String executable, Directory dir) async {
    final address = '${dir.path}/core.sock';
    final listener = await ServerSocket.bind(
      InternetAddress(address, type: InternetAddressType.unix),
      0,
    );
    addTearDown(listener.close);
    final connected = listener.first;
    final process = await Process.start(
      executable,
      [address],
      environment: {'TOKIO_WORKER_THREADS': '2'},
    );
    final stderr = process.stderr.transform(utf8.decoder).join();
    final stdout = process.stdout.drain<void>();
    addTearDown(() async {
      try {
        await process.exitCode.timeout(_wait);
      } on TimeoutException {
        process.kill();
        await process.exitCode.timeout(_wait);
      } finally {
        await stderr;
        await stdout;
      }
    });
    const token = '0123456789abcdef0123456789abcdef';
    process.stdin.writeln(token);
    await process.stdin.close();
    final socket = await Future.any([
      connected,
      process.exitCode.then<Socket>((code) async {
        throw StateError(
          'Concord exited $code before test IPC connected: ${await stderr}',
        );
      }),
    ]).timeout(_wait);
    final core = _Concord(socket, executable);
    addTearDown(() async {
      socket.destroy();
      await core.bytes.cancel();
    });
    final handshake = IpcHandshake(token);
    await core.send(handshake.receive(await core.receive())!);
    handshake.receive(await core.receive());
    expect(handshake.isComplete, isTrue);
    await core.call('core.hello', {
      'protocol': {'min': 1, 'max': 1},
      'client': {'name': 'managed-import-matrix', 'version': '1'},
    });
    await core.call('core.init', {'home': dir.path});
    return core;
  }

  Future<void> send(List<int> payload) async {
    final header = ByteData(4)..setUint32(0, payload.length, Endian.little);
    socket.add([...header.buffer.asUint8List(), ...payload]);
    await socket.flush().timeout(_wait);
  }

  Future<Uint8List> receive() async {
    await fill(4);
    final length = ByteData.sublistView(
      Uint8List.fromList(buffer.take(4).toList()),
    ).getUint32(0, Endian.little);
    await fill(4 + length);
    final payload = Uint8List.fromList(buffer.sublist(4, 4 + length));
    buffer.removeRange(0, 4 + length);
    return payload;
  }

  Future<void> fill(int length) async {
    while (buffer.length < length) {
      if (!await bytes.moveNext().timeout(_wait)) {
        throw StateError('Concord closed its IPC connection');
      }
      buffer.addAll(bytes.current);
    }
  }

  Future<_Map> call(String method, _Map params) async {
    final id = ++requestId;
    await send(
      utf8.encode(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          'method': method,
          'params': params,
        }),
      ),
    );
    final reply = jsonDecode(utf8.decode(await receive())) as _Map;
    expect(reply['id'], id, reason: method);
    expect(reply['error'], isNull, reason: method);
    return reply['result'] as _Map;
  }

  Future<List<_Map>> decode(String link) async {
    final reply = await call('convert.decodeLinks', {
      'lines': [link],
    });
    return ((reply['results'] as List).single as List).cast<_Map>();
  }

  Future<List<Object?>> issues(List<_Map> nodes) async =>
      (await call('validate.proxies', {'proxies': nodes}))['issues'] as List;
}

enum _Encoding {
  plain,
  standard64,
  url64;

  String wrap(String text) {
    if (this == plain) return text;
    final bytes = utf8.encode(text);
    final standard = base64.encode(bytes);
    if (this == url64) {
      final safe = _url64(text);
      expect(
        safe,
        matches(RegExp(r'[-_]')),
        reason: 'exercise URL-safe alphabet',
      );
      expect(safe, isNot(standard));
      return safe;
    }
    return RegExp(
      r'.{1,76}',
    ).allMatches(standard).map((m) => m[0]).join('\r\n');
  }
}

void _expectFields(_Map actual, _Map expected, String path) {
  for (final field in expected.entries) {
    final key = field.key;
    final value = field.value;
    if (value is _Map) {
      expect(actual[key], isA<_Map>(), reason: '$path.$key');
      _expectFields(actual[key] as _Map, value, '$path.$key');
    } else {
      expect(actual[key], value, reason: '$path.$key');
    }
  }
}

Future<void> _verify({
  required _Concord core,
  required ManagedConversionRuntime runtime,
  required String text,
  required List<_Fixture> expected,
  required bool links,
}) async {
  final calls = <String>[];
  final failures = <Object>[];
  final input = await readManagedNodeInput(text, (link) async {
    calls.add(link);
    try {
      return await core.decode(link);
    } on Object catch (error) {
      failures.add(error);
      rethrow;
    }
  }, runtime: runtime);
  expect(failures, isEmpty, reason: 'reader must not swallow harness failures');
  expect(
    calls,
    links
        ? [
            for (final fixture in expected)
              if (!fixture.row.local)
                fixture.link
                    .replaceFirst('$_uuid#x365@', '$_uuid%23x365@')
                    .replaceFirst(RegExp('^x365://'), 'vless://'),
          ]
        : isEmpty,
    reason: 'exact native dispatch, order and X365 rewrite',
  );
  expect(input.skipped, 0);
  expect(input.nodes, hasLength(expected.length));
  final names = [
    for (final fixture in expected) links ? fixture.linkName : fixture.name,
  ];
  expect(input.nodes.map((n) => n['name']), names);
  for (final (index, fixture) in expected.indexed) {
    final actual = Map<String, dynamic>.of(input.nodes[index]);
    if (links && actual['port'] is String) {
      actual['port'] = int.tryParse(actual['port'] as String);
    }
    _expectFields(actual, {
      ...fixture.json,
      'name': names[index],
    }, names[index]);
  }
  for (var offset = 0; offset < input.nodes.length; offset += 64) {
    final batch = input.nodes.skip(offset).take(64).toList();
    expect(
      await core.issues(batch),
      isEmpty,
      reason: 'native validation, offset $offset',
    );
  }

  final config = appendManagedProfile(
    proxies: input.nodes,
    settings: _settings,
  );
  final saved = (config['proxies'] as List).cast<_Map>();
  expect(
    saved,
    input.nodes,
    reason: 'profile keeps every node and transport field',
  );
  final groups = {
    for (final group in (config['proxy-groups'] as List).cast<_Map>())
      group['name']: group['proxies'],
  };
  final filtered = [
    for (final (index, fixture) in expected.indexed)
      if (fixture.edge) names[index],
  ];
  expect(groups, {
    _all: ['DIRECT', ...names],
    _filtered: filtered.isEmpty ? ['REJECT'] : filtered,
    'Matrix Static': ['REJECT'],
  });

  await _checkProfile(core, config, groups);
}

Future<void> _checkProfile(
  _Concord core,
  ManagedProfileConfig config,
  Map<Object?, Object?> expectedGroups, {
  bool private = false,
}) async {
  final dir = await Directory.systemTemp.createTemp('mg-matrix-profile-');
  try {
    final file = await File(
      '${dir.path}/input.yaml',
    ).writeAsString(encodeManagedProfileYaml(config));
    final result = await Process.run(core.executable, ['-t', '-c', file.path]);
    expect(
      result.exitCode,
      0,
      reason: private
          ? 'private profile check'
          : '${result.stdout}${result.stderr}',
    );
    final report = jsonDecode(result.stdout as String) as _Map;
    final warnings = (report['warnings'] as List).cast<_Map>();
    const reject = {
      'proxy_quarantined',
      'group_members_dropped',
      'group_refused',
    };
    expect(
      warnings.where((warning) => reject.contains(warning['code'])),
      isEmpty,
    );
    final applied = await core.call('config.apply', {
      'profile': {'path': file.path},
    });
    expect(
      (applied['warnings'] as List).cast<_Map>().where(
        (warning) => reject.contains(warning['code']),
      ),
      isEmpty,
      reason: 'native outbound construction and group assembly',
    );
    final active = await core.call('proxy.groups', {});
    final groups = {
      for (final group in (active['groups'] as List).cast<_Map>())
        group['name']: group['all'],
    };
    for (final entry in expectedGroups.entries) {
      if (private) {
        expect(
          (groups[entry.key] as List?)?.length,
          (entry.value as List).length,
        );
        expect(
          const DeepCollectionEquality().equals(groups[entry.key], entry.value),
          isTrue,
          reason: 'private profile group membership',
        );
      } else {
        expect(
          groups[entry.key],
          entry.value,
          reason: 'active group ${entry.key}',
        );
      }
    }
  } finally {
    await dir.delete(recursive: true);
  }
}

void main() {
  final executable = Platform.environment['MG_TEST_CONCORD'];
  final privateJson = Platform.environment['MG_TEST_NODE_JSON'];
  group(
    'managed mixed import (seed 0x${_seed.toRadixString(16)})',
    () {
      late _Concord core;
      late ManagedConversionRuntime runtime;
      setUpAll(() async {
        final dir = await Directory.systemTemp.createTemp('mg-matrix-');
        addTearDown(() => dir.delete(recursive: true));
        core = await _Concord.launch(File(executable!).absolute.path, dir);
        runtime = ManagedConversionRuntime(
          File(managedConversionAsset).readAsStringSync(),
          _evaluate,
        );
      });

      test(
        'native guard rejects malformed shares and unsupported node maps',
        () async {
          expect(await core.decode('ss://not-a-share'), isEmpty);
          final issues = await core.issues([
            _Fixture('socks5', 0, false).json,
            {
              'name': 'Invalid fixture',
              'type': 'unsupported-matrix',
              'server': 'none.invalid',
              'port': 443,
            },
          ]);
          expect(issues, [containsPair('index', 1)]);
        },
      );

      if (privateJson != null) {
        test(
          'private flat X365 sample reaches the active selector in all formats',
          () async {
            final raw = await File(privateJson).readAsString();
            final source = (jsonDecode(raw) as List).cast<_Map>();
            expect(source.length, 38);
            final links = source
                .map((node) {
                  final query = Uri(
                    queryParameters: {
                      for (final key in [
                        'security',
                        'encryption',
                        'flow',
                        'fp',
                        'host',
                        'mode',
                        'packetEncoding',
                        'path',
                        'pbk',
                        'sid',
                        'sni',
                      ])
                        if (node[key] is String) key: node[key] as String,
                      'type': 'xhttp',
                    },
                  ).query;
                  final server = node['server'] as String;
                  final host = server.contains(':') ? '[$server]' : server;
                  return 'vless://${node['uuid']}@$host:${node['port']}?$query#${Uri.encodeComponent(node['name'] as String)}';
                })
                .join('\n');
            for (final (format, text) in [
              ('JSON', raw),
              ('links', links),
              ('Base64 JSON', base64.encode(utf8.encode(raw))),
              ('Base64URL links', _url64(links)),
            ]) {
              final input = await readManagedNodeInput(
                text,
                core.decode,
                runtime: runtime,
              );
              expect(input.skipped, 0, reason: format);
              expect(input.nodes.length, source.length, reason: format);
              expect(
                (await core.issues(input.nodes)).length,
                0,
                reason: format,
              );
              for (final (index, node) in input.nodes.indexed) {
                final original = source[index];
                final options = node['xhttp-opts'] as Map?;
                final reality = node['reality-opts'] as Map?;
                expect(
                  node['type'] == 'vless' &&
                      node['network'] == 'xhttp' &&
                      node['uuid'] == original['uuid'] &&
                      node['tls'] == true &&
                      node['servername'] == original['sni'] &&
                      node['client-fingerprint'] == original['fp'] &&
                      reality?['public-key'] == original['pbk'] &&
                      reality?['short-id'] == original['sid'] &&
                      options?['host'] == original['host'] &&
                      options?['path'] == original['path'] &&
                      options?['mode'] == original['mode'],
                  isTrue,
                  reason: '$format field check #$index',
                );
              }
              final config = appendManagedProfile(proxies: input.nodes);
              final selector = (config['proxy-groups'] as List)
                  .cast<_Map>()
                  .singleWhere((group) => group['name'] == _all);
              expect(
                (selector['proxies'] as List).length,
                source.length,
                reason: format,
              );
              final local = <String, dynamic>{
                'proxies': config['proxies'],
                'proxy-groups': [selector],
                'rules': ['MATCH,$_all'],
              };
              await _checkProfile(core, local, {
                _all: selector['proxies'],
              }, private: true);
            }
          },
        );
      }

      for (final label in _rows.keys) {
        final fixture = _Fixture(label, 0, false);
        for (final encoding in [_Encoding.plain, _Encoding.standard64]) {
          if (fixture.row.link != null) {
            test(
              '$label ${encoding.name} standalone share',
              () => _verify(
                core: core,
                runtime: runtime,
                text: encoding.wrap(fixture.link),
                expected: [fixture],
                links: true,
              ),
            );
          }
          test(
            '$label ${encoding.name} standalone JSON map',
            () => _verify(
              core: core,
              runtime: runtime,
              text: encoding.wrap(jsonEncode(fixture.jsonInput)),
              expected: [fixture],
              links: false,
            ),
          );
        }
      }

      final rng = Random(_seed);
      final mixed = [
        for (var copy = 0; copy < _copies; copy++)
          for (final (index, label) in _rows.keys.indexed)
            _Fixture(label, copy * _rows.length + index, copy.isEven),
      ]..shuffle(rng);
      final shares = mixed
          .where((fixture) => fixture.row.link != null)
          .toList();
      for (final encoding in _Encoding.values) {
        test('${encoding.name} mixed shares (${shares.length})', () {
          final raw =
              '${shares.map((fixture) => fixture.link).join('\r\n')}\r\n# >>>???';
          return _verify(
            core: core,
            runtime: runtime,
            text: encoding.wrap(raw),
            expected: shares,
            links: true,
          );
        });
        test('${encoding.name} mixed JSON maps (${mixed.length})', () {
          final raw = jsonEncode({
            'proxies': [for (final fixture in mixed) fixture.jsonInput],
          });
          return _verify(
            core: core,
            runtime: runtime,
            text: encoding.wrap(raw),
            expected: mixed,
            links: false,
          );
        });
      }

      final variants = <String, List<String>>{};
      for (final entry in _rows.entries) {
        if (entry.value.link == null) continue;
        variants.putIfAbsent(entry.value.type, () => []).add(entry.key);
      }
      final randomized = [
        for (var i = 0; i < 128; i++)
          for (final choices in [
            variants.values.elementAt(rng.nextInt(variants.length)),
          ])
            _Fixture(
              choices[rng.nextInt(choices.length)],
              1000 + i,
              rng.nextBool(),
            ),
      ];
      for (final encoding in _Encoding.values) {
        test('${encoding.name} randomized protocol and transport (128)', () {
          final links = encoding != _Encoding.standard64;
          final raw = links
              ? '${randomized.map((fixture) => fixture.link).join('\n')}\n# >>>???'
              : jsonEncode([
                  for (final fixture in randomized) fixture.jsonInput,
                ]);
          return _verify(
            core: core,
            runtime: runtime,
            text: encoding.wrap(raw),
            expected: randomized,
            links: links,
          );
        });
      }
    },
    skip: executable == null || executable.isEmpty
        ? 'Set MG_TEST_CONCORD to the host Concord binary built from the pinned, patched checkout.'
        : false,
  );
}
