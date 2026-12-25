import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/chain_preset.dart';
import '../../models/custom_food.dart';
import '../../models/food.dart';
import '../../models/home_dish_preset.dart';
import '../../models/meal.dart';
import '../../models/unit_preset.dart';
import '../../services/chain_preset_database.dart';
import '../../services/custom_food_storage.dart';
import '../../services/dish_estimation_service.dart';
import '../../services/food_database.dart';
import '../../services/food_usage.dart';
import '../../services/gemini_dish_estimation_service.dart';
import '../../services/gemini_settings_storage.dart';
import '../../services/home_dish_preset_database.dart';
import '../../services/meal_storage.dart';
import '../../services/nutrition_ocr_parser.dart';
import '../../services/nutrition_ocr_service.dart';
import '../../services/open_food_facts_service.dart';
import '../../services/unit_preset_database.dart';
import 'add_custom_food_screen.dart';
import 'barcode_scanner_screen.dart';
import 'custom_food_list_screen.dart';
import 'dish_estimation_screen.dart';

/// 検索候補の出所（成分表・カスタム食品・定番商品・家庭料理・外食プリセットを区別して表示するため）。
enum _SearchCandidateSource {
  customFood('カスタム'),
  productPreset('定番商品'),
  homeDishPreset('家庭料理'),
  chainPreset('外食'),
  foodDatabase('成分表');

  final String badgeLabel;

  const _SearchCandidateSource(this.badgeLabel);
}

class _FoodSearchCandidate {
  final Food food;
  final CustomFood? customFood;
  final HomeDishPreset? homeDishPreset;
  final ChainPreset? chainPreset;
  final _SearchCandidateSource source;

  const _FoodSearchCandidate({
    required this.food,
    required this.source,
    this.customFood,
    this.homeDishPreset,
    this.chainPreset,
  });
}

class _QuickFoodEntry {
  final String label;
  final FoodUsageStat? usage;
  final VoidCallback onPressed;

  const _QuickFoodEntry({
    required this.label,
    required this.usage,
    required this.onPressed,
  });
}

class AddMealScreen extends StatefulWidget {
  final FoodDatabase? foodDatabase;
  final UnitPresetDatabase? unitPresetDatabase;
  final ChainPresetDatabase? chainPresetDatabase;
  final HomeDishPresetDatabase? homeDishPresetDatabase;

  /// スロットから渡される初期の食事区分。未指定時は現在時刻から自動判定する。
  final MealType? initialMealType;

  /// 区分自動判定の基準日時（テストから時刻を固定するための任意パラメータ）。
  final DateTime? initialDateTime;

  /// 「最近の記録」抽出元の履歴一覧。未指定時は MealStorage から読み込む。
  final List<Meal>? recentMeals;

  /// 登録済みカスタム食品一覧（テスト用差し替え可。未指定時は CustomFoodStorage から読み込む）。
  final List<CustomFood>? customFoods;

  final CustomFoodStorage? customFoodStorage;
  final OpenFoodFactsService? openFoodFactsService;
  final DishTemplateDatabase? dishTemplateDatabase;
  final GeminiSettingsStorage? geminiSettingsStorage;
  final GeminiDishEstimationService? geminiService;

  /// テストからバーコード読取を差し替えられるコールバック。
  final Future<String?> Function(BuildContext context)? onScanBarcode;

  /// テストから OCR 読取を差し替えられるコールバック。
  final Future<ParsedNutrition?> Function(OcrImageSource source)? onScanOcr;

  const AddMealScreen({
    super.key,
    this.foodDatabase,
    this.unitPresetDatabase,
    this.chainPresetDatabase,
    this.homeDishPresetDatabase,
    this.initialMealType,
    this.initialDateTime,
    this.recentMeals,
    this.customFoods,
    this.customFoodStorage,
    this.openFoodFactsService,
    this.dishTemplateDatabase,
    this.geminiSettingsStorage,
    this.geminiService,
    this.onScanBarcode,
    this.onScanOcr,
  });

  @override
  State<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends State<AddMealScreen> {
  static const List<AmountLevel> _fallbackAmountLevels = [
    AmountLevel(label: '少なめ', factor: 0.7),
    AmountLevel(label: 'ふつう', factor: 1.0),
    AmountLevel(label: '多め', factor: 1.3),
  ];

  static const int _initialHomeDishVisibleCount = 12;

  final TextEditingController foodController = TextEditingController();
  final TextEditingController quantityController = TextEditingController();
  final MealStorage mealStorage = MealStorage();

  late final CustomFoodStorage customFoodStorage;
  late final OpenFoodFactsService offService;
  late final bool _ownsOffService;
  late MealType selectedMealType;

  FoodDatabase? foodDb;
  UnitPresetDatabase? unitDb;
  ChainPresetDatabase? chainDb;
  HomeDishPresetDatabase? homeDishDb;
  Food? selectedFood;
  CustomFood? selectedCustomFood;
  ChainPreset? selectedChainPreset;
  HomeDishPreset? selectedHomeDishPreset;

  // 「よく使う食品」内の家庭料理プリセット全件展開フラグ
  bool _showAllHomeDishes = false;

  // 「よく使う食品」内の外食チェーン絞り込み（null のときは各チェーン代表メニューを表示）
  String? selectedQuickChain;

  // 履歴から選んだ食品が成分表DBに無い場合でも、100gあたりの栄養素を引き継ぐために保持する
  Meal? selectedRecentMeal;

  List<_FoodSearchCandidate> candidates = [];
  List<Meal> recentMeals = [];
  FoodUsageSummary foodUsage = const FoodUsageSummary.empty();
  List<CustomFood> customFoods = [];
  bool _isBarcodeLookupRunning = false;

  // 選択中の食品に対応する単位候補と、現在の単位・量感の選択状態
  List<UnitOption> unitOptions = [];
  UnitOption? selectedUnit;
  AmountLevel? selectedAmountLevel;

  /// 重量未公表（servingGrams == null）の外食プリセット選択時は「食分」基準で入力する。
  bool get _isServingCountMode =>
      selectedChainPreset != null && !selectedChainPreset!.hasServingGrams;

  List<AmountLevel> get _amountLevels {
    final loaded = unitDb?.amountLevels;
    if (loaded != null && loaded.isNotEmpty) {
      return loaded;
    }
    return _fallbackAmountLevels;
  }

  AmountLevel get _defaultAmountLevel {
    return unitDb?.defaultAmountLevel ??
        const AmountLevel(label: 'ふつう', factor: 1.0);
  }

  @override
  void initState() {
    super.initState();

    customFoodStorage = widget.customFoodStorage ?? CustomFoodStorage();
    if (widget.openFoodFactsService != null) {
      offService = widget.openFoodFactsService!;
      _ownsOffService = false;
    } else {
      offService = OpenFoodFactsService();
      _ownsOffService = true;
    }

    // スロットから区分が渡されていればそれを初期値にし、未指定時は時刻から自動判定する
    selectedMealType =
        widget.initialMealType ??
        inferMealType(widget.initialDateTime ?? DateTime.now());

    if (widget.recentMeals != null) {
      foodUsage = aggregateFoodUsage(widget.recentMeals!);
      recentMeals = extractRecentUniqueMeals(widget.recentMeals!);
    } else {
      _loadRecentMeals();
    }

    if (widget.customFoods != null) {
      customFoods = List<CustomFood>.from(widget.customFoods!);
    } else {
      _loadCustomFoods();
    }

    if (widget.foodDatabase != null) {
      foodDb = widget.foodDatabase;
    } else {
      FoodDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          foodDb = db;
        });
      });
    }

    if (widget.unitPresetDatabase != null) {
      unitDb = widget.unitPresetDatabase;
    } else {
      UnitPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          unitDb = db;
          // 単位DBの読み込み前に食品が選ばれていた場合も単位候補を反映する
          if (selectedFood != null &&
              selectedCustomFood == null &&
              selectedChainPreset == null &&
              selectedHomeDishPreset == null &&
              unitOptions.isEmpty) {
            _applyDefaultUnitFor(selectedFood!, db);
          }
        });
      });
    }

    if (widget.chainPresetDatabase != null) {
      chainDb = widget.chainPresetDatabase;
    } else {
      ChainPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          chainDb = db;
          final query = foodController.text.trim();
          if (selectedFood == null &&
              selectedRecentMeal == null &&
              query.isNotEmpty) {
            candidates = _buildSearchCandidates(query);
          }
        });
      }).catchError((_) {
        // アセット未同梱のテスト環境等では外食プリセットなしとして継続する
      });
    }

    if (widget.homeDishPresetDatabase != null) {
      homeDishDb = widget.homeDishPresetDatabase;
    } else {
      HomeDishPresetDatabase.load().then((db) {
        if (!mounted) {
          return;
        }
        setState(() {
          homeDishDb = db;
          final query = foodController.text.trim();
          if (selectedFood == null &&
              selectedRecentMeal == null &&
              query.isNotEmpty) {
            candidates = _buildSearchCandidates(query);
          }
        });
      }).catchError((_) {
        // アセット未同梱のテスト環境等では家庭料理プリセットなしとして継続する
      });
    }
  }

  Future<void> _loadRecentMeals() async {
    try {
      final loaded = await mealStorage.loadMeals();
      if (!mounted) {
        return;
      }
      setState(() {
        foodUsage = aggregateFoodUsage(loaded);
        recentMeals = extractRecentUniqueMeals(loaded);
        final query = foodController.text.trim();
        if (selectedFood == null &&
            selectedRecentMeal == null &&
            query.isNotEmpty) {
          candidates = _buildSearchCandidates(query);
        }
      });
    } catch (_) {
      // テスト環境などで SharedPreferences が未初期化の場合は履歴なしとして扱う
    }
  }

  Future<void> _loadCustomFoods() async {
    try {
      final loaded = await customFoodStorage.loadCustomFoods();
      if (!mounted) {
        return;
      }
      setState(() {
        customFoods = loaded;
      });
    } catch (_) {
      // テスト環境などで SharedPreferences が未初期化の場合は空リストとして扱う
    }
  }

  @override
  void dispose() {
    foodController.dispose();
    quantityController.dispose();
    if (_ownsOffService) {
      offService.dispose();
    }
    super.dispose();
  }

  void _onFoodChanged(String value) {
    setState(() {
      // 入力が変わったら選択済み食品・履歴選択・単位・量感の選択を解除する
      selectedFood = null;
      selectedCustomFood = null;
      selectedChainPreset = null;
      selectedHomeDishPreset = null;
      selectedRecentMeal = null;
      unitOptions = [];
      selectedUnit = null;
      selectedAmountLevel = null;

      final query = value.trim();
      if (query.isEmpty) {
        candidates = [];
        return;
      }

      candidates = _buildSearchCandidates(query);
    });
  }

  FoodUsageStat? _usageForCandidate(_FoodSearchCandidate candidate) {
    return foodUsage.lookup(
      foodId: candidate.food.id,
      foodName: candidate.food.name,
    );
  }

  /// カスタム食品・定番商品・家庭料理・外食プリセット・食品成分表を混ぜた検索候補を組み立てる。
  /// 使用履歴のある食品を使用回数→最近使った順で優先し、未記録の食品は従来順のまま後ろに置く。
  List<_FoodSearchCandidate> _buildSearchCandidates(String query) {
    final results = <_FoodSearchCandidate>[];
    final seenCustomNames = <String>{};

    // 1. ユーザー登録のカスタム食品
    final matchedCustoms = sortByFoodUsage(
      searchCustomFoods(customFoods, query),
      getUsage: (c) => foodUsage.lookup(foodId: c.id, foodName: c.name),
    );
    for (final custom in matchedCustoms.take(4)) {
      seenCustomNames.add(custom.name);
      results.add(
        _FoodSearchCandidate(
          food: custom.toFood(),
          customFood: custom,
          source: _SearchCandidateSource.customFood,
        ),
      );
    }

    // 2. 市販定番商品プリセット（同名カスタム食品がある場合は重複を避ける）
    final matchedProducts = sortByFoodUsage(
      searchCustomFoods(defaultProductPresets, query),
      getUsage: (p) => foodUsage.lookup(foodId: p.id, foodName: p.name),
    );
    for (final preset in matchedProducts) {
      if (seenCustomNames.contains(preset.name)) {
        continue;
      }
      results.add(
        _FoodSearchCandidate(
          food: preset.toFood(),
          customFood: preset,
          source: _SearchCandidateSource.productPreset,
        ),
      );
    }

    // 3. 家庭料理プリセット（全品推定値）
    final homeDish = homeDishDb;
    if (homeDish != null) {
      final matchedHomeDishes = sortByFoodUsage(
        homeDish.search(query),
        getUsage: (p) => foodUsage.lookup(foodId: p.id, foodName: p.name),
      );
      for (final preset in matchedHomeDishes.take(8)) {
        results.add(
          _FoodSearchCandidate(
            food: preset.toFood(),
            homeDishPreset: preset,
            source: _SearchCandidateSource.homeDishPreset,
          ),
        );
      }
    }

    // 4. 外食チェーンプリセット（チェーン名検索時に全メニューが出るよう最大8件まで表示）
    final chain = chainDb;
    if (chain != null) {
      final matchedChains = sortByFoodUsage(
        chain.search(query),
        getUsage: (p) => foodUsage.lookup(foodId: p.id, foodName: p.name),
      );
      for (final preset in matchedChains.take(8)) {
        results.add(
          _FoodSearchCandidate(
            food: preset.toFood(),
            chainPreset: preset,
            source: _SearchCandidateSource.chainPreset,
          ),
        );
      }
    }

    // 5. 日本食品標準成分表
    final db = foodDb;
    if (db != null) {
      final remaining = (12 - results.length).clamp(4, 8);
      final matchedFoods = sortByFoodUsage(
        db.search(query),
        getUsage: (f) => foodUsage.lookup(foodId: f.id, foodName: f.name),
      );
      for (final food in matchedFoods.take(remaining)) {
        results.add(
          _FoodSearchCandidate(
            food: food,
            source: _SearchCandidateSource.foodDatabase,
          ),
        );
      }
    }

    // 全ソースを横断して「使用回数→最終使用日時」で優先し、未記録は従来順を維持する
    return sortByFoodUsage(results, getUsage: _usageForCandidate);
  }

  void _clearFoodSelection() {
    setState(() {
      foodController.clear();
      quantityController.clear();
      selectedFood = null;
      selectedCustomFood = null;
      selectedChainPreset = null;
      selectedHomeDishPreset = null;
      selectedRecentMeal = null;
      candidates = [];
      unitOptions = [];
      selectedUnit = null;
      selectedAmountLevel = null;
    });
  }

  void _selectFood(Food food, {String? displayName}) {
    setState(() {
      selectedFood = food;
      selectedCustomFood = null;
      selectedChainPreset = null;
      selectedHomeDishPreset = null;
      selectedRecentMeal = null;
      foodController.text = displayName ?? food.name;
      candidates = [];

      final db = unitDb;
      if (db != null) {
        _applyDefaultUnitFor(food, db);
      } else {
        unitOptions = [];
        selectedUnit = null;
        selectedAmountLevel = null;
      }
    });
  }

  /// カスタム食品または市販定番商品プリセットを選択状態にする。
  /// 1食分の量（servingGrams）があれば単位プリセットとして自動適用する。
  void _selectCustomFood(CustomFood customFood) {
    setState(() {
      selectedFood = customFood.toFood();
      selectedCustomFood = customFood;
      selectedChainPreset = null;
      selectedHomeDishPreset = null;
      selectedRecentMeal = null;
      foodController.text = customFood.name;
      candidates = [];

      final option = customFood.unitOption;
      if (option != null) {
        unitOptions = [option];
        selectedUnit = option;
        selectedAmountLevel = _defaultAmountLevel;
        final grams = option.applyFactor(selectedAmountLevel!.factor);
        quantityController.text = _formatGrams(grams);
      } else {
        unitOptions = [];
        selectedUnit = null;
        selectedAmountLevel = null;
        quantityController.clear();
      }
    });
  }

  /// 家庭料理プリセットを「1人前」基準で選択状態にする。
  /// 1人前の目安重量と量感（少なめ/ふつう/多め）で登録できる。
  void _selectHomeDishPreset(HomeDishPreset preset) {
    setState(() {
      selectedFood = preset.toFood();
      selectedCustomFood = null;
      selectedChainPreset = null;
      selectedHomeDishPreset = preset;
      selectedRecentMeal = null;
      foodController.text = preset.name;
      candidates = [];

      final option = preset.unitOption;
      unitOptions = [option];
      selectedUnit = option;
      selectedAmountLevel = _defaultAmountLevel;
      final grams = option.applyFactor(selectedAmountLevel!.factor);
      quantityController.text = _formatGrams(grams);
    });
  }

  /// 外食チェーンプリセットを「1食分」基準で選択状態にする。
  /// 重量あり品目（ケンタッキー等）は 1食分グラムを、重量なし品目は「1食分」の食分数を入力欄にセットする。
  void _selectChainPreset(ChainPreset preset) {
    setState(() {
      selectedFood = preset.toFood();
      selectedCustomFood = null;
      selectedChainPreset = preset;
      selectedHomeDishPreset = null;
      selectedRecentMeal = null;
      foodController.text = preset.name;
      candidates = [];

      final option = preset.unitOption;
      unitOptions = [option];
      selectedUnit = option;
      selectedAmountLevel = _defaultAmountLevel;
      if (preset.hasServingGrams) {
        final grams = option.applyFactor(selectedAmountLevel!.factor);
        quantityController.text = _formatGrams(grams);
      } else {
        quantityController.text = _formatGrams(selectedAmountLevel!.factor);
      }
    });
  }

  /// 「最近の記録」から食品を選択状態にする。
  /// 過去のグラム量は引き継がず、量はこの場で改めて選ぶ。
  void _selectRecentMeal(Meal meal) {
    if (meal.foodId != null) {
      final matchedCustom = findCustomFoodById(customFoods, meal.foodId!);
      if (matchedCustom != null) {
        _selectCustomFood(matchedCustom);
        return;
      }
      final matchedHomeDish = homeDishDb?.byId(meal.foodId!);
      if (matchedHomeDish != null) {
        _selectHomeDishPreset(matchedHomeDish);
        return;
      }
      final matchedChain = chainDb?.byId(meal.foodId!);
      if (matchedChain != null) {
        _selectChainPreset(matchedChain);
        return;
      }
      final food = foodDb?.byId(meal.foodId!);
      if (food != null) {
        _selectFood(food, displayName: meal.foodName);
        return;
      }
    }

    // DBに紐付かない手入力食品などは、食品名と100gあたり栄養素のみ引き継ぎ、数量は空にする
    setState(() {
      selectedFood = null;
      selectedCustomFood = null;
      selectedChainPreset = null;
      selectedHomeDishPreset = null;
      selectedRecentMeal = meal;
      foodController.text = meal.foodName;
      quantityController.clear();
      candidates = [];
      unitOptions = [];
      selectedUnit = null;
      selectedAmountLevel = null;
    });
  }

  /// 定番食品プリセット（ごはん・食パン・卵など）から1タップで食品を選ぶ
  void _selectPreset(FoodUnitPreset preset) {
    final food = foodDb?.byId(preset.foodId);
    if (food == null) {
      return;
    }
    _selectFood(food, displayName: preset.label);
  }

  Future<void> _openAddCustomFood({
    String? initialBarcode,
    OpenFoodFactsProduct? initialProduct,
    String? initialNotice,
  }) async {
    final registered = await Navigator.push<CustomFood>(
      context,
      MaterialPageRoute(
        builder: (_) => AddCustomFoodScreen(
          initialBarcode: initialBarcode,
          initialProduct: initialProduct,
          initialNotice: initialNotice,
          customFoodStorage: customFoodStorage,
          openFoodFactsService: offService,
          onScanBarcode: widget.onScanBarcode,
          onScanOcr: widget.onScanOcr,
        ),
      ),
    );

    if (registered == null || !mounted) {
      return;
    }

    setState(() {
      customFoods = upsertCustomFoodInList(customFoods, registered);
    });
    _selectCustomFood(registered);
  }

  /// 検索にヒットしなかった料理名から推定プリセット作成画面を開き、
  /// 保存されたカスタム食品を一覧へ反映してそのまま選択状態にする。
  Future<void> _openDishEstimation(String dishName) async {
    final estimated = await Navigator.push<CustomFood>(
      context,
      MaterialPageRoute(
        builder: (_) => DishEstimationScreen(
          initialDishName: dishName,
          foodDatabase: foodDb,
          dishTemplateDatabase: widget.dishTemplateDatabase,
          customFoodStorage: customFoodStorage,
          geminiSettingsStorage: widget.geminiSettingsStorage,
          geminiService: widget.geminiService,
        ),
      ),
    );

    if (estimated == null || !mounted) {
      return;
    }

    setState(() {
      customFoods = upsertCustomFoodInList(customFoods, estimated);
    });
    _selectCustomFood(estimated);
  }

  /// カスタム食品の管理（編集・削除）画面を開き、戻ったときに最新の一覧を反映する。
  Future<void> _openManageCustomFoods() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CustomFoodListScreen(
          customFoodStorage: customFoodStorage,
          openFoodFactsService: offService,
          onScanBarcode: widget.onScanBarcode,
          onScanOcr: widget.onScanOcr,
        ),
      ),
    );

    if (!mounted) {
      return;
    }

    List<CustomFood> latest;
    try {
      latest = await customFoodStorage.loadCustomFoods();
    } catch (_) {
      return;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      customFoods = latest;

      // 選択中のユーザー登録カスタム食品が編集・削除されていたら状態を同期する
      final currentSelected = selectedCustomFood;
      if (currentSelected != null && !currentSelected.isPreset) {
        final updated = findCustomFoodById(latest, currentSelected.id);
        if (updated == null) {
          foodController.clear();
          quantityController.clear();
          selectedFood = null;
          selectedCustomFood = null;
          selectedRecentMeal = null;
          candidates = [];
          unitOptions = [];
          selectedUnit = null;
          selectedAmountLevel = null;
          return;
        }
        selectedFood = updated.toFood();
        selectedCustomFood = updated;
        foodController.text = updated.name;
        final option = updated.unitOption;
        if (option != null) {
          unitOptions = [option];
          selectedUnit = option;
          selectedAmountLevel ??= _defaultAmountLevel;
          final grams = option.applyFactor(selectedAmountLevel!.factor);
          quantityController.text = _formatGrams(grams);
        } else {
          unitOptions = [];
          selectedUnit = null;
          selectedAmountLevel = null;
        }
        return;
      }

      // 検索候補を表示中なら最新の一覧で再構築する
      final query = foodController.text.trim();
      if (selectedFood == null &&
          selectedRecentMeal == null &&
          query.isNotEmpty) {
        candidates = _buildSearchCandidates(query);
      }
    });
  }

  /// バーコード（JANコード）を読み取り、
  /// 1. まず登録済みカスタム食品に一致があればそのまま選択
  /// 2. 無ければ Open Food Facts API に問い合わせ、当たれば自動入力した登録画面へ遷移
  /// 3. 外れたらバーコードを紐付けた状態で手打ち/OCR登録画面へ誘導する
  Future<void> _scanBarcodeAndSelect() async {
    if (_isBarcodeLookupRunning) {
      return;
    }

    final scanBarcode =
        widget.onScanBarcode ??
        (ctx) => Navigator.push<String>(
          ctx,
          MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
        );

    final rawCode = await scanBarcode(context);
    if (rawCode == null || rawCode.trim().isEmpty || !mounted) {
      return;
    }

    final code = normalizeBarcode(rawCode);

    // 1. まずローカルのカスタム食品（メモリ＋ストレージ）からバーコード一致を探す
    var matched = findCustomFoodByBarcode(customFoods, code);
    if (matched == null) {
      try {
        matched = await customFoodStorage.findByBarcode(code);
      } catch (_) {
        // ストレージ未初期化時はスキップ
      }
    }

    if (!mounted) {
      return;
    }

    if (matched != null) {
      _selectCustomFood(matched);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('登録済みのカスタム食品「${matched.name}」を選択しました'),
        ),
      );
      return;
    }

    // 2. カスタム食品に無ければ Open Food Facts API に問い合わせる
    setState(() {
      _isBarcodeLookupRunning = true;
    });

    OpenFoodFactsProduct? product;
    var apiError = false;
    try {
      product = await offService.fetchProduct(code);
    } catch (_) {
      apiError = true;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _isBarcodeLookupRunning = false;
    });

    if (product != null) {
      await _openAddCustomFood(
        initialBarcode: code,
        initialProduct: product,
        initialNotice:
            'バーコード（$code）の商品情報を100gあたりで自動入力しました。内容を確認してから登録してください。',
      );
      return;
    }

    final notice = apiError
        ? '商品情報の取得に失敗しました。手入力または「成分表示OCR」で登録してください（バーコード $code と紐付けて保存されます）。'
        : 'バーコード（$code）の商品が見つかりませんでした。手入力または「成分表示OCR」で登録すると、次回からバーコードですぐ呼び出せます。';

    await _openAddCustomFood(
      initialBarcode: code,
      initialNotice: notice,
    );
  }

  /// 食品に対応する単位候補をセットし、先頭の単位×「ふつう」を自動でグラム欄へ反映する
  void _applyDefaultUnitFor(Food food, UnitPresetDatabase db) {
    unitOptions = db.optionsFor(food);
    if (unitOptions.isEmpty) {
      selectedUnit = null;
      selectedAmountLevel = null;
      return;
    }

    selectedUnit = unitOptions.first;
    selectedAmountLevel = db.defaultAmountLevel;
    final grams = selectedUnit!.applyFactor(selectedAmountLevel!.factor);
    quantityController.text = _formatGrams(grams);
  }

  void _selectUnit(UnitOption option) {
    setState(() {
      selectedUnit = option;
      selectedAmountLevel ??= _defaultAmountLevel;
      if (_isServingCountMode) {
        quantityController.text = _formatGrams(selectedAmountLevel!.factor);
      } else {
        final grams = option.applyFactor(selectedAmountLevel!.factor);
        quantityController.text = _formatGrams(grams);
      }
    });
  }

  void _selectAmountLevel(AmountLevel level) {
    // グラム手入力後でも量感を押し直せるよう、未選択時は先頭単位を使う
    final unit =
        selectedUnit ?? (unitOptions.isNotEmpty ? unitOptions.first : null);
    if (unit == null) {
      return;
    }
    setState(() {
      selectedUnit = unit;
      selectedAmountLevel = level;
      if (_isServingCountMode) {
        quantityController.text = _formatGrams(level.factor);
      } else {
        final grams = unit.applyFactor(level.factor);
        quantityController.text = _formatGrams(grams);
      }
    });
  }

  void _onQuantityChanged(String value) {
    setState(() {
      // グラムを直接編集したら、単位・量感の選択表示との食い違いを防ぐため解除する
      selectedUnit = null;
      selectedAmountLevel = null;
    });
  }

  String _formatGrams(double grams) {
    return grams == grams.roundToDouble()
        ? grams.toStringAsFixed(0)
        : grams.toStringAsFixed(1);
  }

  Widget _buildMealTypeSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: MealType.values.map((mealType) {
            final isSelected = selectedMealType == mealType;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text("${mealType.emoji} ${mealType.label}"),
                selected: isSelected,
                onSelected: (_) {
                  setState(() {
                    selectedMealType = mealType;
                  });
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildCustomFoodActions() {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('open_add_custom_food_button'),
              onPressed: _isBarcodeLookupRunning ? null : _openAddCustomFood,
              icon: const Icon(Icons.add_circle_outline, size: 18),
              label: const Text('カスタム食品登録'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('scan_barcode_button'),
              onPressed: _isBarcodeLookupRunning ? null : _scanBarcodeAndSelect,
              icon: const Icon(Icons.qr_code_scanner, size: 18),
              label: const Text('バーコード読取'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceBadge(_SearchCandidateSource source) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final Color bgColor;
    final Color fgColor;
    switch (source) {
      case _SearchCandidateSource.customFood:
        bgColor = colorScheme.primaryContainer;
        fgColor = colorScheme.onPrimaryContainer;
      case _SearchCandidateSource.productPreset:
        bgColor = colorScheme.secondaryContainer;
        fgColor = colorScheme.onSecondaryContainer;
      case _SearchCandidateSource.homeDishPreset:
        bgColor = AppColors.calories.withValues(alpha: 0.14);
        fgColor = AppColors.calories;
      case _SearchCandidateSource.chainPreset:
        bgColor = colorScheme.tertiaryContainer;
        fgColor = colorScheme.onTertiaryContainer;
      case _SearchCandidateSource.foodDatabase:
        bgColor = colorScheme.surfaceContainerHighest;
        fgColor = colorScheme.onSurfaceVariant;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        source.badgeLabel,
        style: textTheme.labelSmall?.copyWith(
          color: fgColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// 推定値を含む品目（公式がカロリーのみ公表しているサイゼリヤ等）に表示する「推定」バッジ。
  Widget _buildEstimatedBadge({Key? key}) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.fat.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: AppColors.fat.withValues(alpha: 0.55),
        ),
      ),
      child: Text(
        '推定',
        style: textTheme.labelSmall?.copyWith(
          color: AppColors.fat,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildRecentMeals() {
    if (recentMeals.isEmpty ||
        selectedFood != null ||
        selectedRecentMeal != null ||
        foodController.text.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      key: const Key('recent_meals_section'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "最近の記録",
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: recentMeals
                .map(
                  (meal) => ActionChip(
                    avatar: const Icon(Icons.history, size: 16),
                    label: Text(meal.foodName),
                    onPressed: () => _selectRecentMeal(meal),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomFoodQuickChips() {
    if (customFoods.isEmpty ||
        selectedFood != null ||
        selectedRecentMeal != null ||
        foodController.text.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;

    return Padding(
      key: const Key('registered_custom_foods_section'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                "登録したカスタム食品",
                style: textTheme.bodySmall,
              ),
              const Spacer(),
              TextButton(
                key: const Key('manage_custom_foods_inline_button'),
                onPressed: _isBarcodeLookupRunning
                    ? null
                    : _openManageCustomFoods,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('編集・削除'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: sortByFoodUsage(
              customFoods,
              getUsage: (food) => foodUsage.lookup(
                foodId: food.id,
                foodName: food.name,
              ),
            )
                .take(8)
                .map(
                  (food) => ActionChip(
                    avatar: const Icon(Icons.bookmark_outline, size: 16),
                    label: Text(food.name),
                    onPressed: () => _selectCustomFood(food),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  /// 外食チェーンプリセットの表示一覧を組み立てる。
  /// チェーン未絞り込み時は履歴のある品目を代表メニューより前に優先表示し、未記録は従来順を保つ。
  List<ChainPreset> _buildVisibleChainPresets(ChainPresetDatabase chain) {
    if (selectedQuickChain != null) {
      return sortByFoodUsage(
        chain.byChain(selectedQuickChain!),
        getUsage: (preset) => foodUsage.lookup(
          foodId: preset.id,
          foodName: preset.name,
        ),
      );
    }

    final merged = <ChainPreset>[];
    final seenIds = <String>{};
    for (final preset in chain.items) {
      final usage = foodUsage.lookup(foodId: preset.id, foodName: preset.name);
      if (usage != null && seenIds.add(preset.id)) {
        merged.add(preset);
      }
    }
    for (final rep in chain.representativeItems) {
      if (seenIds.add(rep.id)) {
        merged.add(rep);
      }
    }

    return sortByFoodUsage(
      merged,
      getUsage: (preset) => foodUsage.lookup(
        foodId: preset.id,
        foodName: preset.name,
      ),
    );
  }

  Widget _buildQuickPresets() {
    if (selectedFood != null ||
        selectedRecentMeal != null ||
        foodController.text.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    final db = unitDb;
    final hasFoodDbPresets =
        foodDb != null && db != null && db.presets.isNotEmpty;
    final homeDish = homeDishDb;
    final hasHomeDishPresets = homeDish != null && homeDish.items.isNotEmpty;
    final chain = chainDb;
    final hasChainPresets = chain != null && chain.items.isNotEmpty;
    if (!hasFoodDbPresets &&
        defaultProductPresets.isEmpty &&
        !hasHomeDishPresets &&
        !hasChainPresets) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;
    final quickEntries = <_QuickFoodEntry>[
      if (hasFoodDbPresets)
        ...db.presets.map(
          (preset) => _QuickFoodEntry(
            label: preset.label,
            usage: foodUsage.lookup(
              foodId: preset.foodId,
              foodName: preset.label,
              fallbackFoodName: preset.foodName,
            ),
            onPressed: () => _selectPreset(preset),
          ),
        ),
      // 市販定番商品プリセット（一般的な代表値）
      ...defaultProductPresets.map(
        (product) => _QuickFoodEntry(
          label: product.name,
          usage: foodUsage.lookup(foodId: product.id, foodName: product.name),
          onPressed: () => _selectCustomFood(product),
        ),
      ),
    ];
    final sortedQuickEntries = sortByFoodUsage(
      quickEntries,
      getUsage: (entry) => entry.usage,
    );

    final sortedHomeDishPresets = hasHomeDishPresets
        ? sortByFoodUsage(
            homeDish.items,
            getUsage: (preset) => foodUsage.lookup(
              foodId: preset.id,
              foodName: preset.name,
            ),
          )
        : const <HomeDishPreset>[];
    final visibleHomeDishPresets = _showAllHomeDishes
        ? sortedHomeDishPresets
        : sortedHomeDishPresets.take(_initialHomeDishVisibleCount).toList();
    final visibleChainPresets = hasChainPresets
        ? _buildVisibleChainPresets(chain)
        : const <ChainPreset>[];

    return Padding(
      key: const Key('quick_presets_section'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "よく使う食品から選ぶ",
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            key: const Key('quick_basic_presets_wrap'),
            spacing: 8,
            runSpacing: 8,
            children: sortedQuickEntries
                .map(
                  (entry) => ActionChip(
                    label: Text(entry.label),
                    onPressed: entry.onPressed,
                  ),
                )
                .toList(),
          ),
          if (hasHomeDishPresets) ...[
            const SizedBox(height: 14),
            Column(
              key: const Key('home_dish_presets_section'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      "家庭料理プリセット",
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(width: 6),
                    _buildEstimatedBadge(
                      key: const Key('home_dish_section_estimated_badge'),
                    ),
                    const Spacer(),
                    if (homeDish.items.length > _initialHomeDishVisibleCount)
                      TextButton(
                        key: const Key('toggle_all_home_dishes_button'),
                        onPressed: () {
                          setState(() {
                            _showAllHomeDishes = !_showAllHomeDishes;
                          });
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          _showAllHomeDishes
                              ? '折りたたむ'
                              : 'すべて表示（${homeDish.items.length}品）',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: visibleHomeDishPresets
                      .map(
                        (preset) => ActionChip(
                          avatar: const Icon(
                            Icons.soup_kitchen_outlined,
                            size: 16,
                          ),
                          label: Text(preset.name),
                          onPressed: () => _selectHomeDishPreset(preset),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ],
          if (hasChainPresets) ...[
            const SizedBox(height: 14),
            Text(
              "外食チェーンプリセット",
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            SingleChildScrollView(
              key: const Key('chain_filter_chips'),
              scrollDirection: Axis.horizontal,
              child: Row(
                children: chain.chainNames.map((chainName) {
                  final sample = chain.byChain(chainName).first;
                  final isSelected = selectedQuickChain == chainName;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: Key('chain_filter_$chainName'),
                      label: Text(sample.shortChainName),
                      selected: isSelected,
                      onSelected: (_) {
                        setState(() {
                          selectedQuickChain = isSelected ? null : chainName;
                        });
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              key: const Key('chain_presets_section'),
              spacing: 8,
              runSpacing: 8,
              children: visibleChainPresets.map((preset) {
                final baseLabel = selectedQuickChain != null
                    ? preset.menuName
                    : preset.name;
                final chipLabel = preset.estimated
                    ? '$baseLabel（推定）'
                    : baseLabel;
                return ActionChip(
                  avatar: const Icon(Icons.storefront_outlined, size: 16),
                  label: Text(chipLabel),
                  onPressed: () => _selectChainPreset(preset),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUnitAndAmountSelector() {
    if (selectedFood == null || unitOptions.isEmpty) {
      return const SizedBox.shrink();
    }

    final textTheme = Theme.of(context).textTheme;
    final levels = _amountLevels;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "単位",
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: unitOptions
                .map(
                  (option) => ChoiceChip(
                    label: Text(
                      _isServingCountMode
                          ? option.unit
                          : "${option.unit} (${_formatGrams(option.grams)}g)",
                    ),
                    selected:
                        selectedUnit?.unit == option.unit &&
                        selectedUnit?.grams == option.grams,
                    onSelected: (_) => _selectUnit(option),
                  ),
                )
                .toList(),
          ),
          if (levels.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _isServingCountMode ? "量感（1食分基準）" : "量感",
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: levels
                  .map(
                    (level) => ChoiceChip(
                      label: Text(level.label),
                      selected: selectedAmountLevel?.label == level.label,
                      onSelected: (_) => _selectAmountLevel(level),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSelectedPer100gInfo() {
    final textTheme = Theme.of(context).textTheme;
    final food = selectedFood;
    final recent = selectedRecentMeal;
    final chain = selectedChainPreset;
    final homeDish = selectedHomeDishPreset;
    if (food == null && recent == null) {
      return const SizedBox.shrink();
    }

    if (homeDish != null) {
      return Padding(
        key: const Key('selected_home_dish_preset_info'),
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '家庭料理プリセット',
                  style: textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (homeDish.estimated) ...[
                  const SizedBox(width: 6),
                  _buildEstimatedBadge(
                    key: const Key('selected_home_dish_estimated_badge'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              "1人前(${_formatGrams(homeDish.servingGrams)}g)あたり: "
              "${homeDish.calories.toStringAsFixed(0)} kcal / "
              "P ${homeDish.protein.toStringAsFixed(1)} g / "
              "F ${homeDish.fat.toStringAsFixed(1)} g / "
              "C ${homeDish.carbs.toStringAsFixed(1)} g",
              style: textTheme.bodySmall,
            ),
            if (homeDish.estimated &&
                homeDish.estimateNote != null &&
                homeDish.estimateNote!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                '※ ${homeDish.estimateNote!}',
                key: const Key('selected_home_dish_estimate_note'),
                style: textTheme.labelSmall?.copyWith(
                  color: AppColors.fat,
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (chain != null) {
      final servingHeader = chain.hasServingGrams
          ? '1食分(${_formatGrams(chain.servingGrams!)}g)あたり'
          : '1食分あたり';

      return Padding(
        key: const Key('selected_chain_preset_info'),
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '外食プリセット（${chain.shortChainName}）',
                  style: textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (chain.estimated) ...[
                  const SizedBox(width: 6),
                  _buildEstimatedBadge(
                    key: const Key('selected_chain_estimated_badge'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text(
              "$servingHeader: ${chain.calories.toStringAsFixed(0)} kcal / "
              "P ${chain.protein.toStringAsFixed(1)} g / "
              "F ${chain.fat.toStringAsFixed(1)} g / "
              "C ${chain.carbs.toStringAsFixed(1)} g",
              style: textTheme.bodySmall,
            ),
            if (chain.estimated &&
                chain.estimateNote != null &&
                chain.estimateNote!.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                '※ ${chain.estimateNote!}',
                key: const Key('selected_chain_estimate_note'),
                style: textTheme.labelSmall?.copyWith(
                  color: AppColors.fat,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final kcal = food != null ? food.kcal : recent!.caloriesPer100g;
    final protein = food != null ? food.protein : recent!.proteinPer100g;
    final fat = food != null ? food.fat : recent!.fatPer100g;
    final carbs = food != null ? food.carbs : recent!.carbsPer100g;

    final custom = selectedCustomFood;
    final sourceLabel = custom == null
        ? null
        : (custom.isPreset
              ? '定番商品（代表値）'
              : 'カスタム食品（${custom.category.label}）');

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sourceLabel != null) ...[
            Row(
              children: [
                Text(
                  sourceLabel,
                  style: textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (custom?.isEstimated == true) ...[
                  const SizedBox(width: 6),
                  _buildEstimatedBadge(
                    key: const Key('selected_custom_food_estimated_badge'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 2),
          ],
          Text(
            "100gあたり: ${kcal?.toStringAsFixed(0) ?? '-'} kcal / "
            "P ${protein?.toStringAsFixed(1) ?? '-'} g / "
            "F ${fat?.toStringAsFixed(1) ?? '-'} g / "
            "C ${carbs?.toStringAsFixed(1) ?? '-'} g",
            style: textTheme.bodySmall,
          ),
          if (custom?.isEstimated == true &&
              custom?.estimateNote != null &&
              custom!.estimateNote!.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              '※ ${custom.estimateNote!}',
              style: textTheme.labelSmall?.copyWith(
                color: AppColors.fat,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNutritionPreview() {
    final inputValue = double.tryParse(quantityController.text);
    if (inputValue == null || inputValue <= 0) {
      return const SizedBox.shrink();
    }

    final food = selectedFood;
    final recent = selectedRecentMeal;
    if (food == null && recent == null) {
      return const SizedBox.shrink();
    }

    final grams = _isServingCountMode
        ? selectedChainPreset!.quantityForServings(inputValue)
        : inputValue;

    final double? kcal;
    final double? protein;
    final double? fat;
    final double? carbs;

    if (food != null) {
      final scaled = food.scale(grams);
      kcal = scaled.kcal;
      protein = scaled.protein;
      fat = scaled.fat;
      carbs = scaled.carbs;
    } else {
      kcal = recent!.caloriesPer100g * grams / 100;
      protein = recent.proteinPer100g * grams / 100;
      fat = recent.fatPer100g * grams / 100;
      carbs = recent.carbsPer100g * grams / 100;
    }

    final textTheme = Theme.of(context).textTheme;
    final amountTitle = _isServingCountMode
        ? "この量（${_formatGrams(inputValue)} 食分）の目安"
        : "この量（${_formatGrams(grams)} g）の目安";

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      amountTitle,
                      style: textTheme.titleSmall,
                    ),
                  ),
                  if (selectedChainPreset?.estimated == true ||
                      selectedHomeDishPreset?.estimated == true ||
                      selectedCustomFood?.isEstimated == true)
                    _buildEstimatedBadge(),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                "${kcal?.toStringAsFixed(0) ?? '-'} kcal / "
                "P ${protein?.toStringAsFixed(1) ?? '-'} g / "
                "F ${fat?.toStringAsFixed(1) ?? '-'} g / "
                "C ${carbs?.toStringAsFixed(1) ?? '-'} g",
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.calories,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _saveMeal() {
    final food = foodController.text.trim();
    final inputValue = double.tryParse(quantityController.text.trim());

    if (food.isEmpty || inputValue == null || inputValue <= 0) {
      return;
    }

    // 重量未公表の外食プリセットは「食分」入力を Meal.quantity（1食分 = 100）へ換算して保存する
    final quantity = _isServingCountMode
        ? selectedChainPreset!.quantityForServings(inputValue)
        : inputValue;

    // 食品が成分表・カスタム食品・外食プリセットから選ばれていればその値を使う。
    // 履歴からの非DB食品の場合は100gあたり栄養素を引き継ぎ、完全手入力は0で登録する。
    final selected = selectedFood;
    final recent = selectedRecentMeal;
    final meal = Meal(
      mealType: selectedMealType,
      foodName: food,
      quantity: quantity,
      foodId: selected?.id ?? recent?.foodId,
      date: DateTime.now(),
      caloriesPer100g: selected?.kcal ?? recent?.caloriesPer100g ?? 0,
      proteinPer100g: selected?.protein ?? recent?.proteinPer100g ?? 0,
      fatPer100g: selected?.fat ?? recent?.fatPer100g ?? 0,
      carbsPer100g: selected?.carbs ?? recent?.carbsPer100g ?? 0,
    );

    Navigator.pop(context, meal);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text("${selectedMealType.emoji} ${selectedMealType.label}を追加"),
        actions: [
          IconButton(
            key: const Key('open_custom_food_list_button'),
            tooltip: 'カスタム食品の管理',
            onPressed: _isBarcodeLookupRunning ? null : _openManageCustomFoods,
            icon: const Icon(Icons.bookmarks_outlined),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: _buildMealTypeSelector(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isBarcodeLookupRunning) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: foodController,
              onChanged: _onFoodChanged,
              decoration: InputDecoration(
                hintText: "食品を検索（例：鶏むね肉、キムチ鍋、マック）",
                prefixIcon: const Icon(Icons.search),
                suffixIcon: foodController.text.isNotEmpty
                    ? IconButton(
                        tooltip: "クリア",
                        onPressed: _clearFoodSelection,
                        icon: const Icon(Icons.close),
                      )
                    : null,
              ),
            ),
            _buildCustomFoodActions(),
            if (candidates.isNotEmpty)
              Card(
                key: const Key('food_search_candidates'),
                margin: const EdgeInsets.only(top: 8),
                child: Column(
                  children: candidates
                      .map((candidate) {
                        final custom = candidate.customFood;
                        final chain = candidate.chainPreset;
                        final homeDish = candidate.homeDishPreset;
                        final isEstimated =
                            chain?.estimated == true ||
                            homeDish?.estimated == true ||
                            custom?.isEstimated == true;
                        final String subtitleText;
                        if (homeDish != null) {
                          subtitleText =
                              '1人前(${_formatGrams(homeDish.servingGrams)}g) '
                              '${homeDish.calories.toStringAsFixed(0)} kcal'
                              '${homeDish.estimated ? '（推定）' : ''}';
                        } else if (chain != null) {
                          subtitleText = chain.hasServingGrams
                              ? '1食分(${_formatGrams(chain.servingGrams!)}g) '
                                    '${chain.calories.toStringAsFixed(0)} kcal'
                                    '${chain.estimated ? '（PFC推定）' : ''}'
                              : '1食分 '
                                    '${chain.calories.toStringAsFixed(0)} kcal'
                                    '${chain.estimated ? '（PFC推定）' : ''}';
                        } else if (custom != null &&
                            custom.isEstimated &&
                            custom.unitOption != null) {
                          final opt = custom.unitOption!;
                          final servingKcal =
                              custom.caloriesPer100g * opt.grams / 100;
                          subtitleText =
                              '${opt.unit}(${_formatGrams(opt.grams)}g) '
                              '${servingKcal.toStringAsFixed(0)} kcal（${custom.category.label}・推定）';
                        } else {
                          subtitleText =
                              "100gあたり ${candidate.food.kcal?.toStringAsFixed(0) ?? '-'} kcal";
                        }

                        return ListTile(
                          dense: true,
                          title: Row(
                            children: [
                              Expanded(child: Text(candidate.food.name)),
                              if (isEstimated) ...[
                                const SizedBox(width: 6),
                                _buildEstimatedBadge(),
                              ],
                              const SizedBox(width: 6),
                              _buildSourceBadge(candidate.source),
                            ],
                          ),
                          subtitle: Text(subtitleText),
                          onTap: () {
                            if (custom != null) {
                              _selectCustomFood(custom);
                            } else if (homeDish != null) {
                              _selectHomeDishPreset(homeDish);
                            } else if (chain != null) {
                              _selectChainPreset(chain);
                            } else {
                              _selectFood(candidate.food);
                            }
                          },
                        );
                      })
                      .toList(),
                ),
              )
            else if (foodController.text.trim().isNotEmpty &&
                selectedFood == null &&
                selectedRecentMeal == null)
              Card(
                key: const Key('search_empty_estimate_card'),
                margin: const EdgeInsets.only(top: 10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '「${foodController.text.trim()}」が見つかりませんでした',
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '料理名から1人前のカロリー・PFCを推定し、カスタム食品プリセットとして保存できます。',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        key: const Key('open_dish_estimation_button'),
                        onPressed: _isBarcodeLookupRunning
                            ? null
                            : () => _openDishEstimation(
                                foodController.text.trim(),
                              ),
                        icon: const Icon(Icons.auto_fix_high_outlined),
                        label: const Text('推定してプリセットを作る'),
                      ),
                    ],
                  ),
                ),
              ),
            _buildSelectedPer100gInfo(),
            _buildRecentMeals(),
            _buildCustomFoodQuickChips(),
            _buildQuickPresets(),
            const SizedBox(height: 24),
            Text(
              "数量",
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _buildUnitAndAmountSelector(),
            TextField(
              controller: quantityController,
              onChanged: _onQuantityChanged,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                hintText: _isServingCountMode
                    ? "例：1（0.5 や 1.5 など食分で入力）"
                    : "例：150（単位で選べないときは直接入力）",
                suffixText: _isServingCountMode ? "食分" : "g",
              ),
            ),
            _buildNutritionPreview(),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saveMeal,
                icon: const Icon(Icons.check),
                label: const Text("保存"),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              "出典: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用。単位のgは目安量です。定番商品プリセットは一般的な代表値、家庭料理プリセットは1人前の代表的な推定値、外食プリセットは各社公式栄養成分表（推定表示のある品目はPFC推定値）に基づきます。",
              style: textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
