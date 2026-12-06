# 发布 Mac DMG / Android APK 到 GitHub Releases

本仓库通过 **GitHub Releases** 分发 Mac 与 Android 直装包。Mac 还有第二条通道：**Mac App Store 合规包**，不要和 DMG 混打。

## Mac 双分发（必读）

| 通道 | Xcode Scheme | Configuration | 键盘启动器 | 手机键鼠 | 产物 |
|------|----------------|---------------|------------|----------|------|
| 官网 / GitHub DMG（TreeletHub Pro） | `TreeletHub_Mac` | `Debug` / `Release` | 有（输入监控） | 有（辅助功能） | `./scripts/package-mac-dmg.sh` 或 `TreeletHub_Mac_release/build-dmg.sh`；Bundle ID `com.treelet.TreeletHub-Mac.direct` |
| App Store Connect | `TreeletHub_Mac_AppStore` | `AppStore` | 无 | 无 | `fastlane mac beta` / `mac release`；Bundle ID `com.treelet.TreeletHub-Mac` |

编译条件 `APP_STORE` 只加在 `AppStore` configuration。日常开发请继续用 `TreeletHub_Mac`，不要改 `HubMacFeatureFlags` 里的手写开关。

审核包会：去掉键盘启动器、手机键鼠注入，以及 Input Monitoring / Accessibility 用途说明；灵动岛不再申请屏幕录制（截图快捷方式用时再申请）。

## Mac DMG

DMG 放在 `releases/TreeletHub.dmg`，推送 **版本 tag**（如 `v1.2.7`）后由 [GitHub Actions](https://github.com/shuzhzh/TreeletHub/actions/workflows/release-dmg.yml) 自动创建 Release 并上传附件。

### 维护者步骤

1. 用 `TreeletHub_Mac_release/build-dmg.sh X.Y.Z` 生成 fancy DMG（见 skill `package-mac-dmg`）。
2. 复制到本仓库：
   ```bash
   cp TreeletHub_Mac_release/TreeletHub-Mac-X.Y.Z.dmg releases/TreeletHub.dmg
   cp TreeletHub_Mac_release/TreeletHub-Mac-X.Y.Z.dmg releases/TreeletHub-Mac-X.Y.Z.dmg
   ```
3. workflow 会按 tag（`vX.Y.Z`）自动选择 `releases/TreeletHub-Mac-X.Y.Z.dmg`。
4. 编写 `docs/release-notes-vX.Y.Z.md`（与 tag 同名，如 `v1.2.7` → `release-notes-v1.2.7.md`），并更新根目录 `CHANGELOG.md`。
5. 更新 `README.md` 中的功能说明、版本号、截图与下载链接。
6. 提交并推送 `main`，再打 tag 并推送：
   ```bash
   git add releases/TreeletHub.dmg releases/TreeletHub-Mac-X.Y.Z.dmg \
     docs/release-notes-vX.Y.Z.md README.md .github/workflows/release-dmg.yml
   git commit -m "Release macOS vX.Y.Z DMG"
   git push origin main
   git tag vX.Y.Z
   git push origin vX.Y.Z
   ```
7. 在 [Actions](https://github.com/shuzhzh/TreeletHub/actions) 确认 workflow 成功；Release 出现在 [Releases](https://github.com/shuzhzh/TreeletHub/releases)。

### README 直链（可选）

若固定文件名为 `TreeletHub.dmg`，可在 README 使用：

`https://github.com/shuzhzh/TreeletHub/releases/latest/download/TreeletHub.dmg`

（仅当 **Latest** Release 附件使用该文件名时有效。Android 发布请使用 `android-vX.Y` tag，并设置 `--latest=false`，以免覆盖 Mac 的 latest。）

## Android APK

1. 在 Android Studio 生成签名 APK，复制为：
   ```bash
   cp TreeHub_Android/app/release/treelethubX.Y.Z.apk releases/TreeletHub-Android-X.Y.Z.apk
   cp TreeHub_Android/app/release/treelethubX.Y.Z.apk releases/TreeletHub.apk
   ```
2. 编写 `docs/release-notes-android-vX.Y.Z.md`，并更新 README / SUPPORT / USER_GUIDE 下载链接。
3. 上传 Cloudflare CDN（与 Mac 同一桶，对象键固定）：
   ```bash
   UPLOAD_TOKEN="$(cat /path/to/model-cdn/.upload_token)" \
   node /path/to/model-cdn/scripts/upload-r2-multipart.mjs \
     --file releases/TreeletHub.apk \
     --key treelethub/TreeletHub.apk \
     --base https://models.appda.store \
     --version X.Y.Z
   ```
   国内直链：`https://models.appda.store/treelethub/TreeletHub.apk`
4. 创建 **非 Latest** Release（保留 Mac `latest`）：
   ```bash
   gh release create android-vX.Y.Z \
     --title "TreeletHub vX.Y.Z for Android" \
     --notes-file docs/release-notes-android-vX.Y.Z.md \
     --latest=false \
     releases/TreeletHub-Android-X.Y.Z.apk
   ```
5. 直链示例：
   - CDN：`https://models.appda.store/treelethub/TreeletHub.apk`
   - GitHub：`https://github.com/shuzhzh/TreeletHub/releases/download/android-v1.3.1/TreeletHub-Android-1.3.1.apk`
6. **Google Play**（正式轨）：用签名环境变量打 AAB 后上传：
   ```bash
   export TREELET_KEYSTORE=/path/to/treelet.jks
   export TREELET_KEYSTORE_PASSWORD=...
   export TREELET_KEY_ALIAS=key0
   cd TreeHub_Android && ./gradlew :app:bundleRelease
   python3 scripts/play_release_1_3_3.py   # 或对应版本脚本
   ```
   OAuth 凭证：`~/.config/yun/play-oauth.json`（本机私有，勿提交）。

## iOS 二维码

已包含在 `assets/ios-app-qr.png`，并在 `README.md` 中展示。更新二维码时替换该文件并 push 即可。

## 截图（可选）

将宣传截图放入 `assets/screenshots/`，并在 README 中引用，便于 GitHub 仓库首页展示。
