# 心语 v2.4.1

> 2026-12-18 · `2.4.1+20` · schema v22 · 581 项测试通过

## 下载

- 安装包：`app-release.apk`
- 要求：Android 7.0（API 24）及以上；覆盖安装即可保留数据
- 大小：86.5 MB（90,743,085 bytes）
- SHA-256：`70C6591185529FFAE220CCDD8BDE66D2D7F29FC7B2EDD387CE08CD36E886BF9A`

## 本次更新

### 服务端公告推送

- App 启动后会按平台（Android / iOS）与当前版本请求 `/api/v1/announcements`，展示后台/管理端发布的未读公告
- 公告弹窗显示标题、正文、级别（通知 / 重要 / 维护）与置顶标记
- 点击「我知道了」后按公告 id 记录已读，不会每次启动重复弹出；离线或服务器不可达时静默跳过
- 修复此前 App 只有本地写死的 Star/QQ 群公告、后台公告接口未被调用的问题

### 开屏界面

- App 开屏过渡页的方形图标替换为新的角色立绘（2:3 竖图，圆角卡片 + 霓虹光晕，按屏高自适应放大）
- 立绘改为静态展示，移除缩放回弹与淡入闪动效果

### 角色记忆批量删除修复

- 修复无小标题的记忆文档（如「角色记忆」按行记录的【MM-DD】条目）在批量选择时整篇只显示一个勾选框的问题
- 现在文档类记忆按行独立勾选，支持多选、全选、确认后逐条删除；长期记忆仍按条勾选
- 删除时只移除选中行，其余内容逐字保留；删除确认提示更新为「删除选中的 n 条内容？」

### 质量

- `flutter analyze` 无告警；Flutter 测试 581 项通过；服务端测试 33 项通过
- schema v22 不变，覆盖安装即可保留数据

## 升级说明

- 建议 `adb install -r` 覆盖安装，不要卸载，避免清空本地数据
- 首次打开新版仍需登录心语账号
- 安装后启动时如存在未读后台公告会自动弹出一次

## 已知限制

- release APK 仍使用 debug 签名，上架应用商店前需替换正式 keystore
- 云端角色卡同步为手动上传/下载，不做后台自动同步

## 链接

- 宣传页：https://ineermostwords.sigborn.xyz/
- 角色卡编辑器：https://ineermostwords.sigborn.xyz/editor/
- 账号中心：https://ineermostwords.sigborn.xyz/account/
- Gitee Releases：https://gitee.com/phantexdream/ineermost_words/releases
- GitHub Releases：https://github.com/adcoof/ineermost_words/releases
- QQ 交流群：1137573932
