<#
.SYNOPSIS
    生成 Cat App 的 Android 正式发布签名密钥（upload-keystore.jks）、本地 android/key.properties，
    并导出用于 GitHub Actions Secrets 的 Base64 字符串。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tool\setup_android_signing.ps1
#>
[CmdletBinding()]
param(
    [string]$KeyAlias = 'upload',
    [string]$DName = 'CN=Cat App, OU=Mobile, O=Cat App, L=Shanghai, ST=Shanghai, C=CN',
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Find-Keytool {
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    $candidates = @()
    if ($env:JAVA_HOME) {
        $candidates += (Join-Path $env:JAVA_HOME 'bin\keytool.exe')
    }
    $candidates += @(
        'C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe',
        'C:\Program Files\Android\Android Studio\jre\bin\keytool.exe'
    )
    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
    }
    return $null
}

function New-RandomPassword {
    param([int]$Length = 24)
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
    $bytes = New-Object byte[] $Length
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    $sb = New-Object System.Text.StringBuilder
    foreach ($b in $bytes) {
        [void]$sb.Append($chars[$b % $chars.Length])
    }
    return $sb.ToString()
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$androidDir = Join-Path $repoRoot 'android'
$jksPath = Join-Path $androidDir 'upload-keystore.jks'
$propsPath = Join-Path $androidDir 'key.properties'
$b64Path = Join-Path $androidDir 'upload-keystore.b64.txt'

if (-not (Test-Path $androidDir)) {
    throw "未找到 android 目录：$androidDir，请在 Flutter 项目根目录运行本脚本。"
}

$keytool = Find-Keytool
if (-not $keytool) {
    throw '未找到 keytool.exe。请先安装 JDK 或 Android Studio，并将 keytool 所在 bin 目录加入 PATH。'
}

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host ' Cat App - Android 正式签名配置助手' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan
Write-Host "使用 keytool: $keytool"

$generatedNew = $false
$storePassword = $null
$keyPassword = $null

if ((Test-Path $jksPath) -and (-not $Force)) {
    Write-Host ''
    Write-Host "检测到已存在密钥文件：$jksPath" -ForegroundColor Yellow
    Write-Host '为避免覆盖已有签名导致已安装 App 无法升级，本脚本不会覆盖现有密钥（如需强制重建请加 -Force）。' -ForegroundColor Yellow
    Write-Host '将直接为你导出当前密钥的 Base64 字符串以配置 GitHub Secrets。' -ForegroundColor Yellow

    if (Test-Path $propsPath) {
        $propLines = Get-Content $propsPath -Encoding UTF8
        foreach ($line in $propLines) {
            if ($line -match '^storePassword=(.*)$') { $storePassword = $Matches[1] }
            if ($line -match '^keyPassword=(.*)$') { $keyPassword = $Matches[1] }
            if ($line -match '^keyAlias=(.*)$') { $KeyAlias = $Matches[1] }
        }
    }
} else {
    if ((Test-Path $jksPath) -and $Force) {
        Remove-Item $jksPath -Force
    }

    Write-Host ''
    $inputAlias = Read-Host "请输入密钥别名 keyAlias [默认: $KeyAlias]"
    if (-not [string]::IsNullOrWhiteSpace($inputAlias)) {
        $KeyAlias = $inputAlias.Trim()
    }

    Write-Host '请输入密钥库密码 storePassword（直接按回车将自动生成 24 位高强度随机密码，且 PKCS12 建议与 keyPassword 相同）：'
    $inputPass = Read-Host 'storePassword'
    if ([string]::IsNullOrWhiteSpace($inputPass)) {
        $storePassword = New-RandomPassword -Length 24
        Write-Host '已自动生成随机强密码。' -ForegroundColor Green
    } else {
        if ($inputPass.Length -lt 6) {
            throw '密码长度至少需要 6 位。'
        }
        $storePassword = $inputPass
    }
    $keyPassword = $storePassword

    Write-Host ''
    Write-Host '正在生成 PKCS12 RSA-2048 签名密钥（有效期 10000 天）...' -ForegroundColor Cyan
    & $keytool -genkeypair -v `
        -keystore $jksPath `
        -storetype PKCS12 `
        -keyalg RSA `
        -keysize 2048 `
        -validity 10000 `
        -alias $KeyAlias `
        -storepass $storePassword `
        -keypass $keyPassword `
        -dname $DName

    if ($LASTEXITCODE -ne 0) {
        throw "keytool 执行失败，退出码：$LASTEXITCODE"
    }

    $propsContent = @(
        "storePassword=$storePassword",
        "keyPassword=$keyPassword",
        "keyAlias=$KeyAlias",
        'storeFile=upload-keystore.jks'
    ) -join "`n"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($propsPath, $propsContent + "`n", $utf8NoBom)
    $generatedNew = $true
    Write-Host "已生成本地签名配置：$propsPath（已在 .gitignore 中忽略，不会提交到 Git）" -ForegroundColor Green
}

# 导出单行 Base64 字符串
$bytes = [System.IO.File]::ReadAllBytes($jksPath)
$base64 = [System.Convert]::ToBase64String($bytes)
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($b64Path, $base64, $utf8NoBom)

$copied = $false
if (Get-Command Set-Clipboard -ErrorAction SilentlyContinue) {
    try {
        Set-Clipboard -Value $base64
        $copied = $true
    } catch {
        $copied = $false
    }
}

Write-Host ''
Write-Host '============================================================' -ForegroundColor Green
Write-Host ' 签名密钥已准备就绪！请将以下 4 个 Secrets 添加到 GitHub：' -ForegroundColor Green
Write-Host ' 位置：GitHub 仓库 -> Settings -> Secrets and variables -> Actions -> New repository secret' -ForegroundColor Green
Write-Host '============================================================' -ForegroundColor Green
Write-Host ''
Write-Host '1. ANDROID_KEYSTORE_BASE64' -ForegroundColor Yellow
if ($copied) {
    Write-Host "   [已自动复制到剪贴板，也可从文件读取：$b64Path]" -ForegroundColor Cyan
} else {
    Write-Host "   [请完整复制文件内容：$b64Path]" -ForegroundColor Cyan
}
Write-Host ''
Write-Host '2. ANDROID_KEYSTORE_PASSWORD' -ForegroundColor Yellow
if ($storePassword) {
    Write-Host "   $storePassword"
} else {
    Write-Host '   （请填写你创建该 keystore 时的 storePassword）'
}
Write-Host ''
Write-Host '3. ANDROID_KEY_PASSWORD' -ForegroundColor Yellow
if ($keyPassword) {
    Write-Host "   $keyPassword"
} else {
    Write-Host '   （请填写你创建该 keystore 时的 keyPassword，通常与 storePassword 相同）'
}
Write-Host ''
Write-Host '4. ANDROID_KEY_ALIAS' -ForegroundColor Yellow
Write-Host "   $KeyAlias"
Write-Host ''
Write-Host '------------------------------------------------------------' -ForegroundColor DarkGray
Write-Host '安全提醒：' -ForegroundColor Red
Write-Host " - 请务必把 $jksPath 和密码备份到安全位置（如密码管理器 / 私有网盘）！" -ForegroundColor Red
Write-Host ' - 密钥一旦丢失，后续打出的 APK 将无法覆盖升级已安装版本。' -ForegroundColor Red
Write-Host " - 填完 GitHub Secrets 后，建议删除临时文件 $b64Path。" -ForegroundColor Red
Write-Host ' - android/upload-keystore.jks、android/key.properties 与 *.b64.txt 均已被 .gitignore 忽略。' -ForegroundColor DarkGray
if ($generatedNew) {
    Write-Host ''
    Write-Host '你现在也可以在本地运行以下命令验证正式签名打包：' -ForegroundColor Cyan
    Write-Host '  flutter build apk --release --target-platform android-arm64' -ForegroundColor White
}
