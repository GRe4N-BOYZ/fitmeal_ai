import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fitmeal_ai/models/custom_food.dart';
import 'package:fitmeal_ai/models/workout_preset.dart';
import 'package:fitmeal_ai/services/chain_preset_database.dart';
import 'package:fitmeal_ai/services/food_database.dart';
import 'package:fitmeal_ai/services/home_dish_preset_database.dart';
import 'package:fitmeal_ai/services/search_normalizer.dart';

void main() {
  group('normalizeSearchText / normalizeSearchCompact', () {
    test('ひらがな・カタカナ・全角英数を正規化できる', () {
      expect(normalizeSearchText('ラーメン'), normalizeSearchText('らーめん'));
      expect(normalizeSearchText('ＫＦＣ'), 'kfc');
      expect(normalizeSearchText('ベンチプレス'), 'べんちぷれす');
      expect(normalizeSearchText('　マック　ポテト　'), 'まつく ぽてと');
    });

    test('長音（ー）と小書き文字（っ・ゃ・ゅ・ょ・ぁ等）のゆれを吸収する', () {
      expect(normalizeSearchCompact('アブローラー'), normalizeSearchCompact('あぶろら'));
      expect(normalizeSearchCompact('チャーハン'), normalizeSearchCompact('ちやはん'));
      expect(normalizeSearchCompact('スクワット'), normalizeSearchCompact('すくわつと'));
      expect(normalizeSearchCompact('ディップス'), normalizeSearchCompact('でいつぷす'));
      expect(normalizeSearchCompact('ギョウザ'), normalizeSearchCompact('ぎようざ'));
    });
  });

  group('scoreSearchMatch と同義語展開', () {
    test('唐揚げ / からあげ / から揚げ が相互にヒットする', () {
      for (final query in ['唐揚げ', 'からあげ', 'から揚げ', 'カラアゲ']) {
        expect(
          scoreSearchMatch(query: query, primaryText: '唐揚げ（1人前）'),
          isNotNull,
          reason: '$query が 唐揚げ（1人前）にヒットすること',
        );
        expect(
          scoreSearchMatch(
            query: query,
            primaryText: '＜鳥肉類＞ にわとり ［若どり・主品目］ もも 皮つき から揚げ',
          ),
          isNotNull,
          reason: '$query が 成分表の から揚げ にヒットすること',
        );
      }
    });

    test('ごはん / ご飯 / 米 / 白米 が相互にヒットする', () {
      for (final query in ['ごはん', 'ご飯', '米', '白米', 'ライス']) {
        expect(
          scoreSearchMatch(query: query, primaryText: 'こめ ［水稲めし］ 精白米'),
          isNotNull,
          reason: '$query が 成分表のめしにヒットすること',
        );
        expect(
          scoreSearchMatch(query: query, primaryText: '納豆ごはん'),
          isNotNull,
          reason: '$query が 納豆ごはん にヒットすること',
        );
      }
    });

    test('鶏むね / 鶏胸 / チキン が成分表・商品にヒットする', () {
      for (final query in ['鶏むね', '鶏胸', '鶏むね肉', 'とりむね']) {
        expect(
          scoreSearchMatch(
            query: query,
            primaryText: '＜鳥肉類＞ にわとり ［若どり・主品目］ むね 皮なし 生',
          ),
          isNotNull,
        );
      }
      expect(
        scoreSearchMatch(query: 'チキン', primaryText: 'サラダチキン'),
        isNotNull,
      );
      expect(
        scoreSearchMatch(
          query: 'チキン',
          primaryText: '＜鳥肉類＞ にわとり ［若どり・主品目］ むね 皮なし 生',
        ),
        isNotNull,
      );
    });

    test('筋トレドメインの表記ゆれ・同義語がヒットする', () {
      expect(
        scoreSearchMatch(
          query: 'あぶろら',
          primaryText: 'アブローラー',
          domain: SearchDomain.workout,
        ),
        isNotNull,
      );
      expect(
        scoreSearchMatch(
          query: '腹筋ローラー',
          primaryText: 'アブローラー',
          domain: SearchDomain.workout,
        ),
        isNotNull,
      );
      expect(
        scoreSearchMatch(
          query: 'ぷっしゅあっぷ',
          primaryText: '腕立て伏せ',
          domain: SearchDomain.workout,
        ),
        isNotNull,
      );
      expect(
        scoreSearchMatch(
          query: 'チンニング',
          primaryText: '懸垂',
          domain: SearchDomain.workout,
        ),
        isNotNull,
      );
    });

    test('完全一致 > 前方一致 > 部分一致の順で上位に出る', () {
      final items = ['焼きカレーパン', 'カレーライス', 'カレー', '欧風ビーフカレー'];
      final ranked = rankSearchItems(
        items: items,
        query: 'かれー',
        primaryTextOf: (item) => item,
      );

      expect(ranked.first, 'カレー');
      expect(ranked[1], 'カレーライス');
      expect(ranked.sublist(2), containsAll(['焼きカレーパン', '欧風ビーフカレー']));
    });
  });

  group('各検索ドメインでの表記ゆれ・同義語・ランキング検証', () {
    final foodDb = FoodDatabase.parse(
      File('assets/foods.json').readAsStringSync(),
    );
    final homeDishDb = HomeDishPresetDatabase.parse(
      File('assets/home_dish_presets.json').readAsStringSync(),
    );
    final chainDb = ChainPresetDatabase.parse(
      File('assets/chain_presets.json').readAsStringSync(),
    );

    test('食品成分表: 唐揚げ/からあげ/から揚げ、ご飯/ごはん/米/白米、鶏むね/鶏胸/チキンがヒットする', () {
      for (final q in ['唐揚げ', 'からあげ', 'から揚げ']) {
        final hits = foodDb.search(q);
        expect(hits, isNotEmpty, reason: '$q で成分表がヒットすること');
        expect(hits.any((f) => f.name.contains('から揚げ')), isTrue);
      }

      for (final q in ['ごはん', 'ご飯', '米', '白米']) {
        final hits = foodDb.search(q);
        expect(hits, isNotEmpty, reason: '$q で成分表がヒットすること');
        expect(hits.any((f) => f.id == '01088'), isTrue);
      }

      for (final q in ['鶏むね', '鶏胸', 'とりむね', 'チキン']) {
        final hits = foodDb.search(q);
        expect(hits.any((f) => f.id == '11220'), isTrue, reason: '$q で鶏むね皮なしがヒットすること');
      }
    });

    test('家庭料理プリセット: 表記ゆれ・長音・小書き・ひらがなでヒットし前方一致が上位に出る', () {
      expect(homeDishDb.search('唐揚げ').single.name, '唐揚げ（1人前）');
      expect(homeDishDb.search('からあげ').single.name, '唐揚げ（1人前）');
      expect(homeDishDb.search('から揚げ').single.name, '唐揚げ（1人前）');
      expect(homeDishDb.search('ちゃーはん').single.name, 'チャーハン');
      expect(homeDishDb.search('ちゃはん').single.name, 'チャーハン');
      expect(homeDishDb.search('ご飯').any((i) => i.name.contains('ごはん')), isTrue);
      expect(homeDishDb.search('らめん').single.name, 'ラーメン（家庭・袋麺）');
    });

    test('外食プリセット: ひらがな・カタカナ・長音・同義語でヒットする', () {
      expect(chainDb.search('まっく ぽてと').single.name, 'マクドナルド マックフライポテトM');
      expect(chainDb.search('びっぐまっく').single.name, 'マクドナルド ビッグマック');
      expect(chainDb.search('さいぜ どりあ').single.name, 'サイゼリヤ ミラノ風ドリア');
      expect(chainDb.search('ぎゅうどん').isNotEmpty, isTrue);
    });

    test('カスタム食品: ひらがな・カタカナ・同義語・バーコード検索と完全一致優先', () {
      final customs = [
        const CustomFood(
          id: 'c1',
          name: 'コンビニからあげ弁当',
          caloriesPer100g: 220,
          proteinPer100g: 10,
          fatPer100g: 9,
          carbsPer100g: 24,
        ),
        const CustomFood(
          id: 'c2',
          name: '唐揚げ',
          caloriesPer100g: 280,
          proteinPer100g: 18,
          fatPer100g: 16,
          carbsPer100g: 12,
        ),
        const CustomFood(
          id: 'c3',
          name: 'パックご飯',
          caloriesPer100g: 150,
          proteinPer100g: 2.5,
          fatPer100g: 0.3,
          carbsPer100g: 35,
          barcode: '4901234567890',
        ),
      ];

      final karaageHits = searchCustomFoods(customs, 'から揚げ');
      expect(karaageHits.length, 2);
      // 完全一致/同義語完全一致の「唐揚げ」が上位に来る
      expect(karaageHits.first.id, 'c2');

      expect(searchCustomFoods(customs, 'ごはん').single.id, 'c3');
      expect(searchCustomFoods(customs, '米').single.id, 'c3');
      expect(searchCustomFoods(customs, '4901234567890').single.id, 'c3');
    });

    test('筋トレ種目: 表記ゆれ・長音・同義語・自由入力履歴を含めて検索できる', () {
      expect(
        searchExercisePresets('あぶろら').map((p) => p.name),
        contains('アブローラー'),
      );
      expect(
        searchExercisePresets('腹筋ローラー').map((p) => p.name),
        contains('アブローラー'),
      );
      expect(
        searchExercisePresets('うでたて').map((p) => p.name),
        contains('腕立て伏せ'),
      );
      expect(
        searchExercisePresets('ちんにんぐ').map((p) => p.name),
        contains('懸垂'),
      );
      expect(
        searchExercisePresets('さんぽ').map((p) => p.name),
        contains('散歩'),
      );
      expect(
        searchExercisePresets('自転車').map((p) => p.name),
        contains('サイクリング'),
      );
      expect(
        searchExercisePresets('すいみんぐ').map((p) => p.name),
        contains('水泳'),
      );
      expect(
        searchExercisePresets('上体起こし').map((p) => p.name),
        contains('シットアップ'),
      );

      final combined = searchExerciseNames(
        query: 'けーぶる',
        recentNames: const ['ケーブルクロスオーバー', 'ベンチプレス'],
      );
      expect(combined, contains('ケーブルクロスオーバー'));
    });
  });
}
