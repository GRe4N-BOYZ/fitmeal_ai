import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/custom_food.dart';
import '../../services/custom_food_storage.dart';
import '../../services/nutrition_ocr_parser.dart';
import '../../services/nutrition_ocr_service.dart';
import '../../services/open_food_facts_service.dart';
import 'add_custom_food_screen.dart';

/// 登録済みカスタム食品を一覧表示し、編集・削除を行う画面。
///
/// 削除しても過去の食事記録（Meal は 100g あたり栄養素を自身に保持）は壊れず、
/// バーコード紐付け済み食品を削除した場合は次回スキャン時に再登録フローへ戻る。
class CustomFoodListScreen extends StatefulWidget {
  final CustomFoodStorage? customFoodStorage;
  final OpenFoodFactsService? openFoodFactsService;

  /// テストから OCR 読取を差し替えられるコールバック。
  final Future<ParsedNutrition?> Function(OcrImageSource source)? onScanOcr;

  /// テストからバーコード読取を差し替えられるコールバック。
  final Future<String?> Function(BuildContext context)? onScanBarcode;

  const CustomFoodListScreen({
    super.key,
    this.customFoodStorage,
    this.openFoodFactsService,
    this.onScanOcr,
    this.onScanBarcode,
  });

  @override
  State<CustomFoodListScreen> createState() => _CustomFoodListScreenState();
}

class _CustomFoodListScreenState extends State<CustomFoodListScreen> {
  late final CustomFoodStorage _storage;
  List<CustomFood> _foods = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _storage = widget.customFoodStorage ?? CustomFoodStorage();
    _loadFoods();
  }

  Future<void> _loadFoods() async {
    try {
      final loaded = await _storage.loadCustomFoods();
      if (!mounted) {
        return;
      }
      setState(() {
        _foods = loaded;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _foods = [];
        _isLoading = false;
      });
    }
  }

  Future<void> _openCreateForm() async {
    final created = await Navigator.push<CustomFood>(
      context,
      MaterialPageRoute(
        builder: (_) => AddCustomFoodScreen(
          customFoodStorage: _storage,
          openFoodFactsService: widget.openFoodFactsService,
          onScanOcr: widget.onScanOcr,
          onScanBarcode: widget.onScanBarcode,
        ),
      ),
    );

    if (created == null || !mounted) {
      return;
    }

    await _loadFoods();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('「${created.name}」を登録しました')),
    );
  }

  Future<void> _openEditForm(CustomFood food) async {
    final updated = await Navigator.push<CustomFood>(
      context,
      MaterialPageRoute(
        builder: (_) => AddCustomFoodScreen(
          initialFood: food,
          customFoodStorage: _storage,
          openFoodFactsService: widget.openFoodFactsService,
          onScanOcr: widget.onScanOcr,
          onScanBarcode: widget.onScanBarcode,
        ),
      ),
    );

    if (updated == null || !mounted) {
      return;
    }

    await _loadFoods();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('「${updated.name}」を更新しました')),
    );
  }

  Future<void> _confirmAndDelete(CustomFood food) async {
    final hasBarcode = food.barcode != null && food.barcode!.trim().isNotEmpty;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colorScheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('カスタム食品を削除'),
          content: Text(
            '「${food.name}」を削除しますか？\n'
            '過去の食事記録には影響しません。'
            '${hasBarcode ? '\nバーコードとの紐付けも解除されます。' : ''}',
          ),
          actions: [
            TextButton(
              key: const Key('cancel_delete_custom_food_button'),
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              key: const Key('confirm_delete_custom_food_button'),
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.error,
              ),
              child: const Text('削除する'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) {
      return;
    }

    final updated = await _storage.deleteCustomFood(food.id);
    if (!mounted) {
      return;
    }

    setState(() {
      _foods = updated;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('「${food.name}」を削除しました')),
    );
  }

  String _formatGrams(double grams) {
    return grams == grams.roundToDouble()
        ? grams.toStringAsFixed(0)
        : grams.toStringAsFixed(1);
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          key: const Key('custom_food_empty_state'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.bookmark_border,
                  size: 40,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  '登録されたカスタム食品はありません',
                  style: textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  '市販の商品やプロテインを登録すると、食事追加からすぐ呼び出せます。',
                  style: textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const Key('empty_add_custom_food_button'),
                  onPressed: _openCreateForm,
                  icon: const Icon(Icons.add),
                  label: const Text('カスタム食品を登録'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFoodCard(CustomFood food) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final unitOption = food.unitOption;
    final hasBarcode = food.barcode != null && food.barcode!.trim().isNotEmpty;

    return Card(
      key: Key('custom_food_item_${food.id}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          food.name,
                          style: textTheme.titleMedium,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          food.category.label,
                          style: textTheme.labelSmall?.copyWith(
                            color: colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (food.isEstimated) ...[
                        const SizedBox(width: 4),
                        Container(
                          key: Key('custom_food_estimated_badge_${food.id}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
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
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '100gあたり ${food.caloriesPer100g.toStringAsFixed(0)} kcal / '
                    'P ${food.proteinPer100g.toStringAsFixed(1)} g / '
                    'F ${food.fatPer100g.toStringAsFixed(1)} g / '
                    'C ${food.carbsPer100g.toStringAsFixed(1)} g',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.calories,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (unitOption != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '1食分: ${unitOption.unit} (${_formatGrams(unitOption.grams)}g)',
                      style: textTheme.bodySmall,
                    ),
                  ],
                  if (food.estimateNote != null &&
                      food.estimateNote!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      '※ ${food.estimateNote!}',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.fat,
                      ),
                    ),
                  ],
                  if (hasBarcode) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          Icons.qr_code_2,
                          size: 14,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          food.barcode!,
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              key: Key('edit_custom_food_${food.id}'),
              tooltip: '編集',
              onPressed: () => _openEditForm(food),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              key: Key('delete_custom_food_${food.id}'),
              tooltip: '削除',
              onPressed: () => _confirmAndDelete(food),
              icon: Icon(
                Icons.delete_outline,
                color: colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('カスタム食品の管理'),
        actions: [
          IconButton(
            key: const Key('add_custom_food_from_list_button'),
            tooltip: 'カスタム食品を登録',
            onPressed: _openCreateForm,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _foods.isEmpty
              ? _buildEmptyState()
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  itemCount: _foods.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => _buildFoodCard(_foods[index]),
                ),
    );
  }
}
