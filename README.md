# Lab 7 — 跨平台 AI 语音助手

AIoT 智能体设计课程实验 7

## 1. 项目简介

本项目基于 Flutter 和 Flask 实现跨平台 AI 语音助手，
支持 Android 与 Windows，提供会议记录、智能翻译、
生活记录、语音性能对比和系统设置五个功能模块。

系统支持端侧与服务器侧 ASR、TTS 引擎切换，
并通过实验比较识别准确率、响应时延和音频传输开销。

## 2. 系统架构

Flutter APP (Android / Windows)
    |
    | HTTP REST
    v
Flask Backend (Port 5000)
    |
    +-- Whisper small: 服务端 ASR
    +-- SAPI5: 服务端 TTS
    +-- SQLite: 业务与实验数据
    +-- Lab6 API: Qwen 大语言模型

端侧语音能力：
- Vosk 中文离线语音识别
- Android TTS / Windows TTS
- 本地性能记录与配置存储

后端同时提供独立的 WebSocket ASR 接口。

## 3. 主要功能

| 模块 | 功能 |
|---|---|
| 会议记录 | 语音输入、文字输入、会议纪要、历史记录 |
| 智能翻译 | 文本翻译、语音播放、翻译历史 |
| 生活记录 | 自然语言记录、结构化解析、分类统计 |
| 性能对比 | ASR/TTS 时延统计、成功率、CSV 导出 |
| 系统设置 | 服务器地址、引擎切换、语速、隐私控制、日志 |

其他功能：
- 端侧语音引擎异常时的服务器侧回退
- 禁止录音上传时阻止 ASR 网络回退
- SharedPreferences 配置持久化
- SQLite 实验数据存储
- HTML 与 CSV 性能报告
- Android / Windows 平台初始化脚本

## 4. 项目结构

```text
AIOT_Lab7/
├── lab7_app/
│   ├── lib/
│   ├── assets/models/
│   ├── scripts/
│   ├── test/
│   ├── pubspec.yaml
│   └── pubspec.lock
├── lab7_backend/
│   ├── app.py
│   ├── asr_service.py
│   ├── tts_service.py
│   ├── business_service.py
│   ├── ws_asr_service.py
│   ├── bench_service.py
│   ├── generate_lab7_report.py
│   ├── test_websocket_asr.py
│   ├── requirements.txt
│   ├── .env.example
│   └── reports/
├── experiment_results/
│   └── Lab7_Formal_Experiment_36.csv
└── README.md
```

Android 和 Windows 平台工程可通过 bootstrap.ps1 初始化。

## 5. 实验环境

| 项目 | 环境 |
|---|---|
| Flutter | 3.50.3 |
| Dart | 3.14.3 |
| Python | 3.11.9 |
| Windows | Windows 11 |
| Android | Medium Phone Emulator, API 37, x86_64 |
| 端侧 ASR | Vosk small-cn-0.22 |
| 服务端 ASR | Whisper small |
| 端侧 TTS | Android TTS / Windows TTS |
| 服务端 TTS | SAPI5 |
| LLM | Qwen3.5-9B (Lab6 API) |
| 数据库 | SQLite |
| 通信协议 | HTTP REST + WebSocket |

运行前需要安装 Flutter SDK、Python、FFmpeg、
Android SDK，以及 Windows 桌面开发所需的 Visual Studio C++ 工具链、
Windows SDK 和 NuGet。

## 6. 后端启动

进入 lab7_backend 目录：

```powershell
cd lab7_backend

python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt

Copy-Item .env.example .env
```

编辑 .env，填写实际 Lab6 模型服务地址及 API Token。

LAB6_API_BASE 和 LAB6_API_TOKEN 必须配置为有效值。

确认 FFmpeg 已加入 PATH，并安装 Windows 中文和英文
SAPI5 语音组件，然后启动后端：

```powershell
.\.venv\Scripts\python.exe .\app.py
```

后端默认地址：

http://127.0.0.1:5000

检查服务：

```powershell
Invoke-RestMethod http://127.0.0.1:5000/api/health
```

requirements.txt 根据实际运行环境固定版本。
全新环境安装尚未独立验证，PyTorch 安装可能需要根据
机器的 CPU/GPU 环境调整。

## 7. Flutter APP 启动

在另一个终端进入 lab7_app：

```powershell
cd lab7_app

powershell -ExecutionPolicy Bypass -File .\scripts\bootstrap.ps1

flutter devices
```

bootstrap 脚本配置了 Flutter 中国镜像。
已有完整本地依赖缓存时，也可以使用 -Offline 参数。

Vosk 模型资源需要位于：

assets/models/vosk-model-small-cn-0.22.zip

模型来源：

https://alphacephei.com/vosk/models

### Android

启动 Android 模拟器，然后执行：

```powershell
adb reverse tcp:5000 tcp:5000
flutter run -d emulator-5554
```

如果模拟器设备编号不同，请使用 flutter devices 返回的实际编号。

APP 默认服务器地址：

http://10.0.2.2:5000

当前 Android 服务端 TTS 使用 localhost 端口转发。

### Windows

```powershell
flutter run -d windows
```

APP 默认服务器地址：

http://127.0.0.1:5000

Windows 编译需要 NuGet 位于 PATH，并根据 Flutter 提示启用
Windows 开发者模式。

如 Vosk Windows 原生库自动下载失败，可从以下官方发布地址
获取 0.3.45 版本：

https://github.com/alphacep/vosk-api/releases/tag/v0.3.45

将所需 DLL 放入 vosk_flutter Windows 插件的 libs 目录，
并确保 vosk_version.txt 内容为 0.3.45。

## 8. 后端接口

| 方法 | 路径 | 功能 |
|---|---|---|
| GET | /api/health | 服务状态及模型信息 |
| POST | /api/chat | 大模型对话 |
| POST | /api/asr | 音频文件识别 |
| POST | /api/tts | WAV 语音合成 |
| WS | /ws/asr | 分段缓冲语音识别 |
| POST | /api/meeting/summarize | 会议纪要 |
| POST | /api/translate | 翻译 |
| POST | /api/lifelog/parse | 生活记录解析 |
| GET | /api/meetings | 会议历史 |
| GET | /api/translations | 翻译历史 |
| GET | /api/lifelogs | 生活记录 |
| GET | /api/lifelogs/stats | 生活记录统计 |
| POST | /api/bench/submit | 正式实验 CSV 提交 |
| GET | /api/bench/report | 性能报告 |
| POST | /api/device/say | 设备接口占位 |

## 9. ASR / TTS 正式性能实验

测试日期：2026-12-21

测试平台：Android 模拟器

实验设计：
- 短、中、长三类语料
- 每类语料重复测试 3 次
- 端侧 ASR、服务器侧 ASR、端侧 TTS、服务器侧 TTS
- 共 36 条正式实验记录，每种模式 9 条

### ASR 停止录音后耗时（ms）

| 语料 | Vosk | Whisper |
|---|---:|---:|
| 短 | 188.7 | 5502.0 |
| 中 | 197.0 | 7598.3 |
| 长 | 232.7 | 20292.0 |

### ASR 字符错误率（CER）

| 语料 | Vosk | Whisper |
|---|---:|---:|
| 短 | 4.76% | 2.38% |
| 中 | 11.46% | 1.04% |
| 长 | 3.74% | 3.40% |
| 总体加权 CER | 5.56% | 2.78% |

### TTS 播放启动时延（ms）

| 语料 | Android TTS | SAPI5 |
|---|---:|---:|
| 短 | 396.7 | 494.3 |
| 中 | 367.0 | 602.3 |
| 长 | 447.0 | 627.7 |

正式实验执行成功率为 100%（36/36），
该指标不等同于语音识别准确率。

### 实验结论

本次实验中，端侧 Vosk 在停止录音后的响应速度方面表现更好，
服务器侧 Whisper 的总体字符错误率更低。

端侧 TTS 在三种语料长度下的播放启动时延均低于服务器侧 TTS。

端侧语音处理不需要上传或下载语音音频，
有利于降低语音传输开销及支持离线使用。

ASR 使用相同文本的独立录音，而非完全相同的音频文件，
因此结果仅代表本次实验条件下的对比。

## 10. 实验报告

原始实验数据：

experiment_results/Lab7_Formal_Experiment_36.csv

正式报告：

- lab7_backend/reports/compare_20261221.csv
- lab7_backend/reports/compare_20261221.html

启动 Flask 后，可从本机访问：

http://127.0.0.1:5000/api/bench/report?format=html

原始实验数据包含 36 条记录，已完成 SQLite 入库验证。

## 11. 实现范围与限制

- Android 与 Windows 已完成运行验证。
- Windows 补充测试与 Android 正式 36 条实验分开统计。
- WebSocket ASR 已通过独立 Python 客户端测试，
  采用分段缓冲识别，尚未接入 Flutter 录音流程。
- 服务端 TTS 返回完整 WAV，不属于流式音频合成。
- ESP32 仅预留接口，尚未实现实际设备通信。
- 离线测试验证的是端侧语音能力不依赖 Flask 后端，
  大模型业务仍需要服务器连接。
- Bootstrap 已在独立项目副本中验证，
  尚未在另一台全新计算机上完整复现。
- 本项目为课程实验，不用于生产环境部署。
- 真实 API Token、本地数据库、语音录音、虚拟环境和
  构建缓存不纳入公开代码仓库。

## 12. 仓库资源说明

本仓库不包含 Vosk 模型压缩包。
请在执行 bootstrap.ps1 前，从 Vosk 官方模型页面下载
vosk-model-small-cn-0.22.zip，放入 lab7_app/assets/models/。

独立 WebSocket ASR 测试脚本需要自行准备 test_asr.wav，
原始个人录音不随代码公开提交。
