#!/usr/bin/env python3
"""心语后台 API 单元/集成测试（仅依赖标准库）。运行：python -m unittest -v test_app.py"""

import json
import os
import sqlite3
import sys
import tempfile
import threading
import unittest
from unittest import mock
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import app as backend  # noqa: E402

JWT_SECRET = "test-jwt-secret"


class ApiTestCase(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.db_path = os.path.join(self.tmpdir.name, "test.db")
        self.sent = []
        self.server = backend.create_server(
            self.db_path, "127.0.0.1", 0,
            jwt_secret=JWT_SECRET,
            mailer=lambda email, code: self.sent.append((email, code)),
        )
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = "http://127.0.0.1:%d" % self.port
        self._admin_ctx = None
        self.no_auto_admin = False
        # 管理端 IP 省份解析默认使用本地假实现，避免测试访问外部网络。
        self.ip_geo_map = {}
        self.ip_geo_calls = []
        self.server.api.state.ip_geolocator = self._fake_ip_geolocator

    def _fake_ip_geolocator(self, ips):
        self.ip_geo_calls.append(list(ips))
        return {ip: self.ip_geo_map[ip] for ip in ips if ip in self.ip_geo_map}

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)
        self.tmpdir.cleanup()

    def request(self, method, path, body=None, headers=None):
        url = self.base + path
        data = None
        hdrs = {"Accept": "application/json"}
        if body is not None:
            data = json.dumps(body).encode("utf-8")
            hdrs["Content-Type"] = "application/json"
        if headers:
            hdrs.update(headers)
        # 测试便利：管理接口默认带上测试管理员身份；专门测权限时置 no_auto_admin
        if path.startswith("/api/v1/admin/") and not self.no_auto_admin and "Authorization" not in hdrs:
            hdrs.update(self.get_admin_auth()["auth"])
        req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status, json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            raw = e.read().decode("utf-8")
            try:
                payload = json.loads(raw)
            except Exception:
                payload = {"raw": raw}
            return e.code, payload

    def get_raw(self, path, headers=None):
        req = urllib.request.Request(self.base + path, headers=headers or {})
        try:
            with urllib.request.urlopen(req, timeout=10) as resp:
                return resp.status, resp.headers.get("Content-Type"), resp.read()
        except urllib.error.HTTPError as e:
            return e.code, e.headers.get("Content-Type"), e.read()

    def register_auth(self, username, email=None):
        email = email or (username + "@example.com")
        code, data = self.register_user(username=username, email=email)
        self.assertEqual(code, 200, data)
        return data["data"]["user"]["id"], self.auth(data["data"]["token"])

    TINY_PNG_B64 = (
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk"
        "+A8AAQUBAScY42YAAAAASUVORK5CYII="
    )

    def character_payload(self, name="小雨", fmt="v3", card=None, avatar=True):
        if card is None:
            card = {
                "spec": "chara_card_v3",
                "data": {
                    "name": name,
                    "description": "银发",
                    "extensions": {
                        "xinyu": {
                            "format": 1,
                            "profile": {},
                            "reply": {"maxSegments": 2, "maxChars": 120},
                        }
                    },
                },
            }
        payload = {"name": name, "format": fmt, "card": card}
        if avatar:
            payload["avatarBase64"] = self.TINY_PNG_B64
        return payload

    def insert_code(self, email, code="123456"):
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            conn.execute(
                "INSERT INTO email_verification (email, code, expire_time, used, created_at) "
                "VALUES (?, ?, ?, 0, ?)",
                (email.lower(), code, backend.now_ts() + 300, backend.now_ts()),
            )
        return code

    def clear_codes(self, email):
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            conn.execute("DELETE FROM email_verification WHERE email = ?", (email.lower(),))

    def register_user(self, username="alice", password="password123",
                      email="alice@example.com", code="123456"):
        self.insert_code(email, code)
        return self.request("POST", "/api/v1/auth/register", {
            "username": username, "password": password, "email": email, "code": code,
        })

    def auth(self, token):
        return {"Authorization": "Bearer " + token}

    def get_admin_auth(self):
        """懒创建一级管理员 admin（role=1），返回 token 与 auth 头。"""
        if self._admin_ctx is None:
            code, data = self.register_user(
                username="admin", password="adminpass123", email="admin@example.com"
            )
            self.assertEqual(code, 200, data)
            uid = data["data"]["user"]["id"]
            token = data["data"]["token"]
            with backend.ClosingConn(backend.connect(self.db_path)) as conn:
                conn.execute("UPDATE users SET role = 1 WHERE id = ?", (uid,))
            self._admin_ctx = {"id": uid, "token": token, "auth": self.auth(token)}
        return self._admin_ctx

    def get_user_id(self, username):
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            row = conn.execute("SELECT id FROM users WHERE username = ?", (username,)).fetchone()
        return row["id"] if row else None

    # ---------- 基础 ----------

    def test_health(self):
        code, data = self.request("GET", "/api/v1/health")
        self.assertEqual(code, 200)
        self.assertTrue(data["ok"])
        self.assertEqual(data["service"], "ineermostwords-api")

    def test_unknown_route(self):
        code, data = self.request("GET", "/api/v1/nope")
        self.assertEqual(code, 404)
        self.assertEqual(data["error"]["code"], "not_found")

    # ---------- 用户系统（对齐 youdazi） ----------

    def test_send_code_and_register_flow(self):
        code, data = self.request("POST", "/api/v1/auth/send-code", {"email": "Alice@Example.com"})
        self.assertEqual(code, 200)
        self.assertEqual(data, {"code": 200, "message": "success", "data": None})
        self.assertEqual(len(self.sent), 1)
        self.assertEqual(self.sent[0][0], "alice@example.com")
        sent_code = self.sent[0][1]
        self.assertEqual(len(sent_code), 6)
        self.assertTrue(sent_code.isdigit())

        # 60 秒内重复发送被拒
        code, data = self.request("POST", "/api/v1/auth/send-code", {"email": "alice@example.com"})
        self.assertEqual(code, 400)
        self.assertEqual(data["code"], 400)
        self.assertIn("频繁", data["message"])

        # 验证码错误
        code, data = self.request("POST", "/api/v1/auth/register", {
            "username": "alice", "password": "password123",
            "email": "alice@example.com", "code": "000000",
        })
        self.assertEqual(code, 400)
        self.assertEqual(data["message"], "验证码错误或已过期")

        # 正确注册：返回 token + user
        code, data = self.request("POST", "/api/v1/auth/register", {
            "username": "alice", "password": "password123",
            "email": "alice@example.com", "code": sent_code,
        })
        self.assertEqual(code, 200)
        self.assertEqual(data["message"], "success")
        payload = data["data"]
        self.assertIn("token", payload)
        self.assertEqual(payload["token"].count("."), 2)
        user = payload["user"]
        self.assertEqual(user["username"], "alice")
        self.assertEqual(user["nickname"], "alice")
        self.assertEqual(user["email"], "alice@example.com")
        self.assertEqual(user["emailVerified"], 1)
        self.assertEqual(user["role"], 0)
        self.assertNotIn("password", user)
        self.assertNotIn("password_hash", user)

        # 验证码一次性：同一码再次注册失败
        code, data = self.request("POST", "/api/v1/auth/register", {
            "username": "alice2", "password": "password123",
            "email": "alice@example.com", "code": sent_code,
        })
        self.assertEqual(code, 400)

    def test_register_duplicates_and_validation(self):
        self.register_user(email="alice@example.com")
        # 用户名重复
        self.insert_code("other@example.com")
        code, data = self.request("POST", "/api/v1/auth/register", {
            "username": "ALICE", "password": "password123",
            "email": "other@example.com", "code": "123456",
        })
        self.assertEqual(code, 400)
        self.assertEqual(data["message"], "用户名已存在")
        # 邮箱重复
        self.insert_code("alice@example.com")
        code, data = self.request("POST", "/api/v1/auth/register", {
            "username": "bob", "password": "password123",
            "email": "alice@example.com", "code": "123456",
        })
        self.assertEqual(code, 400)
        self.assertEqual(data["message"], "该邮箱已被注册")
        # 校验
        self.insert_code("x@example.com")
        for body in [
            {"username": "a", "password": "password123", "email": "x@example.com", "code": "123456"},
            {"username": "goodname", "password": "123", "email": "x@example.com", "code": "123456"},
            {"username": "goodname", "password": "password123", "email": "bad-email", "code": "123456"},
            {"username": "goodname", "password": "password123", "email": "x@example.com", "code": "123"},
        ]:
            code, data = self.request("POST", "/api/v1/auth/register", body)
            self.assertEqual(code, 400, body)
        # 中文用户名可以
        code, data = self.register_user(username="心语用户", email="cn@example.com")
        self.assertEqual(code, 200)

    def test_default_login_token_expiration_is_one_month(self):
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("INNERMOSTWORDS_JWT_EXPIRATION", None)
            state = backend.AppState(self.db_path, jwt_secret=JWT_SECRET)
        self.assertEqual(state.jwt_expiration, 30 * 24 * 60 * 60)

    def test_login_and_jwt_info(self):
        code, data = self.register_user()
        token = data["data"]["token"]

        code, data = self.request("GET", "/api/v1/user/info", headers=self.auth(token))
        self.assertEqual(code, 200)
        self.assertEqual(data["data"]["username"], "alice")
        self.assertEqual(data["data"]["email"], "alice@example.com")

        # 无令牌 / 伪造令牌
        code, data = self.request("GET", "/api/v1/user/info")
        self.assertEqual(code, 401)
        self.assertEqual(data["code"], 401)
        code, data = self.request("GET", "/api/v1/user/info", headers=self.auth("abc.def.ghi"))
        self.assertEqual(code, 401)

        # 过期令牌
        expired = backend.generate_token(1, "alice", 0, JWT_SECRET, -10)
        code, data = self.request("GET", "/api/v1/user/info", headers=self.auth(expired))
        self.assertEqual(code, 401)

        # 登录（用户名或邮箱）
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice", "password": "password123"})
        self.assertEqual(code, 200)
        self.assertEqual(data["data"]["user"]["username"], "alice")
        self.assertIsNotNone(data["data"]["user"]["id"])
        login_token = data["data"]["token"]
        self.assertEqual(login_token.count("."), 2)
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice@example.com", "password": "password123"})
        self.assertEqual(code, 200)
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice", "password": "wrongpass"})
        self.assertEqual(code, 400)
        self.assertEqual(data["message"], "用户名或密码错误")

        # 封禁用户
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            conn.execute("UPDATE users SET banned = 1 WHERE username = 'alice'")
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice", "password": "password123"})
        self.assertEqual(code, 400)
        self.assertIn("封禁", data["message"])

    def test_reset_password(self):
        self.register_user()
        code, data = self.request("POST", "/api/v1/auth/reset-code", {"email": "nobody@example.com"})
        self.assertEqual(code, 400)
        self.assertEqual(data["message"], "该邮箱还没有注册")

        # 注册时的验证码还在 60 秒冷却内，清掉后再发找回密码验证码
        self.clear_codes("alice@example.com")
        code, data = self.request("POST", "/api/v1/auth/reset-code", {"email": "alice@example.com"})
        self.assertEqual(code, 200)
        code_sent = self.sent[-1][1]

        code, data = self.request("POST", "/api/v1/auth/reset-password", {
            "email": "alice@example.com", "code": "000000", "newPassword": "newpass123",
        })
        self.assertEqual(code, 400)
        code, data = self.request("POST", "/api/v1/auth/reset-password", {
            "email": "alice@example.com", "code": code_sent, "newPassword": "123",
        })
        self.assertEqual(code, 400)
        code, data = self.request("POST", "/api/v1/auth/reset-password", {
            "email": "alice@example.com", "code": code_sent, "newPassword": "newpass123",
        })
        self.assertEqual(code, 200)
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice", "password": "password123"})
        self.assertEqual(code, 400)
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice", "password": "newpass123"})
        self.assertEqual(code, 200)

    def test_profile_and_public_profile(self):
        code, data = self.register_user()
        token = data["data"]["token"]
        uid = data["data"]["user"]["id"]
        code, data = self.request("PUT", "/api/v1/user/profile", {
            "nickname": "小语", "gender": 2, "age": 20,
            "description": "喜欢角色扮演", "avatar": "https://example.com/a.png",
        }, headers=self.auth(token))
        self.assertEqual(code, 200)
        user = data["data"]
        self.assertEqual(user["nickname"], "小语")
        self.assertEqual(user["gender"], 2)
        self.assertEqual(user["age"], 20)
        self.assertEqual(user["description"], "喜欢角色扮演")
        self.assertEqual(user["avatar"], "https://example.com/a.png")

        code, data = self.request("PUT", "/api/v1/user/profile", {"gender": 5}, headers=self.auth(token))
        self.assertEqual(code, 400)
        code, data = self.request("PUT", "/api/v1/user/profile", {"nickname": ""}, headers=self.auth(token))
        self.assertEqual(code, 400)

        code, data = self.request("GET", "/api/v1/user/profile/%d" % uid)
        self.assertEqual(code, 200)
        pub = data["data"]
        self.assertEqual(pub["nickname"], "小语")
        self.assertNotIn("email", pub)
        self.assertNotIn("username", pub)
        code, data = self.request("GET", "/api/v1/user/profile/99999")
        self.assertEqual(code, 400)

    def test_bind_email_and_change_password(self):
        code, data = self.register_user(email="old@example.com")
        token = data["data"]["token"]

        code, data = self.request("POST", "/api/v1/user/email-code", {"email": "new@example.com"},
                                  headers=self.auth(token))
        self.assertEqual(code, 200)
        bind_code = self.sent[-1][1]

        code, data = self.request("POST", "/api/v1/user/email", {
            "email": "new@example.com", "code": bind_code, "password": "wrongpass",
        }, headers=self.auth(token))
        self.assertEqual(code, 400)
        self.assertEqual(data["message"], "当前密码不正确")

        code, data = self.request("POST", "/api/v1/user/email", {
            "email": "new@example.com", "code": bind_code, "password": "password123",
        }, headers=self.auth(token))
        self.assertEqual(code, 200)
        self.assertEqual(data["data"]["email"], "new@example.com")
        self.assertEqual(data["data"]["emailVerified"], 1)

        # 修改密码：给当前绑定邮箱发验证码（用 reset-code）
        self.clear_codes("new@example.com")
        code, data = self.request("POST", "/api/v1/auth/reset-code", {"email": "new@example.com"})
        self.assertEqual(code, 200)
        pwd_code = self.sent[-1][1]
        code, data = self.request("PUT", "/api/v1/user/password", {
            "oldPassword": "wrongpass", "emailCode": pwd_code, "newPassword": "newpass123",
        }, headers=self.auth(token))
        self.assertEqual(code, 400)
        # 原密码错时也在校验验证码前返回，码未消耗；清掉重新发避免 60 秒冷却
        self.clear_codes("new@example.com")
        code, data = self.request("POST", "/api/v1/auth/reset-code", {"email": "new@example.com"})
        pwd_code = self.sent[-1][1]
        code, data = self.request("PUT", "/api/v1/user/password", {
            "oldPassword": "password123", "emailCode": pwd_code, "newPassword": "password123",
        }, headers=self.auth(token))
        self.assertEqual(code, 400)
        self.assertIn("不能与原密码相同", data["message"])
        self.clear_codes("new@example.com")
        code, data = self.request("POST", "/api/v1/auth/reset-code", {"email": "new@example.com"})
        pwd_code = self.sent[-1][1]
        code, data = self.request("PUT", "/api/v1/user/password", {
            "oldPassword": "password123", "emailCode": pwd_code, "newPassword": "newpass123",
        }, headers=self.auth(token))
        self.assertEqual(code, 200)
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "alice", "password": "newpass123"})
        self.assertEqual(code, 200)

    def test_password_hash_and_schema(self):
        self.register_user(password="super-secret-pw")
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            row = conn.execute("SELECT password_hash, nickname, email_verified FROM users WHERE username='alice'").fetchone()
            tables = {r["name"] for r in conn.execute(
                "SELECT name FROM sqlite_master WHERE type='table'"
            ).fetchall()}
            cols = {r["name"] for r in conn.execute("PRAGMA table_info(users)").fetchall()}
        self.assertTrue(row["password_hash"].startswith("pbkdf2_sha256$"))
        self.assertNotIn("super-secret-pw", row["password_hash"])
        self.assertEqual(row["nickname"], "alice")
        self.assertEqual(row["email_verified"], 1)
        for t in ("users", "email_verification", "surveys", "survey_responses", "usage_sessions", "announcements"):
            self.assertIn(t, tables)
        self.assertNotIn("sessions", tables)
        for c in ("avatar", "gender", "age", "description", "role", "banned", "updated_at"):
            self.assertIn(c, cols)

    def test_legacy_user_table_migration(self):
        path = os.path.join(self.tmpdir.name, "legacy.db")
        conn = sqlite3.connect(path)
        conn.execute(
            "CREATE TABLE users (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL UNIQUE, "
            "email TEXT UNIQUE, password_hash TEXT NOT NULL, created_at INTEGER NOT NULL, "
            "last_login_at INTEGER, status TEXT NOT NULL DEFAULT 'active')"
        )
        conn.execute("CREATE TABLE sessions (token_hash TEXT PRIMARY KEY, user_id INTEGER)")
        conn.execute("INSERT INTO users (username, password_hash, created_at) VALUES ('old', 'x', 1)")
        conn.commit()
        conn.close()
        backend.init_db(path)
        with backend.ClosingConn(backend.connect(path)) as conn:
            cols = {r["name"] for r in conn.execute("PRAGMA table_info(users)").fetchall()}
            tables = {r["name"] for r in conn.execute(
                "SELECT name FROM sqlite_master WHERE type='table'"
            ).fetchall()}
            old = conn.execute("SELECT * FROM users WHERE username='old'").fetchone()
        self.assertIn("avatar", cols)
        self.assertIn("banned", cols)
        self.assertIn("email_verification", tables)
        self.assertNotIn("sessions", tables)
        self.assertEqual(old["nickname"], "old")

    def test_mail_failure_rolls_back_code(self):
        def failing_mailer(email, code):
            raise RuntimeError("smtp down")
        server = backend.create_server(
            os.path.join(self.tmpdir.name, "mail.db"), "127.0.0.1", 0,
            jwt_secret=JWT_SECRET, mailer=failing_mailer,
        )
        port = server.server_address[1]
        t = threading.Thread(target=server.serve_forever, daemon=True)
        t.start()
        try:
            req = urllib.request.Request(
                "http://127.0.0.1:%d/api/v1/auth/send-code" % port,
                data=json.dumps({"email": "a@example.com"}).encode(),
                headers={"Content-Type": "application/json"}, method="POST",
            )
            try:
                urllib.request.urlopen(req, timeout=5)
                self.fail("should fail")
            except urllib.error.HTTPError as e:
                self.assertEqual(e.code, 400)
                body = json.loads(e.read().decode())
                self.assertEqual(body["message"], "邮件发送失败，请稍后重试")
            with backend.ClosingConn(backend.connect(os.path.join(self.tmpdir.name, "mail.db"))) as conn:
                cnt = conn.execute("SELECT COUNT(*) AS c FROM email_verification").fetchone()["c"]
            self.assertEqual(cnt, 0)
        finally:
            server.shutdown()
            server.server_close()
            t.join(timeout=5)

    def test_download_requires_login(self):
        code, data = self.request("GET", "/api/v1/download/gitee")
        self.assertEqual(code, 401)
        self.assertEqual(data["code"], 401)
        code, reg = self.register_user()
        auth = self.auth(reg["data"]["token"])
        code, data = self.request("GET", "/api/v1/download/gitee", headers=auth)
        self.assertEqual(code, 200)
        self.assertEqual(data["code"], 200)
        self.assertIn("gitee.com/phantexdream/ineermost_words/releases", data["data"]["url"])
        code, data = self.request("GET", "/api/v1/download/github", headers=auth)
        self.assertEqual(code, 200)
        self.assertIn("github.com/adcoof/ineermost_words/releases", data["data"]["url"])

    # ---------- 公告（管理端需管理员） ----------

    def test_announcements_lifecycle(self):
        code, data = self.request("GET", "/api/v1/announcements")
        self.assertEqual(code, 200)
        self.assertEqual(data["announcements"], [])

        code, ann = self.request(
            "POST", "/api/v1/admin/announcements",
            {"title": "欢迎使用心语", "body": "第一版公告", "level": "info", "pinned": True},
        )
        self.assertEqual(code, 201)
        ann_id = ann["id"]

        code, data = self.request("GET", "/api/v1/announcements")
        self.assertEqual(len(data["announcements"]), 1)
        self.assertEqual(data["announcements"][0]["title"], "欢迎使用心语")
        self.assertTrue(data["announcements"][0]["pinned"])

        code, ann = self.request(
            "PATCH", "/api/v1/admin/announcements/%d" % ann_id,
            {"title": "维护通知", "level": "maintenance", "active": False},
        )
        self.assertEqual(code, 200)
        self.assertFalse(ann["active"])
        self.assertEqual(ann["body"], "第一版公告")
        code, data = self.request("GET", "/api/v1/announcements")
        self.assertEqual(data["announcements"], [])

        code, data = self.request("GET", "/api/v1/admin/announcements")
        self.assertEqual(len(data["announcements"]), 1)

        code, data = self.request("DELETE", "/api/v1/admin/announcements/%d" % ann_id)
        self.assertEqual(code, 200)
        code, data = self.request("DELETE", "/api/v1/admin/announcements/%d" % ann_id)
        self.assertEqual(code, 404)

    def test_announcement_targeting_platform_and_version(self):
        now = backend.now_ts()
        code, _ = self.request(
            "POST", "/api/v1/admin/announcements",
            {"title": "安卓专属", "body": "x", "platform": "android",
             "min_version": "2.2.0", "max_version": "2.3.0"},
        )
        self.assertEqual(code, 201)
        code, _ = self.request(
            "POST", "/api/v1/admin/announcements",
            {"title": "未来生效", "body": "x", "start_at": now + 3600},
        )
        self.assertEqual(code, 201)
        code, _ = self.request(
            "POST", "/api/v1/admin/announcements",
            {"title": "已过期", "body": "x", "end_at": now - 10},
        )
        self.assertEqual(code, 201)

        code, data = self.request("GET", "/api/v1/announcements?platform=android&version=2.2.1")
        titles = [a["title"] for a in data["announcements"]]
        self.assertEqual(titles, ["安卓专属"])
        code, data = self.request("GET", "/api/v1/announcements?platform=android&version=2.1.9")
        self.assertEqual(data["announcements"], [])
        code, data = self.request("GET", "/api/v1/announcements?platform=ios&version=2.2.1")
        self.assertEqual(data["announcements"], [])
        code, data = self.request("GET", "/api/v1/announcements?platform=android")
        self.assertEqual(data["announcements"], [])

    def test_announcement_validation(self):
        code, _ = self.request("POST", "/api/v1/admin/announcements", {"title": "", "body": "b"})
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/admin/announcements",
            {"title": "t", "body": "b", "min_version": "abc"},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/admin/announcements",
            {"title": "t", "body": "b", "min_version": "2.0.0", "max_version": "1.0.0"},
        )
        self.assertEqual(code, 400)

    # ---------- 问卷 ----------

    def _create_survey(self):
        questions = [
            {"id": "willingness", "type": "single", "title": "付费意愿",
             "options": ["愿意", "不愿意"], "required": True},
            {"id": "features", "type": "multi", "title": "想要的功能",
             "options": ["云同步", "语音", "桌宠"], "required": False},
            {"id": "comment", "type": "text", "title": "建议", "max_length": 20, "required": False},
            {"id": "score", "type": "rating", "title": "满意度", "min": 1, "max": 5, "required": False},
        ]
        code, survey = self.request(
            "POST", "/api/v1/admin/surveys",
            {"title": "意愿调查", "description": "匿名", "questions": questions},
        )
        self.assertEqual(code, 201)
        return survey["id"]

    def test_survey_flow_anonymous_and_jwt(self):
        survey_id = self._create_survey()
        code, data = self.request("GET", "/api/v1/survey/active?install_id=install-abc-123")
        self.assertEqual(code, 200)
        self.assertEqual(data["survey"]["id"], survey_id)
        self.assertFalse(data["survey"]["submitted"])

        code, data = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123",
             "answers": {"willingness": "愿意", "features": ["云同步", "语音"], "comment": "加油", "score": 5}},
        )
        self.assertEqual(code, 201)
        code, data = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123",
             "answers": {"willingness": "愿意"}},
        )
        self.assertEqual(code, 409)
        code, data = self.request("GET", "/api/v1/survey/active?install_id=install-abc-123")
        self.assertTrue(data["survey"]["submitted"])

        # 登录用户（JWT）提交，不需要传 user_id
        code, reg = self.register_user()
        token = reg["data"]["token"]
        code, data = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "answers": {"willingness": "不愿意"}},
            headers=self.auth(token),
        )
        self.assertEqual(code, 201)
        code, data = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "answers": {"willingness": "不愿意"}},
            headers=self.auth(token),
        )
        self.assertEqual(code, 409)
        code, data = self.request("GET", "/api/v1/survey/active?install_id=install-abc-123",
                                  headers=self.auth(token))
        self.assertTrue(data["survey"]["submitted"])

        code, summary = self.request("GET", "/api/v1/admin/surveys/%d/summary" % survey_id)
        self.assertEqual(code, 200)
        self.assertEqual(summary["total_responses"], 2)
        q = {item["id"]: item for item in summary["questions"]}
        self.assertEqual(q["willingness"]["counts"], {"愿意": 1, "不愿意": 1})
        self.assertEqual(q["features"]["counts"], {"云同步": 1, "语音": 1, "桌宠": 0})
        self.assertEqual(q["score"]["average"], 5.0)
        self.assertEqual(q["comment"]["sample"], ["加油"])

        code, data = self.request("GET", "/api/v1/admin/surveys/%d/responses" % survey_id)
        self.assertEqual(data["total"], 2)

    def test_survey_validation(self):
        survey_id = self._create_survey()
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123", "answers": {}},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123", "answers": {"willingness": "随便"}},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123",
             "answers": {"willingness": "愿意", "comment": "x" * 21}},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123",
             "answers": {"willingness": "愿意", "score": 6}},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "answers": {"willingness": "愿意"}},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": 9999, "install_id": "install-abc-123", "answers": {"willingness": "愿意"}},
        )
        self.assertEqual(code, 404)

    def test_survey_closed_hidden(self):
        survey_id = self._create_survey()
        code, _ = self.request("PATCH", "/api/v1/admin/surveys/%d" % survey_id, {"active": False})
        self.assertEqual(code, 200)
        code, data = self.request("GET", "/api/v1/survey/active")
        self.assertIsNone(data["survey"])
        code, _ = self.request(
            "POST", "/api/v1/survey/response",
            {"survey_id": survey_id, "install_id": "install-abc-123", "answers": {"willingness": "愿意"}},
        )
        self.assertEqual(code, 404)

    # ---------- 使用统计 ----------

    def test_usage_heartbeat_accumulates_duration(self):
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-001",
             "event": "start", "app_version": "2.2.1", "platform": "android"},
        )
        self.assertEqual(code, 200)
        self.assertEqual(data["duration_seconds"], 0)

        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            conn.execute(
                "UPDATE usage_sessions SET last_seen_at = last_seen_at - 60 WHERE session_id = 'session-001'"
            )
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-001",
             "event": "heartbeat", "app_version": "2.2.1", "platform": "android"},
        )
        self.assertEqual(code, 200)
        self.assertIn(data["duration_seconds"], (60, 61))
        d1 = data["duration_seconds"]

        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            conn.execute(
                "UPDATE usage_sessions SET last_seen_at = last_seen_at - 3600 WHERE session_id = 'session-001'"
            )
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-001",
             "event": "end", "app_version": "2.2.1", "platform": "android"},
        )
        self.assertEqual(code, 200)
        self.assertIn(data["duration_seconds"], (d1 + 300, d1 + 301))
        d2 = data["duration_seconds"]

        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            conn.execute(
                "UPDATE usage_sessions SET last_seen_at = last_seen_at - 100 WHERE session_id = 'session-001'"
            )
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-001", "event": "heartbeat"},
        )
        self.assertEqual(data["duration_seconds"], d2)

        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            row = conn.execute("SELECT ip, app_version, platform FROM usage_sessions").fetchone()
        self.assertEqual(row["ip"], "127.0.0.1")
        self.assertEqual(row["app_version"], "2.2.1")
        self.assertEqual(row["platform"], "android")

    def test_usage_heartbeat_links_user_and_respects_x_real_ip(self):
        code, reg = self.register_user()
        token = reg["data"]["token"]
        user_id = reg["data"]["user"]["id"]
        headers = {"X-Real-IP": "203.0.113.9"}
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-002", "event": "start"},
            headers=dict(headers, **self.auth(token)),
        )
        self.assertEqual(code, 200)
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            row = conn.execute("SELECT user_id, ip FROM usage_sessions WHERE session_id='session-002'").fetchone()
        self.assertEqual(row["user_id"], user_id)
        self.assertEqual(row["ip"], "203.0.113.9")

        # 兼容没有令牌时回传 user_id
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-003", "event": "start",
             "user_id": user_id},
        )
        self.assertEqual(code, 200)
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            row = conn.execute("SELECT user_id FROM usage_sessions WHERE session_id='session-003'").fetchone()
        self.assertEqual(row["user_id"], user_id)

    def test_usage_validation(self):
        code, _ = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "short", "session_id": "session-001", "event": "start"},
        )
        self.assertEqual(code, 400)
        code, _ = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-001", "event": "boom"},
        )
        self.assertEqual(code, 400)

    def test_usage_ignores_sensitive_extra_fields(self):
        code, data = self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-004", "event": "start",
             "api_key": "sk-secret-should-not-store", "messages": [{"content": "secret chat"}],
             "app_version": "2.2.1", "platform": "android"},
        )
        self.assertEqual(code, 200)
        with open(self.db_path, "rb") as f:
            raw = f.read()
        wal = self.db_path + "-wal"
        if os.path.exists(wal):
            with open(wal, "rb") as f:
                raw += f.read()
        self.assertNotIn(b"sk-secret-should-not-store", raw)
        self.assertNotIn(b"secret chat", raw)

    # ---------- 管理统计（无需令牌） ----------

    def test_admin_overview_and_users(self):
        self.register_user()
        self.request(
            "POST", "/api/v1/usage/heartbeat",
            {"install_id": "install-abc-123", "session_id": "session-001", "event": "start",
             "app_version": "2.2.1", "platform": "android"},
        )
        code, stats = self.request("GET", "/api/v1/admin/overview?days=7")
        self.assertEqual(code, 200)
        # alice + 懒创建的测试管理员 admin
        self.assertEqual(stats["totals"]["users"], 2)
        self.assertEqual(stats["totals"]["installs"], 1)
        self.assertEqual(stats["totals"]["active_installs"], 1)
        self.assertEqual(stats["totals"]["sessions"], 1)
        self.assertEqual(len(stats["daily"]), 7)

        code, users = self.request("GET", "/api/v1/admin/users")
        self.assertEqual(code, 200)
        self.assertEqual(users["total"], 2)
        self.assertEqual(users["size"], 10)
        self.assertEqual(users["current"], 1)
        names = [u["username"] for u in users["records"]]
        self.assertIn("alice", names)
        self.assertIn("admin", names)

        code, data = self.request("GET", "/api/v1/admin/overview?days=abc")
        self.assertEqual(code, 400)

    def test_admin_overview_avg_duration_per_user(self):
        now = backend.now_ts()
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            rows = [
                ("install-user-a", "sess-a1", now - 200, now - 100, 600),
                ("install-user-a", "sess-a2", now - 100, now, 100),
                ("install-user-b", "sess-b1", now - 150, now - 50, 300),
            ]
            for install, sess, started, seen, dur in rows:
                conn.execute(
                    "INSERT INTO usage_sessions (install_id, session_id, started_at, last_seen_at, "
                    "ended_at, duration_seconds, ip, platform) VALUES (?, ?, ?, ?, ?, ?, '1.2.3.4', 'android')",
                    (install, sess, started, seen, seen, dur),
                )
        code, stats = self.request("GET", "/api/v1/admin/overview?days=7")
        self.assertEqual(code, 200)
        # 总时长 1000 秒，2 个活跃用户（安装）→ 人均 500 秒
        self.assertEqual(stats["totals"]["duration_seconds"], 1000)
        self.assertEqual(stats["totals"]["active_installs"], 2)
        self.assertEqual(stats["totals"]["avg_duration_seconds"], 500)
        today = stats["daily"][-1]
        self.assertEqual(today["duration_seconds"], 1000)
        self.assertEqual(today["active_installs"], 2)
        self.assertEqual(today["avg_duration_seconds"], 500)
        # 无活跃用户的日子人均为 0，而不是除零报错
        self.assertEqual(stats["daily"][0]["avg_duration_seconds"], 0)

    def test_ip_province_normalize(self):
        self.assertEqual(backend.normalize_province_name("中国", "广东省", "广州市"), "广东")
        self.assertEqual(backend.normalize_province_name("中国", "内蒙古自治区", "呼和浩特"), "内蒙古")
        self.assertEqual(backend.normalize_province_name("中国", "北京市", "北京"), "北京")
        self.assertEqual(backend.normalize_province_name("中国", "广西壮族自治区", ""), "广西")
        self.assertEqual(backend.normalize_province_name("美国", "弗吉尼亚州", "Ashburn"), "美国")
        self.assertEqual(backend.normalize_province_name("中国", "", "深圳市"), "深圳")
        self.assertEqual(backend.normalize_province_name("", "", ""), "未知")

    def test_admin_overview_region_pie_and_cache(self):
        self.ip_geo_map = {"114.114.114.114": "广东", "223.5.5.5": "浙江"}
        now = backend.now_ts()
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            rows = [
                # install-a 最近一次 IP 为 223.5.5.5（浙江），较早的 114 不应计入
                ("install-a-0001", "sa1", now - 300, now - 200, "114.114.114.114"),
                ("install-a-0001", "sa2", now - 100, now - 50, "223.5.5.5"),
                ("install-b-0001", "sb1", now - 200, now - 100, "114.114.114.114"),
                # 内网 IP 不触发外部查询
                ("install-c-0001", "sc1", now - 200, now - 100, "127.0.0.1"),
            ]
            for install, sess, started, seen, ip in rows:
                conn.execute(
                    "INSERT INTO usage_sessions (install_id, session_id, started_at, last_seen_at, "
                    "ended_at, duration_seconds, ip, platform) VALUES (?, ?, ?, ?, ?, 60, ?, 'android')",
                    (install, sess, started, seen, seen, ip),
                )
        code, stats = self.request("GET", "/api/v1/admin/overview?days=7")
        self.assertEqual(code, 200)
        regions = {r["province"]: r["count"] for r in stats["regions"]}
        self.assertEqual(regions, {"浙江": 1, "广东": 1, "内网": 1})
        # 公开 IP 批量查询一次，127.0.0.1 不传外部
        self.assertEqual(len(self.ip_geo_calls), 1)
        self.assertNotIn("127.0.0.1", self.ip_geo_calls[0])
        self.assertEqual(set(self.ip_geo_calls[0]), {"114.114.114.114", "223.5.5.5"})

        # 再次请求命中缓存，不再触发外部查询
        code, stats2 = self.request("GET", "/api/v1/admin/overview?days=7")
        self.assertEqual(code, 200)
        self.assertEqual(len(self.ip_geo_calls), 1)
        self.assertEqual(
            {r["province"]: r["count"] for r in stats2["regions"]},
            {"浙江": 1, "广东": 1, "内网": 1},
        )
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            cached = {
                r["ip"]: r["province"]
                for r in conn.execute("SELECT ip, province FROM ip_regions").fetchall()
            }
        self.assertEqual(cached, {"114.114.114.114": "广东", "223.5.5.5": "浙江"})

    def test_admin_user_usage_ip_province(self):
        code, reg = self.register_user(username="bob", email="bob@example.com")
        bob_id = reg["data"]["user"]["id"]
        self.ip_geo_map = {"114.114.114.114": "广东", "223.5.5.5": "浙江"}
        now = backend.now_ts()
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            rows = [
                ("install-bob-0001", "sess-bob-1", now - 300, now - 200, "223.5.5.5"),
                ("install-bob-0001", "sess-bob-2", now - 120, now - 20, "114.114.114.114"),
            ]
            for install, sess, started, seen, ip in rows:
                conn.execute(
                    "INSERT INTO usage_sessions (install_id, session_id, user_id, started_at, "
                    "last_seen_at, ended_at, duration_seconds, ip, app_version, platform) "
                    "VALUES (?, ?, ?, ?, ?, ?, 100, ?, '2.4.2+21', 'android')",
                    (install, sess, bob_id, started, seen, seen, ip),
                )
        code, data = self.request("GET", "/api/v1/admin/users/%d/usage?days=7" % bob_id)
        self.assertEqual(code, 200)
        self.assertEqual(data["summary"]["last_ip"], "114.114.114.114")
        self.assertEqual(data["summary"]["last_ip_province"], "广东")
        by_ip = {r["ip"]: r["ip_province"] for r in data["recent_sessions"]}
        self.assertEqual(by_ip, {"114.114.114.114": "广东", "223.5.5.5": "浙江"})
        self.assertEqual(len(self.ip_geo_calls), 1)

    def test_admin_user_usage_detail(self):
        code, reg = self.register_user(username="bob", email="bob@example.com")
        bob_id = reg["data"]["user"]["id"]
        now = backend.now_ts()
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            rows = [
                ("install-bob-0001", "sess-bob-1", now - 300, now - 200, 300, "203.0.113.1", "2.3.0+18", "android"),
                ("install-bob-0001", "sess-bob-2", now - 120, now - 20, 200, "203.0.113.2", "2.3.0+18", "android"),
            ]
            for install, sess, started, seen, dur, ip, ver, plat in rows:
                conn.execute(
                    "INSERT INTO usage_sessions (install_id, session_id, user_id, started_at, last_seen_at, "
                    "ended_at, duration_seconds, ip, app_version, platform) "
                    "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    (install, sess, bob_id, started, seen, seen, dur, ip, ver, plat),
                )
        code, data = self.request("GET", "/api/v1/admin/users/%d/usage?days=7" % bob_id)
        self.assertEqual(code, 200)
        self.assertEqual(data["user_id"], bob_id)
        self.assertEqual(data["range_days"], 7)
        s = data["summary"]
        self.assertEqual(s["sessions"], 2)
        self.assertEqual(s["duration_seconds"], 500)
        self.assertEqual(s["avg_session_seconds"], 250)
        self.assertEqual(s["active_days"], 1)
        self.assertEqual(s["installs"], 1)
        self.assertEqual(s["ip_count"], 2)
        self.assertEqual(s["last_ip"], "203.0.113.2")
        self.assertEqual(len(data["daily"]), 7)
        self.assertEqual(data["daily"][-1]["sessions"], 2)
        self.assertEqual(data["daily"][-1]["duration_seconds"], 500)
        self.assertEqual(len(data["recent_sessions"]), 2)
        self.assertEqual(data["recent_sessions"][0]["app_version"], "2.3.0+18")
        self.assertEqual(data["versions"][0]["version"], "2.3.0+18")

        # 无使用记录的用户返回零值
        code, data = self.request("GET", "/api/v1/admin/users/%d/usage" % self.get_admin_auth()["id"])
        self.assertEqual(code, 200)
        self.assertEqual(data["summary"]["sessions"], 0)
        self.assertEqual(data["summary"]["duration_seconds"], 0)
        self.assertEqual(data["daily"][-1]["duration_seconds"], 0)
        code, data = self.request("GET", "/api/v1/admin/users/99999/usage")
        self.assertEqual(code, 404)

    # ---------- 管理后台权限与用户管理（对齐 youdazi） ----------

    def test_admin_endpoints_require_admin_role(self):
        self.no_auto_admin = True
        code, data = self.request("GET", "/api/v1/admin/overview?days=7")
        self.assertEqual(code, 401)
        # 普通用户被拒
        code, reg = self.register_user()
        user_auth = self.auth(reg["data"]["token"])
        code, data = self.request("GET", "/api/v1/admin/overview?days=7", headers=user_auth)
        self.assertEqual(code, 403)
        self.assertIn("权限不足", data["error"]["message"])
        code, data = self.request("POST", "/api/v1/admin/announcements", {"title": "t", "body": "b"},
                                  headers=user_auth)
        self.assertEqual(code, 403)
        # 管理员可访问
        admin_auth = self.get_admin_auth()["auth"]
        code, data = self.request("GET", "/api/v1/admin/overview?days=7", headers=admin_auth)
        self.assertEqual(code, 200)

    def test_admin_user_management(self):
        admin = self.get_admin_auth()
        code, reg = self.register_user(username="bob", email="bob@example.com")
        bob_id = reg["data"]["user"]["id"]

        # 搜索 / 分页 / 详情
        code, data = self.request("GET", "/api/v1/admin/users?keyword=bob")
        self.assertEqual(code, 200)
        self.assertEqual(data["total"], 1)
        self.assertEqual(data["records"][0]["username"], "bob")
        code, data = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertEqual(code, 200)
        self.assertEqual(data["email"], "bob@example.com")
        self.assertEqual(data["role"], 0)

        # 封禁 / 解封
        code, data = self.request("POST", "/api/v1/admin/users/%d/ban" % bob_id)
        self.assertEqual(code, 200)
        self.assertEqual(data["message"], "封禁成功")
        code, data = self.request("POST", "/api/v1/auth/login", {"username": "bob", "password": "password123"})
        self.assertEqual(code, 400)
        self.assertIn("封禁", data["message"])
        code, data = self.request("POST", "/api/v1/admin/users/%d/unban" % bob_id)
        self.assertEqual(code, 200)

        # 禁言 / 解除禁言
        code, data = self.request("POST", "/api/v1/admin/users/%d/mute?hours=2" % bob_id)
        self.assertEqual(code, 200)
        code, detail = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertGreater(detail["mutedUntil"], backend.now_ts())
        code, data = self.request("POST", "/api/v1/admin/users/%d/unmute" % bob_id)
        self.assertEqual(code, 200)
        code, detail = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertIsNone(detail["mutedUntil"])

        # 设为管理员（role=2）/ 取消管理员
        code, data = self.request("POST", "/api/v1/admin/users/%d/set-admin" % bob_id)
        self.assertEqual(code, 200)
        code, detail = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertEqual(detail["role"], 2)
        code, data = self.request("POST", "/api/v1/admin/users/%d/remove-admin" % bob_id)
        self.assertEqual(code, 200)
        code, detail = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertEqual(detail["role"], 0)

        # 二级管理员不能设/取消管理员或删人，但能封禁
        code, data = self.request("POST", "/api/v1/admin/users/%d/set-admin" % bob_id)
        code, login = self.request("POST", "/api/v1/auth/login", {"username": "bob", "password": "password123"})
        bob_auth = self.auth(login["data"]["token"])
        code, other = self.register_user(username="carol", email="carol@example.com")
        carol_id = other["data"]["user"]["id"]
        code, data = self.request("POST", "/api/v1/admin/users/%d/set-admin" % carol_id, headers=bob_auth)
        self.assertEqual(code, 403)
        self.assertIn("一级管理员", data["error"]["message"])
        code, data = self.request("POST", "/api/v1/admin/users/%d/ban" % carol_id, headers=bob_auth)
        self.assertEqual(code, 200)

        # 一级管理员不能取消自己 / 删除自己
        code, data = self.request("POST", "/api/v1/admin/users/%d/remove-admin" % admin["id"])
        self.assertEqual(code, 400)
        code, data = self.request("POST", "/api/v1/admin/users/%d/delete" % admin["id"])
        self.assertEqual(code, 400)

        # 删除用户（先恢复 bob 的普通角色）
        code, data = self.request("POST", "/api/v1/admin/users/%d/remove-admin" % bob_id)
        self.assertEqual(code, 200)
        code, data = self.request("POST", "/api/v1/admin/users/%d/delete" % bob_id)
        self.assertEqual(code, 200)
        self.assertEqual(data["message"], "删除用户成功")
        code, data = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertEqual(code, 404)

    # ---------- 云端角色卡（v1.1，用户主动上传） ----------

    def test_character_endpoints_require_login(self):
        uid, auth = self.register_auth("alice")
        code, created = self.request(
            "POST", "/api/v1/characters", self.character_payload(avatar=False),
            headers=auth,
        )
        self.assertEqual(code, 200, created)
        cid = created["data"]["id"]
        for method, path, body in [
            ("GET", "/api/v1/characters", None),
            ("POST", "/api/v1/characters", self.character_payload(avatar=False)),
            ("GET", "/api/v1/characters/%d" % cid, None),
            ("PUT", "/api/v1/characters/%d" % cid, {"revision": 1, "name": "x"}),
            ("DELETE", "/api/v1/characters/%d" % cid, None),
            ("GET", "/api/v1/characters/%d/avatar" % cid, None),
        ]:
            code, data = self.request(method, path, body)
            self.assertEqual(code, 401, (method, path, data))
            self.assertEqual(data["code"], 401)
            self.assertIn("登录", data["message"])

        # 过期令牌与非法令牌同样 401。
        expired = backend.generate_token(uid, "alice", 0, JWT_SECRET, -10)
        code, data = self.request("GET", "/api/v1/characters", headers=self.auth(expired))
        self.assertEqual(code, 401)
        code, data = self.request(
            "GET", "/api/v1/characters", headers=self.auth("not.a.token")
        )
        self.assertEqual(code, 401)

    def test_character_crud_and_ownership(self):
        alice_id, alice_auth = self.register_auth("alice")
        bob_id, bob_auth = self.register_auth("bob")
        payload = self.character_payload()
        payload["avatarBase64"] = "data:image/png;base64," + payload["avatarBase64"]

        code, created = self.request(
            "POST", "/api/v1/characters", payload, headers=alice_auth
        )
        self.assertEqual(code, 200, created)
        detail = created["data"]
        cid = detail["id"]
        self.assertEqual(detail["name"], "小雨")
        self.assertEqual(detail["format"], "v3")
        self.assertEqual(detail["revision"], 1)
        self.assertTrue(detail["hasAvatar"])
        self.assertEqual(detail["avatarBase64"], self.TINY_PNG_B64)
        self.assertEqual(
            detail["card"]["data"]["extensions"]["xinyu"]["reply"],
            {"maxSegments": 2, "maxChars": 120},
        )

        # 立绘文件落盘 + 二进制接口可读。
        avatar_path = os.path.join(
            os.path.dirname(self.db_path), "characters", str(alice_id), "%d.png" % cid
        )
        self.assertTrue(os.path.isfile(avatar_path))
        raw_code, raw_type, raw_body = self.get_raw(
            "/api/v1/characters/%d/avatar" % cid, headers=alice_auth
        )
        self.assertEqual(raw_code, 200)
        self.assertTrue(raw_type.startswith("image/png"))
        self.assertEqual(raw_body, open(avatar_path, "rb").read())

        # 列表只返回本人卡片元数据。
        code, listed = self.request("GET", "/api/v1/characters", headers=alice_auth)
        self.assertEqual(code, 200)
        self.assertEqual(len(listed["data"]["characters"]), 1)
        meta = listed["data"]["characters"][0]
        self.assertEqual(meta["id"], cid)
        self.assertTrue(meta["hasAvatar"])
        self.assertNotIn("card", meta)

        # 跨用户访问一律 404（不泄露存在性）。
        for method, path, body in [
            ("GET", "/api/v1/characters/%d" % cid, None),
            ("PUT", "/api/v1/characters/%d" % cid, {"revision": 1, "name": "偷"}),
            ("DELETE", "/api/v1/characters/%d" % cid, None),
        ]:
            code, data = self.request(method, path, body, headers=bob_auth)
            self.assertEqual(code, 404, (method, path, data))
        code, data = self.request("GET", "/api/v1/characters", headers=bob_auth)
        self.assertEqual(code, 200)
        self.assertEqual(data["data"]["characters"], [])
        code, _, body = self.get_raw(
            "/api/v1/characters/%d/avatar" % cid, headers=bob_auth
        )
        self.assertEqual(code, 404)

        # 更新：乐观锁 revision + 修改字段 + 移除立绘。
        new_card = {
            "spec": "chara_card_v3",
            "data": {"name": "小雨改名", "description": "黑发"},
        }
        code, updated = self.request(
            "PUT",
            "/api/v1/characters/%d" % cid,
            {
                "revision": 1,
                "name": "小雨改名",
                "format": "v2",
                "card": new_card,
                "removeAvatar": True,
            },
            headers=alice_auth,
        )
        self.assertEqual(code, 200, updated)
        upd = updated["data"]
        self.assertEqual(upd["name"], "小雨改名")
        self.assertEqual(upd["format"], "v2")
        self.assertEqual(upd["revision"], 2)
        self.assertFalse(upd["hasAvatar"])
        self.assertIsNone(upd["avatarBase64"])
        self.assertEqual(upd["card"], new_card)
        self.assertFalse(os.path.exists(avatar_path))

        # 旧 revision 冲突 409。
        code, data = self.request(
            "PUT",
            "/api/v1/characters/%d" % cid,
            {"revision": 1, "name": "旧版本"},
            headers=alice_auth,
        )
        self.assertEqual(code, 409, data)
        self.assertEqual(data["code"], 409)
        self.assertIn("刷新", data["message"])

        # 再次替换立绘。
        code, updated2 = self.request(
            "PUT",
            "/api/v1/characters/%d" % cid,
            {"revision": 2, "avatarBase64": self.TINY_PNG_B64},
            headers=alice_auth,
        )
        self.assertEqual(code, 200, updated2)
        self.assertEqual(updated2["data"]["revision"], 3)
        self.assertTrue(updated2["data"]["hasAvatar"])
        self.assertTrue(os.path.isfile(avatar_path))

        # 删除：行与文件都清理。
        code, data = self.request(
            "DELETE", "/api/v1/characters/%d" % cid, headers=alice_auth
        )
        self.assertEqual(code, 200)
        self.assertIsNone(data["data"])
        self.assertFalse(os.path.exists(avatar_path))
        code, data = self.request(
            "GET", "/api/v1/characters/%d" % cid, headers=alice_auth
        )
        self.assertEqual(code, 404)

    def test_character_validation(self):
        _, auth = self.register_auth("alice")

        def expect_400(payload, needle):
            code, data = self.request(
                "POST", "/api/v1/characters", payload, headers=auth
            )
            self.assertEqual(code, 400, data)
            self.assertEqual(data["code"], 400)
            self.assertIn(needle, data["message"])

        base = self.character_payload(avatar=False)
        expect_400({**base, "name": "  "}, "角色名称")
        expect_400({**base, "format": "exe"}, "format")
        expect_400({**base, "card": "not-an-object"}, "card")
        bad_reply = {
            "spec": "chara_card_v3",
            "data": {
                "name": "x",
                "extensions": {"xinyu": {"reply": {"maxSegments": 99}}},
            },
        }
        expect_400({**base, "card": bad_reply}, "每轮回复条数")
        bad_reply2 = {
            "spec": "chara_card_v3",
            "data": {
                "name": "x",
                "extensions": {"xinyu": {"reply": {"maxChars": "80"}}},
            },
        }
        expect_400({**base, "card": bad_reply2}, "每条回复长度")
        expect_400({**base, "avatarBase64": "!!!not-base64!!!"}, "base64")
        expect_400(
            {**base, "avatarBase64": "aGVsbG8gd29ybGQ="}, "PNG"
        )

        # PUT 缺 revision / 无可更新字段。
        code, created = self.request(
            "POST", "/api/v1/characters", base, headers=auth
        )
        cid = created["data"]["id"]
        code, data = self.request(
            "PUT", "/api/v1/characters/%d" % cid, {"name": "x"}, headers=auth
        )
        self.assertEqual(code, 400)
        self.assertIn("revision", data["message"])
        code, data = self.request(
            "PUT", "/api/v1/characters/%d" % cid, {"revision": 1}, headers=auth
        )
        self.assertEqual(code, 400)
        self.assertIn("可更新", data["message"])

    def test_character_limits_and_quota(self):
        _, auth = self.register_auth("alice")
        state = self.server.api.state

        state.character_max_avatar_bytes = 10
        code, data = self.request(
            "POST", "/api/v1/characters", self.character_payload(), headers=auth
        )
        self.assertEqual(code, 413, data)
        self.assertIn("立绘文件过大", data["message"])
        state.character_max_avatar_bytes = backend.CHARACTER_MAX_AVATAR_BYTES

        state.character_max_total_avatar_bytes = 10
        code, data = self.request(
            "POST", "/api/v1/characters", self.character_payload(), headers=auth
        )
        self.assertEqual(code, 413, data)
        self.assertIn("总容量", data["message"])
        state.character_max_total_avatar_bytes = 1024 * 1024

        state.character_max_card_bytes = 16
        code, data = self.request(
            "POST", "/api/v1/characters", self.character_payload(avatar=False),
            headers=auth,
        )
        self.assertEqual(code, 413, data)
        self.assertIn("角色卡内容过大", data["message"])
        state.character_max_card_bytes = backend.CHARACTER_MAX_CARD_BYTES

        state.character_max_cards = 1
        code, data = self.request(
            "POST", "/api/v1/characters", self.character_payload(avatar=False),
            headers=auth,
        )
        self.assertEqual(code, 200, data)
        code, data = self.request(
            "POST", "/api/v1/characters", self.character_payload(avatar=False),
            headers=auth,
        )
        self.assertEqual(code, 400, data)
        self.assertIn("上限", data["message"])

    def test_character_delete_user_cascades(self):
        admin = self.get_admin_auth()
        bob_id, bob_auth = self.register_auth("bob")
        code, created = self.request(
            "POST", "/api/v1/characters", self.character_payload(), headers=bob_auth
        )
        self.assertEqual(code, 200, created)
        cid = created["data"]["id"]
        avatar_path = os.path.join(
            os.path.dirname(self.db_path), "characters", str(bob_id), "%d.png" % cid
        )
        self.assertTrue(os.path.isfile(avatar_path))

        # 管理后台详情不暴露角色卡内容。
        code, detail = self.request("GET", "/api/v1/admin/users/%d" % bob_id)
        self.assertEqual(code, 200)
        dump = json.dumps(detail, ensure_ascii=False)
        self.assertNotIn("avatarBase64", dump)
        self.assertNotIn("银发", dump)

        code, data = self.request(
            "POST", "/api/v1/admin/users/%d/delete" % bob_id, headers=admin["auth"]
        )
        self.assertEqual(code, 200, data)
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            count = conn.execute(
                "SELECT COUNT(*) AS n FROM user_character_cards WHERE user_id = ?",
                (bob_id,),
            ).fetchone()["n"]
        self.assertEqual(count, 0)
        self.assertFalse(os.path.exists(avatar_path))

    def test_character_privacy_existing_endpoints_ignore_card_fields(self):
        _, auth = self.register_auth("alice")
        code, data = self.request(
            "POST",
            "/api/v1/usage/heartbeat",
            {
                "install_id": "install-12345",
                "session_id": "session-12345",
                "event": "start",
                "card": self.character_payload(avatar=False)["card"],
                "character_card": self.character_payload(avatar=False)["card"],
            },
            headers=auth,
        )
        self.assertEqual(code, 200, data)
        with backend.ClosingConn(backend.connect(self.db_path)) as conn:
            count = conn.execute(
                "SELECT COUNT(*) AS n FROM user_character_cards"
            ).fetchone()["n"]
        self.assertEqual(count, 0)


if __name__ == "__main__":
    unittest.main()
