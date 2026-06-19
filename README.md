# openEuler MES 系统 MFA 多因素认证集成方案

> 基于 PAM 模块 + TOTP 令牌，为运行在 openEuler 之上的 MES 制造执行系统增加强制多因素登录认证，并对特权用户组进行细粒度访问控制。**无需修改 MES 系统核心底层代码**（见 `docs/03-核心代码修改论证.md`）。

---

## 一、方案目标

| 目标 | 说明 |
|------|------|
| MFA 强制登录 | 所有进入 MES 主机的会话（SSH/本地控制台/sudo）必须通过 TOTP 二次验证 |
| 特权用户组控制 | 区分 `mes-ops`（运维）、`mes-admin`（特权），策略可分别下发 |
| 零核心改动 | 通过操作系统层 PAM 拦截认证，MES 业务代码保持原样 |
| 一键自动化 | 提供幂等部署脚本、回滚脚本、验证脚本 |
| 可观测与合规 | 日志接入 journald/auditd，满足等保 2.0 三级「双因素」要求 |

## 二、交付物清单

```
mes-mfa-openEuler/
├── README.md                              # 本文件
├── docs/
│   ├── 01-总体设计方案.md                  # 架构、数据流、组件交互
│   ├── 02-TOTP与PAM集成设计.md             # 认证流程、PAM栈、TOTP策略
│   ├── 03-核心代码修改论证.md              # 论证是否需要改 MES 底层
│   ├── 04-特权用户组策略.md                # 用户组、sudoers、访问矩阵
│   ├── 05-里程碑与开发周期.md              # 里程碑/工时/甘特
│   └── 06-测试与验收方案.md                # 测试用例、验收标准
├── scripts/
│   ├── mfa-deploy.sh                      # 一键部署主脚本
│   ├── lib/
│   │   ├── 10-install.sh                  # 安装依赖与 google-authenticator
│   │   ├── 20-privgroups.sh               # 创建特权用户组与成员
│   │   ├── 30-pam-deploy.sh               # 部署 PAM 配置
│   │   ├── 40-totp-provision.sh           # 为用户签发 TOTP 令牌
│   │   ├── 50-verify.sh                   # 部署后自检
│   │   └── 99-rollback.sh                 # 一键回滚
│   └── mes-mfa-uninstall.sh               # 卸载入口
├── pam/
│   ├── password-auth-mfa.conf             # openEuler 通用口令认证栈
│   ├── system-auth-mfa.conf               # 系统认证栈（含 fingerprint）
│   ├── sshd-mfa-snippet.conf              # sshd PAM 片段
│   └── sudo-mfa.conf                      # sudo 二次验证片段
├── examples/
│   ├── totp-enroll.example.sh             # 用户签发示例
│   └── pam.d-integration.example.txt      # 现有 /etc/pam.d 接入示例
└── test/
    ├── test_pam_syntax.sh                 # PAM 语法校验
    └── test_totp_window.sh                # TOTP 时间窗校验
```

## 三、快速开始（openEuler 22.03 LTS / 24.03 LTS）

```bash
# 1. 上传整个目录到 MES 主机（root 或具备 sudo）
sudo bash scripts/mfa-deploy.sh --mode=install

# 2. 为某个运维用户签发 TOTP 令牌（生成二维码 + secret）
sudo bash scripts/mfa-deploy.sh --mode=enroll --user=zhangsan --group=mes-ops

# 3. 自检验证
sudo bash scripts/mfa-deploy.sh --mode=verify

# 出问题可一键回滚到部署前快照
sudo bash scripts/mfa-deploy.sh --mode=rollback
```

## 四、核心结论（先看这里）

1. **是否需要改 MES 核心底层代码？——不需要。** MES 的用户登录、权限校验、会话管理等业务逻辑完全保留，仅在操作系统 PAM 层插入 `pam_google_authenticator.so` + `pam_access.so`，对 MES 进程透明。详见 `docs/03-核心代码修改论证.md`。
2. **TOTP 令牌**采用 RFC 6238，30s/6 位，兼容 Google Authenticator / Microsoft Authenticator / FreeOTP。
3. **特权用户组**通过 `mes-admin` / `mes-ops` 两个组 + sudoers 白名单实现最小权限。
4. **开发周期**：建议 6 周（含测试与试运行），4 个里程碑。详见 `docs/05-里程碑与开发周期.md`。

## 五、合规映射

| 等保 2.0 三级要求 | 本方案落点 |
|------------------|-----------|
| 8.1.4 身份鉴别（双因素） | TOTP + 口令 |
| 8.1.5 访问控制（最小权限） | 特权用户组 + sudoers |
| 8.1.6 安全审计 | PAM 日志接入 auditd/journald |
| 8.1.10 入侵防范 | fail2ban + 速率限制（可选） |
