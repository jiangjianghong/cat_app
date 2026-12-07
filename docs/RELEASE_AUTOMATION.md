# 自动打包与 GitHub Releases 发布指南

本项目已配置 GitHub Actions 工作流（`.github/workflows/release.yml`），推送代码到 GitHub 后会在云端并行构建以下 3 个平台安装包并自动上传到 **GitHub Releases**：

- **Android（arm64 精简包 + universal 通用包）**：`cat_app-<ver>-android-arm64.apk`、`cat_app-<ver>-android-universal.apk`
- **Windows（64 位便携包）**：`cat_app-<ver>-windows-x64.zip`（解压后双击 `cat_app/cat_app.exe`）
- **iOS（未签名 `.ipa`）**：`cat_app-<ver>-ios-unsigned.ipa`（配合 AltStore / Sideloadly / TrollStore 等工具自签安装）
- **校验文件**：`SHA256SUMS.txt`

---

## 一、触发方式与版本规则

| 操作 | 触发结果 | Release 形态 |
|---|---|---|
| `git push origin main` | 自动触发三端打包 | 覆盖更新固定标签 `latest` 的 **Pre-release**（自动清理旧附件，始终保持最新包） |
| `git tag v0.2.0 && git push origin v0.2.0` | 自动触发正式版打包 | 创建对应版本号 `v0.2.0` 的**正式 Release**（设为 Latest 并附带自动更新日志） |
| GitHub 网页 → **Actions** → **Build and Release App** → **Run workflow** | 手动触发 | 可任选更新 `latest` 或创建指定版本号正式 Release |

> 连续快速推送 `main` 时，旧的进行中构建会自动取消以节省 GitHub Actions 额度；正式版 `v*` 标签构建不会被取消。

---

## 二、Android 正式签名配置（一次性操作）

### 第 1 步：本地生成签名密钥（`upload-keystore.jks`）

在 `cat_app` 仓库根目录（含 `pubspec.yaml` 的目录）运行 PowerShell：

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\setup_android_signing.ps1
```

脚本会自动完成：
1. 生成 `android/upload-keystore.jks`（PKCS12 / RSA 2048 / 有效期 10000 天）；
2. 生成本地 `android/key.properties`（本地 `flutter build apk --release` 也可直接正式签名）；
3. 将 `.jks` 转为单行 Base64 自动复制到剪贴板，并暂存到 `android/upload-keystore.b64.txt`。

> 以上三个文件均已写入 `.gitignore`，**不会被提交到 Git**。请务必将 `android/upload-keystore.jks` 与密码妥善备份到密码管理器或安全网盘；一旦丢失，后续打出的 APK 将无法覆盖升级已安装版本。

### 第 2 步：在 GitHub 仓库添加 4 个 Actions Secrets

打开仓库设置页：**GitHub 仓库 → Settings → Secrets and variables → Actions → Secrets → New repository secret**，新增以下 4 项：

| Secret 名称 | 填写内容 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | 脚本复制的 Base64 字符串（或 `android/upload-keystore.b64.txt` 全文） |
| `ANDROID_KEYSTORE_PASSWORD` | 密钥库密码（`storePassword`） |
| `ANDROID_KEY_PASSWORD` | 密钥密码（`keyPassword`，默认与上面相同） |
| `ANDROID_KEY_ALIAS` | 密钥别名（默认 `upload`） |

配置完成后，可删除本地临时文件 `android/upload-keystore.b64.txt`。

### 未配置 Secrets 时的保护机制

- **推送 `main` 更新 `latest` 预发布版**：若 4 个 Secrets 尚未填写，工作流会输出警告并暂以 `debug` 密钥完成出包（方便第一时间跑通流程）；一旦填好 4 个 Secrets，下次推送自动切换正式签名。
- **推送 `v*` 正式标签**：强制要求 4 个 Secrets 齐全，缺失时直接中止，防止意外发出 `debug` 签名的正式版。
- **仅配置部分 Secrets（1～3 项）**：直接报错提示，防止名称拼写错误导致静默回退。

---

## 三、日常发正式版步骤示例

```powershell
# 1. 更新 pubspec.yaml 中的 version（例如 0.2.0+2）并提交推送
git add pubspec.yaml
git commit -m "chore: bump version to 0.2.0"
git push origin main

# 2. 打上版本标签并推送（自动触发正式 Release）
git tag v0.2.0
git push origin v0.2.0
```

---

## 四、可选：通过 GitHub Variables 覆盖 Supabase 配置

默认情况下构建会使用 `lib/data/cloud/supabase_config.dart` 中内置的公开配置。若后续迁移到新的 Supabase 项目，可在 **Settings → Secrets and variables → Actions → Variables** 添加：

- `SUPABASE_URL`
- `SUPABASE_PUBLISHABLE_KEY`

工作流会自动以 `--dart-define` 注入到三端构建命令中（注意：切勿把 `service_role` / Secret Key 写入前端或此处）。
