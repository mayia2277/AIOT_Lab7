import 'dart:typed_data';

import 'app_settings.dart';
import 'settings_page.dart';
import 'life_record_page.dart';

import 'dart:io';

import 'performance_store.dart';
import 'performance_page.dart';
import 'meeting_history_page.dart';
import 'translation_page.dart';

import 'package:record/record.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:audioplayers/audioplayers.dart';

import 'dart:async';

import 'package:vosk_flutter/vosk_flutter.dart';

import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.init();
  runApp(const Lab7App());
}

class Lab7App extends StatelessWidget {
  const Lab7App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'AIOT Lab 7',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF287C70)),
        useMaterial3: true,
      ),
      home: const MainPage(),
    );
  }
}

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> {
  int currentIndex = 0;

  final GlobalKey<_MeetingPageState> _meetingKey =
      GlobalKey<_MeetingPageState>();

  late final List<Widget> pages = [
    MeetingPage(key: _meetingKey),
    TranslationPage(
      onSpeak: (text, language, mode) async {
        final state = _meetingKey.currentState;

        if (state != null) {
          await state._speak(text, language: language, mode: mode);
        }
      },
    ),
    const LifeRecordPage(),
    const PerformancePage(),
    const SettingsPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: currentIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          final meetingState = _meetingKey.currentState;

          if (index == 4 && meetingState?._voiceBusy == true) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('请先结束当前语音或业务处理')));
            return;
          }

          if (currentIndex == 4 && index != 4) {
            meetingState?._applyVoiceDefaults();
          }

          setState(() {
            currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.mic_none),
            selectedIcon: Icon(Icons.mic),
            label: '会议',
          ),
          NavigationDestination(icon: Icon(Icons.translate), label: '翻译'),
          NavigationDestination(
            icon: Icon(Icons.book_outlined),
            selectedIcon: Icon(Icons.book),
            label: '生活',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics),
            label: '对比',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}

// 会议记录页面

class MeetingPage extends StatefulWidget {
  const MeetingPage({super.key});

  @override
  State<MeetingPage> createState() => _MeetingPageState();
}

class _MeetingPageState extends State<MeetingPage> {
  final TextEditingController _controller = TextEditingController();

  final List<Map<String, String>> _messages = [
    {'role': 'assistant', 'content': '你好！我是小智助手，有什么问题可以问我。'},
  ];

  bool _loading = false;

  final _vosk = VoskFlutterPlugin.instance();
  Model? _voskModel;
  Recognizer? _recognizer;
  SpeechService? _speechService;
  StreamSubscription<String>? _partialSub;
  StreamSubscription<String>? _resultSub;

  bool _initializingVosk = false;
  String _recognizedText = '';
  String _partialText = '';
  bool _isListening = false;

  String _asrMode = AppSettings.asrMode;

  final AudioRecorder _serverRecorder = AudioRecorder();
  final Stopwatch _serverRecordingClock = Stopwatch();

  bool _serverRecording = false;
  bool _serverProcessing = false;

  String? _serverAudioPath;
  String _asrStatus = '';

  bool get _voiceBusy =>
      _isListening ||
      _initializingVosk ||
      _serverRecording ||
      _serverProcessing ||
      _isSpeaking ||
      _loading;

  void _applyVoiceDefaults() {
    if (!mounted || _voiceBusy) return;

    setState(() {
      _asrMode = AppSettings.asrMode;
      _ttsMode = AppSettings.ttsMode;
      _asrStatus = '';
      _ttsStatus = '';
    });
  }

  Future<void> _toggleServerRecording() async {
    if (_serverProcessing) {
      return;
    }

    if (_serverRecording) {
      await _stopServerRecording();
      return;
    }

    if (!AppSettings.allowAudioUpload) {
      setState(() {
        _asrMode = 'local';
        _asrStatus = '录音上传已禁用，请使用端侧 ASR';
      });
      return;
    }

    setState(() => _serverProcessing = true);

    try {
      await _tts.stop();

      if (!await _serverRecorder.hasPermission()) {
        throw Exception('没有麦克风权限');
      }

      final directory = Directory.systemTemp;

      _serverAudioPath =
          '${directory.path}/asr_${DateTime.now().millisecondsSinceEpoch}.wav';

      await _serverRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.wav,
          sampleRate: 16000,
          numChannels: 1,
        ),
        path: _serverAudioPath!,
      );

      _serverRecordingClock
        ..reset()
        ..start();

      if (!mounted) return;

      setState(() {
        _serverRecording = true;
        _asrStatus = '正在录音，再次点击结束';
        _controller.clear();
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _asrStatus = '录音失败：$e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _serverProcessing = false);
      }
    }
  }

  Future<void> _stopServerRecording() async {
    _serverRecordingClock.stop();
    final recordingMs = _serverRecordingClock.elapsedMilliseconds;

    setState(() {
      _serverRecording = false;
      _serverProcessing = true;
      _asrStatus = '正在上传并识别语音...';
    });

    final stopwatch = Stopwatch()..start();

    try {
      final audioPath = await _serverRecorder.stop();

      if (audioPath == null) {
        throw Exception('录音文件不存在');
      }

      _serverAudioPath = audioPath;

      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${AppSettings.apiBase}/asr'),
      );

      request.files.add(await http.MultipartFile.fromPath('audio', audioPath));

      if (!AppSettings.allowAudioUpload) {
        if (mounted) {
          setState(() {
            _asrStatus = '录音上传已禁用，已取消本次上传';
          });
        }
        return;
      }

      final streamedResponse = await request.send().timeout(
        const Duration(seconds: 120),
      );

      final response = await http.Response.fromStream(streamedResponse)
          .timeout(const Duration(seconds: 120));

      stopwatch.stop();

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(data['error'] ?? '语音识别失败');
      }

      final text = (data['text'] ?? '').toString().trim();

      if (text.isEmpty) {
        throw Exception('No speech recognized');
      }

      try {
        await PerformanceStore.add(
          type: 'ASR',
          mode: 'server',
          engine: 'Whisper small',
          text: text,
          inferenceMs: double.tryParse(data['inference_ms'].toString()),
          backendMs: double.tryParse(data['total_ms'].toString()),
          endToEndMs: stopwatch.elapsedMilliseconds,
          recordingMs: recordingMs,
          audioBytes: await File(audioPath).length(),
        );
      } catch (e) {
        debugPrint('Performance save failed: $e');
      }

      if (!mounted) return;

      setState(() {
        _controller.text = text;
        _controller.selection = TextSelection.collapsed(offset: text.length);

        _asrStatus =
            'Whisper | 推理 ${data['inference_ms']} ms | '
            '端到端 ${stopwatch.elapsedMilliseconds} ms';
      });
    } catch (e) {
      stopwatch.stop();

      try {
        await PerformanceStore.add(
          type: 'ASR',
          mode: 'server',
          engine: 'Whisper small',
          text: '',
          recordingMs: recordingMs,
          endToEndMs: stopwatch.elapsedMilliseconds,
          success: false,
          error: e.toString(),
        );
      } catch (saveError) {
        debugPrint('Performance save failed: $saveError');
      }

      if (mounted) {
        setState(() {
          _asrStatus = '服务器识别失败：$e';
        });
      }
    } finally {
      try {
        final path = _serverAudioPath;

        if (path != null) {
          final file = File(path);

          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (_) {}

      _serverAudioPath = null;

      if (mounted) {
        setState(() => _serverProcessing = false);
      }
    }
  }

  final FlutterTts _tts = FlutterTts();

  final AudioPlayer _serverTtsPlayer = AudioPlayer();

  StreamSubscription<void>? _ttsCompleteSub;
  StreamSubscription<PlayerState>? _ttsStateSub;

  final Stopwatch _ttsMetricClock = Stopwatch();
  int? _ttsStartupMs;
  int? _ttsCompleteMs;

  Map<String, dynamic>? _pendingServerTts;

  Future<void> _saveServerTts() async {
    final record = _pendingServerTts;
    _pendingServerTts = null;

    if (record == null || _ttsCompleteMs == null) {
      return;
    }

    try {
      await PerformanceStore.add(
        type: 'TTS',
        mode: 'server',
        engine: 'SAPI5',
        text: record['text'] as String,
        synthesisMs: record['synthesisMs'] as double?,
        backendMs: record['backendMs'] as double?,
        requestMs: record['requestMs'] as int?,
        startupMs: _ttsStartupMs,
        completeMs: _ttsCompleteMs,
        audioBytes: record['audioBytes'] as int?,
        success: true,
      );
    } catch (e) {
      debugPrint('Performance save failed: $e');
    }
  }

  void _markTtsStarted() {
    if (!mounted ||
        !_isSpeaking ||
        !_ttsMetricClock.isRunning ||
        _ttsStartupMs != null) {
      return;
    }

    setState(() {
      _ttsStartupMs = _ttsMetricClock.elapsedMilliseconds;
      _ttsStatus = '$_ttsStatus | 启动 $_ttsStartupMs ms';
    });
  }

  void _markTtsCompleted() {
    if (!mounted || !_isSpeaking || !_ttsMetricClock.isRunning) {
      return;
    }

    _ttsMetricClock.stop();

    setState(() {
      _ttsCompleteMs = _ttsMetricClock.elapsedMilliseconds;
      if (_ttsMode == 'local') {
        _ttsStatus =
            '${AppSettings.localTtsName} | 播放完成 | '
            '启动 ${_ttsStartupMs ?? "-"} ms | '
            '完整 $_ttsCompleteMs ms';
      } else {
        _ttsStatus = '$_ttsStatus | 完整 $_ttsCompleteMs ms | 播放完成';
      }
      _isSpeaking = false;
    });
  }

  @override
  void initState() {
    super.initState();

    _tts.setStartHandler(() {
      if (_ttsMode == 'local') {
        _markTtsStarted();
      }
    });

    _tts.setCompletionHandler(() {
      if (_ttsMode == 'local') {
        _markTtsCompleted();
      }
    });

    _ttsStateSub = _serverTtsPlayer.onPlayerStateChanged.listen((state) {
      if (_ttsMode == 'server' && state == PlayerState.playing) {
        _markTtsStarted();
      }
    });

    _ttsCompleteSub = _serverTtsPlayer.onPlayerComplete.listen((_) {
      if (mounted &&
          _ttsMode == 'server' &&
          _isSpeaking &&
          _ttsMetricClock.isRunning) {
        _markTtsCompleted();
        unawaited(_saveServerTts());
      }
    });
  }

  String _ttsMode = AppSettings.ttsMode;
  String _ttsStatus = '';

  int _ttsRequestId = 0;
  bool _isSpeaking = false;

  Future<void> _speak(
    String text, {
    String language = 'zh',
    String? mode,
  }) async {
    if (_isSpeaking) {
      _ttsRequestId++;
      _ttsMetricClock.stop();
      _pendingServerTts = null;

      await _tts.stop();
      await _serverTtsPlayer.stop();

      if (mounted) {
        setState(() {
          _isSpeaking = false;
          _ttsStatus = '已停止播放';
        });
      }
      return;
    }

    if (_serverRecording || _serverProcessing || _initializingVosk) {
      return;
    }

    if (_isListening) {
      await _stopVosk();
    }

    if (!mounted) return;

    final requestId = ++_ttsRequestId;
    if (mode != null && mode != _ttsMode) {
      setState(() => _ttsMode = mode);
    }

    final requestMode = _ttsMode;
    _pendingServerTts = null;

    _ttsMetricClock
      ..reset()
      ..start();

    _ttsStartupMs = null;
    _ttsCompleteMs = null;

    setState(() {
      _isSpeaking = true;
      _ttsStatus = '正在准备语音...';
    });

    final cleanText = text.replaceAll(RegExp(r'[#*`_]'), '');

    try {
      if (_ttsMode == 'server') {
        final stopwatch = Stopwatch()..start();

        final response = await http
            .post(
              Uri.parse(AppSettings.ttsUrl),
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'audio/wav',
                'Connection': 'close',
              },
              body: jsonEncode({'text': cleanText, 'language': language}),
            )
            .timeout(const Duration(seconds: 60));

        stopwatch.stop();

        if (!mounted || requestId != _ttsRequestId) {
          return;
        }

        if (response.statusCode != 200) {
          throw Exception('服务器 TTS 请求失败：${response.statusCode}');
        }

        final synthesisMs = response.headers['x-tts-synthesis-ms'] ?? '-';

        final totalMs = response.headers['x-tts-total-ms'] ?? '-';

        setState(() {
          _ttsStatus =
              'SAPI5 | 合成 $synthesisMs ms | '
              '后端 $totalMs ms | '
              '请求 ${stopwatch.elapsedMilliseconds} ms';
        });

        _pendingServerTts = {
          'text': cleanText,
          'synthesisMs': double.tryParse(synthesisMs),
          'backendMs': double.tryParse(totalMs),
          'requestMs': stopwatch.elapsedMilliseconds,
          'audioBytes': response.bodyBytes.length,
        };

        await _serverTtsPlayer.play(
          BytesSource(response.bodyBytes, mimeType: 'audio/wav'),
        );

        if (!mounted || requestId != _ttsRequestId) {
          await _serverTtsPlayer.stop();
          return;
        }

        await _serverTtsPlayer.setPlaybackRate(AppSettings.playbackRate);
      } else {
        if (const bool.fromEnvironment('LAB7_TEST_TTS_FAILURE')) {
          throw StateError('模拟端侧 TTS 引擎不可用');
        }

        await _tts.setLanguage(language == 'en' ? 'en-US' : 'zh-CN');
        await _tts.setSpeechRate(AppSettings.localSpeechRate);
        await _tts.setVolume(1.0);
        await _tts.setPitch(1.0);
        await _tts.awaitSpeakCompletion(true);

        if (!mounted || requestId != _ttsRequestId) {
          return;
        }

        final stopwatch = Stopwatch()..start();

        setState(() {
          _ttsStatus = '${AppSettings.localTtsName} | 正在播放';
        });

        final result = await _tts.speak(cleanText);

        if (mounted && requestId == _ttsRequestId) {
          if (result != 1) {
            throw Exception('${AppSettings.localTtsName} 未成功完成');
          }

          _markTtsCompleted();

          try {
            await PerformanceStore.add(
              type: 'TTS',
              mode: 'local',
              engine: AppSettings.localTtsName,
              text: cleanText,
              startupMs: _ttsStartupMs,
              completeMs: _ttsCompleteMs,
              success: true,
            );
          } catch (e) {
            debugPrint('Performance save failed: $e');
          }
        }

        stopwatch.stop();
      }
    } catch (e) {
      if (mounted && requestId == _ttsRequestId) {
        setState(() {
          _ttsMetricClock.stop();
          _ttsStatus = '语音播放失败：$e';
          _isSpeaking = false;
        });

        final record = _pendingServerTts;
        _pendingServerTts = null;

        try {
          await PerformanceStore.add(
            type: 'TTS',
            mode: requestMode,
            engine: requestMode == 'server'
                ? 'SAPI5'
                : AppSettings.localTtsName,
            text: cleanText,
            synthesisMs: record?['synthesisMs'] as double?,
            backendMs: record?['backendMs'] as double?,
            requestMs: record?['requestMs'] as int?,
            audioBytes: record?['audioBytes'] as int?,
            startupMs: _ttsStartupMs,
            success: false,
            error: e.toString(),
          );
        } catch (saveError) {
          debugPrint('Performance save failed: $saveError');
        }

        if (requestMode == 'local' && mounted && requestId == _ttsRequestId) {
          const notice = '端侧 TTS 不可用，已自动切换服务器侧 SAPI5，请重新点击播放';

          setState(() {
            _ttsMode = 'server';
            _isSpeaking = false;
            _ttsStatus = notice;
          });

          debugPrint('$notice: $e');

          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text(notice)));
        }
      }
    } finally {
      if (mounted && requestId == _ttsRequestId && _ttsMode == 'local') {
        setState(() => _isSpeaking = false);
      }
    }
  }

  void _updateRecognizedText() {
    if (!mounted) return;

    final text = _recognizedText + _partialText;

    setState(() {
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(offset: text.length);
    });
  }

  final Stopwatch _voskRecordingClock = Stopwatch();
  int? _voskFirstResultMs;
  bool _voskStopping = false;

  void _markVoskFirstResult(String text) {
    if (_voskRecordingClock.isRunning &&
        _voskFirstResultMs == null &&
        text.trim().isNotEmpty) {
      _voskFirstResultMs = _voskRecordingClock.elapsedMilliseconds;
    }
  }

  AudioRecorder? _windowsVoskRecorder;
  StreamSubscription<Uint8List>? _windowsVoskSubscription;

  Future<void> _windowsVoskQueue = Future<void>.value();
  Completer<void>? _windowsVoskDone;

  String? _windowsVoskError;
  bool _windowsVoskClosing = false;

  Future<bool> _startWindowsVosk() async {
    final recognizer = _recognizer;

    if (recognizer == null) {
      throw Exception('Windows Vosk 识别器尚未初始化');
    }

    final recorder = _windowsVoskRecorder ??= AudioRecorder();

    if (!await recorder.hasPermission()) {
      throw Exception('没有麦克风权限');
    }

    await recognizer.reset();

    _windowsVoskError = null;
    _windowsVoskClosing = false;
    _windowsVoskQueue = Future<void>.value();

    final done = Completer<void>();

    _windowsVoskDone = done;

    final stream = await recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );

    _voskRecordingClock
      ..reset()
      ..start();

    _windowsVoskSubscription = stream.listen(
      (bytes) {
        final chunk = Uint8List.fromList(bytes);

        _windowsVoskQueue = _windowsVoskQueue.then((_) async {
          if (_windowsVoskError != null || _windowsVoskClosing) {
            return;
          }

          try {
            final accepted = await recognizer.acceptWaveformBytes(chunk);

            final result = accepted
                ? await recognizer.getResult()
                : await recognizer.getPartialResult();

            final data = jsonDecode(result);

            if (accepted) {
              final text = (data['text'] ?? '').toString().replaceAll(' ', '');

              _recognizedText += text;
              _partialText = '';

              _markVoskFirstResult(text);
            } else {
              _partialText = (data['partial'] ?? '').toString().replaceAll(
                ' ',
                '',
              );

              _markVoskFirstResult(_partialText);
            }

            if (mounted && !_windowsVoskClosing) {
              _updateRecognizedText();
            }
          } catch (e) {
            _windowsVoskError = e.toString();
          }
        });
      },
      onError: (Object error) {
        _windowsVoskError = error.toString();
      },
      onDone: () {
        if (!done.isCompleted) {
          done.complete();
        }
      },
    );

    if (mounted) {
      setState(() {
        _asrStatus = 'Windows Vosk 正在离线识别...';
      });
    }

    return true;
  }

  Future<void> _stopWindowsVoskCapture() async {
    final subscription = _windowsVoskSubscription;

    if (subscription == null) return;

    try {
      await _windowsVoskRecorder?.stop();
    } finally {
      await _windowsVoskDone?.future.timeout(
        const Duration(seconds: 1),
        onTimeout: () {},
      );

      await subscription.cancel();

      _windowsVoskSubscription = null;
      _windowsVoskDone = null;

      await _windowsVoskQueue;
    }
  }

  Future<void> _finishWindowsVosk() async {
    await _stopWindowsVoskCapture();

    if (_windowsVoskError != null) {
      throw Exception(_windowsVoskError);
    }

    final rawResult = await _recognizer!.getFinalResult();

    final data = jsonDecode(rawResult);

    final text = (data['text'] ?? '').toString().replaceAll(' ', '');

    _recognizedText += text;
    _partialText = '';

    if (mounted && !_windowsVoskClosing) {
      _updateRecognizedText();
    }
  }

  Future<void> _initVosk() async {
    if (Platform.isWindows ? _recognizer != null : _speechService != null) {
      return;
    }

    final modelPath = await ModelLoader().loadFromAssets(
      'assets/models/vosk-model-small-cn-0.22.zip',
    );

    _voskModel = await _vosk.createModel(modelPath);

    _recognizer = await _vosk.createRecognizer(
      model: _voskModel!,
      sampleRate: 16000,
    );

    if (Platform.isWindows) return;

    _speechService = await _vosk.initSpeechService(_recognizer!);

    _partialSub = _speechService!.onPartial().listen((event) {
      if (!mounted) return;

      final data = jsonDecode(event);
      _partialText = (data['partial'] ?? '').toString().replaceAll(' ', '');

      _markVoskFirstResult(_partialText);

      _updateRecognizedText();
    });

    _resultSub = _speechService!.onResult().listen((event) {
      if (!mounted) return;

      final data = jsonDecode(event);
      final text = (data['text'] ?? '').toString().replaceAll(' ', '');

      if (text.isNotEmpty) {
        _markVoskFirstResult(text);
        _recognizedText += text;
      }

      _partialText = '';
      _updateRecognizedText();
    });
  }

  Future<void> _stopVosk() async {
    if (_voskStopping || !_isListening) return;

    _voskStopping = true;

    _voskRecordingClock.stop();

    final recordingMs = _voskRecordingClock.elapsedMilliseconds;

    final stopwatch = Stopwatch()..start();

    String? failure;

    try {
      if (Platform.isWindows) {
        await _finishWindowsVosk();
      } else {
        await _speechService?.stop();
      }
    } catch (e) {
      failure = e.toString();
    }

    stopwatch.stop();

    final text = (_recognizedText + _partialText).trim();

    final success = failure == null && text.isNotEmpty;

    try {
      await PerformanceStore.add(
        type: 'ASR',
        mode: 'local',
        engine: 'Vosk small-cn-0.22',
        text: text,
        recordingMs: recordingMs,
        startupMs: _voskFirstResultMs,
        endToEndMs: stopwatch.elapsedMilliseconds,
        success: success,
        error: failure ?? (text.isEmpty ? 'No speech recognized' : null),
      );
    } catch (e) {
      debugPrint('Performance save failed: $e');
    } finally {
      _voskStopping = false;
    }

    if (mounted) {
      setState(() {
        _isListening = false;

        _asrStatus = success
            ? 'Vosk | 录音 $recordingMs ms | '
                  '首次结果 ${_voskFirstResultMs ?? "-"} ms | '
                  '停止 ${stopwatch.elapsedMilliseconds} ms'
            : 'Vosk 识别失败：${failure ?? "未识别到语音"}';
      });
    }
  }

  Future<void> _toggleListening() async {
    if (_initializingVosk) return;

    if (_isListening) {
      await _stopVosk();
      return;
    }

    setState(() => _initializingVosk = true);

    try {
      if (const bool.fromEnvironment('LAB7_TEST_ASR_FAILURE')) {
        throw StateError('模拟 Vosk 引擎不可用');
      }

      await _tts.stop();

      if (Platform.isWindows ? _recognizer == null : _speechService == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('正在加载 Vosk 中文离线模型...')));
        }

        await _initVosk();
      }

      if (!mounted) return;

      _recognizedText = '';
      _partialText = '';
      _controller.clear();

      _voskFirstResultMs = null;
      _voskRecordingClock
        ..reset()
        ..start();

      final started = Platform.isWindows
          ? await _startWindowsVosk()
          : await _speechService!.start();

      if (started == false) {
        throw Exception('Vosk 无法启动录音');
      }

      if (mounted) {
        setState(() => _isListening = true);
      }
    } catch (e) {
      _voskRecordingClock.stop();

      if (mounted) {
        final canFallback = AppSettings.allowAudioUpload;

        final notice = canFallback
            ? 'Vosk 不可用，已自动切换服务器侧 Whisper，请重新录音'
            : 'Vosk 不可用，隐私设置禁止上传录音，无法回退';

        setState(() {
          _isListening = false;
          if (canFallback) {
            _asrMode = 'server';
          }
          _asrStatus = notice;
        });

        debugPrint('$notice: $e');

        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(notice)));
      }
    } finally {
      if (mounted) {
        setState(() => _initializingVosk = false);
      }
    }
  }

  Future<void> _disposeVosk() async {
    if (Platform.isWindows) {
      _windowsVoskClosing = true;

      try {
        await _stopWindowsVoskCapture();
      } catch (e) {
        debugPrint('Windows Vosk stop failed: $e');
      }

      try {
        await _windowsVoskRecorder?.dispose();
      } catch (e) {
        debugPrint('Windows recorder dispose failed: $e');
      }
    }
    await _partialSub?.cancel();
    await _resultSub?.cancel();
    await _speechService?.dispose();
    await _recognizer?.dispose();
    _voskModel?.dispose();
  }

  // Android 模拟器访问电脑本机 Flask 的地址
  static String get apiUrl => "${AppSettings.apiBase}/chat";

  Future<void> _generateMeetingSummary() async {
    final text = _controller.text.trim();

    if (_loading ||
        _isListening ||
        _initializingVosk ||
        _serverRecording ||
        _serverProcessing ||
        _isSpeaking) {
      return;
    }

    if (text.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先输入或录制会议内容')));
      return;
    }

    setState(() => _loading = true);

    try {
      final response = await http
          .post(
            Uri.parse(apiUrl).replace(path: '/api/meeting/summarize'),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({'text': text}),
          )
          .timeout(const Duration(seconds: 260));

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (response.statusCode != 200 || data['success'] != true) {
        throw Exception(data['error'] ?? '纪要生成失败');
      }

      String items(dynamic value) {
        if (value is! List || value.isEmpty) {
          return '暂无';
        }

        return value.map((item) => '• $item').join('\n');
      }

      final keywords = data['keywords'];
      final keywordText = keywords is List && keywords.isNotEmpty
          ? keywords.join('、')
          : '暂无';

      final summary = StringBuffer()
        ..writeln('会议纪要')
        ..writeln()
        ..writeln('【会议摘要】')
        ..writeln(data['summary'] ?? '')
        ..writeln()
        ..writeln('【会议决议】')
        ..writeln(items(data['decisions']))
        ..writeln()
        ..writeln('【待办事项】')
        ..writeln(items(data['todos']))
        ..writeln()
        ..writeln('【关键词】')
        ..writeln(keywordText);

      if (data['degraded'] == true) {
        summary.writeln('\n提示：模型输出已降级处理，请核对内容。');
      }

      if (!mounted) return;

      setState(() {
        _messages.add({'role': 'user', 'content': text});

        _messages.add({'role': 'assistant', 'content': summary.toString()});

        _controller.clear();
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('会议纪要已保存')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('纪要生成失败：$e')));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();

    if (text.isEmpty ||
        _loading ||
        _isListening ||
        _initializingVosk ||
        _serverRecording ||
        _serverProcessing) {
      return;
    }

    setState(() {
      _messages.add({'role': 'user', 'content': text});
      _loading = true;
    });

    _controller.clear();

    try {
      final response = await http
          .post(
            Uri.parse(apiUrl),
            headers: {'Content-Type': 'application/json; charset=UTF-8'},
            body: jsonEncode({'message': text, 'model': 'qwen3.5-9b'}),
          )
          .timeout(const Duration(seconds: 120));

      final data = jsonDecode(utf8.decode(response.bodyBytes));

      if (response.statusCode != 200) {
        throw Exception(data['error'] ?? '服务器请求失败');
      }

      final reply = data['reply']?.toString() ?? '未收到 AI 回复';

      if (!mounted) return;

      setState(() {
        _messages.add({'role': 'assistant', 'content': reply});
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _messages.add({'role': 'assistant', 'content': '请求失败：$e'});
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _ttsRequestId++;
    _ttsMetricClock.stop();
    unawaited(_ttsStateSub?.cancel());
    unawaited(_ttsCompleteSub?.cancel());
    unawaited(_serverTtsPlayer.dispose());
    _tts.stop();
    unawaited(_disposeVosk());
    unawaited(_serverRecorder.dispose());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '会议记录',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          TextButton.icon(
            onPressed:
                (_loading ||
                    _isListening ||
                    _serverRecording ||
                    _serverProcessing ||
                    _initializingVosk ||
                    _isSpeaking)
                ? null
                : _generateMeetingSummary,
            icon: const Icon(Icons.summarize_outlined),
            label: const Text('生成纪要'),
          ),
          IconButton(
            tooltip: '历史会议记录',
            icon: const Icon(Icons.history),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MeetingHistoryPage(apiUrl: Uri.parse(apiUrl)),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Column(
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment<String>(
                      value: 'local',
                      label: Text('端侧 ASR'),
                      icon: Icon(Icons.phone_android),
                    ),
                    ButtonSegment<String>(
                      value: 'server',
                      label: Text('服务器侧 ASR'),
                      icon: Icon(Icons.cloud_outlined),
                    ),
                  ],
                  selected: {_asrMode},
                  onSelectionChanged:
                      (_isListening ||
                          _initializingVosk ||
                          _serverRecording ||
                          _serverProcessing ||
                          _loading ||
                          _isSpeaking)
                      ? null
                      : (selection) {
                          setState(() {
                            _asrMode =
                                selection.first == 'server' &&
                                    !AppSettings.allowAudioUpload
                                ? 'local'
                                : selection.first;
                            _asrStatus = '';
                          });
                        },
                ),
                const SizedBox(height: 6),
                Text(
                  _asrMode == 'local' ? 'Vosk 中文离线识别' : 'Whisper small 服务器识别',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (_asrStatus.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _asrStatus,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment<String>(
                      value: 'local',
                      label: Text('端侧 TTS'),
                      icon: Icon(Icons.phone_android),
                    ),
                    ButtonSegment<String>(
                      value: 'server',
                      label: Text('服务器侧 TTS'),
                      icon: Icon(Icons.cloud_outlined),
                    ),
                  ],
                  selected: {_ttsMode},
                  onSelectionChanged:
                      (_isSpeaking ||
                          _isListening ||
                          _serverRecording ||
                          _serverProcessing ||
                          _initializingVosk ||
                          _loading)
                      ? null
                      : (selection) {
                          setState(() {
                            _ttsMode = selection.first;
                            _ttsStatus = '';
                          });
                        },
                ),
                const SizedBox(height: 6),
                Text(
                  _ttsMode == 'local'
                      ? '${AppSettings.localTtsName} 端侧语音合成'
                      : 'SAPI5 服务器语音合成',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (_ttsStatus.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _ttsStatus,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final message = _messages[index];
                final isUser = message['role'] == 'user';

                return Align(
                  alignment: isUser
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 8),
                    padding: const EdgeInsets.all(14),
                    constraints: const BoxConstraints(maxWidth: 300),
                    decoration: BoxDecoration(
                      color: isUser
                          ? const Color(0xFF287C70)
                          : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          message['content']!,
                          style: TextStyle(
                            fontSize: 15,
                            color: isUser ? Colors.white : Colors.black87,
                          ),
                        ),
                        if (!isUser)
                          IconButton(
                            onPressed:
                                (_serverRecording ||
                                    _serverProcessing ||
                                    _initializingVosk)
                                ? null
                                : () => _speak(message['content']!),
                            icon: Icon(
                              _isSpeaking
                                  ? Icons.stop_circle_outlined
                                  : Icons.volume_up_outlined,
                            ),
                            color: const Color(0xFF287C70),
                            tooltip: _isSpeaking ? '停止播放' : '朗读回复',
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          if (_loading)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('AI 正在思考中...', style: TextStyle(color: Colors.grey)),
            ),

          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: !_loading,
                    onSubmitted: (_) => _sendMessage(),
                    decoration: InputDecoration(
                      hintText: '输入会议内容或点击麦克风...',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: (_loading || _serverProcessing || _isSpeaking)
                      ? null
                      : (_asrMode == 'local'
                            ? _toggleListening
                            : _toggleServerRecording),
                  icon: Icon(
                    (_isListening || _serverRecording)
                        ? Icons.mic
                        : Icons.mic_none,
                  ),
                  color: (_isListening || _serverRecording)
                      ? Colors.red
                      : const Color(0xFF287C70),
                  tooltip: (_isListening || _serverRecording)
                      ? '停止识别'
                      : '开始语音识别',
                ),
                IconButton(
                  onPressed: _loading ? null : _sendMessage,
                  icon: const Icon(Icons.send),
                  color: const Color(0xFF287C70),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 中英翻译页面
// 生活记录页面

// ASR / TTS 性能测试页面
// 系统设置页面

// 通用功能页面
class FeaturePage extends StatelessWidget {
  final String title;
  final String subtitle;
  final String description;
  final IconData icon;

  const FeaturePage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 30),
            Icon(icon, size: 60, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 24),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Text(
              description,
              style: const TextStyle(fontSize: 15, color: Colors.grey),
            ),
            const SizedBox(height: 35),
            const Divider(),
            const SizedBox(height: 20),
            const Text(
              '功能模块',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            const Text('该模块即将进行功能开发。', style: TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}
