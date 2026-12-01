import 'dart:convert';
import 'dart:io';

import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/common/managed_node_input.dart';
import 'package:fl_clash/common/managed_profile.dart';
import 'package:test/test.dart';

// CI uses Node; developers can also test against their local QuickJS CLI.
Future<String> _evaluate({
  required String script,
  required String config,
}) async {
  final directory = await Directory.systemTemp.createTemp('mg-conversion-');
  try {
    final file = await File('${directory.path}/convert.js').writeAsString('''
$script
const serialized = ${jsonEncode(config)};
const result = main(JSON.parse(serialized));
console.log(result == null ? serialized : JSON.stringify(result));
''');
    final process = await Process.run(
      Platform.environment['MG_TEST_JS'] ?? 'node',
      [file.path],
    );
    if (process.exitCode != 0) throw StateError('Script failed');
    return process.stdout as String;
  } finally {
    await directory.delete(recursive: true);
  }
}

void main() {
  final source = File(managedConversionAsset).readAsStringSync();
  const uuid = '00000000-0000-4000-8000-000000000001';
  const quota = '剩余流量：134.49 GB';
  const expiration = '套餐到期：2027-02-18';
  test(
    'the built-in script runs in the full TXT import and keeps info slots',
    () async {
      final runtime = ManagedConversionRuntime(source, _evaluate);
      var nativeCalls = 0;
      final input = await readManagedNodeInput(
        '''
xhttp://edge.example:443?tls=1#JPN%20Tokyo
xhttp://edge.example:443?tls=1#${Uri.encodeComponent(quota)}
vless://$uuid#x365@edge.example:443#🇭🇰Hong%20Kong
xhttp://edge.example:443?tls=1#${Uri.encodeComponent(expiration)}
heysocks://[2001:db8::1]:443?udp_over_tcp=1#🇺🇸US%20West
xhttp://edge.example:443?tls=wat#Invalid
''',
        (link) async {
          nativeCalls++;
          expect(link, contains('$uuid%23x365@'));
          return [
            {
              'type': 'vless',
              'name': '🇭🇰Hong Kong',
              'uuid': '$uuid#x365',
              'server': 'edge.example',
              'port': 443,
            },
          ];
        },
        runtime: runtime,
      );
      expect(nativeCalls, 1);
      expect(input.skipped, 1);
      expect(input.nodes.map((node) => node['name']), [
        'JPN Tokyo',
        quota,
        '🇭🇰Hong Kong',
        expiration,
        '🇺🇸US West',
      ]);
      expect(input.nodes.last['gateway'], '[2001:db8::1]:443');
      expect(input.nodes.last['udp'], isTrue);
      final profile = appendManagedProfile(proxies: input.nodes);
      final names = (profile['proxies'] as List)
          .cast<Map>()
          .map((node) => node['name'])
          .toList();
      expect(names[0], startsWith('🇭🇰'));
      expect(names[1], quota);
      expect(names[3], expiration);
      expect(names[4], startsWith('🇺🇸'));
    },
  );

  test(
    'an edited script affects the next import and migrates former YAML',
    () async {
      final migrated = migrateManagedConversionRules(source, '''
version: 1
link-aliases: {vendor: xhttp}
node-rules:
  - match: {type: xhttp}
    set: {name: edited}
''');
      final runtime = ManagedConversionRuntime(migrated, _evaluate);
      await runtime.validate();
      final input = await readManagedNodeInput(
        'vendor://edge.example:443#Original',
        (_) async => fail('The managed script parses this link'),
        runtime: runtime,
      );
      expect(input.nodes.single['name'], 'edited');
      final customized = migrated.replaceFirst(
        'return {nodes: input.nodes.map(applyNodeRules)};',
        "return {nodes: input.nodes.map(node => ({...node, name: 'Saved edit'}))};",
      );
      final again = await readManagedNodeInput(
        'vendor://edge.example:443#Original',
        (_) async => fail('The managed script parses this link'),
        runtime: ManagedConversionRuntime(customized, _evaluate),
      );
      expect(again.nodes.single['name'], 'Saved edit');
    },
  );
}
