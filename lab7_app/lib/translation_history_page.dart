import 'app_settings.dart';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class TranslationHistoryPage extends StatefulWidget {
  const TranslationHistoryPage({super.key});

  @override
  State<TranslationHistoryPage> createState() => _TranslationHistoryPageState();
}

class _TranslationHistoryPageState extends State<TranslationHistoryPage> {
  late Future<List<Map<String, dynamic>>> _records;

  @override
  void initState() {
    super.initState();
    _records = _loadRecords();
  }

  Future<List<Map<String, dynamic>>> _loadRecords() async {
    final response = await http
        .get(Uri.parse('${AppSettings.apiBase}/translations'))
        .timeout(const Duration(seconds: 30));

    final data = jsonDecode(utf8.decode(response.bodyBytes));

    if (response.statusCode != 200 || data['success'] != true) {
      throw Exception('翻译记录加载失败');
    }

    return (data['records'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  void _refresh() {
    setState(() => _records = _loadRecords());
  }

  Future<void> _deleteRecord(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除翻译记录'),
        content: const Text('确定删除这条翻译记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final response = await http
          .delete(Uri.parse('${AppSettings.apiBase}/translations/$id'))
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw Exception('删除失败');
      }

      if (!mounted) return;

      _refresh();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史翻译记录'),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _records,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return Center(child: Text('加载失败：${snapshot.error}'));
          }

          final records = snapshot.data ?? [];

          if (records.isEmpty) {
            return const Center(child: Text('暂无翻译记录'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: records.length,
            itemBuilder: (context, index) {
              final item = records[index];

              final direction = item['target'] == 'en' ? '中文 → 英文' : '英文 → 中文';

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ExpansionTile(
                  leading: const Icon(Icons.translate),
                  title: Text(
                    item['text']?.toString() ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '$direction\n'
                    '${item['created_at']}',
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '原文',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(item['text']?.toString() ?? ''),
                          const SizedBox(height: 16),
                          const Text(
                            '译文',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(item['translation']?.toString() ?? ''),
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: () => _deleteRecord(item['id'] as int),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('删除记录'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
