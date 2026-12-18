# 心语 v2.4.0

> 2026-12-18 · `2.4.0+19` · schema v22 · 578 项测试通过

## 下载

- 安装包：`app-release.apk`
- 要求：Android 7.0（API 24）及以上；覆盖安装即可保留数据
- 大小：84.9 MB（89,074,073 bytes）
- SHA-256：`2BDC1B707DBB501AADCD50EFD681B9A528D4D5391FC6EC59A35D294D43ED81A4`

## 本次更新

### 批量操作

- 角色记忆页支持多选、全选、按节批量删除与「清空全部记忆」（近期记忆 / 长期事实 / TA眼中的你），删除前确认；后台记忆摘要增加代数校验，避免整理结果把已删除内容写回
- 聊天页支持消息多选、全选与批量删除（级联清理候选回复；流式生成期间不可选）

### 回复条数与长度

- 可自主设置每轮回复条数（1–8，默认 4）与每条回复长度（20–500 字，预设 30/80/150，默认 80）
- 三级作用域：全局默认 → 角色单独配置 → 单会话覆盖（按维度独立跟随）
- 角色列表支持多选批量应用 / 恢复跟随全局
- 设置随角色卡 `extensions.xinyu.reply` 导入导出，并随云端角色卡同步；云端拉取时按维度合并冲突

### 网页端角色卡编辑器与云端角色卡

- 新增 `https://ineermostwords.sigborn.xyz/editor/`：全功能登录门禁，登录后可在浏览器导入、编辑、导出 SillyTavern V1/V2/V3 JSON 与 PNG 角色卡（完整档案、世界书、回复设置、立绘 1:1 裁剪），支持本地草稿与云端角色卡管理
- 服务端（API 1.1.0）新增用户主动上传的云端角色卡接口（需登录且仅本人可访问，限额 50 张 / 卡片 512KB / 立绘 2MB / 总立绘 20MB；删除账号级联清理）
- App 角色编辑页支持「上传到云端」，角色列表新增「云端角色卡」页：导入为新角色、更新已关联本地角色（回复设置冲突按维度选择）、删除云端角色卡
- 隐私边界：只有用户主动上传的角色卡会保存到云端；对话、记忆、API Key 不会上传；管理后台不查看角色卡内容

### 其他

- 登录页隐私说明与官网说明同步更新为「默认本地，可选上传角色卡到云端」
- 角色编辑页新增「在网页端编辑」入口
- 测试增至 578 项，`flutter analyze` 无告警

## 升级说明

- 数据库 schema v22：新增 `character_reply_overrides`（v21）、`character_cloud_links`（v22）并给会话补回复覆盖列；旧数据无损
- 建议 `adb install -r` 覆盖安装，不要卸载，避免清空本地数据
- 首次打开新版仍需登录心语账号；已有本地聊天、角色、API Key 等数据保留

## 已知限制

- release APK 仍使用 debug 签名，上架应用商店前需替换正式 keystore
- 云端角色卡同步为手动上传/下载，不做后台自动同步
- 网页编辑器本地草稿仅保存在当前浏览器，退出登录会清除

## 链接

- 宣传页：https://ineermostwords.sigborn.xyz/
- 角色卡编辑器：https://ineermostwords.sigborn.xyz/editor/
- 账号中心：https://ineermostwords.sigborn.xyz/account/
- Gitee Releases：https://gitee.com/phantexdream/ineermost_words/releases
- GitHub Releases：https://github.com/adcoof/ineermost_words/releases
- QQ 交流群：1137573932
