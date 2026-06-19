#!/usr/bin/env bash
# =============================================================================
# 20-privgroups.sh —— 创建特权用户组与 sudoers 白名单
# 被 mfa-deploy.sh source，函数名 lib_privgroups
# 策略详见 docs/04-特权用户组策略.md
# =============================================================================
lib_privgroups() {
  log "[20] 配置特权用户组与 sudoers"

  # 1) 创建用户组（幂等）
  declare -A GROUPS=(
    [mes-admin]=4800
    [mes-ops]=4801
    [mes-dev]=4802
    [mes-audit]=4803
    [break-glass]=4900
  )
  for g in "${!GROUPS[@]}"; do
    local gid="${GROUPS[$g]}"
    if ! getent group "$g" >/dev/null; then
      groupadd -g "$gid" "$g"
      log "创建组 $g (gid=$gid)"
    else
      warn "组 $g 已存在，跳过（未改 gid）"
    fi
  done

  # 2) break-glass 用户（幂等，强制锁定口令策略交给运维）
  if ! id breakglass >/dev/null 2>&1; then
    useradd -u 4900 -g break-glass -M -s /bin/bash breakglass
    warn "已创建 breakglass 用户，请立即设置强口令：passwd breakglass"
  fi

  # 3) sudoers 白名单（mes-admin）
  cat > /etc/sudoers.d/mes-admin <<'EOF'
# Managed by mes-mfa-openEuler - DO NOT EDIT MANUALLY
%mes-admin ALL=(ALL) ALL
Defaults:%mes-admin !visiblepw
Defaults:%mes-admin timestamp_timeout=5
EOF

  # 4) mes-ops 受控白名单
  cat > /etc/sudoers.d/mes-ops <<'EOF'
# Managed by mes-mfa-openEuler - DO NOT EDIT MANUALLY
Cmnd_Alias MES_OPS = /bin/systemctl restart mes-app, \
                     /bin/systemctl stop mes-app, \
                     /bin/systemctl start mes-app, \
                     /bin/systemctl status mes-app, \
                     /bin/journalctl -u mes-app*, \
                     /usr/bin/tail /var/log/mes/*, \
                     /usr/bin/less /var/log/mes/*
%mes-ops ALL=(root) NOPASSWD: MES_OPS
Defaults:%mes-ops timestamp_timeout=2
EOF

  # 5) mes-dev 只读
  cat > /etc/sudoers.d/mes-dev <<'EOF'
# Managed by mes-mfa-openEuler - DO NOT EDIT MANUALLY
Cmnd_Alias MES_DEV_RO = /usr/bin/tail /var/log/mes/*, \
                        /usr/bin/less /var/log/mes/*, \
                        /bin/journalctl -u mes-app*
%mes-dev ALL=(root) NOPASSWD: MES_DEV_RO
EOF

  # 6) mes-audit 只读审计
  cat > /etc/sudoers.d/mes-audit <<'EOF'
# Managed by mes-mfa-openEuler - DO NOT EDIT MANUALLY
Cmnd_Alias MES_AUDIT = /usr/sbin/ausearch *, /usr/bin/journalctl *, /bin/cat /var/log/audit/*
%mes-audit ALL=(root) NOPASSWD: MES_AUDIT
EOF

  # 7) break-glass 全程录屏
  cat > /etc/sudoers.d/break-glass <<'EOF'
# Managed by mes-mfa-openEuler - DO NOT EDIT MANUALLY
breakglass ALL=(ALL) ALL
Defaults:breakglass timestamp_timeout=0
Defaults:breakglass log_input, log_output
EOF

  chmod 0440 /etc/sudoers.d/mes-* /etc/sudoers.d/break-glass

  # 8) 语法校验（visudo -c 失败立即中止，避免锁死）
  if command -v visudo >/dev/null; then
    visudo -cf /etc/sudoers.d/mes-admin   || die "sudoers.d/mes-admin 语法错误"
    visudo -cf /etc/sudoers.d/mes-ops     || die "sudoers.d/mes-ops 语法错误"
    visudo -cf /etc/sudoers.d/mes-dev     || die "sudoers.d/mes-dev 语法错误"
    visudo -cf /etc/sudoers.d/mes-audit   || die "sudoers.d/mes-audit 语法错误"
    visudo -cf /etc/sudoers.d/break-glass || die "sudoers.d/break-glass 语法错误"
    visudo -cf /etc/sudoers               || die "/etc/sudoers 整体语法错误"
  fi

  # 9) access.conf（限制来源 IP，可选；默认注释，由运维按网段放开）
  if [[ ! -f /etc/security/access.conf.mfa-bak ]]; then
    cp -a /etc/security/access.conf /etc/security/access.conf.mfa-bak 2>/dev/null || true
  fi
  cat >> /etc/security/access.conf <<'EOF'
# === MES MFA（按需启用，去掉注释并填实际网段）===
# + : (mes-admin) : 10.0.0.0/8 192.168.0.0/16
# + : (mes-ops)   : 10.20.0.0/16
# + : breakglass  : LOCAL
# - : ALL : ALL
EOF

  # 10) MFA 豁免白名单（break-glass + 服务账号默认入内）
  touch "$SKIP_FILE"
  chmod 0640 "$SKIP_FILE"
  for u in breakglass mesuser; do
    grep -qxF "$u" "$SKIP_FILE" || echo "$u" >> "$SKIP_FILE"
  done

  ok "[20] 特权用户组与 sudoers 配置完成（已通过 visudo -c）"
}

# 把指定用户加入豁免白名单（被主脚本 skip-add 模式调用）
lib_skip_add() {
  local u="$1"
  id "$u" >/dev/null 2>&1 || die "用户不存在：$u"
  grep -qxF "$u" "$SKIP_FILE" || echo "$u" >> "$SKIP_FILE"
  warn "已将 $u 加入 MFA 豁免白名单（$SKIP_FILE）。该用户登录将跳过 TOTP，请务必审计。"
}
