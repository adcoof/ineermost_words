# 心语 v2.2.1

> 2026-12-12 · `2.2.1+17` · schema v20 · 516 项测试通过

## 下载

- 安装包：`app-release.apk`
- 要求：Android 7.0（API 24）及以上；覆盖安装即可保留数据
- 大小：83.9 MB（87,957,221 bytes）
- SHA-256：`8EED99127D7863D7A221BA71F14B2A6DB747B1507F36E57DDBC9C08FE9D4C54A`

## 本次更新

### 羽伊 · 默认表情包

- 内置角色「羽伊」新增 21 张默认贴纸，覆盖全部 14 种心情：
  - 喜 1、怒 2、哀 1、乐 2、疑惑 1、害羞 1
  - 惊讶 2、得意 2、无语 1、害怕 1、哭泣 2
  - 爱心 1、思考 3、困倦 1
- 新安装首次启动自动导入；已有部分贴纸的羽伊会按心情数量自动补齐，不重复覆盖。
- 贴纸统一为 512px JPEG，随安装包内置，不额外联网下载。

### 说明

- 本次为内容补丁版，其余功能与 v2.2.0 一致：群聊、中英双语、用户昵称/头像、启动公告、语音多供应商兜底等。
- 数据库 schema 仍为 v20，覆盖安装不会重建旧表。

## 升级说明

- 建议 `adb install -r` 覆盖安装，不要卸载，避免清空本地数据。
- 已有羽伊贴纸会在下次启动时自动补缺；不需要手动重新导入。
- 语言设置、会话、角色、记忆全部保留。

## 链接

- 宣传页：https://ineermostwords.sigborn.xyz/
- GitHub Releases：https://github.com/adcoof/ineermost_words/releases
- Gitee Releases：https://gitee.com/phantexdream/ineermost_words/releases
- QQ 交流群：1137573932
