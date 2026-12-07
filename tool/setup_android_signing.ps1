<#
.SYNOPSIS
    一键生成 Android 正式签名密钥，并打包为单个 GitHub Secret（ANDROID_SIGNING_BUNDLE）。
    - 若本机已安装并登录 gh（GitHub CLI），自动直接上传到 GitHub，无需打开网页。
    - 若未安装 gh，自动复制到剪贴板并打开 GitHub 添加 Secret 页面，粘贴 1 次即可永久生效。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tool\setup_android_signing.ps1
#>
[CmdletBinding()]
param(
    [string]$KeyAlias = 'upload',
    [string]$DName = 'CN=Cat App, OU=Mobile, O=Cat App, L=Shanghai, ST=Shanghai, C=CN',
    [switch]$Interactive,
    [switch]$NoBrowser,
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

function Get-GitHubRepoSlug {
    param([string]$RepoRoot)
    try {
        $url = (git -C $RepoRoot remote get-url origin 2>$null)
        if ($url -match 'github\.com[:/]([^/]+/[^/\.]+?)(?:\.git)?$') {
            return $Matches[1]
        }
    } catch {}
    return $null
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$androidDir = Join-Path $repoRoot 'android'
$jksPath = Join-Path $androidDir 'upload-keystore.jks'
$propsPath = Join-Path $androidDir 'key.properties'
$bundlePath = Join-Path $androidDir 'android-signing.signing-bundle.txt'

if (-not (Test-Path $androidDir)) {
    throw "未找到 android 目录：$androidDir，请在 Flutter 项目根目录运行本脚本。"
}

$keytool = Find-Keytool
if (-not $keytool) {
    throw '未找到 keytool.exe。请先安装 JDK 或 Android Studio，并将 keytool 加入 PATH。'
}

Write-Host '============================================================' -ForegroundColor Cyan
Write-Host ' Cat App - Android 正式签名一键配置（仅需操作一次）' -ForegroundColor Cyan
Write-Host '============================================================' -ForegroundColor Cyan

$storePassword = $null
$keyPassword = $null

if ((Test-Path $jksPath) -and (-not $Force)) {
    Write-Host "检测到已有签名密钥：$jksPath（不会覆盖，如需重建请加 -Force）" -ForegroundColor Yellow
    if (Test-Path $propsPath) {
        foreach ($line in (Get-Content $propsPath -Encoding UTF8)) {
            if ($line -match '^storePassword=(.*)$') { $storePassword = $Matches[1] }
            if ($line -match '^keyPassword=(.*)$') { $keyPassword = $Matches[1] }
            if ($line -match '^keyAlias=(.*)$') { $KeyAlias = $Matches[1] }
        }
    }
    if (-not $storePassword) {
        $storePassword = Read-Host '未找到 android/key.properties，请输入现有 keystore 的 storePassword'
    }
    if (-not $keyPassword) { $keyPassword = $storePassword }
} else {
    if ((Test-Path $jksPath) -and $Force) {
        Remove-Item $jksPath -Force
    }

    if ($Interactive) {
        $inputAlias = Read-Host "请输入 keyAlias [默认: $KeyAlias]"
        if (-not [string]::IsNullOrWhiteSpace($inputAlias)) { $KeyAlias = $inputAlias.Trim() }
        $inputPass = Read-Host '请输入 storePassword（留空自动生成 24 位强密码）'
        if ([string]::IsNullOrWhiteSpace($inputPass)) {
            $storePassword = New-RandomPassword -Length 24
        } else {
            if ($inputPass.Length -lt 6) { throw '密码长度至少需要 6 位。' }
            $storePassword = $inputPass
        }
    } else {
        $storePassword = New-RandomPassword -Length 24
    }
    $keyPassword = $storePassword

    Write-Host '正在生成 PKCS12 RSA-2048 正式签名密钥（有效期 10000 天）...' -ForegroundColor Cyan
    & $keytool -genkeypair `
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

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $propsContent = @(
        "storePassword=$storePassword",
        "keyPassword=$keyPassword",
        "keyAlias=$KeyAlias",
        'storeFile=upload-keystore.jks'
    ) -join "`n"
    [System.IO.File]::WriteAllText($propsPath, $propsContent + "`n", $utf8NoBom)
    Write-Host "已生成本地密钥与配置：$jksPath、$propsPath" -ForegroundColor Green
}

# 将密钥库 + 密码 + alias 打包成单个 Base64 字符串 ANDROID_SIGNING_BUNDLE
$jksB64 = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($jksPath))
$payloadObj = [ordered]@{
    keystore_b64   = $jksB64
    store_password = $storePassword
    key_password   = $keyPassword
    key_alias      = $KeyAlias
}
$payloadJson = $payloadObj | ConvertTo-Json -Compress
$bundleB64 = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($payloadJson))

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($bundlePath, $bundleB64, $utf8NoBom)

$repoSlug = Get-GitHubRepoSlug -RepoRoot $repoRoot

# 1) 如果本机已安装并登录 gh，直接自动上传到 GitHub Secrets，零手动操作！
$uploadedByGh = $false
$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if ($ghCmd -and $repoSlug) {
    & gh auth status 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "检测到已登录 GitHub CLI，正在自动写入 Secret ANDROID_SIGNING_BUNDLE 到 $repoSlug ..." -ForegroundColor Cyan
        $bundleB64 | & gh secret set ANDROID_SIGNING_BUNDLE --repo $repoSlug
        if ($LASTEXITCODE -eq 0) {
            $uploadedByGh = $true
            Remove-Item $bundlePath -Force -ErrorAction SilentlyContinue
            Write-Host ''
            Write-Host '✅ 全部自动完成！以后每次 push 都会自动进行 Android 正式签名。' -ForegroundColor Green
        }
    }
}

# 2) 未安装 gh：自动复制到剪贴板并弹出 GitHub 添加 Secret 页面，粘贴 1 次即可
if (-not $uploadedByGh) {
    $copied = $false
    if (Get-Command Set-Clipboard -ErrorAction SilentlyContinue) {
        try {
            Set-Clipboard -Value $bundleB64
            $copied = $true
        } catch {}
    }

    $secretUrl = if ($repoSlug) {
        "https://github.com/$repoSlug/settings/secrets/actions/new"
    } else {
        'https://github.com/（你的仓库）/settings/secrets/actions/new'
    }

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host ' 只需最后 1 步（粘贴 1 次，永久生效）：' -ForegroundColor Green
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host "  1. 打开页面：$secretUrl" -ForegroundColor White
    Write-Host '  2. Name   填：ANDROID_SIGNING_BUNDLE' -ForegroundColor Yellow
    if ($copied) {
        Write-Host '  3. Secret 框直接按 Ctrl+V 粘贴（已自动复制到剪贴板！）' -ForegroundColor Cyan
    } else {
        Write-Host "  3. Secret 框粘贴该文件全文：$bundlePath" -ForegroundColor Cyan
    }
    Write-Host '  4. 点击 Add secret 即大功告成！之后可删除临时文件 android-signing.signing-bundle.txt' -ForegroundColor White

    if ((-not $NoBrowser) -and $repoSlug) {
        try {
            Start-Process $secretUrl
            Write-Host ''
            Write-Host '已为你自动打开浏览器页面，直接填入名称并 Ctrl+V 粘贴即可。' -ForegroundColor Cyan
        } catch {}
    }
}

Write-Host ''
Write-Host '安全提醒：请将 android/upload-keystore.jks 与 android/key.properties 备份到安全位置（均已 .gitignore 忽略，绝不会提交到 Git）。' -ForegroundColor DarkYellow
