<#
.SYNOPSIS
    验证 scoop + gh 安装是否正确、PATH 是否持久化
.DESCRIPTION
    不做任何修改，只读检查。退出码 0 = 全部通过，非 0 = 存在问题。
    用于 install 之后自检，或排查「新终端 gh 找不到」类问题。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify.ps1
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Continue'

$pass = 0; $fail = 0
function Check([string]$desc, [scriptblock]$test) {
    if (& $test) {
        Write-Host "  [PASS] $desc" -ForegroundColor Green
        $script:pass++
    } else {
        Write-Host "  [FAIL] $desc" -ForegroundColor Red
        $script:fail++
    }
}

Write-Host '=== scoop + gh 安装验证 ===' -ForegroundColor Cyan

$shimDir = Join-Path $env:USERPROFILE 'scoop\shims'

# 1) scoop 可执行
Check 'scoop 命令可用'            { Get-Command scoop -ErrorAction SilentlyContinue }
Check 'scoop shim 目录存在'       { Test-Path $shimDir }
Check 'scoop.cmd 存在'            { Test-Path (Join-Path $shimDir 'scoop.cmd') }

# 2) gh 可执行
Check 'gh 命令可用'               { Get-Command gh -ErrorAction SilentlyContinue }
Check 'gh.exe 存在于 shims'       { Test-Path (Join-Path $shimDir 'gh.exe') }

# 3) PATH 持久化（关键：决定新终端能否用）
Check '用户 PATH 持久化含 scoop shims' {
    $up = [Environment]::GetEnvironmentVariable('PATH', 'User')
    ($up -split ';') -contains $shimDir
}
Check '当前会话 PATH 含 scoop shims' {
    ($env:PATH -split ';') -contains $shimDir
}

# 4) 版本可读
Check 'gh --version 有输出' {
    try { $v = gh --version 2>$null; -not [string]::IsNullOrWhiteSpace($v) } catch { $false }
}
Check 'scoop --version 有输出' {
    try { $v = scoop --version 2>$null; -not [string]::IsNullOrWhiteSpace($v) } catch { $false }
}

# 5) TLS 配置（影响后续下载）
Check 'TLS1.2 可用' {
    [Net.ServicePointManager]::SecurityProtocol -band [Net.SecurityProtocolType]::Tls12 -ne 0
}

# 6) 补全（可选，缺失不算失败，仅提示）
$compFile = Join-Path $env:USERPROFILE '.bashrc.d\gh-completion.bash'
if (Test-Path $compFile) {
    Write-Host '  [INFO] gh bash 补全已配置' -ForegroundColor DarkGray
} else {
    Write-Host '  [INFO] 未配置 bash 补全（如不用 Git Bash 可忽略）' -ForegroundColor DarkGray
}

Write-Host ''
Write-Host ("结果：通过 {0} 项，失败 {1} 项" -f $pass, $fail) -ForegroundColor $(if ($fail -eq 0) {'Green'} else {'Yellow'})
if ($fail -eq 0) {
    Write-Host '全部检查通过。' -ForegroundColor Green
    exit 0
} else {
    Write-Host '存在失败项，请按上方提示排查。' -ForegroundColor Yellow
    exit 1
}
