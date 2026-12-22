import json
import subprocess

from websockets.sync.client import connect

pcm = subprocess.check_output([
    "ffmpeg",
    "-nostdin",
    "-v", "error",
    "-i", "test_asr.wav",
    "-f", "s16le",
    "-ar", "16000",
    "-ac", "1",
    "pipe:1"
])

print("PCM bytes:", len(pcm))
print("Audio duration ms:", len(pcm) / 32)

assert len(pcm) >= 96000, "Audio shorter than 3 seconds"

def receive(ws):
    data = json.loads(ws.recv(timeout=180))
    print(json.dumps(data, ensure_ascii=True))

    if data.get("type") == "error":
        raise RuntimeError(data)

    return data

with connect(
    "ws://127.0.0.1:5000/ws/asr",
    open_timeout=10
) as ws:

    ws.send(json.dumps({
        "type": "start",
        "sample_rate": 16000
    }))

    ready = receive(ws)
    assert ready["type"] == "ready"

    for i in range(0, 96000, 640):
        ws.send(pcm[i:i + 640])

    partial = receive(ws)
    assert partial["type"] == "partial"
    assert partial["text"]

    for i in range(96000, len(pcm), 640):
        ws.send(pcm[i:i + 640])

    ws.send(json.dumps({
        "type": "stop"
    }))

    final = receive(ws)

    while final["type"] == "partial":
        final = receive(ws)

    assert final["type"] == "final"
    assert final["success"]
    assert final["text"]

    for field in (
        "first_ms",
        "inference_ms",
        "total_ms",
        "audio_ms",
        "bytes",
        "rtf"
    ):
        assert field in final, f"Missing field: {field}"

    assert final["bytes"] == len(pcm)

print("B3 PASS: ready -> partial -> final")