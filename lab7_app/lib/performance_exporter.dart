import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'performance_store.dart';

class PerformanceExporter {
  static const List<String> columns = [
    'id',
    'timestamp',
    'type',
    'mode',
    'engine',
    'text',
    'text_length',
    'inference_ms',
    'synthesis_ms',
    'backend_ms',
    'request_ms',
    'startup_ms',
    'complete_ms',
    'end_to_end_ms',
    'recording_ms',
    'audio_bytes',
    'success',
    'error',
  ];

  static String _escape(dynamic value) {
    if (value == null) return '';

    var text = value.toString();

    if (value is String && RegExp(r'^[\s]*[=+\-@]').hasMatch(text)) {
      text = "'$text";
    }

    return '"${text.replaceAll('"', '""')}"';
  }

  static Future<File> exportCsv() async {
    final records = await PerformanceStore.load();

    if (records.isEmpty) {
      throw StateError('暂无可导出的实验记录');
    }

    final buffer = StringBuffer();

    buffer.write('\uFEFF');
    buffer.write('${columns.join(",")}\r\n');

    for (final record in records) {
      final row = Map<String, dynamic>.from(record);

      row['text_length'] = (row['text'] ?? '').toString().runes.length;

      buffer.write('${columns.map((key) => _escape(row[key])).join(",")}\r\n');
    }

    final directory = await getApplicationDocumentsDirectory();

    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');

    final file = File('${directory.path}/lab7_performance_$timestamp.csv');

    await file.writeAsString(buffer.toString(), flush: true);

    return file;
  }
}
