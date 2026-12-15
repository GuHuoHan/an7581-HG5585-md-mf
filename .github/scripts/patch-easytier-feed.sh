#!/usr/bin/env bash
# 给 scripts/prepare.sh 的 feeds.conf 注入 EasyTier 官方 feed 源。
# EasyTier 不在 immortalwrt 的 packages/luci feed 里，必须单独注册 src-git 源，
# 否则 seed.config 里勾选的 easytier / luci-app-easytier 包在 menuconfig 里根本不存在。
# 必须排在 sync-upstream.sh 之后（prepare.sh 此时才是上游最新版）。幂等：已注入则跳过。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
PREPARE="$WORKSPACE/scripts/prepare.sh"

if [ ! -f "$PREPARE" ]; then
  echo "::error::缺少 $PREPARE（同步步骤可能失败）"; exit 1
fi

# 已经注入过就直接跳过
if grep -q 'src-git easytier ' "$PREPARE"; then
  echo "::notice::easytier feed 已存在，跳过"
  exit 0
fi

python3 - "$PREPARE" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()

feed_line = "src-git easytier https://github.com/EasyTier/luci-app-easytier.git"

# feeds.conf 由 heredoc 写入，找一个稳定的锚点：passwall feed 行
anchor = "src-git passwall https://github.com/Openwrt-Passwall/openwrt-passwall.git"
if anchor not in s:
    # 退而求其次：插在 FEEDS 结束标记前
    marker = "\nFEEDS\n"
    if marker not in s:
        raise SystemExit("::error::未找到 feeds.conf heredoc 锚点，prepare.sh 结构已变")
    s = s.replace(marker, "\n" + feed_line + marker, 1)
else:
    s = s.replace(anchor, anchor + "\n" + feed_line, 1)

open(p, "w", encoding="utf-8").write(s)
print("easytier feed 已注入 prepare.sh")
PY

grep -n 'src-git easytier ' "$PREPARE"