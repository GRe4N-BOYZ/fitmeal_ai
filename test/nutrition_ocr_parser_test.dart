import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/services/nutrition_ocr_parser.dart';

void main() {
  group('parseNutritionLabelText（栄養成分表示 OCR 数値抽出）', () {
    test('標準的な1食分あたりの栄養成分表示からエネルギー・P・F・C・基準量を抽出できる', () {
      const sample = '''
栄養成分表示 1食(30g)当たり
エネルギー 117kcal
たんぱく質 21.0g
脂質 1.8g
炭水化物 4.2g
食塩相当量 0.2g
''';

      final parsed = parseNutritionLabelText(sample);
      expect(parsed.hasAnyValue, isTrue);
      expect(parsed.basis, NutritionInputBasis.perServing);
      expect(parsed.servingGrams, 30.0);
      expect(parsed.calories, 117.0);
      expect(parsed.protein, 21.0);
      expect(parsed.fat, 1.8);
      expect(parsed.carbs, 4.2);
    });

    test('100g当たり・全角数字・コロン・漢字表記ゆれに対応できる', () {
      const sample = '''
栄養成分表示（１００ｇあたり）
熱量：２５４ｋｃａｌ
タンパク質：２３．５ｇ
脂質：１．２ｇ
炭水化物：０．８ｇ
''';

      final parsed = parseNutritionLabelText(sample);
      expect(parsed.basis, NutritionInputBasis.per100g);
      expect(parsed.servingGrams, isNull);
      expect(parsed.calories, 254.0);
      expect(parsed.protein, 23.5);
      expect(parsed.fat, 1.2);
      expect(parsed.carbs, 0.8);
    });

    test('MLKit OCR でよくある2列縦読み（ラベル列のあとに数値列）も抽出できる', () {
      const sample = '''
栄養成分表示 1個(113g)当たり
エネルギー
たんぱく質
脂質
炭水化物
食塩相当量
72kcal
12.0g
0g
5.2g
0.1g
''';

      final parsed = parseNutritionLabelText(sample);
      expect(parsed.basis, NutritionInputBasis.perServing);
      expect(parsed.servingGrams, 113.0);
      expect(parsed.calories, 72.0);
      expect(parsed.protein, 12.0);
      expect(parsed.fat, 0.0);
      expect(parsed.carbs, 5.2);
    });

    test('OCR 誤読（たんばく質）・kJ併記・桁区切りカンマに対応できる', () {
      const sample = '''
栄養成分表示 1袋(250g)当り
エネルギー 4,351kJ (1,040kcal)
たんばく質 45.2g
脂質 18.4g
炭水化物 172.5g
''';

      final parsed = parseNutritionLabelText(sample);
      expect(parsed.basis, NutritionInputBasis.perServing);
      expect(parsed.servingGrams, 250.0);
      expect(parsed.calories, 1040.0);
      expect(parsed.protein, 45.2);
      expect(parsed.fat, 18.4);
      expect(parsed.carbs, 172.5);
    });

    test('一部項目が欠損していても取得できた項目だけ返す', () {
      const sample = '''
エネルギー 180 kcal
たんぱく質 15.0 g
''';

      final parsed = parseNutritionLabelText(sample);
      expect(parsed.hasAnyValue, isTrue);
      expect(parsed.calories, 180.0);
      expect(parsed.protein, 15.0);
      expect(parsed.fat, isNull);
      expect(parsed.carbs, isNull);
    });

    test('空文字や無関係なテキストでは hasAnyValue が false になる', () {
      expect(parseNutritionLabelText('').hasAnyValue, isFalse);
      expect(parseNutritionLabelText('原材料名：ホエイたんぱく、ココアパウダー').hasAnyValue, isFalse);
    });
  });
}
