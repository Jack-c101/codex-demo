<#
.SYNOPSIS
    卸载 gh、可选卸载 scoop，并清理 PATH 与补全配置
.DESCRIPTION
    分级卸载，默认只卸 gh（保留 scoop 以便装其他工具）：
      - 默认：scoop uninstall gh + 删 bash 补全
      - -RemoveScoop：连同 scoop 整个目录与用户 PATH 项一起清理
    卸载前会要求二次确认。
.EXAMPLE
    # 仅卸载 gh
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall-scoop-gh.ps1
.EXAMPLE
    # 连 scoop 一起卸
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\uninstall-scoop-gh.ps1 -RemoveScoop
.PARAMETER Force
    跳过确认提示（用于自动化）
#>
[CmdletBinding()]
param(
    [switch]$RemoveScoop,
    [switch]$Force
)
$ErrorActionPreference = 'Continue'

if (-not $Force) {
    $scope = if ($RemoveScoop) { 'gh + scoop（全部）' } else { '仅 gh' }
    $ans = Read-Host "将卸载：$scope。确认？(yes/no)"
    if ($ans -ne 'yes') { Write-Host '已取消'; exit 0 }
}

$shimDir = Join-Path $env:USERPROFILE 'scoop\shims'

# ---------- 1) 卸载 gh ----------
Write-Host '[STEP] 卸载 gh' -ForegroundColor Cyan
if (Get-Command scoop -ErrorAction SilentlyContinue) {
    & scoop uninstall gh 2>&1 | Out-Host
} else {
    Write-Host '  scoop 不可用，尝试直接删除 gh shim'
    Remove-Item (Join-Path $shimDir 'gh*') -Force -ErrorAction SilentlyContinue
}
Write-Host '[ OK ] gh 已卸载' -ForegroundColor Green

# ---------- 2) 删除 bash 补全 ----------
Write-Host '[STEP] 清理 bash 补全' -ForegroundColor Cyan
$compFile = Join-Path $env:USERPROFILE '.bashrc.d\gh-completion.bash'
if (Test-Path $compFile) {
    Remove-Item $compFile -Force
    Write-Host '[ OK ] 已删除 gh-completion.bash' -ForegroundColor Green
} else {
    Write-Host '  无补全文件，跳过'
}

# ---------- 3) 可选：卸载 scoop ----------
if ($RemoveScoop) {
    Write-Host '[STEP] 卸载 scoop 并清理目录' -ForegroundColor Cyan
    $scoopDir = Join-Path $env:USERPROFILE 'scoop'
    if (Test-Path $scoopDir) {
        # scoop 自带卸载逻辑（仅清目录，不动 PATH）
        if (Get-Command scoop -ErrorAction SilentlyContinue) {
            & scoop uninstall scoop -p $scoopDir 2>&1 | Out-Host
        }
        # 兜底：强制删除整个目录
        Remove-Item $scoopDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "[ OK ] 已删除 $scoopDir" -ForegroundColor Green
    }

    # 清理用户 PATH 中的 scoop shims 项
    $userPath = [Environment]::GetEnvironmentVariable('PATH', 'User')
    if ($userPath) {
        $newEntries = ($userPath -split ';') | Where-Object { $_ -and ($_ -ne $shimDir) -and (-not $_.EndsWith('scoop\shims')) }
        $newPath = $newEntries -join ';'
        if ($newPath -ne $userPath) {
            [Environment]::SetEnvironmentVariable('PATH', $newPath, 'User')
            Write-Host "[ OK ] 已从用户 PATH 移除 $shimDir" -ForegroundColor Green
        }
    }
    Write-Host ''
    Write-Host '注意：当前已打开的终端仍持有旧 PATH，需关闭重开。' -ForegroundColor Yellow
}

Write-Host ''
Write-Host '卸载完成。' -ForegroundColor Green
