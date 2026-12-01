import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/managed_profile_labels.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  script;

  String label(ManagedProfileLabels labels) => switch (this) {
    template => labels.template,
    regions => labels.regions,
    flags => labels.flags,
    sort => labels.sort,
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
                  onTap: () => unawaited(
                    showFormSheet<void>(
                      context: context,
                      builder: (_) => _ManagedTemplateForm(setting: setting),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ManagedTemplateForm extends ConsumerStatefulWidget {
  const _ManagedTemplateForm({required this.setting});

  final _ManagedSetting setting;

  @override
  ConsumerState<_ManagedTemplateForm> createState() =>
      _ManagedTemplateFormState();
}

class _ManagedTemplateFormState extends ConsumerState<_ManagedTemplateForm> {
  final _controller = TextEditingController();
  bool _busy = false;
  bool _loaded = false;
  String? _error;

  bool get _isScript => widget.setting == _ManagedSetting.script;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    _busy = true;
    final action = ref.read(profilesActionProvider.notifier);
    try {
      final text = await action.readManagedSetting(widget.setting.name);
      if (!mounted) return;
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
      final text = await pickManagedTextFile(yamlOnly: !_isScript);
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

  Future<void> _resetScript() async {
    if (_busy) return;
    final labels = ManagedProfileLabels(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await rootBundle.loadString(managedConversionAsset);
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
      await action.writeManagedSetting(widget.setting.name, _controller.text);
      if (mounted && route?.isCurrent == true) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        _error = _isScript
            ? labels.scriptSaveFailed
            : labels.settingsSaveFailed;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = ManagedProfileLabels(context);
    final title = widget.setting.label(labels);
    if (!_loaded) {
      return Scaffold(
        title: title,
        header: const SizedBox(height: 8),
        body: Center(
          child: _busy
              ? const ActivityIndicator()
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error ?? labels.settingsReadFailed),
                ),
        ),
      );
    }
    return FormPage(
      title: title,
      reserveHeaderSpace: true,
      saving: _busy,
      onSave: () => unawaited(_save()),
      error: _error,
      actions: [
        if (_isScript)
          IconButtonData(
            glyph: AppGlyphs.reset,
            tooltip: labels.resetScript,
            onPressed: _busy ? null : () => unawaited(_resetScript()),
          ),
        IconButtonData(
          glyph: AppGlyphs.importFile,
          tooltip: _isScript ? labels.chooseScript : labels.chooseYaml,
          onPressed: _busy ? null : () => unawaited(_pickFile()),
        ),
      ],
      children: [
        TextField(
          controller: _controller,
          keyboardType: TextInputType.multiline,
          minLines: 14,
          maxLines: null,
          readOnly: _busy,
          autocorrect: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            hintText: _isScript ? 'JavaScript' : 'YAML',
          ),
        ),
      ],
    );
  }
}
