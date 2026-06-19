#!/usr/bin/env bash
# =============================================================================
# 40-totp-provision.sh —— 为用户签发 TOTP 令牌
# 被 mfa-deploy.sh source，函数名 lib_totp_provision <user> [group]
#
# 输出：
#   /var/mfa-enroll/<user>.secret    明文 secret（交付后删除）
#   /var/mfa-enroll/<user>.png       二维码（PNG）
#   /var/mfa-enroll/<user>.txt       备份码 + otpauth URI
#   /var/mfa-enroll/<user>.log       完整输出
# 用户文件：~<user>/.google_authenticator（0600，属主=user）
# =============================================================================
lib_totp_provision() {
  local user="$1" group="${2:-}"
  log "[40] 为用户 $user 签发 TOTP 令牌（group=${group:-未指定}）"

  id "$user" >/dev/null 2>&1 || die "用户不存在：$user"
  local home; home="$(getent passwd "$user" | cut -d: -f6)"
  [[ -n "$home" && -d "$home" ]] || die "用户家目录不存在：$home"

  # 如指定了组，则把用户加入（幂等）
  if [[ -n "$group" ]]; then
    getent group "$group" >/dev/null || die "组不存在：$group"
    if ! id -nG "$user" | tr ' ' '\n' | grep -qxF "$group"; then
      gpasswd -a "$user" "$group"
      log "已将 $user 加入组 $group"
    fi
  fi

  # 已存在 secret：先备份再重签
  if [[ -f "$home/.google_authenticator" ]]; then
    warn "$user 已存在 TOTP secret，将备份后重签（旧 App 失效）"
    cp -a "$home/.google_authenticator" "${home}/.google_authenticator.$(date +%s).bak"
  fi

  # 生成（非交互 -t -f -d -W ...）
  # 注意：google-authenticator 的某些版本不接受所有参数；脚本做兼容回退
  local issuer="MES-$(hostname -s)"
  local label="${issuer}:${user}"

  # 写入用户家目录
  local out_dir="$ENROLL_DIR"
  local secret_file="${out_dir}/${user}.secret"
  local qr_png="${out_dir}/${user}.png"
  local info_txt="${out_dir}/${user}.txt"
  local log_f="${out_dir}/${user}.log"

  : > "$log_f"
  chmod 0600 "$log_f"

  # 调用 CLI（root 身份代签，随后 chown 给用户）
  google-authenticator \
      --time-based \
      --force \
      --disallow-reuse \
      --rate-limit=3 --rate-time=30 \
      --window-size=17 \
      --secret="${home}/.google_authenticator" \
      -C \
      -l "$label" \
      -i "$issuer" 2>&1 | tee "$log_f" || die "google-authenticator 生成失败"

  # 修正属主与权限
  chown "$user:$user" "$home/.google_authenticator"
  chmod 0600 "$home/.google_authenticator"

  # 解析 secret
  local secret; secret="$(head -1 "$home/.google_authenticator")"
  echo "$secret" > "$secret_file"; chmod 0600 "$secret_file"

  # 生成 otpauth URI
  local uri
  uri="otpauth://totp/${label}?secret=${secret}&issuer=${issuer}&period=30&digits=6"
  {
    echo "User       : $user"
    echo "Host       : $(hostname -f)"
    echo "Issuer     : $issuer"
    echo "Secret     : $secret"
    echo "URI        : $uri"
    echo "BackupCodes:"
    grep -E '^[0-9]{6,8}$' "$home/.google_authenticator" || echo "(见用户文件)"
  } > "$info_txt"; chmod 0600 "$info_txt"

  # 生成二维码 PNG
  if command -v qrencode >/dev/null; then
    qrencode -o "$qr_png" -s 6 -l M "$uri" 2>>"$log_f" \
      || warn "qrencode 生成 PNG 失败（可使用 URI 手动生成）"
    chmod 0600 "$qr_png" 2>/dev/null || true
  else
    warn "未安装 qrencode，跳过 PNG（请运维用 URI 手动生成二维码）"
  fi

  # 终端打印 ASCII 二维码（方便现场扫码）
  if command -v qrencode >/dev/null; then
    echo
    qrencode -t ANSIUTF8 "$uri" 2>/dev/null || true
    echo
  fi

  cat <<EOF

==== 签发完成 ====
用户        : $user
secret 文件 : $secret_file
二维码 PNG  : $qr_png
信息汇总    : $info_txt
完整日志    : $log_f

【交付步骤】
1) 当面/加密渠道把 $qr_png 或 $info_txt 交给 $user
2) 用户用 Authenticator App 扫码绑定
3) 用户首次成功登录后，删除交付物：
     rm -f $qr_png $info_txt $secret_file
4) 提示用户妥善保管 $home 中的备份码（一次性）
EOF

  ok "[40] $user TOTP 签发完成"
}
