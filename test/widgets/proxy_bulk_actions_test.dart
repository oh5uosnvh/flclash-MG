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
const _testUrl = 'https://example.com/generate_204';
const _multiSelect = 'Multi-select';
const _cancelSelection = 'Cancel selection';
const _deleteSelected = 'Delete selected proxies';
const _deleteTimeouts = 'Delete timed-out proxies';
const _clearAll = 'Clear all proxies';
const _importClipboard = 'Import from clipboard';
const _importFile = 'Import from file';
const _owned = {_live, _first, _second, _outside};
const _timedOut = {_first, _second, _outside};

class _RecordingProfilesAction extends ProfilesAction {
  final namePreviews = <int>[];
  final proxyDeletes = <(int, Set<String>, bool)>[];
  final timeoutPreviews = <(int, Set<String>?, String?)>[];
  final timeoutDeletes = <(int, Set<String>, Set<String>?, String?)>[];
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
  Future<Set<String>> previewManagedProxyNames(int id) async {
    namePreviews.add(id);
    return _owned.toSet();
  }

  @override
  Future<void> deleteManagedProxies(
    int id,
    Set<String> confirmed, {
    bool requireAll = false,
  }) async {
    proxyDeletes.add((id, confirmed.toSet(), requireAll));
  }

  @override
  Future<Set<String>> previewManagedTimeouts(
    int id, {
    Set<String>? groupMembers,
    String? groupTestUrl,
  }) async {
    timeoutPreviews.add((id, groupMembers?.toSet(), groupTestUrl));
    return groupMembers == null
        ? _timedOut.toSet()
        : _timedOut.intersection(groupMembers);
  }

  @override
  Future<void> deleteManagedTimeouts(
    int id,
    Set<String> confirmed, {
    Set<String>? groupMembers,
    String? groupTestUrl,
  }) async {
    timeoutDeletes.add((
      id,
      confirmed.toSet(),
      groupMembers?.toSet(),
      groupTestUrl,
    ));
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
        (_, _) => ProxiesStyleProps(
          type: ProxiesType.tab,
          hideTimeoutProxies: hideTimeouts,
        ),
      ),
      groupsProvider.overrideWithBuild(
        (_, _) => const [
          Group(
            name: _otherGroup,
            type: GroupType.Selector,
            hidden: false,
            testUrl: 'https://example.net/generate_204',
            all: [Proxy(name: _outside, type: 'Shadowsocks')],
          ),
          Group(
            name: _group,
            type: GroupType.Selector,
            now: _live,
            hidden: false,
            testUrl: _testUrl,
            all: [
              Proxy(name: _live, type: 'Shadowsocks'),
              Proxy(name: _first, type: 'Shadowsocks'),
              Proxy(name: _second, type: 'Shadowsocks'),
              Proxy(name: _protected, type: 'Shadowsocks'),
              Proxy(name: 'DIRECT', type: 'Direct'),
              Proxy(name: _otherGroup, type: 'Selector'),
            ],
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

void _expectDeleteConfirmation(WidgetTester tester) {
  final dialog = find.byType(AlertDialog);
  expect(dialog, findsOneWidget);
  expect(tester.widget<AlertDialog>(dialog).destructive, isTrue);
  expect(_inDialog('Cancel').hitTestable(), findsOneWidget);
  expect(_inDialog('Delete').hitTestable(), findsOneWidget);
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
    _expectDeleteConfirmation(tester);
    expect(profiles.proxyDeletes, isEmpty);
    await _tap(tester, _inDialog('Cancel'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(profiles.proxyDeletes, isEmpty);
    expect(_badge(_live), findsOneWidget);
    expect(_badge(_second), findsOneWidget);

    await _tap(tester, cancelSelection);
    expect(cancelSelection, findsNothing);
    expect(trash, findsNothing);
    expect(_badge(_live), findsOneWidget);
    expect(_badge(_second), findsNothing);
    expect(profiles.proxyDeletes, isEmpty);

    await _openCardMenu(tester);
    await _tap(tester, _inMenu(_multiSelect));
    expect(find.byType(SelectionBadge), findsNothing);
    await _tap(tester, _proxyName(_first));
    await _tap(tester, _proxyName(_live));
    await _tap(tester, _proxyName(_second));
    await _tap(tester, _proxyName(_live));
    await _tap(tester, trash);
    _expectDeleteConfirmation(tester);
    expect(profiles.proxyDeletes, isEmpty);
    await _tap(tester, _inDialog('Delete'));
    expect(profiles.proxyDeletes, hasLength(1));
    final (id, names, requireAll) = profiles.proxyDeletes.single;
    expect(id, _profileId);
    expect(names, {_first, _second});
    expect(requireAll, isFalse);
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
    _expectDeleteConfirmation(tester);
    await _tap(tester, _inDialog('Delete'));
    final (id, names, requireAll) = profiles.proxyDeletes.single;
    expect(id, _profileId);
    expect(names, {_first, _second});
    expect(requireAll, isFalse);
    expect(proxies.changes, isEmpty);
  });

  testWidgets('clear all follows timeout deletion and only deletes after '
      'confirmation', (tester) async {
    final (:profiles, :proxies) = await _pumpProxies(tester);
    await _openOverflow(tester);
    final items = tester.widget<PopupMenu>(find.byType(PopupMenu)).items;
    final timeoutIndex = items.indexWhere(
      (item) => item.label == _deleteTimeouts,
    );
    expect(timeoutIndex, greaterThanOrEqualTo(0));
    expect(items[timeoutIndex + 1].label, _clearAll);
    expect(
      tester.getCenter(_inMenu(_clearAll)).dy,
      greaterThan(tester.getCenter(_inMenu(_deleteTimeouts)).dy),
    );

    await _tap(tester, _inMenu(_clearAll));
    _expectDeleteConfirmation(tester);
    expect(profiles.namePreviews, [_profileId]);
    expect(profiles.proxyDeletes, isEmpty);
    await _tap(tester, _inDialog('Cancel'));
    expect(profiles.proxyDeletes, isEmpty);

    await _openOverflow(tester);
    await _tap(tester, _inMenu(_clearAll));
    _expectDeleteConfirmation(tester);
    expect(profiles.namePreviews, [_profileId, _profileId]);
    expect(profiles.proxyDeletes, isEmpty);
    await _tap(tester, _inDialog('Delete'));
    expect(profiles.proxyDeletes, hasLength(1));
    final (id, names, requireAll) = profiles.proxyDeletes.single;
    expect(id, _profileId);
    expect(names, _owned);
    expect(requireAll, isTrue);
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
    const members = {_live, _first, _second, _protected};
    expect(_proxyName(_live), findsOneWidget);
    expect(_proxyName(_first), findsNothing);
    expect(_proxyName(_second), findsNothing);
    expect(_proxyName(_outside), findsNothing);

    Future<void> openConfirmation() async {
      await _openOverflow(tester);
      await _tap(tester, _inMenu(_deleteTimeouts));
      _expectDeleteConfirmation(tester);
      final (id, previewMembers, testUrl) = profiles.timeoutPreviews.last;
      expect(id, _profileId);
      expect(previewMembers, members);
      expect(testUrl, _testUrl);
      expect(profiles.timeoutDeletes, isEmpty);
    }

    await openConfirmation();
    await _tap(tester, _inDialog('Cancel'));
    expect(profiles.timeoutDeletes, isEmpty);
    await openConfirmation();
    await _tap(tester, _inDialog('Delete'));
    expect(profiles.timeoutPreviews, hasLength(2));
    expect(profiles.timeoutDeletes, hasLength(1));
    final (id, names, confirmedMembers, testUrl) =
        profiles.timeoutDeletes.single;
    expect(id, _profileId);
    expect(names, {_first, _second});
    expect(confirmedMembers, members);
    expect(testUrl, _testUrl);
    expect(profiles.proxyDeletes, isEmpty);
    expect(proxies.changes, isEmpty);
  });

  for (final type in ProfileType.values) {
    testWidgets('$type with a subscription URL hides proxy editing', (
      tester,
    ) async {
      final (:profiles, :proxies) = await _pumpProxies(
        tester,
        type: type,
        url: 'https://example.invalid/subscription',
      );
      await _openCardMenu(tester);
      expect(_inMenu('Select'), findsOneWidget);
      expect(_inMenu(_multiSelect), findsNothing);
      await _tap(tester, _inMenu('Select'));
      await _tap(tester, _proxyName(_first));
      expect(proxies.changes, [(_group, _live), (_group, _first)]);

      await _openOverflow(tester);
      for (final label in [
        _importClipboard,
        _importFile,
        _deleteTimeouts,
        _clearAll,
      ]) {
        expect(_inMenu(label), findsNothing);
      }
      expect(profiles.namePreviews, isEmpty);
      expect(profiles.timeoutPreviews, isEmpty);
      expect(profiles.proxyDeletes, isEmpty);
      expect(profiles.timeoutDeletes, isEmpty);
      expect(profiles.imports, isEmpty);
    });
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
          _clearAll,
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
        _expectDeleteConfirmation(tester);
        await _tap(tester, _inDialog('Delete'));
        final (id, names, requireAll) = profiles.proxyDeletes.single;
        expect(id, _profileId);
        expect(names, {_outside});
        expect(requireAll, isFalse);
        expect(proxies.changes, isEmpty);
      },
    );
  }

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
