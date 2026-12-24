# タスク: 育成コア（数値モデル）

## 背景
FitMeal AIは将来、食事記録でキャラが育つ育成ゲーム化を目指す。
今回は見た目ではなく数値コアだけを実装する。
設計思想は「測らなくても続くアプリ」。経験値の源は記録の正確さではなく継続。
記録が途切れてもキャラは死なないし、ユーザーを責めない。

## やること
1. `lib/models/pet.dart` に育成状態モデル `PetState` を作る
   - フィールド: `level`（int）、`exp`（int、現レベル内の累計でよい）、
     パラメータ3種 `muscle` / `stamina` / `balance`（double）、
     `streakDays`（int、連続記録日数）、`lastRecordDate`（DateTime?）
   - `toMap()` / `PetState.fromMap()` でJSON往復できること
   - 成長タイプはパラメータの最大値から導出する getter（筋肉型 / スタミナ型 / バランス型）。
     同点の場合はバランス型を優先する
2. `lib/services/pet_growth.dart` に純粋関数として育成ロジックを実装する
   - `expToNextLevel(int level)`: 次レベルまでに必要な経験値。単純で説明できる式にする
   - `applyMeal(PetState state, Meal meal)`: 食事1件分の成長を反映した新しい `PetState` を返す
     - 経験値: 記録1件で基礎値。PFCバランスが良いほどボーナス
     - パラメータ: タンパク質の割合が高いと muscle、炭水化物の割合が高いと stamina、
       PFCバランスが良いと balance が伸びる
     - 連続記録日数: `meal.date` と `lastRecordDate` から更新する。
       同日なら据え置き、翌日なら+1、2日以上空いたら1に戻す
     - レベルアップ判定を含める（複数レベル上がる場合も処理する）
   - `applyDecay(PetState state, DateTime today)`: 最終記録日から空いた日数に応じて
     パラメータを少し下げる。下限を設け、ゼロ以下にはしない。レベルと経験値は下げない
   - 既存の `Meal`（`lib/models/meal.dart`）のPFC getterと `date` を使うこと
3. `lib/services/pet_storage.dart` に保存サービスを作る
   - 既存 `MealStorage` と同じ方式（SharedPreferences + JSON）。キーは `pet_state`
   - 未保存の場合は初期状態を返す
4. 最小限の画面配線
   - ホーム画面（`lib/screens/home/home_screen.dart`）にレベル、経験値の進捗バー、
     成長タイプを表示する。キャラの絵は今回入れない（プレースホルダでよい）
   - 食事追加時（`MealScreen._addMeal`）に `applyMeal` を呼んで保存する
   - アプリ起動時・ホーム表示時に `applyDecay` を適用する
5. テストを追加する（`test/pet_growth_test.dart`）
   - 経験値加算とレベルアップ
   - PFC傾向でパラメータの伸び方が変わること
   - 連続記録日数の更新（同日 / 翌日 / 空いた場合）
   - 衰退の下限
   - `PetState` のJSON往復
   - 既存テストを壊さないこと

## 制約（AGENTS.md遵守）
- ブランチは `feature/growth-core`（作成済み）。`develop` へ直接コミットしない
- 新規依存パッケージを追加しない
- UIの全面改修をしない。既存の命名・構造・スタイルに合わせる
- 複雑な処理には日本語コメントを付ける。開発者本人が説明できないコードを入れない
- 数値バランスの根拠をコメントに残す（なぜその基礎値・式なのか）
- 完了報告の前に `flutter analyze` と `flutter test` を通すこと。
  flutterコマンドが使えない環境の場合は、その旨を報告に明記すること
- コミットは小さく刻む
