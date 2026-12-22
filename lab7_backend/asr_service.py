import os
import time
import tempfile
import threading
import whisper
import torch

from flask import Blueprint, request, jsonify

asr_bp = Blueprint("asr", __name__)

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"

_model = None
_model_lock = threading.Lock()


def get_model():
    global _model

    if _model is None:
        print(f"Loading Whisper small on {DEVICE}...")
        _model = whisper.load_model(
            "small",
            device=DEVICE
        )
        print("Whisper model ready.")

    return _model


@asr_bp.route("/api/asr", methods=["POST"])
def server_asr():

    start_time = time.perf_counter()

    if "audio" not in request.files:
        return jsonify({
            "success": False,
            "error": "No audio file provided"
        }), 400

    audio = request.files["audio"]

    suffix = os.path.splitext(audio.filename or "")[1]

    if suffix.lower() not in [
        ".wav", ".mp3", ".m4a",
        ".webm", ".ogg", ".aac"
    ]:
        return jsonify({
            "success": False,
            "error": "Unsupported audio format"
        }), 400

    temp_path = None

    try:
        with tempfile.NamedTemporaryFile(
            suffix=suffix,
            delete=False
        ) as temp_file:
            temp_path = temp_file.name

        audio.save(temp_path)

        if os.path.getsize(temp_path) == 0:
            return jsonify({
                "success": False,
                "error": "Empty audio file"
            }), 400

        if os.path.getsize(temp_path) > 10 * 1024 * 1024:
            return jsonify({
                "success": False,
                "error": "Audio file too large"
            }), 413

        with _model_lock:
            model = get_model()

            inference_start = time.perf_counter()

            audio_bytes = os.path.getsize(temp_path)
            waveform = whisper.load_audio(temp_path)

            audio_ms = round(
                len(waveform) / 16000 * 1000,
                2
            )

            if audio_ms <= 0:
                return jsonify({
                    "success": False,
                    "error": "Empty decoded audio",
                    "code": 400
                }), 400

            result = model.transcribe(
                waveform,
                language="zh",
                task="transcribe",
                fp16=(DEVICE == "cuda")
            )

            inference_ms = round(
                (time.perf_counter() - inference_start) * 1000,
                2
            )

        total_ms = round(
            (time.perf_counter() - start_time) * 1000,
            2
        )

        return jsonify({
            "success": True,
            "text": result["text"].strip(),
            "engine": "whisper-small",
            "mode": "server",
            "device": DEVICE,
            "language": "zh",
            "inference_ms": inference_ms,
            "total_ms": total_ms,
            "ms": inference_ms,
            "audio_ms": audio_ms,
            "rtf": round(inference_ms / audio_ms, 6),
            "bytes": audio_bytes,
            "audio_bytes": audio_bytes,
            "bytes_scope": "uploaded_audio_file"
        })

    except Exception as e:
        print(f"ASR error: {e}")

        return jsonify({
            "success": False,
            "error": "Speech recognition failed"
        }), 500

    finally:
        if temp_path and os.path.exists(temp_path):
            os.remove(temp_path)
