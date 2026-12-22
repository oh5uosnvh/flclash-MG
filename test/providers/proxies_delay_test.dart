import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

import '../helpers/core_mocks.dart';
import '../helpers/test_profiles.dart';

const _testUrl = 'http://delay.test';

Group _group(String name, List<Proxy> all) =>
    Group(type: GroupType.Selector, name: name, all: all);

const _proxy = Proxy(name: 'HK-01', type: 'ss');

final _delayKey = delayTestKey(_testUrl, 'HK-01');

Future<DelayResult> _delayCall(MockCoreApi api, [String? proxy, String? url]) =>
    api.testDelay(
      proxy ?? any(),
      url: url ?? any(named: 'url'),
      timeout: any(named: 'timeout'),
      abort: any(named: 'abort'),
    );

class _Probe {
  _Probe(this.name, this.url, this.timeout, Future<void>? abort) {
    unawaited(
      abort?.then((_) {
        if (!_answer.isCompleted) {
          aborted = true;
          fail(const CoreMethodException(code: 'cancelled', message: ''));
        }
      }),
    );
  }

  final String name;
  final String url;
  final int? timeout;
  final Completer<DelayResult> _answer = Completer();
  bool aborted = false;

  bool get inFlight => !_answer.isCompleted;

  Future<DelayResult> get future => _answer.future;

  void answer(int value) =>
      _answer.complete(DelayResult(name: name, url: url, value: value));

  void fail(Object error) => _answer.completeError(error);
}

List<_Probe> _stubProbes(
  MockCoreApi api, [
  void Function(_Probe probe)? drive,
]) {
  final probes = <_Probe>[];
  when(() => _delayCall(api)).thenAnswer((invocation) {
    final probe = _Probe(
      invocation.positionalArguments[0] as String,
      invocation.namedArguments[#url] as String,
      invocation.namedArguments[#timeout] as int?,
      invocation.namedArguments[#abort] as Future<void>?,
    );
    probes.add(probe);
    if (drive != null) {
      scheduleMicrotask(() => drive(probe));
    }
    return probe.future;
  });
  return probes;
}

List<Proxy> _nodes(String prefix, int count) =>
    List.generate(count, (index) => Proxy(name: '$prefix-$index', type: 'ss'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CoreMocks mocks;
  late ProviderContainer container;
  late ProxiesAction action;

  setUpAll(() {
    loadAppLocalizations(const Locale('en'));
  });
  setUp(() {
    mocks = coreMocks();
    container = ProviderContainer(
      overrides: [
        coreHandlerProvider.overrideWithValue(mocks.controller),
        profilesProvider.overrideWith(() => TestProfiles()),
        currentProfileIdProvider.overrideWithBuild((_, _) => null),
        patchClashConfigProvider.overrideWithBuild(
          (_, _) => const PatchClashConfig(testUrl: _testUrl),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(appSettingProvider, (_, _) {});
    action = container.read(proxiesActionProvider.notifier);
  });

  group('proxyDelayTest', () {
    test('marks the node pending while it runs, then records it', () async {
      final observed = <bool>[];
      when(() => _delayCall(mocks.api, 'HK-01', _testUrl)).thenAnswer((
        _,
      ) async {
        observed.add(
          container.read(pendingDelayTestsProvider).containsKey(_delayKey),
        );
        return const DelayResult(name: 'HK-01', url: _testUrl, value: 128);
      });

      await action.proxyDelayTest(_proxy);

      expect(observed, [true]);
      expect(container.read(delayDataSourceProvider)[_testUrl]?['HK-01'], 128);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('keeps the last measurement when the Core does not answer', () async {
      when(
        () => _delayCall(mocks.api, 'HK-01', _testUrl),
      ).thenThrow(TimeoutException('no answer'));
      container
          .read(delayDataSourceProvider.notifier)
          .setDelay(const Delay(name: 'HK-01', url: _testUrl, value: 42));

      await action.proxyDelayTest(_proxy);

      expect(container.read(delayDataSourceProvider)[_testUrl]?['HK-01'], 42);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('falls back to untested when a throwing call had no value', () async {
      when(
        () => _delayCall(mocks.api, 'HK-01', _testUrl),
      ).thenThrow(StateError('channel is gone'));

      await action.proxyDelayTest(_proxy);

      expect(container.read(delayDataSourceProvider)[_testUrl]?['HK-01'], null);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('does nothing when the resolved proxy name is empty', () async {
      await action.proxyDelayTest(const Proxy(name: '', type: ''));

      expect(container.read(delayDataSourceProvider), isEmpty);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
      verifyNever(() => _delayCall(mocks.api));
    });
  });

  group('delayTest', () {
    DelayTestPhase? phaseOf(String name) =>
        container.read(pendingDelayTestsProvider)[delayTestKey(_testUrl, name)];

    test('measures every proxy and bumps the sort counter', () async {
      _stubProbes(mocks.api, (probe) => probe.answer(10));
      final before = container.read(sortNumProvider);

      await action.delayTest(const [_proxy, Proxy(name: 'HK-02', type: 'ss')]);

      expect(container.read(delayDataSourceProvider)[_testUrl], {
        'HK-01': 10,
        'HK-02': 10,
      });
      expect(container.read(sortNumProvider), before + 1);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('shows each result as it arrives, on no timer', () async {
      final probes = _stubProbes(mocks.api);
      final run = action.delayTest(
        _nodes('HK', defaultDelayTestConcurrency + 1),
      );
      await pumpEventQueue();
      expect(phaseOf('HK-0'), DelayTestPhase.running);
      expect(phaseOf('HK-$defaultDelayTestConcurrency'), DelayTestPhase.queued);

      probes.first.answer(10);
      await pumpEventQueue();

      expect(container.read(delayDataSourceProvider)[_testUrl], {'HK-0': 10});
      expect(phaseOf('HK-0'), isNull);
      expect(
        phaseOf('HK-$defaultDelayTestConcurrency'),
        DelayTestPhase.running,
      );

      for (final probe in probes.where((probe) => probe.inFlight).toList()) {
        probe.answer(10);
      }
      await run;
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test(
      'every group and later request shares one window, refilled one by one',
      () async {
        const otherUrl = 'http://other.test';
        const initialConcurrency = 24;
        const updatedConcurrency = 36;
        final probes = _stubProbes(mocks.api);
        final settings = container.read(appSettingProvider.notifier);
        settings.update(
          (state) => state.copyWith(delayTestConcurrency: initialConcurrency),
        );
        int inFlight() => probes.where((probe) => probe.inFlight).length;

        final first = action.delayTestGroups([
          _group('A', _nodes('A', 20)),
          Group(
            type: GroupType.URLTest,
            name: 'B',
            testUrl: otherUrl,
            all: _nodes('B', 20),
          ),
        ]);
        await pumpEventQueue();
        expect(inFlight(), initialConcurrency);
        expect(probes.where((probe) => probe.url == otherUrl), isNotEmpty);

        settings.update(
          (state) => state.copyWith(delayTestConcurrency: updatedConcurrency),
        );
        final second = action.delayTest(_nodes('C', 10));
        await pumpEventQueue();
        expect(probes, hasLength(initialConcurrency));

        probes.first.answer(10);
        await pumpEventQueue();
        expect(probes, hasLength(initialConcurrency + 1));
        expect(probes.last.name, 'B-4');

        while (probes.any((probe) => probe.inFlight)) {
          expect(inFlight(), lessThanOrEqualTo(initialConcurrency));
          probes.firstWhere((probe) => probe.inFlight).answer(10);
          await pumpEventQueue();
        }
        await (first, second).wait;
        expect(probes, hasLength(50));

        expect(container.read(pendingDelayTestsProvider), isEmpty);
        final next = action.delayTest(_nodes('D', 40));
        try {
          await pumpEventQueue();
          expect(inFlight(), updatedConcurrency);
        } finally {
          action.cancelDelayTests();
          await next;
        }
      },
    );

    test('a target queued or in flight is not sent again', () async {
      final probes = _stubProbes(mocks.api);
      final nodes = _nodes('HK', defaultDelayTestConcurrency + 1);
      final before = container.read(sortNumProvider);

      final first = action.delayTest(nodes);
      var secondDone = false;
      final second = action
          .delayTest([nodes.first, nodes.last])
          .then((_) => secondDone = true);
      await pumpEventQueue();
      expect(probes, hasLength(defaultDelayTestConcurrency));

      probes.first.answer(10);
      await pumpEventQueue();
      expect(probes, hasLength(nodes.length));
      expect(secondDone, isFalse);
      expect(container.read(sortNumProvider), before);

      probes.last.answer(10);
      await second;
      expect(container.read(sortNumProvider), before + 1);

      for (final probe in probes.where((probe) => probe.inFlight).toList()) {
        probe.answer(10);
      }
      await first;
      expect(container.read(pendingDelayTestsProvider), isEmpty);

      final again = action.delayTest([nodes.first]);
      await pumpEventQueue();
      expect(probes, hasLength(nodes.length + 1));
      probes.last.answer(10);
      await again;
    });

    test('a tap on one node does not wait for the window', () async {
      final probes = _stubProbes(mocks.api);
      final run = action.delayTest(
        _nodes('HK', defaultDelayTestConcurrency + 1),
      );

      final tap = action.proxyDelayTest(_proxy);
      final queuedTap = action.proxyDelayTest(
        const Proxy(name: 'HK-$defaultDelayTestConcurrency', type: 'ss'),
      );
      await pumpEventQueue();

      expect(probes, hasLength(defaultDelayTestConcurrency + 1));
      expect(probes.last.name, 'HK-01');
      while (probes.any((probe) => probe.inFlight)) {
        probes.firstWhere((probe) => probe.inFlight).answer(10);
        await pumpEventQueue();
      }
      await (run, tap, queuedTap).wait;
      expect(probes, hasLength(defaultDelayTestConcurrency + 2));
    });

    test('asks for the address and the timeout the settings give', () async {
      final probes = _stubProbes(mocks.api, (probe) => probe.answer(10));
      container
          .read(appSettingProvider.notifier)
          .update((state) => state.copyWith(delayTestTimeout: 2000));

      await action.delayTest(const [_proxy]);

      expect(probes.single.url, _testUrl);
      expect(probes.single.timeout, 2000);
    });

    test('probes a node that appears twice only once', () async {
      final probes = _stubProbes(mocks.api, (probe) => probe.answer(10));

      await action.delayTest(const [_proxy, _proxy]);

      expect(probes, hasLength(1));
    });

    test('testing groups runs a shared node once per test URL', () async {
      const otherUrl = 'http://other.test';
      final probes = _stubProbes(mocks.api, (probe) => probe.answer(10));
      final before = container.read(sortNumProvider);

      await action.delayTestGroups([
        _group('A', const [_proxy]),
        _group('B', const [_proxy, Proxy(name: 'HK-02', type: 'ss')]),
        const Group(
          type: GroupType.URLTest,
          name: 'C',
          testUrl: otherUrl,
          all: [_proxy],
        ),
      ]);

      expect(
        [for (final probe in probes) '${probe.url} ${probe.name}'],
        ['$_testUrl HK-01', '$_testUrl HK-02', '$otherUrl HK-01'],
      );
      expect(container.read(sortNumProvider), before + 1);
    });

    test(
      'testing a page group probes the nodes the timeout filter hides',
      () async {
        final probes = _stubProbes(mocks.api, (probe) => probe.answer(10));
        container
            .read(groupsProvider.notifier)
            .update(
              (_) => [
                _group('Proxy', const [
                  _proxy,
                  Proxy(name: 'HK-02', type: 'ss'),
                  Proxy(name: 'JP-01', type: 'ss'),
                ]),
              ],
            );
        container
            .read(delayDataSourceProvider.notifier)
            .setDelay(const Delay(url: _testUrl, name: 'HK-02', value: -1));
        container
            .read(proxiesStyleSettingProvider.notifier)
            .update((state) => state.copyWith(hideTimeoutProxies: true));
        container.read(queryProvider(QueryTag.proxies).notifier).value = 'HK';

        await action.delayTestPageGroup('Proxy');

        expect([for (final probe in probes) probe.name], ['HK-01', 'HK-02']);
      },
    );

    test(
      'a group tested away from the proxies page ignores its search',
      () async {
        final probes = _stubProbes(mocks.api, (probe) => probe.answer(10));
        container
            .read(groupsProvider.notifier)
            .update(
              (_) => [
                _group('Proxy', const [
                  _proxy,
                  Proxy(name: 'JP-01', type: 'ss'),
                ]),
              ],
            );
        container.listen(queryProvider(QueryTag.proxies), (_, _) {});
        container.read(queryProvider(QueryTag.proxies).notifier).value = 'HK';

        await action.delayTestPageGroup('Proxy', matchSearch: false);

        expect([for (final probe in probes) probe.name], ['HK-01', 'JP-01']);
      },
    );

    test('a page group holds its testing mark until the run settles', () async {
      final probes = _stubProbes(mocks.api);
      container
          .read(groupsProvider.notifier)
          .update(
            (_) => [
              _group('Proxy', const [_proxy]),
            ],
          );

      final run = action.delayTestPageGroup('Proxy');
      await action.delayTestPageGroup('Proxy');

      expect(container.read(delayTestingGroupsProvider), {'Proxy'});
      probes.single.fail(
        const CoreMethodException(code: 'internal_error', message: 'boom'),
      );
      await run;

      expect(probes, hasLength(1));
      expect(container.read(delayTestingGroupsProvider), isEmpty);
    });

    test('drops the whole window once the transport is gone', () async {
      final probes = _stubProbes(mocks.api);
      final run = action.delayTest(
        _nodes('HK', defaultDelayTestConcurrency * 3),
      );
      await pumpEventQueue();

      probes.first.fail(
        const CoreMethodException(
          code: 'transport_disconnected',
          message: 'the Core is gone',
        ),
      );
      await run;

      expect(probes, hasLength(defaultDelayTestConcurrency));
      expect(probes.skip(1).every((probe) => probe.aborted), isTrue);
      expect(container.read(delayDataSourceProvider), isEmpty);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('a call past its guard drops only its own node', () async {
      final probes = _stubProbes(mocks.api);
      final nodes = _nodes('HK', defaultDelayTestConcurrency + 1);
      final run = action.delayTest(nodes);
      await pumpEventQueue();

      probes.first.fail(TimeoutException('no answer'));
      await pumpEventQueue();

      expect(probes, hasLength(nodes.length));
      expect(probes.any((probe) => probe.aborted), isFalse);
      expect(phaseOf('HK-0'), isNull);
      for (final probe in probes.skip(1)) {
        probe.answer(10);
      }
      await run;

      expect(
        container.read(delayDataSourceProvider)[_testUrl]?.keys,
        nodes.skip(1).map((node) => node.name),
      );
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test('a node the Core refuses leaves the others running', () async {
      _stubProbes(mocks.api, (probe) {
        if (probe.name == 'HK-1') {
          probe.fail(
            const CoreMethodException(code: 'internal', message: 'boom'),
          );
        } else {
          probe.answer(10);
        }
      });

      await action.delayTest(_nodes('HK', 3));

      final delays = container.read(delayDataSourceProvider)[_testUrl];
      expect(delays, {'HK-0': 10, 'HK-2': 10});
      expect(container.read(pendingDelayTestsProvider), isEmpty);
    });

    test(
      'a failure the Core reports for a node is stored as its delay',
      () async {
        _stubProbes(
          mocks.api,
          (probe) => probe.answer(probe.name == 'HK-01' ? -2 : -1),
        );

        await action.delayTest(const [
          _proxy,
          Proxy(name: 'HK-02', type: 'ss'),
        ]);

        final delays = container.read(delayDataSourceProvider)[_testUrl];
        expect(delays, {'HK-01': -2, 'HK-02': -1});
      },
    );

    test('cancelling aborts what is in flight and frees the window', () async {
      final probes = _stubProbes(mocks.api);
      final run = action.delayTest(
        _nodes('HK', defaultDelayTestConcurrency + 8),
      );
      await pumpEventQueue();

      probes.first.answer(10);
      action.cancelDelayTests();
      await run;

      expect(probes, hasLength(defaultDelayTestConcurrency));
      expect(probes.skip(1).every((probe) => probe.aborted), isTrue);
      expect(container.read(pendingDelayTestsProvider), isEmpty);
      expect(container.read(delayDataSourceProvider), isEmpty);

      final next = action.delayTest(_nodes('HK', defaultDelayTestConcurrency));
      await pumpEventQueue();
      expect(probes, hasLength(defaultDelayTestConcurrency * 2));
      action.cancelDelayTests();
      await next;
    });

    test('drops every spinner when the Core goes away mid-run', () async {
      final probes = _stubProbes(mocks.api);
      container.read(coreStatusProvider.notifier).value = CoreStatus.connected;

      final run = action.delayTest(const [
        _proxy,
        Proxy(name: 'HK-02', type: 'ss'),
      ]);
      await pumpEventQueue();
      expect(container.read(pendingDelayTestsProvider), isNotEmpty);

      container.read(coreStatusProvider.notifier).value =
          CoreStatus.disconnected;
      expect(container.read(pendingDelayTestsProvider), isEmpty);
      await run;

      expect(probes.every((probe) => probe.aborted), isTrue);
      expect(container.read(delayDataSourceProvider), isEmpty);
    });
  });
}
