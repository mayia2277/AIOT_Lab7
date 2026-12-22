import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PerformanceStore {
  static const String _storageKey = 'lab7_performance_records_v1';

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<void> _queue = Future<void>.value();

  static Future<List<Map<String, dynamic>>> load() async {
    final prefs = await SharedPreferences.getInstance();

    final raw = prefs.getString(_storageKey);

    if (raw == null || raw.isEmpty) {
      return [];
    }

    final decoded = jsonDecode(raw) as List;

    return decoded.map((item) {
      final record = Map<String, dynamic>.from(item as Map);

      if (Platform.isWindows &&
          record['type'] == 'TTS' &&
          record['mode'] == 'local' &&
          record['engine'] == 'Android TTS') {
        record['original_engine'] = record['engine'];
        record['engine'] = 'Windows TTS';
      }

      return record;
    }).toList();
  }

  static Future<void> add({
    required String type,
    required String mode,
    required String engine,
    required String text,
    double? inferenceMs,
    double? synthesisMs,
    double? backendMs,
    int? requestMs,
    int? startupMs,
    int? completeMs,
    int? endToEndMs,
    int? recordingMs,
    int? audioBytes,
    bool success = true,
    String? error,
  }) {
    final record = <String, dynamic>{
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'timestamp': DateTime.now().toIso8601String(),
      'type': type,
      'mode': mode,
      'engine': engine,
      'text': text,
      'inference_ms': inferenceMs,
      'synthesis_ms': synthesisMs,
      'backend_ms': backendMs,
      'request_ms': requestMs,
      'startup_ms': startupMs,
      'complete_ms': completeMs,
      'end_to_end_ms': endToEndMs,
      'recording_ms': recordingMs,
      'audio_bytes': audioBytes,
      'success': success,
      'error': error,
    };

    final operation = _queue.then((_) async {
      final prefs = await SharedPreferences.getInstance();

      final records = await load();

      records.add(record);

      final saved = await prefs.setString(_storageKey, jsonEncode(records));

      if (!saved) {
        throw StateError('Failed to save performance record');
      }

      revision.value++;
    });

    _queue = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return operation;
  }

  static Future<void> clear() {
    final operation = _queue.then((_) async {
      final prefs = await SharedPreferences.getInstance();

      await prefs.remove(_storageKey);

      revision.value++;
    });

    _queue = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return operation;
  }
}
