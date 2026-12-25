import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fitmeal_ai/core/theme.dart';
import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/screens/meal/custom_food_list_screen.dart';
import 'package:fitmeal_ai/services/custom_food_storage.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('カスタム食品が未登録のときは空状態と登録導線が表示される', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const CustomFoodListScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('カスタム食品の管理'), findsOneWidget);
    expect(find.byKey(const Key('custom_food_empty_state')), findsOneWidget);
    expect(find.text('登録されたカスタム食品はありません'), findsOneWidget);
    expect(
      find.byKey(const Key('empty_add_custom_food_button')),
      findsOneWidget,
    );
  });

  testWidgets('一覧からカスタム食品を編集すると初期値付きでフォームが開き、保存後に一覧へ反映される', (
    WidgetTester tester,
  ) async {
    final storage = CustomFoodStorage();
    await storage.saveCustomFoods(const [
      CustomFood(
        id: 'custom_1',
        name: 'ホエイプロテイン バニラ',
        caloriesPer100g: 400,
        proteinPer100g: 75,
        fatPer100g: 6,
        carbsPer100g: 12,
        barcode: '4902777302102',
        servingGrams: 30,
        servingLabel: '1杯',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: CustomFoodListScreen(customFoodStorage: storage),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ホエイプロテイン バニラ'), findsOneWidget);
    expect(find.text('4902777302102'), findsOneWidget);
    expect(find.text('1食分: 1杯 (30g)'), findsOneWidget);

    // 編集ボタンから初期値付きフォームを開く
    await tester.tap(find.byKey(const Key('edit_custom_food_custom_1')));
    await tester.pumpAndSettle();

    expect(find.text('カスタム食品を編集'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('custom_food_name_field')))
          .controller!
          .text,
      'ホエイプロテイン バニラ',
    );

    // 名前とカロリーを修正して保存
    await tester.enterText(
      find.byKey(const Key('custom_food_name_field')),
      'ホエイプロテイン 抹茶',
    );
    await tester.enterText(
      find.byKey(const Key('custom_food_calories_field')),
      '385',
    );
    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    // 一覧に戻り、編集内容が反映されている
    expect(find.text('カスタム食品の管理'), findsOneWidget);
    expect(find.text('ホエイプロテイン 抹茶'), findsOneWidget);
    expect(find.text('ホエイプロテイン バニラ'), findsNothing);
    expect(find.textContaining('385 kcal'), findsOneWidget);

    final stored = await storage.loadCustomFoods();
    expect(stored.length, 1);
    expect(stored.single.id, 'custom_1');
    expect(stored.single.name, 'ホエイプロテイン 抹茶');
    expect(stored.single.caloriesPer100g, 385.0);
  });

  testWidgets('削除は確認ダイアログを挟み、キャンセルなら残り・確定なら一覧とストレージから消える', (
    WidgetTester tester,
  ) async {
    final storage = CustomFoodStorage();
    await storage.saveCustomFoods(const [
      CustomFood(
        id: 'custom_del_1',
        name: 'オイコス プレーン無糖',
        caloriesPer100g: 64,
        proteinPer100g: 10.6,
        fatPer100g: 0,
        carbsPer100g: 4.6,
        barcode: '4902720123456',
        servingGrams: 113,
        servingLabel: '1個',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: CustomFoodListScreen(customFoodStorage: storage),
      ),
    );
    await tester.pumpAndSettle();

    // 1回目: 確認ダイアログでキャンセル
    await tester.tap(find.byKey(const Key('delete_custom_food_custom_del_1')));
    await tester.pumpAndSettle();

    expect(find.text('カスタム食品を削除'), findsOneWidget);
    expect(find.textContaining('過去の食事記録には影響しません'), findsOneWidget);
    expect(find.textContaining('バーコードとの紐付けも解除されます'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('cancel_delete_custom_food_button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('オイコス プレーン無糖'), findsOneWidget);
    expect((await storage.loadCustomFoods()).length, 1);

    // 2回目: 削除を確定
    await tester.tap(find.byKey(const Key('delete_custom_food_custom_del_1')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('confirm_delete_custom_food_button')),
    );
    await tester.pumpAndSettle();

    expect(find.text('オイコス プレーン無糖'), findsNothing);
    expect(find.byKey(const Key('custom_food_empty_state')), findsOneWidget);
    expect(await storage.loadCustomFoods(), isEmpty);
    expect(await storage.findByBarcode('4902720123456'), isNull);
  });

  testWidgets('推定フラグ・カテゴリ付きのカスタム食品はバッジ表示され、編集後も推定フラグを保持する', (
    WidgetTester tester,
  ) async {
    final storage = CustomFoodStorage();
    await storage.saveCustomFoods([
      CustomFood.fromServing(
        id: 'custom_est_list_1',
        name: 'カルボナーラ',
        servingGrams: 350,
        caloriesPerServing: 700,
        proteinPerServing: 24.5,
        fatPerServing: 28.0,
        carbsPerServing: 84.0,
        servingLabel: '1人前',
        category: CustomFoodCategory.eatingOut,
        isEstimated: true,
        estimateNote: 'ローカル推定（テンプレート）',
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: CustomFoodListScreen(customFoodStorage: storage),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('カルボナーラ'), findsOneWidget);
    expect(find.text('外食'), findsOneWidget);
    expect(
      find.byKey(const Key('custom_food_estimated_badge_custom_est_list_1')),
      findsOneWidget,
    );
    expect(find.textContaining('ローカル推定（テンプレート）'), findsOneWidget);

    // 編集してカテゴリを家庭料理へ変更して保存しても推定フラグは維持される
    await tester.tap(
      find.byKey(const Key('edit_custom_food_custom_est_list_1')),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('custom_food_category_homeDish')),
    );
    await tester.tap(find.byKey(const Key('custom_food_category_homeDish')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('save_custom_food_button')),
    );
    await tester.tap(find.byKey(const Key('save_custom_food_button')));
    await tester.pumpAndSettle();

    final stored = await storage.loadCustomFoods();
    expect(stored.single.category, CustomFoodCategory.homeDish);
    expect(stored.single.isEstimated, isTrue);
    expect(stored.single.estimateNote, 'ローカル推定（テンプレート）');
    expect(find.text('家庭料理'), findsOneWidget);
  });
}
