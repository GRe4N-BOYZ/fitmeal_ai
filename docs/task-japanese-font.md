# タスク: 日本語フォント同梱（中国語字形の修正）

## 背景
実機（Galaxy）で漢字が中国語字形に見える。Flutter既定フォントの
フォールバックでNoto Sans CJKの中国語字形が選ばれるのが原因。
Noto Sans JPを同梱して確実に日本語字形にする。

フォントファイルは配置済み: `assets/fonts/NotoSansJP.ttf`
（Noto Sans JP 可変フォント、SIL Open Font License 1.1）

## やること
1. `pubspec.yaml` の flutter セクションに fonts を登録する
   （family: NotoSansJP、asset: assets/fonts/NotoSansJP.ttf）
2. テーマ（lib/core/theme.dart）の fontFamily に NotoSansJP を指定し、
   全画面に適用されるようにする。太字（fontWeight）も効くこと
3. MaterialApp に日本語ロケールを明示する
   （locale: Locale('ja')、supportedLocales、必要なら
   flutter_localizations の delegate 追加。flutter_localizations は
   SDK同梱パッケージなので依存追加として扱ってよい）
4. ライセンス表記: 設定画面か About 的な場所があればそこへ、
   無ければ `assets/fonts/OFL.txt` を置くか README に
   「Noto Sans JP (SIL OFL 1.1)」と明記する

## 制約（AGENTS.md遵守）
- ブランチは `fix/japanese-font`（作成済み）。developへ直接コミットしない
- フォントファイル自体は変更しない
- 既存テストを壊さない。テーマのテストがあれば追随させる
- 完了報告の前に `flutter analyze` と `flutter test` を通すこと。
  flutterコマンドはPATHに追加済み。環境由来のinfo（deprecated_member_use）は許容し明記すること
- コミットは小さく刻む
