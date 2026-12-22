import 'app_settings.dart';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

class LifeRecordPage extends StatefulWidget {
  const LifeRecordPage({super.key});

  @override
  State<LifeRecordPage> createState() => _LifeRecordPageState();
}

class _LifeRecordPageState extends State<LifeRecordPage> {
  static String get apiBase => AppSettings.apiBase;

  final TextEditingController _controller = TextEditingController();
  final TextEditingController _searchController = TextEditingController();

  final List<String> _categories = [
    '全部',
    '学习',
    '工作',
    '健康',
    '饮食',
    '出行',
    '社交',
    '购物',
    '其他',
  ];

  List<dynamic> _records = [];
  Map<String, dynamic> _stats = {};

  String _category = '全部';
  String _status = '';

  bool _loading = true;
  bool _saving = false;

  int _total = 0;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _loadRecords();
  }

  Map<String, dynamic> _decode(http.Response response) {
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        data['success'] == false) {
      throw Exception(data['error'] ?? '服务器请求失败');
    }

    return data;
  }

  Future<void> _loadRecords() async {
    final requestId = ++_requestId;

    setState(() {
      _loading = true;
    });

    try {
      final params = <String, String>{};

      final keyword = _searchController.text.trim();

      if (keyword.isNotEmpty) {
        params['q'] = keyword;
      }

      if (_category != '全部') {
        params['category'] = _category;
      }

      final uri = Uri.parse('$apiBase/lifelogs')
          .replace(queryParameters: params);

      final responses = await Future.wait([
        http.get(uri).timeout(const Duration(seconds: 30)),
        http
            .get(Uri.parse('$apiBase/lifelogs/stats'))
            .timeout(const Duration(seconds: 30)),
      ]);

      final records = _decode(responses[0]);
      final stats = _decode(responses[1]);

      if (!mounted || requestId != _requestId) return;

      setState(() {
        _records = List<dynamic>.from(records['records'] ?? []);
        _total = (stats['total'] as num?)?.toInt() ?? 0;
        _stats = Map<String, dynamic>.from(stats['categories'] ?? {});
      });
    } catch (e) {
      if (!mounted || requestId != _requestId) return;

      setState(() {
        _status = '读取记录失败：$e';
      });
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  Future<void> _saveRecord() async {
    final text = _controller.text.trim();

    if (text.isEmpty || _saving) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _saving = true;
      _status = '正在分析生活记录...';
    });

    final stopwatch = Stopwatch()..start();

    try {
      final response = await http
          .post(
            Uri.parse('$apiBase/lifelog/parse'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({'text': text}),
          )
          .timeout(const Duration(seconds: 120));

      final data = _decode(response);

      stopwatch.stop();

      if (!mounted) return;

      _controller.clear();
      _searchController.clear();

      setState(() {
        _category = '全部';

        final mode = data['degraded'] == true ? '降级模式' : 'AI 分析';

        _status = '$mode：记录已保存 | ${stopwatch.elapsedMilliseconds} ms';
      });

      await _loadRecords();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _status = '保存失败：$e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _deleteRecord(dynamic id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除记录'),
        content: const Text('确定删除这条生活记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final response = await http
          .delete(Uri.parse('$apiBase/lifelogs/$id'))
          .timeout(const Duration(seconds: 30));

      _decode(response);

      if (!mounted) return;

      setState(() {
        _status = '记录已删除';
      });

      await _loadRecords();
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _status = '删除失败：$e';
      });
    }
  }

  String _listText(dynamic value) {
    if (value is! List || value.isEmpty) {
      return '无';
    }

    return value.map((item) => '• $item').join('\n');
  }

  Widget _section(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(content),
        ],
      ),
    );
  }

  Widget _recordCard(Map<String, dynamic> record) {
    final tags = record['tags'];

    final category = record['category']?.toString() ?? '其他';
    final mood = record['mood']?.toString() ?? '未知';

    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.book_outlined),
        title: Text(record['title']?.toString() ?? '生活记录'),
        subtitle: Text(
          '$category | $mood\n'
          '${record['created_at'] ?? ''}',
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.all(16),
        children: [
          _section('原始记录', record['text']?.toString() ?? ''),
          _section('分类', category),
          _section('情绪', mood),
          const Text('标签', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (tags is List)
                ...tags.map((tag) => Chip(label: Text(tag.toString()))),
            ],
          ),
          const SizedBox(height: 12),
          _section('待办事项', _listText(record['todos'])),
          TextButton.icon(
            onPressed: () => _deleteRecord(record['id']),
            icon: const Icon(Icons.delete_outline),
            label: const Text('删除记录'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '生活记录',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            onPressed: _loadRecords,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadRecords,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              '记录今天的生活',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                hintText: '今天发生了什么？',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving ? null : _saveRecord,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome),
              label: Text(_saving ? '正在分析...' : '智能整理并保存'),
            ),
            if (_status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_status),
              ),
            const SizedBox(height: 20),
            const Text(
              '生活统计',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '累计记录 $_total 条',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _stats.entries.map((entry) {
                        return Chip(label: Text('${entry.key} ${entry.value}'));
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              '历史生活记录',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              onSubmitted: (_) => _loadRecords(),
              decoration: InputDecoration(
                hintText: '搜索关键词',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () {
                    _searchController.clear();
                    _loadRecords();
                  },
                  icon: const Icon(Icons.clear),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('分类筛选：'),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButton<String>(
                    value: _category,
                    isExpanded: true,
                    items: _categories.map((category) {
                      return DropdownMenuItem<String>(
                        value: category,
                        child: Text(category),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value == null) return;

                      setState(() {
                        _category = value;
                      });

                      _loadRecords();
                    },
                  ),
                ),
                IconButton(
                  onPressed: _loadRecords,
                  icon: const Icon(Icons.search),
                  tooltip: '搜索',
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_records.isEmpty)
              const Center(child: Text('暂无生活记录'))
            else
              ..._records.map(
                (record) => _recordCard(Map<String, dynamic>.from(record)),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _searchController.dispose();
    super.dispose();
  }
}
