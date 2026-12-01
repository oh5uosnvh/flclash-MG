import 'dart:io';

import 'package:fl_clash/common/release_asset.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'steps.dart';

ReleaseLine releaseLineOf(String buildConfig) {
  final config = loadYaml(buildConfig);
  if (config is YamlMap) {
    if (config.containsKey('concord_dir')) return ReleaseLine.rs;
    if (config.containsKey('core_dir')) return ReleaseLine.dev;
  }
  throw const PackageError(
    'build_config.yaml names neither concord_dir nor core_dir',
  );
}

ReleaseLine detectReleaseLine(String root) {
  return releaseLineOf(
    File(p.join(root, 'build_config.yaml')).readAsStringSync(),
  );
}

String pubspecVersionOf(String root) {
  final pubspec = loadYaml(
    File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
  );
  return (pubspec as YamlMap)['version'] as String;
}

String pubspecDescriptionOf(String root) {
  final pubspec = loadYaml(
    File(p.join(root, 'pubspec.yaml')).readAsStringSync(),
  );
  return (pubspec as YamlMap)['description'] as String;
}

typedef ResolvedVersion = ({String version, String commit, String? tag});

String mgBuildNumber(String? value) {
  final number = int.tryParse(value ?? '');
  if (number == null || number < 1 || number > 65535 || '$number' != value) {
    throw const PackageError('MG needs a --build-number between 1 and 65535');
  }
  return '$number';
}

Future<ResolvedVersion> resolveVersion(
  String root, {
  String? tag,
  String? mgNumber,
}) async {
  final commit = await capture('git', [
    'rev-parse',
    'HEAD',
  ], workingDirectory: root);
  final line = detectReleaseLine(root);
  if (mgNumber != null) {
    if (line != ReleaseLine.rs) {
      throw const PackageError('MG packages require Concord');
    }
    final base = pubspecVersionOf(root).split('+').first;
    if (tag != null) {
      final prefix = 'v$base-rs.mg.';
      if (!tag.startsWith(prefix) ||
          !RegExp(r'^[1-9][0-9]*$').hasMatch(tag.substring(prefix.length))) {
        throw PackageError('MG release tag must match $prefix<number>');
      }
      return (version: releaseVersionOfTag(tag), commit: commit, tag: tag);
    }
    return (
      version: '$base-rs.mg.$mgNumber.${commit.substring(0, 8)}',
      commit: commit,
      tag: null,
    );
  }
  tag ??= _tagFromEnvironment() ?? await _tagAtHead(root);
  if (tag != null) {
    final version = releaseVersionOfTag(tag);
    if (isRsReleaseVersion(version) != (line == ReleaseLine.rs)) {
      throw PackageError(
        'tag $tag does not name the ${line.name} line, and both lines '
        'publish under the same file names',
      );
    }
    return (version: version, commit: commit, tag: tag);
  }
  final seconds = await capture('git', [
    'show',
    '-s',
    '--format=%ct',
    'HEAD',
  ], workingDirectory: root);
  final date = DateTime.fromMillisecondsSinceEpoch(
    int.parse(seconds) * 1000,
    isUtc: true,
  );
  final base = pubspecVersionOf(root).split('+').first;
  return (
    version: nightlyReleaseVersion(line, base, date, commit),
    commit: commit,
    tag: null,
  );
}

String? _tagFromEnvironment() {
  final env = Platform.environment;
  if (env['GITHUB_REF_TYPE'] == 'tag') return env['GITHUB_REF_NAME'];
  return null;
}

Future<String?> _tagAtHead(String root) async {
  final tags = await capture('git', [
    'tag',
    '--points-at',
    'HEAD',
    '--list',
    'v*',
    '--sort=-v:refname',
  ], workingDirectory: root);
  return tags.isEmpty ? null : tags.split('\n').first.trim();
}
