import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/custom_food.dart';
import '../../services/custom_food_storage.dart';
import '../../services/nutrition_ocr_parser.dart';
import '../../services/nutrition_ocr_service.dart';
import '../../services/open_food_facts_service.dart';
import 'barcode_scanner_screen.dart';

/// カスタム食品を登録・編集する画面。
///
/// 登録経路は以下の3つを1つのフォームに統合している:
/// 1. 手打ち入力（100gあたり / 1食分あたりを選択可能。1食分は100gあたりへ換算して保存）
/// 2. 栄養成分表示 OCR（カメラ・写真から読み取った値をフォームに自動入力し、ユーザーが確認）
/// 3. バーコード読取（既存カスタム食品→Open Food Facts API の順で照合し、自動入力または登録誘導）
///
/// [initialFood] を渡すと編集モードとなり、既存値を初期入力した状態で同じ ID を上書き保存する。
class AddCustomFoodScreen extends StatefulWidget {
  final CustomFood? initialFood;
  final String? initialBarcode;
  final OpenFoodFactsProduct? initialProduct;
  final String? initialNotice;

  final CustomFoodStorage? customFoodStorage;
  final OpenFoodFactsService? openFoodFactsService;

  /// テストから OCR 実行を差し替えられるコールバック。
  final Future<ParsedNutrition?> Function(OcrImageSource source)? onScanOcr;

  /// テストからバーコード読取を差し替えられるコールバック。
  final Future<String?> Function(BuildContext context)? onScanBarcode;

  const AddCustomFoodScreen({
    super.key,
    this.initialFood,
    this.initialBarcode,
    this.initialProduct,
    this.initialNotice,
    this.customFoodStorage,
    this.openFoodFactsService,
    this.onScanOcr,
    this.onScanBarcode,
  });

  @override
  State<AddCustomFoodScreen> createState() => _AddCustomFoodScreenState();
}

/// バーコード自動入力・既存食品編集で 100g 基準として初期設定された栄養素の控え。
///
/// ユーザーが栄養素を未編集のまま「1食分あたり」へ切り替えたときに、
/// 100g あたりの値をそのまま 1食分扱いして二重換算してしまう事故を防ぐために保持する。
class _Per100gSnapshot {
  final double? calories;
  final double? protein;
  final double? fat;
  final double? carbs;

  const _Per100gSnapshot({
    this.calories,
    this.protein,
    this.fat,
    this.carbs,
  });
}

class _AddCustomFoodScreenState extends State<AddCustomFoodScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _servingGramsController = TextEditingController();
  final TextEditingController _servingLabelController = TextEditingController();
  final TextEditingController _caloriesController = TextEditingController();
  final TextEditingController _proteinController = TextEditingController();
  final TextEditingController _fatController = TextEditingController();
  final TextEditingController _carbsController = TextEditingController();
  final TextEditingController _barcodeController = TextEditingController();

  late final CustomFoodStorage _storage;
  late final OpenFoodFactsService _offService;
  late final bool _ownsOffService;
  final NutritionOcrService _ocrService = NutritionOcrService();

  NutritionInputBasis _basis = NutritionInputBasis.per100g;
  CustomFoodCategory _category = CustomFoodCategory.product;
  bool _isEstimated = false;
  String? _estimateNote;
  _Per100gSnapshot? _autoFilledPer100g;
  bool _isBusy = false;
  String? _noticeMessage;
  String? _errorMessage;

  bool get _isEditMode => widget.initialFood != null;

  @override
  void initState() {
    super.initState();
    _storage = widget.customFoodStorage ?? CustomFoodStorage();
    if (widget.openFoodFactsService != null) {
      _offService = widget.openFoodFactsService!;
      _ownsOffService = false;
    } else {
      _offService = OpenFoodFactsService();
      _ownsOffService = true;
    }

    _noticeMessage = widget.initialNotice;

    if (widget.initialFood != null) {
      _applyInitialFood(widget.initialFood!);
    }

    if (widget.initialBarcode != null &&
        widget.initialBarcode!.trim().isNotEmpty) {
      _barcodeController.text = normalizeBarcode(widget.initialBarcode!);
    }

    if (widget.initialProduct != null) {
      _applyOpenFoodFactsProduct(widget.initialProduct!);
    }
  }

  void _applyInitialFood(CustomFood food) {
    _nameController.text = food.name;
    // 保存済みの栄養素は 100g あたりが原本なので、再換算による誤差を避けるため 100g 基準で開く
    _basis = NutritionInputBasis.per100g;
    _category = food.category;
    _isEstimated = food.isEstimated;
    _estimateNote = food.estimateNote;
    _caloriesController.text = _formatNumber(food.caloriesPer100g);
    _proteinController.text = _formatNumber(food.proteinPer100g);
    _fatController.text = _formatNumber(food.fatPer100g);
    _carbsController.text = _formatNumber(food.carbsPer100g);
    _autoFilledPer100g = _Per100gSnapshot(
      calories: food.caloriesPer100g,
      protein: food.proteinPer100g,
      fat: food.fatPer100g,
      carbs: food.carbsPer100g,
    );
    if (food.servingGrams != null && food.servingGrams! > 0) {
      _servingGramsController.text = _formatNumber(food.servingGrams!);
    }
    if (food.servingLabel != null && food.servingLabel!.trim().isNotEmpty) {
      _servingLabelController.text = food.servingLabel!.trim();
    }
    if (food.barcode != null && food.barcode!.trim().isNotEmpty) {
      _barcodeController.text = normalizeBarcode(food.barcode!);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _servingGramsController.dispose();
    _servingLabelController.dispose();
    _caloriesController.dispose();
    _proteinController.dispose();
    _fatController.dispose();
    _carbsController.dispose();
    _barcodeController.dispose();
    if (_ownsOffService) {
      _offService.dispose();
    }
    super.dispose();
  }

  void _applyOpenFoodFactsProduct(OpenFoodFactsProduct product) {
    if (product.barcode.isNotEmpty) {
      _barcodeController.text = product.barcode;
    }
    if (product.name.isNotEmpty) {
      _nameController.text = product.name;
    }
    // Open Food Facts の栄養成分は 100g あたりに正規化されて返るため、
    // 基準を必ず 100g に揃えてフォーム側での再換算を防ぐ
    _basis = NutritionInputBasis.per100g;
    _caloriesController.text = product.caloriesPer100g != null
        ? _formatNumber(product.caloriesPer100g!)
        : '';
    _proteinController.text = product.proteinPer100g != null
        ? _formatNumber(product.proteinPer100g!)
        : '';
    _fatController.text = product.fatPer100g != null
        ? _formatNumber(product.fatPer100g!)
        : '';
    _carbsController.text = product.carbsPer100g != null
        ? _formatNumber(product.carbsPer100g!)
        : '';
    _servingGramsController.text =
        (product.servingGrams != null && product.servingGrams! > 0)
        ? _formatNumber(product.servingGrams!)
        : '';
    _autoFilledPer100g = _Per100gSnapshot(
      calories: product.caloriesPer100g,
      protein: product.proteinPer100g,
      fat: product.fatPer100g,
      carbs: product.carbsPer100g,
    );
  }

  void _applySnapshotPer100g(_Per100gSnapshot snapshot) {
    _caloriesController.text = snapshot.calories != null
        ? _formatNumber(snapshot.calories!)
        : '';
    _proteinController.text = snapshot.protein != null
        ? _formatNumber(snapshot.protein!)
        : '';
    _fatController.text = snapshot.fat != null
        ? _formatNumber(snapshot.fat!)
        : '';
    _carbsController.text = snapshot.carbs != null
        ? _formatNumber(snapshot.carbs!)
        : '';
  }

  void _applySnapshotPerServing(
    _Per100gSnapshot snapshot, {
    required double servingGrams,
  }) {
    _caloriesController.text = snapshot.calories != null
        ? _formatNumber(
            convertPer100gToServing(
              valuePer100g: snapshot.calories!,
              servingGrams: servingGrams,
            ),
          )
        : '';
    _proteinController.text = snapshot.protein != null
        ? _formatNumber(
            convertPer100gToServing(
              valuePer100g: snapshot.protein!,
              servingGrams: servingGrams,
            ),
          )
        : '';
    _fatController.text = snapshot.fat != null
        ? _formatNumber(
            convertPer100gToServing(
              valuePer100g: snapshot.fat!,
              servingGrams: servingGrams,
            ),
          )
        : '';
    _carbsController.text = snapshot.carbs != null
        ? _formatNumber(
            convertPer100gToServing(
              valuePer100g: snapshot.carbs!,
              servingGrams: servingGrams,
            ),
          )
        : '';
  }

  /// 栄養素の入力基準（100gあたり / 1食分あたり）を切り替える。
  ///
  /// バーコード自動入力や既存食品編集の直後（栄養素が未編集）は、入力欄の数値が
  /// 既に 100g あたりであるため、1食分あたりへ切り替えたときに 1食分へ換算し、
  /// 保存時に 100g 値がさらに再換算される二重換算バグを防ぐ。
  void _onBasisSelected(NutritionInputBasis nextBasis) {
    if (_basis == nextBasis) {
      return;
    }
    setState(() {
      final snapshot = _autoFilledPer100g;
      if (snapshot != null) {
        if (nextBasis == NutritionInputBasis.perServing) {
          final servingGrams = double.tryParse(
            _servingGramsController.text.trim(),
          );
          if (servingGrams != null && servingGrams > 0) {
            _applySnapshotPerServing(snapshot, servingGrams: servingGrams);
          }
        } else {
          _applySnapshotPer100g(snapshot);
        }
      }
      _basis = nextBasis;
      _errorMessage = null;
    });
  }

  void _applyParsedNutrition(ParsedNutrition parsed) {
    _autoFilledPer100g = null;
    if (parsed.basis != null) {
      _basis = parsed.basis!;
    }
    if (parsed.servingGrams != null && parsed.servingGrams! > 0) {
      _servingGramsController.text = _formatNumber(parsed.servingGrams!);
    }
    if (parsed.calories != null) {
      _caloriesController.text = _formatNumber(parsed.calories!);
    }
    if (parsed.protein != null) {
      _proteinController.text = _formatNumber(parsed.protein!);
    }
    if (parsed.fat != null) {
      _fatController.text = _formatNumber(parsed.fat!);
    }
    if (parsed.carbs != null) {
      _carbsController.text = _formatNumber(parsed.carbs!);
    }
  }

  Future<void> _startOcrFlow() async {
    if (_isBusy) {
      return;
    }

    final source = await showModalBottomSheet<OcrImageSource>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const Key('ocr_source_camera'),
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('カメラで成分表示を撮影'),
                onTap: () => Navigator.pop(context, OcrImageSource.camera),
              ),
              ListTile(
                key: const Key('ocr_source_gallery'),
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('写真ライブラリから選択'),
                onTap: () => Navigator.pop(context, OcrImageSource.gallery),
              ),
            ],
          ),
        );
      },
    );

    if (source == null || !mounted) {
      return;
    }

    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      final scanner = widget.onScanOcr ?? _ocrService.scanNutritionLabel;
      final parsed = await scanner(source);
      if (!mounted) {
        return;
      }

      if (parsed == null) {
        setState(() {
          _isBusy = false;
        });
        return;
      }

      setState(() {
        _isBusy = false;
        if (parsed.hasAnyValue) {
          _applyParsedNutrition(parsed);
          _noticeMessage =
              '成分表示から数値を読み取りました。誤読がないか確認してから登録してください。';
        } else {
          _noticeMessage =
              '数値をうまく読み取れませんでした。明るい場所で撮り直すか、手入力してください。';
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isBusy = false;
        _errorMessage = '成分表示の読み取りに失敗しました。カメラ権限を確認するか手入力してください。';
      });
    }
  }

  Future<void> _startBarcodeFlow() async {
    if (_isBusy) {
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
    setState(() {
      _isBusy = true;
      _errorMessage = null;
      _barcodeController.text = code;
    });

    try {
      // 1. まずローカルのカスタム食品にバーコード一致があるか確認
      final existing = await _storage.findByBarcode(code);
      if (!mounted) {
        return;
      }
      if (existing != null) {
        if (!_isEditMode) {
          setState(() {
            _isBusy = false;
          });
          Navigator.pop(context, existing);
          return;
        }
        setState(() {
          _isBusy = false;
          _noticeMessage = existing.id == widget.initialFood!.id
              ? 'この食品に登録済みのバーコード（$code）です。'
              : 'バーコード（$code）は既に「${existing.name}」に登録されています。保存するとこの食品に付け替わります。';
        });
        return;
      }

      // 2. 無ければ Open Food Facts API に問い合わせる
      final product = await _offService.fetchProduct(code);
      if (!mounted) {
        return;
      }

      setState(() {
        _isBusy = false;
        if (product != null) {
          _applyOpenFoodFactsProduct(product);
          _noticeMessage =
              'バーコード（$code）の商品情報を100gあたりで自動入力しました。内容を確認してから登録してください。';
        } else {
          _noticeMessage =
              'バーコード（$code）の商品が見つかりませんでした。手入力または「成分表示をスキャン」で登録すると、このバーコードと紐付けて保存されます。';
        }
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isBusy = false;
        _noticeMessage =
            '商品情報の取得に失敗しました。手入力または「成分表示をスキャン」で登録してください（バーコード $code は保持されます）。';
      });
    }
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

  Future<void> _saveCustomFood() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _errorMessage = '食品名を入力してください';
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

    final rawServing = _servingGramsController.text.trim();
    double? servingGrams;
    if (rawServing.isNotEmpty) {
      servingGrams = double.tryParse(rawServing);
      if (servingGrams == null || servingGrams <= 0) {
        setState(() {
          _errorMessage = '1食分の量は 0 より大きい数値で入力してください';
        });
        return;
      }
    }

    if (_basis == NutritionInputBasis.perServing && servingGrams == null) {
      setState(() {
        _errorMessage = '「1食分あたり」を選んだときは 1食分の量（g）を入力してください';
      });
      return;
    }

    final rawBarcode = _barcodeController.text.trim();
    final barcode = rawBarcode.isNotEmpty ? normalizeBarcode(rawBarcode) : null;
    final rawServingLabel = _servingLabelController.text.trim();
    final servingLabel = rawServingLabel.isNotEmpty ? rawServingLabel : null;
    final id =
        widget.initialFood?.id ??
        'custom_${DateTime.now().microsecondsSinceEpoch}';

    final CustomFood customFood;
    if (_basis == NutritionInputBasis.perServing) {
      customFood = CustomFood.fromServing(
        id: id,
        name: name,
        servingGrams: servingGrams!,
        caloriesPerServing: calories,
        proteinPerServing: protein,
        fatPerServing: fat,
        carbsPerServing: carbs,
        barcode: barcode,
        servingLabel: servingLabel,
        category: _category,
        isEstimated: _isEstimated,
        estimateNote: _estimateNote,
      );
    } else {
      customFood = CustomFood(
        id: id,
        name: name,
        caloriesPer100g: calories,
        proteinPer100g: protein,
        fatPer100g: fat,
        carbsPer100g: carbs,
        barcode: barcode,
        servingGrams: servingGrams,
        servingLabel: servingLabel,
        category: _category,
        isEstimated: _isEstimated,
        estimateNote: _estimateNote,
      );
    }

    await _storage.upsertCustomFood(customFood);
    if (!mounted) {
      return;
    }
    Navigator.pop(context, customFood);
  }

  /// 現在のフォーム入力値（100gあたり換算後）に対する妥当性チェックの警告一覧を返す。
  List<String> _currentPlausibilityWarnings() {
    final rawCalories = _caloriesController.text.trim();
    final rawProtein = _proteinController.text.trim();
    final rawFat = _fatController.text.trim();
    final rawCarbs = _carbsController.text.trim();
    if (rawCalories.isEmpty &&
        rawProtein.isEmpty &&
        rawFat.isEmpty &&
        rawCarbs.isEmpty) {
      return const [];
    }

    final calories = rawCalories.isEmpty
        ? 0.0
        : double.tryParse(rawCalories);
    final protein = rawProtein.isEmpty ? 0.0 : double.tryParse(rawProtein);
    final fat = rawFat.isEmpty ? 0.0 : double.tryParse(rawFat);
    final carbs = rawCarbs.isEmpty ? 0.0 : double.tryParse(rawCarbs);
    if (calories == null ||
        protein == null ||
        fat == null ||
        carbs == null ||
        calories < 0 ||
        protein < 0 ||
        fat < 0 ||
        carbs < 0) {
      return const [];
    }

    if (_basis == NutritionInputBasis.perServing) {
      final servingGrams = double.tryParse(_servingGramsController.text.trim());
      if (servingGrams == null || servingGrams <= 0) {
        return const [];
      }
      return validatePer100gNutrition(
        caloriesPer100g: convertServingToPer100g(
          value: calories,
          servingGrams: servingGrams,
        ),
        proteinPer100g: convertServingToPer100g(
          value: protein,
          servingGrams: servingGrams,
        ),
        fatPer100g: convertServingToPer100g(
          value: fat,
          servingGrams: servingGrams,
        ),
        carbsPer100g: convertServingToPer100g(
          value: carbs,
          servingGrams: servingGrams,
        ),
      );
    }

    return validatePer100gNutrition(
      caloriesPer100g: calories,
      proteinPer100g: protein,
      fatPer100g: fat,
      carbsPer100g: carbs,
    );
  }

  /// 100gあたりP+F+Cが100g超・またはカロリー900kcal超のときに表示する警告バナー。
  /// 保存自体はユーザーの判断で許可する。
  Widget _buildPlausibilityWarningBanner() {
    final warnings = _currentPlausibilityWarnings();
    if (warnings.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Container(
      key: const Key('nutrition_plausibility_warning'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.error.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 20,
            color: colorScheme.error,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '栄養素の値を確認してください',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                for (final message in warnings) ...[
                  Text(
                    '・$message',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  '問題がなければこのまま保存できます。',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPer100gConversionPreview() {
    if (_basis != NutritionInputBasis.perServing) {
      return const SizedBox.shrink();
    }

    final servingGrams = double.tryParse(_servingGramsController.text.trim());
    final calories = double.tryParse(_caloriesController.text.trim());
    if (servingGrams == null || servingGrams <= 0 || calories == null) {
      return const SizedBox.shrink();
    }

    final protein = double.tryParse(_proteinController.text.trim()) ?? 0;
    final fat = double.tryParse(_fatController.text.trim()) ?? 0;
    final carbs = double.tryParse(_carbsController.text.trim()) ?? 0;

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

    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      key: const Key('per100g_conversion_preview'),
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
            '100gあたりに換算して保存されます',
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
    );
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(0);
    }
    final rounded2 = (value * 100).round() / 100.0;
    final oneDecimal = (rounded2 * 10).round() / 10.0;
    if ((rounded2 - oneDecimal).abs() < 1e-9) {
      return rounded2.toStringAsFixed(1);
    }
    return rounded2.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditMode ? 'カスタム食品を編集' : 'カスタム食品を登録'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isBusy) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
            ],
            if (_noticeMessage != null) ...[
              Container(
                key: const Key('custom_food_notice_banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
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

            // OCR・バーコードの自動入力カード
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('かんたん自動入力', style: textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      'パッケージの成分表示やバーコードから数値を読み取って自動入力できます。',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('scan_ocr_button'),
                            onPressed: _isBusy ? null : _startOcrFlow,
                            icon: const Icon(Icons.document_scanner_outlined),
                            label: const Text('成分表示OCR'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('scan_barcode_in_form_button'),
                            onPressed: _isBusy ? null : _startBarcodeFlow,
                            icon: const Icon(Icons.qr_code_scanner),
                            label: const Text('バーコード'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 入力フォーム本体
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('食品名 *', style: textTheme.titleSmall),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('custom_food_name_field'),
                      controller: _nameController,
                      onChanged: (_) => setState(() => _errorMessage = null),
                      decoration: const InputDecoration(
                        hintText: '例：ホエイプロテイン チョコ味',
                      ),
                    ),

                    const SizedBox(height: 16),
                    Text('栄養素の基準', style: textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: NutritionInputBasis.values.map((basis) {
                        return ChoiceChip(
                          key: Key('basis_chip_${basis.name}'),
                          label: Text(basis.label),
                          selected: _basis == basis,
                          onSelected: (_) => _onBasisSelected(basis),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 16),
                    Text(
                      _basis == NutritionInputBasis.perServing
                          ? '1食分の量（g）*'
                          : '1食分の量（g・任意）',
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '入力すると食事追加時の単位プリセットとして使えます',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            key: const Key('custom_food_serving_field'),
                            controller: _servingGramsController,
                            onChanged: (_) => setState(() {
                              // 1食分表示中に1食分の量を書き換えた場合は手動編集扱いにする
                              if (_basis == NutritionInputBasis.perServing) {
                                _autoFilledPer100g = null;
                              }
                              _errorMessage = null;
                            }),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              hintText: '例：30',
                              suffixText: 'g',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            key: const Key('custom_food_serving_label_field'),
                            controller: _servingLabelController,
                            decoration: const InputDecoration(
                              hintText: '単位（例：1杯）',
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),
                    Text(
                      '栄養素（${_basis.label}）',
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('custom_food_calories_field'),
                            controller: _caloriesController,
                            onChanged: (_) => setState(() {
                              _autoFilledPer100g = null;
                              _errorMessage = null;
                            }),
                            keyboardType: const TextInputType.numberWithOptions(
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
                            key: const Key('custom_food_protein_field'),
                            controller: _proteinController,
                            onChanged: (_) => setState(() {
                              _autoFilledPer100g = null;
                              _errorMessage = null;
                            }),
                            keyboardType: const TextInputType.numberWithOptions(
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
                            key: const Key('custom_food_fat_field'),
                            controller: _fatController,
                            onChanged: (_) => setState(() {
                              _autoFilledPer100g = null;
                              _errorMessage = null;
                            }),
                            keyboardType: const TextInputType.numberWithOptions(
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
                            key: const Key('custom_food_carbs_field'),
                            controller: _carbsController,
                            onChanged: (_) => setState(() {
                              _autoFilledPer100g = null;
                              _errorMessage = null;
                            }),
                            keyboardType: const TextInputType.numberWithOptions(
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

                    _buildPer100gConversionPreview(),
                    _buildPlausibilityWarningBanner(),

                    const SizedBox(height: 16),
                    Text('カテゴリ', style: textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: CustomFoodCategory.values.map((category) {
                        return ChoiceChip(
                          key: Key('custom_food_category_${category.name}'),
                          label: Text(category.label),
                          selected: _category == category,
                          onSelected: (_) {
                            setState(() {
                              _category = category;
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 16),
                    Text('バーコード（JANコード・任意）', style: textTheme.titleSmall),
                    const SizedBox(height: 6),
                    TextField(
                      key: const Key('custom_food_barcode_field'),
                      controller: _barcodeController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        hintText: '例：4902777302102',
                        prefixIcon: Icon(Icons.qr_code_2),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (_errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                _errorMessage!,
                key: const Key('custom_food_error_message'),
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
                key: const Key('save_custom_food_button'),
                onPressed: _isBusy ? null : _saveCustomFood,
                icon: const Icon(Icons.check),
                label: Text(_isEditMode ? '変更を保存' : '登録して使う'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
