import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/custom_food.dart';
import '../../models/dish_estimation.dart';
import '../../services/custom_food_storage.dart';
import '../../services/dish_estimation_service.dart';
import '../../services/food_database.dart';
import '../../services/gemini_dish_estimation_service.dart';
import '../../services/gemini_settings_storage.dart';

/// 料理名から1人前のカロリー・PFCを推定し、量・数値・カテゴリを修正して
/// カスタム食品プリセットとして保存する画面。
///
/// 1. まずローカル推定エンジン（代表料理50品テンプレート＋型フォールバック）を即時実行する。
/// 2. テンプレートにヒットせず型フォールバックになった場合、またはユーザーがボタンを押した場合、
///    設定画面で Gemini API キーが登録されていれば Gemini API で推定して根拠を受け取る。
/// 3. APIキー未設定・通信失敗時はローカル推定結果のみで完結し、編集して保存できる。
class DishEstimationScreen extends StatefulWidget {
  final String initialDishName;
  final FoodDatabase? foodDatabase;
  final DishTemplateDatabase? dishTemplateDatabase;
  final CustomFoodStorage? customFoodStorage;
  final GeminiSettingsStorage? geminiSettingsStorage;
  final GeminiDishEstimationService? geminiService;

  const DishEstimationScreen({
    super.key,
    this.initialDishName = '',
    this.foodDatabase,
    this.dishTemplateDatabase,
    this.customFoodStorage,
    this.geminiSettingsStorage,
    this.geminiService,
  });

  @override
  State<DishEstimationScreen> createState() => _DishEstimationScreenState();
}

class _DishEstimationScreenState extends State<DishEstimationScreen> {
  final TextEditingController _dishNameController = TextEditingController();
  final TextEditingController _servingGramsController = TextEditingController();
  final TextEditingController _servingLabelController = TextEditingController();
  final TextEditingController _caloriesController = TextEditingController();
  final TextEditingController _proteinController = TextEditingController();
  final TextEditingController _fatController = TextEditingController();
  final TextEditingController _carbsController = TextEditingController();

  late final CustomFoodStorage _customFoodStorage;
  late final GeminiSettingsStorage _geminiSettingsStorage;
  late final GeminiDishEstimationService _geminiService;
  late final bool _ownsGeminiService;

  FoodDatabase? _foodDb;
  DishTemplateDatabase? _templateDb;
  String? _geminiApiKey;

  DishEstimationResult? _currentResult;
  List<EstimatedIngredient> _ingredients = const [];
  final List<TextEditingController> _ingredientGramControllers = [];

  CustomFoodCategory _selectedCategory = CustomFoodCategory.homeDish;
  bool _isInitializing = true;
  bool _isGeminiLoading = false;
  String? _noticeMessage;
  String? _errorMessage;

  bool get _hasGeminiApiKey =>
      _geminiApiKey != null && _geminiApiKey!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _dishNameController.text = widget.initialDishName.trim();
    _customFoodStorage = widget.customFoodStorage ?? CustomFoodStorage();
    _geminiSettingsStorage =
        widget.geminiSettingsStorage ?? GeminiSettingsStorage();
    if (widget.geminiService != null) {
      _geminiService = widget.geminiService!;
      _ownsGeminiService = false;
    } else {
      _geminiService = GeminiDishEstimationService();
      _ownsGeminiService = true;
    }

    _initializeDependencies();
  }

  Future<void> _initializeDependencies() async {
    FoodDatabase? foodDb = widget.foodDatabase;
    DishTemplateDatabase? templateDb = widget.dishTemplateDatabase;
    String? apiKey;

    try {
      foodDb ??= await FoodDatabase.load();
    } catch (_) {
      foodDb = null;
    }

    try {
      templateDb ??= await DishTemplateDatabase.load();
    } catch (_) {
      templateDb = null;
    }

    try {
      apiKey = await _geminiSettingsStorage.loadApiKey();
    } catch (_) {
      apiKey = null;
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _foodDb = foodDb;
      _templateDb = templateDb;
      _geminiApiKey = apiKey;
      _isInitializing = false;
    });

    if (_dishNameController.text.trim().isNotEmpty) {
      await _runLocalEstimation(autoTriggerGeminiIfFallback: true);
    }
  }

  @override
  void dispose() {
    _dishNameController.dispose();
    _servingGramsController.dispose();
    _servingLabelController.dispose();
    _caloriesController.dispose();
    _proteinController.dispose();
    _fatController.dispose();
    _carbsController.dispose();
    _disposeIngredientControllers();
    if (_ownsGeminiService) {
      _geminiService.dispose();
    }
    super.dispose();
  }

  void _disposeIngredientControllers() {
    for (final controller in _ingredientGramControllers) {
      controller.dispose();
    }
    _ingredientGramControllers.clear();
  }

  void _applyEstimationResult(
    DishEstimationResult result, {
    String? notice,
  }) {
    _disposeIngredientControllers();
    for (final ing in result.ingredients) {
      _ingredientGramControllers.add(
        TextEditingController(text: _formatNumber(ing.grams)),
      );
    }

    _currentResult = result;
    _ingredients = List<EstimatedIngredient>.from(result.ingredients);
    _selectedCategory = result.category;
    _servingGramsController.text = _formatNumber(result.servingGrams);
    _servingLabelController.text = result.servingLabel;
    _caloriesController.text = _formatNumber(result.calories);
    _proteinController.text = _formatNumber(result.protein);
    _fatController.text = _formatNumber(result.fat);
    _carbsController.text = _formatNumber(result.carbs);
    _noticeMessage = notice;
    _errorMessage = null;
  }

  Future<void> _runLocalEstimation({
    bool autoTriggerGeminiIfFallback = false,
  }) async {
    final dishName = _dishNameController.text.trim();
    if (dishName.isEmpty) {
      setState(() {
        _errorMessage = '料理名を入力してください';
      });
      return;
    }

    final foodDb = _foodDb;
    final templateDb = _templateDb;
    if (foodDb == null || templateDb == null) {
      setState(() {
        _errorMessage = '推定用データの読み込みに失敗しました。数値を手入力して保存してください。';
      });
      return;
    }

    final service = DishEstimationService(
      foodDb: foodDb,
      templateDb: templateDb,
    );
    final localResult = service.estimateLocally(dishName);

    setState(() {
      _applyEstimationResult(localResult);
    });

    // テンプレートに引けなかった（型フォールバック）かつ API キー設定済みなら自動で Gemini 推定を試みる
    if (autoTriggerGeminiIfFallback &&
        localResult.source.isLocalFallback &&
        _hasGeminiApiKey) {
      await _runGeminiEstimation(isAutoFallback: true);
    }
  }

  Future<void> _runGeminiEstimation({bool isAutoFallback = false}) async {
    if (_isGeminiLoading) {
      return;
    }

    final dishName = _dishNameController.text.trim();
    if (dishName.isEmpty) {
      setState(() {
        _errorMessage = '料理名を入力してください';
      });
      return;
    }

    final apiKey = _geminiApiKey?.trim();
    if (apiKey == null || apiKey.isEmpty) {
      setState(() {
        _noticeMessage =
            'Gemini APIキーが未設定です。設定画面でキーを登録するとAI推定が使えます（ローカル推定のみで保存できます）。';
      });
      return;
    }

    setState(() {
      _isGeminiLoading = true;
      _errorMessage = null;
      if (isAutoFallback) {
        _noticeMessage = 'ローカルの型概算を表示中です。Gemini AI で詳しく推定しています…';
      }
    });

    try {
      final aiResult = await _geminiService.estimateDish(
        dishName: dishName,
        apiKey: apiKey,
        fallbackCategory: _selectedCategory,
      );
      if (!mounted) {
        return;
      }

      if (aiResult == null) {
        setState(() {
          _isGeminiLoading = false;
          _noticeMessage =
              'Gemini AI から有効な推定値を取得できなかったため、ローカル推定の結果を表示しています。';
        });
        return;
      }

      setState(() {
        _isGeminiLoading = false;
        _applyEstimationResult(
          aiResult,
          notice: 'Gemini AI の推定結果を反映しました。保存前に量や数値を自由に修正できます。',
        );
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isGeminiLoading = false;
        _noticeMessage =
            'Gemini AI との通信に失敗したため、ローカル推定の結果を表示しています。このまま編集して保存できます。';
      });
    }
  }

  /// ローカル推定の材料グラム数が編集されたとき、成分表から合計値をリアルタイム再計算する。
  void _onIngredientGramsChanged(int index, String rawValue) {
    final parsed = double.tryParse(rawValue.trim());
    if (parsed == null || parsed < 0) {
      return;
    }
    final current = _currentResult;
    final foodDb = _foodDb;
    if (current == null || foodDb == null) {
      return;
    }

    final updated = List<EstimatedIngredient>.from(_ingredients);
    updated[index] = updated[index].copyWith(grams: parsed);

    final hasFoodIds = updated.any(
      (item) => item.foodId != null && item.foodId!.isNotEmpty,
    );
    if (!hasFoodIds) {
      setState(() {
        _ingredients = updated;
      });
      return;
    }

    final recalculated = recalculateEstimationWithIngredients(
      current,
      updated,
      foodDb,
    );

    setState(() {
      _currentResult = recalculated;
      _ingredients = List<EstimatedIngredient>.from(recalculated.ingredients);
      _servingGramsController.text = _formatNumber(recalculated.servingGrams);
      _caloriesController.text = _formatNumber(recalculated.calories);
      _proteinController.text = _formatNumber(recalculated.protein);
      _fatController.text = _formatNumber(recalculated.fat);
      _carbsController.text = _formatNumber(recalculated.carbs);
      _errorMessage = null;
    });
  }

  double? _parseOptionalNonNegative(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 0.0;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed < 0) {
      return null;
    }
    return parsed;
  }

  Future<void> _savePreset() async {
    final name = _dishNameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _errorMessage = '料理名を入力してください';
      });
      return;
    }

    final servingGrams = double.tryParse(_servingGramsController.text.trim());
    if (servingGrams == null || servingGrams <= 0) {
      setState(() {
        _errorMessage = '1人前の量（g）は 0 より大きい数値で入力してください';
      });
      return;
    }

    final calories = double.tryParse(_caloriesController.text.trim());
    if (calories == null || calories < 0) {
      setState(() {
        _errorMessage = 'カロリーは 0 以上の数値で入力してください';
      });
      return;
    }

    final protein = _parseOptionalNonNegative(_proteinController.text);
    final fat = _parseOptionalNonNegative(_fatController.text);
    final carbs = _parseOptionalNonNegative(_carbsController.text);
    if (protein == null || fat == null || carbs == null) {
      setState(() {
        _errorMessage = 'タンパク質・脂質・炭水化物は 0 以上の数値で入力してください';
      });
      return;
    }

    final servingLabel = _servingLabelController.text.trim().isNotEmpty
        ? _servingLabelController.text.trim()
        : '1人前';

    final note = _currentResult != null
        ? '${_currentResult!.source.label}: ${_currentResult!.rationale}'
        : '料理名からの推定プリセット';

    final customFood = CustomFood.fromServing(
      id: 'custom_est_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      servingGrams: servingGrams,
      caloriesPerServing: calories,
      proteinPerServing: protein,
      fatPerServing: fat,
      carbsPerServing: carbs,
      servingLabel: servingLabel,
      category: _selectedCategory,
      isEstimated: true,
      estimateNote: note,
    );

    await _customFoodStorage.upsertCustomFood(customFood);
    if (!mounted) {
      return;
    }
    Navigator.pop(context, customFood);
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    return ((value * 10).round() / 10.0).toStringAsFixed(1);
  }

  Widget _buildPer100gPreviewAndWarnings() {
    final servingGrams = double.tryParse(_servingGramsController.text.trim());
    final calories = double.tryParse(_caloriesController.text.trim());
    if (servingGrams == null ||
        servingGrams <= 0 ||
        calories == null ||
        calories < 0) {
      return const SizedBox.shrink();
    }

    final protein = double.tryParse(_proteinController.text.trim()) ?? 0.0;
    final fat = double.tryParse(_fatController.text.trim()) ?? 0.0;
    final carbs = double.tryParse(_carbsController.text.trim()) ?? 0.0;
    if (protein < 0 || fat < 0 || carbs < 0) {
      return const SizedBox.shrink();
    }

    final kcal100 = convertServingToPer100g(
      value: calories,
      servingGrams: servingGrams,
    );
    final p100 = convertServingToPer100g(
      value: protein,
      servingGrams: servingGrams,
    );
    final f100 = convertServingToPer100g(
      value: fat,
      servingGrams: servingGrams,
    );
    final c100 = convertServingToPer100g(
      value: carbs,
      servingGrams: servingGrams,
    );

    final warnings = validatePer100gNutrition(
      caloriesPer100g: kcal100,
      proteinPer100g: p100,
      fatPer100g: f100,
      carbsPer100g: c100,
    );

    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('estimate_per100g_preview'),
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '100gあたりに換算してカスタム食品として保存されます',
                style: textTheme.bodySmall?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${kcal100.toStringAsFixed(0)} kcal / '
                'P ${p100.toStringAsFixed(1)} g / '
                'F ${f100.toStringAsFixed(1)} g / '
                'C ${c100.toStringAsFixed(1)} g',
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.calories,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (warnings.isNotEmpty)
          Container(
            key: const Key('estimate_plausibility_warning'),
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colorScheme.error.withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '数値を確認してください',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                for (final msg in warnings)
                  Text(
                    '・$msg',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildEstimationSummaryCard() {
    final result = _currentResult;
    if (result == null) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Card(
      key: const Key('dish_estimation_summary_card'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  key: const Key('estimation_source_badge'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: result.source == DishEstimationSource.geminiApi
                        ? colorScheme.tertiaryContainer
                        : colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    result.source.label,
                    style: textTheme.labelSmall?.copyWith(
                      color: result.source == DishEstimationSource.geminiApi
                          ? colorScheme.onTertiaryContainer
                          : colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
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
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              result.rationale,
              key: const Key('estimation_rationale_text'),
              style: textTheme.bodySmall,
            ),
            if (_ingredients.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Text(
                result.source == DishEstimationSource.geminiApi
                    ? '主な材料の目安'
                    : '材料の内訳（gを変更すると合計が再計算されます）',
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _ingredients.length; i++) ...[
                _buildIngredientRow(i, _ingredients[i]),
                if (i < _ingredients.length - 1) const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildIngredientRow(int index, EstimatedIngredient ingredient) {
    final textTheme = Theme.of(context).textTheme;
    final canRecalculate =
        ingredient.foodId != null && ingredient.foodId!.isNotEmpty;

    return Row(
      key: Key('ingredient_row_$index'),
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ingredient.name, style: textTheme.bodyMedium),
              if (ingredient.calories != null)
                Text(
                  '${ingredient.calories!.toStringAsFixed(0)} kcal / '
                  'P ${(ingredient.protein ?? 0).toStringAsFixed(1)} '
                  'F ${(ingredient.fat ?? 0).toStringAsFixed(1)} '
                  'C ${(ingredient.carbs ?? 0).toStringAsFixed(1)}',
                  style: textTheme.labelSmall,
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (canRecalculate)
          SizedBox(
            width: 96,
            child: TextField(
              key: Key('ingredient_grams_field_$index'),
              controller: _ingredientGramControllers[index],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (value) => _onIngredientGramsChanged(index, value),
              textAlign: TextAlign.right,
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                suffixText: 'g',
              ),
            ),
          )
        else
          Text(
            '${_formatNumber(ingredient.grams)} g',
            style: textTheme.bodyMedium,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('料理名から推定プリセット作成'),
      ),
      body: _isInitializing
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isGeminiLoading) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: 10),
                  ],
                  if (_noticeMessage != null) ...[
                    Container(
                      key: const Key('estimation_notice_banner'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer.withValues(
                          alpha: 0.45,
                        ),
                        borderRadius: BorderRadius.circular(
                          AppTheme.buttonRadius,
                        ),
                        border: Border.all(
                          color: colorScheme.primary.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 18,
                            color: colorScheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _noticeMessage!,
                              style: textTheme.bodySmall?.copyWith(
                                color: colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 料理名入力＋推定実行カード
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('料理名 *', style: textTheme.titleSmall),
                          const SizedBox(height: 6),
                          TextField(
                            key: const Key('estimate_dish_name_field'),
                            controller: _dishNameController,
                            onChanged: (_) =>
                                setState(() => _errorMessage = null),
                            decoration: const InputDecoration(
                              hintText: '例：カルボナーラ、寿司、特製チキン南蛮',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key('run_local_estimation_button'),
                                  onPressed: _isGeminiLoading
                                      ? null
                                      : () => _runLocalEstimation(
                                          autoTriggerGeminiIfFallback: false,
                                        ),
                                  icon: const Icon(Icons.calculate_outlined),
                                  label: const Text('ローカル推定'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  key: const Key(
                                    'run_gemini_estimation_button',
                                  ),
                                  onPressed: _isGeminiLoading
                                      ? null
                                      : () => _runGeminiEstimation(),
                                  icon: const Icon(Icons.auto_awesome_outlined),
                                  label: const Text('Gemini AI推定'),
                                ),
                              ),
                            ],
                          ),
                          if (!_hasGeminiApiKey) ...[
                            const SizedBox(height: 6),
                            Text(
                              '※ Gemini AI推定は設定画面でAPIキーを登録すると利用できます（未設定でもローカル推定のみで完結します）。',
                              key: const Key('gemini_not_configured_hint'),
                              style: textTheme.labelSmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  if (_currentResult != null) ...[
                    const SizedBox(height: 14),
                    _buildEstimationSummaryCard(),
                  ],

                  const SizedBox(height: 14),

                  // 保存前の修正フォーム
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '保存する推定値（自由に修正できます）',
                            style: textTheme.titleMedium,
                          ),
                          const SizedBox(height: 12),
                          Text('カテゴリ', style: textTheme.titleSmall),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: CustomFoodCategory.values.map((cat) {
                              return ChoiceChip(
                                key: Key('estimate_category_${cat.name}'),
                                label: Text(cat.label),
                                selected: _selectedCategory == cat,
                                onSelected: (_) {
                                  setState(() {
                                    _selectedCategory = cat;
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          Text('1人前の量（g）と単位 *', style: textTheme.titleSmall),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key(
                                    'estimate_serving_grams_field',
                                  ),
                                  controller: _servingGramsController,
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    hintText: '例：350',
                                    suffixText: 'g',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key(
                                    'estimate_serving_label_field',
                                  ),
                                  controller: _servingLabelController,
                                  decoration: const InputDecoration(
                                    hintText: '例：1人前、1杯',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text('栄養素（1人前あたり）', style: textTheme.titleSmall),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('estimate_calories_field'),
                                  controller: _caloriesController,
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'カロリー *',
                                    suffixText: 'kcal',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key('estimate_protein_field'),
                                  controller: _proteinController,
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'タンパク質 (P)',
                                    suffixText: 'g',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const Key('estimate_fat_field'),
                                  controller: _fatController,
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: '脂質 (F)',
                                    suffixText: 'g',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  key: const Key('estimate_carbs_field'),
                                  controller: _carbsController,
                                  onChanged: (_) =>
                                      setState(() => _errorMessage = null),
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: '炭水化物 (C)',
                                    suffixText: 'g',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          _buildPer100gPreviewAndWarnings(),
                        ],
                      ),
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      key: const Key('estimation_error_message'),
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.error,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('save_estimated_preset_button'),
                      onPressed: _isGeminiLoading ? null : _savePreset,
                      icon: const Icon(Icons.check),
                      label: const Text('プリセットとして保存して使う'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '出典: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用した食材データに基づく推定値です。',
                    style: textTheme.labelSmall,
                  ),
                ],
              ),
            ),
    );
  }
}
