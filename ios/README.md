# OpenMausBot iOS 原生客户端（SwiftUI）

纯原生 SwiftUI 打造的 OpenMausBot iPhone 客户端（iOS 17+，零第三方依赖），彻底告别手机网页/PWA 的视口偏移、键盘留白与非原生手势，完整对接 OpenMausBot 现有服务端 API 与 SSE 实时流。

## 核心特性

- **100% 原生 iOS 交互**：`NavigationStack` 原生左缘右滑返回、贴键盘 `safeAreaInset` 输入框、系统级 `PhotosPicker` 发图、`AVFoundation` 原生二维码扫描、`contextMenu` 长按菜单与 `UIImpactFeedbackGenerator` 触感反馈。
- **Grok 极简双色视觉**：完整适配亮色（Daylight）与暗色（Midnight）主题，Bot 回复气泡占屏宽最高 88%，告别过早换行与右侧空间浪费。
- **多 Bot 真并发群聊引擎**：内置 `ConcurrentLiveReplyEngine` 状态机，多个 Bot 在群里并行工作时可各自拥有独立的流式气泡、顶部并发光环与底部工作汇总条，支持按 Bot 独立打断或全局停止。
- **完整群聊与助手能力**：自定义群头像与 1~6 宫格成员拼贴、全体成员自主判断 / 指定默认回复模式切换、群公告与话题切换、单 Bot 暂停开关、原生审批/提问卡片、表情回应与语音朗读。
- **弱网与断点续传**：登录凭据安全存入系统 Keychain，SSE 断线自动携带 `Last-Event-ID` / `since` 游标指数退避重连，支持多端点（局域网 / Tailscale / 公网域名）自动择优直连。

## 目录结构

```text
ios/
├── OpenMausBotCore/      # 纯 Swift Package（协议模型、SSE 解析、并发气泡引擎、Markdown、Keychain、单测）
├── Sources/              # 纯原生 SwiftUI 应用代码（App、Design、State、Components、Features）
├── Resources/            # Info.plist（中文权限说明、URL Scheme）与 Assets.xcassets（AppIcon/主题色）
├── Config/               # Base.xcconfig 与 Local.xcconfig.example（个人签名隔离，已被 .gitignore 忽略）
├── scripts/sync-device.sh# 一键增量编译并无线覆盖安装脚本
└── project.yml           # XcodeGen 工程声明文件
```

## 两种装机与快速同步方式（免费个人 Apple ID 零费用）

### 通道 A：无需电脑装 Xcode —— 云端自动构建 + 手机 SideStore 一键更新（推荐立即上手）

每次推送 `ios/` 改动至 `main` 分支（或在 GitHub Actions 手动运行 `iOS Native Build & IPA`），云端 macOS 都会自动跑完单测、编译真机 `arm64` 包并更新 `ios-latest` 预发布版本中的 `OpenMausBot-unsigned.ipa` 与 `sidestore-source.json`。

1. 手机首次安装 **SideStore**（免费个人 Apple ID 即可，支持手机端自动无线续签，不再受 7 天连电脑重签限制）；
2. 在 SideStore → **Sources（软件源）** 中添加本仓库的订阅地址：
   `https://github.com/<owner>/<repo>/releases/download/ios-latest/sidestore-source.json`
3. 以后每次有新功能更新并推送到 GitHub 后，只需等待云端构建完成（约 3~5 分钟），在手机 SideStore 中点一下 **Update** 即可直接覆盖更新，登录态与本地缓存完整保留。

### 通道 B：在家秒级同步 —— 本机 Xcode Wi-Fi 无线覆盖安装（20~40 秒）

如果你希望改动完代码几十秒内直接热推到手机，可将 Xcode 安装到容量充足的外置硬盘（不占 Mac 系统盘）：

1. 运行诊断脚本查看外置盘安装与环境配置指引：
   ```bash
   ./ios/scripts/sync-device.sh --setup-xcode
   ```
2. 复制个人签名模板并填入免费个人 Apple ID 的 10 位 Team ID 与自定义 Bundle ID（文件已被 `.gitignore` 严格忽略）：
   ```bash
   cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
   ```
3. 首次用数据线配对 iPhone 并勾选 Xcode 的「Connect via network」后，以后拔掉线随时在终端执行一键无线覆盖安装：
   ```bash
   ./ios/scripts/sync-device.sh
   ```
   （在 iOS 模拟器中预览可执行 `./ios/scripts/sync-device.sh --sim`。）

## 本地运行核心单元测试

即使未安装完整版 Xcode（仅含 Swift CommandLineTools），也可在 2 秒内验证全部核心逻辑：

```bash
cd ios/OpenMausBotCore
swift run OpenMausBotCoreSelfTest
```

在完整版 Xcode 环境下还可直接运行标准 Swift Testing 套件：

```bash
cd ios/OpenMausBotCore
swift test
```
