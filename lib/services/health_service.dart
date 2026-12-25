import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../models/weight_record.dart';

/// プラットフォームから取得した1件分のヘルスデータサンプル。
///
/// `health` パッケージの [HealthDataPoint] をそのまま上位層へ漏らさないための
/// 軽量な中間モデル。テストでもモックデータを作りやすくなる。
class HealthSample {
  final HealthDataType type;
  final double value;
  final DateTime dateFrom;
  final DateTime dateTo;
  final String sourceName;

  const HealthSample({
    required this.type,
    required this.value,
    required this.dateFrom,
    required this.dateTo,
    this.sourceName = '',
  });
}

/// ヘルスコネクト / HealthKit の読み取り結果をまとめたスナップショット。
///
/// 取得できなかった項目（未対応・権限なし・データなし）はすべて null にする。
class HealthSnapshot {
  final bool isAvailable;
  final bool hasPermission;
  final int? todaySteps;
  final Duration? recentSleep;
  final WeightRecord? latestWeight;
  final List<WeightRecord> recentWeights;
  final double? latestBodyFatPercent;
  final double? todayCaloriesBurned;

  const HealthSnapshot({
    this.isAvailable = false,
    this.hasPermission = false,
    this.todaySteps,
    this.recentSleep,
    this.latestWeight,
    this.recentWeights = const [],
    this.latestBodyFatPercent,
    this.todayCaloriesBurned,
  });

  /// いずれか1つでも実データが取得できているか。
  bool get hasAnyData =>
      todaySteps != null ||
      recentSleep != null ||
      latestWeight != null ||
      latestBodyFatPercent != null ||
      todayCaloriesBurned != null;
}

/// プラットフォーム依存部（health パッケージ）を抽象化するインターフェース。
///
/// 本番は [HealthPluginDataSource] を使用し、テストではモック実装を差し込むことで
/// 実機なしで読み取り・集計・フォールバック処理を検証できる。
abstract class HealthDataSource {
  /// Android（ヘルスコネクト）用のデータ型構成を使うかどうか。
  bool get isAndroidPlatform;

  /// この端末でヘルスコネクト / HealthKit が利用可能か。
  Future<bool> isAvailable();

  /// 指定データ型の読み取り権限があるか（iOS など判定不能な場合は null）。
  Future<bool?> hasPermissions(List<HealthDataType> types);

  /// 指定データ型の読み取り権限をリクエストする。
  Future<bool> requestAuthorization(List<HealthDataType> types);

  /// 指定期間の合計歩数を取得する。
  Future<int?> getTotalStepsInInterval(DateTime startTime, DateTime endTime);

  /// 指定期間・データ型のサンプルを取得する。
  Future<List<HealthSample>> getSamples({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
  });
}

/// `package:health` を使った本番用 [HealthDataSource] 実装。
class HealthPluginDataSource implements HealthDataSource {
  Health? _pluginInstance;
  bool _isConfigured = false;

  HealthPluginDataSource({Health? health}) : _pluginInstance = health;

  bool get _isSupportedMobilePlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  // 非対応環境（Web やデスクトップ等）では Health プラグイン自体を生成しない
  Health get _plugin => _pluginInstance ??= Health();

  @override
  bool get isAndroidPlatform => !kIsWeb && Platform.isAndroid;

  Future<void> _ensureConfigured() async {
    if (_isConfigured) {
      return;
    }
    await _plugin.configure();
    _isConfigured = true;
  }

  @override
  Future<bool> isAvailable() async {
    if (!_isSupportedMobilePlatform) {
      return false;
    }
    await _ensureConfigured();
    if (Platform.isAndroid) {
      return _plugin.isHealthConnectAvailable();
    }
    return true;
  }

  @override
  Future<bool?> hasPermissions(List<HealthDataType> types) async {
    if (!_isSupportedMobilePlatform) {
      return false;
    }
    await _ensureConfigured();
    final permissions = List<HealthDataAccess>.filled(
      types.length,
      HealthDataAccess.READ,
    );
    return _plugin.hasPermissions(types, permissions: permissions);
  }

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types) async {
    if (!_isSupportedMobilePlatform) {
      return false;
    }
    await _ensureConfigured();
    final permissions = List<HealthDataAccess>.filled(
      types.length,
      HealthDataAccess.READ,
    );
    return _plugin.requestAuthorization(types, permissions: permissions);
  }

  @override
  Future<int?> getTotalStepsInInterval(
    DateTime startTime,
    DateTime endTime,
  ) async {
    if (!_isSupportedMobilePlatform) {
      return null;
    }
    await _ensureConfigured();
    return _plugin.getTotalStepsInInterval(startTime, endTime);
  }

  @override
  Future<List<HealthSample>> getSamples({
    required List<HealthDataType> types,
    required DateTime startTime,
    required DateTime endTime,
  }) async {
    if (!_isSupportedMobilePlatform) {
      return const [];
    }
    await _ensureConfigured();
    final points = await _plugin.getHealthDataFromTypes(
      types: types,
      startTime: startTime,
      endTime: endTime,
    );
    final deduped = _plugin.removeDuplicates(points);

    return deduped.map((point) {
      final rawValue = point.value;
      final numeric = rawValue is NumericHealthValue
          ? rawValue.numericValue.toDouble()
          : 0.0;
      return HealthSample(
        type: point.type,
        value: numeric,
        dateFrom: point.dateFrom,
        dateTo: point.dateTo,
        sourceName: point.sourceName,
      );
    }).toList();
  }
}

/// ヘルスコネクト（および iOS HealthKit）から歩数・睡眠・体重・体脂肪率・
/// 消費カロリーを読み取るサービス。
///
/// 未対応環境・権限なし・データなし・例外発生時はすべて null を返し、
/// UI 側が安全に「未連携」と表示できるようにする。
class HealthService {
  /// 体重・体脂肪率を遡って取得する日数。
  /// ヘルスコネクトの標準権限で取得できる直近30日間に合わせる。
  static const int weightLookbackDays = 30;

  /// 直近の睡眠時間を遡って取得する時間数（直近24時間）。
  static const int sleepLookbackHours = 24;

  /// 読み取り処理の標準タイムアウト時間。
  /// プラグインが応答しない環境でも画面がローディングのまま固まらないようにする。
  static const Duration defaultReadTimeout = Duration(seconds: 3);

  final HealthDataSource _dataSource;

  /// 各読み取り呼び出しに適用するタイムアウト時間。
  final Duration readTimeout;

  HealthService({
    HealthDataSource? dataSource,
    this.readTimeout = defaultReadTimeout,
  }) : _dataSource = dataSource ?? HealthPluginDataSource();

  /// 読み取り処理にタイムアウトと例外フォールバックを適用する。
  Future<T> _withReadTimeout<T>(
    Future<T> Function() action,
    T fallback,
  ) async {
    try {
      return await action().timeout(readTimeout);
    } catch (_) {
      return fallback;
    }
  }

  /// 現在のプラットフォームで読み取り対象とするデータ型一覧。
  List<HealthDataType> get readTypes => _dataSource.isAndroidPlatform
      ? const [
          HealthDataType.WEIGHT,
          HealthDataType.BODY_FAT_PERCENTAGE,
          HealthDataType.STEPS,
          HealthDataType.SLEEP_SESSION,
          HealthDataType.TOTAL_CALORIES_BURNED,
          HealthDataType.ACTIVE_ENERGY_BURNED,
        ]
      : const [
          HealthDataType.WEIGHT,
          HealthDataType.BODY_FAT_PERCENTAGE,
          HealthDataType.STEPS,
          HealthDataType.SLEEP_ASLEEP,
          HealthDataType.ACTIVE_ENERGY_BURNED,
          HealthDataType.BASAL_ENERGY_BURNED,
        ];

  HealthDataType get _sleepType => _dataSource.isAndroidPlatform
      ? HealthDataType.SLEEP_SESSION
      : HealthDataType.SLEEP_ASLEEP;

  /// ヘルスコネクト（または HealthKit）が利用可能かどうか。
  Future<bool> isAvailable() {
    return _withReadTimeout(() => _dataSource.isAvailable(), false);
  }

  /// 読み取り権限をリクエストする。未対応環境やエラー時は false を返す。
  Future<bool> requestPermissions() async {
    final available = await isAvailable();
    if (!available) {
      return false;
    }
    try {
      return await _dataSource.requestAuthorization(readTypes);
    } catch (_) {
      return false;
    }
  }

  /// 指定したデータ型の読み取りが許可されているか確認する。
  ///
  /// Android は `true / false` を返し、iOS はプライバシー仕様上 `null` を返す。
  /// 明確に `false`（未許可）のときのみブロックし、`true` または `null` なら読み取りを試みる。
  Future<bool> _canReadTypes(List<HealthDataType> types) async {
    final available = await isAvailable();
    if (!available) {
      return false;
    }
    final permitted = await _withReadTimeout<bool?>(
      () => _dataSource.hasPermissions(types),
      false,
    );
    return permitted != false;
  }

  /// 今日の歩数（当日0:00〜現在）を取得する。取得できない場合は null。
  Future<int?> getTodaySteps({DateTime? now}) async {
    final current = now ?? DateTime.now();
    if (!await _canReadTypes(const [HealthDataType.STEPS])) {
      return null;
    }

    final startOfDay = DateTime(current.year, current.month, current.day);
    final steps = await _withReadTimeout<int?>(
      () => _dataSource.getTotalStepsInInterval(startOfDay, current),
      null,
    );
    if (steps == null || steps <= 0) {
      return null;
    }
    return steps;
  }

  /// 直近24時間の睡眠時間を取得する。取得できない場合は null。
  ///
  /// 複数アプリや複数ステージで時間帯が重なった場合でも二重加算しないよう、
  /// 開始・終了の区間をマージしてから合計時間を算出する。
  Future<Duration?> getRecentSleep({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final sleepType = _sleepType;
    if (!await _canReadTypes([sleepType])) {
      return null;
    }

    final startTime = current.subtract(
      const Duration(hours: sleepLookbackHours),
    );
    final samples = await _withReadTimeout(
      () => _dataSource.getSamples(
        types: [sleepType],
        startTime: startTime,
        endTime: current,
      ),
      const <HealthSample>[],
    );
    return _calculateTotalSleepDuration(samples);
  }

  /// 直近30日間の体脂肪率のうち最新の値を取得する。取得できない場合は null。
  Future<double?> getLatestBodyFat({DateTime? now}) async {
    final current = now ?? DateTime.now();
    if (!await _canReadTypes(const [HealthDataType.BODY_FAT_PERCENTAGE])) {
      return null;
    }

    try {
      final samples = await _fetchValidBodyFatSamples(current);
      if (samples.isEmpty) {
        return null;
      }
      return samples.first.value;
    } catch (_) {
      return null;
    }
  }

  /// 直近30日間の体重レコード一覧（新しい順）を取得する。
  /// 近い時刻に計測された体脂肪率があれば同じレコードに紐付ける。
  Future<List<WeightRecord>> getRecentWeights({DateTime? now}) async {
    final current = now ?? DateTime.now();
    if (!await _canReadTypes(const [HealthDataType.WEIGHT])) {
      return const [];
    }

    try {
      final startTime = current.subtract(
        const Duration(days: weightLookbackDays),
      );
      final weightSamples = await _withReadTimeout(
        () => _dataSource.getSamples(
          types: const [HealthDataType.WEIGHT],
          startTime: startTime,
          endTime: current,
        ),
        const <HealthSample>[],
      );

      final validWeights = weightSamples
          .where((sample) => sample.value > 0)
          .toList()
        ..sort((a, b) => b.dateTo.compareTo(a.dateTo));

      if (validWeights.isEmpty) {
        return const [];
      }

      // 体脂肪率の権限がある場合だけ併せて取得し、体重計測の前後24時間以内で最も近い値を紐付ける
      final bodyFatSamples =
          await _canReadTypes(const [HealthDataType.BODY_FAT_PERCENTAGE])
              ? await _fetchValidBodyFatSamples(current)
              : const <HealthSample>[];

      return validWeights.map((weight) {
        final matchedBodyFat = _findNearestBodyFat(
          weight.dateTo,
          bodyFatSamples,
        );
        return WeightRecord(
          weightKg: weight.value,
          bodyFatPercent: matchedBodyFat,
          recordedAt: weight.dateTo,
          source: WeightSource.healthConnect,
        );
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  /// 直近30日間の最新体重（任意で体脂肪率付き）を取得する。取得できない場合は null。
  Future<WeightRecord?> getLatestWeight({DateTime? now}) async {
    final weights = await getRecentWeights(now: now);
    if (weights.isEmpty) {
      return null;
    }
    return weights.first;
  }

  /// 今日の消費カロリー（kcal）を取得する。取得できない場合は null。
  ///
  /// Android は `TOTAL_CALORIES_BURNED` を優先し、データがない場合は
  /// `ACTIVE_ENERGY_BURNED` にフォールバックする。
  /// iOS は `ACTIVE_ENERGY_BURNED` と `BASAL_ENERGY_BURNED` を合算する。
  Future<double?> getTodayCaloriesBurned({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final startOfDay = DateTime(current.year, current.month, current.day);

    try {
      if (_dataSource.isAndroidPlatform) {
        final total = await _readSumForType(
          HealthDataType.TOTAL_CALORIES_BURNED,
          startOfDay,
          current,
        );
        if (total != null && total > 0) {
          return total;
        }
        final active = await _readSumForType(
          HealthDataType.ACTIVE_ENERGY_BURNED,
          startOfDay,
          current,
        );
        return (active != null && active > 0) ? active : null;
      }

      final active = await _readSumForType(
        HealthDataType.ACTIVE_ENERGY_BURNED,
        startOfDay,
        current,
      );
      final basal = await _readSumForType(
        HealthDataType.BASAL_ENERGY_BURNED,
        startOfDay,
        current,
      );
      if (active == null && basal == null) {
        return null;
      }
      final sum = (active ?? 0.0) + (basal ?? 0.0);
      return sum > 0 ? sum : null;
    } catch (_) {
      return null;
    }
  }

  /// ホーム画面表示用のヘルスデータをまとめて取得する。
  Future<HealthSnapshot> fetchTodaySnapshot({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final available = await isAvailable();
    if (!available) {
      return const HealthSnapshot(isAvailable: false, hasPermission: false);
    }

    // 項目ごとに個別で取得し、一部だけ権限がある場合でも取得できる項目を表示する
    final steps = await getTodaySteps(now: current);
    final sleep = await getRecentSleep(now: current);
    final recentWeights = await getRecentWeights(now: current);
    final latestWeight = recentWeights.isNotEmpty ? recentWeights.first : null;
    final latestBodyFat =
        latestWeight?.bodyFatPercent ?? await getLatestBodyFat(now: current);
    final caloriesBurned = await getTodayCaloriesBurned(now: current);

    var anyPermitted = false;
    for (final type in readTypes) {
      final permitted = await _withReadTimeout<bool?>(
        () => _dataSource.hasPermissions([type]),
        false,
      );
      if (permitted == true) {
        anyPermitted = true;
        break;
      }
    }

    return HealthSnapshot(
      isAvailable: true,
      hasPermission:
          anyPermitted ||
          steps != null ||
          sleep != null ||
          latestWeight != null ||
          latestBodyFat != null ||
          caloriesBurned != null,
      todaySteps: steps,
      recentSleep: sleep,
      latestWeight: latestWeight,
      recentWeights: recentWeights,
      latestBodyFatPercent: latestBodyFat,
      todayCaloriesBurned: caloriesBurned,
    );
  }

  Future<List<HealthSample>> _fetchValidBodyFatSamples(DateTime current) async {
    final startTime = current.subtract(
      const Duration(days: weightLookbackDays),
    );
    final samples = await _withReadTimeout(
      () => _dataSource.getSamples(
        types: const [HealthDataType.BODY_FAT_PERCENTAGE],
        startTime: startTime,
        endTime: current,
      ),
      const <HealthSample>[],
    );
    final valid = samples
        .where((sample) => sample.value > 0 && sample.value < 100)
        .toList()
      ..sort((a, b) => b.dateTo.compareTo(a.dateTo));
    return valid;
  }

  Future<double?> _readSumForType(
    HealthDataType type,
    DateTime startTime,
    DateTime endTime,
  ) async {
    if (!await _canReadTypes([type])) {
      return null;
    }
    final samples = await _withReadTimeout(
      () => _dataSource.getSamples(
        types: [type],
        startTime: startTime,
        endTime: endTime,
      ),
      const <HealthSample>[],
    );
    final valid = samples.where((sample) => sample.value > 0).toList();
    if (valid.isEmpty) {
      return null;
    }
    return valid.fold<double>(0.0, (sum, sample) => sum + sample.value);
  }

  /// 体重計測時刻の前後24時間以内で最も近い体脂肪率を返す。
  double? _findNearestBodyFat(
    DateTime weightTime,
    List<HealthSample> bodyFatSamples,
  ) {
    if (bodyFatSamples.isEmpty) {
      return null;
    }
    HealthSample? nearest;
    Duration? smallestGap;
    for (final sample in bodyFatSamples) {
      final gap = sample.dateTo.difference(weightTime).abs();
      if (gap <= const Duration(hours: 24) &&
          (smallestGap == null || gap < smallestGap)) {
        nearest = sample;
        smallestGap = gap;
      }
    }
    return nearest?.value;
  }

  /// 睡眠サンプル群から重複区間をマージした合計睡眠時間を返す。
  Duration? _calculateTotalSleepDuration(List<HealthSample> samples) {
    final intervals = <(DateTime, DateTime)>[];
    var fallbackMinutes = 0.0;

    for (final sample in samples) {
      if (sample.dateTo.isAfter(sample.dateFrom)) {
        intervals.add((sample.dateFrom, sample.dateTo));
      } else if (sample.value > 0) {
        fallbackMinutes += sample.value;
      }
    }

    if (intervals.isEmpty) {
      final rounded = fallbackMinutes.round();
      return rounded > 0 ? Duration(minutes: rounded) : null;
    }

    intervals.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(DateTime, DateTime)>[intervals.first];

    for (var i = 1; i < intervals.length; i++) {
      final current = intervals[i];
      final last = merged.last;
      if (!current.$1.isAfter(last.$2)) {
        final extendedEnd = current.$2.isAfter(last.$2) ? current.$2 : last.$2;
        merged[merged.length - 1] = (last.$1, extendedEnd);
      } else {
        merged.add(current);
      }
    }

    var total = Duration.zero;
    for (final interval in merged) {
      total += interval.$2.difference(interval.$1);
    }
    return total > Duration.zero ? total : null;
  }
}
