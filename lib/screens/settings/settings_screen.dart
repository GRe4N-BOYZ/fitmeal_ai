import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../services/gemini_settings_storage.dart';

/// アプリ設定画面。
///
/// 現在は料理名からのAI栄養推定に使う任意の Gemini API キー設定を提供する。
/// APIキーは端末内（SharedPreferences）のみに保存し、未設定でもローカル推定だけで完結できる。
class SettingsScreen extends StatefulWidget {
  final GeminiSettingsStorage? geminiSettingsStorage;

  const SettingsScreen({
    super.key,
    this.geminiSettingsStorage,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _apiKeyController = TextEditingController();
  late final GeminiSettingsStorage _storage;

  bool _isLoading = true;
  bool _hasSavedKey = false;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    _storage = widget.geminiSettingsStorage ?? GeminiSettingsStorage();
    _loadSettings();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final savedKey = await _storage.loadApiKey();
      if (!mounted) {
        return;
      }
      setState(() {
        _hasSavedKey = savedKey != null && savedKey.isNotEmpty;
        _apiKeyController.text = savedKey ?? '';
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _hasSavedKey = false;
        _isLoading = false;
      });
    }
  }

  Future<void> _saveApiKey() async {
    final trimmed = _apiKeyController.text.trim();
    if (trimmed.isEmpty) {
      await _clearApiKey();
      return;
    }

    await _storage.saveApiKey(trimmed);
    if (!mounted) {
      return;
    }
    setState(() {
      _hasSavedKey = true;
      _apiKeyController.text = trimmed;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Gemini APIキーを端末内に保存しました'),
      ),
    );
  }

  Future<void> _clearApiKey() async {
    await _storage.clearApiKey();
    if (!mounted) {
      return;
    }
    setState(() {
      _hasSavedKey = false;
      _apiKeyController.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Gemini APIキーを削除しました'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('設定'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    key: const Key('gemini_api_settings_card'),
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.auto_awesome_outlined, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Gemini API 連携（任意）',
                                  style: textTheme.titleMedium,
                                ),
                              ),
                              Container(
                                key: const Key('gemini_api_key_status_badge'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: _hasSavedKey
                                      ? AppColors.expBar.withValues(alpha: 0.16)
                                      : colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _hasSavedKey ? '設定済み' : '未設定',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: _hasSavedKey
                                        ? AppColors.expBar
                                        : colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '検索に出てこない料理を推定するとき、Gemini APIキーを登録しておくとAIによる栄養推定と根拠の取得が使えます。未設定のままでもローカル推定のみで完結できます。',
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '※ APIキーはこの端末内のみに保存されます。アプリ外への共有や同期は行いません。',
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text('Gemini APIキー', style: textTheme.titleSmall),
                          const SizedBox(height: 6),
                          TextField(
                            key: const Key('gemini_api_key_field'),
                            controller: _apiKeyController,
                            obscureText: _obscureKey,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              hintText: 'APIキーを入力（任意）',
                              prefixIcon: const Icon(Icons.key_outlined),
                              suffixIcon: IconButton(
                                key: const Key(
                                  'toggle_gemini_api_key_visibility',
                                ),
                                tooltip: _obscureKey ? '表示する' : '隠す',
                                onPressed: () {
                                  setState(() {
                                    _obscureKey = !_obscureKey;
                                  });
                                },
                                icon: Icon(
                                  _obscureKey
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  key: const Key('save_gemini_api_key_button'),
                                  onPressed: _saveApiKey,
                                  icon: const Icon(Icons.save_outlined),
                                  label: const Text('キーを保存'),
                                ),
                              ),
                              if (_hasSavedKey) ...[
                                const SizedBox(width: 10),
                                OutlinedButton.icon(
                                  key: const Key('clear_gemini_api_key_button'),
                                  onPressed: _clearApiKey,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: colorScheme.error,
                                  ),
                                  icon: const Icon(Icons.delete_outline),
                                  label: const Text('削除'),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
