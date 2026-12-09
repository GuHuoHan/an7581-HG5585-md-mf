#!/usr/bin/env bash
# 加固 ddnsto 内网穿透 ipk 的下载：
#   1) 换用 HTTPS 的 fw20 CDN 节点（原 http 节点在海外 runner 上偶发超时）
#   2) curl 加 5 次重试与超时上限
# 幂等：若目标文件里已找不到 http 基址（上游自行加固过），直接跳过，不报错。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
TARGETS=("$@")
if [ ${#TARGETS[@]} -eq 0 ]; then
  TARGETS=("scripts/prepare.sh" "extra/prepare-personal.sh" "extra/prepare-pon.sh")
fi

OLD_BASE='DDNSTO_BASE="http://fw.koolcenter.com/binary/ddnsto/openwrt"'
NEW_BASE='DDNSTO_BASE="https://fw20.koolcenter.com/binary/ddnsto/openwrt"'

for p in "${TARGETS[@]}"; do
  if [ ! -f "$WORKSPACE/$p" ]; then
    echo "::notice::跳过不存在的文件：$p"
    continue
  fi
  python3 - "$WORKSPACE/$p" "$OLD_BASE" "$NEW_BASE" <<'PY'
import sys
path, old_base, new_base = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(path, encoding="utf-8").read()
if old_base not in s:
    print(f"::notice::{path} 中未找到旧 ddnsto 基址，跳过（可能上游已加固）")
    raise SystemExit(0)
s = s.replace(old_base, new_base)
s = s.replace(
    'curl -fsSLk "$DDNSTO_BASE/$f"',
    'curl -fsSLk --retry 5 --retry-delay 3 --connect-timeout 20 --max-time 180 "$DDNSTO_BASE/$f"',
)
open(path, "w", encoding="utf-8").write(s)
print(f"ddnsto 下载已加固：{path}")
PY
done
