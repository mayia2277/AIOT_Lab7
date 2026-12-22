import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

import 'app_settings.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _serverController;

  final List<String> _logs = [];

  String _status = '尚未检测';
  String _models = '';

  bool _checking = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();

    _serverController = TextEditingController(text: AppSettings.serverAddress);
  }

  void _addLog(String message) {
    final time = DateTime.now().toString().substring(11, 19);

    setState(() {
      _logs.insert(0, '$time  $message');

      if (_logs.length > 20) {
        _logs.removeLast();
      }
    });
  }

  Future<void> _saveAddress() async {
    setState(() => _saving = true);

    try {
      await AppSettings.setServerAddress(_serverController.text);

      if (!mounted) return;

      _serverController.text = AppSettings.serverAddress;

      setState(() {
        _status = '配置已保存，请检测连接';
        _models = '';
      });

      _addLog('服务器配置已保存');

      FocusScope.of(context).unfocus();
    } catch (e) {
      if (!mounted) return;

      _addLog('保存失败：$e');

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _resetAddress() async {
    setState(() => _saving = true);

    try {
      await AppSettings.resetServerAddress();

      if (!mounted) return;

      _serverController.text = AppSettings.serverAddress;

      setState(() {
        _status = '已恢复默认地址';
        _models = '';
      });

      _addLog('恢复默认服务器配置');
    } catch (e) {
      if (!mounted) return;

      _addLog('恢复失败：$e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _checkConnection() async {
    if (_checking) return;

    setState(() {
      _checking = true;
      _status = '正在检测连接...';
      _models = '';
    });

    final stopwatch = Stopwatch()..start();

    try {
      final response = await http
          .get(Uri.parse('${AppSettings.apiBase}/health'))
          .timeout(const Duration(seconds: 20));

      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;

      stopwatch.stop();

      if (!mounted) return;

      if (response.statusCode == 200 && data['status'] == 'ok') {
        final models = data['models'];

        setState(() {
          _status = '连接正常 | ${stopwatch.elapsedMilliseconds} ms';

          _models = models is List ? models.join('\n') : '';
        });

        _addLog('Flask 后端与 Lab6 模型服务连接正常');
      } else {
        setState(() {
          _status = '服务异常：${data['message'] ?? response.statusCode}';
        });

        _addLog(_status);
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _status = '连接失败：$e';
      });

      _addLog(_status);
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _saveVoicePreference(
    Future<void> Function() action,
    String message,
  ) async {
    setState(() => _saving = true);

    try {
      await action();

      if (!mounted) return;

      _addLog(message);
    } catch (e) {
      if (!mounted) return;

      _addLog('配置失败：$e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '系统设置',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            '服务器配置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _serverController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '服务器地址',
              prefixIcon: Icon(Icons.dns_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (_saving || _checking) ? null : _saveAddress,
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存配置'),
          ),
          OutlinedButton(
            onPressed: (_saving || _checking) ? null : _resetAddress,
            child: const Text('恢复默认地址'),
          ),
          const SizedBox(height: 8),
          Text(
            '当前使用：${AppSettings.serverAddress}',
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 24),
          const Text(
            '服务连接状态',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_status),
                  if (_models.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      '可用模型',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Text(_models),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: (_saving || _checking) ? null : _checkConnection,
                    icon: const Icon(Icons.wifi_tethering),
                    label: Text(_checking ? '检测中...' : '检测连接'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            '语音引擎配置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('默认 ASR 引擎'),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: AppSettings.asrMode,
                    items: [
                      const DropdownMenuItem(
                        value: 'local',
                        child: Text('端侧 Vosk'),
                      ),
                      DropdownMenuItem(
                        value: 'server',
                        enabled: AppSettings.allowAudioUpload,
                        child: const Text('服务器侧 Whisper'),
                      ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value == null) return;

                            _saveVoicePreference(
                              () => AppSettings.setAsrMode(value),
                              '默认 ASR 引擎已更新',
                            );
                          },
                  ),
                  const Divider(),
                  const Text('默认 TTS 引擎'),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: AppSettings.ttsMode,
                    items: const [
                      DropdownMenuItem(value: 'local', child: Text('端侧 TTS')),
                      DropdownMenuItem(
                        value: 'server',
                        child: Text('服务器侧 SAPI5'),
                      ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value == null) return;

                            _saveVoicePreference(
                              () => AppSettings.setTtsMode(value),
                              '默认 TTS 引擎已更新',
                            );
                          },
                  ),
                  const Divider(),
                  const Text('语音播放速度'),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: AppSettings.speechSpeed,
                    items: const [
                      DropdownMenuItem(value: 'slow', child: Text('慢速')),
                      DropdownMenuItem(value: 'normal', child: Text('正常')),
                      DropdownMenuItem(value: 'fast', child: Text('快速')),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value == null) return;

                            _saveVoicePreference(
                              () => AppSettings.setSpeechSpeed(value),
                              '语音播放速度已更新',
                            );
                          },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            '隐私设置',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Card(
            child: SwitchListTile(
              title: const Text('允许录音上传'),
              subtitle: const Text(
                '关闭后仅允许端侧语音识别。'
                '会议纪要、翻译等文本请求不受影响。',
              ),
              value: AppSettings.allowAudioUpload,
              onChanged: _saving
                  ? null
                  : (value) {
                      _saveVoicePreference(
                        () => AppSettings.setAudioUpload(value),
                        value ? '已允许录音上传' : '已禁止录音上传',
                      );
                    },
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            '系统日志',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _logs.isEmpty
                  ? const Text('暂无运行日志')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: _logs
                          .map(
                            (log) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(log),
                            ),
                          )
                          .toList(),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _serverController.dispose();
    super.dispose();
  }
}
