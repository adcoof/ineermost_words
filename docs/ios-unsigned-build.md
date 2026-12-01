# iOS 无签名 IPA 构建

> 目标：不配置 Apple 开发者证书，也能产出可交给 Sideloadly / AltStore / Xcode
> 个人团队重签名的 `.ipa`。**无签名 IPA 不能直接安装到未越狱的 iPhone**。

## GitHub Actions（推荐）

工作流：`.github/workflows/ios-unsigned.yml`

1. 把仓库推到 GitHub（含 `ios/` 与工作流）。
2. 打开 **Actions → Build unsigned iOS IPA → Run workflow**。
3. 跑完后在本次 Run 的 **Artifacts** 下载 `xinyu-ios-unsigned`，内含：
   - `xinyu-<version>-unsigned.ipa`
   - 同名 `.sha256`

也可以推送 `v*` 标签自动触发。

构建步骤：

```text
flutter pub get
cd ios && pod install --repo-update
flutter build ios --release --no-codesign
cp -R build/ios/iphoneos/Runner.app Payload/Runner.app
zip -r xinyu-<version>-unsigned.ipa Payload
```

## 本机 macOS 构建

```bash
flutter pub get
cd ios && pod install --repo-update && cd ..
flutter build ios --release --no-codesign

rm -rf build/ios/unsigned && mkdir -p build/ios/unsigned/Payload
cp -R build/ios/iphoneos/Runner.app build/ios/unsigned/Payload/
cd build/ios/unsigned
zip -r xinyu-unsigned.ipa Payload
```

## 安装 / 重签名

无签名包需要自行签名后才能装到 iPhone：

- **Sideloadly**（Windows/macOS）：拖入 IPA，登录 Apple ID，自动重签安装。
- **AltStore / SideStore**：同上，免费 Apple ID 的签名通常 7 天过期，需续签。
- **Xcode**：打开 `ios/Runner.xcworkspace`，选择个人 Team，Archive 后导出带签名的 IPA。

> 如果你有付费开发者账号，也可以直接在 Xcode 里配置 Team 后正常 Archive，
> 无需使用无签名包。

## 已配置的 iOS 能力

- Bundle ID：`app.airoleplay.aiRoleplayChat`
- 最低系统：iOS 15.0
- 显示名：心语
- 麦克风 / 语音识别 / 相册 / 本地网络权限说明已写入 `ios/Runner/Info.plist`
- `permission_handler` 已通过 `ios/Podfile` 打开麦克风与语音识别编译宏
- App 图标由 `tool/gen_ios_icons.ps1` 从 `tool/app_icon_source.png` 生成（无 alpha）
- 允许 HTTP 明文接口（`NSAllowsArbitraryLoads`），方便连接自建/局域网 API；仅
  用于 sideload，不建议直接上架 App Store

## 已知限制

- iOS 端目前是**实验性**支持：Android 上的全部系统能力（如后台任务、部分文件
  选择行为）没有逐项做 iOS 真机回归。
- 无签名包不包含推送、iCloud、后台音频等需要 entitlement 的能力。
- 每次改图标后重新运行 `tool/gen_ios_icons.ps1`。
