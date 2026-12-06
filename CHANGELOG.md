# Changelog

本文件记录 TreeletHub 面向用户的版本变化。GitHub 仓库首页可直接打开本页；安装包说明也在 [Releases](https://github.com/shuzhzh/TreeletHub/releases)。

## [1.3.3] — 2026-12-06（全端，当前）

全端必须一起升级：配对改为 TLS + HMAC，**1.3.2 及更早客户端无法与 1.3.3 Mac 互通**。Apple build **35**；Android `versionCode` **8**。

- 官网 Direct 包改用 `com.treelet.TreeletHub-Mac.direct`，关闭沙盒，并视为已含 Pro。从旧版同 ID 直装升级时，请先退出并删除旧应用再安装。
- 局域网会话改为 TLS；配对码只留在本机 Keychain / 加密存储，链路上发送 HMAC 证明。
- Mac 安全身份变化时，手机会提示重新配对。
- 补隐私清单、加密合规键、Mac Bonjour 声明、审核备注与商店文案。

详细说明：[docs/release-notes-v1.3.3.md](docs/release-notes-v1.3.3.md)

## [1.3.2] — 2026-11-17（全端）

经 App Store Connect API 核对后统一升版：**Mac / iOS / Watch / Widget / Android = 1.3.2**；Apple build **34**；Android `versionCode` **7**。

- Mac 线上仍为 1.3.0；ASC 上曾有空的 1.3.1 草稿（未挂 build），本版改发 **1.3.2**。
- iOS 线上已是 1.3.1（build 33），不能再占 1.3.1，故与 Mac 一并升到 **1.3.2**。
- 官网直装包显示名 **TreeletHub Pro**（与 Mac App Store 伴侣端区分）。

### 手机键鼠遥控（仅官网 Pro）

- 添加快捷方式「**键盘与鼠标**」后，已配对 iPhone / Android 可把手机当触控板与键盘。
- 支持相对指针、左/右键、滚动、文字输入、修饰键，以及拖移、捏合、旋转、智能缩放、三指滑动等手势。
- Mac App Store 构建不含此项；布局同步时带 `remoteInputAvailable`，手机端自动隐藏不可用格子。
- 首次使用需「辅助功能」授权；注入仅在本机完成。

### 灵动岛

- 展开 / 贴边均可拖拽边缘调整宽高，偏好会持久化。
- 岛变大后界面元素随比例放大。
- 输入监控权限探测更可靠；键盘启动器只依赖输入监控。

详细说明：[docs/release-notes-v1.3.2.md](docs/release-notes-v1.3.2.md)

## [1.3.1] — 2026-09-29（iOS）

手机端蜂巢启动墙改为 **App Store 审核安全** 路径：只走公开 URL Scheme 与 App Store 图标，不再使用私有 LaunchServices / Family Controls。

### 蜂巢启动

- 添加页支持多选常用应用，并可搜索 App Store；图标走官方 artwork。
- 点蜂巢或桌面小组件：经 `treelethub://` 回到主应用后再 `open(url)` 启动目标应用。
- 电话改为选通讯录联系人后一键呼叫；相机走系统拍照界面（系统相机 App 没有公开 URL）。
- 无公开打开方式的系统应用（如设置）不再出现在可添加列表中。

### 搜索与目录

- 修复搜索被「能否启动」过滤导致搜不到已上架应用的问题（如「豆包」「ChatGPT」）。
- 扩充可一键打开的目录：豆包、ChatGPT、Claude、DeepSeek、Gemini、Kimi、元宝、千问等。
- 修正高德 / 京东 / 滴滴 / 喜马拉雅等过时的 bundle id，便于拉到正确图标。
- 搜到但没有公开 URL Scheme 的结果仍会显示，并标为无法加入蜂巢。

## [1.3.1] — 2026-09-18（Android）

与 iPhone 对齐：蜂巢启动墙、移除本机 AI 控制键盘与订阅门控。

- Apps 改为蜂巢启动墙（捏合 / 平移 / 长按换位）。
- 点按仅启动 Mac 应用；双指下滑显示桌面。
- 国内 CDN：https://models.appda.store/treelethub/TreeletHub.apk

详细说明：[docs/release-notes-android-v1.3.1.md](docs/release-notes-android-v1.3.1.md) · [Release](https://github.com/shuzhzh/TreeletHub/releases/tag/android-v1.3.1)

## [1.3.0] — 2026-09-18（macOS）

正式 Mac 直装包。蜂巢启动墙、一次性 Pro、灵动岛与键盘启动器一并发布。

### 灵动岛（Pro）

- 屏幕顶部贴边细条，悬停或点按展开为大面板。
- **系统应用**：本机已安装应用墙，可搜索、缩放图标。
- **工作台**：媒体播放、天气、剪贴板、文件暂存 / 配对等小组件并排使用。

### 键盘启动器（Pro）

- 松开 Control 唤出屏幕键盘浮层，按映射键启动应用。
- `Control + 按键` 可在任意 App 前台唤起或隐藏对应应用。
- 首次开启按应用名首字母自动填键；支持点击替换与拖拽换位。
- 需「输入监控」权限；不记录、不上传按键内容。

### 蜂巢启动墙

- Watch 风格蜂巢布局：捏合缩放、拖动浏览，虚线「+」添加应用 / 网页 / 系统操作。
- 新装首次为空时预填常用系统应用（只执行一次）。
- 免费最多 10 个；解锁 Pro 后不限数量。布局与已配对 iPhone / Android / Watch 同步。

### Pro

- 一次性 $9.99 买断（非订阅）：无限启动项、灵动岛、键盘启动器。
- 已购买旧年付且仍在有效期内的用户继续视为已解锁。

### 其它

- Codex 改为深链接 + 本机 CLI；ChatGPT / Cursor 在启动墙中只负责启动，不再注入按键。
- 国内下载走 CDN：https://models.appda.store/treelethub/TreeletHub.dmg

详细说明：[docs/release-notes-v1.3.0.md](docs/release-notes-v1.3.0.md) · [Release](https://github.com/shuzhzh/TreeletHub/releases/tag/v1.3.0)

## [1.2.8] — 2026-09-18（源码）

蜂巢启动墙、一次性 Pro、灵动岛与键盘启动器的源码合入。Mac 安装包随后以 **1.3.0** 发布。

详见 [docs/release-notes-v1.2.8.md](docs/release-notes-v1.2.8.md)。

## [1.3] — 2026-07-26（Android）

- Apps 页控制键盘（当时覆盖 ChatGPT / Codex / Cursor）。
- 按住说话（PTT）、左右滑动切页、双指下滑显示桌面。

[Release](https://github.com/shuzhzh/TreeletHub/releases/tag/android-v1.3) · [说明](docs/release-notes-android-v1.3.md)

## [1.2.7] — 2026-07-26（macOS）

- 与手机端 AI 控制键盘桥接（ChatGPT / Codex / Cursor）。
- 后续 1.3.0 已改为深链接 / 仅启动，不再向其他应用注入按键。

[Release](https://github.com/shuzhzh/TreeletHub/releases/tag/v1.2.7) · [说明](docs/release-notes-v1.2.7.md)

## 更早版本

- [macOS 1.2.6](docs/release-notes-v1.2.6.md)
- [macOS 1.2.4](docs/release-notes-v1.2.4.md)
- [macOS 1.2.3](docs/release-notes-v1.2.3.md)
- [iOS 1.2.5](docs/release-notes-ios-v1.2.5.md)
- [iOS 1.2.4](docs/release-notes-ios-v1.2.4.md)
