#!/usr/bin/env bash
# =============================================================================
# 99-rollback.sh —— 一键回滚到部署前快照
# 被 mfa-deploy.sh source，函数名 lib_rollback
#
# 回滚内容：
#   1) authselect 还原到部署前 profile
#   2) /etc/pam.d/{system-auth,password-auth,sudo,sshd} 还原
#   3) /etc/ssh/sshd_config 还原
#   4) /etc/sudoers.d/mes-* 删除（保留原 sudoers.d 备份）
#   5) reload sshd
# 设计目标：≤ 5 分钟恢复，break-glass 仍可用
# =============================================================================
lib_rollback() {
  log "[99] 开始回滚"

  local snap
  snap="$(cat /var/mfa-backup/LATEST 2>/dev/null)"
  if [[ -z "$snap" || ! -d "$snap" ]]; then
    die "未找到快照目录（/var/mfa-backup/LATEST），无法自动回滚。
请人工执行：
  1) console 以 breakglass 登录
  2) authselect select <原profile> --force   # 原profile见 /var/mfa-backup/authselect.before
  3) systemctl reload sshd"
  fi
  warn "将使用快照：$snap"

  # 1) authselect 还原
  local before_profile
  before_profile="$(awk '{print $1; exit}' "${snap}/authselect.before" 2>/dev/null || true)"
  if [[ -n "$before_profile" ]]; then
    log "authselect 还原到：$before_profile"
    authselect select "$before_profile" --force 2>/dev/null \
      || authselect select sssd --force 2>/dev/null \
      || warn "authselect 还原失败，将尝试手工恢复 pam.d"
  fi

  # 2) 还原 pam.d（如果快照里有）
  if [[ -d "${snap}/pam.d" ]]; then
    for f in system-auth password-auth sudo sshd; do
      if [[ -f "${snap}/pam.d/${f}" ]]; then
        cp -a "${snap}/pam.d/${f}" "/etc/pam.d/${f}"
        log "已还原 /etc/pam.d/${f}"
      fi
    done
  fi

  # 3) 还原 sshd_config
  if [[ -f "${snap}/ssh/sshd_config" ]]; then
    cp -a "${snap}/ssh/sshd_config" /etc/ssh/sshd_config
    log "已还原 /etc/ssh/sshd_config"
  fi

  # 4) 删除本方案新增的 sudoers.d 文件
  for f in /etc/sudoers.d/mes-admin /etc/sudoers.d/mes-ops \
           /etc/sudoers.d/mes-dev /etc/sudoers.d/mes-audit \
           /etc/sudoers.d/break-glass; do
    [[ -f "$f" ]] && rm -f "$f" && log "已删除 $f"
  done

  # 5) 校验
  if command -v authselect >/dev/null; then
    authselect check || warn "authselect check 仍有警告（多半因 PAM 模板被换），但应可登录"
  fi
  if command -v visudo >/dev/null; then
    visudo -cf /etc/sudoers >/dev/null 2>&1 || warn "/etc/sudoers 语法异常"
  fi

  # 6) reload sshd（不要 restart，避免断现有会话）
  if command -v sshd >/dev/null; then sshd -t 2>/dev/null || warn "sshd -t 警告"; fi
  systemctl reload sshd 2>/dev/null || systemctl reload sshd.service 2>/dev/null \
    || warn "sshd reload 失败，请人工 reload"

  ok "[99] 回滚完成。请用未受影响账号或 console 验证登录正常。
保留快照：$snap（确认无误后可 rm -rf）"
}
