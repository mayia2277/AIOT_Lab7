import 'app_settings.dart';

import 'dart:convert';

import 'translation_history_page.dart';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class TranslationPage extends StatefulWidget {
  final Future<void> Function(String text, String language, String mode)
  onSpeak;

  const TranslationPage({super.key, required this.onSpeak});

  @override
  State<TranslationPage> createState() => _TranslationPageState();
}

class _TranslationPageState extends State<TranslationPage> {
  final TextEditingController _controller = TextEditingController();

  String _target = 'en';
  String _translation = '';
  String _resultLanguage = 'en';
  String _status = '';

  bool _loading = false;

  Future<void> _translate() async {
    final text = _controller.text.trim();

    if (text.isEmpty || _loading) return;

    final target = _target;
    final stopwatch = Stopwatch()..start();

    setState(() {
      _loading = true;
      _status = '正在翻译...';
      _translation = '';
    });

    try {
      final response = await http
          .post(
            Uri.parse('${AppSettings.apiBase}/translate'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({'text': text, 'target': target}),
          )
          .timeout(const Duration(seconds: 260));

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(data['error'] ?? '翻译失败');
      }

      stopwatch.stop();

      if (!mounted) return;

      setState(() {
        _translation = data['translation']?.toString() ?? '';
        _resultLanguage = target;

        final elapsed = stopwatch.elapsedMilliseconds;

        _status = data['degraded'] == true
            ? '翻译已降级，请核对 | $elapsed ms'
            : '翻译完成并保存 | $elapsed ms';
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _status = '翻译失败：$e';
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: '历史翻译记录',
            icon: const Icon(Icons.history),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TranslationHistoryPage(),
                ),
              );
            },
          ),
        ],
        title: const Text(
          '中英翻译',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'en', label: Text('中文 → 英文')),
              ButtonSegment(value: 'zh', label: Text('英文 → 中文')),
            ],
            selected: {_target},
            onSelectionChanged: _loading
                ? null
                : (selection) {
                    setState(() {
                      _target = selection.first;
                    });
                  },
          ),
          const SizedBox(height: 20),
          const Text(
            '原文',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            enabled: !_loading,
            minLines: 4,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: '请输入需要翻译的内容...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _loading ? null : _translate,
            icon: const Icon(Icons.translate),
            label: Text(_loading ? '正在翻译...' : '开始翻译'),
          ),
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_status),
            ),
          if (_loading) const LinearProgressIndicator(),
          const SizedBox(height: 20),
          const Text(
            '翻译结果',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(minHeight: 130),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: SelectableText(
              _translation.isEmpty ? '翻译结果将在这里显示' : _translation,
              style: const TextStyle(fontSize: 18),
            ),
          ),
          const SizedBox(height: 16),
          if (_translation.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () =>
                      widget.onSpeak(_translation, _resultLanguage, 'local'),
                  icon: const Icon(Icons.phone_android),
                  label: const Text('端侧朗读'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      widget.onSpeak(_translation, _resultLanguage, 'server'),
                  icon: const Icon(Icons.cloud_outlined),
                  label: const Text('服务器侧朗读'),
                ),
              ],
            ),
          if (_translation.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '播放期间再次点击可停止朗读。',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
        ],
      ),
    );
  }
}
