import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';

import 'custom_issue.dart';

/// A form [showFormSheet] opens: grouped rows under a bar whose check saves,
/// with why the last save was refused above them.
class FormPage extends StatelessWidget {
  final String title;
  final VoidCallback onSave;
  final String? saveLabel;
  final List<IconButtonData> actions;
  final String? error;
  final bool saving;
  final bool reserveHeaderSpace;
  final List<Widget> children;

  const FormPage({
    super.key,
    required this.title,
    required this.onSave,
    this.saveLabel,
    this.actions = const [],
    this.error,
    this.saving = false,
    this.reserveHeaderSpace = false,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      title: title,
      header: reserveHeaderSpace ? const SizedBox(height: 8) : null,
      iconActions: actions,
      confirmationAction: IconButtonData(
        glyph: AppGlyphs.check,
        tooltip: saveLabel ?? context.appLocalizations.save,
        isLoading: saving,
        onPressed: saving ? null : onSave,
      ),
      body: Builder(
        builder: (bodyContext) => ListView(
          shrinkWrap: true,
          padding: bodyContext.listInsets.page().copyWith(
            top: reserveHeaderSpace ? 0 : context.sectionsTopPadding,
            bottom: 20 + bodyContext.bottomInset,
          ),
          children: [
            ErrorBanner(message: error),
            ...children,
          ],
        ),
      ),
    );
  }
}
