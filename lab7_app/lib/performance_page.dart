import 'app_settings.dart';

import 'package:material_ui/material_ui.dart';

import 'performance_store.dart';
import 'performance_exporter.dart';

class PerformancePage extends StatefulWidget {
  const PerformancePage({super.key});

  @override
  State<PerformancePage> createState() => _PerformancePageState();
}

class _PerformancePageState extends State<PerformancePage> {
  List<Map<String, dynamic>> _records = [];
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  int _loadId = 0;

  @override
  void initState() {
    super.initState();
    PerformanceStore.revision.addListener(_loadRecords);
    _loadRecords();
  }

  @override
  void dispose() {
    PerformanceStore.revision.removeListener(_loadRecords);
    super.dispose();
  }

  Future<void> _loadRecords() async {
    final loadId = ++_loadId;

    try {
      final records = await PerformanceStore.load();

      if (!mounted || loadId != _loadId) return;

      setState(() {
        _records = records.reversed.toList();
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || loadId != _loadId) return;

      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  List<Map<String, dynamic>> _group(String type, String mode) {
    return _records
        .where((r) => r['type'] == type && r['mode'] == mode)
        .toList();
  }

  String _average(List<Map<String, dynamic>> records, String field) {
    final values = records
        .where((r) => r['success'] == true)
        .map((r) => r[field])
        .whereType<num>()
        .toList();

    if (values.isEmpty) return '—';

    final total = values.fold<double>(
      0,
      (sum, value) => sum + value.toDouble(),
    );

    return '${(total / values.length).toStringAsFixed(1)} ms';
  }

  String _successRate(List<Map<String, dynamic>> records) {
    if (records.isEmpty) return '—';

    final success = records.where((r) => r['success'] == true).length;

    return '${(success / records.length * 100).toStringAsFixed(1)}%';
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Text(
        title,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _statCard(String label, String value) {
    return Card(
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _table(List<List<String>> rows) {
    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(1.5),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(
            color: Theme.of(context).dividerColor,
            width: 0.5,
          ),
        ),
        children: [
          for (int i = 0; i < rows.length; i++)
            TableRow(
              decoration: i == 0
                  ? BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                    )
                  : null,
              children: [
                for (final value in rows[i])
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 14,
                    ),
                    child: Text(
                      value,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: i == 0
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  String _metric(Map<String, dynamic> record, String key) {
    final value = record[key];

    if (value is! num) return '—';

    return '${value.toStringAsFixed(1)} ms';
  }

  Widget _recordCard(Map<String, dynamic> record) {
    final success = record['success'] == true;
    final isAsr = record['type'] == 'ASR';
    final mode = record['mode'] == 'local' ? '端侧' : '服务器侧';

    final timestamp = (record['timestamp'] ?? '').toString().replaceFirst(
      'T',
      ' ',
    );

    final time = timestamp.length >= 19
        ? timestamp.substring(0, 19)
        : timestamp;

    return Card(
      elevation: 0,
      child: ExpansionTile(
        leading: Icon(
          success ? Icons.check_circle : Icons.error_outline,
          color: success ? Colors.green : Colors.red,
        ),
        title: Text(
          '${record['type']} | $mode | ${record['engine']}',
          style: const TextStyle(fontSize: 14),
        ),
        subtitle: Text('$time\n${success ? "成功" : "失败"}'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('文本：${record['text'] ?? ""}'),
          const SizedBox(height: 8),
          if (isAsr) ...[
            Text('录音时长：${_metric(record, "recording_ms")}'),
            Text('首次识别结果：${_metric(record, "startup_ms")}'),
            Text('停止后耗时：${_metric(record, "end_to_end_ms")}'),
            Text('推理耗时：${_metric(record, "inference_ms")}'),
          ] else ...[
            Text('启动时延：${_metric(record, "startup_ms")}'),
            Text('完整耗时：${_metric(record, "complete_ms")}'),
            Text('合成耗时：${_metric(record, "synthesis_ms")}'),
            Text('HTTP 请求耗时：${_metric(record, "request_ms")}'),
          ],
          Text('后端耗时：${_metric(record, "backend_ms")}'),
          Text('音频大小：${record['audio_bytes'] ?? "—"} bytes'),
          if (!success) Text('失败原因：${record['error'] ?? "未知"}'),
        ],
      ),
    );
  }

  Future<void> _exportCsv() async {
    if (_exporting || _records.isEmpty) return;

    setState(() => _exporting = true);

    try {
      final file = await PerformanceExporter.exportCsv();

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('CSV 导出成功'),
          content: SelectableText('文件已保存至：\n${file.path}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导出失败：$e')));
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  Future<void> _clearRecords() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空实验记录'),
        content: const Text('此操作将删除全部性能数据，且无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('确认清空'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await PerformanceStore.clear();
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('清空失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final localAsr = _group('ASR', 'local');
    final serverAsr = _group('ASR', 'server');
    final localTts = _group('TTS', 'local');
    final serverTts = _group('TTS', 'server');

    return Scaffold(
      appBar: AppBar(
        title: const Text('ASR / TTS 性能对比'),
        actions: [
          IconButton(
            tooltip: '刷新数据',
            onPressed: _loadRecords,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('数据读取失败：$_error'))
          : RefreshIndicator(
              onRefresh: _loadRecords,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  _sectionTitle('01 数据概览'),
                  Row(
                    children: [
                      Expanded(
                        child: _statCard('累计测试次数', '${_records.length}'),
                      ),
                      Expanded(
                        child: _statCard('总体成功率', _successRate(_records)),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _statCard(
                          'ASR 测试次数',
                          '${localAsr.length + serverAsr.length}',
                        ),
                      ),
                      Expanded(
                        child: _statCard(
                          'TTS 测试次数',
                          '${localTts.length + serverTts.length}',
                        ),
                      ),
                    ],
                  ),
                  _sectionTitle('02 ASR 性能对比'),
                  _table([
                    ['性能指标', '端侧', '服务器侧'],
                    ['识别引擎', 'Vosk', 'Whisper'],
                    ['测试次数', '${localAsr.length}', '${serverAsr.length}'],
                    [
                      '停止后耗时',
                      _average(localAsr, 'end_to_end_ms'),
                      _average(serverAsr, 'end_to_end_ms'),
                    ],
                    [
                      '录音时长',
                      _average(localAsr, 'recording_ms'),
                      _average(serverAsr, 'recording_ms'),
                    ],
                    ['首次识别结果', _average(localAsr, 'startup_ms'), '不适用'],
                    ['推理耗时', '未单独测量', _average(serverAsr, 'inference_ms')],
                    ['成功率', _successRate(localAsr), _successRate(serverAsr)],
                  ]),
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      '注：Vosk 为流式识别，Whisper 为录音后识别。'
                      '停止后耗时的测量口径不同，不能直接等同。'
                      '成功率不代表文字识别准确率。',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  _sectionTitle('03 TTS 性能对比'),
                  _table([
                    ['性能指标', '端侧', '服务器侧'],
                    ['语音引擎', AppSettings.localTtsName, 'SAPI5'],
                    ['测试次数', '${localTts.length}', '${serverTts.length}'],
                    [
                      '启动时延',
                      _average(localTts, 'startup_ms'),
                      _average(serverTts, 'startup_ms'),
                    ],
                    [
                      '完整耗时',
                      _average(localTts, 'complete_ms'),
                      _average(serverTts, 'complete_ms'),
                    ],
                    ['合成耗时', '未单独测量', _average(serverTts, 'synthesis_ms')],
                    ['HTTP 请求耗时', '不适用', _average(serverTts, 'request_ms')],
                    ['成功率', _successRate(localTts), _successRate(serverTts)],
                  ]),
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      '注：耗时均为成功样本的平均值。'
                      '启动时延以播放回调为准，'
                      '完整耗时包含语音播放时间。',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  _sectionTitle('04 历史实验记录'),
                  if (_records.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: Text('暂无实验记录')),
                      ),
                    ),
                  for (final record in _records) _recordCard(record),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _records.isEmpty || _exporting
                        ? null
                        : _exportCsv,
                    icon: const Icon(Icons.download),
                    label: Text(_exporting ? '正在导出...' : '导出 CSV'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _records.isEmpty || _exporting
                        ? null
                        : _clearRecords,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('清空实验记录'),
                  ),
                ],
              ),
            ),
    );
  }
}
