// 検索時の表記ゆれ吸収（ひらがな⇔カタカナ・長音・小書き文字・全角半角・同義語）と
// スコアリングを行う純粋関数群。
//
// 食品成分表・家庭料理・外食・カスタム食品・筋トレ種目のすべてで共通利用する。

/// 検索対象のドメイン（同義語辞書の適用範囲を切り替える）。
enum SearchDomain {
  /// 食品・家庭料理・外食・カスタム食品
  food,

  /// 筋トレ種目
  workout,
}

/// 小書き仮名（ひらがな変換後）を通常文字へ寄せる変換テーブル。
const Map<String, String> _smallToNormalKana = {
  'ぁ': 'あ',
  'ぃ': 'い',
  'ぅ': 'う',
  'ぇ': 'え',
  'ぉ': 'お',
  'っ': 'つ',
  'ゃ': 'や',
  'ゅ': 'ゆ',
  'ょ': 'よ',
  'ゎ': 'わ',
  'ゕ': 'か',
  'ゖ': 'け',
};

/// 検索用の文字列を正規化する純粋関数（単語区切りスペースは維持する）。
///
/// - 全角英数字を半角へ統一し、小文字化
/// - カタカナをひらがなへ統一（ァ〜ヶ → ぁ〜ゖ）
/// - 長音記号（ー / ｰ）を除去して「ラーメン / らめん」「アブローラー / あぶろら」等を吸収
/// - 小書き文字（ぁぃぅぇぉっゃゅょゎ等）を大書きへ統一して表記ゆれを吸収
/// - 装飾記号（・／/（）()［］[]＜＞<>「」【】-）を除去
String normalizeSearchText(String raw) {
  final buffer = StringBuffer();
  var prevWasSpace = false;

  for (final codeUnit in raw.trim().codeUnits) {
    // 全角スペース・半角スペース・タブ等を単一の半角スペースへまとめる
    if (codeUnit == 0x20 ||
        codeUnit == 0x3000 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D) {
      if (!prevWasSpace && buffer.isNotEmpty) {
        buffer.write(' ');
        prevWasSpace = true;
      }
      continue;
    }

    // 全角英数字・記号（！〜～）を半角へ
    var normalizedCode = codeUnit;
    if (normalizedCode >= 0xFF01 && normalizedCode <= 0xFF5E) {
      normalizedCode -= 0xFEE0;
    }

    // カタカナ（ァ〜ヶ: 0x30A1..0x30F6）をひらがな（ぁ〜ゖ: 0x3041..0x3096）へ
    if (normalizedCode >= 0x30A1 && normalizedCode <= 0x30F6) {
      normalizedCode -= 0x60;
    }

    final ch = String.fromCharCode(normalizedCode).toLowerCase();

    // 長音記号は除去する（「らーめん」⇔「らめん」、「かーる」⇔「かる」等を吸収）
    if (ch == 'ー' || ch == 'ｰ') {
      continue;
    }

    // 検索ノイズになる括弧・区切り記号は除去する
    if (_isIgnoredSymbol(ch)) {
      continue;
    }

    // 小書き仮名を通常文字へ寄せる（「すくわっと」⇔「すくわつと」、「ぎょうざ」⇔「ぎようざ」等）
    buffer.write(_smallToNormalKana[ch] ?? ch);
    prevWasSpace = false;
  }

  return buffer.toString().trim();
}

/// 空白も含めて詰めた正規化文字列を返す（部分一致・完全一致・前方一致の比較用）。
String normalizeSearchCompact(String raw) {
  return normalizeSearchText(raw).replaceAll(' ', '');
}

bool _isIgnoredSymbol(String ch) {
  const ignored = '・／/（）()［］[]＜＞<>「」【】『』-―‐_.,、。:：!！?？';
  return ignored.contains(ch);
}

/// 食品・家庭料理・外食・カスタム食品で共通利用する同義語グループ。
///
/// 同じグループに属する語は双方向にヒットする。
/// 複数語を含むエントリ（例: 'にわとり むね'）は、スペース区切りの全語を含む対象へマッチする。
const List<List<String>> foodSynonymGroups = [
  // 唐揚げ系
  ['唐揚げ', 'からあげ', 'から揚げ', 'から揚', 'ざんぎ'],

  // ご飯・米系
  ['ごはん', 'ご飯', '御飯', '米', '白米', 'お米', 'めし', '精白米', 'ライス'],

  // 鶏肉部位・チキン系（部位ごとの誤ヒットを防ぐため部位単位で分割）
  ['鶏むね', '鶏むね肉', '鶏胸', '鶏胸肉', 'とりむね', 'にわとり むね'],
  ['鶏もも', '鶏もも肉', 'とりもも', 'にわとり もも'],
  ['ささみ', 'ササミ', '鶏ささみ', 'とりささみ', 'にわとり ささみ'],
  ['鶏肉', 'とり肉', 'とりにく', 'チキン', 'にわとり'],

  // 豚肉・牛肉系
  ['豚肉', 'ぶた肉', 'ぶたにく', 'ポーク', 'ぶた'],
  ['豚バラ', 'ぶたばら', 'ぶた ばら'],
  ['豚ロース', 'ぶたろーす', 'ぶた ロース'],
  ['牛肉', 'ぎゅうにく', 'ビーフ', 'うし'],
  ['牛丼', 'ぎゅうどん'],

  // 卵・乳製品・大豆系
  ['卵', 'たまご', '玉子', '鶏卵', 'エッグ'],
  ['目玉焼き', 'めだまやき'],
  ['卵かけごはん', '卵かけご飯', 'たまごかけごはん', 'tkg'],
  ['牛乳', 'ぎゅうにゅう', 'ミルク'],
  ['豆腐', 'とうふ'],
  ['冷奴', 'ひややっこ', 'ひややこ'],
  ['納豆', 'なっとう'],

  // 魚介系
  ['鮭', 'さけ', 'しゃけ', 'サーモン', 'しろさけ', 'ぎんざけ'],
  ['サバ', 'さば', '鯖', 'まさば'],
  ['マグロ', 'まぐろ', '鮪'],
  ['エビ', 'えび', '海老'],

  // 定番料理・麺・パン系
  ['味噌汁', 'みそ汁', 'みそしる', 'お味噌汁'],
  ['豚汁', 'とんじる', 'ぶたじる'],
  ['鍋', 'なべ'],
  ['肉じゃが', 'にくじゃが'],
  ['生姜焼き', 'しょうが焼き', 'しょうがやき'],
  ['親子丼', 'おやこどん'],
  ['チャーハン', '炒飯', '焼き飯', 'やきめし'],
  ['焼きそば', 'やきそば', '焼そば'],
  ['餃子', 'ぎょうざ', 'ギョーザ'],
  ['麻婆豆腐', 'マーボー豆腐', 'まーぼーどうふ'],
  ['野菜炒め', 'やさいいため'],
  ['すき焼き', 'すきやき'],
  ['ラーメン', 'らーめん', '中華めん', '拉麺'],
  ['パスタ', 'スパゲッティ', 'スパゲティ', 'マカロニ'],
  ['食パン', 'しょくぱん', 'トースト'],
  ['おにぎり', 'おむすび', '握り飯'],
  ['ポテト', 'フライドポテト', 'じゃがいも'],
  ['さつまいも', 'サツマイモ', '薩摩芋', '焼き芋'],

  // 外食チェーン略称
  ['マック', 'マクド', 'マクドナルド', 'mcdonalds', 'mcdonald'],
  ['ケンタッキー', 'ケンタ', 'kfc', 'ケンタッキーフライドチキン'],
  ['吉野家', 'よしのや', 'yoshinoya'],
  ['すき家', 'すきや', 'sukiya'],
  ['サイゼ', 'サイゼリア', 'サイゼリヤ', 'saizeriya'],
];

/// 筋トレ・有酸素種目向けの同義語グループ。
const List<List<String>> workoutSynonymGroups = [
  ['アブローラー', '腹筋ローラー', 'コロコロ', 'ab roller', 'abroller'],
  ['腕立て伏せ', '腕立て', 'うでたてふせ', 'うでたて', 'プッシュアップ', 'pushup', 'push up'],
  ['懸垂', 'けんすい', 'チンニング', 'プルアップ', 'pullup', 'pull up', 'chinup'],
  ['斜め懸垂', 'インバーテッドロウ', '自重ロウ'],
  ['背筋', 'はいきん', 'バックエクステンション', 'スーパーマン'],
  ['ベンチプレス', 'ベンチ', 'bench', 'bench press', 'bp'],
  ['スクワット', 'squat', 'sq'],
  ['デッドリフト', 'デッド', 'deadlift', 'dl'],
  ['ルーマニアンデッドリフト', 'rdl'],
  ['ディップス', 'dips'],
  ['クランチ', 'シットアップ', '上体起こし', '腹筋', 'ふっきん'],
  ['プランク', 'plank', '体幹', 'たいかん'],
  ['ランジ', 'lunge'],
  ['ヒップリフト', 'グルートブリッジ', 'お尻'],
  ['カーフレイズ', 'ふくらはぎ', 'かかあげ', '踵上げ'],
  ['ラットプルダウン', 'ラットプル', 'ラット', 'lat pulldown'],
  ['ベントオーバーロウ', 'ローイング', 'ロウ', 'ロー', 'row'],
  ['ショルダープレス', 'オーバーヘッドプレス', 'ohp'],
  ['アームカール', 'ダンベルカール', 'カール', 'バイセップ', '二頭筋', '二頭', 'curl'],
  ['トライセプスエクステンション', 'トライセプス', '三頭筋', '三頭', 'triceps'],
  ['レッグレイズ', '下腹部', 'かふくぶ'],
  // 有酸素運動
  ['散歩', 'さんぽ', 'ぶらぶら', 'stroll'],
  ['ウォーキング', 'うぉーきんぐ', 'walking', 'walk', '早歩き'],
  ['ランニング', 'らんにんぐ', 'ジョギング', 'じょぎんぐ', 'running', 'run', 'jog', 'ラン'],
  ['サイクリング', 'さいくりんぐ', '自転車', 'じてんしゃ', 'エアロバイク', 'cycling', 'bike'],
  ['水泳', 'すいえい', 'スイミング', 'プール', 'swimming', 'swim'],
  ['縄跳び', 'なわとび', 'ジャンプロープ', 'jump rope'],
  // 部位・カテゴリの表記ゆれ
  ['胸', 'むね', '大胸筋', 'chest'],
  ['背中', 'せなか', '広背筋', 'back'],
  ['脚', 'あし', '足', '下半身', 'legs', 'leg'],
  ['肩', 'かた', '三角筋', 'shoulders', 'shoulder'],
  ['腕', 'うで', 'arms', 'arm'],
  ['腹筋', 'ふっきん', '腹', 'はら', 'abs'],
  ['自重', 'じじゅう', 'bodyweight'],
  ['有酸素', 'ゆうさんそ', '有酸素運動', 'cardio'],
];

/// 1つの正規化語から展開可能な同義語バリエーション（各要素は AND 条件の語リスト）を構築する。
Map<String, List<List<String>>> _buildSynonymIndex(List<List<String>> groups) {
  final index = <String, List<List<String>>>{};

  for (final group in groups) {
    final normalizedEntries = <List<String>>[];
    final singleKeys = <String>{};

    for (final rawPhrase in group) {
      final normalized = normalizeSearchText(rawPhrase);
      if (normalized.isEmpty) {
        continue;
      }
      final parts = normalized
          .split(' ')
          .where((part) => part.isNotEmpty)
          .toList();
      if (parts.isEmpty) {
        continue;
      }
      normalizedEntries.add(parts);
      // スペースを詰めた形でも引けるように登録（「鶏むね肉」等）
      singleKeys.add(parts.join());
      if (parts.length == 1) {
        singleKeys.add(parts.first);
      }
    }

    for (final key in singleKeys) {
      final bucket = index.putIfAbsent(key, () => <List<String>>[]);
      for (final entry in normalizedEntries) {
        final alreadyExists = bucket.any(
          (existing) => _listEquals(existing, entry),
        );
        if (!alreadyExists) {
          bucket.add(entry);
        }
      }
    }
  }

  return index;
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

final Map<String, List<List<String>>> _foodSynonymIndex = _buildSynonymIndex(
  foodSynonymGroups,
);
final Map<String, List<List<String>>> _workoutSynonymIndex = _buildSynonymIndex(
  workoutSynonymGroups,
);

/// 指定ドメインの同義語辞書から、正規化済みトークンに対応する展開候補を返す。
///
/// 元のトークン自身は常に先頭に含まれる。
List<List<String>> expandSearchTerm(
  String normalizedTerm, {
  required SearchDomain domain,
}) {
  if (normalizedTerm.isEmpty) {
    return const [];
  }
  final index = domain == SearchDomain.food
      ? _foodSynonymIndex
      : _workoutSynonymIndex;
  final expanded = index[normalizedTerm];
  if (expanded == null || expanded.isEmpty) {
    return [
      [normalizedTerm],
    ];
  }
  return [
    [normalizedTerm],
    ...expanded.where((entry) => !_listEquals(entry, [normalizedTerm])),
  ];
}

/// 検索クエリと候補文字列群のマッチ度をスコア化して返す純粋関数。
///
/// 一致しない場合は null を返す。値が大きいほど上位に表示される。
/// 優先順:
/// 1. 主要名への完全一致（1000点）
/// 2. 主要名への前方一致（700点）
/// 3. 同義語・補助キーワードへの完全一致 / 前方一致（550〜600点）
/// 4. 部分一致（300点、同義語経由の部分一致は 200点）
///
/// 複数語（スペース区切り）のクエリは AND 検索として全語がマッチした場合のみヒットする。
int? scoreSearchMatch({
  required String query,
  required String primaryText,
  List<String> extraTexts = const [],
  SearchDomain domain = SearchDomain.food,
}) {
  final normalizedQuery = normalizeSearchText(query);
  if (normalizedQuery.isEmpty) {
    return null;
  }

  final compactQuery = normalizedQuery.replaceAll(' ', '');
  final terms = normalizedQuery
      .split(' ')
      .where((t) => t.isNotEmpty)
      .toList();
  if (terms.isEmpty) {
    return null;
  }

  final primaryCompact = normalizeSearchCompact(primaryText);
  final extraCompacts = extraTexts
      .map(normalizeSearchCompact)
      .where((s) => s.isNotEmpty)
      .toList();
  final allCompacts = [primaryCompact, ...extraCompacts];

  // 各語がすべて一致するかチェックしつつ、直接一致か同義語経由かを判定する
  var allDirectOnPrimary = true;
  var allDirect = true;

  for (final term in terms) {
    final directOnPrimary = primaryCompact.contains(term);
    final directOnAny =
        directOnPrimary || extraCompacts.any((text) => text.contains(term));

    if (directOnAny) {
      if (!directOnPrimary) {
        allDirectOnPrimary = false;
      }
      continue;
    }

    allDirect = false;
    allDirectOnPrimary = false;

    // 同義語展開のいずれかが対象文字列群のいずれかに含まれればマッチ
    final variants = expandSearchTerm(term, domain: domain);
    final matchedViaSynonym = variants.any((phraseParts) {
      return allCompacts.any(
        (compactTarget) => phraseParts.every(compactTarget.contains),
      );
    });
    if (!matchedViaSynonym) {
      return null;
    }
  }

  // マッチした場合のランキングスコアを算出（完全一致 > 前方一致 > 部分一致）
  if (primaryCompact == compactQuery) {
    return 1000;
  }
  if (primaryCompact.startsWith(compactQuery)) {
    return 700;
  }

  // 単一語の同義語完全一致・前方一致を通常部分一致より優遇する
  if (terms.length == 1) {
    final variants = expandSearchTerm(compactQuery, domain: domain);
    for (final variant in variants) {
      final joined = variant.join();
      if (primaryCompact == joined) {
        return 620;
      }
    }
    for (final extra in extraCompacts) {
      if (extra == compactQuery) {
        return 600;
      }
    }
    for (final variant in variants) {
      final joined = variant.join();
      if (primaryCompact.startsWith(joined)) {
        return 540;
      }
    }
    for (final extra in extraCompacts) {
      if (extra.startsWith(compactQuery)) {
        return 520;
      }
    }
  }

  if (allDirectOnPrimary) {
    return 350;
  }
  if (allDirect) {
    return 300;
  }
  return 200;
}

/// 任意のアイテム一覧を [scoreSearchMatch] で絞り込み・順位付けして返す純粋関数。
///
/// [tieBreaker] が指定された場合、同一スコアの並び順制御に使用する（負の値が先頭）。
/// 未指定の場合は短い名前を優先し、さらに同点なら元の順序を維持する安定ソートを行う。
List<T> rankSearchItems<T>({
  required List<T> items,
  required String query,
  required String Function(T item) primaryTextOf,
  List<String> Function(T item)? extraTextsOf,
  SearchDomain domain = SearchDomain.food,
  int Function(T a, T b)? tieBreaker,
}) {
  final trimmed = query.trim();
  if (trimmed.isEmpty) {
    return const [];
  }

  final scored = <({T item, int score, int index, int nameLength})>[];

  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final primary = primaryTextOf(item);
    final extra = extraTextsOf?.call(item) ?? const <String>[];
    final score = scoreSearchMatch(
      query: trimmed,
      primaryText: primary,
      extraTexts: extra,
      domain: domain,
    );
    if (score != null) {
      scored.add((
        item: item,
        score: score,
        index: i,
        nameLength: normalizeSearchCompact(primary).length,
      ));
    }
  }

  scored.sort((a, b) {
    // スコアが高い候補を上位へ
    final scoreCompare = b.score.compareTo(a.score);
    if (scoreCompare != 0) {
      return scoreCompare;
    }
    // 呼び出し元の優先基準（例: 成分表の［主品目］優先）
    if (tieBreaker != null) {
      final tieCompare = tieBreaker(a.item, b.item);
      if (tieCompare != 0) {
        return tieCompare;
      }
    }
    // より短く具体的な名称を優先
    final lengthCompare = a.nameLength.compareTo(b.nameLength);
    if (lengthCompare != 0) {
      return lengthCompare;
    }
    return a.index.compareTo(b.index);
  });

  return scored.map((entry) => entry.item).toList();
}
