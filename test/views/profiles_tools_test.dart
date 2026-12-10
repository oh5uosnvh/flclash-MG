import 'dart:async';

import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/views/profiles/profiles.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

final _sort = find.byTooltip('Sort profiles');
final _group = find.byTooltip('Group profiles');
final _save = find.byTooltip('Save');
final _draft = find.byType(ReorderableProfilesSheet);
final _preview = find.byWidgetPredicate(
  (widget) => widget is Scaffold && widget.title == 'Grouping preview',
);
final _search = find.descendant(
  of: find.byType(AppBar),
  matching: find.byTooltip('Search'),
);
final _field = find.descendant(
  of: find.byType(SearchField),
  matching: find.byType(TextField),
);

Future<ProviderContainer> _pumpProfiles(
  WidgetTester tester,
  List<Profile> profiles, {
  Size size = const Size(360, 900),
  bool picker = false,
  bool push = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(() => TestProfiles(profiles)),
      currentProfileIdProvider.overrideWithBuild((_, _) => profiles.first.id),
      viewSizeProvider.overrideWithBuild((_, _) => size),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        locale: const Locale('en'),
        child: push ? const SizedBox.shrink() : ProfilesView(picker: picker),
      ),
    ),
  );
  if (push) {
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            HostPageRoute<void>(builder: (_) => ProfilesView(picker: picker)),
          ),
    );
  }
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  final button = target.hitTestable();
  expect(button, findsOneWidget);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _query(WidgetTester tester, String query) async {
  await tester.enterText(_field, query);
  await tester.pumpAndSettle();
}

void _expectCards(List<Profile> expected) {
  expect(
    find.byType(ProfileItem).evaluate().map((element) {
      return (element.widget as ProfileItem).profile.realLabel;
    }),
    unorderedEquals(expected.map((profile) => profile.realLabel)),
  );
}

void _expectRowOrder(WidgetTester tester, Finder sheet, List<String> labels) {
  expect(sheet, findsOneWidget);
  var previousY = double.negativeInfinity;
  for (final label in labels) {
    final row = find.descendant(of: sheet, matching: find.text(label));
    expect(row, findsOneWidget);
    final y = tester.getCenter(row).dy;
    expect(y, greaterThan(previousY), reason: 'position of $label');
    previousY = y;
  }
}

const _sortFrames = [
  Duration(milliseconds: 16),
  Duration(milliseconds: 8),
  Duration(milliseconds: 8),
  Duration(milliseconds: 16),
];

Future<List<double>> _measureSortScroll(
  WidgetTester tester,
  ScrollPosition position,
) async {
  final deltas = <double>[];
  var previous = position.pixels;
  for (final frame in _sortFrames) {
    await tester.pump(frame);
    deltas.add(position.pixels - previous);
    previous = position.pixels;
  }
  return deltas;
}

void main() {
  testWidgets('toolbar search uses Unicode regex over full visible labels', (
    tester,
  ) async {
    final profiles = [
      Profile.normal(label: 'ikuuu 1'),
      Profile.normal(label: 'IKUUU 2'),
      Profile.normal(label: 'prefix ikuuu 1'),
      Profile.normal(label: 'ikuuu 12'),
      Profile.normal(url: 'https://fallback.example/sub'),
      Profile.normal(label: '花云'),
      Profile.normal(label: '花云 backup'),
    ];
    final container = await _pumpProfiles(tester, profiles, push: true);

    expect(find.byType(SearchField), findsNothing);
    for (final control in [
      _search,
      find.byTooltip('Update'),
      _sort,
      find.byTooltip('Add profile'),
    ]) {
      expect(control.hitTestable(), findsOneWidget);
    }
    await _tap(tester, _search);
    expect(_field, findsOneWidget);

    await _query(tester, r'^IKUUU [12]$|^fallback\.example$');
    _expectCards([profiles[0], profiles[1], profiles[4]]);

    await _query(tester, '花');
    _expectCards([profiles[5], profiles[6]]);

    await _query(tester, r'^\p{Script=Han}+$');
    _expectCards([profiles[5]]);
    await _tap(tester, find.text('花云'));
    expect(container.read(currentProfileIdProvider), profiles[5].id);
  });

  testWidgets('search folds styled labels without changing regex operators', (
    tester,
  ) async {
    final profiles = [
      Profile.normal(label: '𝒞𝓸𝕜𝖊ℂℓ𝑜𝓊𝒹'),
      Profile.normal(label: 'CokeCloud.7'),
      Profile.normal(label: 'CokeCloudX7'),
      Profile.normal(label: 'CokeCloud.π'),
    ];
    await _pumpProfiles(tester, profiles);
    await _tap(tester, _search);

    await _query(tester, r'^cokecloud$');
    _expectCards([profiles[0]]);
    await _query(tester, r'^ＣｏｋｅCloud．\d$');
    _expectCards([profiles[1]]);
    await _query(tester, r'^ＣｏｋｅCloud．\D$');
    _expectCards([profiles[3]]);
  });

  testWidgets('invalid and empty regex states recover on clear and close', (
    tester,
  ) async {
    final profiles = [
      Profile.normal(label: 'Home'),
      Profile.normal(label: 'Work'),
    ];
    await _pumpProfiles(tester, profiles);
    await _tap(tester, _search);

    final invalid = find.text('Invalid regular expression');
    final noMatches = find.text('No matching profiles');
    await _query(tester, '[');
    expect(invalid, findsOneWidget);
    expect(noMatches, findsNothing);
    _expectCards([]);

    await _query(tester, r'^Other$');
    expect(invalid, findsNothing);
    expect(noMatches, findsOneWidget);
    _expectCards([]);

    await _tap(tester, find.byTooltip('Clear search'));
    expect(noMatches, findsNothing);
    expect(_field, findsOneWidget);
    _expectCards(profiles);

    await _query(tester, r'^Work$');
    _expectCards([profiles[1]]);
    await _tap(tester, find.byTooltip('Cancel'));
    expect(_field, findsNothing);
    _expectCards(profiles);

    await _tap(tester, _search);
    expect(tester.widget<TextField>(_field).controller!.text, isEmpty);
    _expectCards(profiles);
  });

  testWidgets('the profile picker keeps search and sorting out of its bar', (
    tester,
  ) async {
    final profiles = [
      Profile.normal(label: 'Home'),
      Profile.normal(label: 'Work'),
    ];
    await _pumpProfiles(tester, profiles, picker: true);

    expect(find.byTooltip('Search'), findsNothing);
    expect(find.byType(SearchField), findsNothing);
    expect(_sort, findsNothing);
    expect(_group, findsNothing);
    _expectCards(profiles);
  });

  for (final (size, sheetType) in [
    (const Size(1100, 1100), SheetType.sideSheet),
    (const Size(360, 900), SheetType.bottomSheet),
  ]) {
    testWidgets(
      'a held sort handle scrolls both $sheetType edges at full speed',
      (tester) async {
        // Include a mobile system navigation inset without changing the desktop
        // geometry. The bottom target must still be reachable above this inset.
        if (sheetType == SheetType.bottomSheet) {
          const safeArea = FakeViewPadding(bottom: 24);
          tester.view.padding = safeArea;
          tester.view.viewPadding = safeArea;
        }
        final profiles = List.generate(
          64,
          (index) => Profile.normal(
            label: 'Profile ${index + 1} ${'long profile label ' * 40}',
          ),
        );
        final container = await _pumpProfiles(tester, profiles, size: size);
        final originalIds = profiles.map((profile) => profile.id).toList();
        List<int> persistedIds() => [
          for (final profile in container.read(profilesProvider)) profile.id,
        ];

        await _tap(tester, _sort);
        expect(SheetProvider.of(tester.element(_draft))?.type, sheetType);
        final scrollable = find.descendant(
          of: _draft,
          matching: find.byType(Scrollable),
        );
        final position = tester.state<ScrollableState>(scrollable).position;
        final viewport = tester.getRect(scrollable);
        final firstRow = find.descendant(
          of: _draft,
          matching: find.byKey(ValueKey(profiles.first.id.toString())),
        );
        // The viewport runs underneath the toolbar; the initial row marks the
        // start of the unobscured content. Keep both touch points inside it.
        final topY = tester.getTopLeft(firstRow).dy + 8;
        final bottomY =
            viewport.bottom -
            MediaQuery.paddingOf(tester.element(scrollable)).bottom -
            8;
        final middleY = (topY + bottomY) / 2;

        // Leave room to scroll equally far in either direction, so clamping at
        // the ends does not masquerade as a speed change.
        position.jumpTo(position.maxScrollExtent / 2);
        await tester.pumpAndSettle();
        final handles = find.descendant(
          of: _draft,
          matching: find.byType(SortHandle),
        );
        Finder middleHandle() {
          final nearest = handles.hitTestable().evaluate().reduce((a, b) {
            double distance(Element element) {
              final box = element.renderObject! as RenderBox;
              return (box.localToGlobal(box.size.center(Offset.zero)).dy -
                      middleY)
                  .abs();
            }

            return distance(a) < distance(b) ? a : b;
          });
          return find.byWidget(nearest.widget);
        }

        final handle = middleHandle();
        final draggedIndex = tester.widget<SortHandle>(handle).index;
        final lift = tester.getCenter(handle);
        final top = Offset(lift.dx, topY);
        final bottom = Offset(lift.dx, bottomY);
        final middle = Offset(lift.dx, middleY);
        final sheet = tester.getRect(_draft);
        for (final point in [top, bottom, middle]) {
          expect(viewport.contains(point), isTrue);
          expect(sheet.contains(point), isTrue);
        }

        final gesture = await tester.startGesture(
          lift,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(kLongPressTimeout);
        await tester.pump();
        final samples = <String, List<double>>{
          'held in the middle': await _measureSortScroll(tester, position),
        };
        Future<void> sampleAt(String phase, Offset point) async {
          await gesture.moveTo(point);
          await tester.pump(); // Prime a newly started ticker at t=0.
          samples[phase] = await _measureSortScroll(tester, position);
        }

        await sampleAt('bottom edge', bottom);
        await sampleAt('away from edges', middle);
        await sampleAt('return to bottom edge', bottom);
        await sampleAt('reverse to top edge', top);
        await gesture.up();
        samples['released at top edge'] = await _measureSortScroll(
          tester,
          position,
        );
        await tester.pumpAndSettle();

        // Each sample is a fresh delta, including the first timed frame. No
        // further pointer events occur in any phase. At 1000 dp/s the
        // 16 ms and 8 ms frames must move 16 dp and 8 dp respectively.
        List<Matcher> atSpeed(int direction) => [
          for (final frame in _sortFrames)
            closeTo(direction * frame.inMicroseconds / 1000, 0.01),
        ];
        final idle = atSpeed(0);
        final down = atSpeed(1);
        final up = atSpeed(-1);
        expect(samples, {
          'held in the middle': idle,
          'bottom edge': down,
          'away from edges': idle,
          'return to bottom edge': down,
          'reverse to top edge': up,
          'released at top edge': idle,
        });

        final canceledHandle = middleHandle();
        final canceledLift = tester.getCenter(canceledHandle);
        final canceled = await tester.startGesture(canceledLift);
        await tester.pump(kLongPressTimeout);
        await canceled.moveTo(Offset(canceledLift.dx, bottomY));
        await tester.pump();
        expect(await _measureSortScroll(tester, position), down);
        await canceled.cancel();
        expect(await _measureSortScroll(tester, position), idle);
        await tester.pumpAndSettle();
        expect(
          persistedIds(),
          originalIds,
          reason: 'dragging only edits the draft',
        );

        await _tap(tester, _save);
        expect(_draft, findsNothing);
        final reordered = persistedIds();
        final draggedId = originalIds[draggedIndex];
        expect(reordered, unorderedEquals(originalIds));
        expect(reordered.indexOf(draggedId), lessThan(draggedIndex));
        expect(
          reordered.where((id) => id != draggedId),
          originalIds.where((id) => id != draggedId),
          reason: 'only the released drag should change the saved order',
        );
      },
    );

    testWidgets('grouping is tentative until the $sheetType is saved', (
      tester,
    ) async {
      const original = [
        '泡芙',
        'iKuuu_V2.yaml',
        '花云',
        '薯条',
        '365',
        'ikuuu 备用.YML',
      ];
      const grouped = [
        '泡芙',
        'iKuuu_V2.yaml',
        'ikuuu 备用.YML',
        '花云',
        '薯条',
        '365',
      ];
      final profiles = [
        for (final label in original) Profile.normal(label: label),
      ];
      final container = await _pumpProfiles(tester, profiles, size: size);
      final originalIds = [for (final profile in profiles) profile.id];
      final idsByLabel = {
        for (final profile in profiles) profile.label: profile.id,
      };
      Iterable<int> persistedIds() =>
          container.read(profilesProvider).map((profile) => profile.id);

      await _tap(tester, _sort);
      expect(SheetProvider.of(tester.element(_draft))?.type, sheetType);
      _expectRowOrder(tester, _draft, original);
      final groupButton = _group.hitTestable();
      final saveButton = _save.hitTestable();
      final joined = find.ancestor(
        of: groupButton,
        matching: find.byType(TonalButtonGroup),
      );
      expect(joined, findsOneWidget);
      expect(find.descendant(of: joined, matching: saveButton), findsOneWidget);
      final groupCenter = tester.getCenter(groupButton);
      final saveCenter = tester.getCenter(saveButton);
      expect(groupCenter.dx, lessThan(saveCenter.dx));
      expect(groupCenter.dy, closeTo(saveCenter.dy, 0.5));

      await _tap(tester, _group);
      _expectRowOrder(tester, _preview, grouped);
      expect(persistedIds(), originalIds);

      await _tap(tester, find.byTooltip('Back'));
      expect(_preview, findsNothing);
      _expectRowOrder(tester, _draft, original);
      expect(persistedIds(), originalIds);

      await _tap(tester, _group);
      await _tap(tester, _save);
      expect(_preview, findsNothing);
      _expectRowOrder(tester, _draft, grouped);
      expect(persistedIds(), originalIds);

      await _tap(tester, _save);
      expect(_draft, findsNothing);
      expect(persistedIds(), grouped.map((label) => idsByLabel[label]!));
    });
  }
}
