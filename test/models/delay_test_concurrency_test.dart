import 'package:fl_clash/models/models.dart';
import 'package:test/test.dart';

import '../helpers/round_trip.dart';

void main() {
  group('AppSettingProps delay test concurrency', () {
    for (final value in [12, 24, 36, 64]) {
      test('persists $value alongside nested settings', () {
        final selected = AppSettingProps(
          delayTestConcurrency: value,
          filters: const [Filter(label: 'Sample', regex: 'sample')],
        );

        expect(selected.toJson()['delayTestConcurrency'], value);
        expect(roundTrip(selected.toJson, AppSettingProps.fromJson), selected);
      });
    }

    test('defaults to 12 when the setting is absent', () {
      expect(AppSettingProps.fromJson({}).delayTestConcurrency, 12);
    });

    test('defaults to 12 when the setting is invalid', () {
      for (final invalid in [null, 0, -1, 32, 65, '24', 24.0, true]) {
        final restored = roundTrip(
          () => {'delayTestConcurrency': invalid},
          AppSettingProps.fromJson,
        );
        expect(restored.delayTestConcurrency, 12, reason: '$invalid');
      }
    });
  });
}
