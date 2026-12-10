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
  String get custom => _zh ? '自定义' : 'Custom';
  String get customSort => _zh ? '自定义排列' : 'Custom sort';
  String get customFilter => _zh ? '自定义过滤' : 'Custom filter';
  String get applyToGlobal => _zh ? '应用于全局配置' : 'Apply to all profiles';
  String get filterInstructions => _zh
      ? '每行一个关键词，按原文匹配，不区分大小写。'
      : 'Enter one literal keyword per line. Matching ignores case.';
  String get clearDraft => _zh ? '清空草稿' : 'Clear draft';
  String get filterSaveFailed =>
      _zh ? '无法保存过滤关键词。' : 'Could not save the filter keywords.';
  String get conversionScript => _zh ? '转换脚本' : 'Conversion script';
  String get scriptSaveFailed => _zh
      ? '脚本未保存。请检查 JavaScript 和 main 函数的输出。'
      : 'Script not saved. Check the JavaScript and the output from main.';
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
  String get encryptedProxyEdit => _zh
      ? '无法直接编辑加密配置中的代理。'
      : 'Proxies cannot be edited in an encrypted config.';
  String importCounts(int imported, int skipped) => _zh
      ? '已导入 $imported 个代理，跳过 $skipped 个。'
      : 'Imported: $imported. Skipped: $skipped.';
  String get deleteTimeouts => _zh ? '删除超时代理' : 'Delete timed-out proxies';
  String get noTimeouts =>
      _zh ? '此分组没有超时代理。' : 'No timed-out proxies in this group.';
  String confirmDeleteTimeouts(String group, int count) => _zh
      ? '删除「$group」分组中超时的 $count 个代理？'
      : 'Delete $count timed-out proxies from “$group”?';
  String get clearAll => _zh ? '清空分组代理' : 'Clear current group';
  String confirmClearAll(String group, int count) => _zh
      ? '删除「$group」分组中全部 $count 个可删除的代理？'
      : 'Delete all $count removable proxies in “$group”?';
  String get noProxiesToDelete => _zh ? '没有可删除的代理。' : 'No proxies to delete.';
  String get multiSelect => _zh ? '多选' : 'Multi-select';
  String get cancelSelection => _zh ? '退出多选' : 'Cancel selection';
  String get deleteSelected => _zh ? '删除选定代理' : 'Delete selected proxies';
  String confirmDeleteSelected(String group, int count) => _zh
      ? '删除「$group」分组选中的 $count 个代理？'
      : 'Delete $count selected proxies from “$group”?';
  String get deleteFailed =>
      _zh ? '代理未删除，请刷新后重试。' : 'Proxies were not deleted. Refresh and retry.';
  String get deleteComplete => _zh ? '已删除代理。' : 'Proxies deleted.';
}
