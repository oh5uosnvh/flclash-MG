import 'dart:convert';

enum ProxyPolicyKind {
  sort,
  filter;

  String get scopeKey => '${name}Scope';
  String get legacyKey => '${name}Enabled';
}

class ProxyPolicyScope {
  const ProxyPolicyScope({
    required this.global,
    required this.shared,
    this.enabledProfiles = const {},
  });

  final bool global;
  final bool shared;
  final Set<int> enabledProfiles;

  static Future<ProxyPolicyScope> load(
    ProxyPolicyKind kind,
    Future<String?> Function(String) read,
  ) async {
    final text = await read(kind.scopeKey);
    if (text == null) {
      final legacy = await read(kind.legacyKey);
      return ProxyPolicyScope(
        global: legacy == 'true' || legacy == 'false',
        shared: legacy == 'true',
      );
    }
    final data = jsonDecode(text) as Map<String, dynamic>;
    return ProxyPolicyScope(
      global: data['global'] as bool,
      shared: data['shared'] as bool,
      enabledProfiles: (data['profiles'] as List).cast<int>().toSet(),
    );
  }

  bool enabled(int? id) => global ? shared : enabledProfiles.contains(id);

  ProxyPolicyScope withGlobal(bool value, int? currentId) => value == global
      ? this
      : ProxyPolicyScope(
          global: value,
          shared: value && currentId != null ? enabled(currentId) : shared,
          enabledProfiles: enabledProfiles,
        );

  ProxyPolicyScope withEnabled(bool value, int? id) {
    if (!global && id == null) {
      throw const FormatException('Select a profile first.');
    }
    if (enabled(id) == value) return this;
    final profiles = {...enabledProfiles};
    if (!global) {
      value ? profiles.add(id!) : profiles.remove(id);
    }
    return ProxyPolicyScope(
      global: global,
      shared: global ? value : shared,
      enabledProfiles: profiles,
    );
  }

  String encode() => jsonEncode({
    'global': global,
    'shared': shared,
    'profiles': enabledProfiles.toList(),
  });
}
