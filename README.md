# Fitmeal AI

筋トレ・ダイエット向けAI食事管理アプリ

## 概要

「Fitmeal AI」は、筋トレやダイエットを行う人向けの食事管理アプリです。

### 主な機能

- 🍽 食事記録
- 📊 PFCバランス表示
- ⚖️ 体重・体脂肪率管理
- 😴 睡眠データ連携
- 🏃 運動データ連携
- 🤖 AIによる栄養アドバイス
- 追加予定
- お得な食材情報（スーパーの価格比較等）


## 技術スタック

- Flutter
- Dart
- Firebase
- Riverpod
- Health Connect
- OpenAI API

## 開発状況

🚧 開発中

## ライセンス・出典

- 日本語フォント: Noto Sans JP (SIL OFL 1.1)（`google_fonts` パッケージにより Google Fonts から実行時に取得）
- 食品成分データ: 日本食品標準成分表（八訂）増補2023年（文部科学省）から引用
- 外食チェーンプリセット（`assets/chain_presets.json`）:
  - 各チェーン公式の栄養成分表を出典とし、各品目の `source` フィールドに出典URLを保持しています
  - 公式がカロリーのみ公表している品目（サイゼリヤ等）は、PFCを推定値として `estimated: true` / `estimateNote` を保持し、アプリ画面上で「推定」と明示しています