import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/services/weight_storage.dart';

void main() {
  group('WeightRecord と WeightStorage', () {
    test('toMap / fromMap で体脂肪率あり・なしの両方を往復できる', () {
      final withFat = WeightRecord(
        weightKg: 65.4,
        bodyFatPercent: 18.2,
        recordedAt: DateTime(2026, 4, 15, 8, 0),
        source: WeightSource.manual,
      );
      final restoredWithFat = WeightRecord.fromMap(withFat.toMap());
      expect(restoredWithFat.weightKg, 65.4);
      expect(restoredWithFat.bodyFatPercent, 18.2);
      expect(restoredWithFat.recordedAt, DateTime(2026, 4, 15, 8, 0));
      expect(restoredWithFat.source, WeightSource.manual);

      final withoutFat = WeightRecord(
        weightKg: 66.0,
        recordedAt: DateTime(2026, 4, 14, 7, 30),
        source: WeightSource.healthConnect,
      );
      final restoredWithoutFat = WeightRecord.fromMap(withoutFat.toMap());
      expect(restoredWithoutFat.weightKg, 66.0);
      expect(restoredWithoutFat.bodyFatPercent, isNull);
      expect(restoredWithoutFat.source, WeightSource.healthConnect);
    });

    test('WeightStorage で保存・追加・読み込み・クリアができる', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = WeightStorage();

      expect(await storage.loadRecords(), isEmpty);

      final first = WeightRecord(
        weightKg: 68.0,
        recordedAt: DateTime(2026, 4, 14, 8, 0),
        source: WeightSource.manual,
      );
      final second = WeightRecord(
        weightKg: 67.5,
        bodyFatPercent: 19.1,
        recordedAt: DateTime(2026, 4, 15, 8, 0),
        source: WeightSource.manual,
      );

      await storage.addRecord(first);
      await storage.addRecord(second);

      final loaded = await storage.loadRecords();
      expect(loaded.length, 2);
      expect(loaded[0].weightKg, 68.0);
      expect(loaded[1].weightKg, 67.5);
      expect(loaded[1].bodyFatPercent, 19.1);

      await storage.clearRecords();
      expect(await storage.loadRecords(), isEmpty);
    });
  });

  group('resolveWeightSummary', () {
    test('記録が空のときは null を返す', () {
      expect(
        resolveWeightSummary(manualRecords: const [], healthRecords: const []),
        isNull,
      );
    });

    test('手入力が自動同期より新しいときは手入力を採用し前回比を返す', () {
      final autoRecord = WeightRecord(
        weightKg: 68.0,
        recordedAt: DateTime(2026, 4, 15, 7, 0),
        source: WeightSource.healthConnect,
      );
      final manualRecord = WeightRecord(
        weightKg: 67.6,
        bodyFatPercent: 18.0,
        recordedAt: DateTime(2026, 4, 15, 20, 0),
        source: WeightSource.manual,
      );

      final summary = resolveWeightSummary(
        manualRecords: [manualRecord],
        healthRecords: [autoRecord],
      );

      expect(summary, isNotNull);
      expect(summary!.latest.source, WeightSource.manual);
      expect(summary.latest.weightKg, closeTo(67.6, 0.001));
      expect(summary.diffFromPreviousKg, closeTo(-0.4, 0.001));
    });

    test('自動同期が手入力より新しいときは自動同期を採用し前回比を返す', () {
      final manualRecord = WeightRecord(
        weightKg: 67.2,
        recordedAt: DateTime(2026, 4, 14, 21, 0),
        source: WeightSource.manual,
      );
      final autoRecord = WeightRecord(
        weightKg: 67.5,
        bodyFatPercent: 17.8,
        recordedAt: DateTime(2026, 4, 15, 7, 30),
        source: WeightSource.healthConnect,
      );

      final summary = resolveWeightSummary(
        manualRecords: [manualRecord],
        healthRecords: [autoRecord],
      );

      expect(summary, isNotNull);
      expect(summary!.latest.source, WeightSource.healthConnect);
      expect(summary.latest.weightKg, closeTo(67.5, 0.001));
      expect(summary.diffFromPreviousKg, closeTo(0.3, 0.001));
    });

    test('1件のみのときは前回比が null になる', () {
      final onlyRecord = WeightRecord(
        weightKg: 66.4,
        recordedAt: DateTime(2026, 4, 15, 8, 0),
        source: WeightSource.manual,
      );

      final summary = resolveWeightSummary(manualRecords: [onlyRecord]);
      expect(summary, isNotNull);
      expect(summary!.latest.weightKg, 66.4);
      expect(summary.diffFromPreviousKg, isNull);
    });
  });
}
