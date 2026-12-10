import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/common/managed_profile.dart';
import 'package:fl_clash/common/proxy_policy_scope.dart';
import 'package:fl_clash/features/form/custom_issue.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/managed_profile_labels.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'managed_template_sheet.dart';

const _managedFileLimit = 4 * 1024 * 1024;
const _yamlExtensions = ['yaml', 'yml'];

enum ManagedFileIssue implements Exception { tooLarge, notYaml }

Future<String?> pickManagedTextFile({bool yamlOnly = false}) async {
  // Android providers can advertise YAML files as plain text.
  final filterByExtension = yamlOnly && !system.isAndroid;
  final file = await FilePicker.pickFile(
    initialDirectory: await appPath.downloadDirPath,
    type: filterByExtension ? FileType.custom : FileType.any,
    allowedExtensions: filterByExtension ? _yamlExtensions : null,
  );
  if (file == null) return null;
  if (yamlOnly && !_yamlExtensions.contains(file.extension?.toLowerCase())) {
    throw ManagedFileIssue.notYaml;
  }
  if ((file.lengthSync() ?? 0) > _managedFileLimit) {
    throw ManagedFileIssue.tooLarge;
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    if (bytes.length + chunk.length > _managedFileLimit) {
      throw ManagedFileIssue.tooLarge;
    }
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}

enum _ManagedSetting {
  template,
  regions,
  flags,
  sort,
  filter,
  script;

  ProxyPolicyKind? get policy => switch (this) {
    sort => ProxyPolicyKind.sort,
    filter => ProxyPolicyKind.filter,
    _ => null,
  };

  String label(ManagedProfileLabels labels) => switch (this) {
    template => labels.template,
    regions => labels.regions,
    flags => labels.flags,
    sort => labels.sort,
    filter => labels.customFilter,
    script => labels.conversionScript,
  };
}

class ManagedTemplatesView extends StatelessWidget {
  const ManagedTemplatesView({super.key});

  @override
  Widget build(BuildContext context) {
    final labels = ManagedProfileLabels(context);
    return Scaffold(
      title: labels.builtInTemplates,
      body: ListView(
        padding: context.listInsets.page(
          top: context.sectionsTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          generateSection(
            items: [
              for (final setting in _ManagedSetting.values)
                ListItem(
                  title: Text(setting.label(labels)),
                  trailing: const GlyphIcon(AppGlyphs.chevronForward),
                  onTap: () => unawaited(_openTemplate(context, setting)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ManagedTemplateForm extends ConsumerStatefulWidget {
  const _ManagedTemplateForm({
    required this.setting,
    this.onEditing,
    this.onHeaderDrag,
  });

  final _ManagedSetting setting;
  final VoidCallback? onEditing;
  final GestureDragEndCallback? onHeaderDrag;

  @override
  ConsumerState<_ManagedTemplateForm> createState() =>
      _ManagedTemplateFormState();
}

class _ManagedTemplateFormState extends ConsumerState<_ManagedTemplateForm> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  bool _loaded = false;
  bool? _global;
  String? _error;

  bool get _isScript => widget.setting == _ManagedSetting.script;
  bool get _isFilter => widget.setting == _ManagedSetting.filter;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
    unawaited(_load());
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (_focus.hasFocus) widget.onEditing?.call();
  }

  Future<void> _load() async {
    _busy = true;
    final action = ref.read(profilesActionProvider.notifier);
    try {
      final kind = widget.setting.policy;
      final (text, scope) = await (
        action.readManagedSetting(widget.setting.name),
        kind == null
            ? Future<ProxyPolicyScope?>.value()
            : ref.read(proxyPolicyScopeProvider(kind).future),
      ).wait;
      if (!mounted) return;
      _global = scope?.global;
      _controller.text = text;
      _loaded = true;
      _error = null;
    } catch (_) {
      if (mounted) _error = ManagedProfileLabels(context).settingsReadFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickFile() async {
    if (_busy) return;
    final labels = ManagedProfileLabels(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await pickManagedTextFile(
        yamlOnly: !_isScript && !_isFilter,
      );
      if (mounted && text != null) {
        _controller.text = text;
      }
    } catch (error) {
      if (mounted) {
        _error = switch (error) {
          ManagedFileIssue.notYaml => labels.yamlOnly,
          ManagedFileIssue.tooLarge => labels.fileTooLarge,
          _ => labels.fileReadFailed,
        };
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clearDraft() {
    _controller.clear();
    setState(() => _error = null);
  }

  Future<void> _resetDraft() async {
    if (_busy) return;
    final labels = ManagedProfileLabels(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = switch (widget.setting) {
        _ManagedSetting.template => defaultManagedProfileTemplateYaml,
        _ManagedSetting.regions => defaultManagedProfileRegionAliasesYaml,
        _ManagedSetting.flags => defaultManagedProfileRegionFlagsYaml,
        _ManagedSetting.sort => defaultManagedProfileRegionSortOrderYaml,
        _ManagedSetting.filter => '',
        _ManagedSetting.script => await rootBundle.loadString(
          managedConversionAsset,
        ),
      };
      if (mounted) _controller.text = text;
    } catch (_) {
      if (mounted) _error = labels.settingsReadFailed;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || !_loaded) return;
    final labels = ManagedProfileLabels(context);
    final route = ModalRoute.of(context);
    final action = ref.read(profilesActionProvider.notifier);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action.writeManagedSetting(
        widget.setting.name,
        _controller.text,
        global: _global,
      );
      if (mounted && route?.isCurrent == true) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        _error = switch (widget.setting) {
          _ManagedSetting.script => labels.scriptSaveFailed,
          _ManagedSetting.filter => labels.filterSaveFailed,
          _ => labels.settingsSaveFailed,
        };
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  PreferredSizeWidget _buildEditorBar(
    BuildContext context,
    ManagedProfileLabels labels,
  ) {
    final localizations = context.appLocalizations;
    final enabled = _loaded && !_busy;
    return PreferredSize(
      preferredSize: const Size.fromHeight(sheetToolbarHeight),
      child: SizedBox(
        height: sheetToolbarHeight,
        child: GestureDetector(
          onVerticalDragEnd: widget.onHeaderDrag,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: localizations.close,
                  onPressed:
                      SheetProvider.of(context)?.onClose ??
                      () => context.safeNestedPop(),
                  icon: const GlyphIcon(AppGlyphs.close),
                ),
                IconButton(
                  tooltip: labels.clearDraft,
                  onPressed: enabled ? _clearDraft : null,
                  icon: GlyphIcon(
                    AppGlyphs.delete,
                    color: enabled ? context.colorScheme.error : null,
                  ),
                ),
                Expanded(
                  child: Text(
                    widget.setting.label(labels),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.headline.of(context),
                  ),
                ),
                TextFieldTapRegion(
                  child: Builder(
                    builder: (context) => IconButton(
                      tooltip: localizations.settings,
                      onPressed: enabled ? () => _openTools(context) : null,
                      icon: const GlyphIcon(AppGlyphs.settings),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: localizations.save,
                  onPressed: enabled ? () => unawaited(_save()) : null,
                  icon: _loaded && _busy
                      ? const ActivityIndicator(size: 24)
                      : const GlyphIcon(AppGlyphs.check),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openTools(BuildContext context) {
    final navigator = sheetNavigatorOf(context);
    final box = context.findRenderObject();
    final viewport = navigator.context.findRenderObject();
    if (box is! RenderBox || viewport is! RenderBox || !box.hasSize) return;
    final anchor =
        box.localToGlobal(Offset.zero, ancestor: viewport) & box.size;
    final localizations = context.appLocalizations;
    unawaited(
      navigator.push(
        _TemplateToolsRoute(
          anchorOf: () => anchor,
          barrierLabel: localizations.close,
          builder: (_) => PopupMenu(
            items: [
              PopupMenuItem(
                label: localizations.reset,
                onPressed: () => unawaited(_resetDraft()),
              ),
              PopupMenuItem(
                label: localizations.upload,
                onPressed: () => unawaited(_pickFile()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = ManagedProfileLabels(context);
    return PrismScaffold(
      bar: _buildEditorBar(context, labels),
      headerBuilder: (_) => const SizedBox(height: 8),
      body: _loaded
          ? Builder(
              builder: (context) => ListView(
                shrinkWrap: true,
                padding: context.listInsets.page().copyWith(
                  top: 0,
                  bottom: 20 + context.bottomInset,
                ),
                children: [
                  ErrorBanner(message: _error),
                  if (_global case final value?)
                    ListItem.toggle(
                      title: Text(labels.applyToGlobal),
                      value: value,
                      onChanged: _busy
                          ? null
                          : (next) => setState(() => _global = next),
                    ),
                  TextField(
                    controller: _controller,
                    focusNode: _focus,
                    onTap: widget.onEditing,
                    keyboardType: TextInputType.multiline,
                    minLines: 14,
                    maxLines: null,
                    readOnly: _busy,
                    autocorrect: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    enableIMEPersonalizedLearning: false,
                    decoration: InputDecoration(
                      hintText: switch (widget.setting) {
                        _ManagedSetting.script => 'JavaScript',
                        _ManagedSetting.filter => null,
                        _ => 'YAML',
                      },
                      helperText: _isFilter ? labels.filterInstructions : null,
                    ),
                  ),
                ],
              ),
            )
          : Center(
              child: _busy
                  ? const ActivityIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(_error ?? labels.settingsReadFailed),
                    ),
            ),
    );
  }
}
