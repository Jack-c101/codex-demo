# 02 - 故障排查与 FAQ

> 安装/使用过程中常见问题的排查清单。

---

## 1. 下载失败类

### Q1: `Invoke-WebRequest` / 下载 install.ps1 报「底层连接已关闭」
**原因**：Windows 1809 默认 TLS1.0，GitHub 强制 TLS1.2+。
**解决**：脚本已内置 TLS1.2 强制。若手动执行，先跑：
```powershell
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
```

### Q2: 下载卡住/超时（国内网络）
**原因**：`raw.githubusercontent.com` 与 `github.com` 在国内常被墙或慢。
**解决**（任选）：
```powershell
# 方案A：配置代理
$env:HTTP_PROXY="http://127.0.0.1:7890"
$env:HTTPS_PROXY="http://127.0.0.1:7890"

# 方案B：用镜像替换脚本里的 URL（改 install-scoop-gh.ps1 中的 $scriptUrl）
# 例如 ghproxy: https://ghproxy.com/https://raw.githubusercontent.com/...
```

### Q3: `scoop install gh` 报 hash 校验失败
**原因**：下载不完整或 bucket 版本与远程不一致。
**解决**：
```powershell
scoop update                          # 更新 scoop 与 bucket
scoop cache rm gh                     # 清缓存
scoop install gh
```

---

## 2. PATH / 命令找不到类

### Q4: 装完后新终端 `gh` 提示「不是内部或外部命令」
**排查**：
```powershell
# 1) 确认 shim 存在
Test-Path "$env:USERPROFILE\scoop\shims\gh.exe"

# 2) 确认持久化 PATH
[Environment]::GetEnvironmentVariable('PATH','User') -split ';' | Select-String scoop

# 3) 运行验证脚本
.\scripts\verify.ps1
```
**解决**：
- 若 shim 不存在 → 重跑 `scoop install gh`。
- 若 PATH 不含 shims → 重跑 `install-scoop-gh.ps1`，它会补写。
- **关键：关闭所有旧终端重开**（PATH 在进程启动时快照，旧窗口不刷新）。

### Q5: 当前终端能跑，但 `verify.ps1` 报 PATH 未持久化
**原因**：之前是用 `$env:PATH=...` 临时加的，没写注册表。
**解决**：重跑安装脚本，或手动：
```powershell
$d = "$env:USERPROFILE\scoop\shims"
$p = [Environment]::GetEnvironmentVariable('PATH','User')
if (($p -split ';') -notcontains $d) {
    [Environment]::SetEnvironmentVariable('PATH', "$p;$d", 'User')
}
```

---

## 3. 执行策略 / 权限类

### Q6: 报「无法加载，因为在此系统上禁止运行脚本」
**原因**：系统 ExecutionPolicy = Restricted。
**解决**：用 `-ExecutionPolicy Bypass` 调用（脚本推荐方式），不改系统策略：
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-scoop-gh.ps1
```
若要永久放开（仅当前用户，不需管理员）：
```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

### Q7: 组策略锁定，Set-ExecutionPolicy 报 PermissionDenied
**原因**：企业域策略禁止改 ExecutionPolicy。
**解决**：仍可用 `-ExecutionPolicy Bypass` 单次运行脚本（Bypass 是最高优先级，组策略也无法覆盖单次调用的 Bypass）。

### Q8: 安装到一半提示需要管理员
**原因**：误用了 `-RunAsAdmin` 或 scoop 检测到全局安装意图。
**解决**：本脚本默认用户级，不应弹 UAC。若弹窗，取消即可，用户级安装不需要管理员。

---

## 4. gh 使用类

### Q9: `gh auth login` 浏览器打不开
**解决**：改用 token 方式：
1. 去 https://github.com/settings/tokens 生成 classic token（勾选 repo, workflow, read:org）。
2. 运行 `gh auth login`，选 `Paste an authentication token`。

### Q10: `gh` 操作私有仓库报 403
**原因**：token 权限不足或未登录。
**排查**：
```bash
gh auth status
gh auth refresh -h github.com -s repo,workflow   # 追加权限
```

### Q11: Git Bash 里 gh 补全不生效
**排查**：
```bash
# 1) 补全文件存在？
ls ~/.bashrc.d/gh-completion.bash

# 2) .bashrc 有加载逻辑？
grep bashrc.d ~/.bashrc

# 3) 当前 shell 是否 source 了 .bashrc？
source ~/.bashrc
```
若仍不行，手动 `source ~/.bashrc.d/gh-completion.bash` 测试。

---

## 5. 卸载 / 清理类

### Q12: 卸载后 PATH 里还残留 scoop
**解决**：
```powershell
.\scripts\uninstall-scoop-gh.ps1 -RemoveScoop -Force
# 或手动清理
$p = [Environment]::GetEnvironmentVariable('PATH','User')
$new = ($p -split ';' | Where-Object { $_ -and $_ -notmatch 'scoop\\shims?$' }) -join ';'
[Environment]::SetEnvironmentVariable('PATH', $new, 'User')
```

### Q13: 删了 ~/scoop 目录但 scoop 命令还在
**原因**：当前 shell 的 PATH 还是旧的（缓存的 shim 路径）。
**解决**：关闭终端重开。

---

## 6. 快速自检命令汇总

```powershell
# 一键自检
.\scripts\verify.ps1

# 手动逐项
gh --version
scoop --version
Get-Command gh | Select-Object Source
[Environment]::GetEnvironmentVariable('PATH','User') -split ';' | Select-String scoop
gh auth status
```
