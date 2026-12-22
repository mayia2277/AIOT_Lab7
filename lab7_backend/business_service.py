import json
import re
import sqlite3
from pathlib import Path
from datetime import datetime

import requests
from flask import Blueprint, request, jsonify

DB_PATH = Path(__file__).with_name("business_records.db")

CATEGORIES = [
    "学习", "工作", "健康", "饮食",
    "出行", "社交", "购物", "其他"
]


def save_record(kind, data):
    with sqlite3.connect(DB_PATH) as conn:
        conn.execute("""
            CREATE TABLE IF NOT EXISTS records (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,
                created_at TEXT NOT NULL,
                payload TEXT NOT NULL
            )
        """)

        created_at = datetime.now().isoformat(
            timespec="seconds"
        )

        cursor = conn.execute(
            "INSERT INTO records "
            "(kind, created_at, payload) VALUES (?, ?, ?)",
            (
                kind,
                created_at,
                json.dumps(data, ensure_ascii=False)
            )
        )

        return {
            **data,
            "id": cursor.lastrowid,
            "created_at": created_at
        }


def load_records(kind):
    with sqlite3.connect(DB_PATH) as conn:
        conn.execute("""
            CREATE TABLE IF NOT EXISTS records (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,
                created_at TEXT NOT NULL,
                payload TEXT NOT NULL
            )
        """)

        rows = conn.execute(
            "SELECT id, created_at, payload FROM records "
            "WHERE kind = ? ORDER BY id DESC",
            (kind,)
        ).fetchall()

    return [
        {
            **json.loads(payload),
            "id": record_id,
            "created_at": created_at
        }
        for record_id, created_at, payload in rows
    ]


def extract_json(text):
    text = re.sub(
        r"<think>.*?</think>", "", text,
        flags=re.S
    ).strip()

    match = re.search(
        r"```(?:json)?\s*(.*?)```",
        text,
        flags=re.S
    )

    if match:
        text = match.group(1).strip()

    start = text.find("{")
    end = text.rfind("}")

    if start >= 0 and end >= start:
        text = text[start:end + 1]

    data = json.loads(text)

    if not isinstance(data, dict):
        raise ValueError("Expected JSON object")

    return data


def as_list(value):
    if isinstance(value, list):
        return [str(item) for item in value]

    if isinstance(value, str) and value.strip():
        return [value]

    return []


def register_business_routes(app, api_base, api_token):
    bp = Blueprint("business", __name__)

    def call_model(prompt):
        if not api_token:
            raise RuntimeError("API Token 未配置")

        response = requests.post(
            f"{api_base}/chat/completions",
            headers={
                "Authorization": f"Bearer {api_token}",
                "Content-Type": "application/json"
            },
            json={
                "model": "qwen3.5-9b",
                "messages": [
                    {
                        "role": "user",
                        "content": prompt
                    }
                ],
                "max_tokens": 1024,
                "stream": False
            },
            timeout=120
        )

        response.raise_for_status()

        return response.json()["choices"][0][
            "message"
        ]["content"]


    def structured_result(prompt):
        raw = call_model(prompt)

        try:
            return extract_json(raw), False, raw
        except (ValueError, TypeError):
            raw = call_model(
                prompt + "\n请严格只返回合法JSON对象。"
            )

            try:
                return extract_json(raw), False, raw
            except (ValueError, TypeError):
                return {}, True, raw


    def input_text():
        data = request.get_json(silent=True)

        if not isinstance(data, dict):
            return {}, ""

        text = data.get("text", "")

        if not isinstance(text, str):
            return data, ""

        return data, text.strip()


    def error_response(message, code=400):
        return jsonify({
            "success": False,
            "error": message,
            "code": code
        }), code


    @bp.route("/api/meeting/summarize", methods=["POST"])
    def meeting_summarize():
        _, text = input_text()

        if not text:
            return error_response("会议内容不能为空")

        prompt = (
            "你是会议纪要助手。根据以下会议内容生成纪要，"
            "不得编造事实。只输出合法JSON对象："
            '{"summary":"","decisions":[],'
            '"todos":[],"keywords":[]}'
            "\n会议内容：\n" + text
        )

        try:
            data, degraded, raw = structured_result(prompt)

            summary = str(data.get("summary") or "").strip()

            if not summary:
                degraded = True
                summary = raw.strip() or text

            result = {
                "text": text,
                "summary": summary,
                "decisions": as_list(data.get("decisions")),
                "todos": as_list(data.get("todos")),
                "keywords": as_list(data.get("keywords")),
                "degraded": degraded
            }

            return jsonify({
                "success": True,
                **save_record("meetings", result)
            })

        except Exception:
            app.logger.exception("Meeting request failed")
            return error_response("会议纪要生成失败", 502)


    @bp.route("/api/translate", methods=["POST"])
    def translate():
        params, text = input_text()

        if not text:
            return error_response("翻译内容不能为空")

        source = "zh" if re.search(
            r"[\u4e00-\u9fff]", text
        ) else "en"

        target = params.get("target") or (
            "en" if source == "zh" else "zh"
        )

        if target not in ("zh", "en"):
            return error_response("不支持的目标语言")

        language = "中文" if target == "zh" else "English"

        prompt = (
            f"将以下文本准确翻译为{language}。"
            '只返回JSON对象：{"translation":""}。'
            "\n原文：\n" + text
        )

        try:
            data, degraded, raw = structured_result(prompt)

            translation = str(
                data.get("translation") or ""
            ).strip()

            if not translation:
                degraded = True
                translation = raw.strip()

            if not translation:
                return error_response("模型未返回译文", 502)

            result = {
                "text": text,
                "source": source,
                "target": target,
                "translation": translation,
                "degraded": degraded
            }

            return jsonify({
                "success": True,
                **save_record("translations", result)
            })

        except Exception:
            app.logger.exception("Translation failed")
            return error_response("翻译失败", 502)


    @bp.route("/api/lifelog/parse", methods=["POST"])
    def lifelog_parse():
        _, text = input_text()

        if not text:
            return error_response("生活记录不能为空")

        prompt = (
            "你是生活记录助手，请将输入整理为结构化记录。"
            "不要虚构未提及的信息。"
            "分类只能从以下列表选择："
            + "、".join(CATEGORIES)
            + '。只返回JSON：'
            '{"title":"","category":"","tags":[],'
            '"mood":"","todos":[]}'
            "\n记录内容：\n" + text
        )

        try:
            data, degraded, _ = structured_result(prompt)

            category = data.get("category", "其他")

            if category not in CATEGORIES:
                category = "其他"

            result = {
                "text": text,
                "title": str(
                    data.get("title") or text[:30]
                ),
                "category": category,
                "tags": as_list(data.get("tags")),
                "mood": str(
                    data.get("mood") or "未记录"
                ),
                "todos": as_list(data.get("todos")),
                "degraded": degraded
            }

            return jsonify({
                "success": True,
                **save_record("lifelogs", result)
            })

        except Exception:
            app.logger.exception("Life log request failed")
            return error_response("生活记录整理失败", 502)


    @bp.route("/api/<kind>", methods=["GET"])
    def records_list(kind):
        if kind not in (
            "meetings", "translations", "lifelogs"
        ):
            return error_response("未知记录类型", 404)

        records = load_records(kind)

        q = request.args.get("q", "").strip().lower()
        category = request.args.get("category", "")

        if q:
            records = [
                item for item in records
                if q in json.dumps(
                    item, ensure_ascii=False
                ).lower()
            ]

        if category and kind == "lifelogs":
            records = [
                item for item in records
                if item.get("category") == category
            ]

        return jsonify({
            "success": True,
            "records": records,
            "count": len(records)
        })


    @bp.route("/api/<kind>/<int:record_id>",
              methods=["DELETE"])
    def records_delete(kind, record_id):
        if kind not in (
            "meetings", "translations", "lifelogs"
        ):
            return error_response("未知记录类型", 404)

        load_records(kind)

        with sqlite3.connect(DB_PATH) as conn:
            cursor = conn.execute(
                "DELETE FROM records WHERE id=? AND kind=?",
                (record_id, kind)
            )

            deleted = cursor.rowcount

        if not deleted:
            return error_response("记录不存在", 404)

        return jsonify({
            "success": True,
            "deleted": deleted
        })


    @bp.route("/api/lifelogs/stats", methods=["GET"])
    def lifelog_stats():
        records = load_records("lifelogs")
        stats = {}

        for item in records:
            category = item.get("category", "其他")
            stats[category] = stats.get(category, 0) + 1

        return jsonify({
            "success": True,
            "total": len(records),
            "categories": stats
        })


    app.register_blueprint(bp)