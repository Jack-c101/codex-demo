#!/usr/bin/env bash
# =============================================================================
# 30-pam-deploy.sh —— 通过 authselect 部署 MFA PAM 配置
# 被 mfa-deploy.sh source，函数名 lib_pam_deploy
#
# 关键流程：
#   1) 备份当前 authselect profile
#   2) create-profile mfa（基于 sssd）
#   3) 拷贝 pam/*.conf 到 custom/mfa/
#   4) 合并 sshd 片段 + sudo 片段
#   5) authselect select custom/mfa with-faillock
#   6) authselect check 校验
#   7) 调整 sshd_config（UsePAM/KbdInteractive/AuthenticationMethods）
#   8) reload sshd
# 注意：本步骤是最危险的一步，部署前必须保留 console 会话 + break-glass 可用
# =============================================================================
lib_pam_deploy() {
  log "[30] 部署 PAM / authselect 配置"

  local so; so="$(cat /var/mfa-backup/pam_so_path 2>/dev/null || echo /usr/lib64/security/pam_google_authenticator.so)"
  [[ -f "$so" ]] || die "PAM 模块不存在：$so（请先执行 --mode=install）"

  # 1) 记录当前 profile（便于回滚）
  authselect current > /var/mfa-backup/authselect.before 2>/dev/null || true
  local cur_profile
  cur_profile="$(awk '{print $1; exit}' /var/mfa-backup/authselect.before 2>/dev/null || echo sssd)"

  # 2) 创建/刷新自定义 profile（幂等：存在则覆盖模板文件）
  if [[ ! -d /etc/authselect/custom/mfa ]]; then
    authselect create-profile mfa -b sssd --symlink-dynamic || die "create-profile mfa 失败"
    ok "已创建 authselect custom/mfa profile（base=$cur_profile）"
  else
    warn "custom/mfa 已存在，将刷新模板文件"
  fi

  # 3) 拷贝模板（覆盖式，保证幂等）
  install -m 0644 "${PAM_DIR}/system-auth-mfa.conf"   /etc/authselect/custom/mfa/system-auth
  install -m 0644 "${PAM_DIR}/password-auth-mfa.conf" /etc/authselect/custom/mfa/password-auth

  # 4) 应用 profile
  authselect select custom/mfa with-faillock --force \
    || die "authselect select 失败，请检查 /etc/authselect/custom/mfa/"

  # 5) 校验
  if ! authselect check; then
    err "authselect check 失败！自动回滚到 $cur_profile"
    authselect select "$cur_profile" --force || true
    die "PAM 配置校验未通过，已回滚"
  fi
  ok "authselect check 通过"

  # 6) sudo 片段（整体覆盖 /etc/pam.d/sudo，先备份）
  if [[ ! -f /etc/pam.d/sudo.mfa-bak ]]; then
    cp -a /etc/pam.d/sudo /etc/pam.d/sudo.mfa-bak
  fi
  install -m 0644 "${PAM_DIR}/sudo-mfa.conf" /etc/pam.d/sudo

  # 7) sshd 片段合并：在 /etc/pam.d/sshd 顶部 include system-auth 即可（默认已有）
  #    这里仅做幂等注入标识，避免重复
  if ! grep -q "system-auth" /etc/pam.d/sshd 2>/dev/null; then
    cp -a /etc/pam.d/sshd /etc/pam.d/sshd.mfa-bak 2>/dev/null || true
    {
      echo "#%PAM-1.0"
      cat "${PAM_DIR}/sshd-mfa-snippet.conf"
    } > /etc/pam.d/sshd
  else
    ok "/etc/pam.d/sshd 已 include system-auth（含 TOTP），无需改动"
  fi

  # 8) 调整 sshd_config（幂等：键存在则替换，不存在则追加）
  _sshd_config_set UsePAM yes
  _sshd_config_set KbdInteractiveAuthentication yes
  _sshd_config_set ChallengeResponseAuthentication yes
  _sshd_config_set PasswordAuthentication yes
  # 推荐：仅口令+TOTP；如需三因素改为 publickey,keyboard-interactive
  _sshd_config_set AuthenticationMethods keyboard-interactive

  # 9) 校验 sshd 配置并平滑 reload
  if command -v sshd >/dev/null; then
    sshd -t || die "sshd -t 配置校验失败，请检查 /etc/ssh/sshd_config"
  fi
  systemctl reload sshd 2>/dev/null || systemctl reload sshd.service 2>/dev/null \
    || warn "sshd reload 失败，请人工 systemctl reload sshd"

  # 10) auditd 规则
  _install_audit_rules

  ok "[30] PAM / authselect / sshd / audit 部署完成"
}

# --- 辅助：幂等设置 sshd_config 键值 ---
_sshd_config_set() {
  local key="$1" val="$2" f="/etc/ssh/sshd_config"
  [[ -f "$f" ]] || { warn "$f 不存在，跳过 $key"; return; }
  if grep -qE "^\s*${key}\b" "$f"; then
    # 已存在则原地替换（sed -i 系列）
    sed -i -E "s|^\s*${key}\b.*|${key} ${val}|" "$f"
  else
    echo "${key} ${val}" >> "$f"
  fi
  log "sshd_config: ${key} ${val}"
}

# --- 辅助：写入 auditd 规则 ---
_install_audit_rules() {
  local f=/etc/audit/rules.d/mfa.rules
  cat > "$f" <<'EOF'
# Managed by mes-mfa-openEuler
-w /etc/pam.d/system-auth    -p wa -k pam_change
-w /etc/pam.d/password-auth  -p wa -k pam_change
-w /etc/pam.d/sudo           -p wa -k pam_change
-w /etc/pam.d/sshd           -p wa -k pam_change
-w /etc/security/mfa-skip-users -p wa -k mfa_skip
-w /var/mfa-enroll/          -p wa -k mfa_enroll
EOF
  if command -v augenrules >/dev/null; then
    augenrules --load || warn "augenrules 加载失败"
  fi
  log "auditd 规则已写入 $f"
}
