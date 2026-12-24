# 心语后台服务（ineermostwords-api）

零第三方依赖的 Python 3 + SQLite 后端，部署在宣传页服务器上，为心语 App 提供：

- 用户系统（对齐 `youdazi`：邮箱验证码注册 / 用户名密码登录（JWT Bearer，30 天）/ 找回密码 / 绑定邮箱 / 修改密码 / 个人资料与公开资料）
- 用户意愿调查（问卷获取 / 提交 / 汇总 / 导出）
- 使用数据统计（安装 ID、IP、使用时长、版本、平台）
- 官方公告（客户端拉取 + 管理接口）
- 云端角色卡（v1.1）：用户登录后**主动上传**的角色卡 JSON 与立绘，仅本人可读写

**隐私边界（硬约束，v1.1 更新）：**

- 服务端**只存储用户主动上传的云端角色卡**（角色卡 JSON + 立绘文件）；**绝不接收**用户的 API Key、对话内容、角色记忆、表情包、桌宠模型、设置等其他本地数据，也不做自动上传/后台同步。
- 云端角色卡接口全部要求登录（JWT Bearer），所有读写强制校验归属当前用户（跨用户返回 404）；管理后台不提供查看/下载用户角色卡内容的入口（仅可统计数量），删除用户时级联删除其角色卡记录与立绘文件。
- 密码只存 PBKDF2-HMAC-SHA256 哈希；登录态用无状态 JWT（HS512，30 天），库中不存会话表（旧 `sessions` 表启动时自动删除）；邮箱验证码存 `email_verification` 表，5 分钟有效、一次性使用、60 秒发送冷却。
- 使用统计只记录：`install_id`（App 本地随机生成的 UUID）、`session_id`、请求 IP、User-Agent、App 版本、平台、服务端计时得到的活跃时长。客户端误传的其他字段一律忽略、不落库（有回归测试覆盖）。
- 管理后台的 IP 省份/地区来源统计会把公网 IP 发送到 `whois.pconline.com.cn` 查询归属省份（失败时回退 `ip-api.com` 批量接口），结果缓存到本地 `ip_regions` 表；内网 IP 不上送。可用 `INNERMOSTWORDS_PCONLINE_IP_URL` / `INNERMOSTWORDS_IP_LOOKUP_URL` 覆盖查询地址。

## 线上地址

- API 根地址：`https://ineermostwords.sigborn.xyz/api/v1`（nginx 反代到 `127.0.0.1:8787`）
- 健康检查：`GET /api/v1/health`
- **可视化后台：`https://ineermostwords.sigborn.xyz/admin/`**（静态单页，源码在 `server/web/`，部署到 `/var/www/ineermostwords/admin/`）

### 可视化后台

- 布局借鉴 youdazi Admin：左侧固定导航 + 顶部统计卡片 + 表格/弹窗。
- 登录：需要**管理员账号**（`role` 为 1 一级管理员或 2 管理员）通过 `/auth/login` 登录，令牌与账号中心共用 `ineermostwords_token`；普通用户登录会提示无权限。
- 概览：时间范围（近 7 / 30 / 90 天）、顶部 6 个统计卡片、每日趋势折线（可切换活跃安装 / 新增用户 / 会话数 / 使用时长，带悬浮/键盘 tooltip，可展开数据表）。
- 用户管理：搜索（用户名/昵称/邮箱/ID）、分页、头像、角色徽标、状态（正常/封禁/禁言中）、详情弹窗；操作=封禁/解封、禁言 24h/解除禁言、设为管理员（role 2）、取消管理员、删除用户。权限对齐 youdazi：所有管理接口需 role 1/2；设为管理员/取消管理员/删除用户仅 role 1，且不能操作自己或一级管理员。
- 问卷：选择问卷、开关问卷、查看选项条形图 / 评分均值 / 文字回答、全部回复明细、导出 CSV。
- 公告：查看全部公告（含已下线）、上线/下线、删除、表单发布（置顶、级别、平台、版本区间、生效/结束时间）。
- 前端零依赖（无 CDN、无构建）。修改 `server/web/` 后执行：

  ```powershell
  scp -i $key server/web/index.html server/web/admin.css server/web/admin.js root@111.231.7.158:/var/www/ineermostwords/admin/
  ssh -i $key root@111.231.7.158 "chown -R www:www /var/www/ineermostwords/admin"
  ```

  注意 `admin.css` / `admin.js` 的引用带 `?v=N` 版本号，改了静态文件记得递增版本号避免 30 天缓存。

## 接口

所有请求/响应均为 JSON（UTF-8）。

**用户系统接口（`/api/v1/auth/*`、`/api/v1/user/*`）沿用 youdazi 的包装格式：**

```json
{"code": 200, "message": "success", "data": {...}}
```

业务错误返回对应 HTTP 状态 + `{"code": 400, "message": "中文提示", "data": null}`。需要登录的接口带 `Authorization: Bearer <token>`。

**问卷 / 使用统计 / 公告 / 管理接口保持原有的直接 JSON 格式**（错误为 `{"error": {"code": "...", "message": "..."}}`）。问卷与使用统计优先按 Bearer 令牌识别用户，也兼容请求体/查询参数里的 `user_id`。

### 用户系统（对齐 youdazi）

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/api/v1/auth/send-code` | 注册发码：`{email}`。6 位数字，5 分钟有效，同邮箱 60 秒冷却 |
| POST | `/api/v1/auth/register` | 注册：`{username, password, email, code}`。用户名 2-24 位（字母/数字/连字符/下划线/中文），密码 6-32 位；校验验证码后建号。返回 `{token, user}` |
| POST | `/api/v1/auth/login` | 登录：`{username, password}`（`username` 可填用户名或邮箱）。返回 `{token, user}`；封禁账号拒绝登录 |
| POST | `/api/v1/auth/reset-code` | 找回密码发码：`{email}`（邮箱须已注册） |
| POST | `/api/v1/auth/reset-password` | 用邮箱验证码重置：`{email, code, newPassword}` |
| GET | `/api/v1/user/info` | 当前登录用户信息（需 Bearer） |
| PUT | `/api/v1/user/profile` | 更新资料：`{nickname?, gender?, age?, avatar?, description?}`（需 Bearer）。gender：0 保密 / 1 男 / 2 女 |
| PUT | `/api/v1/user/password` | 修改密码：`{oldPassword, emailCode, newPassword}`（需 Bearer；需已绑定邮箱，验证码发给绑定邮箱，可用 `/auth/reset-code` 触发） |
| POST | `/api/v1/user/email-code` | 给新邮箱发绑定验证码：`{email}`（需 Bearer） |
| POST | `/api/v1/user/email` | 绑定邮箱：`{email, code, password}`（需 Bearer） |
| GET | `/api/v1/user/profile/<id>` | 公开资料：`{id, nickname, avatar, gender, age, mbtiType, description}` |
| GET | `/api/v1/download/<github\|gitee>` | 下载门禁：需登录（任意角色），返回 `{source, url}`；未登录 401 |

`user` 字段（与 youdazi `buildUserInfo` 对齐）：`id, username, nickname, avatar, gender, age, mbtiType, mbtiScores, aiAnalysis, role, description, email, emailVerified`。

`users` 表已对齐 youdazi 字段：`id, username, email, email_verified, password_hash, nickname, avatar, gender, age, mbti_type, mbti_scores, role, muted_until, banned, text_violation_count, image_violation_count, description, ai_analysis, created_at, updated_at, created_at_estimated, last_login_at, status`（旧库启动时自动 `ALTER TABLE` 补齐列）。

发信配置（写入 `ineermostwords.env`，未配置时发码接口返回「邮件发送失败，请稍后重试」）：

```
INNERMOSTWORDS_SMTP_HOST=smtp.163.com
INNERMOSTWORDS_SMTP_PORT=465
INNERMOSTWORDS_SMTP_USERNAME=你的发件邮箱
INNERMOSTWORDS_SMTP_PASSWORD=邮箱授权码
INNERMOSTWORDS_SMTP_FROM=你的发件邮箱
```

JWT 配置：`INNERMOSTWORDS_JWT_SECRET`（安装脚本首次自动生成）、`INNERMOSTWORDS_JWT_EXPIRATION`（默认 2592000 秒，即 30 天）。

### 云端角色卡（v1.1）

所有接口都需要 `Authorization: Bearer <JWT>`（未登录/过期/非法令牌返回 401），响应沿用 `{code, message, data}` 包装格式，且只能访问当前登录用户自己的角色卡（他人卡片返回 404）。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/v1/characters` | 当前用户的角色卡列表：`{characters: [{id, name, format, revision, hasAvatar, createdAt, updatedAt}]}` |
| POST | `/api/v1/characters` | 上传新角色卡：`{name, format?, card, avatarBase64?}`。`format` 为 `v1/v2/v3/png`（默认 `v3`）；返回详情 |
| GET | `/api/v1/characters/<id>` | 详情：元数据 + `card`（对象）+ `avatarBase64`（无立绘为 `null`） |
| PUT | `/api/v1/characters/<id>` | 更新：必须带 `revision`（乐观锁，不匹配返回 409「角色卡已被更新，请刷新后重试」）；可改 `name`/`format`/`card`，`avatarBase64` 为空或 `removeAvatar: true` 移除立绘；成功 revision + 1 |
| DELETE | `/api/v1/characters/<id>` | 硬删除角色卡记录与立绘文件 |
| GET | `/api/v1/characters/<id>/avatar` | 返回立绘 PNG 二进制（`image/png`；无立绘 404） |

校验与限额（返回 400/413 可读中文错误；限额可用环境变量调整）：

- `name` 1–100 字符；`card` 必须为 JSON 对象，按 UTF-8 序列化后默认 ≤ **512KB**（`INNERMOSTWORDS_CHARACTER_MAX_CARD_BYTES`）。
- `card.extensions.xinyu.reply`（或 `card.data.extensions.xinyu.reply`）如存在则校验：`maxSegments` 为 1–8 整数、`maxChars` 为 20–500 整数。
- 立绘：`avatarBase64` 支持 `data:image/png;base64,` 前缀；必须是合法 PNG（签名 + IHDR + IEND，尺寸 1–8192），默认 ≤ **2MB**（`INNERMOSTWORDS_CHARACTER_MAX_AVATAR_BYTES`）；单用户立绘合计默认 ≤ **20MB**（`INNERMOSTWORDS_CHARACTER_MAX_TOTAL_AVATAR_BYTES`）；每用户最多 **50** 张（`INNERMOSTWORDS_CHARACTER_MAX_CARDS`）。
- 角色卡接口请求体上限 4MB（其余接口仍为 64KB）。立绘落盘在数据库同级的 `characters/{user_id}/{card_id}.png`，数据库只存元数据与 `card_json`。

### 公告

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/v1/announcements?platform=android&version=2.2.1` | 公开拉取生效中的公告，按置顶优先、时间倒序。`platform`/`version` 可选；公告若设置了平台或版本范围，客户端不传对应参数时会被过滤 |

返回：`{announcements: [{id, title, body, level, pinned, published_at, start_at, end_at}]}`，`level` 为 `info` / `important` / `maintenance`。

### 用户意愿问卷

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/v1/survey/active?install_id=...&user_id=...` | 获取当前生效问卷（`install_id` / `user_id` 可选，用于判断是否已提交）。返回 `{survey: {id, title, description, questions, submitted} | null}` |
| POST | `/api/v1/survey/response` | 提交：`{survey_id, answers, user_id?, install_id?}`。`user_id`（须存在于 users 表）或 `install_id` 至少提供一个；有 `user_id` 按用户去重，否则按 `install_id` 去重，重复提交返回 409 |

题型：`single`（单选，值必须是选项之一）、`multi`（多选，字符串数组）、`text`（文本，`max_length`）、`rating`（整数评分，`min`–`max`）。默认问卷「心语用户意愿调查」已创建（id=1），包含付费意愿、价格区间、愿意付费的功能、模型 Key 偏好、使用频率、开放建议。

### 使用统计

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| POST | `/api/v1/usage/heartbeat` | 会话上报：`{install_id, session_id, event, app_version?, platform?}`，`event` 为 `start` / `heartbeat` / `end` |

时长由**服务端**计时：同一 `(install_id, session_id)` 两次上报间隔累加，单次间隔封顶 300 秒（防止 App 被杀死后多算）。建议客户端：启动/进入前台发 `start`，每 60 秒发一次 `heartbeat`，退出/切后台发 `end`。`install_id` 和 `session_id` 均为 8-64 位 `[A-Za-z0-9_-]`，在客户端本地随机生成。带 Bearer 令牌或请求体里带合法 `user_id` 时会关联到用户（不存在则忽略）。

### 管理接口

管理接口需要 `Authorization: Bearer <JWT>`，且对应用户 `role` 为 1（一级管理员）或 2（管理员）；未登录返回 401「请先登录」，普通用户返回 403「权限不足，仅管理员可操作」。`set-admin` / `remove-admin` / `delete` 仅 role=1 可调用。

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/v1/admin/overview?days=7` | 总用户/新增/独立安装/活跃安装/会话数/总时长/问卷回复 + 按天（北京时间）曲线 |
| GET | `/api/v1/admin/users?keyword=&page=1&size=10` | 用户列表（对齐 youdazi：`records/total/current/size`） |
| GET | `/api/v1/admin/users/<id>` | 用户详情 |
| POST | `/api/v1/admin/users/<id>/ban`、`/unban` | 封禁 / 解封 |
| POST | `/api/v1/admin/users/<id>/mute?hours=24`、`/unmute` | 禁言 / 解除禁言 |
| POST | `/api/v1/admin/users/<id>/set-admin`、`/remove-admin` | 设为管理员（role=2）/ 取消管理员（仅一级管理员） |
| POST | `/api/v1/admin/users/<id>/delete` | 删除用户（仅一级管理员，不能删自己/一级管理员） |
| GET | `/api/v1/admin/announcements` | 全部公告（含已下线） |
| POST | `/api/v1/admin/announcements` | 发布公告：`{title, body, level?, pinned?, platform?, min_version?, max_version?, start_at?, end_at?}` |
| PATCH | `/api/v1/admin/announcements/<id>` | 修改/上下线公告（字段可选） |
| DELETE | `/api/v1/admin/announcements/<id>` | 删除公告 |
| GET | `/api/v1/admin/surveys` | 问卷列表（含回复数） |
| POST | `/api/v1/admin/surveys` | 新建问卷：`{title, description?, questions, active?, closes_at?}` |
| PATCH | `/api/v1/admin/surveys/<id>` | 修改问卷/开关 |
| GET | `/api/v1/admin/surveys/<id>/responses?limit=200&offset=0` | 问卷明细 |
| GET | `/api/v1/admin/surveys/<id>/summary` | 问卷汇总（选项计数、评分均值、文本样本） |

## 服务器上的日常操作

后台管理命令行直接操作服务器上的 SQLite（以 `ineermostwords` 用户运行，避免文件属主变成 root）：

```bash
# 查看统计
runuser -u ineermostwords -- env INNERMOSTWORDS_DB=/opt/ineermostwords-api/data/ineermostwords.db PYTHONDONTWRITEBYTECODE=1 \
  python3 /opt/ineermostwords-api/admin.py stats --days 7

# 发布公告（info / important / maintenance）
runuser -u ineermostwords -- env INNERMOSTWORDS_DB=/opt/ineermostwords-api/data/ineermostwords.db PYTHONDONTWRITEBYTECODE=1 \
  python3 /opt/ineermostwords-api/admin.py announce "标题" "正文" --level important --pinned
# 可选：--platform android --min-version 2.2.0 --max-version 2.3.0

# 查看 / 下线 / 删除公告
python3 /opt/ineermostwords-api/admin.py announcements --all
python3 /opt/ineermostwords-api/admin.py hide-announcement <id>
python3 /opt/ineermostwords-api/admin.py delete-announcement <id>

# 问卷
python3 /opt/ineermostwords-api/admin.py surveys
python3 /opt/ineermostwords-api/admin.py survey-summary 1
python3 /opt/ineermostwords-api/admin.py survey-responses 1
python3 /opt/ineermostwords-api/admin.py export-responses 1 /tmp/survey1.csv

# 用户
python3 /opt/ineermostwords-api/admin.py users --limit 50
```

（以上命令都记得带上 `runuser -u ineermostwords -- env INNERMOSTWORDS_DB=... PYTHONDONTWRITEBYTECODE=1` 前缀。）

服务管理：

```bash
systemctl status ineermostwords-api
systemctl restart ineermostwords-api
journalctl -u ineermostwords-api -n 100 --no-pager
```

数据库：`/opt/ineermostwords-api/data/ineermostwords.db`（WAL 模式，备份时一起拷 `-wal`/`-shm` 或先 `sqlite3 ... ".backup"`）。云端角色卡立绘在 `/opt/ineermostwords-api/data/characters/`，备份时与数据库一起打包。

## 部署 / 更新

文件位置：

| 项 | 位置 |
| --- | --- |
| 程序 | `/opt/ineermostwords-api/{app.py,admin.py}` |
| 数据库 | `/opt/ineermostwords-api/data/ineermostwords.db` |
| 云端角色卡立绘 | `/opt/ineermostwords-api/data/characters/{user_id}/{card_id}.png` |
| 环境变量 | `/opt/ineermostwords-api/ineermostwords.env`（600，仅 root/ineermostwords 可读） |
| systemd | `/etc/systemd/system/ineermostwords-api.service` |
| nginx | `/www/server/panel/vhost/nginx/ineermostwords.conf` 里的 `location /api/`（仓库副本 `tool/deploy/ineermostwords.conf`） |

更新后台（本机 PowerShell，`$key` 换成你的部署私钥路径）：

```powershell
$key = "C:\path\to\key.pem"
tar -czf "$env:TEMP\ineermostwords-api-pkg.tgz" -C server app.py admin.py deploy
scp -i $key "$env:TEMP\ineermostwords-api-pkg.tgz" root@111.231.7.158:/tmp/ineermostwords-api-pkg.tgz
ssh -i $key root@111.231.7.158 "rm -rf /tmp/ineermostwords-api-pkg && mkdir -p /tmp/ineermostwords-api-pkg && tar -xzf /tmp/ineermostwords-api-pkg.tgz -C /tmp/ineermostwords-api-pkg && bash /tmp/ineermostwords-api-pkg/deploy/install_on_server.sh /tmp/ineermostwords-api-pkg"
```

安装脚本幂等：更新代码、保留已有数据库与 `INNERMOSTWORDS_ADMIN_TOKEN`、重启服务、确保默认问卷存在。

修改 nginx 配置后：先备份远程文件 → 上传 → `nginx -t && systemctl reload nginx`。**不要用 Windows 的 `ssh ... <<EOF` 改服务器配置**（会把引号/变量剥掉），一律本地改文件再 `scp`。

## 本地开发与测试

```bash
cd server
python -m unittest -v test_app.py
# 本地启动（默认 127.0.0.1:8787，数据在 server/data/ineermostwords.db）
python app.py
```

## 待办（后续迭代）

- App 端接入：账号页/登录、问卷弹窗、公告横幅、心跳上报（`install_id` 本地持久化）
- 隐私政策与 App 内说明：明确列出收集的字段（IP、时长、版本、平台）与用途
- IP/使用日志保留期限与定期清理脚本（如保留 90 天）
- 更多网页功能：公告编辑（当前仅上线/下线/删除与新建）、问卷题目在线编辑、网页端角色卡编辑器（对接云端角色卡接口）
