import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';

import 'package:fitmeal_ai/models/weight_record.dart';
import 'package:fitmeal_ai/services/health_service.dart';

class FakeHealthDataSource implements HealthDataSource {
  @override
  bool isAndroidPlatform;

  bool available;
  Map<HealthDataType, bool?> permissionsByType;
  bool authorizationResult;
  int? totalSteps;
  List<HealthSample> samples;
  bool throwOnRead;
  bool hangOnRead;
  int requestAuthorizationCallCount = 0;

  FakeHealthDataSource({
    this.isAndroidPlatform = true,
    this.available = true,
    this.permissionsByType = const {},
    this.authorizationResult = true,
    this.totalSteps,
    this.samples = const [],
    this.throwOnRead = false,
    this.hangOnRead = false,
  });

  @override
  Future<bool> isAvailable() async {
    if (hangOnRead) {
      return Completer<bool>().future;
    }
    if (throwOnRead) {
      throw Exception('platform error');
    }
    return available;
  }

  @override
  Future<bool?> hasPermissions(List<HealthDataType> types) async {
    if (hangOnRead) {
      return Completer<bool?>().future;
    }
    if (throwOnRead) {
      throw Exception('permission check error');
    }
    for (final type in types) {
      if (permissionsByType.containsKey(type)) {
        final result = permissionsByType[type];
        if (result == false) {
          return false;
        }
      }
    }
    if (types.every(permissionsByType.containsKey)) {
      return types.every((type) => permissionsByType[type] == true);
    }
    return true;
  }

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types) async {
    requestAuthorizationCallCount += 1;
    if (throwOnRead) {
      throw Exception('auth error');
    }
    if (authorizationResult) {
      permissionsByType = {
        for (final type in types) type: true,
      };
    }
    return authorizationResult;
  }

  @override
  Future<int?> getTotalStepsInInterval(
    DateTime startTime,
    DateTime endTime,
  ) async {
    if (throwOnRead) {
      throw Exception('steps read error');
    }
    return totalSteps;
  }

  @override
  Future<List<HealthSample>> getSamples({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    if (throwOnRead) {
      throw Exception('samples read error');
    }
    return samples.where((sample) {
      return types.contains(sample.type) &&
          !sample.dateTo.isBefore(startTime) &&
          !sample.dateFrom.isAfter(endTime);
    }).toList();
  }
}

void main() {
  final now = DateTime(2026, 4, 15, 19, 30);

  group('HealthService（モック検証）', () {
    test('ヘルスコネクト未対応端末では全項目 null、権限リクエストは false になる', () async {
      final service = HealthService(
        dataSource: FakeHealthDataSource(available: false),
      );

      expect(await service.isAvailable(), isFalse);
      expect(await service.requestPermissions(), isFalse);
      expect(await service.getTodaySteps(now: now), isNull);
      expect(await service.getRecentSleep(now: now), isNull);
      expect(await service.getLatestWeight(now: now), isNull);
      expect(await service.getLatestBodyFat(now: now), isNull);
      expect(await service.getTodayCaloriesBurned(now: now), isNull);

      final snapshot = await service.fetchTodaySnapshot(now: now);
      expect(snapshot.isAvailable, isFalse);
      expect(snapshot.hasPermission, isFalse);
      expect(snapshot.hasAnyData, isFalse);
    });

    test('権限が拒否されている場合は全項目 null を返す', () async {
      final denied = {
        for (final type in HealthDataType.values) type: false,
      };
      final service = HealthService(
        dataSource: FakeHealthDataSource(
          available: true,
          permissionsByType: denied,
          totalSteps: 9000,
        ),
      );

      final snapshot = await service.fetchTodaySnapshot(now: now);
      expect(snapshot.isAvailable, isTrue);
      expect(snapshot.hasPermission, isFalse);
      expect(snapshot.todaySteps, isNull);
      expect(snapshot.recentSleep, isNull);
      expect(snapshot.latestWeight, isNull);
      expect(snapshot.todayCaloriesBurned, isNull);
    });

    test('データが存在しない場合（歩数0・空サンプル）は null を返す', () async {
      final service = HealthService(
        dataSource: FakeHealthDataSource(
          available: true,
          totalSteps: 0,
          samples: const [],
        ),
      );

      expect(await service.getTodaySteps(now: now), isNull);
      expect(await service.getRecentSleep(now: now), isNull);
      expect(await service.getLatestWeight(now: now), isNull);
      expect(await service.getLatestBodyFat(now: now), isNull);
      expect(await service.getTodayCaloriesBurned(now: now), isNull);
    });

    test('歩数・睡眠（重複区間マージ）・最新体重と体脂肪率・消費カロリーを正しく取得できる', () async {
      final dataSource = FakeHealthDataSource(
        available: true,
        totalSteps: 7450,
        samples: [
          // 重複を含む睡眠セッション（23:00〜06:00 と 05:30〜06:30 -> 合計7時間30分）
          HealthSample(
            type: HealthDataType.SLEEP_SESSION,
            value: 420,
            dateFrom: DateTime(2026, 4, 14, 23, 0),
            dateTo: DateTime(2026, 4, 15, 6, 0),
          ),
          HealthSample(
            type: HealthDataType.SLEEP_SESSION,
            value: 60,
            dateFrom: DateTime(2026, 4, 15, 5, 30),
            dateTo: DateTime(2026, 4, 15, 6, 30),
          ),
          // 体重（2日分）と体脂肪率
          HealthSample(
            type: HealthDataType.WEIGHT,
            value: 67.8,
            dateFrom: DateTime(2026, 4, 14, 7, 10),
            dateTo: DateTime(2026, 4, 14, 7, 10),
          ),
          HealthSample(
            type: HealthDataType.WEIGHT,
            value: 67.3,
            dateFrom: DateTime(2026, 4, 15, 7, 15),
            dateTo: DateTime(2026, 4, 15, 7, 15),
          ),
          HealthSample(
            type: HealthDataType.BODY_FAT_PERCENTAGE,
            value: 17.6,
            dateFrom: DateTime(2026, 4, 15, 7, 16),
            dateTo: DateTime(2026, 4, 15, 7, 16),
          ),
          // 消費カロリー（Android は TOTAL_CALORIES_BURNED を優先）
          HealthSample(
            type: HealthDataType.TOTAL_CALORIES_BURNED,
            value: 1200,
            dateFrom: DateTime(2026, 4, 15, 0, 0),
            dateTo: DateTime(2026, 4, 15, 12, 0),
          ),
          HealthSample(
            type: HealthDataType.TOTAL_CALORIES_BURNED,
            value: 950,
            dateFrom: DateTime(2026, 4, 15, 12, 0),
            dateTo: DateTime(2026, 4, 15, 19, 0),
          ),
        ],
      );
      final service = HealthService(dataSource: dataSource);

      final snapshot = await service.fetchTodaySnapshot(now: now);

      expect(snapshot.isAvailable, isTrue);
      expect(snapshot.hasPermission, isTrue);
      expect(snapshot.todaySteps, 7450);
      expect(snapshot.recentSleep, const Duration(hours: 7, minutes: 30));
      expect(snapshot.latestWeight, isNotNull);
      expect(snapshot.latestWeight!.weightKg, closeTo(67.3, 0.001));
      expect(snapshot.latestWeight!.bodyFatPercent, closeTo(17.6, 0.001));
      expect(snapshot.latestWeight!.source, WeightSource.healthConnect);
      expect(snapshot.recentWeights.length, 2);
      expect(snapshot.todayCaloriesBurned, closeTo(2150, 0.001));
    });

    test('Android で TOTAL_CALORIES_BURNED が空のときは ACTIVE_ENERGY_BURNED にフォールバックする', () async {
      final service = HealthService(
        dataSource: FakeHealthDataSource(
          isAndroidPlatform: true,
          samples: [
            HealthSample(
              type: HealthDataType.ACTIVE_ENERGY_BURNED,
              value: 480.5,
              dateFrom: DateTime(2026, 4, 15, 9, 0),
              dateTo: DateTime(2026, 4, 15, 10, 0),
            ),
          ],
        ),
      );

      expect(
        await service.getTodayCaloriesBurned(now: now),
        closeTo(480.5, 0.001),
      );
    });

    test('プラットフォーム例外が発生してもクラッシュせず null / false にフォールバックする', () async {
      final service = HealthService(
        dataSource: FakeHealthDataSource(throwOnRead: true),
      );

      expect(await service.requestPermissions(), isFalse);
      final snapshot = await service.fetchTodaySnapshot(now: now);
      expect(snapshot.isAvailable, isFalse);
      expect(snapshot.todaySteps, isNull);
      expect(snapshot.recentSleep, isNull);
      expect(snapshot.latestWeight, isNull);
      expect(snapshot.todayCaloriesBurned, isNull);
    });

    test('requestPermissions はデータソースの requestAuthorization を呼び出す', () async {
      final dataSource = FakeHealthDataSource(authorizationResult: true);
      final service = HealthService(dataSource: dataSource);

      final result = await service.requestPermissions();
      expect(result, isTrue);
      expect(dataSource.requestAuthorizationCallCount, 1);
    });

    test('プラットフォーム非対応環境ではデフォルト実装が即座に false / null を返す', () async {
      final service = HealthService();

      expect(await service.isAvailable(), isFalse);
      expect(await service.getLatestWeight(now: now), isNull);

      final snapshot = await service.fetchTodaySnapshot(now: now);
      expect(snapshot.isAvailable, isFalse);
      expect(snapshot.hasPermission, isFalse);
      expect(snapshot.latestWeight, isNull);
    });

    test('プラグインが応答せず Future が返らない場合もタイムアウトして null / false を返す', () async {
      final service = HealthService(
        dataSource: FakeHealthDataSource(hangOnRead: true),
        readTimeout: const Duration(milliseconds: 50),
      );

      expect(await service.isAvailable(), isFalse);
      expect(await service.getLatestWeight(now: now), isNull);

      final snapshot = await service.fetchTodaySnapshot(now: now);
      expect(snapshot.isAvailable, isFalse);
      expect(snapshot.hasPermission, isFalse);
      expect(snapshot.latestWeight, isNull);
    });
  });
}
