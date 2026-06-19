#!/usr/bin/env bash
# =============================================================================
# totp-enroll.example.sh —— 单用户签发示例（独立使用，不依赖主脚本）
# 场景：管理员临时给某个用户加 MFA
# 用法：sudo bash totp-enroll.example.sh zhangsan mes-ops
# =============================================================================
set -euo pipefail
USER_NAME="${1:?用法: $0 <user> [group]}"
GROUP_NAME="${2:-}"

id "$USER_NAME" >/dev/null 2>&1 || { echo "用户不存在: $USER_NAME"; exit 1; }
HOME_DIR="$(getent passwd "$USER_NAME" | cut -d: -f6)"
[[ -d "$HOME_DIR" ]] || { echo "家目录不存在: $HOME_DIR"; exit 1; }

# 加入组（如指定）
if [[ -n "$GROUP_NAME" ]]; then
  getent group "$GROUP_NAME" >/dev/null || { echo "组不存在: $GROUP_NAME"; exit 1; }
  gpasswd -a "$USER_NAME" "$GROUP_NAME"
fi

# 生成令牌（交互式，可看到二维码与备份码）
echo "==== 为 $USER_NAME 签发 TOTP，请记录备份码 ===="
sudo -u "$USER_NAME" google-authenticator \
    --time-based \
    --force \
    --disallow-reuse \
    --rate-limit=3 --rate-time=30 \
    --window-size=17 \
    --secret="${HOME_DIR}/.google_authenticator" \
    -C -l "MES-$(hostname -s):${USER_NAME}" -i "MES"

chmod 0600 "${HOME_DIR}/.google_authenticator"

echo
echo "签发完成。请用户："
echo "  1) 用 Authenticator App 扫描上方二维码"
echo "  2) 妥善保管备份码"
echo "  3) 新开终端 ssh ${USER_NAME}@$(hostname -f) 验证（口令+6位TOTP）"
