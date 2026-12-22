import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class MeetingHistoryPage extends StatefulWidget {
  final Uri apiUrl;

  const MeetingHistoryPage({super.key, required this.apiUrl});

  @override
  State<MeetingHistoryPage> createState() => _MeetingHistoryPageState();
}

class _MeetingHistoryPageState extends State<MeetingHistoryPage> {
  late Future<List<Map<String, dynamic>>> _records;

  @override
  void initState() {
    super.initState();
    _records = _loadRecords();
  }

  Future<List<Map<String, dynamic>>> _loadRecords() async {
    final response = await http
        .get(widget.apiUrl.replace(path: '/api/meetings'))
        .timeout(const Duration(seconds: 30));

    final data = jsonDecode(utf8.decode(response.bodyBytes));

    if (response.statusCode != 200 || data['success'] != true) {
      throw Exception('会议记录加载失败');
    }

    return (data['records'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<void> _refresh() async {
    setState(() => _records = _loadRecords());
  }

  Future<void> _deleteRecord(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除会议记录'),
        content: const Text('确定删除这条会议纪要吗？'),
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
          .delete(widget.apiUrl.replace(path: '/api/meetings/$id'))
          .timeout(const Duration(seconds: 30));

      if (response.statusCode != 200) {
        throw Exception('删除失败');
      }

      if (!mounted) return;

      await _refresh();

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('会议记录已删除')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('删除失败：$e')));
    }
  }

  String _items(dynamic value) {
    if (value is! List || value.isEmpty) {
      return '暂无';
    }

    return value.map((item) => '• $item').join('\n');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史会议记录'),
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
            return const Center(child: Text('暂无会议记录'));
          }

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: records.length,
            itemBuilder: (context, index) {
              final item = records[index];

              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ExpansionTile(
                  leading: const Icon(Icons.description_outlined),
                  title: Text(
                    item['summary']?.toString() ?? '会议纪要',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    (item['created_at'] ?? '').toString().replaceAll('T', ' '),
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '原始会议内容',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(item['text']?.toString() ?? ''),
                          const SizedBox(height: 12),
                          const Text('会议摘要'),
                          Text(item['summary']?.toString() ?? ''),
                          const SizedBox(height: 12),
                          const Text('会议决议'),
                          Text(_items(item['decisions'])),
                          const SizedBox(height: 12),
                          const Text('待办事项'),
                          Text(_items(item['todos'])),
                          const SizedBox(height: 12),
                          const Text('关键词'),
                          Text(_items(item['keywords'])),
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
