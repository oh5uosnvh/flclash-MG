import 'dart:async';

import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/proxies/card.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/glyph_finders.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

const _profileId = 17;
const _group = 'Active group';
const _otherGroup = 'Other group';
const _live = 'Live relay';
const _first = 'First relay';
const _second = 'Second relay';
const _outside = 'Outside relay';
const _protected = 'Protected relay';
const _builtIns = 'Built-ins only';
const _testUrl = 'https://example.com/generate_204';
const _multiSelect = 'Multi-select';
const _cancelSelection = 'Cancel selection';
const _deleteSelected = 'Delete selected proxies';
const _deleteTimeouts = 'Delete timed-out proxies';
const _clearGroup = 'Clear current group';
const _importClipboard = 'Import from clipboard';
const _importFile = 'Import from file';
const _members = {_live, _first, _second};
const _timedOut = {_first, _second};

class _RecordingProfilesAction extends ProfilesAction {
  final namePreviews = <(int, String)>[];
  final timeoutPreviews = <(int, String)>[];
  final deletes = <(int, String, Set<String>, bool, bool)>[];
  final imports = <(int, String)>[];

  @override
  Future<({int imported, int skipped})> importManagedNodes(
    int id,
    String text,
  ) async {
    imports.add((id, text));
    return (imported: 1, skipped: 0);
  }

  @override
  Future<Set<String>> previewGroupProxyNames(int id, String groupName) async {
    namePreviews.add((id, groupName));
    return switch (groupName) {
      _group => _members,
      _otherGroup => {_outside},
      _ => {},
    };
  }

  @override
  Future<void> deleteGroupProxies(
    int id,
    String groupName,
    Set<String> confirmed, {
    bool requireAll = false,
    bool timeoutsOnly = false,
  }) async {
    deletes.add((id, groupName, confirmed.toSet(), requireAll, timeoutsOnly));
  }

  @override
  Future<Set<String>> previewGroupProxyTimeouts(
    int id,
    String groupName,
  ) async {
    timeoutPreviews.add((id, groupName));
    return switch (groupName) {
      _group => _timedOut,
      _otherGroup => {_outside},
      _ => {},
    };
  }
}

class _RecordingProxiesAction extends ProxiesAction {
  final changes = <(String, String)>[];

  @override
  void changeProxyDebounce(String groupName, String proxyName) {
    changes.add((groupName, proxyName));
  }
}

Future<({_RecordingProfilesAction profiles, _RecordingProxiesAction proxies})>
_pumpProxies(
  WidgetTester tester, {
  ProfileType type = ProfileType.managed,
  String url = '',
  String currentGroup = _group,
  ProxiesType layout = ProxiesType.tab,
  bool hideTimeouts = false,
  String query = '',
}) async {
  const size = Size(390, 850);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final profiles = _RecordingProfilesAction();
  final proxies = _RecordingProxiesAction();
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(
        () => TestProfiles([
          Profile(
            id: _profileId,
            type: type,
            label: 'Test profile',
            url: url,
            currentGroupName: currentGroup,
            autoUpdateDuration: Duration.zero,
          ),
        ]),
      ),
      profilesActionProvider.overrideWith(() => profiles),
      proxiesActionProvider.overrideWith(() => proxies),
      importedRegionMappingProvider.overrideWith((_) async => null),
      proxiesStyleSettingProvider.overrideWithBuild(
        (_, _) =>
            ProxiesStyleProps(type: layout, hideTimeoutProxies: hideTimeouts),
      ),
      groupsProvider.overrideWithBuild(
        (_, _) => const [
          Group(
            name: _otherGroup,
            type: GroupType.Selector,
            hidden: false,
            testUrl: 'https://example.net/generate_204',
            all: [
              Proxy(name: _outside, type: 'Shadowsocks'),
              Proxy(name: _first, type: 'Shadowsocks', providerName: 'Source'),
            ],
          ),
          Group(
            name: _group,
            type: GroupType.Selector,
            now: _live,
            hidden: false,
            testUrl: _testUrl,
            all: [
              Proxy(name: _live, type: 'Shadowsocks'),
              Proxy(name: _first, type: 'Shadowsocks', providerName: 'Source'),
              Proxy(name: _second, type: 'Shadowsocks'),
              Proxy(name: _protected, type: 'Shadowsocks'),
              Proxy(name: 'DIRECT', type: 'Direct'),
              Proxy(name: _otherGroup, type: 'Selector'),
            ],
          ),
          Group(
            name: _builtIns,
            type: GroupType.Selector,
            hidden: false,
            all: [Proxy(name: 'DIRECT', type: 'Direct')],
          ),
        ],
      ),
      delayDataSourceProvider.overrideWithBuild(
        (_, _) => const {
          _testUrl: {_live: 80, _first: -1, _second: -1, _outside: -1},
        },
      ),
      if (query.isNotEmpty)
        queryProvider(QueryTag.proxies).overrideWithBuild((_, _) => query),
    ],
  );
  addTearDown(container.dispose);
  globalState.container = container;
  container.read(viewSizeProvider.notifier).value = size;
  container.read(currentProfileIdProvider.notifier).value = _profileId;

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: TestApp(
        locale: const Locale('en'),
        theme: ThemeData(platform: TargetPlatform.android),
        child: const ProxiesView(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (profiles: profiles, proxies: proxies);
}

Finder _inBar(Finder finder) =>
    find.descendant(of: find.byType(AppBar), matching: finder);

Finder _inMenu(String text) =>
    find.descendant(of: find.byType(PopupMenu), matching: find.text(text));

Finder _proxyName(String name) => find.descendant(
  of: find.byType(ProxyCard),
  matching: find.text(name, findRichText: true),
);

Finder _badge(String name) => find.descendant(
  of: find.ancestor(of: _proxyName(name), matching: find.byType(ProxyCard)),
  matching: find.byType(SelectionBadge),
);

Finder _inDialog(String label) => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.widgetWithText(TextButton, label),
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openOverflow(WidgetTester tester) =>
    _tap(tester, _inBar(find.byGlyph(AppGlyphs.more)));

Future<void> _openCardMenu(WidgetTester tester) async {
  await tester.longPress(_proxyName(_live));
  await tester.pumpAndSettle();
}

void _expectDeleteConfirmation(WidgetTester tester, String message) {
  final dialog = find.byType(AlertDialog);
  expect(dialog, findsOneWidget);
  expect(tester.widget<AlertDialog>(dialog).destructive, isTrue);
  final body = find.descendant(
    of: dialog,
    matching: find.byType(SelectableText),
  );
  expect(tester.widget<SelectableText>(body).textSpan!.toPlainText(), message);
  expect(_inDialog('Cancel').hitTestable(), findsOneWidget);
  expect(_inDialog('Delete').hitTestable(), findsOneWidget);
}

void _expectGroupDelete(
  _RecordingProfilesAction profiles,
  String group,
  Set<String> names, {
  bool requireAll = false,
  bool timeoutsOnly = false,
}) {
  expect(profiles.deletes, hasLength(1));
  final (id, groupName, confirmed, all, timeouts) = profiles.deletes.single;
  expect(
    (id, groupName, all, timeouts),
    (_profileId, group, requireAll, timeoutsOnly),
  );
  expect(confirmed, names);
}

void main() {
  testWidgets('multi-select toggles only bulk marks and positions the trash '
      'before Search', (tester) async {
    final (:profiles, :proxies) = await _pumpProxies(tester);
    final search = _inBar(find.byTooltip('Search'));
    final trash = _inBar(find.byTooltip(_deleteSelected));
    final cancelSelection = _inBar(find.byTooltip(_cancelSelection));
    expect(_badge(_live), findsOneWidget);
    expect(search.hitTestable(), findsOneWidget);
    expect(trash, findsNothing);
    expect(cancelSelection, findsNothing);

    await _openCardMenu(tester);
    final items = tester.widget<PopupMenu>(find.byType(PopupMenu)).items;
    expect(items.map((item) => item.label), [
      'Select',
      'Add to local proxies',
      _multiSelect,
    ]);
    await _tap(tester, _inMenu(_multiSelect));
    expect(cancelSelection.hitTestable(), findsOneWidget);
    expect(_badge(_live), findsNothing);
    expect(find.byType(SelectionBadge), findsNothing);
    expect(trash, findsNothing);
    expect(proxies.changes, isEmpty);
    await _tap(tester, _proxyName(_protected));
    expect(_badge(_protected), findsNothing);
    expect(trash, findsNothing);
    expect(proxies.changes, isEmpty);

    await _tap(tester, _proxyName(_first));
    expect(_badge(_first), findsOneWidget);
    expect(_badge(_live), findsNothing);
    expect(trash.hitTestable(), findsOneWidget);
    expect(search.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(trash).right,
      lessThanOrEqualTo(tester.getRect(search).left),
    );
    expect(
      tester.getCenter(trash).dy,
      closeTo(tester.getCenter(search).dy, 0.5),
    );
    final glyph = find.descendant(
      of: trash,
      matching: find.byGlyph(AppGlyphs.delete),
    );
    expect(
      tester.widget<GlyphIcon>(glyph).color,
      Theme.of(tester.element(glyph)).colorScheme.error,
    );

    await _tap(tester, _proxyName(_first));
    expect(_badge(_first), findsNothing);
    expect(trash, findsNothing);
    expect(cancelSelection.hitTestable(), findsOneWidget);

    await _tap(tester, _proxyName(_first));
    await _tap(tester, _proxyName(_live));
    await _tap(tester, _proxyName(_second));
    await _tap(tester, _proxyName(_first));
    expect(_badge(_first), findsNothing);
    expect(_badge(_live), findsOneWidget);
    expect(_badge(_second), findsOneWidget);
    expect(proxies.changes, isEmpty);

    await _tap(tester, trash);
    _expectDeleteConfirmation(
      tester,
      'Delete 2 selected proxies from “$_group”?',
    );
    expect(profiles.deletes, isEmpty);
    await _tap(tester, _inDialog('Cancel'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(profiles.deletes, isEmpty);
    expect(_badge(_live), findsOneWidget);
    expect(_badge(_second), findsOneWidget);

    await _tap(tester, cancelSelection);
    expect(cancelSelection, findsNothing);
    expect(trash, findsNothing);
    expect(_badge(_live), findsOneWidget);
    expect(_badge(_second), findsNothing);
    expect(profiles.deletes, isEmpty);

    await _openCardMenu(tester);
    await _tap(tester, _inMenu(_multiSelect));
    expect(find.byType(SelectionBadge), findsNothing);
    await _tap(tester, _proxyName(_first));
    await _tap(tester, _proxyName(_live));
    await _tap(tester, _proxyName(_second));
    await _tap(tester, _proxyName(_live));
    await _tap(tester, trash);
    _expectDeleteConfirmation(
      tester,
      'Delete 2 selected proxies from “$_group”?',
    );
    expect(profiles.deletes, isEmpty);
    await _tap(tester, _inDialog('Delete'));
    _expectGroupDelete(profiles, _group, {_first, _second});
    expect(proxies.changes, isEmpty);
  });

  testWidgets('search keeps checked names and the red trash available', (
    tester,
  ) async {
    final (:profiles, :proxies) = await _pumpProxies(tester);
    await _openCardMenu(tester);
    await _tap(tester, _inMenu(_multiSelect));
    await _tap(tester, _proxyName(_first));
    await _tap(tester, _inBar(find.byTooltip('Search')));

    final field = find.descendant(
      of: find.byType(SearchField),
      matching: find.byType(TextField),
    );
    await tester.enterText(field, _second);
    await tester.pumpAndSettle();
    expect(_proxyName(_first), findsNothing);
    await _tap(tester, _proxyName(_second));
    expect(_badge(_second), findsOneWidget);
    final trash = find.byTooltip(_deleteSelected).hitTestable();
    expect(trash, findsOneWidget);
    expect(tester.getCenter(trash).dx, lessThan(tester.getCenter(field).dx));
    await _tap(tester, trash);
    _expectDeleteConfirmation(
      tester,
      'Delete 2 selected proxies from “$_group”?',
    );
    await _tap(tester, _inDialog('Delete'));
    _expectGroupDelete(profiles, _group, {_first, _second});
    expect(proxies.changes, isEmpty);
  });

  testWidgets('clear group follows timeout deletion and only deletes after '
      'confirmation', (tester) async {
    final (:profiles, :proxies) = await _pumpProxies(tester);
    await _openOverflow(tester);
    final items = tester.widget<PopupMenu>(find.byType(PopupMenu)).items;
    final timeoutIndex = items.indexWhere(
      (item) => item.label == _deleteTimeouts,
    );
    expect(timeoutIndex, greaterThanOrEqualTo(0));
    expect(items[timeoutIndex + 1].label, _clearGroup);
    expect(
      tester.getCenter(_inMenu(_clearGroup)).dy,
      greaterThan(tester.getCenter(_inMenu(_deleteTimeouts)).dy),
    );

    await _tap(tester, _inMenu(_clearGroup));
    _expectDeleteConfirmation(
      tester,
      'Delete all 3 removable proxies in “$_group”?',
    );
    expect(profiles.namePreviews, [(_profileId, _group)]);
    expect(profiles.deletes, isEmpty);
    await _tap(tester, _inDialog('Cancel'));
    expect(profiles.deletes, isEmpty);

    await _openOverflow(tester);
    await _tap(tester, _inMenu(_clearGroup));
    _expectDeleteConfirmation(
      tester,
      'Delete all 3 removable proxies in “$_group”?',
    );
    expect(profiles.namePreviews, [(_profileId, _group), (_profileId, _group)]);
    expect(profiles.deletes, isEmpty);
    await _tap(tester, _inDialog('Delete'));
    _expectGroupDelete(profiles, _group, _members, requireAll: true);
    expect(profiles.timeoutPreviews, isEmpty);
    expect(proxies.changes, isEmpty);
  });

  testWidgets('timeout deletion scopes preview and confirmation to unfiltered '
      'leaf members of the active group', (tester) async {
    final (:profiles, :proxies) = await _pumpProxies(
      tester,
      hideTimeouts: true,
      query: _live,
    );
    expect(_proxyName(_live), findsOneWidget);
    expect(_proxyName(_first), findsNothing);
    expect(_proxyName(_second), findsNothing);
    expect(_proxyName(_outside), findsNothing);

    Future<void> openConfirmation() async {
      await _openOverflow(tester);
      await _tap(tester, _inMenu(_deleteTimeouts));
      _expectDeleteConfirmation(
        tester,
        'Delete 2 timed-out proxies from “$_group”?',
      );
      expect(profiles.timeoutPreviews.last, (_profileId, _group));
      expect(profiles.deletes, isEmpty);
    }

    await openConfirmation();
    await _tap(tester, _inDialog('Cancel'));
    expect(profiles.deletes, isEmpty);
    await openConfirmation();
    await _tap(tester, _inDialog('Delete'));
    expect(profiles.timeoutPreviews, hasLength(2));
    _expectGroupDelete(profiles, _group, _timedOut, timeoutsOnly: true);
    expect(proxies.changes, isEmpty);
  });

  for (final type in ProfileType.values) {
    testWidgets(
      '$type with a subscription URL offers deletion but not imports',
      (tester) async {
        final (:profiles, :proxies) = await _pumpProxies(
          tester,
          type: type,
          url: 'https://example.invalid/subscription',
        );
        await _openCardMenu(tester);
        expect(_inMenu('Select'), findsOneWidget);
        expect(_inMenu(_multiSelect), findsOneWidget);
        await _tap(tester, _inMenu('Select'));
        await _tap(tester, _proxyName(_first));
        expect(proxies.changes, [(_group, _live), (_group, _first)]);

        await _openOverflow(tester);
        for (final label in [_importClipboard, _importFile]) {
          expect(_inMenu(label), findsNothing);
        }
        expect(_inMenu(_deleteTimeouts), findsOneWidget);
        await _tap(tester, _inMenu(_clearGroup));
        _expectDeleteConfirmation(
          tester,
          'Delete all 3 removable proxies in “$_group”?',
        );
        await _tap(tester, _inDialog('Cancel'));
        expect(profiles.namePreviews, [(_profileId, _group)]);
        expect(profiles.deletes, isEmpty);

        await tester.longPress(_proxyName(_first));
        await tester.pumpAndSettle();
        await _tap(tester, _inMenu(_multiSelect));
        await _tap(tester, _proxyName(_first));
        await _tap(tester, _proxyName(_second));
        await _tap(tester, _inBar(find.byTooltip(_deleteSelected)));
        _expectDeleteConfirmation(
          tester,
          'Delete 2 selected proxies from “$_group”?',
        );
        await _tap(tester, _inDialog('Delete'));
        _expectGroupDelete(profiles, _group, {_first, _second});
        expect(proxies.changes, [(_group, _live), (_group, _first)]);
        expect(profiles.imports, isEmpty);
      },
    );
  }

  for (final type in [ProfileType.file, ProfileType.managed]) {
    testWidgets(
      '$type keeps overflow edits and selection in a different group',
      (tester) async {
        final (:profiles, :proxies) = await _pumpProxies(
          tester,
          type: type,
          currentGroup: _otherGroup,
        );
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async => call.method == 'Clipboard.getData'
              ? {'text': 'example proxy input'}
              : null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        await _openOverflow(tester);
        for (final label in [
          _importClipboard,
          _importFile,
          _deleteTimeouts,
          _clearGroup,
        ]) {
          expect(_inMenu(label), findsOneWidget);
        }
        await _tap(tester, _inMenu(_importClipboard));
        expect(profiles.imports, [(_profileId, 'example proxy input')]);

        await tester.longPress(_proxyName(_outside));
        await tester.pumpAndSettle();
        await _tap(tester, _inMenu(_multiSelect));
        await _tap(tester, _proxyName(_outside));
        expect(_badge(_outside), findsOneWidget);
        await _tap(tester, _inBar(find.byTooltip(_deleteSelected)));
        _expectDeleteConfirmation(
          tester,
          'Delete 1 selected proxies from “$_otherGroup”?',
        );
        await _tap(tester, _inDialog('Delete'));
        _expectGroupDelete(profiles, _otherGroup, {_outside});
        expect(proxies.changes, isEmpty);
      },
    );
  }

  testWidgets(
    'built-ins keep their normal context actions without multi-select',
    (tester) async {
      final (:profiles, :proxies) = await _pumpProxies(
        tester,
        type: ProfileType.url,
        url: 'https://example.invalid/subscription',
        currentGroup: _builtIns,
      );
      await tester.longPress(_proxyName('DIRECT'));
      await tester.pumpAndSettle();
      expect(_inMenu('Select'), findsOneWidget);
      expect(_inMenu(_multiSelect), findsNothing);
      await _tap(tester, _inMenu('Select'));
      expect(proxies.changes, [(_builtIns, 'DIRECT')]);

      await _openOverflow(tester);
      await _tap(tester, _inMenu(_clearGroup));
      expect(find.byType(AlertDialog), findsNothing);
      expect(profiles.namePreviews, [(_profileId, _builtIns)]);
      expect(profiles.deletes, isEmpty);
    },
  );

  testWidgets('clear group in list mode uses the group just opened', (
    tester,
  ) async {
    final (:profiles, proxies: _) = await _pumpProxies(
      tester,
      layout: ProxiesType.list,
    );
    await _tap(tester, find.text(_otherGroup, findRichText: true));
    expect(_proxyName(_outside), findsOneWidget);
    await _openOverflow(tester);
    await _tap(tester, _inMenu(_clearGroup));
    _expectDeleteConfirmation(
      tester,
      'Delete all 1 removable proxies in “$_otherGroup”?',
    );
    await _tap(tester, _inDialog('Delete'));
    _expectGroupDelete(profiles, _otherGroup, {_outside}, requireAll: true);
  });

  testWidgets('changing profiles while a group deletion is open prevents it', (
    tester,
  ) async {
    final (:profiles, proxies: _) = await _pumpProxies(tester);
    await _openOverflow(tester);
    await _tap(tester, _inMenu(_deleteTimeouts));
    _expectDeleteConfirmation(
      tester,
      'Delete 2 timed-out proxies from “$_group”?',
    );

    const otherId = _profileId + 1;
    final container = globalState.container;
    container
        .read(profilesProvider.notifier)
        .put(const Profile(id: otherId, autoUpdateDuration: Duration.zero));
    container.read(currentProfileIdProvider.notifier).value = otherId;
    await tester.pumpAndSettle();
    await _tap(tester, _inDialog('Delete'));
    expect(profiles.timeoutPreviews, [(_profileId, _group)]);
    expect(profiles.deletes, isEmpty);
  });

  testWidgets(
    'switching to a subscription during clipboard read aborts import',
    (tester) async {
      final (:profiles, proxies: _) = await _pumpProxies(
        tester,
        type: ProfileType.file,
      );
      final clipboard = Completer<Object?>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async =>
            call.method == 'Clipboard.getData' ? clipboard.future : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await _openOverflow(tester);
      await _tap(tester, _inMenu(_importClipboard));
      const remoteId = _profileId + 1;
      final container = globalState.container;
      container
          .read(profilesProvider.notifier)
          .put(
            const Profile(
              id: remoteId,
              type: ProfileType.url,
              url: 'https://example.invalid/subscription',
              autoUpdateDuration: Duration.zero,
            ),
          );
      container.read(currentProfileIdProvider.notifier).value = remoteId;
      clipboard.complete({'text': 'example proxy input'});
      await tester.pumpAndSettle();
      expect(profiles.imports, isEmpty);
    },
  );
}
