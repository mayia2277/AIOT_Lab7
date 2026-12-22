import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  static late SharedPreferences _prefs;

  static String get localTtsName =>
      Platform.isWindows ? 'Windows TTS' : 'Android TTS';

  static String get defaultServerAddress =>
      Platform.isAndroid ? 'http://10.0.2.2:5000' : 'http://127.0.0.1:5000';

  static String get serverAddress =>
      _prefs.getString('lab7_server_address') ?? defaultServerAddress;

  static String get apiBase => '$serverAddress/api';

  static String get ttsUrl {
    if (Platform.isAndroid && serverAddress == defaultServerAddress) {
      return 'http://127.0.0.1:5000/api/tts';
    }

    return '$apiBase/tts';
  }

  static bool get allowAudioUpload =>
      _prefs.getBool('lab7_allow_audio_upload') ?? true;

  static String get asrMode => !allowAudioUpload
      ? 'local'
      : (_prefs.getString('lab7_asr_mode') ?? 'local');

  static String get ttsMode => _prefs.getString('lab7_tts_mode') ?? 'local';

  static String get speechSpeed =>
      _prefs.getString('lab7_speech_speed') ?? 'normal';

  static double get localSpeechRate {
    switch (speechSpeed) {
      case 'slow':
        return 0.4;
      case 'fast':
        return 0.6;
      default:
        return 0.5;
    }
  }

  static double get playbackRate {
    switch (speechSpeed) {
      case 'slow':
        return 0.8;
      case 'fast':
        return 1.2;
      default:
        return 1.0;
    }
  }

  static Future<void> setAsrMode(String value) async {
    if (value == 'server' && !allowAudioUpload) {
      throw Exception('请先允许录音上传');
    }

    if (!await _prefs.setString('lab7_asr_mode', value)) {
      throw Exception('ASR 配置保存失败');
    }
  }

  static Future<void> setTtsMode(String value) async {
    if (!await _prefs.setString('lab7_tts_mode', value)) {
      throw Exception('TTS 配置保存失败');
    }
  }

  static Future<void> setSpeechSpeed(String value) async {
    if (!await _prefs.setString('lab7_speech_speed', value)) {
      throw Exception('语速配置保存失败');
    }
  }

  static Future<void> setAudioUpload(bool value) async {
    if (!await _prefs.setBool('lab7_allow_audio_upload', value)) {
      throw Exception('隐私配置保存失败');
    }
  }

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  static Future<void> setServerAddress(String value) async {
    final address = value.trim().replaceFirst(RegExp(r'/+$'), '');

    final uri = Uri.tryParse(address);

    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const FormatException('请输入完整服务器地址，例如 http://10.0.2.2:5000');
    }

    final saved = await _prefs.setString('lab7_server_address', address);

    if (!saved) {
      throw Exception('配置保存失败');
    }
  }

  static Future<void> resetServerAddress() async {
    final removed = await _prefs.remove('lab7_server_address');

    if (!removed) {
      throw Exception('恢复默认配置失败');
    }
  }
}
