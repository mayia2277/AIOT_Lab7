
import os
import requests
from dotenv import load_dotenv

load_dotenv()

from flask import Flask, request, jsonify
from flask_cors import CORS

app = Flask(__name__)
CORS(app)

from asr_service import asr_bp
app.register_blueprint(asr_bp)

from tts_service import tts_bp
app.register_blueprint(tts_bp)

# Lab6 远程模型服务配置
API_BASE = os.getenv(
    "LAB6_API_BASE",
    "http://127.0.0.1:18765/v1"
)

API_TOKEN = os.getenv("LAB6_API_TOKEN")

# 支持的模型
AVAILABLE_MODELS = [
    "qwen3.5-9b",
    "qwen3-vl-2b-instruct"
]


import time as _health_time

_health_started = _health_time.monotonic()


@app.route("/api/health", methods=["GET"])
def health():
    """检查本地后端和远程模型服务"""

    if not API_TOKEN:
        return jsonify({
            "status": "error",
            "message": "API Token 未配置"
        }), 500

    try:
        response = requests.get(
            f"{API_BASE}/models",
            headers={
                "Authorization": f"Bearer {API_TOKEN}"
            },
            timeout=10
        )

        response.raise_for_status()

        return jsonify({
            "status": "ok",
            "flask": "running",
            "lab6": "connected",
            "protocol": "HTTP REST + WebSocket",
            "protocol_version": "lab7-flask-rest-v1",
            "app_port": 5000,
            "device_port": None,
            "uptime": round(
                _health_time.monotonic() - _health_started,
                2
            ),
            "engines": {
                "asr": "whisper-small",
                "tts": "SAPI5",
                "llm": "qwen3.5-9b"
            },
            "capabilities": {
                "asr_batch": True,
                "asr_streaming": True, "asr_streaming_mode": "buffered_segments",
                "tts_wav": True,
                "tts_streaming": False,
                "esp32": False
            },
            "models": [
                item["id"]
                for item in response.json().get("data", [])
            ]
        })

    except requests.RequestException as e:
        return jsonify({
            "status": "error",
            "lab6": "unreachable",
            "message": str(e)
        }), 502


@app.route("/api/chat", methods=["POST"])
def chat():
    """调用远程大模型进行文本对话"""

    if not API_TOKEN:
        return jsonify({
            "error": "API Token 未配置"
        }), 500

    data = request.get_json(silent=True) or {}

    user_message = (data.get("message") or "").strip()
    model = data.get("model", "qwen3.5-9b")

    if not user_message:
        return jsonify({
            "error": "请输入消息内容"
        }), 400

    if model not in AVAILABLE_MODELS:
        return jsonify({
            "error": "不支持的模型"
        }), 400

    try:
        response = requests.post(
            f"{API_BASE}/chat/completions",
            headers={
                "Authorization": f"Bearer {API_TOKEN}",
                "Content-Type": "application/json"
            },
            json={
                "model": model,
                "messages": [
                    {
                        "role": "user",
                        "content": user_message
                    }
                ],
                "max_tokens": 512,
                "stream": False
            },
            timeout=120
        )

        response.raise_for_status()

        result = response.json()

        answer = result["choices"][0]["message"]["content"]

        return jsonify({
            "success": True,
            "model": model,
            "reply": answer,
            "usage": result.get("usage", {})
        })

    except requests.RequestException as e:
        return jsonify({
            "error": "远程模型请求失败",
            "details": str(e)
        }), 502

    except (KeyError, IndexError, TypeError, ValueError):
        return jsonify({
            "error": "模型返回的数据格式异常"
        }), 502


from business_service import register_business_routes

register_business_routes(app, API_BASE, API_TOKEN)


from flask import request as _api_request


@app.after_request
def normalize_api_errors(response):
    if not _api_request.path.startswith("/api/"):
        return response

    status_code = response.status_code

    if 400 <= status_code < 600:
        payload = response.get_json(silent=True)

        if not isinstance(payload, dict):
            payload = {}

        payload["error"] = (
            payload.get("error")
            or payload.get("message")
            or response.status
        )

        payload["code"] = status_code
        payload["success"] = False

        response.set_data(app.json.dumps(payload))
        response.mimetype = "application/json"

    return response


from ws_asr_service import register_ws_routes

register_ws_routes(app)


@app.route("/api/device/say", methods=["POST"])
def device_say():

    data = _api_request.get_json(silent=True)

    if not isinstance(data, dict):
        return jsonify({
            "error": "JSON object required"
        }), 400

    text = data.get("text")

    if not isinstance(text, str) or not text.strip():
        return jsonify({
            "error": "No text provided"
        }), 400

    if len(text.strip()) > 2000:
        return jsonify({
            "error": "Text is too long"
        }), 400

    return jsonify({
        "success": True,
        "delivered": 0,
        "device_transport_available": False,
        "reason": "ESP32 transport is not configured"
    })


from bench_service import bench_bp

app.register_blueprint(bench_bp)


if __name__ == "__main__":
    print("================================")
    print("Lab7 Backend Starting...")
    print(f"Lab6 API: {API_BASE}")
    print("Local Server: http://0.0.0.0:5000")
    print("================================")

    app.run(
        host="0.0.0.0",
        port=5000,
        debug=False
    )
