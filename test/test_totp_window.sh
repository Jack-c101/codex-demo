#!/usr/bin/env bash
# =============================================================================
# test_totp_window.sh —— L1 单元测试：TOTP 时间窗与算法一致性
# 依赖：oathtool（oath-toolkit）；若缺失则跳过并提示
# 验证点：
#   1) 当前窗口码为 6 位数字
#   2) ±1 窗口（±30s）的码与当前不同
#   3) 同一时刻重复计算结果一致（确定性）
#   4) 不同 secret 产生不同码
# =============================================================================
set -uo pipefail

command -v oathtool >/dev/null || {
  echo "✗ 未安装 oathtool，跳过本测试（安装：dnf install -y oathtool）"
  exit 77   # 测试框架惯用 77 = skip
}

SECRET_A="JBSWY3DPEHPK3PXP"
SECRET_B="GEZDGNBVGY3TQOJQ"

pass=0; fail=0
chk() { if eval "$2"; then echo "  ✓ $1"; ((pass++)); else echo "  ✗ $1"; ((fail++)); fi; }

echo "=== TOTP 时间窗单元测试 ==="

NOW=$(oathtool --totp -b -d 6 -s 30 "$SECRET_A" -N now)
PREV=$(oathtool --totp -b -d 6 -s 30 "$SECRET_A" -N 'now - 30s')
NEXT=$(oathtool --totp -b -d 6 -s 30 "$SECRET_A" -N 'now + 30s')
NOW2=$(oathtool --totp -b -d 6 -s 30 "$SECRET_A" -N now)
B_NOW=$(oathtool --totp -b -d 6 -s 30 "$SECRET_B" -N now)

chk "当前码为 6 位数字"        "[[ '$NOW' =~ ^[0-9]{6}\$ ]]"
chk "确定性：同窗口重复计算一致" "[[ '$NOW' == '$NOW2' ]]"
chk "前后窗口码与当前不同"      "[[ '$NOW' != '$PREV' && '$NOW' != '$NEXT' ]]"
chk "前后窗口码互不相同"        "[[ '$PREV' != '$NEXT' ]]"
chk "不同 secret 产生不同码"    "[[ '$NOW' != '$B_NOW' ]]"
chk "前窗口码也是 6 位"         "[[ '$PREV' =~ ^[0-9]{6}\$ ]]"
chk "后窗口码也是 6 位"         "[[ '$NEXT' =~ ^[0-9]{6}\$ ]]"

# 窗口边界：±60s（即 ±2 窗口）应与当前不同
FAR=$(oathtool --totp -b -d 6 -s 30 "$SECRET_A" -N 'now + 60s')
chk "+60s（2窗口外）与当前不同" "[[ '$NOW' != '$FAR' ]]"

echo
echo "当前码   : $NOW"
echo "结果：通过 $pass，失败 $fail"
[[ $fail -eq 0 ]]
