# 一键发布与 GitHub Releases 自动构建指南

项目已配置好云端全自动构建（`.github/workflows/release.yml`）与本地一键发布脚本（`ship.ps1`）。推送后 GitHub 会并行编译并自动发布到 **Releases**：

- **Android（arm64 精简包 + universal 通用包）**：`cat_app-<ver>-android-arm64.apk`、`cat_app-<ver>-android-universal.apk`
- **Windows（安装版 + 绿色便携版）**：`cat_app-<ver>-windows-x64-setup.exe`（标准安装向导，带桌面/开始菜单快捷方式与覆盖升级）、`cat_app-<ver>-windows-x64.zip`（免安装便携包，解压后双击 `cat_app/cat_app.exe`）
- **iOS（未签名 `.ipa`）**：`cat_app-<ver>-ios-unsigned.ipa`（AltStore / Sideloadly / TrollStore 自签安装）
- **校验文件**：`SHA256SUMS.txt`

---

## 一、日常使用（只需一行命令）

在仓库根目录 `cat_app` 运行 PowerShell：

```powershell
# 1. 日常推送最新版（自动提交 + 推送 main -> 更新 Releases 里的 latest 预发布版）
.\ship.ps1 "修复xxx"

# 2. 发布指定正式版本号（自动改 pubspec.yaml + 提交 + 推送 + 打 v0.1.0 标签 -> 创建正式 Release）
.\ship.ps1 -Version 0.1.0 "首个正式版"

# 3. 自动递增版本号发正式版（patch=小版本+1，minor=中版本+1，major=大版本+1）
.\ship.ps1 -Bump patch "修复若干问题"
```

也可以直接使用普通 `git push origin main`，同样会自动触发云端三端打包并更新 `latest`。

---

## 二、Android 正式签名（可选，只需操作 1 次，永久生效）

即使**不配任何 Secret**，直接 `.\ship.ps1` 或 `git push` 也能正常出包发布（暂用 debug 签名）。  
如果希望后续版本在手机上**直接覆盖安装升级（不卸载、不丢本地数据）**，只需运行一次：

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\setup_android_signing.ps1
```

脚本会自动：
1. 生成本地 `android/upload-keystore.jks` 与 `android/key.properties`（均已 `.gitignore` 忽略，绝不入库）；
2. 将全部签名信息打包成**单个 Secret**：`ANDROID_SIGNING_BUNDLE`；
   - 若本机已安装并登录 `gh`（GitHub CLI），**直接自动上传，全程零网页操作**；
   - 若未安装 `gh`，会自动复制到剪贴板并打开 GitHub 新增 Secret 页面，你只需填名称 `ANDROID_SIGNING_BUNDLE`、`Ctrl+V` 粘贴、点击 **Add secret** 即可。

配置好这 1 个 Secret 后，以后每次 `.\ship.ps1` 或 `git push` 都会全自动使用正式密钥签名。

> **安全提醒**：请将本地 `android/upload-keystore.jks` 与 `android/key.properties` 备份到密码管理器或安全网盘，切勿提交到 Git 仓库。

---

## 三、可选：覆盖 Supabase 云端配置

默认使用 `lib/data/cloud/supabase_config.dart` 中内置的公开配置。若后续迁移 Supabase 项目，可在 GitHub 仓库 **Settings → Secrets and variables → Actions → Variables** 中设置 `SUPABASE_URL` 与 `SUPABASE_PUBLISHABLE_KEY`。
