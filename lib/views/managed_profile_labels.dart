import 'package:flutter/widgets.dart';

class ManagedProfileLabels {
  ManagedProfileLabels(BuildContext context)
    : _zh = Localizations.localeOf(context).languageCode == 'zh';

  final bool _zh;

  String get createProfile => _zh ? '新建配置' : 'New profile';
  String get managed => _zh ? '托管配置' : 'Managed profile';
  String get builtInTemplates => _zh ? '内置模板' : 'Built-in templates';
  String get template => _zh ? '配置模板' : 'Profile template';
  String get regions => _zh ? '地区映射' : 'Region mapping';
  String get flags => _zh ? '旗帜映射' : 'Flag mapping';
  String get sort => _zh ? '自定义排序' : 'Custom sort order';
  String get conversionScript => _zh ? '转换脚本' : 'Conversion script';
  String get chooseScript =>
      _zh ? '导入 JavaScript 文件' : 'Import JavaScript file';
  String get resetScript => _zh ? '载入内置脚本' : 'Restore built-in script';
  String get scriptSaveFailed => _zh
      ? '脚本未保存。请检查 JavaScript 和 main 函数的输出。'
      : 'Script not saved. Check the JavaScript and the output from main.';
  String get chooseYaml => _zh ? '选择 YAML 文件' : 'Choose YAML file';
  String get yamlOnly =>
      _zh ? '请选择 .yaml 或 .yml 文件。' : 'Choose a .yaml or .yml file.';
  String get settingsReadFailed =>
      _zh ? '无法读取内置模板设置。' : 'Could not load the built-in template settings.';
  String get settingsSaveFailed => _zh
      ? '无法保存设置，请检查 YAML 内容。'
      : 'Could not save the setting. Check the YAML content.';
  String get fileReadFailed => _zh
      ? '无法读取文件，请选择 UTF-8 文本文件。'
      : 'Could not read the file. Choose a UTF-8 text file.';
  String get fileTooLarge =>
      _zh ? '文件不能超过 4 MiB。' : 'The file must be 4 MiB or smaller.';
  String get createFailed => _zh ? '无法新建配置。' : 'Could not create the profile.';
  String get importClipboard => _zh ? '从剪切板导入' : 'Import from clipboard';
  String get importFile => _zh ? '从文件导入' : 'Import from file';
  String get importNeedsManaged => _zh
      ? '导入代理需要托管配置。是否新建托管配置并将代理导入其中？'
      : 'Importing proxies requires a managed profile. Create one and import the proxies into it?';
  String get importEmpty => _zh ? '没有可导入的文本。' : 'There is no text to import.';
  String get importFailed => _zh
      ? '无法导入代理，请检查内容和目标配置。'
      : 'Could not import proxies. Check the input and the target profile.';
  String importCounts(int imported, int skipped) => _zh
      ? '已导入 $imported 个代理，跳过 $skipped 个。'
      : 'Imported: $imported. Skipped: $skipped.';
  String get deleteTimeouts => _zh ? '删除超时代理' : 'Delete timed-out proxies';
  String get noTimeouts => _zh
      ? '最近的测速结果中没有超时代理。'
      : 'No proxies timed out in the latest test results.';
  String confirmDeleteTimeouts(String name, int count) => _zh
      ? '将删除「$name」中最近一次测速结果为超时的 $count 个代理。此操作作用于整个配置，涉及所有分组。'
      : 'Delete $count proxies whose latest test result was a timeout in “$name”? This affects the entire profile, across all groups.';
  String get deleteFailed =>
      _zh ? '无法删除超时代理。' : 'Could not delete timed-out proxies.';
  String get deleteComplete => _zh ? '已删除超时代理。' : 'Timed-out proxies deleted.';
}
