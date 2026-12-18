# v2.4 操作优化与网页端角色编辑计划

> 状态：计划（M1–M6 已实施：M1/M2 记忆与消息批量删除；M3 回复条数/长度三级配置与角色卡同步；M4 服务端云端角色卡 API；M5 `/editor/` 网页编辑器；M6 App 云端角色卡上传/导入/更新/删除、回复设置三方合并与 `character_cloud_links`（schema v22）已完成；版本号发布与真机回归待手动执行）
> 基线：v2.3.0+18 / schema v20
> 目标：角色记忆可批量删除、对话消息可批量删除、网页端可方便编辑角色，支持用户**自主选择**上传角色卡到服务器，并支持用户**自主选择角色回复条数与长度**

---

## 0. 需求与现状

| 需求 | 现状（代码证据） |
| --- | --- |
| 角色记忆批量删除 | 记忆页三个页签：`角色记忆`（`memorySummary` 文档）、`长期记忆`（`memory_facts` 列表）、`TA眼中的你`（`userSummary` 文档）。仅长期记忆支持**长按单条删除**（`character_memory_page.dart:192`、`character_repository.dart:237`）；两个文档页签完全只读，无清空/编辑入口 |
| 对话内容批量删除 | 仅长按单条消息 →「删除这条消息」（`message_list.dart:354`）；后端只有 `deleteMessage(id)`（`chat_repository.dart:432`）。会话列表可整会话删除，但聊天内无多选 |
| 网页端编辑角色 | App 为 Flutter 移动端（Android/iOS），角色编辑只在 `character_edit_page.dart`；官网 `website/` 是零依赖静态宣传页；服务端 `server/app.py` 目前隐私边界为**不接收、不存储角色卡/对话/记忆/API Key**，需按“用户自主上传角色卡”调整边界与文档 |
| 上传角色卡到服务器 | 服务端暂无角色卡表/接口；App 登录体系已有（JWT Bearer，`server_client.dart`、账号中心），可直接复用 |
| 角色回复条数与长度 | 分段条数硬编码 `SegmentSplitter.maxSegments = 4`（`segment_splitter.dart:21`），兜底补切 `splitLongReply(maxParts: 4, softLimit: 80)` 硬编码；提示词固定要求“1~3 句、通常不超过 80 字、一轮最多 4 段”（`prompt_assembler.dart:119`）；角色卡 `interaction.replyLength` 只是随档案注入的自由文本，用户无法精确选择条数与长度 |

---

## 1. 角色记忆批量删除（P0）

### 1.1 范围

三个页签统一支持批量清理：

- **长期记忆（tab 1）**：多选勾选、全选/取消全选、批量删除、一键清空全部长期记忆。
- **角色记忆（tab 0）/ TA眼中的你（tab 2）**：文档按节展示（`parseDocSections`），支持进入选择模式后按节勾选批量删除，以及清空整篇文档。
  - 节删除用**原始文本区间**（记录每节在原文中的起止偏移）裁剪，其余内容逐字保留，避免重新拼接导致格式丢失。
- 「清空全部记忆」：一次性清空 `memorySummary`、`userSummary`、`memory_facts`（可选同时重置该角色记忆游标/水位线，见待确认 Q1）。

### 1.2 数据层（`lib/features/characters/data/character_repository.dart`）

新增（无 schema 变更，不改表结构）：

- `deleteMemoryFacts(String characterId, Iterable<String> ids)`：事务内按 `id + characterId` 删除（越权/跨角色 id 不生效）；大批量按 500 个 id 分块（SQLite 变量上限）。
- `clearMemoryFacts(String characterId)`：删除该角色全部长期事实。
- `setMemoryDocs(String characterId, {String? summary, String? userSummary})`：只更新文档列，**不触碰** `memoryUpdatedAt`、不覆盖角色卡其他字段。
- `clearAllMemory(String characterId, {bool resetCursors = false})`：事务内清空事实 + 两篇文档 + 水位线；`resetCursors` 时删除 `memory_cursors` 中该角色记录，使下次回复重新整理全部会话。

边界处理：

- 摘要器在后台运行（`chat_controller` 触发）时用户清空记忆存在“写回覆盖”竞态：清空/删除操作前若该角色正在摘要，先等待结束或标记代数（generation）让过期摘要落库前重新读取并放弃写入；至少在 `memory_summarizer.dart` 写回前校验角色记忆版本号/是否被清空。
- 删除长期事实后，游标已推进的窗口不会重新生成已删事实（默认符合预期）；删除文档节同理，未来摘要以剩余文档为旧摘要继续增量更新。

### 1.3 UI（`character_memory_page.dart`）

- AppBar 增加「选择 / 管理」入口（`Icons.checklist`），或在 tab 1 顶部提供「多选」按钮；长按条目也可直接进入选择模式并选中该项。
- 选择模式：
  - 当前 tab 的每条条目前显示 Checkbox，标题栏变为「已选 n 项 / 取消」，支持全选（当前页签）、取消全选。
  - 底部操作条：`删除 (n)`（危险色）+ `清空全部`（仅管理菜单或底部溢出）。
  - tab 0/2 复用同一选择模型：选择单位是「节」，每节卡片可勾选。
- 确认弹窗明确数量与不可恢复；「清空全部记忆」二次确认（说明将清除长期事实+两篇文档）。
- 导出 PNG/Word 在选择模式下禁用；空态与刷新沿用现有 `_load()`；删除后局部更新状态并保持滚动位置。

### 1.4 测试

- 仓储：批量删多条、跨角色 id 不删、空列表、>500 分块、清空、`setMemoryDocs` 不覆盖角色其他列与水位线、`clearAllMemory(resetCursors)` 对游标表的影响。
- 页面 widget：进入选择模式、全选/取消、确认/取消删除、节删除后原文其余部分逐字一致、清空全部、空列表状态。
- 记忆摘要并发保护（若实现 generation 校验）。
- 补中英文文案（`translations_en.dart` / `app_localizations.dart`）及 l10n 测试。

---

## 2. 对话内容批量删除（P0）

### 2.1 范围

聊天页新增消息多选模式，支持批量删除所选消息（含用户/角色/群聊消息、文本/表情包消息）；流式生成期间不可进入或禁用待删的流式消息。

### 2.2 数据层（`lib/features/chat/data/chat_repository.dart`）

- 新增 `deleteMessages(String conversationId, Iterable<String> ids)`：
  - 事务内先删 `message_variants`（按 `message_id IN (...)`），再删 `messages`（限定 `conversation_id` 防跨会话误删）；同样按 500 分块。
  - 单条 `deleteMessage` 可改为调用同一实现，保持行为一致。
- 附件文件：消息 `imagePaths` 可能被分支会话共享，默认**不删除磁盘图片**（避免误删他人引用）；如需回收，后续做引用计数检查后再删（待确认 Q2）。
- 记忆/摘要：不自动回滚已生成的记忆与游标；删除消息只影响后续上下文与标题不追溯（与现单条删除一致）。

### 2.3 UI / 状态

- 聊天页 AppBar「更多」菜单新增「批量选择」（`chat_page.dart:174`）；消息长按菜单（`message_list.dart`）保留原有动作并新增「多选」，进入时选中该条（不直接改变长按=菜单的既有交互）。
- 选择模式顶栏：`×` 退出、标题「已选 n 条」、动作「全选 / 取消全选」；底部栏「删除 (n)」。
- 消息气泡左侧显示选择勾选态，点击气泡切换选中；群聊各类消息均按消息 id 选择。
- 删除前确认弹窗（`删除 n 条消息？删除后不可恢复`）；删除后退出选择模式、保持滚动位置；`ui.isStreaming` 时禁用选择入口或隐藏勾选（流式消息不可选）。
- 状态放在 `ChatPage`/`MessageList` 局部状态即可，删除直接走 repository 的 watch 流自动刷新；如需可在 controller 增加薄封装处理停止朗读/语音队列中待播消息。

### 2.4 测试

- 仓储：删除多条（含 variants 级联）、空列表空操作、跨会话 id 不删、>500 分块、单条删除兼容。
- Widget：进入/退出选择模式、选中计数、全选/取消、确认与取消、流式中禁用、删除后消息列表刷新且会话仍在。
- 手动验证（MuMu）：单聊与群聊批量删除、长按菜单兼容、流式期间行为。

---

## 3. 网页端角色编辑器 + 可选云端角色卡（P1）

### 3.1 架构与隐私边界调整

**采用：纯前端静态编辑器 + 云端角色卡，所有功能统一登录门禁。**

- **登录门禁（所有功能）**：未登录（无令牌或令牌失效）只能看到登录 / 注册 / 找回密码界面，网页编辑器的一切能力（本地导入、编辑、导出、草稿、云端列表、上传/保存/删除）都在登录后可用；退出登录立即回到门禁页。
  - 服务端所有新增 `/api/v1/characters*` 接口未登录一律 401；网页端登录态失效（任意接口返回 401）时清除本地令牌并跳回门禁页。
  - 仅认证本身必需的接口保持公开：`/auth/*`、`/health`；其余业务接口已有登录校验的保持不变。
  - App 端已有全局登录门禁 `ServerAuthGate`（`lib/features/server/presentation/server_auth_gate.dart`，未登录只能看到登录/注册/找回密码页），新功能直接复用，不新增绕过入口。
- 登录只在用户显式点击「上传到云端 / 保存到云端」时才把**该张角色卡**（人设文本、档案、世界书、立绘）上传到服务器；首次上传需勾选知情同意。本地编辑/导出不上传数据。
- 本地草稿（IndexedDB）按登录用户 id 分区存储，退出登录时清除当前用户的本地草稿与令牌（避免多账号串数据）；不自动上传/后台同步。
- 服务端**仍然不接收**：对话内容、角色记忆、API Key、表情包、桌宠模型、设置等其他本地数据。
- 需同步更新隐私说明：`server/app.py` 模块注释、`server/README.md` 隐私边界、官网/App 用户协议与隐私政策、应用商店数据安全声明（新增“用户上传的角色卡内容”）。
- 不做：Flutter Web 整应用、服务端存储对话/记忆、自动云同步（仅手动快照）、公开分享/角色市场（后续另议）。

### 3.2 服务端：用户云端角色卡（`server/app.py`，零第三方依赖）

**存储（schema 新增，启动时 `CREATE TABLE IF NOT EXISTS`）：**

- `user_character_cards`：
  - `id INTEGER PRIMARY KEY AUTOINCREMENT`
  - `user_id INTEGER NOT NULL`（索引；关联 users，账号删除时级联清理）
  - `name TEXT NOT NULL`
  - `format TEXT NOT NULL DEFAULT 'v3'`（v2 / v3 / png）
  - `card_json TEXT NOT NULL`（规范化角色卡 JSON，不含立绘）
  - `avatar_file TEXT`（如 `characters/{user_id}/{id}.png`，相对数据目录）与 `avatar_sha256 TEXT`、`avatar_size INTEGER`
  - `revision INTEGER NOT NULL DEFAULT 1`
  - `created_at INTEGER NOT NULL`、`updated_at INTEGER NOT NULL`
- 立绘文件落盘 `data/characters/{user_id}/{id}.png`（避免大 BLOB 撑大 SQLite；路径由服务端整数 id 生成，无路径穿越）；删除卡片/删除用户时同步删文件。
- 限制默认值（可调环境变量）：单卡卡片 JSON ≤ 512KB、立绘 ≤ 2MB（原图）、每用户最多 50 张 / 立绘合计 20MB；超限返回 400/413 可读中文错误。
- 请求体上限：现有全局 `MAX_BODY_BYTES = 64KB` 保持不变；仅角色卡接口使用单独的读取上限（约 4MB，base64 立绘 2MB 约 2.7MB）并复用统一路由/鉴权。为新接口补充鉴权与大小校验，避免 DoS。

**接口（全部需 `Authorization: Bearer <JWT>`，沿用 `{code, message, data}` 包装格式）：**

| 方法 | 路径 | 说明 |
| --- | --- | --- |
| GET | `/api/v1/characters` | 当前用户的云端角色卡列表：`{id, name, format, revision, hasAvatar, createdAt, updatedAt}` |
| POST | `/api/v1/characters` | 上传新角色卡：`{name, format, card, avatarBase64?}`；服务端校验 card 为对象、名称非空、字段类型/长度、`extensions.xinyu.reply` 取值（如存在）、立绘为合法 PNG（按文件头/尺寸/大小）后入库 |
| GET | `/api/v1/characters/<id>` | 详情：完整 `card` + `avatarBase64`（或分开的 `/avatar` 二进制接口） |
| PUT | `/api/v1/characters/<id>` | 更新：需携带 `revision` 做乐观锁；不匹配返回 409 冲突，避免网页与 App 互相覆盖 |
| DELETE | `/api/v1/characters/<id>` | 硬删除卡片与立绘文件 |
| GET | `/api/v1/characters/<id>/avatar` | 返回 PNG 字节（需鉴权 + 归属校验） |

- 所有读写强制 `user_id == 当前登录用户`，跨用户访问返回 404/403（不泄露存在性）；管理后台不提供查看/下载用户角色卡内容的入口（仅可统计数量），防止越权浏览用户创作内容。
- `API_VERSION` 升至 `1.1.0`；登录/注册/令牌逻辑不变。网页与 App 复用同一个账号体系。

**测试（`server/test_app.py`）：**

- 未登录/过期令牌 401（覆盖全部角色卡接口与所有方法）；跨用户访问/修改/删除 403/404；列表只返回自己的卡片。
- CRUD、revision 冲突 409、非法 JSON/字段类型/超大请求/非法 PNG/超出单用户配额。
- 删除用户后其角色卡记录与立绘文件一并清理（更新现有删除用户测试）。
- 确认问卷/心跳/公告等既有接口不接受也不存储角色卡字段（隐私回归）。

### 3.3 网页编辑器（`website/editor/`）

零依赖静态页，部署到 `https://ineermostwords.sigborn.xyz/editor/`；桌面优先、移动端响应式；中英文；沿用官网视觉；无 CDN。

**登录门禁（访问 `/editor/` 第一步）：**

- 进入页面先检查本地令牌（`ineermostwords_token`，与账号中心共用）并调用 `GET /api/v1/user/info` 校验；无令牌/失效显示登录 / 注册 / 找回密码表单（复用账号中心接口），校验通过后才渲染编辑器。
- 顶栏显示当前账号与「退出登录」；退出或任一请求返回 401 时清令牌、清当前用户本地草稿、回到门禁页。
- 所有编辑器操作（本地导入/编辑/导出/草稿 + 云端列表/上传/保存/删除）仅在登录态下可见可用；不提供游客模式或跳过入口。
- 安全说明：静态页面上的门禁是 UI 层，真正的访问控制由服务端对所有云端接口强制校验 JWT 与归属；仅同源请求，不加载第三方脚本，无 CDN。

**本地编辑（登录后）：**

- 导入：拖拽/选择 `.json`（ST V1/V2/V3）与 `.png` 角色卡（解析 `tEXt`/`iTXt`/`zTXt` 的 `ccv3`/`chara` base64 JSON），保留原图作为立绘。
- 页签：基础（name/description/personality/scenario/firstMessage/exampleDialogue/alternateGreetings/tags）、档案（对齐 `CharacterProfile` 八个分区 30+ 字段，读写 `extensions.xinyu` v1）、高级（system_prompt/post_history_instructions、**回复设置（心语专属）**：条数 1–8 / 长度预设与自定义，写入 `extensions.xinyu.reply`、跟随全局则省略、立绘裁剪、只读未识别扩展）、世界书（keys/content/position/depth/priority/enabled）。
- 保真：未识别根字段、`data` 未识别字段、第三方 `extensions`、世界书未映射字段往返保留（对齐 `character_card_exporter.dart`）。
- 导出：ST V2 JSON、ST V3 JSON、PNG 角色卡（Canvas 写 `chara`/`ccv3` tEXt，UTF-8 安全 base64）；导出前展示与 App 一致的丢字段告警。
- 本地草稿：IndexedDB 多草稿，按 `user_id` 分区（明确提示仅保存在当前浏览器，退出登录清除）。

**云端角色卡（登录后）：**

- 云端列表：查看、打开编辑、重命名/删除（二次确认）、下载导出到本地文件。
- 上传：「上传到云端」（本地卡或新卡）；首次弹知情同意说明，明确会保存哪些字段。
- 保存：携带 `revision` 的 PUT；409 冲突弹窗（重新加载服务器版本 / 强制覆盖并生成新 revision）。
- 退出登录不影响云端卡片；删除云端卡片即硬删除。

### 3.4 App 端对接云端角色卡

- API 客户端：`lib/core/server/server_client.dart` 增加角色卡方法（列表/上传/详情/更新/删除；复用现有 token 与错误处理）；新增 `cloud_character_repository.dart` 与测试。
- 本地关联表（schema v21）：新增 `character_cloud_links(character_id PK, cloud_card_id, cloud_revision, synced_at)`，不往 `characters` 表加列，避免 `CharacterRepository.save` 整行 upsert 覆盖。
- 入口与交互（均需登录，复用现有账号/登录门禁）：
  - 角色编辑页/角色详情菜单：「上传到云端」——仅当前这一张卡，弹知情同意确认，上传当前角色卡 + 立绘；成功后记录 `cloud_card_id`/`revision`。
  - 角色列表新增「云端角色卡」页：查看云端卡片（名称、立绘、更新时间）；操作：`导入为新角色` / `更新本地角色（仅当已关联且云端 revision 更新，需确认）` / `删除云端`。
  - 本地离线修改不自动上传；再次上传时提示“将覆盖云端版本”并校验 revision（冲突提示先下载或覆盖）。
- **回复设置同步**：上传到云端时当前角色的回复条数/长度一并写入 `card_json.extensions.xinyu.reply`（跟随全局则移除该键）；从云端导入/更新本地角色时把 `xinyu.reply` 写回本地 `character_reply_settings`（缺失则清除=跟随全局）。
  - 三方合并规则：本地值 == 上次同步快照 → 直接采用云端值；云端值 == 上次同步快照 → 保留本地值并提示“本地有未上传修改”；两边都改且不一致 → 弹窗按维度（条数 / 长度）分别选择「保留本地」或「使用云端」，确认后写本地并更新链接快照；下次上传把选择结果同步到云端。
  - 角色列表的本地批量应用同样只改本地，随后通过上传/更新云端卡同步；不自动拉取/推送，不做后台同步。云端卡片与本地版本快照互不影响。

### 3.5 格式对齐与复用

- 新增 `docs/character-card-format.md` 记录字段映射与 `extensions.xinyu` 结构（含可选 `reply: {maxSegments, maxChars}`），作为 Dart 导入/导出、JS 编辑器、服务端校验的共同契约。
- 编辑器核心解析/合并/导出逻辑拆为纯函数模块（`editor-core.js`），Node `node --test` 覆盖；准备夹具卡（V2 JSON、V3 JSON、PNG、带未知字段卡、含世界书卡），Dart 测试与 JS 测试共用做往返校验。
- 服务端校验只做结构/大小/安全性检查，不做字段归一化重写，保证往返无损。
- 网页编辑器登录门禁行为纳入实测清单：无令牌直达 `/editor/`、令牌过期、退出登录、多账号切换时草稿分区与云端列表隔离。

### 3.6 入口与部署

- `website/editor/` 随官网 GitHub Pages 与自建站发布；官网导航/页脚加「角色卡编辑器」入口。
- App 角色编辑页「导出角色卡」附近增加「在网页端编辑」说明/外链（`url_launcher` 已有）。
- 更新 `server/README.md`（新接口、备份包含 `data/characters/`、隐私边界改为“仅存储用户主动上传的角色卡”）、官网/App 隐私说明、本计划和格式文档。

---

## 4. 角色回复条数与长度（P0）

### 4.1 设置模型

两个用户可控维度：

- **每轮回复条数** `replyMaxSegments`：一轮回复最多拆成几条消息气泡，范围 1–8，默认 4（保持现状）。
- **每条回复长度** `replyMaxChars`：每条消息的字数上限，预设「简短 30 / 适中 80 / 较长 150」+ 自定义 20–500，默认 80；对应提示词句数约束：30→1 句内、80→1–3 句、150→2–5 句、自定义按字数折算。
- **作用域（三级）**：全局默认（`app_settings` KV：`reply_max_segments`、`reply_max_chars`，读写自动 clamp）→ **角色单独配置**（可跟随全局，或为该角色指定条数/长度）→ 单会话覆盖（`conversations.reply_max_segments`、`reply_max_chars`，nullable=跟随角色/全局）。
  - 生效优先级：**会话覆盖 > 角色配置 > 全局默认**；每一级都支持「跟随上一级 / 自定义」。
  - 群聊中每位发言者按**自己的角色配置**解析（会话覆盖若存在则优先于角色配置），未配置角色的成员回退全局默认。
- **批量选择应用**：角色列表支持多选角色，一次性为所选角色应用回复条数/长度配置，或批量恢复为跟随全局；两个维度可分别选择「不修改 / 跟随全局 / 自定义值」。
- 角色卡 `interaction.replyLength` 保留为角色风格描述（不破坏导入导出），提示词中明确输出格式规范里的条数/长度设置优先。
- **本地与云端同步**：角色回复配置以可选扩展 `extensions.xinyu.reply = {maxSegments?, maxChars?}` 随角色卡往返（导出 JSON/PNG、导入、网页端编辑、云端上传/下载），本地仍以 `character_reply_settings` 表为运行时数据源，导入/导出/云端操作时与扩展字段双向同步；未配置/缺字段=跟随全局。不改变标准 SillyTavern 字段，不识别该扩展的第三方工具会原样忽略。

### 4.2 数据层（schema v21，与云端关联表同一迁移）

- `conversations` 增加 `reply_max_segments INTEGER NULL`、`reply_max_chars INTEGER NULL`；`ChatRepository` 增加 `setConversationReplySettings(...)` 读写、`watchConversation` 带出字段。
- 新增表 `character_reply_settings`（实现名 `character_reply_overrides`）：`character_id TEXT PRIMARY KEY`、`reply_max_segments INTEGER NULL`、`reply_max_chars INTEGER NULL`、`updated_at INTEGER NOT NULL`；**列/行缺失 = 该维度跟随全局**（支持按维度独立跟随）。独立成表，不往 `characters` 表加列，避免 `CharacterRepository.save` 整行 upsert 覆盖；删除角色时级联删除该行。
- `CharacterRepository` 新增：`getCharacterReplySettings(id)`、`getAllCharacterReplySettings()`（列表页展示哪些角色有单独配置）、`setCharacterReplySettings(id, {segments, chars})`、`clearCharacterReplySettings(id)`、`applyReplySettingsToCharacters(ids, {segments: keep/inherit/value, chars: keep/inherit/value})`（单事务，部分维度「不修改」时保留该角色原有值，两维都恢复跟随则删行）。
- 新增解析器（纯函数，便于测试）：`resolveReplySettings(conversationOverride, characterSettings, globalDefault)` 返回生效条数/长度及来源（会话 / 角色 / 全局）；`chat_controller` 与 UI 共用。
- `app_settings_repository.dart` 增加全局读写与范围校验（1–8、20–500）。
- `app_database.dart` migration v20→v21 补列 + 建表 + 迁移测试（同时覆盖 `character_cloud_links` 新表与 `character_reply_settings`）。
- **角色卡导入/导出同步**：`CharacterCardExporter._buildExtensions` 在 `extensions.xinyu` 中按需写入 `reply`（仅在角色有单独配置时写入；也提供工具函数生成带 `reply` 的卡 JSON 供云端上传）；`SillyTavernImporter` 解析 `extensions.xinyu.reply` 并校验范围（越界丢弃/夹取并告警），导入新角色时写入 `character_reply_settings`，更新已有角色时按导入策略覆盖本地配置；不导出时清空则省略该键。
- **云端同步字段**：云端卡片沿用 `card_json` 内的 `extensions.xinyu.reply` 作为唯一来源，不新增冗余列；服务端校验 `reply.maxSegments`（1–8 整数）与 `reply.maxChars`（20–500 整数），非法值拒绝或忽略（按现有校验风格统一拒绝并返回可读错误）。
- **本地-云端冲突检测**：`character_cloud_links` 增加 `synced_reply_segments`、`synced_reply_chars`（可空，记录上次同步时的值）；本地 `character_reply_settings.updated_at` / 链接快照用于判断本地是否有改动。上传/下载/更新云端卡时双向同步回复配置，冲突按维度合并（见 3.4）。

### 4.3 提示词与解析行为

- `PromptAssembler.assembleDetailed` 接收 `replyMaxSegments` / `replyMaxChars`（默认值保持现有 4 段 / 80 字行为），动态生成最后一条 system 的输出格式规范：
  - 长度条款：「每条消息控制在 X 字以内（约 Y 句）」。
  - 分段条款：N=1 时明确「只发一条，不要输出 [P]」，并用单段示例；N≥2 时写明「一轮最多 N 段，段间单独一行 [P]」，示例按 N 调整（N=1 不给 `[P]` 示例）。
  - 情绪/动作标签规范保持不变；`PromptUsage.systemTokens` 反映动态文案长度。
- `SegmentSplitter` 改为可配置 `maxSegments`（默认 4 保持兼容）：
  - N=1 时不做任何分段；`[P]` 独行不切段，也**不再作为字面文本输出**（丢弃/并入换行），避免气泡出现脏标记；达到上限后的 `[P]` 行同样按普通换行处理而不是漏字面。
  - `flush` 尾部孤立 `[P]` 一律丢弃。
- 兜底补切 `splitLongReply` 接收 `maxParts = N`、`softLimit = X`：N=1 不拆；N>1 时按空行/句子切分并均匀合并到不超过 N 条，单条不超过约 X 字；不截断模型原文内容。
- `chat_controller`：每轮回复开始时按「会话覆盖 > 该发言角色配置 > 全局默认」解析生效设置，传入提示词组装、`SegmentSplitter` 与兜底补切；流式中修改设置仅对下一条回复生效；群聊中每位发言者按自己的角色配置解析（会话覆盖优先）。
- `max_tokens` 不被强制覆盖（沿用 API 供应商配置与 `length` 截断重试逻辑），长度主要靠提示词与分段解析控制。

### 4.4 UI

- 设置页「对话」区域：每轮回复条数（1–8 步进/滑杆）、每条回复长度（预设 chips + 自定义字数输入），说明「仅影响之后的回复」。
- 角色编辑页新增「回复设置」区块（基础/档案/高级页签之外的入口或高级页签内）：开关「为此角色单独配置」，开启后可设置条数/长度；关闭=跟随全局；保存随角色保存。
- 角色列表批量应用：长按或 AppBar「管理」进入多选模式（勾选/全选角色），底部操作「批量回复设置」→ 弹窗中两个维度分别选「不修改 / 跟随全局 / 自定义值」→ 确认后单事务应用到全部选中角色，提示成功数量；已有单独配置的角色可在列表中展示小标记/副标题。
- 聊天页「更多」菜单新增「回复设置」：显示当前生效值及来源（会话 / 角色 / 全局），可选择跟随上一级或为当前会话单独设置；支持「恢复跟随」；保存后下一轮生效。
- 角色编辑页 `interaction.replyLength` 字段增加辅助说明（风格描述，实际条数/长度受回复设置与输出格式规范约束）。
- 中英文文案（`app_localizations.dart` / `translations_en.dart`）。

### 4.5 测试

- Prompt：默认参数输出与现有一致；N=1 无 `[P]` 指令、有单段示例；N=2/8 与各长度预设/自定义文案正确；clamp 边界。
- `SegmentSplitter`：可配置 N 的分段、N=1、超上限 `[P]` 被吞掉不落字面、尾部孤立标记、`flush`。
- `splitLongReply`：`maxParts` 与 `softLimit` 生效、N=1 不拆、均匀合并、纯标点碎片合并。
- controller：解析优先级「会话覆盖 > 角色配置 > 全局」、轮次开始时取值、流式中修改不影响当前轮、群聊多发言者各用自身角色配置、兜底补切参数。
- 仓储/设置：clamp、持久化；角色配置 CRUD、批量应用（两维不修改/跟随/自定义组合）、删除角色级联；迁移 v20→v21。
- 同步：导出 JSON/PNG 含 `extensions.xinyu.reply`、无配置时省略；导入还原并校验越界值；云端上传/下载/更新双向同步、三方合并规则（仅本地改 / 仅云端改 / 双方冲突按维度选择）、链接快照更新；服务端 `reply` 字段校验测试。
- Widget：设置页控件、角色编辑页回复设置区块、角色列表多选批量应用弹窗、聊天页回复设置 sheet（显示来源与恢复跟随）、云端冲突按维度合并弹窗。
- Web：编辑器读写 `extensions.xinyu.reply`、本地文件往返保留、云端 PUT revision 冲突处理。
- 真机（MuMu）：1/2/4/8 条分段效果、30/80/150 字长度效果、群聊、流式中修改延迟生效。

---

## 5. 里程碑与验收

| 里程碑 | 内容 | 验收 |
| --- | --- | --- |
| M1 | 记忆批量删除（仓储 + 记忆页选择模式 + 测试） | 长期事实多选/全选/清空、两篇文档按节多选/清空、确认弹窗、并发保护；全量测试通过 |
| M2 | 消息批量删除（仓储 + 聊天页选择模式 + 测试） | 单聊/群聊多选删除、全选、流式禁用、variant 级联清理、跨会话隔离 |
| M3 | 回复条数与长度设置（全局 + 角色单独配置 + 会话覆盖 + 角色批量应用 + 角色卡/云端同步 + 提示词/分段/兜底 + 测试） | 1–8 条与 20–500 字可调、三级优先级正确、单角色配置与角色列表多选批量应用/恢复跟随可用、N=1/SegmentSplitter/兜底行为符合预期、设置页/角色编辑页/聊天回复 sheet 可用、导出/导入与云端上传/下载/冲突合并可同步回复配置、v20→v21 迁移通过 |
| M4 | 服务端云端角色卡 API + 隐私文档更新 | 未登录/过期令牌全部 401、归属隔离、乐观锁、大小与配额、PNG 校验、删除用户级联测试通过；隐私说明同步更新 |
| M5 | 网页编辑器（全功能登录门禁 + 本地编辑 + 云端角色卡） | 未登录只能看到登录门禁页，登录后才出现编辑器与云端列表；令牌失效/退出登录回到门禁并清草稿；夹具卡往返后 App 可导入且未知字段/世界书/xinyu 档案无损；上传/编辑/冲突/删除在 `/editor/` 实测通过 |
| M6 | App 云端上传/导入对接 + 双语文案 + 真机回归 | 复用全局 ServerAuthGate，未登录不可进入新入口；角色自主上传/下载/关联更新/删除可用；`flutter analyze` 0、全量测试通过、MuMu 回归；发布 v2.4.0 |

预计改动文件：

- Dart：`character_repository.dart`、`character_memory_page.dart`、`memory_summarizer.dart`、`character_edit_page.dart`、`character_list_page.dart`、`character_card_exporter.dart`、`silly_tavern_importer.dart`、`chat_repository.dart`、`chat_page.dart`、`message_list.dart`、`prompt_assembler.dart`、`segment_splitter.dart`、`chat_controller.dart`、`app_settings_repository.dart`、`settings_page.dart`、`server_client.dart`、新增 `cloud_character_repository.dart` / 云端角色页、`app_database.dart`（v21 新表/新列 + 迁移测试）、`providers.dart`、`translations_en.dart` / `app_localizations.dart`、对应测试。
- Server：`server/app.py`（表、接口、校验、删除用户级联）、`server/test_app.py`、`server/README.md`。
- Web：`website/editor/*`（含 `editor-core.js` 与 Node 测试、夹具）、`website/index.html`、`website/README.md`、隐私说明页。
- 文档：本计划、`docs/character-card-format.md`。

---

## 6. 待确认事项

1. **清空记忆是否重置游标**：默认清空后不重新整理旧会话（删掉的就没了）；是否需要一个「重置并重新整理全部历史」选项？
2. **删除消息是否清理磁盘图片**：默认保留附件文件避免分支共享误删；是否需要无引用检测后回收？
3. **云端配额默认值**：每用户 50 张 / 单卡 JSON 512KB / 立绘 2MB / 总立绘 20MB 是否合适？
4. **云端内容是否加密**：默认依赖 HTTPS + JWT 归属校验 + 服务端磁盘保护（与现密码哈希同一安全边界）；是否需要应用层加密（会增加密钥管理与找回复杂度）？
5. **云端角色卡是否仅自己可见**：默认仅本人可读写、管理员后台不可查看内容；是否需要后续做分享/公开角色市场？
6. **回复条数/长度的作用域与范围**：默认「全局默认 → 角色单独配置 → 单会话覆盖（会话 > 角色 > 全局）」，支持角色列表多选批量应用/恢复跟随，并随角色卡导出/导入与云端角色卡双向同步（冲突按维度选择）；范围 1–8 条、30/80/150 字预设 + 20–500 自定义，是否满足？
7. **同步方式（已确认）**：回复配置本地与云端同步采用**手动上传/下载 + 冲突按维度选择合并**，不做后台自动同步。
