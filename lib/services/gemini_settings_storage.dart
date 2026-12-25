import 'package:shared_preferences/shared_preferences.dart';

/// Gemini API キーを端末内（SharedPreferences）のみで管理するストレージ。
///
/// キーは端末外・リポジトリ・ログへ一切出力せず、空文字が渡された場合は削除する。
class GeminiSettingsStorage {
  static const String _apiKeyPrefKey = 'gemini_api_key';

  /// 保存済みの Gemini API キーを読み込む。未設定または空文字なら null を返す。
  Future<String?> loadApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_apiKeyPrefKey);
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    return raw.trim();
  }

  /// Gemini API キーを端末内へ保存する。空文字のみの場合は削除扱いとする。
  Future<void> saveApiKey(String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = apiKey.trim();
    if (trimmed.isEmpty) {
      await prefs.remove(_apiKeyPrefKey);
      return;
    }
    await prefs.setString(_apiKeyPrefKey, trimmed);
  }

  /// 保存済みの Gemini API キーを削除する。
  Future<void> clearApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_apiKeyPrefKey);
  }
}
