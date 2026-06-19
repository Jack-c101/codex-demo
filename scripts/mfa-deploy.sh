#!/usr/bin/env bash
# =============================================================================
# mfa-deploy.sh —— openEuler MES 系统 MFA 一键部署主入口
# 用法：
#   sudo bash mfa-deploy.sh --mode=install            # 安装依赖、建组、部署 PAM（不含签发）
#   sudo bash mfa-deploy.sh --mode=enroll --user=U --group=mes-ops   # 为用户签发 TOTP
#   sudo bash mfa-deploy.sh --mode=verify             # 部署后自检
#   sudo bash mfa-deploy.sh --mode=rollback           # 一键回滚到部署前快照
#   sudo bash mfa-deploy.sh --mode=skip-add --user=U  # 加入 MFA 豁免白名单（break-glass/服务账号）
# 依赖：scripts/lib/*.sh  pam/*.conf
# 幂等：可重复执行；每次部署前自动快照 /etc/pam.d、/etc/ssh、/etc/sudoers.d
# =============================================================================
set -euo pipefail

# ---------- 路径与全局变量 ----------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${SCRIPT_DIR}/lib"
PAM_DIR="$(cd "${SCRIPT_DIR}/../pam" && pwd)"
SNAPSHOT_DIR="/var/mfa-backup/$(date +%Y%m%d-%H%M%S)"
LOG_FILE="/var/log/mfa-deploy.log"
SKIP_FILE="/etc/security/mfa-skip-users"
ENROLL_DIR="/var/mfa-enroll"

MODE=""
ENROLL_USER=""
ENROLL_GROUP=""

# ---------- 颜色与日志 ----------
C_RED='\033[0;31m'; C_GRN='\033[0;32m'; C_YEL='\033[1;33m'; C_BLU='\033[0;34m'; C_OFF='\033[0m'
log()  { printf "${C_BLU}[$(date '+%F %T')] [INFO ]${C_OFF} %s\n"  "$*" | tee -a "$LOG_FILE"; }
warn() { printf "${C_YEL}[$(date '+%F %T')] [WARN ]${C_OFF} %s\n" "$*" | tee -a "$LOG_FILE"; }
err()  { printf "${C_RED}[$(date '+%F %T')] [ERROR]${C_OFF} %s\n" "$*" | tee -a "$LOG_FILE" >&2; }
ok()   { printf "${C_GRN}[$(date '+%F %T')] [ OK  ]${C_OFF} %s\n"  "$*" | tee -a "$LOG_FILE"; }
die()  { err "$*"; exit 1; }

# ---------- 参数解析 ----------
parse_args() {
  for arg in "$@"; do
    case "$arg" in
      --mode=*)        MODE="${arg#*=}" ;;
      --user=*)        ENROLL_USER="${arg#*=}" ;;
      --group=*)       ENROLL_GROUP="${arg#*=}" ;;
      -h|--help)       usage; exit 0 ;;
      *)               die "未知参数: $arg（使用 -h 查看帮助）" ;;
    esac
  done
  [[ -n "$MODE" ]] || die "必须指定 --mode，可选：install|enroll|verify|rollback|skip-add"
}

usage() {
  sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# ---------- 前置检查 ----------
preflight() {
  [[ $EUID -eq 0 ]] || die "必须以 root 运行（或具备 sudo）"
  command -v authselect   >/dev/null || die "未找到 authselect，请确认系统为 openEuler 22.03+"
  command -v dnf          >/dev/null || command -v yum >/dev/null || die "未找到 dnf/yum"
  PKGMGR=$(command -v dnf || command -v yum)
  export PKGMGR
  # 加载子模块
  for lib in 10-install 20-privgroups 30-pam-deploy 40-totp-provision 50-verify 99-rollback; do
    # shellcheck disable=SC1090
    source "${LIB_DIR}/${lib}.sh"
  done
  mkdir -p "$ENROLL_DIR" "$(dirname "$LOG_FILE")"
  chmod 0700 "$ENROLL_DIR"
}

# ---------- 快照 ----------
take_snapshot() {
  log "创建部署前快照：$SNAPSHOT_DIR"
  mkdir -p "$SNAPSHOT_DIR"
  cp -a /etc/pam.d      "$SNAPSHOT_DIR/pam.d"      2>/dev/null || true
  cp -a /etc/ssh        "$SNAPSHOT_DIR/ssh"        2>/dev/null || true
  cp -a /etc/sudoers    "$SNAPSHOT_DIR/sudoers"    2>/dev/null || true
  cp -a /etc/sudoers.d  "$SNAPSHOT_DIR/sudoers.d"  2>/dev/null || true
  cp -a /etc/security   "$SNAPSHOT_DIR/security"   2>/dev/null || true
  authselect current > "$SNAPSHOT_DIR/authselect.before" 2>/dev/null || true
  echo "$SNAPSHOT_DIR" > /var/mfa-backup/LATEST
  ok "快照完成"
}

# ---------- 分发 ----------
dispatch() {
  case "$MODE" in
    install)
      take_snapshot
      lib_install
      lib_privgroups
      lib_pam_deploy
      ok "==== 安装完成。下一步：为用户签发 TOTP（--mode=enroll）===="
      ;;
    enroll)
      [[ -n "$ENROLL_USER" ]] || die "--mode=enroll 需要 --user=<用户名>"
      lib_totp_provision "$ENROLL_USER" "${ENROLL_GROUP:-}"
      ;;
    verify)
      lib_verify
      ;;
    rollback)
      lib_rollback
      ;;
    skip-add)
      [[ -n "$ENROLL_USER" ]] || die "--mode=skip-add 需要 --user=<用户名>"
      lib_skip_add "$ENROLL_USER"
      ;;
    *)
      die "未知 mode: $MODE"
      ;;
  esac
}

# ---------- 主 ----------
main() {
  parse_args "$@"
  preflight
  dispatch
  ok "mfa-deploy.sh ($MODE) 执行结束"
}

main "$@"
