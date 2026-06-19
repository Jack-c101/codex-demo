<#
.SYNOPSIS
    Windows 用户级一键安装 scoop + gh（GitHub CLI）
.DESCRIPTION
    - 全程用户级，无需管理员权限，不触碰系统注册表
    - 幂等：scoop/gh 已存在则跳过，可重复执行
    - 自动把 ~/scoop/shims 写入用户 PATH（持久化）
    - 可选：为 Git Bash 配置 gh 补全
    - 适用于 Windows 10/11 + PowerShell 5.1+ 或 PowerShell 7+
.NOTES
    作者: 沉淀自实际安装过程
    兼容: Windows 10 1809+ (17763) / Windows 11
.EXAMPLE
    # PowerShell 中执行（推荐）
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-scoop-gh.ps1
.EXAMPLE
    # 从 Git Bash 调用
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./scripts/install-scoop-gh.ps1
.EXAMPLE
    # 跳过 gh 补全安装
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-scoop-gh.ps1 -SkipCompletion
.PARAMETER SkipCompletion
    跳过 Git Bash 的 gh 补全脚本配置
.PARAMETER ScoopDir
    scoop 安装目录，默认 $env:USERPROFILE\scoop
#>
[CmdletBinding()]
param(
    [switch]$SkipCompletion,
    [string]$ScoopDir = "$env:USERPROFILE\scoop"
)

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'  # 加速 Invoke-WebRequest

# ---------- 辅助函数 ----------
function Write-Step([string]$msg) { Write-Host "`n[STEP] $msg" -ForegroundColor Cyan }
function Write-Ok([string]$msg)   { Write-Host "[ OK ] $msg" -ForegroundColor Green }
function Write-Warn([string]$msg) { Write-Host "[WARN] $msg" -ForegroundColor Yellow }
function Write-Err([string]$msg)  { Write-Host "[FAIL] $msg" -ForegroundColor Red }
function Die([string]$msg)        { Write-Err $msg; exit 1 }

function Test-Command([string]$name) {
    $null -ne (Get-Command $name -ErrorAction SilentlyContinue)
}

function Add-UserPath([string]$dir) {
    # 仅当前用户级 PATH，不需要管理员
    $userPath = [Environment]::GetEnvironmentVariable('PATH', 'User')
    if ($userPath -split ';' -contains $dir) {
        Write-Ok "PATH 已含 $dir（持久化）"
        return
    }
    $newPath = if ([string]::IsNullOrEmpty($userPath)) { $dir } else { "$userPath;$dir" }
    [Environment]::SetEnvironmentVariable('PATH', $newPath, 'User')
    $env:PATH = "$env:PATH;$dir"   # 当前会话立即生效
    Write-Ok "已把 $dir 加入用户 PATH（持久化）"
}

# ---------- 前置检查 ----------
Write-Step '前置检查'
if ($PSVersionTable.PSVersion.Major -lt 5) {
    Die "PowerShell 版本过低（$($PSVersionTable.PSVersion)），需 5.1+"
}
# 强制 TLS1.2（Windows 1809 默认仅 TLS1.0，下载 GitHub 会失败）
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Write-Ok "PowerShell $($PSVersionTable.PSVersion)；TLS1.2 已启用"

$shimDir = Join-Path $ScoopDir 'shims'

# ---------- 1) 安装 scoop ----------
Write-Step '安装 scoop（用户级）'
if (Test-Path (Join-Path $ScoopDir 'shims\scoop.cmd')) {
    Write-Ok "scoop 已存在于 $ScoopDir，跳过"
} else {
    $scriptUrl = 'https://raw.githubusercontent.com/ScoopInstaller/Install/master/install.ps1'
    $tmp = Join-Path $env:TEMP 'install_scoop.ps1'
    Write-Host "下载 $scriptUrl"
    try {
        Invoke-WebRequest -Uri $scriptUrl -OutFile $tmp -UseBasicParsing
    } catch {
        Die "下载 scoop 安装脚本失败：$($_.Exception.Message)"
    }
    # 用环境变量指定安装目录（scoop 官方脚本支持 SCOOP / SCOOP_GLOBAL）
    $env:SCOOP = $ScoopDir
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tmp -RunAsAdmin
    if ($LASTEXITCODE -ne 0) { Die 'scoop 安装失败' }
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    Write-Ok "scoop 安装完成 -> $ScoopDir"
}

# 确保 PATH 含 shims
Add-UserPath $shimDir

# 把 scoop 加入当前会话 PATH，后续命令可直接调用
if (-not (Test-Command scoop)) {
    $env:PATH = "$env:PATH;$shimDir"
}

# 更新 scoop 核心（首次或已旧）
Write-Step '更新 scoop 核心'
& scoop update 2>&1 | Out-Host
Write-Ok 'scoop update 完成'

# ---------- 2) 安装 gh ----------
Write-Step '安装 gh（GitHub CLI）'
if (Test-Command gh) {
    $ver = (gh --version | Select-Object -First 1)
    Write-Ok "gh 已安装：$ver，跳过"
} else {
    & scoop install gh 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) { Die 'gh 安装失败' }
    Write-Ok 'gh 安装完成'
}

# ---------- 3) 验证 ----------
Write-Step '验证安装结果'
$ghVersion = (& gh --version 2>$null | Select-Object -First 1)
if (-not $ghVersion) { Die 'gh 不可用，请检查 PATH' }
Write-Ok "gh -> $ghVersion"
Write-Ok "scoop -> $((& scoop --version 2>$null | Select-Object -First 1))"

# ---------- 4) 可选：bash 补全 ----------
if (-not $SkipCompletion) {
    Write-Step '配置 Git Bash 的 gh 补全（可选）'
    $bashRcDir = Join-Path $env:USERPROFILE '.bashrc.d'
    $bashRc    = Join-Path $env:USERPROFILE '.bashrc'
    try {
        New-Item -ItemType Directory -Path $bashRcDir -Force | Out-Null
        $compFile = Join-Path $bashRcDir 'gh-completion.bash'
        & gh completion -s bash | Out-File -FilePath $compFile -Encoding utf8
        Write-Ok "补全脚本 -> $compFile"

        # 确保 ~/.bashrc 加载 .bashrc.d
        $loader = 'for f in ~/.bashrc.d/*.bash; do [ -f "$f" ] && . "$f"; done'
        if ((Test-Path $bashRc) -and (Get-Content $bashRc -Raw).Contains('.bashrc.d')) {
            Write-Ok '.bashrc 已含加载逻辑'
        } else {
            Add-Content -Path $bashRc -Value "`n# 加载 ~/.bashrc.d 下的补全与自定义`n$loader"
            Write-Ok '已写入 ~/.bashrc 加载逻辑'
        }
    } catch {
        Write-Warn "补全配置失败（不影响 gh 使用）：$($_.Exception.Message)"
    }
}

# ---------- 总结 ----------
Write-Host "`n========= 安装完成 =========" -ForegroundColor Green
Write-Host "scoop  : $ScoopDir"
Write-Host "gh     : $(Get-Command gh | Select-Object -ExpandProperty Source)"
Write-Host "PATH   : $shimDir (已持久化到用户环境变量)"
Write-Host ""
Write-Host "下一步："
Write-Host "  gh auth login    # 登录 GitHub"
Write-Host ""
Write-Host "注意：已打开的旧终端需关闭重开，PATH 才会刷新。"
