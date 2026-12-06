# 常见问题

[← 返回 README](../README.md)

## 需要账号吗？

不需要。配对与启动墙同步走局域网，不依赖 TreeletHub 云端账号。

## 手机找不到 Mac？

1. Mac 与手机在 **同一 Wi‑Fi**（避免访客网络隔离）。
2. 手机已允许 **本地网络 / 网络发现**（iOS：设置 → TreeletHub；Android：按系统提示）。
3. Mac 上 TreeletHub 在运行，配对码仍有效。
4. 关闭 VPN 后重试（Android 上较常见）。
5. Mac **重新生成配对码** 后，需用新码重连。

## 各端都要安装吗？

手机端可单独打开本机蜂巢、小组件等。要用手机启动 **Mac 应用** 或键鼠遥控时，需要同一 Wi‑Fi 下的 Mac 伴侣端，并且 Mac 与手机都升级到 **1.3.3**（旧版无法和新版互配）。

- Mac：[CDN DMG](https://models.appda.store/treelethub/TreeletHub.dmg)
- iPhone / iPad：[App Store](https://apps.apple.com/app/treelethub-%E6%95%88%E7%8E%87-%E6%8E%A7%E5%88%B6%E5%8F%B0/id6762348247)
- Android：[CDN APK](https://models.appda.store/treelethub/TreeletHub.apk) 或 [Google Play](https://play.google.com/store/apps/details?id=com.treelet.treelethub)

## 一台 Mac 能连几部手机？

可以多部 iPhone / Android 同时配对同一台 Mac。

## Mac 版从哪里下载？

从 [产品页](https://treelet.us/treelethub/) 了解产品；安装包请用 Cloudflare CDN：
[https://models.appda.store/treelethub/TreeletHub.dmg](https://models.appda.store/treelethub/TreeletHub.dmg)（国内可达，不依赖 GitHub / Mac App Store）。

仅安装手机端无法启动 Mac 应用——需要同时安装 Mac 客户端并配对。

从旧版官网直装升级时，请先退出并删除旧的 TreeletHub Pro，再安装新包（新包 Bundle ID 为 `com.treelet.TreeletHub-Mac.direct`）。

## Pro 怎么解锁？灵动岛 / 键盘启动器在哪？

- 免费：Mac 最多 **10** 个应用 / 快捷方式。
- **一次性 $9.99** 解锁 Pro（非订阅）：无限添加、**灵动岛**、**键盘启动器** 等。
- 入口：Mac 主窗口配对码下方的开关，或右上角 **齿轮 → 灵动岛 / 键盘启动器**；也可打开「使用说明」。
- iPhone / iPad / Mac App Store 版经 App Store 内购。官网 **TreeletHub Pro** 直装包已包含 Pro，无需再买。Mac 解锁状态会同步到已配对手机。Android 以各端设置页为准。

## 手机键鼠怎么用？为什么看不到「键盘与鼠标」？

仅 **官网 TreeletHub Pro**（CDN DMG）支持。在 Mac「添加快捷方式」加入 **键盘与鼠标**，手机蜂巢点该格即可。Mac App Store 版没有这项，手机上也不会出现对应格子。首次使用请在「系统设置 → 隐私与安全性 → **辅助功能**」允许 TreeletHub Pro。

## 数据会上传服务器吗？

配对、布局与遥控默认 **仅在局域网**。详见 [隐私政策](https://treelet.us/treelethub/treelet-hub-privacy.html)。

## 如何反馈问题？

在 [GitHub Issues](https://github.com/shuzhzh/TreeletHub/issues) 提交，注明 macOS / iOS / Android 版本与复现步骤。
