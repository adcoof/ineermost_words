#!/usr/bin/env python3
"""心语后台管理命令行（在服务器上直接操作同一个 SQLite 库）。

用法示例：
  python3 admin.py stats --days 7
  python3 admin.py announce "服务器维护通知" "今晚 23:00 起预计维护 30 分钟" --level maintenance --pinned
  python3 admin.py announcements --all
  python3 admin.py hide-announcement 1
  python3 admin.py seed-survey
  python3 admin.py surveys
  python3 admin.py survey-summary 1
  python3 admin.py survey-responses 1 --json
  python3 admin.py users
"""

from __future__ import annotations

import argparse
import csv
import json
import os
import sys

import app as backend

DEFAULT_DB = os.environ.get(
    "INNERMOSTWORDS_DB",
    os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "ineermostwords.db"),
)

DEFAULT_SURVEY = {
    "title": "心语用户意愿调查",
    "description": "我们正在评估心语后续的付费会员/订阅方案。问卷完全匿名，不涉及你的 API Key 和聊天内容，大约 1 分钟完成，感谢你的反馈。",
    "questions": [
        {
            "id": "willingness",
            "type": "single",
            "title": "如果心语推出付费会员/订阅，你的付费意愿是？",
            "options": ["愿意付费", "可能愿意（看价格和功能）", "不愿意（倾向继续用免费版）"],
            "required": True,
        },
        {
            "id": "price",
            "type": "single",
            "title": "你能接受的订阅价格区间（每月）？",
            "options": ["10 元以内", "10-20 元", "20-30 元", "30 元以上", "只接受一次性买断"],
            "required": True,
        },
        {
            "id": "features",
            "type": "multi",
            "title": "你最愿意为哪些功能付费？（可多选）",
            "options": [
                "云同步/多端同步",
                "角色卡/世界书云端分享",
                "高级语音/音色",
                "更多桌宠模型与动作",
                "AI 角色工坊增强",
                "优先体验新功能",
                "本地加密备份/导出增强",
            ],
            "required": True,
        },
        {
            "id": "model_pref",
            "type": "single",
            "title": "你更希望会员如何提供 AI 能力？",
            "options": [
                "只买功能，模型 API 继续自己填 Key",
                "会员包含一定 AI 额度（省去自己配 Key）",
                "都可以",
            ],
            "required": True,
        },
        {
            "id": "frequency",
            "type": "single",
            "title": "你目前使用心语的频率？",
            "options": ["每天都用", "每周几次", "偶尔用", "刚下载还没开始用"],
            "required": True,
        },
        {
            "id": "comment",
            "type": "text",
            "title": "你最希望心语优先改进什么？",
            "max_length": 500,
            "required": False,
        },
    ],
}


def db_path(args):
    return args.db or DEFAULT_DB


def output(obj):
    print(json.dumps(obj, ensure_ascii=False, indent=2))


def cmd_announce(args):
    backend.init_db(db_path(args))
    api = backend.Api(backend.AppState(db_path(args)))
    # 直接构造管理鉴权通过后的数据校验逻辑：复用 _clean_announcement
    data = {
        "title": args.title,
        "body": args.body,
        "level": args.level,
        "pinned": args.pinned,
        "platform": args.platform,
        "min_version": args.min_version,
        "max_version": args.max_version,
    }
    item = api._clean_announcement(data, partial=False)
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        cur = conn.execute(
            "INSERT INTO announcements (title, body, level, active, pinned, platform, "
            "min_version, max_version, start_at, end_at, created_at, updated_at) "
            "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (
                item["title"], item["body"], item["level"], item["active"], item["pinned"],
                item["platform"], item["min_version"], item["max_version"],
                item["start_at"], item["end_at"], backend.now_ts(), backend.now_ts(),
            ),
        )
        ann_id = cur.lastrowid
        row = conn.execute("SELECT * FROM announcements WHERE id = ?", (ann_id,)).fetchone()
    output(backend.row_to_announcement(row))


def cmd_announcements(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        sql = "SELECT * FROM announcements"
        if not args.all:
            sql += " WHERE active = 1"
        sql += " ORDER BY pinned DESC, created_at DESC, id DESC"
        rows = conn.execute(sql).fetchall()
    output([backend.row_to_announcement(r) for r in rows])


def cmd_hide_announcement(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        cur = conn.execute(
            "UPDATE announcements SET active = 0, updated_at = ? WHERE id = ?",
            (backend.now_ts(), args.id),
        )
        if cur.rowcount == 0:
            print("公告不存在", file=sys.stderr)
            sys.exit(1)
    output({"ok": True, "id": args.id, "active": False})


def cmd_delete_announcement(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        cur = conn.execute("DELETE FROM announcements WHERE id = ?", (args.id,))
        if cur.rowcount == 0:
            print("公告不存在", file=sys.stderr)
            sys.exit(1)
    output({"ok": True, "deleted": args.id})


def cmd_seed_survey(args):
    backend.init_db(db_path(args))
    questions = backend.validate_questions(DEFAULT_SURVEY["questions"])
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        existing = conn.execute(
            "SELECT id FROM surveys WHERE title = ? LIMIT 1", (DEFAULT_SURVEY["title"],)
        ).fetchone()
        if existing is not None and not args.force:
            output({"ok": True, "skipped": True, "survey_id": existing["id"], "reason": "默认问卷已存在"})
            return
        cur = conn.execute(
            "INSERT INTO surveys (title, description, questions_json, active, created_at, closes_at) "
            "VALUES (?, ?, ?, 1, ?, NULL)",
            (
                DEFAULT_SURVEY["title"],
                DEFAULT_SURVEY["description"],
                json.dumps(questions, ensure_ascii=False),
                backend.now_ts(),
            ),
        )
        survey_id = cur.lastrowid
        row = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
    output(backend.row_to_survey(row))


def cmd_surveys(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        rows = conn.execute("SELECT * FROM surveys ORDER BY id DESC").fetchall()
        counts = {
            r["survey_id"]: r["c"]
            for r in conn.execute(
                "SELECT survey_id, COUNT(*) AS c FROM survey_responses GROUP BY survey_id"
            ).fetchall()
        }
    result = []
    for row in rows:
        item = backend.row_to_survey(row)
        item["response_count"] = counts.get(row["id"], 0)
        result.append(item)
    output(result)


def cmd_survey_summary(args):
    api = backend.Api(backend.AppState(db_path(args)))
    output(api.admin_survey_summary(args.id))


def cmd_survey_responses(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        survey = conn.execute("SELECT * FROM surveys WHERE id = ?", (args.id,)).fetchone()
        if survey is None:
            print("问卷不存在", file=sys.stderr)
            sys.exit(1)
        rows = conn.execute(
            "SELECT * FROM survey_responses WHERE survey_id = ? ORDER BY id DESC", (args.id,)
        ).fetchall()
    responses = []
    for row in rows:
        try:
            answers = json.loads(row["answers_json"])
        except Exception:
            answers = {}
        responses.append({
            "id": row["id"],
            "user_id": row["user_id"],
            "install_id": row["install_id"],
            "answers": answers,
            "created_at": row["created_at"],
            "ip": row["ip"],
        })
    if args.json:
        output(responses)
        return
    if not responses:
        print("暂无回复")
        return
    questions = json.loads(survey["questions_json"])
    for resp in responses:
        print("--- #%d  user=%s install=%s  %s" % (
            resp["id"], resp["user_id"], resp["install_id"],
            backend.datetime.fromtimestamp(resp["created_at"], backend.CN_TZ).strftime("%Y-%m-%d %H:%M:%S"),
        ))
        for q in questions:
            val = resp["answers"].get(q["id"])
            if val is None:
                continue
            if isinstance(val, list):
                val = "、".join(val)
            print("  %s: %s" % (q["title"], val))


def cmd_export_responses(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        survey = conn.execute("SELECT * FROM surveys WHERE id = ?", (args.id,)).fetchone()
        if survey is None:
            print("问卷不存在", file=sys.stderr)
            sys.exit(1)
        rows = conn.execute(
            "SELECT * FROM survey_responses WHERE survey_id = ? ORDER BY id", (args.id,)
        ).fetchall()
    questions = json.loads(survey["questions_json"])
    with open(args.out, "w", encoding="utf-8-sig", newline="") as f:
        writer = csv.writer(f)
        header = ["id", "created_at", "user_id", "install_id", "ip"] + [q["id"] for q in questions]
        writer.writerow(header)
        for row in rows:
            try:
                answers = json.loads(row["answers_json"])
            except Exception:
                answers = {}
            values = []
            for q in questions:
                v = answers.get(q["id"], "")
                if isinstance(v, list):
                    v = "|".join(v)
                values.append(v)
            writer.writerow([
                row["id"],
                backend.datetime.fromtimestamp(row["created_at"], backend.CN_TZ).isoformat(),
                row["user_id"] or "",
                row["install_id"] or "",
                row["ip"] or "",
            ] + values)
    print("已导出 %d 条到 %s" % (len(rows), args.out))


def cmd_stats(args):
    api = backend.Api(backend.AppState(db_path(args)))
    output(api.admin_overview({"days": [str(args.days)]}))


def cmd_users(args):
    backend.init_db(db_path(args))
    with backend.ClosingConn(backend.connect(db_path(args))) as conn:
        total = conn.execute("SELECT COUNT(*) AS c FROM users").fetchone()["c"]
        rows = conn.execute(
            "SELECT * FROM users ORDER BY id DESC LIMIT ?", (args.limit,)
        ).fetchall()
    output({"total": total, "users": [backend.row_to_user(r) for r in rows]})


def build_parser():
    parser = argparse.ArgumentParser(description="心语后台管理")
    parser.add_argument("--db", help="SQLite 路径（默认 INNERMOSTWORDS_DB 或 ./data/ineermostwords.db）")
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("announce", help="发布公告")
    p.add_argument("title")
    p.add_argument("body")
    p.add_argument("--level", default="info", choices=["info", "important", "maintenance"])
    p.add_argument("--pinned", action="store_true")
    p.add_argument("--platform", choices=sorted(backend.PLATFORMS), default=None)
    p.add_argument("--min-version", default=None)
    p.add_argument("--max-version", default=None)
    p.set_defaults(func=cmd_announce)

    p = sub.add_parser("announcements", help="查看公告")
    p.add_argument("--all", action="store_true", help="包含已下线公告")
    p.set_defaults(func=cmd_announcements)

    p = sub.add_parser("hide-announcement", help="下线公告")
    p.add_argument("id", type=int)
    p.set_defaults(func=cmd_hide_announcement)

    p = sub.add_parser("delete-announcement", help="删除公告")
    p.add_argument("id", type=int)
    p.set_defaults(func=cmd_delete_announcement)

    p = sub.add_parser("seed-survey", help="创建默认的用户意愿调查（幂等）")
    p.add_argument("--force", action="store_true")
    p.set_defaults(func=cmd_seed_survey)

    p = sub.add_parser("surveys", help="问卷列表")
    p.set_defaults(func=cmd_surveys)

    p = sub.add_parser("survey-summary", help="问卷汇总统计")
    p.add_argument("id", type=int)
    p.set_defaults(func=cmd_survey_summary)

    p = sub.add_parser("survey-responses", help="查看问卷回复")
    p.add_argument("id", type=int)
    p.add_argument("--json", action="store_true")
    p.set_defaults(func=cmd_survey_responses)

    p = sub.add_parser("export-responses", help="导出问卷回复 CSV")
    p.add_argument("id", type=int)
    p.add_argument("out")
    p.set_defaults(func=cmd_export_responses)

    p = sub.add_parser("stats", help="使用统计概览")
    p.add_argument("--days", type=int, default=7)
    p.set_defaults(func=cmd_stats)

    p = sub.add_parser("users", help="用户列表")
    p.add_argument("--limit", type=int, default=50)
    p.set_defaults(func=cmd_users)
    return parser


def main():
    parser = build_parser()
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
