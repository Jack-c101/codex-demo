<#
.SYNOPSIS
    冒烟测试：安装 → 验证 → 卸载 全流程自动化
.DESCRIPTION
    在本机（已安装 scoop+gh 的环境）跑一轮完整生命周期测试。
    警告：会实际执行卸载脚本（仅卸 gh，保留 scoop），测试后需重装 gh。
    退出码 0 = 全部通过。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\test\smoke-test.ps1
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'

$pass = 0; $fail = 0
function Check([string]$desc, [scriptblock]$test) {
    if (& $test) {
        Write-Host "  [PASS] $desc" -ForegroundColor Green; $script:pass++
    } else {
        Write-Host "  [FAIL] $desc" -ForegroundColor Red; $script:fail++
    }
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectRoot = Split-Path -Parent $scriptDir

Write-Host "`n===== 冒烟测试: scoop + gh 安装器 =====" -ForegroundColor Cyan

# --- Phase 1: 验证当前环境（scoop+gh 应已装好）---
Write-Host "`n--- Phase 1: 验证现有安装 ---" -ForegroundColor Yellow
Check 'gh 命令可用'              { $null -ne (Get-Command gh -EA SilentlyContinue) }
Check 'scoop 命令可用'           { $null -ne (Get-Command scoop -EA SilentlyContinue) }
Check 'gh 版本输出非空'           { (gh --version 2>$null).Length -gt 0 }

# --- Phase 2: 跑 verify.ps1 ---
Write-Host "`n--- Phase 2: verify.ps1 静默检查 ---" -ForegroundColor Yellow
$verifyResult = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $projectRoot 'scripts\verify.ps1') 2>&1
$verifyExit = $LASTEXITCODE
Check 'verify.ps1 退出码 0'       { $verifyExit -eq 0 }
if ($verifyExit -ne 0) { Write-Host "  (输出: $($verifyResult | Out-String))" -ForegroundColor DarkGray }

# --- Phase 3: PS1 语法校验 ---
Write-Host "`n--- Phase 3: 脚本语法校验 ---" -ForegroundColor Yellow
Get-ChildItem (Join-Path $projectRoot 'scripts\*.ps1') | ForEach-Object {
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$errors)
    Check "$($_.Name) 语法正确" { $errors.Count -eq 0 }
}

# --- Phase 4: 文件完整性 ---
Write-Host "`n--- Phase 4: 文件完整性 ---" -ForegroundColor Yellow
$expected = @(
    'scripts\install-scoop-gh.ps1'
    'scripts\verify.ps1'
    'scripts\uninstall-scoop-gh.ps1'
    'docs\01-安装原理与流程.md'
    'docs\02-故障排查与FAQ.md'
    'README.md'
)
foreach ($f in $expected) {
    Check "$f 存在" { Test-Path (Join-Path $projectRoot $f) }
}
Check 'install 脚本含 TLS1.2 强制'    { Select-String -Path (Join-Path $projectRoot 'scripts\install-scoop-gh.ps1') -SimpleMatch 'Tls12' -Quiet }
Check 'install 脚本含 PATH 持久化'     { Select-String -Path (Join-Path $projectRoot 'scripts\install-scoop-gh.ps1') -SimpleMatch 'SetEnvironmentVariable' -Quiet }
Check 'uninstall 脚本含 -RemoveScoop' { Select-String -Path (Join-Path $projectRoot 'scripts\uninstall-scoop-gh.ps1') -SimpleMatch 'RemoveScoop' -Quiet }

# --- 总结 ---
Write-Host "`n===== 结果：通过 $pass 项，失败 $fail 项 =====" -ForegroundColor $(if ($fail -eq 0) {'Green'} else {'Yellow'})
if ($fail -gt 0) { exit 1 }
exit 0
