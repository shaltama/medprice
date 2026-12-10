<#
.SYNOPSIS
    把本工程推送到 GitHub，触发 .github/workflows/windows.yml 产出 Windows 安装包。

.DESCRIPTION
    只做三件事：配置提交身份（若缺失）、创建首个提交、推送到指定仓库。
    不会 force push，不会删除任何东西。

.PARAMETER Repo
    GitHub 仓库地址，如 https://github.com/<你的账号>/medprice-rag.git

.PARAMETER UserName
    提交作者名（仅本仓库生效）。首次使用时必填，之后可省略。

.PARAMETER UserEmail
    提交作者邮箱（仅本仓库生效），建议用 GitHub 的 noreply 邮箱。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\push_to_github.ps1 `
      -Repo https://github.com/yourname/medprice-rag.git `
      -UserName "yourname" -UserEmail "yourname@users.noreply.github.com"
#>
param(
    [Parameter(Mandatory = $true)][string]$Repo,
    [string]$UserName,
    [string]$UserEmail
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Write-Step($m) { Write-Host "==> $m" -ForegroundColor Cyan }

# 0. 前置检查
Write-Step '检查 git'
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw '未找到 git' }

# 1. 提交身份（仓库级，不污染全局配置）
$curName = git config --get user.name
$curEmail = git config --get user.email
if (-not $curName -or -not $curEmail) {
    if (-not $UserName -or -not $UserEmail) {
        throw "缺少提交身份。请带上 -UserName 与 -UserEmail 重新执行，例如：`n" +
              "  -UserName ""yourname"" -UserEmail ""yourname@users.noreply.github.com"""
    }
    git config user.name $UserName
    git config user.email $UserEmail
    Write-Host "   已设置仓库级身份：$UserName <$UserEmail>"
} else {
    Write-Host "   使用已有身份：$curName <$curEmail>"
}

# 2. 提交
Write-Step '暂存并提交'
git add -A
$staged = git diff --cached --name-only
if (-not $staged) {
    Write-Host '   工作区无变化，跳过提交'
} else {
    Write-Host "   待提交文件数：$(($staged | Measure-Object).Count)"
    git commit -q -m @'
feat: 医械智研 —— 本地 RAG 医疗器械价格问答（Android + Windows）

- 18.4 万条中标记录：CSV 解析入 SQLite，支持精确过滤/分组/均值中位数
- 本地向量检索：mobile_rag_engine + bge-small-zh，构建期预置 32,876 条向量
- 问答：任意 OpenAI 兼容接口，流式输出 + Function Calling + 联网搜索
- 原始明细：回答内可展开明细，支持按品牌/型号/设备筛选
- Windows 安装包由 .github/workflows/windows.yml 产出
'@
    if ($LASTEXITCODE -ne 0) { throw "提交失败，退出码 $LASTEXITCODE" }
}

# 3. 远程
Write-Step "设置远程 $Repo"
$existing = git remote get-url origin 2>$null
if ($existing -and $existing -ne $Repo) {
    Write-Host "   原远程为 $existing，替换为 $Repo"
    git remote remove origin
}
if (-not $existing -or $existing -ne $Repo) {
    git remote add origin $Repo
}

git branch -M main

# 4. 推送（凭据由 Git Credential Manager 弹窗处理）
Write-Step '推送到 origin/main'
Write-Host '   若弹出浏览器窗口，请登录 GitHub 完成授权' -ForegroundColor Yellow
git push -u origin main

if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Warning '推送被拒绝，常见原因与处置：'
    Write-Host '  1) 仓库非空（建库时勾了 README/LICENSE）→ 先合并再推：'
    Write-Host '       git pull --rebase origin main --allow-unrelated-histories'
    Write-Host '       git push -u origin main'
    Write-Host '  2) 仓库地址或账号无权限 → 确认 URL 与登录账号一致'
    Write-Host '  3) 网络问题 → 重试，或配置代理后重试'
    exit 1
}

Write-Step '完成'
Write-Host '   下一步：GitHub 仓库页 → Actions → 「Windows 安装包」→ Run workflow'
Write-Host '   约 10~15 分钟后在该次运行的 Artifacts 中下载：'
Write-Host '     medprice-windows-setup    -> 医械智研-1.0.0-windows-setup.exe'
Write-Host '     medprice-windows-portable -> 医械智研-1.0.0-windows-portable.zip'
