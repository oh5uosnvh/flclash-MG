import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/state.dart';
import 'package:fl_clash/ui/scroll_title.dart';
import 'package:fl_clash/views/proxies/proxies.dart';
import 'package:fl_clash/views/proxies/tab.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_app.dart';
import '../helpers/test_profiles.dart';

void main() {
  testWidgets('Proxies title scrolls only the active tab group', (
    tester,
  ) async {
    setTestView(tester, const Size(390, 750));
    const profile = Profile(
      id: 1,
      currentGroupName: 'B',
      autoUpdateDuration: Duration.zero,
    );
    final container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(coreMocks().controller),
        initProvider.overrideWithBuild((_, _) => true),
        currentProfileIdProvider.overrideWithBuild((_, _) => profile.id),
        profilesProvider.overrideWith(() => TestProfiles([profile])),
        proxiesStyleSettingProvider.overrideWithBuild(
          (_, _) => const ProxiesStyleProps(type: ProxiesType.tab),
        ),
      ],
    );
    addTearDown(container.dispose);
    globalState.container = container;
    container.read(groupsProvider.notifier).value = [
      for (final name in ['B', 'C'])
        Group(
          type: GroupType.Selector,
          hidden: false,
          name: name,
          now: '$name node 40',
          all: [
            for (var i = 0; i < 80; i++)
              Proxy(name: '$name node $i', type: 'ss'),
          ],
        ),
    ];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(child: ProxiesView()),
      ),
    );
    await tester.pumpAndSettle();

    ScrollController controller(String name) => tester
        .widget<ProxyGroupView>(
          find.byWidgetPredicate(
            (widget) => widget is ProxyGroupView && widget.group.name == name,
          ),
        )
        .controller;
    final title = find.byType(ScrollTitle);
    final first = controller('B');
    expect(first.offset, first.position.minScrollExtent);
    expect(
      find.text('B node 40', findRichText: true).hitTestable(),
      findsNothing,
    );

    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(first.offset, greaterThan(first.position.minScrollExtent));
    expect(
      find.text('B node 40', findRichText: true).hitTestable(),
      findsOneWidget,
    );

    final centered = first.offset - first.position.viewportDimension / 3;
    first.jumpTo(centered);
    await tester.pump();
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(first.offset, first.position.minScrollExtent);

    first.jumpTo(centered);
    await tester.pump();
    await tester.tap(find.text('C'));
    await tester.pumpAndSettle();
    final second = controller('C');
    expect(second.offset, second.position.minScrollExtent);
    await tester.longPress(title);
    await tester.pumpAndSettle();
    expect(second.offset, second.position.maxScrollExtent);

    await tester.tap(find.text('B'));
    await tester.pumpAndSettle();
    expect(controller('B').offset, closeTo(centered, 0.1));

    container
        .read(proxiesStyleSettingProvider.notifier)
        .update((state) => state.copyWith(type: ProxiesType.list));
    await tester.pumpAndSettle();
    expect(title, findsNothing);
  });
}
