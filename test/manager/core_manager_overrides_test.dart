import 'dart:async';

import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/core_manager.dart';
import '../helpers/core_mocks.dart';
import '../helpers/preferences.dart';

class _RecordingSetupAction extends SetupAction {
  int updates = 0;

  @override
  Future<void> updateConfigDebounce() async => updates++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => mockPreferences());

  testWidgets(
    'resync keeps MG overrides but a later dashboard edit is adopted',
    (tester) async {
      final mocks = coreMocks();
      final events = StreamController<List<CoreEventDto>>.broadcast();
      addTearDown(events.close);
      stubSilentFeeds(mocks.api);
      when(
        () => mocks.api.watchEvents(delays: true, state: true),
      ).thenAnswer((_) => events.stream);
      when(
        () => mocks.api.watchConnections(maxBatchMs: 250, counters: false),
      ).thenAnswer((_) => const Stream.empty());
      when(() => mocks.api.stopUsage()).thenAnswer((_) async {});
      when(() => mocks.api.lastWarnings()).thenAnswer((_) async => const []);
      when(() => mocks.api.providers()).thenAnswer((_) async => const []);
      const saved = PatchClashConfig(
        findProcessMode: FindProcessMode.always,
        unifiedDelay: false,
        tcpConcurrent: true,
        generalOverrideKeys: {
          GeneralOverrideKey.unifiedDelay,
          GeneralOverrideKey.tcpConcurrent,
        },
      );
      final reported = generalSettings(tcpConcurrent: false);
      when(
        () => mocks.api.general(),
      ).thenAnswer((_) async => generalState(1, general: reported));
      final setup = _RecordingSetupAction();
      final container = await pumpCoreManager(
        tester,
        mocks.controller,
        overrides: [
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(trafficStatistics: false),
          ),
          patchClashConfigProvider.overrideWithBuild((_, _) => saved),
          setupActionProvider.overrideWith(() => setup),
        ],
      );
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;
      await tester.pump();
      await tester.pump();

      expect(container.read(patchClashConfigProvider), saved);
      expect(setup.updates, 1);
      expect(container.read(updateParamsProvider).unifiedDelay, isFalse);

      events.add([
        StateChangedEvent(
          seq: 2,
          origin: ChangeOrigin.controller,
          change: generalState(2, general: reported),
        ),
      ]);
      await tester.pump();
      expect(
        container.read(patchClashConfigProvider),
        saved.copyWith(
          findProcessMode: FindProcessMode.strict,
          tcpConcurrent: false,
        ),
      );
      expect(setup.updates, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
