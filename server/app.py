#!/usr/bin/env python3
"""心语后台 API（零第三方依赖，Python 3.8+ / SQLite）。

职责边界（重要，v1.1 起）：
- 存账号（users / email_verification 表）、用户意愿问卷、公告、使用时长统计（含 IP），
  以及用户**主动上传**的云端角色卡（user_character_cards 表 + data/characters/ 立绘文件）。
- 用户系统对齐 youdazi：邮箱验证码注册、用户名密码登录（JWT Bearer 令牌，30 天）、
  找回密码、绑定邮箱、修改密码、个人资料。
- 云端角色卡接口全部要求登录（JWT）且只允许访问本人数据；不做自动上传，管理后台不提供
  查看角色卡内容入口（仅随账号删除级联清理）。
- 绝不接收、不存储用户的 API Key、对话内容、角色记忆、表情包、桌宠模型、设置等本地数据。
- 密码只存 PBKDF2 哈希。

环境变量：
  INNERMOSTWORDS_DB                 SQLite 数据库路径（默认 ./data/ineermostwords.db）
  INNERMOSTWORDS_HOST               监听地址（默认 127.0.0.1）
  INNERMOSTWORDS_PORT               监听端口（默认 8787）
  INNERMOSTWORDS_JWT_SECRET         JWT 签名密钥（HS512）
  INNERMOSTWORDS_JWT_EXPIRATION     令牌有效期秒数（默认 2592000，即 30 天）
  INNERMOSTWORDS_SMTP_HOST          发信 SMTP 主机（如 smtp.163.com）
  INNERMOSTWORDS_SMTP_PORT          SMTP 端口（默认 465）
  INNERMOSTWORDS_SMTP_USERNAME      SMTP 账号
  INNERMOSTWORDS_SMTP_PASSWORD      SMTP 授权码
  INNERMOSTWORDS_SMTP_FROM          发件人地址（默认同用户名）
"""

from __future__ import annotations

import base64
import concurrent.futures
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import smtplib
import sqlite3
import struct
import sys
import threading
import time
import urllib.request
from email.message import EmailMessage
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

API_VERSION = "1.1.0"
CN_TZ = timezone(timedelta(hours=8))

MAX_BODY_BYTES = 64 * 1024

# 云端角色卡（v1.1）：仅用户主动上传的角色卡/立绘，独立大小上限。
MAX_CHARACTER_BODY_BYTES = 4 * 1024 * 1024
CHARACTER_MAX_CARD_BYTES = 512 * 1024
CHARACTER_MAX_AVATAR_BYTES = 2 * 1024 * 1024
CHARACTER_MAX_CARDS = 50
CHARACTER_MAX_TOTAL_AVATAR_BYTES = 20 * 1024 * 1024
CARD_FORMATS = {"v1", "v2", "v3", "png"}
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
PBKDF2_ITERATIONS = 210_000
HEARTBEAT_MAX_GAP_SECONDS = 300
EMAIL_CODE_TTL_SECONDS = 300
EMAIL_CODE_INTERVAL_SECONDS = 60
DEFAULT_JWT_EXPIRATION_SECONDS = 30 * 24 * 60 * 60

USERNAME_RE = re.compile(r"^[A-Za-z0-9_\-一-龥]{2,24}$")
EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
INSTALL_ID_RE = re.compile(r"^[A-Za-z0-9_\-]{8,64}$")
SESSION_ID_RE = re.compile(r"^[A-Za-z0-9_\-]{8,64}$")
PLATFORMS = {"android", "ios", "windows", "macos", "linux", "web", "other"}
# 网页下载需登录后由后端返回真实地址（当前版本 v2.4.2）
DOWNLOAD_LINKS = {
    "github": "https://github.com/adcoof/ineermost_words/releases/download/v2.4.2/app-release.apk",
    "gitee": "https://gitee.com/phantexdream/ineermost_words/releases/download/v2.4.2/app-release.apk",
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  username TEXT NOT NULL UNIQUE COLLATE NOCASE,
  email TEXT UNIQUE COLLATE NOCASE,
  email_verified INTEGER NOT NULL DEFAULT 0,
  password_hash TEXT NOT NULL,
  nickname TEXT,
  avatar TEXT,
  gender INTEGER NOT NULL DEFAULT 0,
  age INTEGER NOT NULL DEFAULT 0,
  mbti_type TEXT,
  mbti_scores TEXT,
  role INTEGER NOT NULL DEFAULT 0,
  muted_until INTEGER,
  banned INTEGER NOT NULL DEFAULT 0,
  text_violation_count INTEGER NOT NULL DEFAULT 0,
  image_violation_count INTEGER NOT NULL DEFAULT 0,
  description TEXT NOT NULL DEFAULT '',
  ai_analysis TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER,
  created_at_estimated INTEGER NOT NULL DEFAULT 0,
  last_login_at INTEGER,
  status TEXT NOT NULL DEFAULT 'active'
);

CREATE TABLE IF NOT EXISTS email_verification (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL,
  code TEXT NOT NULL,
  expire_time INTEGER NOT NULL,
  used INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_email_verification_email ON email_verification(email);

CREATE TABLE IF NOT EXISTS usage_sessions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  install_id TEXT NOT NULL,
  session_id TEXT NOT NULL,
  user_id INTEGER,
  started_at INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL,
  ended_at INTEGER,
  duration_seconds INTEGER NOT NULL DEFAULT 0,
  ip TEXT,
  user_agent TEXT,
  app_version TEXT,
  platform TEXT,
  UNIQUE(install_id, session_id)
);
CREATE INDEX IF NOT EXISTS idx_usage_started ON usage_sessions(started_at);
CREATE INDEX IF NOT EXISTS idx_usage_last_seen ON usage_sessions(last_seen_at);
CREATE INDEX IF NOT EXISTS idx_usage_install ON usage_sessions(install_id);

CREATE TABLE IF NOT EXISTS surveys (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  questions_json TEXT NOT NULL,
  active INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  closes_at INTEGER
);

CREATE TABLE IF NOT EXISTS survey_responses (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  survey_id INTEGER NOT NULL,
  user_id INTEGER,
  install_id TEXT,
  answers_json TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  ip TEXT
);
CREATE INDEX IF NOT EXISTS idx_responses_survey ON survey_responses(survey_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_responses_survey_user
  ON survey_responses(survey_id, user_id) WHERE user_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_responses_survey_install
  ON survey_responses(survey_id, install_id) WHERE user_id IS NULL;

CREATE TABLE IF NOT EXISTS announcements (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  level TEXT NOT NULL DEFAULT 'info',
  active INTEGER NOT NULL DEFAULT 1,
  pinned INTEGER NOT NULL DEFAULT 0,
  platform TEXT,
  min_version TEXT,
  max_version TEXT,
  start_at INTEGER,
  end_at INTEGER,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_announcements_active ON announcements(active);

CREATE TABLE IF NOT EXISTS user_character_cards (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id INTEGER NOT NULL,
  name TEXT NOT NULL,
  format TEXT NOT NULL DEFAULT 'v3',
  card_json TEXT NOT NULL,
  avatar_file TEXT,
  avatar_sha256 TEXT,
  avatar_size INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_user_character_cards_user
  ON user_character_cards(user_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS ip_regions (
  ip TEXT PRIMARY KEY,
  province TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
"""


class ApiError(Exception):
    def __init__(self, status, code, message):
        super().__init__(message)
        self.status = status
        self.code = code
        self.message = message


class UserApiError(Exception):
    """用户系统业务异常（与 youdazi 一致：中文短句 + {code,message,data} 包装）。"""

    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


def now_ts():
    return int(time.time())


def _env_int(name, default):
    raw = os.environ.get(name, "")
    try:
        value = int(raw) if raw else default
    except ValueError:
        return default
    return value if value > 0 else default


def _safe_remove(path):
    if not path:
        return
    try:
        os.remove(path)
    except OSError:
        pass


# ---------- IP 归属地（管理后台统计用，带本地缓存） ----------

IP_LOOKUP_TIMEOUT_SECONDS = 6


def normalize_province_name(country, region, city):
    """把 ip-api 返回的国家/省/市归一成简短省份名；国外返回国家名。"""
    country = (country or "").strip()
    region = (region or "").strip()
    city = (city or "").strip()
    if country and country not in ("中国", "China", "中华人民共和国"):
        return country
    if region:
        for suffix in (
            "特别行政区",
            "壮族自治区",
            "回族自治区",
            "维吾尔自治区",
            "自治区",
            "省",
            "市",
        ):
            if region.endswith(suffix) and len(region) > len(suffix):
                region = region[: -len(suffix)]
                break
        return region
    if city:
        return city[:-1] if city.endswith("市") and len(city) > 1 else city
    return "未知"


def _lookup_ip_pconline(ip):
    """单个 IP 查询太平洋电脑网接口（国内快，GBK JSON）；失败返回 None。"""
    try:
        template = os.environ.get(
            "INNERMOSTWORDS_PCONLINE_IP_URL",
            "https://whois.pconline.com.cn/ipJson.jsp?ip=%s&json=true",
        )
        url = template % ip if "%s" in template else template
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=IP_LOOKUP_TIMEOUT_SECONDS) as resp:
            raw = resp.read().decode("gbk", errors="ignore").strip()
        start = raw.find("{")
        end = raw.rfind("}")
        if start < 0 or end <= start:
            return None
        data = json.loads(raw[start : end + 1])
        if not isinstance(data, dict):
            return None
        pro = str(data.get("pro") or "").strip()
        city = str(data.get("city") or "").strip()
        if pro:
            province = normalize_province_name("中国", pro, city)
            if province and province != "未知":
                return province
        addr = str(data.get("addr") or "").strip()
        if addr:
            return addr.split()[0]
    except Exception:
        return None
    return None


def lookup_ip_provinces(ips):
    """批量查询 IP 省份：优先 pconline（国内快），失败的回退 ip-api.com 批量接口。"""
    unique = [ip for ip in dict.fromkeys(ips) if ip]
    result = {}
    if not unique:
        return result
    try:
        workers = min(8, len(unique))
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            futures = {pool.submit(_lookup_ip_pconline, ip): ip for ip in unique}
            for future in concurrent.futures.as_completed(futures):
                ip = futures[future]
                try:
                    province = future.result()
                except Exception:
                    province = None
                if province and province != "未知":
                    result[ip] = province
    except Exception:
        pass
    missing = [ip for ip in unique if ip not in result]
    if not missing:
        return result
    endpoint = os.environ.get(
        "INNERMOSTWORDS_IP_LOOKUP_URL",
        "http://ip-api.com/batch?fields=query,country,regionName,city&lang=zh-CN",
    )
    for i in range(0, len(missing), 100):
        chunk = missing[i : i + 100]
        try:
            req = urllib.request.Request(
                endpoint,
                data=json.dumps(chunk).encode("utf-8"),
                headers={
                    "Content-Type": "application/json",
                    "User-Agent": "ineermostwords-api/" + API_VERSION,
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=IP_LOOKUP_TIMEOUT_SECONDS) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            if isinstance(data, list):
                for item in data:
                    if not isinstance(item, dict):
                        continue
                    query = item.get("query")
                    if not query:
                        continue
                    province = normalize_province_name(
                        item.get("country"), item.get("regionName"), item.get("city")
                    )
                    if province and province != "未知":
                        result[query] = province
        except Exception:
            continue
    return result


class ClosingConn:
    """sqlite3 的连接上下文管理器：退出时按异常决定提交/回滚，并始终关闭连接。"""

    def __init__(self, conn):
        self._conn = conn

    def __enter__(self):
        return self._conn

    def __exit__(self, exc_type, exc, tb):
        try:
            if exc_type is None:
                self._conn.commit()
            else:
                self._conn.rollback()
        finally:
            self._conn.close()
        return False


def connect(db_path):
    conn = sqlite3.connect(db_path, timeout=10)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA busy_timeout=5000")
    return conn


def init_db(db_path):
    parent = os.path.dirname(os.path.abspath(db_path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    conn = connect(db_path)
    try:
        conn.executescript(SCHEMA)
        # 早期版本存过登录令牌会话表，现改用 JWT，清理掉
        conn.execute("DROP TABLE IF EXISTS sessions")
        _ensure_user_columns(conn)
        conn.commit()
    finally:
        conn.close()


USER_COLUMN_MIGRATIONS = [
    ("email_verified", "INTEGER NOT NULL DEFAULT 0"),
    ("nickname", "TEXT"),
    ("avatar", "TEXT"),
    ("gender", "INTEGER NOT NULL DEFAULT 0"),
    ("age", "INTEGER NOT NULL DEFAULT 0"),
    ("mbti_type", "TEXT"),
    ("mbti_scores", "TEXT"),
    ("role", "INTEGER NOT NULL DEFAULT 0"),
    ("muted_until", "INTEGER"),
    ("banned", "INTEGER NOT NULL DEFAULT 0"),
    ("text_violation_count", "INTEGER NOT NULL DEFAULT 0"),
    ("image_violation_count", "INTEGER NOT NULL DEFAULT 0"),
    ("description", "TEXT NOT NULL DEFAULT ''"),
    ("ai_analysis", "TEXT"),
    ("updated_at", "INTEGER"),
    ("created_at_estimated", "INTEGER NOT NULL DEFAULT 0"),
]


def _ensure_user_columns(conn):
    """兼容旧库：给已存在的 users 表补齐 youdazi 对齐后的字段。"""
    cols = {row["name"] for row in conn.execute("PRAGMA table_info(users)").fetchall()}
    for name, ddl in USER_COLUMN_MIGRATIONS:
        if name not in cols:
            conn.execute("ALTER TABLE users ADD COLUMN %s %s" % (name, ddl))
    conn.execute("UPDATE users SET nickname = username WHERE nickname IS NULL OR nickname = ''")


# ---------- 密码与令牌 ----------

def hash_password(password: str) -> str:
    salt = secrets.token_bytes(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, PBKDF2_ITERATIONS)
    return "pbkdf2_sha256${}${}${}".format(
        PBKDF2_ITERATIONS,
        base64.b64encode(salt).decode("ascii"),
        base64.b64encode(dk).decode("ascii"),
    )


def verify_password(password: str, stored: str) -> bool:
    try:
        algo, iters, salt_b64, dk_b64 = stored.split("$", 3)
        if algo != "pbkdf2_sha256":
            return False
        salt = base64.b64decode(salt_b64)
        expected = base64.b64decode(dk_b64)
        actual = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, int(iters))
        return hmac.compare_digest(actual, expected)
    except Exception:
        return False


# ---------- JWT（HS512，无第三方依赖，与 youdazi JwtUtil 对齐） ----------

def _b64url_encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64url_decode(text: str) -> bytes:
    padded = text + "=" * (-len(text) % 4)
    return base64.urlsafe_b64decode(padded.encode("ascii"))


def jwt_encode(payload: dict, secret: str) -> str:
    header = _b64url_encode(json.dumps({"alg": "HS512", "typ": "JWT"}, separators=(",", ":")).encode("utf-8"))
    body = _b64url_encode(json.dumps(payload, separators=(",", ":")).encode("utf-8"))
    signing_input = (header + "." + body).encode("ascii")
    signature = hmac.new(secret.encode("utf-8"), signing_input, hashlib.sha512).digest()
    return header + "." + body + "." + _b64url_encode(signature)


def jwt_decode(token: str, secret: str) -> dict:
    if not token or token.count(".") != 2:
        raise ValueError("invalid token")
    header_b64, body_b64, sig_b64 = token.split(".")
    signing_input = (header_b64 + "." + body_b64).encode("ascii")
    expected = hmac.new(secret.encode("utf-8"), signing_input, hashlib.sha512).digest()
    try:
        actual = _b64url_decode(sig_b64)
        header = json.loads(_b64url_decode(header_b64).decode("utf-8"))
        payload = json.loads(_b64url_decode(body_b64).decode("utf-8"))
    except Exception:
        raise ValueError("invalid token")
    if header.get("alg") != "HS512" or not hmac.compare_digest(actual, expected):
        raise ValueError("invalid signature")
    exp = payload.get("exp")
    if not isinstance(exp, (int, float)) or exp < time.time():
        raise ValueError("token expired")
    return payload


def generate_token(user_id, username, role, secret, expiration):
    now = int(time.time())
    return jwt_encode({
        "sub": str(user_id),
        "username": username,
        "role": int(role or 0),
        "iat": now,
        "exp": now + expiration,
    }, secret)


# ---------- 邮箱验证码发送 ----------

def send_verification_email(email, code):
    """通过 SMTP 发送 6 位邮箱验证码（沿用 youdazi 的 163 SMTP 模式）。"""
    host = os.environ.get("INNERMOSTWORDS_SMTP_HOST", "").strip()
    port = int(os.environ.get("INNERMOSTWORDS_SMTP_PORT", "465") or "465")
    username = os.environ.get("INNERMOSTWORDS_SMTP_USERNAME", "").strip()
    password = os.environ.get("INNERMOSTWORDS_SMTP_PASSWORD", "")
    from_addr = os.environ.get("INNERMOSTWORDS_SMTP_FROM", "").strip() or username
    if not host or not username or not password or not from_addr:
        raise RuntimeError("邮件服务未配置")
    msg = EmailMessage()
    msg["Subject"] = "心语 - 邮箱验证码"
    msg["From"] = from_addr
    msg["To"] = email
    msg.set_content("您的验证码是：%s\n验证码 5 分钟内有效，请勿泄露给他人。" % code)
    if port == 465:
        client = smtplib.SMTP_SSL(host, port, timeout=15)
    else:
        client = smtplib.SMTP(host, port, timeout=15)
    with client as smtp:
        if port != 465:
            smtp.starttls()
        smtp.login(username, password)
        smtp.send_message(msg)


def mask_email(email):
    if not email or "@" not in email:
        return ""
    name, domain = email.split("@", 1)
    if len(name) <= 2:
        return name[0] + "*@" + domain
    return name[:2] + "***@" + domain


# ---------- 校验 ----------

def require_str(data, key, *, min_len=1, max_len=200, allow_empty=False):
    value = data.get(key)
    if value is None:
        if allow_empty:
            return ""
        raise ApiError(400, "invalid_field", f"缺少字段 {key}")
    if not isinstance(value, str):
        raise ApiError(400, "invalid_field", f"字段 {key} 必须是字符串")
    value = value.strip()
    if not allow_empty and not value:
        raise ApiError(400, "invalid_field", f"字段 {key} 不能为空")
    if len(value) < min_len or len(value) > max_len:
        raise ApiError(400, "invalid_field", f"字段 {key} 长度需在 {min_len}-{max_len} 之间")
    return value


def validate_username(username):
    if not USERNAME_RE.match(username):
        raise ApiError(400, "invalid_username", "用户名需为 2-24 位字母、数字、下划线、连字符或中文")
    return username


def validate_password(password):
    if not isinstance(password, str):
        raise ApiError(400, "invalid_password", "密码必须是字符串")
    if len(password) < 6 or len(password) > 32:
        raise ApiError(400, "invalid_password", "密码长度需为 6-32 位")
    return password


def validate_questions(questions):
    if not isinstance(questions, list) or not questions or len(questions) > 30:
        raise ApiError(400, "invalid_questions", "questions 需为 1-30 题的非空数组")
    seen = set()
    cleaned = []
    for i, q in enumerate(questions):
        if not isinstance(q, dict):
            raise ApiError(400, "invalid_questions", f"第 {i + 1} 题格式错误")
        qid = q.get("id")
        if not isinstance(qid, str) or not re.match(r"^[A-Za-z0-9_\-]{1,40}$", qid):
            raise ApiError(400, "invalid_questions", f"第 {i + 1} 题缺少合法 id")
        if qid in seen:
            raise ApiError(400, "invalid_questions", f"题目 id 重复: {qid}")
        seen.add(qid)
        qtype = q.get("type")
        if qtype not in ("single", "multi", "text", "rating"):
            raise ApiError(400, "invalid_questions", f"题目 {qid} 的 type 不支持")
        title = q.get("title")
        if not isinstance(title, str) or not title.strip() or len(title) > 200:
            raise ApiError(400, "invalid_questions", f"题目 {qid} 的 title 不合法")
        item = {
            "id": qid,
            "type": qtype,
            "title": title.strip(),
            "required": bool(q.get("required", False)),
        }
        if qtype in ("single", "multi"):
            options = q.get("options")
            if (not isinstance(options, list) or not options or len(options) > 20
                    or not all(isinstance(o, str) and o.strip() and len(o) <= 100 for o in options)):
                raise ApiError(400, "invalid_questions", f"题目 {qid} 需要 1-20 个合法选项")
            item["options"] = [o.strip() for o in options]
        if qtype == "text":
            max_length = q.get("max_length", 500)
            if not isinstance(max_length, int) or not (1 <= max_length <= 2000):
                raise ApiError(400, "invalid_questions", f"题目 {qid} 的 max_length 需在 1-2000")
            item["max_length"] = max_length
        if qtype == "rating":
            lo = q.get("min", 1)
            hi = q.get("max", 5)
            if not isinstance(lo, int) or not isinstance(hi, int) or not (1 <= lo < hi <= 10):
                raise ApiError(400, "invalid_questions", f"题目 {qid} 的评分范围不合法")
            item["min"] = lo
            item["max"] = hi
        cleaned.append(item)
    return cleaned


def validate_answers(questions, answers):
    if not isinstance(answers, dict):
        raise ApiError(400, "invalid_answers", "answers 必须是对象")
    allowed_ids = {q["id"] for q in questions}
    unknown = set(answers.keys()) - allowed_ids
    if unknown:
        raise ApiError(400, "invalid_answers", "包含未知题目: " + ", ".join(sorted(unknown)))
    cleaned = {}
    for q in questions:
        qid = q["id"]
        present = qid in answers and answers[qid] not in (None, "", [])
        if not present:
            if q.get("required"):
                raise ApiError(400, "invalid_answers", f"题目 {qid} 为必答")
            continue
        value = answers[qid]
        qtype = q["type"]
        if qtype == "single":
            if not isinstance(value, str) or value not in q["options"]:
                raise ApiError(400, "invalid_answers", f"题目 {qid} 选项不合法")
            cleaned[qid] = value
        elif qtype == "multi":
            if not isinstance(value, list) or not value:
                raise ApiError(400, "invalid_answers", f"题目 {qid} 需为选项数组")
            deduped = []
            for v in value:
                if not isinstance(v, str) or v not in q["options"]:
                    raise ApiError(400, "invalid_answers", f"题目 {qid} 选项不合法")
                if v not in deduped:
                    deduped.append(v)
            cleaned[qid] = deduped
        elif qtype == "text":
            if not isinstance(value, str):
                raise ApiError(400, "invalid_answers", f"题目 {qid} 需为文本")
            value = value.strip()
            if len(value) > q["max_length"]:
                raise ApiError(400, "invalid_answers", f"题目 {qid} 超出字数上限")
            cleaned[qid] = value
        elif qtype == "rating":
            if isinstance(value, bool) or not isinstance(value, int):
                raise ApiError(400, "invalid_answers", f"题目 {qid} 需为整数评分")
            if not (q["min"] <= value <= q["max"]):
                raise ApiError(400, "invalid_answers", f"题目 {qid} 评分超出范围")
            cleaned[qid] = value
    return cleaned


def parse_version(v):
    """把 '2.2.1' / '2.2.1+17' 解析成可比较元组；失败返回 None。"""
    if not isinstance(v, str):
        return None
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)", v.strip())
    if not m:
        return None
    return tuple(int(x) for x in m.groups())


def version_in_range(version, min_version, max_version):
    """未指定版本时不过滤；指定了版本但无法解析时视为不匹配，避免误推。"""
    if not min_version and not max_version:
        return True
    parsed = parse_version(version)
    if parsed is None:
        return False
    if min_version:
        lo = parse_version(min_version)
        if lo is None or parsed < lo:
            return False
    if max_version:
        hi = parse_version(max_version)
        if hi is None or parsed > hi:
            return False
    return True


# ---------- 限流（内存） ----------

class RateLimiter:
    def __init__(self):
        self._lock = threading.Lock()
        self._hits = {}

    def allow(self, key, limit, window_seconds):
        now = time.time()
        with self._lock:
            bucket = self._hits.setdefault(key, [])
            cutoff = now - window_seconds
            bucket[:] = [t for t in bucket if t > cutoff]
            if len(bucket) >= limit:
                return False
            bucket.append(now)
            return True


# ---------- 应用状态 ----------

class AppState:
    def __init__(
        self, db_path, jwt_secret=None, mailer=None, jwt_expiration=None, ip_geolocator=None
    ):
        self.db_path = db_path
        self.jwt_secret = jwt_secret or os.environ.get("INNERMOSTWORDS_JWT_SECRET") or secrets.token_urlsafe(48)
        self.ip_geolocator = ip_geolocator or lookup_ip_provinces
        env_exp = os.environ.get("INNERMOSTWORDS_JWT_EXPIRATION", "")
        try:
            exp = int(env_exp) if env_exp else DEFAULT_JWT_EXPIRATION_SECONDS
        except ValueError:
            exp = DEFAULT_JWT_EXPIRATION_SECONDS
        self.jwt_expiration = jwt_expiration or exp
        self.mailer = mailer or send_verification_email
        self.limiter = RateLimiter()
        self.characters_dir = os.path.join(
            os.path.dirname(os.path.abspath(db_path)), "characters"
        )
        self.character_max_card_bytes = _env_int(
            "INNERMOSTWORDS_CHARACTER_MAX_CARD_BYTES", CHARACTER_MAX_CARD_BYTES
        )
        self.character_max_avatar_bytes = _env_int(
            "INNERMOSTWORDS_CHARACTER_MAX_AVATAR_BYTES", CHARACTER_MAX_AVATAR_BYTES
        )
        self.character_max_cards = _env_int(
            "INNERMOSTWORDS_CHARACTER_MAX_CARDS", CHARACTER_MAX_CARDS
        )
        self.character_max_total_avatar_bytes = _env_int(
            "INNERMOSTWORDS_CHARACTER_MAX_TOTAL_AVATAR_BYTES",
            CHARACTER_MAX_TOTAL_AVATAR_BYTES,
        )
        init_db(db_path)

    def db(self):
        return ClosingConn(connect(self.db_path))


def row_to_user(row):
    """管理端/详情用的完整用户信息（不含密码哈希）。"""
    keys = row.keys()
    def col(name, default=None):
        return row[name] if name in keys else default
    return {
        "id": row["id"],
        "username": row["username"],
        "nickname": col("nickname"),
        "email": row["email"],
        "email_verified": bool(col("email_verified", 0)),
        "avatar": col("avatar"),
        "gender": col("gender", 0),
        "age": col("age", 0),
        "description": col("description", ""),
        "role": col("role", 0),
        "banned": col("banned", 0),
        "created_at": row["created_at"],
        "updated_at": col("updated_at"),
        "last_login_at": col("last_login_at"),
    }


def build_user_info(row):
    """用户系统返回体，字段与 youdazi AuthService.buildUserInfo 对齐。"""
    keys = row.keys()
    def col(name, default=None):
        return row[name] if name in keys else default
    return {
        "id": row["id"],
        "username": row["username"],
        "nickname": col("nickname") or row["username"],
        "avatar": col("avatar"),
        "gender": col("gender", 0),
        "age": col("age", 0),
        "mbtiType": col("mbti_type"),
        "mbtiScores": col("mbti_scores"),
        "aiAnalysis": col("ai_analysis"),
        "role": col("role", 0) or 0,
        "description": col("description", ""),
        "email": row["email"],
        "emailVerified": col("email_verified", 0) or 0,
    }


def build_public_user_info(row):
    keys = row.keys()
    def col(name, default=None):
        return row[name] if name in keys else default
    return {
        "id": row["id"],
        "nickname": col("nickname") or row["username"],
        "avatar": col("avatar"),
        "gender": col("gender", 0),
        "age": col("age", 0),
        "mbtiType": col("mbti_type"),
        "description": col("description", ""),
    }


def row_to_announcement(row):
    return {
        "id": row["id"],
        "title": row["title"],
        "body": row["body"],
        "level": row["level"],
        "active": bool(row["active"]),
        "pinned": bool(row["pinned"]),
        "platform": row["platform"],
        "min_version": row["min_version"],
        "max_version": row["max_version"],
        "start_at": row["start_at"],
        "end_at": row["end_at"],
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }


def row_to_character_meta(row):
    keys = row.keys()
    def col(name, default=None):
        return row[name] if name in keys else default
    return {
        "id": row["id"],
        "name": row["name"],
        "format": row["format"],
        "revision": row["revision"],
        "hasAvatar": bool(col("avatar_file")),
        "createdAt": row["created_at"],
        "updatedAt": row["updated_at"],
    }


def row_to_survey(row, include_questions=True):
    data = {
        "id": row["id"],
        "title": row["title"],
        "description": row["description"],
        "active": bool(row["active"]),
        "created_at": row["created_at"],
        "closes_at": row["closes_at"],
    }
    if include_questions:
        try:
            data["questions"] = json.loads(row["questions_json"])
        except Exception:
            data["questions"] = []
    return data


class Api:
    def __init__(self, state: AppState):
        self.state = state

    # ---- 用户解析 ----

    def _token_from_headers(self, headers):
        raw = headers.get("Authorization", "") if headers else ""
        if raw.lower().startswith("bearer "):
            return raw[7:].strip()
        return raw.strip()

    def _user_row_from_token(self, conn, headers):
        token = self._token_from_headers(headers)
        if not token:
            return None
        try:
            payload = jwt_decode(token, self.state.jwt_secret)
            uid = int(payload.get("sub"))
        except Exception:
            return None
        row = conn.execute("SELECT * FROM users WHERE id = ?", (uid,)).fetchone()
        if row is None or row["status"] != "active":
            return None
        return row

    def _require_user_row(self, conn, headers):
        row = self._user_row_from_token(conn, headers)
        if row is None:
            raise UserApiError(401, "请先登录")
        return row

    def _resolve_user_id(self, conn, value, headers=None):
        """优先按 Bearer 令牌识别用户；没有令牌时兼容回传 user_id（问卷/统计）。"""
        row = self._user_row_from_token(conn, headers) if headers else None
        if row is not None:
            return row["id"]
        if value is None or value == "" or isinstance(value, bool):
            return None
        try:
            uid = int(value)
        except (TypeError, ValueError):
            return None
        row = conn.execute("SELECT id FROM users WHERE id = ?", (uid,)).fetchone()
        return row["id"] if row is not None else None

    def _rate_limit_user(self, key, limit, window, message="请求过于频繁，请稍后再试"):
        if not self.state.limiter.allow(key, limit, window):
            raise UserApiError(429, message)

    def rate_limit(self, key, limit, window, message="请求过于频繁，请稍后再试"):
        if not self.state.limiter.allow(key, limit, window):
            raise ApiError(429, "rate_limited", message)

    # ---- 健康检查 ----

    def health(self):
        with self.state.db() as conn:
            conn.execute("SELECT 1").fetchone()
        return {"ok": True, "service": "ineermostwords-api", "version": API_VERSION, "time": now_ts()}

    # ---- 用户系统（对齐 youdazi：邮箱验证码注册 + JWT + 资料/邮箱/密码） ----

    def _normalize_email(self, value):
        if not isinstance(value, str) or not value.strip():
            raise UserApiError(400, "请输入邮箱")
        trimmed = value.strip()
        if not EMAIL_RE.match(trimmed) or len(trimmed) > 120:
            raise UserApiError(400, "邮箱格式不正确")
        return trimmed.lower()

    def _check_new_password(self, value):
        if not isinstance(value, str) or len(value) < 6:
            raise UserApiError(400, "新密码至少 6 位")
        if len(value) > 32:
            raise UserApiError(400, "新密码不能超过 32 位")
        return value

    def _verify_email_code(self, conn, email, code):
        if not isinstance(code, str) or not code.strip():
            return False
        code = code.strip()
        now = now_ts()
        row = conn.execute(
            "SELECT * FROM email_verification WHERE email = ? AND code = ? AND used = 0 "
            "AND expire_time >= ? ORDER BY id DESC LIMIT 1",
            (email, code, now),
        ).fetchone()
        if row is None:
            return False
        conn.execute("UPDATE email_verification SET used = 1 WHERE id = ?", (row["id"],))
        return True

    def _send_code(self, conn, email):
        now = now_ts()
        recent = conn.execute(
            "SELECT 1 FROM email_verification WHERE email = ? AND created_at >= ? LIMIT 1",
            (email, now - EMAIL_CODE_INTERVAL_SECONDS),
        ).fetchone()
        if recent is not None:
            raise UserApiError(400, "验证码发送过于频繁，请稍后再试")
        code = "%06d" % (100000 + secrets.randbelow(900000))
        cur = conn.execute(
            "INSERT INTO email_verification (email, code, expire_time, used, created_at) "
            "VALUES (?, ?, ?, 0, ?)",
            (email, code, now + EMAIL_CODE_TTL_SECONDS, now),
        )
        row_id = cur.lastrowid
        try:
            self.state.mailer(email, code)
        except Exception as exc:
            conn.execute("DELETE FROM email_verification WHERE id = ?", (row_id,))
            conn.commit()
            sys.stderr.write("[mail] send failed to %s: %s\n" % (mask_email(email), exc))
            raise UserApiError(400, "邮件发送失败，请稍后重试")

    def _issue_token(self, row):
        return generate_token(row["id"], row["username"], row["role"] if "role" in row.keys() else 0,
                              self.state.jwt_secret, self.state.jwt_expiration)

    def send_code(self, data, ip):
        self._rate_limit_user("send-code:" + ip, 10, 600)
        email = self._normalize_email(data.get("email"))
        with self.state.db() as conn:
            self._send_code(conn, email)
            conn.commit()
        return None

    def register(self, data, ip):
        self._rate_limit_user("register:" + ip, 10, 300)
        username = data.get("username")
        if not isinstance(username, str) or not username.strip():
            raise UserApiError(400, "请输入用户名")
        username = username.strip()
        if not USERNAME_RE.match(username):
            raise UserApiError(400, "用户名需为 2-24 位字母、数字、下划线、连字符或中文")
        password = self._check_new_password(data.get("password"))
        email = self._normalize_email(data.get("email"))
        code = data.get("code")
        if not isinstance(code, str) or len(code.strip()) != 6:
            raise UserApiError(400, "请输入6位验证码")
        now = now_ts()
        with self.state.db() as conn:
            if conn.execute(
                "SELECT 1 FROM users WHERE username = ? COLLATE NOCASE", (username,)
            ).fetchone():
                raise UserApiError(400, "用户名已存在")
            if conn.execute(
                "SELECT 1 FROM users WHERE email = ? COLLATE NOCASE", (email,)
            ).fetchone():
                raise UserApiError(400, "该邮箱已被注册")
            if not self._verify_email_code(conn, email, code):
                raise UserApiError(400, "验证码错误或已过期")
            try:
                cur = conn.execute(
                    "INSERT INTO users (username, email, email_verified, password_hash, nickname, "
                    "gender, age, role, banned, created_at, updated_at, created_at_estimated, status) "
                    "VALUES (?, ?, 1, ?, ?, 0, 0, 0, 0, ?, ?, 0, 'active')",
                    (username, email, hash_password(password), username, now, now),
                )
            except sqlite3.IntegrityError:
                raise UserApiError(400, "用户名已存在")
            user_id = cur.lastrowid
            conn.commit()
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
        return {"token": self._issue_token(row), "user": build_user_info(row)}

    def login(self, data, ip):
        self._rate_limit_user("login:" + ip, 20, 300)
        identifier = data.get("username")
        if not isinstance(identifier, str) or not identifier.strip():
            raise UserApiError(400, "请输入用户名")
        identifier = identifier.strip()
        password = data.get("password")
        if not isinstance(password, str) or not password:
            raise UserApiError(400, "请输入密码")
        now = now_ts()
        with self.state.db() as conn:
            row = conn.execute(
                "SELECT * FROM users WHERE username = ? COLLATE NOCASE OR email = ? COLLATE NOCASE",
                (identifier, identifier),
            ).fetchone()
            if row is None or not verify_password(password, row["password_hash"]):
                raise UserApiError(400, "用户名或密码错误")
            if row["banned"]:
                raise UserApiError(400, "该账号已被封禁，请联系管理员")
            conn.execute(
                "UPDATE users SET last_login_at = ?, updated_at = ? WHERE id = ?",
                (now, now, row["id"]),
            )
            conn.commit()
            row = conn.execute("SELECT * FROM users WHERE id = ?", (row["id"],)).fetchone()
        return {"token": self._issue_token(row), "user": build_user_info(row)}

    def reset_code(self, data, ip):
        self._rate_limit_user("reset-code:" + ip, 10, 600)
        email = self._normalize_email(data.get("email"))
        with self.state.db() as conn:
            if conn.execute("SELECT 1 FROM users WHERE email = ? COLLATE NOCASE", (email,)).fetchone() is None:
                raise UserApiError(400, "该邮箱还没有注册")
            self._send_code(conn, email)
            conn.commit()
        return None

    def reset_password(self, data, ip):
        self._rate_limit_user("reset-password:" + ip, 10, 600)
        email = self._normalize_email(data.get("email"))
        code = data.get("code")
        if not isinstance(code, str) or not code.strip():
            raise UserApiError(400, "请输入验证码")
        new_password = self._check_new_password(data.get("newPassword"))
        with self.state.db() as conn:
            row = conn.execute("SELECT * FROM users WHERE email = ? COLLATE NOCASE", (email,)).fetchone()
            if row is None:
                raise UserApiError(400, "该邮箱还没有注册")
            if not self._verify_email_code(conn, email, code):
                raise UserApiError(400, "验证码错误或已过期")
            conn.execute(
                "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?",
                (hash_password(new_password), now_ts(), row["id"]),
            )
            conn.commit()
        return None

    def user_info(self, headers):
        with self.state.db() as conn:
            row = self._require_user_row(conn, headers)
        return build_user_info(row)

    def update_profile(self, headers, data):
        with self.state.db() as conn:
            row = self._require_user_row(conn, headers)
            fields = {}
            if "nickname" in data and data.get("nickname") is not None:
                nickname = data.get("nickname")
                if not isinstance(nickname, str) or not nickname.strip() or len(nickname.strip()) > 30:
                    raise UserApiError(400, "昵称长度需为 1-30 个字符")
                fields["nickname"] = nickname.strip()
            if "gender" in data and data.get("gender") is not None:
                gender = data.get("gender")
                if isinstance(gender, bool) or not isinstance(gender, int) or gender not in (0, 1, 2):
                    raise UserApiError(400, "性别参数不正确")
                fields["gender"] = gender
            if "age" in data and data.get("age") is not None:
                age = data.get("age")
                if isinstance(age, bool) or not isinstance(age, int) or not (0 <= age <= 120):
                    raise UserApiError(400, "年龄需在 0-120 之间")
                fields["age"] = age
            if "avatar" in data and data.get("avatar") is not None:
                avatar = data.get("avatar")
                if not isinstance(avatar, str) or len(avatar) > 500:
                    raise UserApiError(400, "头像地址不合法")
                fields["avatar"] = avatar
            if "description" in data and data.get("description") is not None:
                desc = data.get("description")
                if not isinstance(desc, str) or len(desc) > 500:
                    raise UserApiError(400, "个人简介不能超过 500 字")
                fields["description"] = desc
            if fields:
                sets = ", ".join("%s = ?" % k for k in fields)
                params = list(fields.values()) + [now_ts(), row["id"]]
                conn.execute("UPDATE users SET %s, updated_at = ? WHERE id = ?" % sets, params)
                conn.commit()
            row = conn.execute("SELECT * FROM users WHERE id = ?", (row["id"],)).fetchone()
        return build_user_info(row)

    def change_password(self, headers, data):
        old_password = data.get("oldPassword")
        email_code = data.get("emailCode")
        new_password = data.get("newPassword")
        with self.state.db() as conn:
            row = self._require_user_row(conn, headers)
            if not isinstance(old_password, str) or not old_password:
                raise UserApiError(400, "请输入原密码")
            if not verify_password(old_password, row["password_hash"]):
                raise UserApiError(400, "原密码不正确")
            email = (row["email"] or "").strip()
            if not email or not row["email_verified"]:
                raise UserApiError(400, "当前账号还没有绑定邮箱，请先绑定邮箱再修改密码")
            if not isinstance(email_code, str) or not email_code.strip():
                raise UserApiError(400, "请输入邮箱验证码")
            if not self._verify_email_code(conn, email, email_code):
                raise UserApiError(400, "邮箱验证码错误或已过期")
            self._check_new_password(new_password)
            if verify_password(new_password, row["password_hash"]):
                raise UserApiError(400, "新密码不能与原密码相同")
            conn.execute(
                "UPDATE users SET password_hash = ?, updated_at = ? WHERE id = ?",
                (hash_password(new_password), now_ts(), row["id"]),
            )
            conn.commit()
        return None

    def _assert_email_available(self, conn, email, self_id):
        other = conn.execute(
            "SELECT id FROM users WHERE email = ? COLLATE NOCASE", (email,)
        ).fetchone()
        if other is not None and other["id"] != self_id:
            raise UserApiError(400, "该邮箱已被其他账号使用")

    def send_bind_email_code(self, headers, data):
        with self.state.db() as conn:
            row = self._require_user_row(conn, headers)
            email = self._normalize_email(data.get("email"))
            if email == (row["email"] or "").strip().lower():
                raise UserApiError(400, "该邮箱已绑定当前账号")
            self._assert_email_available(conn, email, row["id"])
            self._send_code(conn, email)
            conn.commit()
        return None

    def bind_email(self, headers, data):
        with self.state.db() as conn:
            row = self._require_user_row(conn, headers)
            email = self._normalize_email(data.get("email"))
            password = data.get("password")
            if not isinstance(password, str) or not password:
                raise UserApiError(400, "请输入当前密码")
            if not verify_password(password, row["password_hash"]):
                raise UserApiError(400, "当前密码不正确")
            code = data.get("code")
            if not isinstance(code, str) or not code.strip():
                raise UserApiError(400, "请输入验证码")
            self._assert_email_available(conn, email, row["id"])
            if not self._verify_email_code(conn, email, code):
                raise UserApiError(400, "验证码错误或已过期")
            conn.execute(
                "UPDATE users SET email = ?, email_verified = 1, updated_at = ? WHERE id = ?",
                (email, now_ts(), row["id"]),
            )
            conn.commit()
            row = conn.execute("SELECT * FROM users WHERE id = ?", (row["id"],)).fetchone()
        return build_user_info(row)

    def download_link(self, source, headers):
        """网页下载门禁：必须登录（任意角色）后才返回真实 APK 地址。"""
        if not isinstance(source, str) or source not in DOWNLOAD_LINKS:
            raise UserApiError(404, "下载源不存在")
        with self.state.db() as conn:
            self._require_user_row(conn, headers)
        return {"source": source, "url": DOWNLOAD_LINKS[source]}

    def public_user_profile(self, user_id):
        with self.state.db() as conn:
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
        if row is None:
            raise UserApiError(400, "用户不存在")
        return build_public_user_info(row)

    def get_user(self, user_id):
        with self.state.db() as conn:
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
        if row is None:
            raise ApiError(404, "not_found", "用户不存在")
        return {"user": row_to_user(row)}

    # ---- 公告 ----

    def public_announcements(self, query):
        platform = (query.get("platform") or [None])[0]
        version = (query.get("version") or [None])[0]
        if platform is not None and platform not in PLATFORMS:
            raise ApiError(400, "invalid_platform", "platform 不合法")
        now = now_ts()
        with self.state.db() as conn:
            rows = conn.execute(
                "SELECT * FROM announcements WHERE active = 1 "
                "AND (start_at IS NULL OR start_at <= ?) "
                "AND (end_at IS NULL OR end_at > ?) "
                "ORDER BY pinned DESC, created_at DESC, id DESC LIMIT 50",
                (now, now),
            ).fetchall()
        result = []
        for row in rows:
            if row["platform"] and platform != row["platform"]:
                continue
            if not version_in_range(version, row["min_version"], row["max_version"]):
                continue
            item = row_to_announcement(row)
            result.append({
                "id": item["id"],
                "title": item["title"],
                "body": item["body"],
                "level": item["level"],
                "pinned": item["pinned"],
                "published_at": item["created_at"],
                "start_at": item["start_at"],
                "end_at": item["end_at"],
            })
        return {"announcements": result}

    def _clean_announcement(self, data, partial, existing=None):
        def get(key, default=None):
            if key in data:
                return data[key]
            return existing[key] if existing is not None else default

        title = get("title")
        body = get("body")
        if not isinstance(title, str) or not title.strip() or len(title.strip()) > 120:
            raise ApiError(400, "invalid_field", "title 需为 1-120 字")
        if not isinstance(body, str) or not body.strip() or len(body.strip()) > 5000:
            raise ApiError(400, "invalid_field", "body 需为 1-5000 字")
        level = get("level", "info")
        if level not in ("info", "important", "maintenance"):
            raise ApiError(400, "invalid_field", "level 只能是 info/important/maintenance")
        platform = get("platform")
        if platform in ("", None):
            platform = None
        elif platform not in PLATFORMS:
            raise ApiError(400, "invalid_field", "platform 不合法")
        min_version = get("min_version") or None
        max_version = get("max_version") or None
        for name, val in (("min_version", min_version), ("max_version", max_version)):
            if val is not None and parse_version(val) is None:
                raise ApiError(400, "invalid_field", f"{name} 需为 x.y.z 格式")
        if min_version and max_version and parse_version(min_version) > parse_version(max_version):
            raise ApiError(400, "invalid_field", "min_version 不能大于 max_version")
        start_at = get("start_at")
        end_at = get("end_at")
        for name, val in (("start_at", start_at), ("end_at", end_at)):
            if val is not None and (isinstance(val, bool) or not isinstance(val, int) or val < 0):
                raise ApiError(400, "invalid_field", f"{name} 需为 unix 秒或 null")
        if start_at is not None and end_at is not None and start_at >= end_at:
            raise ApiError(400, "invalid_field", "start_at 需早于 end_at")
        active = get("active", True)
        pinned = get("pinned", False)
        return {
            "title": title.strip(),
            "body": body.strip(),
            "level": level,
            "active": 1 if active else 0,
            "pinned": 1 if pinned else 0,
            "platform": platform,
            "min_version": min_version,
            "max_version": max_version,
            "start_at": start_at,
            "end_at": end_at,
        }

    def admin_list_announcements(self):
        with self.state.db() as conn:
            rows = conn.execute(
                "SELECT * FROM announcements ORDER BY pinned DESC, created_at DESC, id DESC"
            ).fetchall()
        return {"announcements": [row_to_announcement(r) for r in rows]}

    def admin_create_announcement(self, data):
        item = self._clean_announcement(data, partial=False)
        now = now_ts()
        with self.state.db() as conn:
            cur = conn.execute(
                "INSERT INTO announcements (title, body, level, active, pinned, platform, "
                "min_version, max_version, start_at, end_at, created_at, updated_at) "
                "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                (
                    item["title"], item["body"], item["level"], item["active"], item["pinned"],
                    item["platform"], item["min_version"], item["max_version"],
                    item["start_at"], item["end_at"], now, now,
                ),
            )
            ann_id = cur.lastrowid
            conn.commit()
            row = conn.execute("SELECT * FROM announcements WHERE id = ?", (ann_id,)).fetchone()
        return 201, row_to_announcement(row)

    def admin_update_announcement(self, ann_id, data):
        with self.state.db() as conn:
            existing = conn.execute("SELECT * FROM announcements WHERE id = ?", (ann_id,)).fetchone()
            if existing is None:
                raise ApiError(404, "not_found", "公告不存在")
            item = self._clean_announcement(data, partial=True, existing=existing)
            conn.execute(
                "UPDATE announcements SET title=?, body=?, level=?, active=?, pinned=?, platform=?, "
                "min_version=?, max_version=?, start_at=?, end_at=?, updated_at=? WHERE id=?",
                (
                    item["title"], item["body"], item["level"], item["active"], item["pinned"],
                    item["platform"], item["min_version"], item["max_version"],
                    item["start_at"], item["end_at"], now_ts(), ann_id,
                ),
            )
            conn.commit()
            row = conn.execute("SELECT * FROM announcements WHERE id = ?", (ann_id,)).fetchone()
        return row_to_announcement(row)

    def admin_delete_announcement(self, ann_id):
        with self.state.db() as conn:
            cur = conn.execute("DELETE FROM announcements WHERE id = ?", (ann_id,))
            conn.commit()
            if cur.rowcount == 0:
                raise ApiError(404, "not_found", "公告不存在")
        return {"ok": True}

    # ---- 问卷（用户意愿） ----

    def active_survey(self, query, headers=None):
        install_id = (query.get("install_id") or [None])[0]
        if install_id is not None and not INSTALL_ID_RE.match(install_id):
            raise ApiError(400, "invalid_install_id", "install_id 不合法")
        now = now_ts()
        with self.state.db() as conn:
            user_id = self._resolve_user_id(conn, (query.get("user_id") or [None])[0], headers)
            row = conn.execute(
                "SELECT * FROM surveys WHERE active = 1 AND (closes_at IS NULL OR closes_at > ?) "
                "ORDER BY id DESC LIMIT 1",
                (now,),
            ).fetchone()
            if row is None:
                return {"survey": None}
            submitted = False
            if user_id is not None:
                hit = conn.execute(
                    "SELECT 1 FROM survey_responses WHERE survey_id = ? AND user_id = ?",
                    (row["id"], user_id),
                ).fetchone()
                submitted = hit is not None
            elif install_id:
                hit = conn.execute(
                    "SELECT 1 FROM survey_responses WHERE survey_id = ? AND install_id = ? AND user_id IS NULL",
                    (row["id"], install_id),
                ).fetchone()
                submitted = hit is not None
        survey = row_to_survey(row)
        survey["submitted"] = submitted
        return {"survey": survey}

    def submit_survey(self, data, ip, headers=None):
        self.rate_limit("survey:" + ip, 20, 300)
        survey_id = data.get("survey_id")
        if isinstance(survey_id, bool) or not isinstance(survey_id, int):
            raise ApiError(400, "invalid_field", "survey_id 需为整数")
        install_id = data.get("install_id")
        if install_id in (None, ""):
            install_id = None
        elif not isinstance(install_id, str) or not INSTALL_ID_RE.match(install_id):
            raise ApiError(400, "invalid_install_id", "install_id 不合法")
        answers = data.get("answers")
        now = now_ts()
        with self.state.db() as conn:
            user_id = self._resolve_user_id(conn, data.get("user_id"), headers)
            if user_id is None and install_id is None:
                raise ApiError(400, "identity_required", "请先提供 user_id 或 install_id")
            row = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
            if row is None or not row["active"]:
                raise ApiError(404, "not_found", "问卷不存在或已关闭")
            if row["closes_at"] is not None and row["closes_at"] <= now:
                raise ApiError(410, "survey_closed", "问卷已截止")
            try:
                questions = json.loads(row["questions_json"])
            except Exception:
                raise ApiError(500, "server_error", "问卷配置损坏")
            cleaned = validate_answers(questions, answers)
            if user_id is not None:
                hit = conn.execute(
                    "SELECT 1 FROM survey_responses WHERE survey_id = ? AND user_id = ?",
                    (survey_id, user_id),
                ).fetchone()
                if hit:
                    raise ApiError(409, "already_submitted", "你已经提交过这份问卷")
            else:
                hit = conn.execute(
                    "SELECT 1 FROM survey_responses WHERE survey_id = ? AND install_id = ? AND user_id IS NULL",
                    (survey_id, install_id),
                ).fetchone()
                if hit:
                    raise ApiError(409, "already_submitted", "你已经提交过这份问卷")
            try:
                conn.execute(
                    "INSERT INTO survey_responses (survey_id, user_id, install_id, answers_json, created_at, ip) "
                    "VALUES (?, ?, ?, ?, ?, ?)",
                    (survey_id, user_id, install_id, json.dumps(cleaned, ensure_ascii=False), now, ip),
                )
                conn.commit()
            except sqlite3.IntegrityError:
                raise ApiError(409, "already_submitted", "你已经提交过这份问卷")
        return 201, {"ok": True, "survey_id": survey_id}

    def admin_list_surveys(self):
        with self.state.db() as conn:
            rows = conn.execute("SELECT * FROM surveys ORDER BY id DESC").fetchall()
            response_counts = {
                r["survey_id"]: r["c"]
                for r in conn.execute(
                    "SELECT survey_id, COUNT(*) AS c FROM survey_responses GROUP BY survey_id"
                ).fetchall()
            }
        surveys = []
        for row in rows:
            item = row_to_survey(row)
            item["response_count"] = response_counts.get(row["id"], 0)
            surveys.append(item)
        return {"surveys": surveys}

    def _clean_survey(self, data, partial, existing=None):
        def get(key, default=None):
            if key in data:
                return data[key]
            return existing[key] if existing is not None else default

        title = get("title")
        if not isinstance(title, str) or not title.strip() or len(title.strip()) > 120:
            raise ApiError(400, "invalid_field", "title 需为 1-120 字")
        description = get("description", "")
        if not isinstance(description, str) or len(description) > 2000:
            raise ApiError(400, "invalid_field", "description 不合法")
        raw_questions = data["questions"] if "questions" in data else (
            json.loads(existing["questions_json"]) if existing is not None else None
        )
        questions = validate_questions(raw_questions)
        active = get("active", True)
        closes_at = get("closes_at")
        if closes_at is not None and (isinstance(closes_at, bool) or not isinstance(closes_at, int) or closes_at < 0):
            raise ApiError(400, "invalid_field", "closes_at 需为 unix 秒或 null")
        return {
            "title": title.strip(),
            "description": description.strip(),
            "questions": questions,
            "active": 1 if active else 0,
            "closes_at": closes_at,
        }

    def admin_create_survey(self, data):
        item = self._clean_survey(data, partial=False)
        with self.state.db() as conn:
            cur = conn.execute(
                "INSERT INTO surveys (title, description, questions_json, active, created_at, closes_at) "
                "VALUES (?, ?, ?, ?, ?, ?)",
                (
                    item["title"], item["description"],
                    json.dumps(item["questions"], ensure_ascii=False),
                    item["active"], now_ts(), item["closes_at"],
                ),
            )
            survey_id = cur.lastrowid
            conn.commit()
            row = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
        return 201, row_to_survey(row)

    def admin_update_survey(self, survey_id, data):
        with self.state.db() as conn:
            existing = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
            if existing is None:
                raise ApiError(404, "not_found", "问卷不存在")
            item = self._clean_survey(data, partial=True, existing=existing)
            conn.execute(
                "UPDATE surveys SET title=?, description=?, questions_json=?, active=?, closes_at=? WHERE id=?",
                (
                    item["title"], item["description"],
                    json.dumps(item["questions"], ensure_ascii=False),
                    item["active"], item["closes_at"], survey_id,
                ),
            )
            conn.commit()
            row = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
        return row_to_survey(row)

    def admin_survey_responses(self, survey_id, query):
        try:
            limit = min(max(int((query.get("limit") or ["200"])[0]), 1), 1000)
            offset = max(int((query.get("offset") or ["0"])[0]), 0)
        except ValueError:
            raise ApiError(400, "invalid_field", "分页参数不合法")
        with self.state.db() as conn:
            survey = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
            if survey is None:
                raise ApiError(404, "not_found", "问卷不存在")
            rows = conn.execute(
                "SELECT * FROM survey_responses WHERE survey_id = ? ORDER BY id DESC LIMIT ? OFFSET ?",
                (survey_id, limit, offset),
            ).fetchall()
            total = conn.execute(
                "SELECT COUNT(*) AS c FROM survey_responses WHERE survey_id = ?", (survey_id,)
            ).fetchone()["c"]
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
        return {"survey": row_to_survey(survey), "total": total, "responses": responses}

    def admin_survey_summary(self, survey_id):
        with self.state.db() as conn:
            survey = conn.execute("SELECT * FROM surveys WHERE id = ?", (survey_id,)).fetchone()
            if survey is None:
                raise ApiError(404, "not_found", "问卷不存在")
            rows = conn.execute(
                "SELECT answers_json FROM survey_responses WHERE survey_id = ?", (survey_id,)
            ).fetchall()
        questions = json.loads(survey["questions_json"])
        answers_list = []
        for row in rows:
            try:
                answers_list.append(json.loads(row["answers_json"]))
            except Exception:
                pass
        summary = []
        for q in questions:
            qid = q["id"]
            item = {"id": qid, "title": q["title"], "type": q["type"], "answered": 0}
            if q["type"] in ("single", "multi"):
                counts = {opt: 0 for opt in q["options"]}
                for a in answers_list:
                    val = a.get(qid)
                    if val is None:
                        continue
                    item["answered"] += 1
                    vals = val if isinstance(val, list) else [val]
                    for v in vals:
                        if v in counts:
                            counts[v] += 1
                item["counts"] = counts
            elif q["type"] == "rating":
                counts = {}
                total = 0
                for a in answers_list:
                    val = a.get(qid)
                    if isinstance(val, int) and not isinstance(val, bool):
                        item["answered"] += 1
                        counts[str(val)] = counts.get(str(val), 0) + 1
                        total += val
                item["counts"] = counts
                item["average"] = round(total / item["answered"], 2) if item["answered"] else None
            else:
                texts = []
                for a in answers_list:
                    val = a.get(qid)
                    if isinstance(val, str) and val.strip():
                        item["answered"] += 1
                        texts.append(val.strip())
                item["sample"] = texts[:50]
            summary.append(item)
        return {
            "survey_id": survey_id,
            "title": survey["title"],
            "total_responses": len(rows),
            "questions": summary,
        }

    # ---- 使用统计（仅 IP/时长/版本等，绝不接收 API Key 或对话内容） ----

    def usage_heartbeat(self, headers, data, ip):
        self.rate_limit("usage:" + ip, 120, 60)
        install_id = data.get("install_id")
        session_id = data.get("session_id")
        if not isinstance(install_id, str) or not INSTALL_ID_RE.match(install_id):
            raise ApiError(400, "invalid_install_id", "install_id 不合法")
        if not isinstance(session_id, str) or not SESSION_ID_RE.match(session_id):
            raise ApiError(400, "invalid_session_id", "session_id 不合法")
        event = data.get("event", "heartbeat")
        if event not in ("start", "heartbeat", "end"):
            raise ApiError(400, "invalid_event", "event 只能是 start/heartbeat/end")
        app_version = data.get("app_version")
        if app_version is not None:
            if not isinstance(app_version, str) or len(app_version) > 32:
                app_version = None
            else:
                app_version = app_version.strip()[:32]
        platform = data.get("platform")
        if platform is not None:
            if not isinstance(platform, str) or platform not in PLATFORMS:
                platform = "other"
        user_agent = (headers.get("User-Agent") or "")[:256]
        now = now_ts()
        with self.state.db() as conn:
            user_id = self._resolve_user_id(conn, data.get("user_id"), headers)
            row = conn.execute(
                "SELECT * FROM usage_sessions WHERE install_id = ? AND session_id = ?",
                (install_id, session_id),
            ).fetchone()
            if row is None:
                cur = conn.execute(
                    "INSERT INTO usage_sessions (install_id, session_id, user_id, started_at, last_seen_at, "
                    "ended_at, duration_seconds, ip, user_agent, app_version, platform) "
                    "VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?)",
                    (
                        install_id, session_id, user_id, now, now,
                        now if event == "end" else None, ip, user_agent, app_version, platform,
                    ),
                )
                duration = 0
                session_row_id = cur.lastrowid
            else:
                duration = row["duration_seconds"]
                if row["ended_at"] is None:
                    delta = now - row["last_seen_at"]
                    if delta > 0:
                        duration += min(delta, HEARTBEAT_MAX_GAP_SECONDS)
                if row["ended_at"] is not None and event != "end":
                    # 已结束的会话收到迟到心跳：只更新展示字段，不再计时
                    pass
                ended_at = row["ended_at"]
                if event == "end" and ended_at is None:
                    ended_at = now
                conn.execute(
                    "UPDATE usage_sessions SET last_seen_at = ?, duration_seconds = ?, ended_at = ?, "
                    "ip = ?, user_agent = ?, app_version = COALESCE(?, app_version), "
                    "platform = COALESCE(?, platform), user_id = COALESCE(?, user_id) WHERE id = ?",
                    (
                        now, duration, ended_at, ip, user_agent, app_version, platform,
                        user_id, row["id"],
                    ),
                )
                session_row_id = row["id"]
            conn.commit()
        return {
            "ok": True,
            "session_id": session_id,
            "duration_seconds": duration,
            "server_time": now,
        }

    # ---- 管理统计 ----

    def _resolve_ip_regions(self, conn, ips):
        """解析 IP 省份：内网/非法直接归类，公网 IP 先查缓存再批量查询外部服务。"""
        provinces = {}
        need_lookup = []
        seen = set()
        for raw in ips:
            if not isinstance(raw, str):
                continue
            ip = raw.strip()
            if not ip or ip in seen:
                continue
            seen.add(ip)
            try:
                addr = ipaddress.ip_address(ip)
                if not addr.is_global:
                    provinces[ip] = "内网"
                    continue
            except ValueError:
                provinces[ip] = "未知"
                continue
            need_lookup.append(ip)
        if not need_lookup:
            return provinces
        cached = {}
        for i in range(0, len(need_lookup), 400):
            chunk = need_lookup[i : i + 400]
            placeholders = ",".join("?" for _ in chunk)
            rows = conn.execute(
                "SELECT ip, province FROM ip_regions WHERE ip IN (%s)" % placeholders,
                chunk,
            ).fetchall()
            for row in rows:
                cached[row["ip"]] = row["province"]
        missing = [ip for ip in need_lookup if ip not in cached]
        if missing:
            try:
                fresh = self.state.ip_geolocator(missing) or {}
            except Exception:
                fresh = {}
            now = now_ts()
            for ip in missing:
                province = fresh.get(ip) if isinstance(fresh, dict) else None
                if (
                    isinstance(province, str)
                    and province.strip()
                    and province.strip() != "未知"
                ):
                    province = province.strip()
                    cached[ip] = province
                    conn.execute(
                        "INSERT OR REPLACE INTO ip_regions (ip, province, updated_at) "
                        "VALUES (?, ?, ?)",
                        (ip, province, now),
                    )
        for ip in need_lookup:
            provinces[ip] = cached.get(ip, "未知")
        return provinces

    def admin_overview(self, query):
        try:
            days = int((query.get("days") or ["7"])[0])
        except ValueError:
            raise ApiError(400, "invalid_field", "days 需为整数")
        days = max(1, min(days, 90))
        now = now_ts()
        cutoff = now - days * 86400
        with self.state.db() as conn:
            total_users = conn.execute("SELECT COUNT(*) AS c FROM users").fetchone()["c"]
            new_users = conn.execute(
                "SELECT COUNT(*) AS c FROM users WHERE created_at >= ?", (cutoff,)
            ).fetchone()["c"]
            total_installs = conn.execute(
                "SELECT COUNT(DISTINCT install_id) AS c FROM usage_sessions"
            ).fetchone()["c"]
            row = conn.execute(
                "SELECT COUNT(*) AS sessions, COUNT(DISTINCT install_id) AS active_installs, "
                "COALESCE(SUM(duration_seconds), 0) AS duration FROM usage_sessions "
                "WHERE last_seen_at >= ?",
                (cutoff,),
            ).fetchone()
            survey_responses = conn.execute(
                "SELECT COUNT(*) AS c FROM survey_responses WHERE created_at >= ?", (cutoff,)
            ).fetchone()["c"]
            logged_in_installs = conn.execute(
                "SELECT COUNT(DISTINCT install_id) AS c FROM usage_sessions "
                "WHERE last_seen_at >= ? AND user_id IS NOT NULL",
                (cutoff,),
            ).fetchone()["c"]
            active_installs_n = row["active_installs"] or 0
            avg_duration_seconds = (
                int(round(row["duration"] / active_installs_n))
                if active_installs_n > 0
                else 0
            )
            # 按天（北京时间）聚合
            today_cn = datetime.now(CN_TZ).date()
            daily = []
            for i in range(days - 1, -1, -1):
                day = today_cn - timedelta(days=i)
                start = int(datetime(day.year, day.month, day.day, tzinfo=CN_TZ).timestamp())
                end = start + 86400
                d_new_users = conn.execute(
                    "SELECT COUNT(*) AS c FROM users WHERE created_at >= ? AND created_at < ?",
                    (start, end),
                ).fetchone()["c"]
                d_usage = conn.execute(
                    "SELECT COUNT(DISTINCT install_id) AS active_installs, COUNT(*) AS sessions, "
                    "COALESCE(SUM(duration_seconds), 0) AS duration FROM usage_sessions "
                    "WHERE last_seen_at >= ? AND last_seen_at < ?",
                    (start, end),
                ).fetchone()
                d_resp = conn.execute(
                    "SELECT COUNT(*) AS c FROM survey_responses WHERE created_at >= ? AND created_at < ?",
                    (start, end),
                ).fetchone()["c"]
                d_active = d_usage["active_installs"] or 0
                daily.append({
                    "date": day.isoformat(),
                    "new_users": d_new_users,
                    "active_installs": d_active,
                    "sessions": d_usage["sessions"],
                    "duration_seconds": d_usage["duration"],
                    # 人均使用时长 = 当日总时长 / 当日活跃用户（活跃安装）数
                    "avg_duration_seconds": (
                        int(round(d_usage["duration"] / d_active)) if d_active > 0 else 0
                    ),
                    "survey_responses": d_resp,
                })
            # 用户地区来源：近 N 天每个活跃安装取最近一次非空 IP 的省份
            region_ips = {}
            for r in conn.execute(
                "SELECT install_id, ip FROM usage_sessions "
                "WHERE last_seen_at >= ? AND ip IS NOT NULL AND ip != '' "
                "ORDER BY last_seen_at DESC, id DESC",
                (cutoff,),
            ).fetchall():
                if r["install_id"] not in region_ips:
                    region_ips[r["install_id"]] = r["ip"]
            region_provinces = self._resolve_ip_regions(conn, region_ips.values())
            region_counts = {}
            for r in conn.execute(
                "SELECT DISTINCT install_id FROM usage_sessions WHERE last_seen_at >= ?",
                (cutoff,),
            ).fetchall():
                install_id = r["install_id"]
                ip = region_ips.get(install_id)
                province = region_provinces.get(ip, "未知") if ip else "未知"
                region_counts[province] = region_counts.get(province, 0) + 1
            regions = [
                {"province": province, "count": count}
                for province, count in sorted(
                    region_counts.items(), key=lambda kv: (-kv[1], kv[0])
                )
            ]
        return {
            "range_days": days,
            "generated_at": now,
            "regions": regions,
            "totals": {
                "users": total_users,
                "new_users": new_users,
                "installs": total_installs,
                "active_installs": row["active_installs"],
                "logged_in_installs": logged_in_installs,
                "sessions": row["sessions"],
                "duration_seconds": row["duration"],
                # 人均使用时长 = 周期总时长 / 周期活跃用户（活跃安装）数
                "avg_duration_seconds": avg_duration_seconds,
                "survey_responses": survey_responses,
            },
            "daily": daily,
        }

    def require_admin_row(self, headers):
        """HTTP 管理接口鉴权：需要 JWT，且 role 为 1（一级管理员）或 2（管理员）。"""
        with self.state.db() as conn:
            row = self._user_row_from_token(conn, headers)
        if row is None:
            raise ApiError(401, "unauthorized", "请先登录")
        if (row["role"] or 0) not in (1, 2):
            raise ApiError(403, "forbidden", "权限不足，仅管理员可操作")
        return row

    def _admin_user_row(self, row):
        keys = row.keys()
        def col(name, default=None):
            return row[name] if name in keys else default
        return {
            "id": row["id"],
            "username": row["username"],
            "nickname": col("nickname") or row["username"],
            "avatar": col("avatar"),
            "email": row["email"],
            "emailVerified": col("email_verified", 0) or 0,
            "gender": col("gender", 0) or 0,
            "age": col("age", 0) or 0,
            "description": col("description", "") or "",
            "role": col("role", 0) or 0,
            "banned": col("banned", 0) or 0,
            "mutedUntil": col("muted_until"),
            "createdAt": row["created_at"],
            "updatedAt": col("updated_at"),
            "lastActiveAt": col("last_login_at"),
        }

    def admin_users(self, query):
        """用户列表（对齐 youdazi：keyword + page/size，返回 records/total/current/size）。"""
        keyword = ((query.get("keyword") or [""])[0] or "").strip()
        try:
            page = max(1, int((query.get("page") or ["1"])[0]))
            size = max(1, min(int((query.get("size") or ["10"])[0]), 100))
        except ValueError:
            raise ApiError(400, "invalid_field", "分页参数不合法")
        where = ""
        params = []
        if keyword:
            like = "%" + keyword + "%"
            where = "WHERE username LIKE ? OR nickname LIKE ? OR CAST(id AS TEXT) LIKE ? OR email LIKE ?"
            params = [like, like, like, like]
        with self.state.db() as conn:
            total = conn.execute("SELECT COUNT(*) AS c FROM users " + where, params).fetchone()["c"]
            rows = conn.execute(
                "SELECT * FROM users " + where + " ORDER BY id DESC LIMIT ? OFFSET ?",
                params + [size, (page - 1) * size],
            ).fetchall()
        return {
            "records": [self._admin_user_row(r) for r in rows],
            "total": total,
            "current": page,
            "size": size,
        }

    def admin_user_detail(self, user_id):
        with self.state.db() as conn:
            row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
        if row is None:
            raise ApiError(404, "not_found", "用户不存在")
        return self._admin_user_row(row)

    def admin_user_usage(self, user_id, query):
        """用户详情里的具体使用情况：汇总、近 N 天每日时长、最近会话与版本分布。"""
        try:
            days = max(1, min(int((query.get("days") or ["14"])[0]), 365))
        except ValueError:
            raise ApiError(400, "invalid_field", "days 需为整数")
        now = now_ts()
        cutoff = now - days * 86400
        with self.state.db() as conn:
            user = conn.execute("SELECT id FROM users WHERE id = ?", (user_id,)).fetchone()
            if user is None:
                raise ApiError(404, "not_found", "用户不存在")
            summary = conn.execute(
                "SELECT COUNT(*) AS sessions, COALESCE(SUM(duration_seconds), 0) AS duration, "
                "MIN(started_at) AS first_used_at, MAX(last_seen_at) AS last_used_at, "
                "COUNT(DISTINCT install_id) AS installs, "
                "COUNT(DISTINCT CASE WHEN ip IS NOT NULL AND ip != '' THEN ip END) AS ip_count "
                "FROM usage_sessions WHERE user_id = ?",
                (user_id,),
            ).fetchone()
            active_days = conn.execute(
                "SELECT COUNT(DISTINCT date(last_seen_at, 'unixepoch', '+8 hours')) AS c "
                "FROM usage_sessions WHERE user_id = ?",
                (user_id,),
            ).fetchone()["c"]
            last_row = conn.execute(
                "SELECT ip FROM usage_sessions WHERE user_id = ? AND ip IS NOT NULL AND ip != '' "
                "ORDER BY last_seen_at DESC LIMIT 1",
                (user_id,),
            ).fetchone()
            range_row = conn.execute(
                "SELECT COUNT(*) AS sessions, COALESCE(SUM(duration_seconds), 0) AS duration "
                "FROM usage_sessions WHERE user_id = ? AND last_seen_at >= ?",
                (user_id, cutoff),
            ).fetchone()
            today_cn = datetime.now(CN_TZ).date()
            daily = []
            for i in range(days - 1, -1, -1):
                day = today_cn - timedelta(days=i)
                start = int(datetime(day.year, day.month, day.day, tzinfo=CN_TZ).timestamp())
                end = start + 86400
                d = conn.execute(
                    "SELECT COUNT(*) AS sessions, COALESCE(SUM(duration_seconds), 0) AS duration "
                    "FROM usage_sessions WHERE user_id = ? AND last_seen_at >= ? AND last_seen_at < ?",
                    (user_id, start, end),
                ).fetchone()
                daily.append({
                    "date": day.isoformat(),
                    "sessions": d["sessions"],
                    "duration_seconds": d["duration"],
                })
            recent = conn.execute(
                "SELECT * FROM usage_sessions WHERE user_id = ? ORDER BY last_seen_at DESC LIMIT 20",
                (user_id,),
            ).fetchall()
            versions = conn.execute(
                "SELECT COALESCE(NULLIF(app_version, ''), '未知') AS version, COUNT(*) AS sessions, "
                "COALESCE(SUM(duration_seconds), 0) AS duration FROM usage_sessions WHERE user_id = ? "
                "GROUP BY version ORDER BY sessions DESC LIMIT 5",
                (user_id,),
            ).fetchall()
            ip_provinces = self._resolve_ip_regions(
                conn,
                ([last_row["ip"]] if last_row and last_row["ip"] else [])
                + [r["ip"] for r in recent if r["ip"]],
            )
        sessions = summary["sessions"] or 0
        duration = summary["duration"] or 0
        return {
            "user_id": user_id,
            "range_days": days,
            "summary": {
                "sessions": sessions,
                "duration_seconds": duration,
                "avg_session_seconds": int(round(duration / sessions)) if sessions else 0,
                "active_days": active_days,
                "first_used_at": summary["first_used_at"],
                "last_used_at": summary["last_used_at"],
                "installs": summary["installs"] or 0,
                "ip_count": summary["ip_count"] or 0,
                "last_ip": last_row["ip"] if last_row else None,
                "last_ip_province": (
                    ip_provinces.get(last_row["ip"], "未知")
                    if last_row and last_row["ip"]
                    else None
                ),
                "range_sessions": range_row["sessions"] or 0,
                "range_duration_seconds": range_row["duration"] or 0,
            },
            "daily": daily,
            "recent_sessions": [{
                "id": r["id"],
                "install_id": r["install_id"],
                "started_at": r["started_at"],
                "last_seen_at": r["last_seen_at"],
                "ended_at": r["ended_at"],
                "duration_seconds": r["duration_seconds"],
                "ip": r["ip"],
                "ip_province": (
                    ip_provinces.get(r["ip"], "未知") if r["ip"] else None
                ),
                "app_version": r["app_version"],
                "platform": r["platform"],
            } for r in recent],
            "versions": [{
                "version": v["version"],
                "sessions": v["sessions"],
                "duration_seconds": v["duration"],
            } for v in versions],
        }

    def admin_user_action(self, actor, user_id, action, query):
        """管理员操作，语义对齐 youdazi AdminController / AdminService。"""
        actor_role = actor["role"] or 0
        if action in ("set-admin", "remove-admin", "delete") and actor_role != 1:
            raise ApiError(403, "forbidden", "权限不足，仅一级管理员可操作")
        if action not in ("ban", "unban", "mute", "unmute", "set-admin", "remove-admin", "delete"):
            raise ApiError(404, "not_found", "操作不存在")
        now = now_ts()
        character_files = []
        with self.state.db() as conn:
            target = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
            if target is None:
                raise ApiError(404, "not_found", "用户不存在")
            message = ""
            if action == "ban":
                conn.execute("UPDATE users SET banned = 1, updated_at = ? WHERE id = ?", (now, user_id))
                message = "封禁成功"
            elif action == "unban":
                conn.execute("UPDATE users SET banned = 0, updated_at = ? WHERE id = ?", (now, user_id))
                message = "解封成功"
            elif action == "mute":
                try:
                    hours = int((query.get("hours") or ["24"])[0])
                except ValueError:
                    raise ApiError(400, "invalid_field", "hours 需为整数")
                hours = max(1, min(hours, 24 * 365))
                conn.execute(
                    "UPDATE users SET muted_until = ?, updated_at = ? WHERE id = ?",
                    (now + hours * 3600, now, user_id),
                )
                message = "禁言 %d 小时" % hours
            elif action == "unmute":
                conn.execute("UPDATE users SET muted_until = NULL, updated_at = ? WHERE id = ?", (now, user_id))
                message = "取消禁言成功"
            elif action == "set-admin":
                conn.execute("UPDATE users SET role = 2, updated_at = ? WHERE id = ?", (now, user_id))
                message = "设置管理员成功"
            elif action == "remove-admin":
                if user_id == actor["id"]:
                    raise ApiError(400, "cannot_remove_self", "不能取消自己的管理员权限")
                if (target["role"] or 0) == 1:
                    raise ApiError(400, "protected_admin", "不能取消一级管理员")
                conn.execute("UPDATE users SET role = 0, updated_at = ? WHERE id = ?", (now, user_id))
                message = "取消管理员成功"
            elif action == "delete":
                if user_id == actor["id"]:
                    raise ApiError(400, "cannot_delete_self", "不能删除自己")
                if (target["role"] or 0) == 1:
                    raise ApiError(400, "protected_admin", "不能删除一级管理员")
                conn.execute("DELETE FROM survey_responses WHERE user_id = ?", (user_id,))
                conn.execute("UPDATE usage_sessions SET user_id = NULL WHERE user_id = ?", (user_id,))
                if target["email"]:
                    conn.execute("DELETE FROM email_verification WHERE email = ?", (target["email"].lower(),))
                # 云端角色卡随账号级联清理（仅数据库行与立绘文件，不触碰本地数据）。
                char_rows = conn.execute(
                    "SELECT avatar_file FROM user_character_cards WHERE user_id = ?",
                    (user_id,),
                ).fetchall()
                character_files = [
                    os.path.join(self.state.characters_dir, r["avatar_file"])
                    for r in char_rows if r["avatar_file"]
                ]
                conn.execute("DELETE FROM user_character_cards WHERE user_id = ?", (user_id,))
                conn.execute("DELETE FROM users WHERE id = ?", (user_id,))
                message = "删除用户成功"
            conn.commit()
        for path in character_files:
            _safe_remove(path)
        char_dir = os.path.join(self.state.characters_dir, str(user_id))
        try:
            os.rmdir(char_dir)
        except OSError:
            pass
        return {"message": message}

    # ---- 云端角色卡（v1.1：用户主动上传，全部要求登录且仅本人可见） ----

    def _avatar_abs_path(self, rel):
        if not rel:
            return None
        return os.path.join(self.state.characters_dir, rel)

    def _write_avatar_file(self, user_id, card_id, raw):
        rel = "%d/%d.png" % (user_id, card_id)
        abs_path = os.path.join(
            self.state.characters_dir, str(user_id), "%d.png" % card_id
        )
        os.makedirs(os.path.dirname(abs_path), exist_ok=True)
        tmp_path = abs_path + ".tmp"
        with open(tmp_path, "wb") as f:
            f.write(raw)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, abs_path)
        return rel, hashlib.sha256(raw).hexdigest(), len(raw)

    def _parse_avatar_bytes(self, value):
        if not isinstance(value, str):
            raise UserApiError(400, "立绘数据格式不正确")
        text = value.strip()
        if text.startswith("data:"):
            if "," not in text:
                raise UserApiError(400, "立绘数据格式不正确")
            text = text.split(",", 1)[1].strip()
        try:
            raw = base64.b64decode(text, validate=True)
        except Exception:
            raise UserApiError(400, "立绘数据不是合法 base64")
        if len(raw) > self.state.character_max_avatar_bytes:
            limit_mb = max(1, self.state.character_max_avatar_bytes // (1024 * 1024))
            raise UserApiError(413, "立绘文件过大（最大 %dMB）" % limit_mb)
        if len(raw) < 33 or not raw.startswith(PNG_SIGNATURE) or raw[12:16] != b"IHDR":
            raise UserApiError(400, "立绘不是合法 PNG")
        width, height = struct.unpack(">II", raw[16:24])
        if width < 1 or height < 1 or width > 8192 or height > 8192:
            raise UserApiError(400, "立绘尺寸不合法")
        if b"IEND" not in raw[-32:]:
            raise UserApiError(400, "立绘不是合法 PNG")
        return raw

    def _validate_reply_settings(self, card):
        candidates = []
        if isinstance(card.get("extensions"), dict):
            candidates.append(card["extensions"])
        data = card.get("data")
        if isinstance(data, dict) and isinstance(data.get("extensions"), dict):
            candidates.append(data["extensions"])
        for ext in candidates:
            xinyu = ext.get("xinyu")
            if not isinstance(xinyu, dict):
                continue
            reply = xinyu.get("reply")
            if reply is None:
                continue
            if not isinstance(reply, dict):
                raise UserApiError(400, "角色卡回复设置格式不正确")
            if "maxSegments" in reply and reply["maxSegments"] is not None:
                value = reply["maxSegments"]
                if (
                    isinstance(value, bool)
                    or not isinstance(value, int)
                    or not (1 <= value <= 8)
                ):
                    raise UserApiError(400, "角色卡每轮回复条数需为 1-8 的整数")
            if "maxChars" in reply and reply["maxChars"] is not None:
                value = reply["maxChars"]
                if (
                    isinstance(value, bool)
                    or not isinstance(value, int)
                    or not (20 <= value <= 500)
                ):
                    raise UserApiError(400, "角色卡每条回复长度需为 20-500 的整数")

    def _validate_character_name(self, value):
        if not isinstance(value, str) or not value.strip() or len(value.strip()) > 100:
            raise UserApiError(400, "角色名称需为 1-100 个字符")
        return value.strip()

    def _validate_character_format(self, value):
        if not isinstance(value, str) or value not in CARD_FORMATS:
            raise UserApiError(400, "format 需为 v1/v2/v3/png")
        return value

    def _serialize_card(self, card):
        if not isinstance(card, dict):
            raise UserApiError(400, "card 需为 JSON 对象")
        self._validate_reply_settings(card)
        card_json = json.dumps(card, ensure_ascii=False, separators=(",", ":"))
        if len(card_json.encode("utf-8")) > self.state.character_max_card_bytes:
            limit_kb = max(1, self.state.character_max_card_bytes // 1024)
            raise UserApiError(413, "角色卡内容过大（最大 %dKB）" % limit_kb)
        return card_json

    def _owned_character(self, conn, headers, card_id):
        user = self._require_user_row(conn, headers)
        row = conn.execute(
            "SELECT * FROM user_character_cards WHERE id = ? AND user_id = ?",
            (card_id, user["id"]),
        ).fetchone()
        if row is None:
            raise UserApiError(404, "角色卡不存在")
        return user, row

    def _character_detail_data(self, row):
        try:
            card = json.loads(row["card_json"])
        except Exception:
            card = {}
        avatar_b64 = None
        rel = row["avatar_file"]
        if rel:
            path = self._avatar_abs_path(rel)
            try:
                with open(path, "rb") as f:
                    avatar_b64 = base64.b64encode(f.read()).decode("ascii")
            except OSError:
                avatar_b64 = None
        data = row_to_character_meta(row)
        data["card"] = card
        data["avatarBase64"] = avatar_b64
        return data

    def characters_list(self, headers):
        with self.state.db() as conn:
            user = self._require_user_row(conn, headers)
            rows = conn.execute(
                "SELECT * FROM user_character_cards WHERE user_id = ? "
                "ORDER BY updated_at DESC, id DESC",
                (user["id"],),
            ).fetchall()
        return {"characters": [row_to_character_meta(r) for r in rows]}

    def character_detail(self, headers, card_id):
        with self.state.db() as conn:
            _, row = self._owned_character(conn, headers, card_id)
        return self._character_detail_data(row)

    def character_avatar(self, headers, card_id):
        with self.state.db() as conn:
            _, row = self._owned_character(conn, headers, card_id)
        rel = row["avatar_file"]
        if not rel:
            raise UserApiError(404, "该角色卡没有立绘")
        path = self._avatar_abs_path(rel)
        try:
            with open(path, "rb") as f:
                return f.read()
        except OSError:
            raise UserApiError(404, "立绘文件不存在")

    def character_create(self, headers, data):
        name = self._validate_character_name(data.get("name"))
        fmt = self._validate_character_format(data.get("format", "v3"))
        card_json = self._serialize_card(data.get("card"))
        avatar_raw = None
        if data.get("avatarBase64") not in (None, ""):
            avatar_raw = self._parse_avatar_bytes(data.get("avatarBase64"))
        now = now_ts()
        with self.state.db() as conn:
            user = self._require_user_row(conn, headers)
            count = conn.execute(
                "SELECT COUNT(*) AS n FROM user_character_cards WHERE user_id = ?",
                (user["id"],),
            ).fetchone()["n"]
            if count >= self.state.character_max_cards:
                raise UserApiError(
                    400, "角色卡数量已达上限（%d 张）" % self.state.character_max_cards
                )
            if avatar_raw is not None:
                total = conn.execute(
                    "SELECT COALESCE(SUM(avatar_size), 0) AS n "
                    "FROM user_character_cards WHERE user_id = ?",
                    (user["id"],),
                ).fetchone()["n"]
                if total + len(avatar_raw) > self.state.character_max_total_avatar_bytes:
                    raise UserApiError(413, "云端立绘总容量已达上限")
            cur = conn.execute(
                "INSERT INTO user_character_cards "
                "(user_id, name, format, card_json, created_at, updated_at) "
                "VALUES (?, ?, ?, ?, ?, ?)",
                (user["id"], name, fmt, card_json, now, now),
            )
            card_id = cur.lastrowid
            if avatar_raw is not None:
                rel, sha, size = self._write_avatar_file(
                    user["id"], card_id, avatar_raw
                )
                conn.execute(
                    "UPDATE user_character_cards SET avatar_file = ?, "
                    "avatar_sha256 = ?, avatar_size = ? WHERE id = ?",
                    (rel, sha, size, card_id),
                )
            conn.commit()
            row = conn.execute(
                "SELECT * FROM user_character_cards WHERE id = ?", (card_id,)
            ).fetchone()
        return self._character_detail_data(row)

    def character_update(self, headers, card_id, data):
        revision = data.get("revision")
        if isinstance(revision, bool) or not isinstance(revision, int):
            raise UserApiError(400, "缺少或不合法的 revision")
        updates = {}
        if "name" in data:
            updates["name"] = self._validate_character_name(data.get("name"))
        if "format" in data:
            updates["format"] = self._validate_character_format(data.get("format"))
        if "card" in data:
            updates["card_json"] = self._serialize_card(data.get("card"))
        avatar_change = None  # None=不修改；"remove"=移除；bytes=替换
        if data.get("removeAvatar") is True:
            avatar_change = "remove"
        elif "avatarBase64" in data:
            if data.get("avatarBase64") in (None, ""):
                avatar_change = "remove"
            else:
                avatar_change = self._parse_avatar_bytes(data.get("avatarBase64"))
        if not updates and avatar_change is None:
            raise UserApiError(400, "没有可更新的字段")
        old_rel = None
        with self.state.db() as conn:
            user, row = self._owned_character(conn, headers, card_id)
            if row["revision"] != revision:
                raise UserApiError(409, "角色卡已被更新，请刷新后重试")
            if isinstance(avatar_change, bytes):
                total = conn.execute(
                    "SELECT COALESCE(SUM(avatar_size), 0) AS n "
                    "FROM user_character_cards WHERE user_id = ?",
                    (user["id"],),
                ).fetchone()["n"]
                old_size = row["avatar_size"] or 0
                if (
                    total - old_size + len(avatar_change)
                    > self.state.character_max_total_avatar_bytes
                ):
                    raise UserApiError(413, "云端立绘总容量已达上限")
            now = now_ts()
            old_rel = row["avatar_file"]
            if isinstance(avatar_change, bytes):
                rel, sha, size = self._write_avatar_file(
                    user["id"], card_id, avatar_change
                )
                updates["avatar_file"] = rel
                updates["avatar_sha256"] = sha
                updates["avatar_size"] = size
            elif avatar_change == "remove":
                updates["avatar_file"] = None
                updates["avatar_sha256"] = None
                updates["avatar_size"] = 0
            new_revision = row["revision"] + 1
            sets = ", ".join("%s = ?" % k for k in updates)
            params = list(updates.values())
            sql = (
                "UPDATE user_character_cards SET %srevision = ?, updated_at = ? "
                "WHERE id = ? AND user_id = ? AND revision = ?"
                % (sets + ", " if sets else "")
            )
            params += [new_revision, now, card_id, user["id"], revision]
            cur = conn.execute(sql, params)
            if cur.rowcount != 1:
                raise UserApiError(409, "角色卡已被更新，请刷新后重试")
            conn.commit()
            row = conn.execute(
                "SELECT * FROM user_character_cards WHERE id = ?", (card_id,)
            ).fetchone()
        if avatar_change == "remove" and old_rel:
            _safe_remove(self._avatar_abs_path(old_rel))
        return self._character_detail_data(row)

    def character_delete(self, headers, card_id):
        with self.state.db() as conn:
            user, row = self._owned_character(conn, headers, card_id)
            conn.execute(
                "DELETE FROM user_character_cards WHERE id = ? AND user_id = ?",
                (card_id, user["id"]),
            )
            conn.commit()
        if row["avatar_file"]:
            _safe_remove(self._avatar_abs_path(row["avatar_file"]))
        return None


# ---------- HTTP 层 ----------

class Handler(BaseHTTPRequestHandler):
    server_version = "ineermostwords-api/" + API_VERSION
    protocol_version = "HTTP/1.1"

    @property
    def api(self):
        return self.server.api

    def log_message(self, fmt, *args):
        # 只记方法、路径、状态；不记请求头/请求体，避免令牌或隐私进日志
        sys.stderr.write("[%s] %s\n" % (
            datetime.now(CN_TZ).strftime("%Y-%m-%d %H:%M:%S"),
            fmt % args,
        ))

    def client_ip(self):
        # 只信任本机 nginx 注入的 X-Real-IP / X-Forwarded-For
        real_ip = self.headers.get("X-Real-IP")
        if real_ip:
            return real_ip.strip()[:64]
        xff = self.headers.get("X-Forwarded-For")
        if xff:
            return xff.split(",")[0].strip()[:64]
        return self.client_address[0]

    def _read_json(self, max_bytes=MAX_BODY_BYTES):
        raw_len = self.headers.get("Content-Length", "0")
        try:
            length = int(raw_len)
        except ValueError:
            raise ApiError(400, "invalid_request", "Content-Length 不合法")
        if length < 0 or length > max_bytes:
            raise ApiError(413, "payload_too_large", "请求体过大")
        if length == 0:
            return {}
        raw = self.rfile.read(length)
        try:
            data = json.loads(raw.decode("utf-8"))
        except Exception:
            raise ApiError(400, "invalid_json", "请求体不是合法 JSON")
        if not isinstance(data, dict):
            raise ApiError(400, "invalid_json", "请求体需为 JSON 对象")
        return data

    def _send_cors(self):
        # 供 GitHub Pages 镜像 / 本地预览调用官方 API（无 Cookie，令牌走 Authorization 头）
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type, Accept")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
        self.send_header("Access-Control-Max-Age", "600")

    def _send_json(self, status, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self._send_cors()
        self.end_headers()
        self.wfile.write(body)

    def _send_bytes(self, status, content_type, body):
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self._send_cors()
        self.end_headers()
        self.wfile.write(body)

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Content-Length", "0")
        self._send_cors()
        self.end_headers()

    def _dispatch(self, method):
        try:
            split = urlsplit(self.path)
            path = split.path.rstrip("/") or "/"
            query = parse_qs(split.query)
            ip = self.client_ip()
            headers = self.headers
            api = self.api
            status = 200
            result = None
            user_envelope = False

            admin_row = None
            if path.startswith("/api/v1/admin/"):
                admin_row = api.require_admin_row(headers)

            m = re.fullmatch(r"/api/v1/admin/announcements/(\d+)", path)
            m_survey = re.fullmatch(r"/api/v1/admin/surveys/(\d+)/responses", path)
            m_summary = re.fullmatch(r"/api/v1/admin/surveys/(\d+)/summary", path)
            m_survey_id = re.fullmatch(r"/api/v1/admin/surveys/(\d+)", path)
            m_user = re.fullmatch(r"/api/v1/users/(\d+)", path)
            m_public_profile = re.fullmatch(r"/api/v1/user/profile/(\d+)", path)
            m_download = re.fullmatch(r"/api/v1/download/(github|gitee)", path)
            m_character_avatar = re.fullmatch(r"/api/v1/characters/(\d+)/avatar", path)
            m_character = re.fullmatch(r"/api/v1/characters/(\d+)", path)
            m_admin_user_action = re.fullmatch(
                r"/api/v1/admin/users/(\d+)/(ban|unban|mute|unmute|set-admin|remove-admin|delete)", path
            )
            m_admin_user_usage = re.fullmatch(r"/api/v1/admin/users/(\d+)/usage", path)
            m_admin_user = re.fullmatch(r"/api/v1/admin/users/(\d+)", path)

            if method == "GET" and path == "/api/v1/health":
                result = api.health()
            elif method == "POST" and path == "/api/v1/auth/send-code":
                result = api.send_code(self._read_json(), ip)
                user_envelope = True
            elif method == "POST" and path == "/api/v1/auth/register":
                result = api.register(self._read_json(), ip)
                user_envelope = True
            elif method == "POST" and path == "/api/v1/auth/login":
                result = api.login(self._read_json(), ip)
                user_envelope = True
            elif method == "POST" and path == "/api/v1/auth/reset-code":
                result = api.reset_code(self._read_json(), ip)
                user_envelope = True
            elif method == "POST" and path == "/api/v1/auth/reset-password":
                result = api.reset_password(self._read_json(), ip)
                user_envelope = True
            elif method == "GET" and path == "/api/v1/user/info":
                result = api.user_info(headers)
                user_envelope = True
            elif method == "PUT" and path == "/api/v1/user/profile":
                result = api.update_profile(headers, self._read_json())
                user_envelope = True
            elif method == "PUT" and path == "/api/v1/user/password":
                result = api.change_password(headers, self._read_json())
                user_envelope = True
            elif method == "POST" and path == "/api/v1/user/email-code":
                result = api.send_bind_email_code(headers, self._read_json())
                user_envelope = True
            elif method == "POST" and path == "/api/v1/user/email":
                result = api.bind_email(headers, self._read_json())
                user_envelope = True
            elif m_public_profile and method == "GET":
                result = api.public_user_profile(int(m_public_profile.group(1)))
                user_envelope = True
            elif m_download and method == "GET":
                result = api.download_link(m_download.group(1), headers)
                user_envelope = True
            elif method == "GET" and path == "/api/v1/characters":
                result = api.characters_list(headers)
                user_envelope = True
            elif method == "POST" and path == "/api/v1/characters":
                result = api.character_create(
                    headers, self._read_json(MAX_CHARACTER_BODY_BYTES)
                )
                user_envelope = True
            elif m_character_avatar and method == "GET":
                avatar_bytes = api.character_avatar(
                    headers, int(m_character_avatar.group(1))
                )
                self._send_bytes(200, "image/png", avatar_bytes)
                return
            elif m_character and method == "GET":
                result = api.character_detail(headers, int(m_character.group(1)))
                user_envelope = True
            elif m_character and method == "PUT":
                result = api.character_update(
                    headers,
                    int(m_character.group(1)),
                    self._read_json(MAX_CHARACTER_BODY_BYTES),
                )
                user_envelope = True
            elif m_character and method == "DELETE":
                result = api.character_delete(headers, int(m_character.group(1)))
                user_envelope = True
            elif m_user and method == "GET":
                result = api.get_user(int(m_user.group(1)))
            elif method == "GET" and path == "/api/v1/announcements":
                result = api.public_announcements(query)
            elif method == "GET" and path == "/api/v1/survey/active":
                result = api.active_survey(query, headers)
            elif method == "POST" and path == "/api/v1/survey/response":
                status, result = api.submit_survey(self._read_json(), ip, headers)
            elif method == "POST" and path == "/api/v1/usage/heartbeat":
                result = api.usage_heartbeat(headers, self._read_json(), ip)
            elif method == "GET" and path == "/api/v1/admin/overview":
                result = api.admin_overview(query)
            elif method == "GET" and path == "/api/v1/admin/users":
                result = api.admin_users(query)
            elif m_admin_user_usage and method == "GET":
                result = api.admin_user_usage(int(m_admin_user_usage.group(1)), query)
            elif m_admin_user and method == "GET":
                result = api.admin_user_detail(int(m_admin_user.group(1)))
            elif m_admin_user_action and method == "POST":
                result = api.admin_user_action(
                    admin_row, int(m_admin_user_action.group(1)), m_admin_user_action.group(2), query
                )
            elif method == "GET" and path == "/api/v1/admin/announcements":
                result = api.admin_list_announcements()
            elif method == "POST" and path == "/api/v1/admin/announcements":
                status, result = api.admin_create_announcement(self._read_json())
            elif m and method == "PATCH":
                result = api.admin_update_announcement(int(m.group(1)), self._read_json())
            elif m and method == "DELETE":
                result = api.admin_delete_announcement(int(m.group(1)))
            elif method == "GET" and path == "/api/v1/admin/surveys":
                result = api.admin_list_surveys()
            elif method == "POST" and path == "/api/v1/admin/surveys":
                status, result = api.admin_create_survey(self._read_json())
            elif m_survey_id and method == "PATCH":
                result = api.admin_update_survey(int(m_survey_id.group(1)), self._read_json())
            elif m_survey and method == "GET":
                result = api.admin_survey_responses(int(m_survey.group(1)), query)
            elif m_summary and method == "GET":
                result = api.admin_survey_summary(int(m_summary.group(1)))
            else:
                raise ApiError(404, "not_found", "接口不存在")

            if user_envelope:
                self._send_json(200, {"code": 200, "message": "success", "data": result})
            else:
                self._send_json(status, result)
        except UserApiError as e:
            self._send_json(e.status, {"code": e.status, "message": e.message, "data": None})
        except ApiError as e:
            self._send_json(e.status, {"error": {"code": e.code, "message": e.message}})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception:
            sys.stderr.write("[error] unhandled exception on %s %s\n" % (method, self.path))
            import traceback
            traceback.print_exc(file=sys.stderr)
            try:
                self._send_json(500, {"error": {"code": "server_error", "message": "服务器内部错误"}})
            except Exception:
                pass

    def do_GET(self):
        self._dispatch("GET")

    def do_POST(self):
        self._dispatch("POST")

    def do_PATCH(self):
        self._dispatch("PATCH")

    def do_PUT(self):
        self._dispatch("PUT")

    def do_DELETE(self):
        self._dispatch("DELETE")


def create_server(
    db_path,
    host="127.0.0.1",
    port=8787,
    jwt_secret=None,
    mailer=None,
    jwt_expiration=None,
    ip_geolocator=None,
):
    state = AppState(
        db_path,
        jwt_secret=jwt_secret,
        mailer=mailer,
        jwt_expiration=jwt_expiration,
        ip_geolocator=ip_geolocator,
    )
    server = ThreadingHTTPServer((host, port), Handler)
    server.daemon_threads = True
    server.api = Api(state)
    return server


def main():
    db_path = os.environ.get("INNERMOSTWORDS_DB", os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "ineermostwords.db"))
    host = os.environ.get("INNERMOSTWORDS_HOST", "127.0.0.1")
    port = int(os.environ.get("INNERMOSTWORDS_PORT", "8787"))
    server = create_server(db_path, host, port)
    sys.stderr.write("ineermostwords-api %s listening on http://%s:%d (db=%s)\n" % (API_VERSION, host, port, db_path))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
