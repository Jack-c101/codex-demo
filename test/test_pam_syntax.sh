#!/usr/bin/env bash
# =============================================================================
# test_pam_syntax.sh —— L1 单元测试：PAM 配置语法校验
# 在测试环境执行，验证 pam/*.conf 模板与部署后的 /etc/pam.d 一致性
# 用法：bash test_pam_syntax.sh [--template | --installed]
#   --template  仅校验仓库内 pam/*.conf 模板（无需部署，CI 友好）
#   --installed 校验已部署到 /etc 的配置（部署后跑）
# =============================================================================
set -uo pipefail

MODE="${1:---template}"
HERE="$(cd "$(dirname "$0")" && pwd)"
PAM_DIR="$(cd "$HERE/../pam" && pwd)"

pass=0; fail=0
chk() {
  local desc="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "  ✓ $desc"; ((pass++)); else echo "  ✗ $desc"; ((fail++)); fi
}

# 判断文件是否不含 TAB 字节（用 $'\t' 在函数内展开，避免在命令行参数里携带裸 TAB）
_has_no_tab() {
  local f="$1"
  ! grep -q $'\t' "$f"
}

echo "=== PAM 语法单元测试 (mode=$MODE) ==="

# 校验仓库模板：仅检查可读、含关键模块、含必要控制字段
# 参数 $3=strict 时额外要求直接含 faillock/deny（system-auth/password-auth 适用；
# sudo 通过 include system-auth 间接拥有，不适用 strict）
check_template() {
  local f="$1" name="$2" strict="${3:-}"
  [[ -f "$f" ]] || { echo "  ✗ 模板缺失: $f"; ((fail++)); return; }
  chk "$name 存在"                  test -s "$f"
  chk "$name 含 pam_google_authenticator"   grep -q pam_google_authenticator "$f"
  if [[ "$strict" == "strict" ]]; then
    chk "$name 含 pam_faillock"            grep -q pam_faillock "$f"
    chk "$name 含 pam_deny 兜底"           grep -q pam_deny "$f"
  fi
  # TAB 检查：用独立函数，避免命令替换产生的 TAB 字节在参数传递时被 IFS 拆分
  if _has_no_tab "$f"; then echo "  ✓ $name 无 TAB 缩进（规范）"; ((pass++)); else echo "  ✗ $name 无 TAB 缩进（规范）"; ((fail++)); fi
}

# 校验已部署：调用 authselect check / sshd -t / visudo -c
check_installed() {
  command -v authselect >/dev/null && chk "authselect check 通过"        authselect check
  command -v sshd      >/dev/null && chk "sshd -t 通过"                  sshd -t
  command -v visudo    >/dev/null && chk "visudo -cf /etc/sudoers 通过"  visudo -cf /etc/sudoers
  chk "/etc/pam.d/sudo 含 TOTP"        grep -q pam_google_authenticator /etc/pam.d/sudo
  chk "authselect current 为 custom/mfa" sh -c 'authselect current | grep -q custom/mfa'
}

if [[ "$MODE" == "--template" ]]; then
  check_template "$PAM_DIR/system-auth-mfa.conf"   "system-auth"   strict
  check_template "$PAM_DIR/password-auth-mfa.conf" "password-auth" strict
  check_template "$PAM_DIR/sudo-mfa.conf"          "sudo"
  # sshd 片段不含 pam_google_authenticator（它 include system-auth），单独校验
  chk "sshd 片段存在"          test -s "$PAM_DIR/sshd-mfa-snippet.conf"
  chk "sshd 片段含 system-auth" grep -q system-auth "$PAM_DIR/sshd-mfa-snippet.conf"
elif [[ "$MODE" == "--installed" ]]; then
  check_installed
else
  echo "未知 mode: $MODE"; exit 2
fi

echo
echo "结果：通过 $pass，失败 $fail"
[[ $fail -eq 0 ]]
