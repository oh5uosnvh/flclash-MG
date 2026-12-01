import 'dart:convert';

import 'package:fl_clash/common/javascript.dart';
import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/managed_templates.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/sheet_header.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';

void main() {
  for (final title in ['配置模板', '地区映射', '旗帜映射', '自定义排序', '转换脚本']) {
    testWidgets(
      '$title editor clears the header and scrolls above the keyboard',
      (tester) async {
        const size = Size(390, 750);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        await tester.runAsync(preferences.rebind);
        await tester.pumpWidget(
          TestApp(
            locale: const Locale('zh'),
            overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
            child: const ManagedTemplatesView(),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();

        final header = find.byType(SheetToolBar);
        final field = find.byType(EditableText);
        final editor = tester.widget<EditableText>(field);
        if (title == '转换脚本') {
          expect(
            editor.controller.text,
            await rootBundle.loadString(managedConversionAsset),
          );
          expect(editor.controller.text, contains('function parseBlackstone('));
        }
        final save = find.descendant(
          of: header,
          matching: find.byGlyph(AppGlyphs.check),
        );
        final picker = find.descendant(
          of: header,
          matching: find.byGlyph(AppGlyphs.importFile),
        );
        expect(save.hitTestable(), findsOneWidget);
        expect(picker.hitTestable(), findsOneWidget);
        expect(
          tester.getTopLeft(field).dy,
          greaterThan(tester.getBottomLeft(header).dy),
        );
        await tester.tapAt(tester.getTopLeft(field) + const Offset(5, 8));
        expect(editor.focusNode.hasFocus, isTrue);
        expect(
          editor.controller.selection.extentOffset,
          inInclusiveRange(0, 2),
        );

        const keyboard = 310.0;
        tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        final scroll = Scrollable.of(tester.element(field));
        expect(scroll.position.viewportDimension, greaterThan(0));
        expect(save.hitTestable(), findsOneWidget);

        await tester.enterText(
          field,
          List.filled(40, '# A long YAML document').join('\n'),
        );
        await tester.pumpAndSettle();
        expect(scroll.position.maxScrollExtent, greaterThan(0));
        final editable = tester.state<EditableTextState>(field).renderEditable;
        final caret = editable.getLocalRectForCaret(
          editor.controller.selection.extent,
        );
        expect(
          editable.localToGlobal(caret.bottomLeft).dy,
          lessThanOrEqualTo(size.height - keyboard),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('the conversion script editor persists the script setting', (
    tester,
  ) async {
    const size = Size(390, 750);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const initial = 'function main(input) { return input; }';
    const updated = 'function main(input) { return { ...input }; }';
    final evaluator = scriptEvaluator;
    addTearDown(() => scriptEvaluator = evaluator);
    final phases = <String>[];
    scriptEvaluator = ({required script, required config}) async {
      if (script != updated) throw StateError('Script failed');
      phases.add((jsonDecode(config) as Map)['phase'] as String);
      return config;
    };
    SharedPreferences.setMockInitialValues({
      'managedProfile.conversionJavaScript': initial,
    });
    await tester.runAsync(preferences.rebind);
    await tester.pumpWidget(
      TestApp(
        locale: const Locale('zh'),
        overrides: [viewSizeProvider.overrideWithBuild((_, _) => size)],
        child: const ManagedTemplatesView(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('转换脚本'));
    await tester.pumpAndSettle();
    final field = find.byType(EditableText);
    expect(tester.widget<EditableText>(field).controller.text, initial);
    await tester.enterText(field, 'not a function');
    await tester.tap(find.byGlyph(AppGlyphs.check));
    await tester.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(
      await preferences.getManagedSetting('conversionJavaScript'),
      initial,
    );
    await tester.enterText(field, updated);
    await tester.tap(find.byGlyph(AppGlyphs.check));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(phases, ['links', 'nodes']);
    expect(
      await preferences.getManagedSetting('conversionJavaScript'),
      updated,
    );
  });
}
