# 02 - TOTP 与 PAM 集成设计

> 本文档聚焦 TOTP 算法选型、PAM 栈细节、authselect 集成、签发/吊销流程与边界条件。

---

## 1. TOTP 算法与参数

### 1.1 RFC 6238 算法回顾

```
T = floor((current_unix_time - T0) / X)     # T0=0, X=30
HOTP(K, T) = truncate(HMAC-SHA1(K, T)) mod 10^6
```

- `K`：用户密钥（base32，160bit）
- `X`：步长 30s
- 6 位数字（兼容性最好；如需 8 位可改，但 App 多不支持）

### 1.2 参数取值与依据

| 参数 | 值 | 依据 |
|------|----|----|
| 算法 | HMAC-SHA1 | RFC 6238 推荐，App 全兼容 |
| 步长 | 30s | 默认 |
| 位数 | 6 | 默认 |
| `WINDOW_SIZE` | 17（即 ±1 个 30s 窗口 + 当前） | google-authenticator 惯例，兼顾时钟漂移 |
| `DISALLOW_REUSE` | 开启 | 同一码不可重复使用 |
| `RATE_LIMIT` | 3 次/30s | 防爆破 |
| 备份码 | 8 组 × 8 位 | 一次性，哈希存储 |

### 1.3 时钟同步要求
- 所有 MES 主机**必须**运行 `chronyd`，与可信 NTP 源（如产线 NTP）同步。
- 监控偏移：`chronyc tracking | awk '/System time/{print $4}'`，> 5s 告警。

---

## 2. PAM 模块详细说明

### 2.1 pam_google_authenticator.so 关键参数

| 参数 | 作用 | 本方案使用 |
|------|------|-----------|
| `forward_pass` | 用户输入 `口令+TOTP` 一次性提交，模块从密码串末尾解析 TOTP | ✅（优化体验） |
| `nullok` | 没有配置 secret 的用户放行 | ❌（默认，安全优先） |
| `nullok=FILE` | 仅文件内用户放行 | ✅ 用于 break-glass |
| `no_increment_hotp` | HOTP 不自增 | 不适用 |
| `authtok_prompt=STRING` | 自定义提示 | ✅ `Verification code:` |
| `user=root` | 仅 root 用户读 secret | 默认 |

### 2.2 PAM 控制标志设计（auth 栈）

```
auth    required        pam_env.so
auth    required        pam_faillock.so preauth silent
auth    [success=done ignore=ignore default=die] pam_unix.so nullok try_first_pass
auth    [success=done ignore=ignore default=die] pam_google_authenticator.so forward_pass
auth    [default=die]   pam_faillock.so authfail
auth    sufficient      pam_faillock.so authsucc
auth    required        pam_deny.so
```

**设计要点**：
- `pam_unix` 失败立即 `die`，不进入 TOTP，避免信息泄漏（无法用 TOTP 失败与否判断用户名是否存在）。
- `pam_faillock` 5 次失败锁 15 分钟。
- 最终 `pam_deny` 兜底。

---

## 3. authselect 自定义 Profile（推荐做法）

### 3.1 为什么不用手工改 /etc/pam.d
- openEuler/RHEL 系从 8 起强制 `authselect`，手工改后 `authselect check` 报警，系统升级（`dnf update`）可能覆盖。

### 3.2 创建步骤

```bash
# 1. 派生自定义 profile
authselect create-profile mfa -b sssd --symlink-dynamic

# 2. 编辑（脚本会自动写入模板，见 scripts/lib/30-pam-deploy.sh）
vim /etc/authselect/custom/mfa/system-auth
vim /etc/authselect/custom/mfa/password-auth

# 3. 应用
authselect select custom/mfa with-faillock --force

# 4. 校验
authselect check
```

### 3.3 profile 文件清单（脚本会拷贝 `pam/` 下模板到 `custom/mfa/`）

| 模板源 | 目标 |
|--------|------|
| `pam/system-auth-mfa.conf` | `/etc/authselect/custom/mfa/system-auth` |
| `pam/password-auth-mfa.conf` | `/etc/authselect/custom/mfa/password-auth` |
| `pam/sshd-mfa-snippet.conf` | 合并入 `/etc/pam.d/sshd`（通过 `with-mfa` feature） |
| `pam/sudo-mfa.conf` | `/etc/pam.d/sudo` 顶部插入 |

---

## 4. sshd 配置同步

`/etc/ssh/sshd_config` 关键项：

```
ChallengeResponseAuthentication yes
KbdInteractiveAuthentication yes   # openEuler 24.03 新名
UsePAM yes
AuthenticationMethods publickey,keyboard-interactive
# 或：要求公钥 + 口令 + TOTP 三因素（按需）
```

**注意**：开启 `AuthenticationMethods` 时，若用户只用口令登录，需配置为：
```
AuthenticationMethods keyboard-interactive
```
脚本会保留原有 `AuthenticationMethods` 并合并。

---

## 5. 签发与吊销流程

### 5.1 签发（脚本 `40-totp-provision.sh`）

```bash
sudo google-authenticator \
  -t -f -d \
  --allow-reuse=false \
  --rate-limit=3,30 \
  --window-size=17 \
  --emergency-codes=8 \
  --secret=/home/$USER/.google_authenticator \
  --no-rate-limit-quietly 2>&1 | tee /var/mfa-enroll/$USER.log
```

输出含：otpauth URI、二维码（终端 ASCII + PNG）、8 组备份码。

### 5.2 二维码 URI 形态
```
otpauth://totp/MES:zhangsan@mes-prod-line1?secret=JBSWY3DPEHPK3PXP&issuer=MES&period=30&digits=6
```
- `MES:` 为发行方前缀，便于用户在 App 区分。

### 5.3 吊销/重签
- 临时停用：`echo $USER >> /etc/security/mfa-skip-users`
- 完全吊销：`rm ~/.google_authenticator && pkill -u $USER`
- 重签：先吊销再签发，旧 App 自动失效。

### 5.4 备份码管理
- 哈希存储在 `~/.google_authenticator` 末尾（`google-authenticator` 自带）。
- 建议：用户签收后纸质封存一份到保险柜；电子件不入版本库、不入邮件。

---

## 6. 与现有用户体系集成

### 6.1 本地用户
直接给 `~/.google_authenticator`，零改造。

### 6.2 LDAP/FreeIPA 用户
- secret 默认放 `~`，LDAP 用户家目录在 NFS 上时需确保可写。
- 或集中方案：`pam_oath.so` + `/etc/libnss-oath/users.oath`（集中 secret），需 MES 主机加入 IPA 域。
- 本方案一期采用**分布式**（每台 MES 主机各自签发），二期再上集中式。

### 6.3 服务账号（如 `mesuser` 跑 MES）
- 服务账号**通常不交互登录**，加入 `/etc/security/mfa-skip-users`。
- 仅在被 `sudo -u mesuser` 时按 sudo 规则走（mes-admin 组需 TOTP）。

---

## 7. 安全性论证

### 7.1 抵抗威胁矩阵

| 威胁 | 抵抗手段 |
|------|----------|
| 口令泄漏 | TOTP 二次校验 |
| 撞库 | RATE_LIMIT + faillock |
| 重放 | DISALLOW_REUSE |
| 中间人 | SSH 公钥 + TOTP；HTTPS 反代 |
| 暴力 | faillock 锁定 + auditd 告警 |
| 内鬼误操作 | sudo 二次 TOTP + 操作录像 |

### 7.2 残留风险
- secret 文件被读 → 权限 0600 + auditd 监控。
- 备份码泄漏 → 一次性，泄漏即失效；建议签收留档。
- 手机被破解 → 短窗口 + 速率限制 + 物理锁屏。

---

## 8. 性能与容量

- `pam_google_authenticator.so` 单次校验 ~1ms（HMAC 计算），无网络往返。
- 单台 MES 主机 100 并发登录无压力（实际场景远低于此）。
- 不影响 MES 进程 CPU。

---

## 9. 调试命令

```bash
# 跟踪 PAM 决策（仅测试环境）
pamtester sshd zhangsan authenticate

# 查看 secret 配置
cat ~/.google_authenticator

# 手动算 TOTP 验证（用 oathtool）
oathtool --totp -b JBSWY3DPEHPK3PXP
```
