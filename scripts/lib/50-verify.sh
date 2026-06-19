#!/usr/bin/env bash
# =============================================================================
# 50-verify.sh —— 部署后自检（不实际登录，仅校验配置正确性）
# 被 mfa-deploy.sh source，函数名 lib_verify
# 退出码：0 全部通过；非0 存在失败项
# =============================================================================
lib_verify() {
  log "[50] 执行部署自检"
  local rc=0 pass=0 fail=0
  chk() { if "$@"; then ok "✓ $*"; ((pass++)); else err "✗ $*"; ((fail++)); rc=1; fi; }

  # 1) PAM 模块存在
  chk _check_so_present

  # 2) authselect profile 正确
  chk _check_authselect_profile
  chk _check_authselect_check

  # 3) 关键文件存在
  chk _check_files_present

  # 4) sudoers 语法
  chk _check_sudoers

  # 5) sshd 配置
  chk _check_sshd_config

  # 6) 特权组存在
  chk _check_groups_present

  # 7) skip 名单权限
  chk _check_skip_file_mode

  # 8) chrony 时钟
  chk _check_chrony

  # 9) auditd 规则
  chk _check_audit_rules

  # 10) 模拟 TOTP 算法（若有 oathtool）
  chk _check_totp_algo

  echo
  log "自检结果：通过 $pass 项，失败 $fail 项"
  if [[ $rc -eq 0 ]]; then
    ok "==== 全部检查通过 ===="
  else
    err "==== 存在失败项，请修复后再上线（可执行 --mode=rollback）===="
  fi
  return $rc
}

_check_so_present() {
  local so; so="$(cat /var/mfa-backup/pam_so_path 2>/dev/null || echo /usr/lib64/security/pam_google_authenticator.so)"
  [[ -f "$so" ]]
}
_check_authselect_profile() {
  authselect current 2>/dev/null | grep -q "custom/mfa"
}
_check_authselect_check() {
  authselect check >/dev/null 2>&1
}
_check_files_present() {
  local f
  for f in /etc/pam.d/system-auth /etc/pam.d/password-auth /etc/pam.d/sudo /etc/pam.d/sshd \
           /etc/security/mfa-skip-users /etc/authselect/custom/mfa/system-auth \
           /etc/authselect/custom/mfa/password-auth; do
    [[ -f "$f" ]] || return 1
  done
  grep -q "pam_google_authenticator" /etc/authselect/custom/mfa/system-auth
  grep -q "pam_google_authenticator" /etc/authselect/custom/mfa/password-auth
}
_check_sudoers() {
  command -v visudo >/dev/null && visudo -cf /etc/sudoers >/dev/null 2>&1
}
_check_sshd_config() {
  command -v sshd >/dev/null && sshd -t 2>/dev/null
  grep -qE '^\s*UsePAM\s+yes' /etc/ssh/sshd_config
  grep -qE '^\s*KbdInteractiveAuthentication\s+yes|^\s*ChallengeResponseAuthentication\s+yes' /etc/ssh/sshd_config
}
_check_groups_present() {
  local g
  for g in mes-admin mes-ops mes-dev mes-audit break-glass; do
    getent group "$g" >/dev/null || return 1
  done
}
_check_skip_file_mode() {
  [[ -f /etc/security/mfa-skip-users ]] || return 1
  local m; m="$(stat -c '%a' /etc/security/mfa-skip-users)"
  [[ "$m" == "640" || "$m" == "600" ]]
}
_check_chrony() {
  systemctl is-active chronyd >/dev/null 2>&1 || return 1
  if command -v chronyc >/dev/null; then
    local off; off="$(chronyc tracking 2>/dev/null | awk '/System time/ {print $4; exit}')"
    # 漂移绝对值应 < 5 秒（秒或毫秒均接受数字）
    [[ "$off" =~ ^[0-9.]+$ ]] || return 1
    awk -v o="$off" 'BEGIN{exit !(o+0 < 5)}'
  fi
}
_check_audit_rules() {
  [[ -f /etc/audit/rules.d/mfa.rules ]] && grep -q "pam_change" /etc/audit/rules.d/mfa.rules
}
_check_totp_algo() {
  command -v oathtool >/dev/null || return 0   # 无 oathtool 视为跳过通过
  local secret; secret="JBSWY3DPEHPK3PXP"      # 测试用固定 secret
  local a b
  a="$(oathtool --totp -b -d 6 -s 30 "$secret" -N now        2>/dev/null)"
  b="$(oathtool --totp -b -d 6 -s 30 "$secret" -N 'now - 30s' 2>/dev/null)"
  [[ "$a" =~ ^[0-9]{6}$ && "$b" =~ ^[0-9]{6}$ && "$a" != "$b" ]]
}
