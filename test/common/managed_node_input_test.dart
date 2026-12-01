import 'dart:convert';

import 'package:fl_clash/common/managed_node_input.dart';
import 'package:test/test.dart';

const _uuid = '00000000-0000-4000-8000-000000000001';
const _http = {
  'name': 'example',
  'type': 'http',
  'server': 'node.example',
  'port': 8080,
};

Future<List<Map<String, dynamic>>> _unexpected(String _) async {
  fail('This input must be handled locally');
}

void main() {
  test(
    'Blackstone legacy URI keeps gateway, flags and nested fields',
    () async {
      final token = List.filled(68, 'ab').join();
      final input = await readManagedNodeInput('''
heysocks://[2001:db8::1]:443?fake_net_tcp=$token&fake_net_udp=00&auth=ff&udp_over_tcp=1&udp_over_tcp_version=2#Legacy
heysocks://node.example:443?fake_net_tcp=$token&fake-net-tcp=00&auth=ff
''', _unexpected);
      expect(input.skipped, 1);
      expect(input.nodes.single, {
        'name': 'Legacy',
        'type': 'xhttp',
        'server': '2001:db8::1',
        'port': 443,
        'gateway': '[2001:db8::1]:443',
        'auth': 'ff',
        'udp': true,
        'udp-over-tcp': true,
        'udp-over-tcp-version': 2,
        'fake-net': {'tcp': token, 'udp': '00'},
      });
    },
  );

  test('HTTP proxy port is explicit even when it is the default', () async {
    final input = await readManagedNodeInput(
      '''
http://node.example:80#Proxy
https://node.example
''',
      (link) async => [
        {..._http, 'port': 80},
      ],
    );
    expect(input.skipped, 1);
    expect(input.nodes.single['port'], 80);
  });

  test('BOM, whitespace, CRLF, comments and mixed native failures', () async {
    final calls = <String>[];
    final input = await readManagedNodeInput(
      '\uFEFF # comment\r\n  ss://synthetic#one  \r\n'
      'broken text\r\n; comment\n// comment\r'
      'vmess://invalid\nss://invalid\nunknown://local.example:42\nss://synthetic#two\n',
      (link) async {
        calls.add(link);
        if (link == 'vmess://invalid') {
          throw const FormatException('raw data must stay private');
        }
        if (link == 'ss://invalid') return [];
        return [
          {..._http, 'name': link.split('#').last},
        ];
      },
    );
    expect(calls, [
      'ss://synthetic#one',
      'vmess://invalid',
      'ss://invalid',
      'ss://synthetic#two',
    ]);
    expect(input.nodes.map((node) => node['name']), ['one', 'two']);
    expect(input.skipped, 4);
  });

  test('normalizes raw X365 only in an unambiguous authority', () async {
    const raw = 'vless://$_uuid#x365@[2001:db8::1]:443?type=xhttp#name';
    const escaped = 'vless://$_uuid%23x365@[2001:db8::1]:443?type=xhttp#name';
    const twice = 'vless://$_uuid%2523x365@node.example:443?type=xhttp#name';
    const fragment = 'vless://$_uuid@node.example:443?type=xhttp#x365@label:8';
    const ambiguous = 'vless://not-a-uuid#x365@node.example:443?type=xhttp';
    const malformed = 'vless://$_uuid#x365@node.example:99999?type=xhttp';
    final calls = <String>[];
    final input = await readManagedNodeInput(
      [raw, escaped, twice, fragment, ambiguous, malformed].join('\n'),
      (link) async {
        calls.add(link);
        final userInfo = Uri.parse(link).userInfo;
        if (userInfo.isEmpty) return [];
        return [
          {
            ..._http,
            'type': 'vless',
            'uuid': Uri.decodeComponent(userInfo),
            'network': 'xhttp',
          },
        ];
      },
    );
    expect(calls, [escaped, escaped, twice, fragment, ambiguous, malformed]);
    expect(input.nodes.map((node) => node['uuid']), [
      '$_uuid#x365',
      '$_uuid#x365',
      '$_uuid%23x365',
      _uuid,
    ]);
    expect(input.skipped, 2);
  });

  test('accepts wrapped standard and unpadded URL-safe UTF-8 base64', () async {
    const text = '\uFEFFss://synthetic#节点ÿ😀\nnot a node';
    final standard = base64.encode(utf8.encode(text));
    final safe = base64Url.encode(utf8.encode(text)).replaceAll('=', '');
    expect(safe, isNot(standard));
    for (final encoded in [
      '${standard.substring(0, 20)}\r\n${standard.substring(20)}',
      safe,
    ]) {
      final input = await readManagedNodeInput(encoded, (link) async {
        expect(link, 'ss://synthetic#节点ÿ😀');
        return [_http];
      });
      expect(input.nodes, [_http]);
      expect(input.skipped, 1);
    }
    final invalid = await readManagedNodeInput(
      base64.encode([255]),
      _unexpected,
    );
    expect(invalid.nodes, isEmpty);
    expect(invalid.skipped, 1);
  });

  test(
    'structured Clash documents keep nested and unknown MG fields intact',
    () async {
      const yaml =
          '''
proxies:
  - {name: 365, type: vless, server: node.example, port: 443, uuid: '$_uuid#x365',
     network: xhttp, xhttp-opts: {host: cdn.example, headers: {Host: cdn.example}, mode: stream-one,
     extra: {xPaddingBytes: '10-20'}}, udp: false}
  - {name: Blackstone, type: xhttp, gateway: 'node.example:443', fake-net: {tcp: fixture},
     auth: test-auth, udp-over-tcp-version: 2}
  - {name: FastUP, type: trojan, server: node.example, port: '443', password: 'test#fastup',
     mpw: 123, npw: '001', smux: {enabled: true, protocol: h2mux}}
  - {name: bad, type: trojan, server: node.example, port: 65536}
  - {name: Tunnel, type: wireguard, private-key: fixture, peers: [{server: node.example, port: 443}]}
rules: [MATCH,DIRECT]
''';
      final input = await readManagedNodeInput(
        yaml.replaceFirst('name: 365', "name: '365'"),
        _unexpected,
      );
      expect(input.skipped, 1);
      expect(input.nodes.map((node) => node['name']), [
        '365',
        'Blackstone',
        'FastUP',
        'Tunnel',
      ]);
      expect(input.nodes[0]['uuid'], '$_uuid#x365');
      expect(input.nodes[0]['xhttp-opts'], {
        'host': 'cdn.example',
        'headers': {'Host': 'cdn.example'},
        'mode': 'stream-one',
        'extra': {'xPaddingBytes': '10-20'},
      });
      expect(input.nodes[1]['fake-net'], {'tcp': 'fixture'});
      expect(input.nodes[2], {
        'name': 'FastUP',
        'type': 'trojan',
        'server': 'node.example',
        'port': '443',
        'password': 'test#fastup',
        'mpw': 123,
        'npw': '001',
        'smux': {'enabled': true, 'protocol': 'h2mux'},
      });
      expect(jsonDecode(jsonEncode(input.nodes)), input.nodes);
    },
  );

  test('accepts bare YAML sequences and JSON node and link wrappers', () async {
    final yaml = await readManagedNodeInput('''
- name: local
  type: http
  server: node.example
  port: 8080
- [42, false]
''', _unexpected);
    expect(yaml.nodes, [
      {..._http, 'name': 'local'},
    ]);
    expect(yaml.skipped, 2);
    final input = await readManagedNodeInput(
      jsonEncode({
        'data': {
          'nodes': [_http, null],
          'links': ['ss://synthetic'],
        },
      }),
      (link) async {
        expect(link, 'ss://synthetic');
        return [
          {..._http, 'name': 'second'},
        ];
      },
    );
    expect(input.nodes.map((node) => node['name']), ['example', 'second']);
    expect(input.skipped, 1);
  });

  test('invalid envelopes do not fall back to their lossy links', () async {
    final envelope = base64Url
        .encode(
          utf8.encode(
            jsonEncode({
              'name': 'wrapped',
              'type': 'trojan',
              'server': 'node.example',
              'port': 443,
              'password': 'sample#fastup',
              'mpw': 'fixture',
              'smux': {'enabled': false},
            }),
          ),
        )
        .replaceAll('=', '');
    final input = await readManagedNodeInput('''
    trojan://sample@node.example:443?_clash_opts=$envelope#%F0%9F%87%AD%F0%9F%87%B0%20override
    vless://$_uuid@node.example:443?_clash_opts=$envelope
    trojan://sample@node.example:443?_clash_opts=YQ
    trojan://sample@node.example:443?_clash_opts=$envelope&_clash_opts=$envelope
''', _unexpected);
    expect(input.skipped, 3);
    expect(input.nodes.single, {
      'name': '🇭🇰 override',
      'type': 'trojan',
      'server': 'node.example',
      'port': 443,
      'password': 'sample#fastup',
      'mpw': 'fixture',
      'smux': {'enabled': false},
    });
  });

  test('Blackstone decodes only the fragment component once', () async {
    const name = '🇵🇱波兰 + 100% %2F';
    final fragment = Uri.encodeComponent(name).replaceAll('%2B', '+');
    final input = await readManagedNodeInput(
      'xhttp://node.example:443?gateway=edge.example%3A1443'
      '&password=fixture%2523&sess=a%2Bb&auth=c%2523'
      '&path=%2Fedge%252Froute#$fragment',
      _unexpected,
    );
    expect(input.skipped, 0);
    expect(input.nodes.single, {
      'name': name,
      'type': 'xhttp',
      'server': 'node.example',
      'port': 443,
      'gateway': 'edge.example:1443',
      'password': 'fixture%23',
      'sess': 'a+b',
      'auth': 'c%23',
      'xhttp-opts': {'path': '/edge%2Froute'},
    });
  });

  test('local URI labels preserve malformed escapes and plain data', () async {
    final input = await readManagedNodeInput('''
heysocks://node.example:443#🇭🇰香港
xhttp://node.example:443#bad%FF
xhttp://node.example:443#bad%0A
''', _unexpected);
    expect(input.skipped, 0);
    expect(input.nodes.map((node) => node['name']), [
      '🇭🇰香港',
      'bad%FF',
      'bad%0A',
    ]);
    final structured = await readManagedNodeInput('''
- {name: 'literal%20text', type: http, server: node.example, port: 443}
''', _unexpected);
    expect(structured.nodes.single['name'], 'literal%20text');
  });

  test('Ninja envelope preserves all transport and Pass fields', () async {
    const node = {
      'name': 'example',
      'type': 'ninja',
      'server': 'node.example',
      'port': 8080,
      'method': 'aes-128-gcm',
      'password': 'fixture',
      'node-password': 'test-node',
      'pass': true,
      'pass-opts': {'password': 'test-pass'},
      'network': 'ws',
      'ws-opts': {'path': '/example'},
    };
    final envelope = base64Url.encode(utf8.encode(jsonEncode(node)));
    final input = await readManagedNodeInput(
      'ninja://node.example:8080?_clash_opts=$envelope',
      _unexpected,
    );
    expect(input.nodes, [node]);
    expect(input.skipped, 0);
  });

  test('restores FastUP link fields and decodes Blackstone locally', () async {
    final input = await readManagedNodeInput(
      '''
    trojan://sample%23fastup@node.example:443?mpw=a%2Bb&npw=%2523&smux=%7B%22enabled%22%3Atrue%7D#F
    xhttp://node.example:443?gateway=edge.example%3A1443&sess=a%2Bb&auth=c%2523&udp-over-tcp=1&udp-over-tcp-version=2#B
''',
      (link) async {
        expect(link, startsWith('trojan://'));
        return [
          {..._http, 'type': 'trojan', 'password': 'sample#fastup'},
        ];
      },
    );
    expect(input.skipped, 0);
    expect(input.nodes[0]['password'], 'sample#fastup');
    expect(input.nodes[0]['mpw'], 'a+b');
    expect(input.nodes[0]['npw'], '%23');
    expect(input.nodes[0]['smux'], {'enabled': true});
    expect(input.nodes[1], {
      'name': 'B',
      'type': 'xhttp',
      'server': 'node.example',
      'port': 443,
      'gateway': 'edge.example:1443',
      'sess': 'a+b',
      'auth': 'c%23',
      'udp-over-tcp': true,
      'udp-over-tcp-version': 2,
    });
  });

  test(
    'Quantumult X import preserves options and ignores non-local sections',
    () async {
      final input = await readManagedNodeInput('''
[general]
server_check_url = https://invalid.example/check
[server_local]
shadowsocks=[2001:db8::1]:1234, password="one,two=three", method=aes-128-gcm, obfs=tls, obfs-host=cdn.example, udp-relay=true, fast-open=false, udp-over-tcp=sp.v2, tag="SS, one"
shadowsocks=node.example:1234, password=one,two, method=aes-128-cfb, obfs=http_simple, ssr-protocol=auth_sha1_v4, ssr-protocol-param=fixture, tag=SSR
vmess=node.example:443, password=$_uuid, method=chacha20-ietf-poly1305, obfs=wss, obfs-host=cdn.example, obfs-uri=/socket, tls-host=tls.example, tls-verification=false, tls-alpn=h2,http/1.1, aead=false, tag=VMess
vless=node.example:443, password=$_uuid, obfs=over-tls, obfs-host=tls.example, reality-base64-pubkey=fixture, reality-hex-shortid=0012, vless-flow=xtls-rprx-vision, tag=VLESS
http=node.example:8080, username=fixture, password=a,b, tag=HTTP
socks5=node.example:1080, udp-relay=true, tag=SOCKS
hysteria2=node.example:443, password=a,b, salamander-password=c,d,e, port-hopping=443,450-455, port-hopping-interval=20, download-bandwidth=50, tag=HY2
trojan=node.example:443, password=fixture, obfs=wss, obfs-host=cdn.example, tag=Trojan
anytls=node.example:443, password=fixture, tls-host=tls.example, tag=AnyTLS
shadowsocks=node.example:65536, password=fixture, method=aes-128-gcm
socks5=node.example:1080, tag=Bad, tag=Duplicate
shadowsocks=node.example:443, password=fixture, method=aes-128-gcm, obfs=unsupported
[server_remote]
https://should-not-be-read.example:443/profile, tag=Remote
[filter_local]
FINAL,DIRECT
''', _unexpected);
      expect(input.skipped, 3);
      expect(input.nodes.map((node) => node['name']), [
        'SS, one',
        'SSR',
        'VMess',
        'VLESS',
        'HTTP',
        'SOCKS',
        'HY2',
        'Trojan',
        'AnyTLS',
      ]);
      final ss = input.nodes[0];
      expect(ss['server'], '2001:db8::1');
      expect(ss['password'], 'one,two=three');
      expect(ss['plugin'], 'obfs');
      expect(ss['plugin-opts'], {'mode': 'tls', 'host': 'cdn.example'});
      expect(ss['udp-over-tcp-version'], 2);
      expect(ss['udp'], true);
      expect(ss['tfo'], false);
      expect(input.nodes[1]['password'], 'one,two');
      expect(input.nodes[1]['type'], 'ssr');
      expect(input.nodes[1]['protocol-param'], 'fixture');
      expect(input.nodes[2]['cipher'], 'chacha20-poly1305');
      expect(input.nodes[2]['alterId'], 1);
      expect(input.nodes[2]['servername'], 'tls.example');
      expect(input.nodes[2]['skip-cert-verify'], true);
      expect(input.nodes[2]['alpn'], ['h2', 'http/1.1']);
      expect(input.nodes[2]['ws-opts'], {
        'path': '/socket',
        'headers': {'Host': 'cdn.example'},
      });
      expect(input.nodes[3]['flow'], 'xtls-rprx-vision');
      expect(input.nodes[3]['reality-opts'], {
        'public-key': 'fixture',
        'short-id': '0012',
      });
      expect(input.nodes[4]['password'], 'a,b');
      expect(input.nodes[5]['udp'], true);
      expect(input.nodes[6]['obfs-password'], 'c,d,e');
      expect(input.nodes[6]['ports'], '443,450-455');
      expect(input.nodes[7]['network'], 'ws');
      expect(input.nodes[8]['sni'], 'tls.example');
    },
  );

  test(
    'sing-box maps supported fields and counts unsupported outbounds',
    () async {
      const tls = {
        'enabled': true,
        'server_name': 'tls.example',
        'insecure': false,
      };
      final input = await readManagedNodeInput(
        jsonEncode({
          'outbounds': [
            {
              'type': 'shadowsocks',
              'tag': 'SS',
              'server': 'node.example',
              'server_port': 8388,
              'method': 'aes-128-gcm',
              'password': 'fixture',
            },
            {
              'type': 'vmess',
              'tag': 'VMess',
              'server': 'node.example',
              'server_port': 443,
              'uuid': _uuid,
              'alter_id': 0,
              'security': 'auto',
              'tls': tls,
              'transport': {
                'type': 'ws',
                'path': '/socket',
                'headers': {'Host': 'cdn.example'},
                'max_early_data': 2048,
              },
            },
            {
              'type': 'vless',
              'tag': 'VLESS',
              'server': 'node.example',
              'server_port': 443,
              'uuid': _uuid,
              'packet_encoding': 'xudp',
              'tls': {
                ...tls,
                'reality': {
                  'enabled': true,
                  'public_key': 'fixture',
                  'short_id': '1234',
                },
                'utls': {'enabled': true, 'fingerprint': 'firefox'},
              },
              'transport': {'type': 'grpc', 'service_name': 'grpc-fixture'},
            },
            {
              'type': 'hysteria2',
              'tag': 'HY2',
              'server': 'node.example',
              'server_port': 443,
              'password': 'fixture',
              'down_mbps': 40,
              'obfs': {'type': 'salamander', 'password': 'fixture'},
              'tls': tls,
            },
            {
              'type': 'socks',
              'tag': 'SOCKS',
              'server': 'node.example',
              'server_port': 1080,
              'version': '5',
              'network': 'tcp',
            },
            {
              'type': 'selector',
              'tag': 'chooser',
              'outbounds': ['VMess'],
            },
            {'type': 'direct', 'tag': 'ignore'},
            {
              'type': 'vless',
              'tag': 'unknown transport',
              'server': 'node.example',
              'server_port': 443,
              'uuid': _uuid,
              'transport': {'type': 'quic'},
            },
            {
              'type': 'http',
              'tag': 'unknown routing',
              'server': 'node.example',
              'server_port': 8080,
              'detour': 'SOCKS',
            },
            {
              'type': 'trojan',
              'tag': 'missing TLS',
              'server': 'node.example',
              'server_port': 443,
              'password': 'fixture',
            },
          ],
        }),
        _unexpected,
      );
      expect(input.skipped, 5);
      expect(input.nodes.map((node) => node['type']), [
        'ss',
        'vmess',
        'vless',
        'hysteria2',
        'socks5',
      ]);
      expect(input.nodes[1]['ws-opts'], {
        'path': '/socket',
        'headers': {'Host': 'cdn.example'},
        'max-early-data': 2048,
      });
      expect(input.nodes[1]['servername'], 'tls.example');
      expect(input.nodes[2]['reality-opts'], {
        'public-key': 'fixture',
        'short-id': '1234',
      });
      expect(input.nodes[2]['client-fingerprint'], 'firefox');
      expect(input.nodes[2]['packet-encoding'], 'xudp');
      expect(input.nodes[2]['grpc-opts'], {
        'grpc-service-name': 'grpc-fixture',
      });
      expect(input.nodes[3]['down'], '40 Mbps');
      expect(input.nodes[4]['udp'], false);
    },
  );
}
