# 心语 v2.2.0

> 2026-12-12 · `2.2.0+16` · schema v20 · 515 项测试通过

## 下载

- 安装包：`app-release.apk`
- 要求：Android 7.0（API 24）及以上；覆盖安装即可保留数据
- 大小：82.6 MB（86,627,108 bytes）
- SHA-256：`C71B6B779ED3C700E4869D4B5647EA0E7371432E375E15F0DFBAC2A6CD126F8F`

## 本次亮点

### 群聊

- 支持 2–3 个角色同群；用户发言后默认全员依次回复，并可自动拌嘴 0–3 轮。
- 群成员面板：静音/恢复、上移/下移、增删成员、点成员 Force Talk（让 TA 回复下一条）。
- 每位成员可单独选择 API 供应商/模型，多个模型可以同群。
- 群聊顶栏显示成员头像；消息气泡按发言者显示角色名与头像。
- 修复发言人归属：用户消息和其他角色消息都有明确标识，AI 不再把用户的话误当成其他角色的台词；昵称与角色重名时自动追加「（用户）」。

### 用户资料

- 新增用户昵称与头像：设置 → 个人资料。
- 群聊中用户消息使用自定义昵称/头像；留空时回退「用户」。

### 中英双语

- 设置 → 配置 → 界面语言：跟随系统 / 简体中文 / English。
- 全量界面文案双语：启动页、导航、设置、聊天、群聊、角色工坊、角色编辑（基础/档案/高级）、世界书、记忆、版本历史、表情包、资产、桌宠、语音设置、API 供应商、公告与主要错误提示。
- 日期/时间分隔、上下文用量、空状态与 SnackBar 同步本地化。
- 说明：语言选项只影响 App 界面；AI 回复语言仍由角色卡和模型决定。

### 默认角色「羽伊」

- 内置 V3 角色卡（内容来自 `羽伊_v3.json`，作者：幻绝之梦）。
- 首次启动自动导入，来源标记「内置角色」；删除后不会再次自动出现。
- 附带头像、分段开场白与完整档案字段。

### 启动公告

- 展示 GitHub / Gitee 仓库入口，鼓励点 Star 支持更新。
- Gitee 行增加国内提示：国内用户建议使用 Gitee。
- 附 QQ 交流群：`1137573932`，可一键复制。
- 「七天内不再提示」勾选后静默 7 天，到期自动恢复显示。

### 底部导航

- 四个页签换成角色立绘图标，选中/未选中使用不同表情。
- 图标尺寸加大，底栏高度相应调整。

### 体验与可靠性

- **记忆显示**：本地保存完整记忆，只在注入提示词时按预算裁剪；长期事实不再在 40 字处硬切。记忆页补齐底部安全区，避免被系统导航栏遮挡。
- **会话背景板**：固定在顶栏之下、输入栏之上；键盘弹出时不再移动或被顶栏遮挡；新背景按显示区域比例裁剪。
- **角色工坊**：AI 改写建议不再限制 4 行；应用后可在草稿卡展开查看完整正文。
- **语音解耦**：TTS/ASR 与聊天模型分离；选中 MiMo 供应商 Key 失效时自动尝试其他 MiMo 供应商；OpenAI 兼容档填 MiMo 地址会自动改用 MiMo 语音协议；错误提示显示首选引擎的真实原因。
- **质量**：`flutter analyze` 0 问题，515 项测试通过。

## 升级说明

- 数据库 schema v20：只新增列/表，不重建旧表；建议 `adb install -r` 覆盖安装，不要卸载。
- 旧版本中已被截断的记忆无法自动还原；下次记忆整理后会保存完整内容。
- 首次启动会多出内置角色「羽伊」，可在工坊中编辑或删除。
- 语言默认跟随系统；可在设置中随时切换。
- 语音供应商如有多个 MiMo 配置，建议在设置 → 语音中确认选中的供应商 Key 有效。

## 已知限制

- 群聊最多 3 人；目前仍是按成员顺序轮转，Natural / Selector 等发言策略在后续版本。
- 自动拌嘴暂不朗读；角色专属 TTS 音色与 Live2D 绑定尚未接入。
- 界面语言不改变 AI 回复语言。
- release APK 仍使用 debug 签名，上架商店前需替换正式 keystore。
- iOS 仍为实验性无签名 IPA，需要自行重签名安装。
- 数据纯本地保存，无云同步；Android 系统自动备份已关闭。

## English

### Xinyu v2.2.0

- **Group chats**: 2–3 characters per group, all-member replies, 0–3 auto-banter rounds, member mute/reorder/add/remove, Force Talk, and per-member API providers. Speaker attribution is now explicit so characters no longer confuse the user with other AI members.
- **User profile**: custom nickname and avatar, used in group chats; falls back to "User" when empty.
- **Chinese / English UI**: Settings → Interface Language (Follow System / 简体中文 / English). All screens, dialogs, empty states, and major error messages are localized.
- **Built-in character "Yui"**: official V3 card, seeded on first launch, editable/deletable, and not re-created after deletion.
- **Launch announcement**: GitHub / Gitee Star links, a Gitee note for mainland users, QQ group `1137573932`, and a 7-day snooze option.
- **Fixes**: full memory storage with prompt-time truncation only; background board between the top bar and input bar and stable when the keyboard opens; complete workshop suggestions; voice provider fallbacks and automatic MiMo routing for OpenAI-compatible endpoints.
- **Quality**: 515 tests passing, zero analyzer issues.

## 链接

- 宣传页：https://ineermostwords.sigborn.xyz/
- GitHub Releases：https://github.com/adcoof/ineermost_words/releases
- Gitee Releases：https://gitee.com/phantexdream/ineermost_words/releases
- QQ 交流群：1137573932
