import csv
import hashlib
import json
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

from flask import Blueprint, request, jsonify, send_file

bench_bp = Blueprint("bench", __name__)

ROOT = Path(__file__).resolve().parent
DB_PATH = ROOT / "business_records.db"
REPORT_DIR = ROOT / "reports" / "server"
GENERATOR = ROOT / "generate_lab7_report.py"

bench_lock = threading.Lock()


def init_bench_table(conn):
    conn.execute("""
        CREATE TABLE IF NOT EXISTS bench_runs (
            id TEXT PRIMARY KEY,
            timestamp TEXT,
            kind TEXT,
            mode TEXT,
            engine TEXT,
            platform TEXT,
            device TEXT,
            cer REAL,
            rtf REAL,
            source_sha256 TEXT,
            payload TEXT
        )
    """)


def optional_float(value):
    return float(value) if value not in (None, "") else None


def local_request():
    return request.remote_addr in ("127.0.0.1", "::1")


@bench_bp.route("/api/bench/submit", methods=["POST"])
def submit_bench():

    if not local_request():
        return jsonify({
            "error": "Formal archive requires localhost"
        }), 403

    upload = request.files.get("file")

    if upload is None:
        return jsonify({
            "error": "CSV file required"
        }), 400

    raw = upload.read(512 * 1024 + 1)

    if not raw or len(raw) > 512 * 1024:
        return jsonify({
            "error": "Invalid CSV file size"
        }), 400

    source_hash = hashlib.sha256(raw).hexdigest()

    with bench_lock:

        with tempfile.TemporaryDirectory() as tmp:

            folder = Path(tmp)
            source = folder / "Lab7_Formal_Experiment_36.csv"
            output = folder / "reports"

            source.write_bytes(raw)

            result = subprocess.run(
                [
                    sys.executable,
                    str(GENERATOR),
                    "--input", str(source),
                    "--output", str(output)
                ],
                capture_output=True,
                timeout=30
            )

            if result.returncode != 0:
                print(result.stderr.decode(
                    "utf-8", errors="replace"
                ))

                return jsonify({
                    "error": "Formal CSV validation failed"
                }), 400

            csv_path = output / "compare_20261221.csv"

            with csv_path.open(
                encoding="utf-8-sig", newline=""
            ) as file:
                records = list(csv.DictReader(file))

            with sqlite3.connect(DB_PATH) as conn:

                init_bench_table(conn)

                for row in records:

                    previous = conn.execute(
                        "SELECT source_sha256 FROM bench_runs WHERE id=?",
                        (row["id"],)
                    ).fetchone()

                    if previous and previous[0] != source_hash:
                        conn.rollback()

                        return jsonify({
                            "error": "Existing formal record conflict"
                        }), 409

                    conn.execute("""
                        INSERT OR IGNORE INTO bench_runs (
                            id, timestamp, kind, mode, engine,
                            platform, device, cer, rtf,
                            source_sha256, payload
                        )
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, (
                        row["id"],
                        row["timestamp"],
                        row["type"],
                        row["mode"],
                        row["engine"],
                        row["platform"],
                        row["device"],
                        optional_float(row["cer"]),
                        optional_float(row["rtf"]),
                        source_hash,
                        json.dumps(row, ensure_ascii=False)
                    ))

            REPORT_DIR.mkdir(parents=True, exist_ok=True)

            for name in (
                "compare_20261221.csv",
                "compare_20261221.html"
            ):
                shutil.copy2(
                    output / name,
                    REPORT_DIR / name
                )

    return jsonify({
        "success": True,
        "records": len(records),
        "platform": "android",
        "source_sha256": source_hash,
        "report": "/api/bench/report"
    })


@bench_bp.route("/api/bench/report", methods=["GET"])
def bench_report():

    if not local_request():
        return jsonify({
            "error": "Formal archive requires localhost"
        }), 403

    files = {
        "html": "compare_20261221.html",
        "csv": "compare_20261221.csv"
    }

    requested = request.args.get("format")

    if requested is not None:

        if requested not in files:
            return jsonify({
                "error": "Unsupported report format"
            }), 400

        path = REPORT_DIR / files[requested]

        if not path.exists():
            return jsonify({
                "error": "Report not generated"
            }), 404

        return send_file(path)

    if not all(
        (REPORT_DIR / name).exists()
        for name in files.values()
    ):
        return jsonify({
            "error": "Report not generated"
        }), 404

    with sqlite3.connect(DB_PATH) as conn:

        init_bench_table(conn)

        count = conn.execute(
            "SELECT COUNT(*) FROM bench_runs"
        ).fetchone()[0]

    return jsonify({
        "success": True,
        "records": count,
        "html": "/api/bench/report?format=html",
        "csv": "/api/bench/report?format=csv"
    })