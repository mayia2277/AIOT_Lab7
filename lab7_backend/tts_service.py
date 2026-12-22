import os
import time
import tempfile
import threading
import wave

import pythoncom
import pyttsx3

from flask import Blueprint, request, jsonify, send_file
from io import BytesIO

tts_bp = Blueprint("tts", __name__)

tts_lock = threading.Lock()


@tts_bp.route("/api/tts", methods=["POST"])
def server_tts():

    total_start = time.perf_counter()

    data = request.get_json(silent=True) or {}

    text = (data.get("text") or "").strip()
    language = data.get("language", "zh")

    if not text:
        return jsonify({
            "success": False,
            "error": "No text provided"
        }), 400

    if len(text) > 2000:
        return jsonify({
            "success": False,
            "error": "Text is too long"
        }), 400

    if language not in ("zh", "en"):
        return jsonify({
            "success": False,
            "error": "Unsupported language"
        }), 400

    temp_path = None

    try:
        with tts_lock:
            pythoncom.CoInitialize()
            engine = None

            try:
                synthesis_start = time.perf_counter()

                engine = pyttsx3.init("sapi5")

                voices = engine.getProperty("voices")

                voice_name = (
                    "Huihui" if language == "zh"
                    else "Zira"
                )

                voice = next(
                    v for v in voices
                    if voice_name in v.name
                )

                engine.setProperty("voice", voice.id)
                engine.setProperty("rate", 180)
                engine.setProperty("volume", 1.0)

                fd, temp_path = tempfile.mkstemp(
                    suffix=".wav"
                )
                os.close(fd)
                os.remove(temp_path)

                engine.save_to_file(text, temp_path)
                engine.runAndWait()

                if not os.path.exists(temp_path):
                    raise RuntimeError(
                        "Audio file was not generated"
                    )

                with wave.open(temp_path, "rb") as wav:
                    if wav.getnframes() == 0:
                        raise RuntimeError(
                            "Generated audio is empty"
                        )

                    duration_ms = (
                        wav.getnframes()
                        / wav.getframerate()
                        * 1000
                    )

                synthesis_ms = (
                    time.perf_counter()
                    - synthesis_start
                ) * 1000

                with open(temp_path, "rb") as f:
                    audio_data = f.read()

            finally:
                if engine is not None:
                    engine.stop()
                    engine = None

                pythoncom.CoUninitialize()

        total_ms = (
            time.perf_counter() - total_start
        ) * 1000

        response = send_file(
            BytesIO(audio_data),
            mimetype="audio/wav",
            download_name="speech.wav"
        )

        response.headers["X-TTS-Engine"] = "SAPI5"
        response.headers["X-TTS-Mode"] = "server"
        response.headers["X-TTS-Synthesis-Ms"] = str(
            round(synthesis_ms, 2)
        )
        response.headers["X-TTS-Total-Ms"] = str(
            round(total_ms, 2)
        )
        response.headers["X-TTS-Duration-Ms"] = str(
            round(duration_ms, 2)
        )
        response.headers["X-TTS-Audio-Bytes"] = str(
            len(audio_data)
        )

        response.headers["X-TTS-Ms"] = str(
            round(synthesis_ms, 2)
        )

        response.headers["X-Audio-Ms"] = str(
            round(duration_ms, 2)
        )

        response.headers["X-RTF"] = str(
            round(synthesis_ms / duration_ms, 6)
        )

        response.headers["X-TTS-First-Ms"] = str(
            round(
                (time.perf_counter() - total_start) * 1000,
                2
            )
        )

        response.headers["X-TTS-First-Ms-Scope"] = (
            "full-buffer-response-ready"
        )

        return response

    except Exception as e:
        return jsonify({
            "success": False,
            "error": str(e)
        }), 500

    finally:
        if temp_path and os.path.exists(temp_path):
            os.remove(temp_path)

