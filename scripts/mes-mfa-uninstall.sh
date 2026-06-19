#!/usr/bin/env bash
# =============================================================================
# mes-mfa-uninstall.sh —— 完整卸载 MFA（含令牌数据）
# 与 mfa-deploy.sh --mode=rollback 的区别：
#   rollback = 回到部署前状态（保留原 PAM 配置），适合故障应急
#   uninstall = 彻底移除本方案所有痕迹，并可选卸载 RPM
# 警告：执行后所有用户 TOTP 失效，需重新走原有口令登录。
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "需 root"; exit 1; }

read -rp "将彻底卸载 MFA，所有 TOTP 配置失效。确认？(yes/no): " ans
[[ "$ans" == "yes" ]] || { echo "已取消"; exit 0; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 1) 先回滚 PAM/sshd/sudoers
bash "${SCRIPT_DIR}/mfa-deploy.sh" --mode=rollback || true

# 2) 还原 authselect 到 sssd 默认（如果存在）
authselect select sssd with-faillock --force 2>/dev/null || true

# 3) 删除自定义 profile
rm -rf /etc/authselect/custom/mfa 2>/dev/null && echo "已删除 custom/mfa"

# 4) 删除 audit 规则
rm -f /etc/audit/rules.d/mfa.rules
command -v augenrules >/dev/null && augenrules --load || true

# 5) 删除用户 secret（可选，默认保留以免误删）
read -rp "是否删除所有用户的 ~/.google_authenticator？(yes/no): " ans2
if [[ "$ans2" == "yes" ]]; then
  while IFS=: read -r u _ _ _ _ h _; do
    [[ -f "$h/.google_authenticator" ]] && rm -f "$h/.google_authenticator" && echo "  删除 $u 的 secret"
  done < <(awk -F: '$3>=1000 && $3<65534 {print}' /etc/passwd)
fi

# 6) 删除交付物与备份
read -rp "是否删除 /var/mfa-enroll 与 /var/mfa-backup？(yes/no): " ans3
if [[ "$ans3" == "yes" ]]; then
  rm -rf /var/mfa-enroll /var/mfa-backup && echo "已删除交付/备份目录"
fi

# 7) 可选：卸载 RPM
read -rp "是否卸载 google-authenticator 等本方案安装的 RPM？(yes/no): " ans4
if [[ "$ans4" == "yes" ]]; then
  PKGMGR=$(command -v dnf || command -v yum)
  $PKGMGR remove -y google-authenticator qrencode oathtool 2>/dev/null || true
fi

# 8) 用户组与 breakglass 用户（保留默认，提示人工处理）
echo
echo "卸载完成。以下需人工处理："
echo "  - 用户组 mes-admin/mes-ops/mes-dev/mes-audit/break-glass 是否保留？"
echo "  - breakglass 用户是否禁用？"
echo "  - /etc/security/access.conf 末尾的 MES MFA 段是否清理？"
