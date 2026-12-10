<#
.SYNOPSIS
    构建 Windows 桌面版并（可选）打包成安装程序。

.DESCRIPTION
    前置条件（缺一不可，均需管理员权限安装）：
      1. Visual Studio 2022 生成工具，勾选「使用 C++ 的桌面开发」工作负载
      2. Windows 设置 → 开发者选项 → 打开「开发人员模式」（Flutter 插件需要符号链接支持）
      3. Flutter SDK 3.35+、Inno Setup 6（仅打包安装程序时需要）

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1
    powershell -ExecutionPolicy Bypass -File tools\build_windows.ps1 -SkipInstaller
#>
param(
    [switch]$SkipInstaller
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }

# 1. Flutter
Write-Step '检查 Flutter'
$flutter = (Get-Command flutter -ErrorAction SilentlyContinue)
if (-not $flutter) { throw '未找到 flutter，请把 Flutter SDK 的 bin 目录加入 PATH' }
flutter --version | Select-Object -First 1

# 2. 开发者模式（符号链接）
Write-Step '检查开发者模式'
$key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
$dev = (Get-ItemProperty -Path $key -Name AllowDevelopmentWithoutDevLicense -ErrorAction SilentlyContinue).AllowDevelopmentWithoutDevLicense
if ($dev -ne 1) {
    Write-Warning '开发者模式未开启：Flutter 构建含插件的 Windows 应用需要符号链接支持。'
    Write-Warning '请运行 start ms-settings:developers 打开开关，或使用管理员 PowerShell 执行：'
    Write-Warning "  New-ItemProperty -Path '$key' -Name AllowDevelopmentWithoutDevLicense -Value 1 -PropertyType DWord -Force"
    throw '缺少符号链接支持，构建中止。'
}

# 3. MSVC（vswhere）
Write-Step '检查 Visual Studio C++ 工具链'
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw '未找到 vswhere.exe，请安装 Visual Studio 生成工具（C++ 桌面开发）' }
$vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vsPath) { throw '未检测到 MSVC x64 工具集，请在 VS Installer 中勾选「使用 C++ 的桌面开发」' }
Write-Host "   MSVC: $vsPath"

# 4. 构建
Write-Step 'flutter pub get'
flutter pub get

Write-Step 'flutter build windows --release'
flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw "构建失败，退出码 $LASTEXITCODE" }

$outDir = Join-Path $root 'build\windows\x64\runner\Release'
if (-not (Test-Path $outDir)) { throw "未找到产物目录：$outDir" }
Write-Step "产物目录：$outDir"
Get-ChildItem $outDir | Select-Object Name, Length | Format-Table -AutoSize

if ($SkipInstaller) { Write-Step '已跳过安装包制作'; exit 0 }

# 5. Inno Setup
Write-Step '制作安装程序'
$iscc = @(
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $iscc) {
    Write-Warning '未找到 ISCC.exe（Inno Setup 6）。可执行：winget install JRSoftware.InnoSetup'
    Write-Warning "或手动运行：ISCC.exe installer\windows\medprice_setup.iss"
    exit 0
}

& $iscc (Join-Path $root 'installer\windows\medprice_setup.iss')
if ($LASTEXITCODE -ne 0) { throw "Inno Setup 编译失败，退出码 $LASTEXITCODE" }

$setup = Join-Path $root 'dist\医械智研-1.0.0-windows-setup.exe'
if (Test-Path $setup) {
    Write-Step "安装包已生成：$setup"
    Get-Item $setup | Select-Object FullName, Length | Format-List
}
