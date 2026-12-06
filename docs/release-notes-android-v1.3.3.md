## TreeletHub 1.3.3 for Android

与全端 **1.3.3** 对齐：配对改为加密通道，`versionCode` = **8**。

### 配对

- 与 Mac 的会话走 TLS；配对码不再出现在局域网报文里。
- **必须与 1.3.3 Mac 一起升级**。旧版 Mac 无法接受新的配对证明。
- 若 Mac 重装或安全身份变化，手机会提示重新输入配对码。

### 要求

- Mac 端必须是 **1.3.3**。
- 与手机同一 Wi‑Fi 配对。

### 安装包

- CDN（国内推荐）：https://models.appda.store/treelethub/TreeletHub.apk
- GitHub 附件：`TreeletHub-Android-1.3.3.apk`（`versionCode` 8）
- 也可从 [Google Play](https://play.google.com/store/apps/details?id=com.treelet.treelethub) 安装

### 侧载安装（APK）

1. 下载 APK。
2. 在系统设置中允许「安装未知应用」（按机型路径略有差异）。
3. 打开 APK 完成安装。
4. 与 Mac 同一 Wi‑Fi，打开 TreeletHub 输入配对码连接。
