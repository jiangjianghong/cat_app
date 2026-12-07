<#
.SYNOPSIS
    Cat App 一键提交、推送并触发 GitHub 自动构建发布到 Releases。

.EXAMPLE
    .\ship.ps1 "修复猫咪体重趋势图"
    # 提交全部改动并 push 到 main -> 自动构建三端 App 并更新 Releases 中的 latest 预发布版

.EXAMPLE
    .\ship.ps1 -Version 0.1.0 "首个正式版"
    # 自动更新 pubspec.yaml 版本号、提交、推送 main，并自动打 v0.1.0 标签发布正式版 Release

.EXAMPLE
    .\ship.ps1 -Bump patch "修复若干小问题"
    # 自动把 pubspec.yaml 的版本号 +0.0.1（buildNumber +1），提交推送并发布正式版 Release

.EXAMPLE
    .\ship.ps1 -DryRun
    # 仅预览将要执行的动作，不实际提交或推送
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$Message = '',

    [string]$Version = '',

    [ValidateSet('', 'patch', 'minor', 'major')]
    [string]$Bump = '',

    [switch]$AllowNonMain,
    [switch]$DryRun
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Push-Location $PSScriptRoot
try {
    $branch = (git rev-parse --abbrev-ref HEAD).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw '当前目录不是有效的 Git 仓库。'
    }

    if (($branch -ne 'main') -and (-not $AllowNonMain)) {
        throw "当前位于分支 '$branch' 而非 'main'。请先切换回 main，或加 -AllowNonMain 强制推送。"
    }

    if ($Version -and $Bump) {
        throw '不能同时指定 -Version 和 -Bump，请只选其一。'
    }

    $pubspecPath = Join-Path $PSScriptRoot 'pubspec.yaml'
    $pubspecText = [System.IO.File]::ReadAllText($pubspecPath, [System.Text.UTF8Encoding]::new($false))
    if ($pubspecText -notmatch '(?m)^version:\s*([0-9]+)\.([0-9]+)\.([0-9]+)(?:\+([0-9]+))?\s*$') {
        throw '无法解析 pubspec.yaml 中的 version 字段（期望格式如 0.1.0+1）。'
    }
    $curMajor = [int]$Matches[1]
    $curMinor = [int]$Matches[2]
    $curPatch = [int]$Matches[3]
    $curBuild = if ($Matches[4]) { [int]$Matches[4] } else { 1 }
    $curVersionStr = "$curMajor.$curMinor.$curPatch+$curBuild"

    $releaseTag = ''
    $newVersionStr = ''

    if ($Version) {
        $cleanVer = $Version.Trim().TrimStart('v', 'V')
        if ($cleanVer -notmatch '^([0-9]+)\.([0-9]+)\.([0-9]+)$') {
            throw "版本号格式不正确：'$Version'，请使用如 0.1.0 或 1.2.3。"
        }
        $nextBuild = if ("$curMajor.$curMinor.$curPatch" -eq $cleanVer) { $curBuild } else { $curBuild + 1 }
        $newVersionStr = "$cleanVer+$nextBuild"
        $releaseTag = "v$cleanVer"
    } elseif ($Bump) {
        switch ($Bump) {
            'patch' { $curPatch += 1 }
            'minor' { $curMinor += 1; $curPatch = 0 }
            'major' { $curMajor += 1; $curMinor = 0; $curPatch = 0 }
        }
        $nextBuild = $curBuild + 1
        $newVersionStr = "$curMajor.$curMinor.$curPatch+$nextBuild"
        $releaseTag = "v$curMajor.$curMinor.$curPatch"
    }

    if ($newVersionStr -and ($newVersionStr -ne $curVersionStr)) {
        Write-Host "版本更新：$curVersionStr -> $newVersionStr（正式标签：$releaseTag）" -ForegroundColor Cyan
        if (-not $DryRun) {
            $updated = [regex]::Replace(
                $pubspecText,
                '(?m)^version:\s*.*$',
                "version: $newVersionStr",
                1
            )
            [System.IO.File]::WriteAllText($pubspecPath, $updated, [System.Text.UTF8Encoding]::new($false))
        }
    } elseif ($releaseTag) {
        Write-Host "使用当前版本 $curVersionStr 发布正式标签：$releaseTag" -ForegroundColor Cyan
    }

    # 检查是否存在待提交文件
    $statusLines = @(git status --porcelain)
    if ($statusLines.Count -gt 0) {
        Write-Host '待提交改动：' -ForegroundColor Cyan
        $statusLines | ForEach-Object { Write-Host "  $_" }

        if (-not $DryRun) {
            git add -A
            if ($LASTEXITCODE -ne 0) { throw 'git add 失败。' }

            # 安全兜底：确保任何签名私钥不会被提交
            $stagedFiles = @(git diff --cached --name-only)
            $forbidden = @($stagedFiles | Where-Object { $_ -match '(^|/)key\.properties$|\.(jks|keystore|b64\.txt|signing-bundle\.txt)$' })
            if ($forbidden.Count -gt 0) {
                git reset HEAD -- $forbidden | Out-Null
                throw "检测到敏感签名文件试图入库，已自动阻止：$($forbidden -join ', ')"
            }

            if ([string]::IsNullOrWhiteSpace($Message)) {
                if ($releaseTag) {
                    $Message = "release: $releaseTag"
                } else {
                    $Message = "chore: update $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
                }
            }

            git commit -m $Message
            if ($LASTEXITCODE -ne 0) { throw 'git commit 失败。' }
        }
    } else {
        Write-Host '工作区无新的未提交改动。' -ForegroundColor DarkGray
    }

    # 一次性推送分支（如有正式标签则同一次 push 一并推送，避免触发重复构建）
    if ($releaseTag) {
        Write-Host "正在创建标签 $releaseTag 并一次性推送 $branch + $releaseTag ..." -ForegroundColor Cyan
        if (-not $DryRun) {
            $existingTag = git tag -l $releaseTag
            if ($existingTag) {
                git tag -f $releaseTag
                git push origin $branch "+refs/tags/$releaseTag"
            } else {
                git tag $releaseTag
                git push origin $branch "refs/tags/$releaseTag"
            }
            if ($LASTEXITCODE -ne 0) { throw "推送 $branch 与标签 $releaseTag 失败。" }
        }
    } else {
        Write-Host "正在推送分支 $branch 到 origin ..." -ForegroundColor Cyan
        if (-not $DryRun) {
            git push origin $branch
            if ($LASTEXITCODE -ne 0) { throw "git push origin $branch 失败。" }
        }
    }

    $remoteUrl = (git remote get-url origin 2>$null)
    $repoSlug = if ($remoteUrl -match 'github\.com[:/]([^/]+/[^/\.]+?)(?:\.git)?$') { $Matches[1] } else { '' }

    Write-Host ''
    if ($DryRun) {
        Write-Host '[DryRun] 预览完成，未执行任何提交或推送。' -ForegroundColor Yellow
    } else {
        Write-Host '✅ 推送完成！GitHub Actions 正在云端自动构建 Android / Windows / iOS 并发布到 Releases。' -ForegroundColor Green
        if ($repoSlug) {
            Write-Host "   构建进度：https://github.com/$repoSlug/actions" -ForegroundColor Cyan
            Write-Host "   下载地址：https://github.com/$repoSlug/releases" -ForegroundColor Cyan
        }
    }

    if (-not (Test-Path (Join-Path $PSScriptRoot 'android\upload-keystore.jks'))) {
        Write-Host ''
        Write-Host '提示：尚未在本地配置 Android 正式签名。如需长期无缝覆盖升级，运行一次即可：' -ForegroundColor DarkYellow
        Write-Host '  powershell -ExecutionPolicy Bypass -File .\tool\setup_android_signing.ps1' -ForegroundColor White
    }
} finally {
    Pop-Location
}
