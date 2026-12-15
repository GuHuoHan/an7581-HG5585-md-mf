#!/usr/bin/env bash
# 正式版按用户要求保留 Tailscale，注释掉上游 prepare.sh 里「Tailscale 由 ddnsto 取代」的反向断言。
# 上游个人版用 ddnsto 独占远程访问，故禁止 tailscale；正式版需要 Tailscale，必须禁用该断言。
# 必须排在 sync-upstream.sh 之后。幂等：已处理则跳过。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
PREPARE="$WORKSPACE/scripts/prepare.sh"

if [ ! -f "$PREPARE" ]; then
  echo "::error::缺少 $PREPARE（同步步骤可能失败）"; exit 1
fi

python3 - "$PREPARE" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()

marker = "[formal-build] Tailscale 保留"
if marker in s:
    print("::notice::Tailscale 反向断言已禁用，跳过")
    sys.exit(0)

lines = s.splitlines(True)
out, i, patched = [], 0, False
while i < len(lines):
    if "反向校验：Tailscale 已由 ddnsto 取代" in lines[i]:
        out.append("# " + marker + "（用户要求保留 Tailscale，禁用上游 ddnsto 独占断言）\n")
        while i < len(lines):
            out.append("# [disabled] " + lines[i])
            stop = lines[i].strip() == "fi"
            i += 1
            if stop:
                break
        patched = True
        continue
    out.append(lines[i])
    i += 1

if patched:
    open(p, "w", encoding="utf-8").write("".join(out))
    print("::notice::已注释 Tailscale 反向断言")
else:
    print("::warning::未找到 Tailscale 反向断言（上游可能已调整，请人工核对）")
PY
