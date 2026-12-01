import 'dart:convert';

import 'package:fl_clash/common/managed_conversion_script.dart';
import 'package:fl_clash/common/managed_node_input.dart';
import 'package:test/test.dart';

void main() {
  test('the shipped script preserves the built-in conversion', () {
    final script = parseManagedConversionScript(
      defaultManagedConversionScriptYaml,
    );
    final node = <String, dynamic>{'type': 'anytls'};
    expect(script.linkAliases, isEmpty);
    expect(identical(script.apply(node), node), isTrue);
  });

  test('an alternate scheme is resolved inside Base64 subscriptions', () async {
    final script = parseManagedConversionScript('''
version: 1
link-aliases: {vendor-anytls: anytls}
node-rules:
  - match: {type: anytls, name-contains: example}
    copy: {tls-server-name: sni}
    remove: [tls-server-name]
    set: {udp: true, name: 'Example HK'}
  - match: {name-contains: 'EXAMPLE HK'}
    set: {alpn: [h2, http/1.1]}
''');
    const line = 'vendor-anytls://test%23password@example.invalid:443#Example';
    final node = <String, dynamic>{
      'type': 'anytls',
      'name': 'Example',
      'server': 'example.invalid',
      'port': 443,
      'password': 'test#password',
      'tls-server-name': 'example.invalid',
    };
    final result = await readManagedNodeInput(base64Encode(utf8.encode(line)), (
      link,
    ) async {
      expect(link, 'anytls://test%23password@example.invalid:443#Example');
      return [node];
    }, script: script);
    expect(result.skipped, 0);
    expect(result.nodes.single, {
      'type': 'anytls',
      'name': 'Example HK',
      'server': 'example.invalid',
      'port': 443,
      'password': 'test#password',
      'sni': 'example.invalid',
      'udp': true,
      'alpn': ['h2', 'http/1.1'],
    });
    expect(node['name'], 'Example');
  });

  test(
    'repairs YAML before validation without replacing existing fields',
    () async {
      final script = parseManagedConversionScript('''
version: 1
node-rules:
  - match: {type: anytls}
    copy: {secret: password, tls-server-name: sni}
    remove: [secret, tls-server-name]
  - match: {name-contains: Broken}
    remove: [server]
''');
      final result = await readManagedNodeInput(
        '''
proxies:
  - type: anytls
    name: Example
    server: example.invalid
    sni: keep.example.invalid
    port: 443
    secret: fixture
    tls-server-name: ignored.example.invalid
  - type: anytls
    name: Broken
    server: example.invalid
    port: 443
    secret: fixture
''',
        (_) async => throw StateError('Unexpected native conversion'),
        script: script,
      );
      expect(result.skipped, 1);
      expect(result.nodes.single['password'], 'fixture');
      expect(result.nodes.single['sni'], 'keep.example.invalid');
      expect(result.nodes.single, isNot(contains('secret')));
    },
  );

  test('invalid versions, aliases, rules, and overlong input fail closed', () {
    for (final text in [
      'version: 2',
      'version: 1.0',
      'version: 1\ncode: example',
      'version: 1\nlink-aliases: {anytls: ss}',
      'version: 1\nlink-aliases: {newname: missing}',
      'version: 1\nnode-rules: [{match: {}, set: {name: Example}}]',
      'version: 1\nnode-rules: [{match: {name-contains: x}}]',
      'version: 1\nnode-rules: [{match: {type: anytls}, remove: server}]',
      'x' * (ManagedConversionScript.maxBytes + 1),
    ]) {
      expect(() => parseManagedConversionScript(text), throwsFormatException);
    }
  });
}
