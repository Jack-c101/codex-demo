#!/usr/bin/env bash
# =============================================================================
# 10-install.sh —— 安装依赖与 google-authenticator
# 被 mfa-deploy.sh 以 source 方式加载，函数名 lib_install
# =============================================================================
lib_install() {
  log "[10] 安装 MFA 所需软件包"

  # 1) RPM 包（幂等：已装则跳过）
  local pkgs=(
    google-authenticator   # 提供 pam_google_authenticator.so + CLI 工具
    qrencode-libs qrencode # 二维码生成
    oathtool               # 本地 TOTP 校验/调试（来自 mingw/oath-toolkit）
    pam                    # PAM 框架（通常已存在）
    authselect             # 统一 PAM 配置管理
    faillock               # 失败计数（通常已存在）
    chrony                 # NTP，TOTP 时钟基准
    audit                  # 审计
  )
  local need=()
  for p in "${pkgs[@]}"; do
    if ! rpm -q "$p" >/dev/null 2>&1; then need+=("$p"); fi
  done
  if [[ ${#need[@]} -gt 0 ]]; then
    log "待安装：${need[*]}"
    $PKGMGR install -y "${need[@]}" || die "软件包安装失败"
  else
    ok "所有依赖包已就绪"
  fi

  # 2) 校验 pam_google_authenticator.so 存在
  local so
  so="$(ldconfig -p | awk '/pam_google_authenticator/ {print $NF; exit}')"
  [[ -n "$so" && -f "$so" ]] || so="/usr/lib64/security/pam_google_authenticator.so"
  [[ -f "$so" ]] || die "未找到 pam_google_authenticator.so，请确认 google-authenticator 已正确安装"
  log "PAM 模块路径：$so"
  echo "$so" > /var/mfa-backup/pam_so_path

  # 3) 启用并校验 chronyd（TOTP 强依赖时钟）
  systemctl enable --now chronyd 2>/dev/null || warn "chronyd 启用失败，请人工检查（TOTP 对时钟敏感）"
  if command -v chronyc >/dev/null; then
    local offset
    offset="$(chronyc tracking 2>/dev/null | awk '/System time/ {print $4; exit}')"
    log "chrony 同步状态，System time offset=${offset:-unknown}"
  fi

  # 4) 启用 auditd
  systemctl enable --now auditd 2>/dev/null || warn "auditd 启用失败"

  # 5) 准备目录
  mkdir -p /etc/security /etc/sudoers.d /etc/authselect/custom /var/mfa-enroll /var/mfa-backup
  chmod 0700 /var/mfa-enroll

  ok "[10] 依赖安装完成"
}
