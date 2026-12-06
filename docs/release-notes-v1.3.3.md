完整变更记录见仓库根目录 [CHANGELOG.md](../CHANGELOG.md)。

## TreeletHub 1.3.3（全端） / TreeletHub Pro for macOS

营销版本全端统一为 **1.3.3**（Mac、iOS、Watch、桌面小组件、Android）。Apple `CURRENT_PROJECT_VERSION` = **35**；Android `versionCode` = **8**。

**必须全端一起升级。** 1.3.3 的配对改为 TLS + HMAC，1.3.2 及更早的手机 / Mac 无法与新版互通。

### 安全与分发

- 局域网会话使用 TLS；配对码只保存在本机钥匙串 / 加密存储，链路上发送 HMAC 证明。
- 官网 Direct 包 Bundle ID 改为 `com.treelet.TreeletHub-Mac.direct`，关闭沙盒，并视为已包含 Pro。
- 从旧版同 ID 直装升级时，请先退出并删除旧的 TreeletHub Pro，再安装新包。
- Mac 安全身份变化时，手机会提示重新输入配对码。

### 合规

- 补齐隐私清单、标准加密声明、Mac Bonjour 用途说明。
- Mac App Store 构建继续去掉键鼠注入与 Codex 本机桥。

### 下载

**https://models.appda.store/treelethub/TreeletHub.dmg**

产品页：[treelet.us/treelethub](https://treelet.us/treelethub/)

### 安装注意

1. 先升级 Mac，再升级手机。旧手机连不上 1.3.3 Mac。
2. 官网直装用户请删除旧包后安装新 DMG。
3. 允许本地网络；键鼠仍需辅助功能。
