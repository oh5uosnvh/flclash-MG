import 'dart:convert';

import 'package:fl_clash/common/javascript.dart';
import 'package:fl_clash/common/managed_conversion_runtime.dart';
import 'package:fl_clash/common/managed_profile.dart';
import 'package:fl_clash/common/preferences.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/config/managed_templates.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/sheet_header.dart';
import 'package:prism_ui/switch.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';

void main() {
  for (final title in ['配置模板', '地区映射', '旗帜映射', '自定义排序', '自定义过滤', '转换脚本']) {
    testWidgets(
      '$title holds both sheet frames and scrolls above the keyboard',
      (tester) async {
        const size = Size(390, 750);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 26, bottom: 10);
        tester.view.viewPadding = const FakeViewPadding(top: 26, bottom: 10);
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
        final frame = find.byKey(
          const ValueKey('managed-template-sheet-frame'),
        );
        final initial = tester.getRect(frame);
        expect(
          initial.top,
          closeTo(size.height - (size.height - 26) * 9 / 16, .5),
        );
        expect(initial.left, closeTo(8, .5));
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
        final gear = find.descendant(
          of: header,
          matching: find.byGlyph(AppGlyphs.settings),
        );
        expect(save.hitTestable(), findsOneWidget);
        expect(gear.hitTestable(), findsOneWidget);
        final scope = find.byType(Switch);
        if (title == '自定义排序' || title == '自定义过滤') {
          expect(find.text('应用于全局配置'), findsOneWidget);
          expect(
            tester.getTopLeft(scope).dy,
            greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
          );
          expect(
            tester.getBottomLeft(scope).dy,
            lessThan(tester.getTopLeft(field).dy),
          );
        } else {
          expect(scope, findsNothing);
        }
        final initialBar = tester.getRect(header);
        await tester.tap(gear);
        await tester.pumpAndSettle();
        expect(
          find.text('重置', findRichText: true).hitTestable(),
          findsOneWidget,
        );
        expect(tester.getRect(frame), initial);
        expect(tester.getRect(header), initialBar);
        await tester.tapAt(const Offset(5, 100));
        await tester.pumpAndSettle();
        expect(tester.getRect(frame), initial);
        expect(
          find.descendant(of: header, matching: find.byGlyph(AppGlyphs.close)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: header, matching: find.byGlyph(AppGlyphs.delete)),
          findsOneWidget,
        );
        for (final glyph in [AppGlyphs.reset, AppGlyphs.importFile]) {
          expect(
            find.descendant(of: header, matching: find.byGlyph(glyph)),
            findsNothing,
          );
        }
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

        await tester.pumpAndSettle();
        final editing = tester.getRect(frame);
        final editingBar = tester.getRect(header);
        expect(editing.top, closeTo(size.height - (size.height - 26) * .9, .5));
        expect(editing.left, closeTo(0, .5));

        const keyboard = 310.0;
        tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        expect(tester.getRect(frame), editing);
        expect(tester.getRect(header), editingBar);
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
        await tester.tap(gear);
        await tester.pumpAndSettle();
        expect(
          find.text('上传', findRichText: true).hitTestable(),
          findsOneWidget,
        );
        expect(editor.focusNode.hasFocus, isTrue);
        expect(tester.getRect(frame), editing);
        expect(tester.getRect(header), editingBar);
        await tester.tapAt(const Offset(5, 55));
        await tester.pumpAndSettle();
        expect(tester.getRect(frame), editing);
        await tester.tapAt(tester.getTopLeft(field) + const Offset(5, 8));
        await tester.pumpAndSettle();
        expect(tester.getRect(frame), editing);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.getRect(frame), editing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'the narrow template header centers its title and edits a draft',
    (tester) async {
      const size = Size(320, 750);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const initial = 'Example: [test]';
      SharedPreferences.setMockInitialValues({
        'managedProfile.regions': initial,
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
      final row = find.text('地区映射');
      await tester.tap(row);
      await tester.pumpAndSettle();

      final header = find.byType(SheetToolBar);
      final close = find.byGlyph(AppGlyphs.close);
      final clear = find.byGlyph(AppGlyphs.delete);
      final gear = find.byGlyph(AppGlyphs.settings);
      final save = find.byGlyph(AppGlyphs.check);
      final title = find.descendant(of: header, matching: row);
      final controls = [close, clear, title, gear, save];
      for (final control in controls) {
        expect(control.hitTestable(), findsOneWidget);
      }
      for (var i = 1; i < controls.length; i++) {
        expect(
          tester.getTopRight(controls[i - 1]).dx,
          lessThanOrEqualTo(tester.getTopLeft(controls[i]).dx),
        );
      }
      expect(
        tester.getCenter(title).dx,
        closeTo(tester.getCenter(header).dx, 1),
      );
      expect(tester.takeException(), isNull);

      final controller = tester
          .widget<EditableText>(find.byType(EditableText))
          .controller;
      expect(controller.text, initial);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(controller.text, isEmpty);
      await tester.tap(gear);
      await tester.pumpAndSettle();
      final reset = find.text('重置', findRichText: true);
      expect(reset.hitTestable(), findsOneWidget);
      expect(find.text('上传', findRichText: true).hitTestable(), findsOneWidget);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(controller.text, defaultManagedProfileRegionAliasesYaml);
      expect(await preferences.getManagedSetting('regions'), initial);

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(header, findsNothing);
      await tester.tap(row);
      await tester.pumpAndSettle();
      final field = find.byType(EditableText);
      expect(tester.widget<EditableText>(field).controller.text, initial);
      expect(tester.takeException(), isNull);
    },
  );

  for (final title in ['自定义排序', '自定义过滤']) {
    testWidgets('$title saves its own scope and discards cancelled edits', (
      tester,
    ) async {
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
      Future<void> open(String name) async {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }

      final toggle = find.byType(Switch);
      await open(title);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(find.byGlyph(AppGlyphs.close));
      await tester.pumpAndSettle();
      await open(title);
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await tester.tap(find.byGlyph(AppGlyphs.check));
      await tester.pumpAndSettle();
      await open(title);
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(find.byGlyph(AppGlyphs.close));
      await tester.pumpAndSettle();
      await open(title == '自定义过滤' ? '自定义排序' : '自定义过滤');
      expect(tester.widget<Switch>(toggle).value, isFalse);
    });
  }

  testWidgets(
    'the custom filter starts empty and saves literal keyword lines',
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

      final row = find.text('自定义过滤');
      final field = find.byType(EditableText);
      final save = find.byGlyph(AppGlyphs.check);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      expect(find.text('每行一个关键词，按原文匹配，不区分大小写。'), findsOneWidget);

      const keywords = 'Quota [GB]\n#到期提示\nUS .*';
      await tester.enterText(field, keywords);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(await preferences.getManagedSetting('filter'), keywords);

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, keywords);
      await tester.enterText(field, '');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(field, findsNothing);

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    },
  );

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
