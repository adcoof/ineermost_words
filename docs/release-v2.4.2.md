# 心语 v2.4.2

> 2026-12-24 · `2.4.2+21` · schema v22 · 584 项 Flutter 测试与 37 项服务端测试通过

## 下载

- 安装包：`app-release.apk`
- 要求：Android 7.0（API 24）及以上；覆盖安装即可保留数据
- 大小：86.5 MB（90,759,469 bytes）
- SHA-256：`C0FE7A9D0C9A64F9E7FDAE59BF357EBBB3D5BF333E8CC23F213DA4C3370CAB26`

## 本次更新

### AI 角色工坊

- 「AI 创作角色」页面新增「创作系统提示词」设置，支持多行输入、编辑与恢复默认
- 自定义内容保存在本地设置中，重新进入页面后继续生效
- 自定义提示词作为内置 JSON 格式、字段白名单和安全规则的补充，不会覆盖内置约束

### 服务端登录

- 登录 JWT 默认有效期由 24 小时延长至 30 天（2592000 秒）
- 安装脚本升级时仅将旧的默认值 86400 自动迁移为 2592000，已有自定义值保持不变
- 已登录状态继续签发普通 JWT，不新增会话表

### 质量

- `flutter analyze` 无告警；Flutter 测试 584 项通过；服务端测试 37 项通过
- schema v22 不变，覆盖安装即可保留数据

## 升级说明

- 建议 `adb install -r` 覆盖安装，不要卸载，避免清空本地数据
- 登录令牌变更由服务端部署后对新签发令牌生效

## 已知限制

- release APK 仍使用 debug 签名，上架应用商店前需替换正式 keystore

## 链接

- 宣传页：https://ineermostwords.sigborn.xyz/
- 角色卡编辑器：https://ineermostwords.sigborn.xyz/editor/
- 账号中心：https://ineermostwords.sigborn.xyz/account/
- Gitee Releases：https://gitee.com/phantexdream/ineermost_words/releases
- GitHub Releases：https://github.com/adcoof/ineermost_words/releases
- QQ 交流群：1137573932