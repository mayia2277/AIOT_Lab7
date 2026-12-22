import json
import time

import numpy as np

from flask_sock import Sock
from simple_websocket import ConnectionClosed

from asr_service import DEVICE, get_model, _model_lock


SAMPLE_RATE = 16000
BYTES_PER_SECOND = SAMPLE_RATE * 2
PARTIAL_BYTES = BYTES_PER_SECOND * 3
MAX_AUDIO_BYTES = BYTES_PER_SECOND * 60


def transcribe_pcm(pcm):
    waveform = (
        np.frombuffer(bytes(pcm), dtype="<i2")
        .astype(np.float32) / 32768.0
    )

    with _model_lock:
        model = get_model()
        started = time.perf_counter()

        result = model.transcribe(
            waveform,
            language="zh",
            task="transcribe",
            fp16=(DEVICE == "cuda")
        )

        inference_ms = round(
            (time.perf_counter() - started) * 1000,
            2
        )

    return result["text"].strip(), inference_ms


def register_ws_routes(app):
    sock = Sock(app)

    @sock.route("/ws/asr")
    def websocket_asr(ws):

        def send(data):
            ws.send(json.dumps(data, ensure_ascii=False))

        def error(message, code=400):
            send({
                "type": "error",
                "success": False,
                "error": message,
                "code": code
            })

        pcm = bytearray()
        running = False
        started = None
        first_ms = None
        segment_offset = 0
        partial_texts = []

        try:
            while True:

                message = ws.receive(timeout=60)

                if message is None:
                    error("WebSocket receive timeout", 408)
                    return

                if isinstance(message, bytes):

                    if not running:
                        error("Send start before audio")
                        continue

                    if len(message) == 0 or (
                        len(message) > 640
                        or len(message) % 2 != 0
                    ):
                        error("Invalid PCM frame")
                        return

                    if len(pcm) + len(message) > MAX_AUDIO_BYTES:
                        error("Audio exceeds 60 seconds", 413)
                        return

                    pcm.extend(message)

                    if (
                        len(pcm) - segment_offset
                        >= PARTIAL_BYTES
                    ):
                        segment_end = (
                            segment_offset + PARTIAL_BYTES
                        )

                        segment = pcm[
                            segment_offset:segment_end
                        ]

                        segment_offset = segment_end

                        text, inference_ms = transcribe_pcm(
                            segment
                        )

                        if text:
                            partial_texts.append(text)

                            if first_ms is None:
                                first_ms = round(
                                    (
                                        time.perf_counter()
                                        - started
                                    ) * 1000,
                                    2
                                )

                            send({
                                "type": "partial",
                                "text": "".join(partial_texts),
                                "first_ms": first_ms,
                                "inference_ms": inference_ms,
                                "provisional": True
                            })

                    continue

                try:
                    data = json.loads(message)
                except (ValueError, TypeError):
                    error("Invalid JSON message")
                    continue

                if not isinstance(data, dict):
                    error("JSON object required")
                    continue

                command = data.get("type")

                if command == "start":

                    if running:
                        error("Recognition already started")
                        continue

                    if data.get(
                        "sample_rate", 16000
                    ) != 16000:
                        error("Sample rate must be 16000")
                        continue

                    pcm.clear()
                    partial_texts.clear()
                    segment_offset = 0
                    first_ms = None
                    started = time.perf_counter()
                    running = True

                    send({
                        "type": "ready",
                        "engine": "whisper-small",
                        "sample_rate": 16000,
                        "format": "pcm_s16le",
                        "channels": 1,
                        "frame_bytes": 640,
                        "streaming_mode": "buffered_segments"
                    })

                elif command == "stop":

                    if not running or not pcm:
                        error("No audio received")
                        continue

                    stop_started = time.perf_counter()

                    text, inference_ms = transcribe_pcm(pcm)

                    audio_ms = round(
                        len(pcm) / BYTES_PER_SECOND * 1000,
                        2
                    )

                    total_ms = round(
                        (
                            time.perf_counter() - started
                        ) * 1000,
                        2
                    )

                    if first_ms is None and text:
                        first_ms = total_ms

                    send({
                        "type": "final",
                        "success": bool(text),
                        "engine": "whisper-small",
                        "mode": "server",
                        "text": text,
                        "first_ms": first_ms,
                        "inference_ms": inference_ms,
                        "ms": inference_ms,
                        "total_ms": total_ms,
                        "stop_ms": round(
                            (
                                time.perf_counter()
                                - stop_started
                            ) * 1000,
                            2
                        ),
                        "audio_ms": audio_ms,
                        "bytes": len(pcm),
                        "rtf": round(
                            inference_ms / audio_ms,
                            6
                        )
                    })

                    running = False
                    pcm.clear()

                else:
                    error("Unknown message type")

        except ConnectionClosed:
            return

        except Exception as exc:
            print(f"WebSocket ASR error: {exc}")

            try:
                error("WebSocket ASR failed", 500)
            except ConnectionClosed:
                pass