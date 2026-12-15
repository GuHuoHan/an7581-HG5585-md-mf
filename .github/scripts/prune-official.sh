#!/usr/bin/env bash
# 按 .github/config/prune-official.txt 从 config/seed.config 剔除不需要的插件开关。
# 必须排在 sync-upstream.sh 之后：seed.config 此时才是上游最新版本。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
LIST="$WORKSPACE/.github/config/prune-official.txt"
SEED="$WORKSPACE/config/seed.config"

if [ ! -f "$LIST" ]; then
  echo "::error::缺少精简清单 $LIST"; exit 1
fi
if [ ! -f "$SEED" ]; then
  echo "::error::缺少 $SEED（同步步骤是否执行？）"; exit 1
fi

python3 - "$LIST" "$SEED" <<'PY'
import re, sys
lst, seed = sys.argv[1], sys.argv[2]

# 读清单：忽略空行与 # 注释
remove = set()
for line in open(lst, encoding="utf-8"):
    s = line.strip()
    if s and not s.startswith("#"):
        remove.add(s)

src = open(seed, encoding="utf-8").read()
out, dropped = [], []

for line in src.splitlines(keepends=True):
    m = re.match(r'^CONFIG_PACKAGE_([A-Za-z0-9_.\-]+)=y\s*$', line.rstrip('\n'))
    if m:
        name = m.group(1)
        if name in remove:
            out.append('# [pruned] ' + line.rstrip('\n') + '\n')
            dropped.append(name)
            continue
    out.append(line)

open(seed, "w", encoding="utf-8").write(''.join(out))
if dropped:
    print("::group::正式版插件精简")
    print("已剔除 %d 个包开关：" % len(dropped))
    for n in sorted(dropped):
        print("  -", n)
    print("::endgroup::")
else:
    print("::notice::本次没有剔除任何包（清单里的包可能上游已移除）")
PY
