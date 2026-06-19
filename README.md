# Windows 用户级 scoop + GitHub CLI (gh) 一键安装器

> 在不依赖 winget/choco、**无需管理员权限**的前提下，为本机 Windows 用户安装 scoop（用户级包管理器）和 GitHub CLI（gh），并自动配置 PATH 持久化与 bash 补全。
> 本项目沉淀自一次真实的安装过程，脚本幂等、可复现。

---

## 一、为什么需要这个项目

| 痛点 | 本项目解决 |
|------|-----------|
| Windows 上 winget/scoop/choco 经常缺失或不全 | 用官方安装脚本装 scoop，一步到位 |
| MSI 安装 gh 需要管理员权限 | scoop 是用户级安装，免提权 |
| 装完在新终端里 `gh` 找不到 | 自动把 `~/scoop/shims` 写入**用户 PATH** 持久化 |
| 重装/迁移时手动重做容易出错 | 一键脚本 + 验证脚本，可复现 |

**适用环境**：Windows 10 (1809/17763+) / Windows 11，PowerShell 5.1 或 7+。

---

## 二、目录结构

```
windows-scoop-gh-setup/
├── README.md                          # 本文件
├── docs/
│   ├── 01-安装原理与流程.md            # 为什么这样装、TLS/PATH/幂等原理
│   └── 02-故障排查与FAQ.md             # 常见问题与排查命令
├── scripts/
│   ├── install-scoop-gh.ps1           # ★ 一键安装（幂等）
│   ├── verify.ps1                     # 安装后自检（只读，不改系统）
│   └── uninstall-scoop-gh.ps1         # 卸载（默认仅 gh，可选连 scoop）
└── test/
    └── smoke-test.ps1                 # 冒烟测试：安装→验证→清理
```

---

## 三、快速开始

### 1. 安装（在项目根目录执行）

```powershell
# PowerShell 中（推荐）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-scoop-gh.ps1
```

```bash
# 从 Git Bash 中调用
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./scripts/install-scoop-gh.ps1
```

常用参数：
```powershell
# 跳过 bash 补全配置
.\scripts\install-scoop-gh.ps1 -SkipCompletion

# 指定 scoop 安装目录（默认 ~/scoop）
.\scripts\install-scoop-gh.ps1 -ScoopDir D:\scoop
```

### 2. 验证

```powershell
.\scripts\verify.ps1
# 期望：全部 [PASS]，退出码 0
```

### 3. 登录 GitHub

```bash
gh auth login     # 按提示选 GitHub.com → HTTPS → 浏览器授权
gh auth status    # 确认登录状态
```

### 4. 卸载

```powershell
# 仅卸载 gh（保留 scoop）
.\scripts\uninstall-scoop-gh.ps1

# 连 scoop 一起卸
.\scripts\uninstall-scoop-gh.ps1 -RemoveScoop

# 自动化场景跳过确认
.\scripts\uninstall-scoop-gh.ps1 -Force -RemoveScoop
```

---

## 四、核心设计点

| 设计 | 说明 |
|------|------|
| **用户级安装** | 装到 `$env:USERPROFILE\scoop`，不写系统注册表，不需 UAC |
| **幂等** | scoop/gh 已存在则跳过；PATH 重复添加会去重 |
| **TLS1.2 强制** | Win10 1809 默认 TLS1.0，下载 GitHub 会失败，脚本前置启用 TLS1.2 |
| **PATH 持久化** | 写入 `[Environment]::SetEnvironmentVariable('PATH', ..., 'User')`，新终端自动生效 |
| **当前会话生效** | 同时更新 `$env:PATH`，装完当前终端立即可用 |
| **可复现** | 所有命令沉淀为脚本，换机重跑即可 |

---

## 五、与同类工具对比

| 方式 | 需管理员 | 可复现 | 干净卸载 | 备注 |
|------|---------|--------|---------|------|
| 本项目 (scoop) | ❌ | ✅ | ✅ | 用户级，最轻 |
| winget | 看情况 | ✅ | 一般 | Win10 较新版本才自带 |
| choco | ✅ | ✅ | 一般 | 需管理员 |
| MSI 直装 gh | ✅ | 一般 | ✅ | 单装 gh 可以，但要 UAC |
| 手动 zip | ❌ | ❌ | 差 | PATH 易漏配 |

---

## 六、安装后能做什么

```bash
gh repo clone owner/repo          # 克隆
gh repo create my-new-repo --public   # 建仓库
gh pr create                       # 发 PR
gh pr list / gh pr checkout        # 看/切换 PR
gh issue create / list             # 管理 issue
gh auth status                     # 查登录
scoop install git make curl jq     # 顺手装其他工具
```

详见 [GitHub CLI 官方文档](https://cli.github.com/manual/)。

---

## 七、注意事项

1. **旧终端需重开**：已打开的 PowerShell/CMD/Git Bash 不会自动刷新 PATH，必须关闭重开才能识别 `gh`。
2. **企业网络**：若 `raw.githubusercontent.com` 被墙，需配置代理或改用镜像（见 `docs/02-故障排查与FAQ.md`）。
3. **PowerShell 执行策略**：脚本用 `-ExecutionPolicy Bypass` 运行，不改变系统策略；若组策略锁定，仍可用 Bypass 运行单次脚本。

---

## 八、许可证

本项目脚本基于 scoop（Unlicense）与 GitHub CLI（MIT）的官方安装方式整理，可自由使用。
