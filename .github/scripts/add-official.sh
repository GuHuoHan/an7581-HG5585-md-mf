#!/usr/bin/env bash
# 按 .github/config/add-official.txt 向 config/seed.config 追加额外的包开关。
# 必须排在 sync-upstream.sh 和 prune-official.sh 之后。幂等：已存在的开关不重复添加。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
LIST="$WORKSPACE/.github/config/add-official.txt"
SEED="$WORKSPACE/config/seed.config"

if [ ! -f "$LIST" ]; then
  echo "::error::缺少新增清单 $LIST"; exit 1
fi
if [ ! -f "$SEED" ]; then
  echo "::error::缺少 $SEED（同步步骤是否执行？）"; exit 1
fi

python3 - "$LIST" "$SEED" <<'PY'
import re, sys
lst, seed = sys.argv[1], sys.argv[2]

# 收集清单里要新增的开关（忽略注释/空行）
wanted = {}
for line in open(lst, encoding="utf-8"):
    s = line.strip()
    if s and not s.startswith("#"):
        m = re.match(r'^(CONFIG_PACKAGE_[A-Za-z0-9_.\-]+)=y$', s)
        if m:
            wanted[m.group(1)] = s

src = open(seed, encoding="utf-8").read()

# 现有已启用的开关（包括被 prune 注释掉的，不算有效）
existing = set()
for line in src.splitlines():
    m = re.match(r'^CONFIG_PACKAGE_([A-Za-z0-9_.\-]+)=y\s*$', line.strip())
    if m:
        existing.add("CONFIG_PACKAGE_" + m.group(1))

to_add = [v for k, v in wanted.items() if k not in existing]
if to_add:
    block = "\n\n# ---- 用户自定义新增包（add-official.txt，编译前自动注入）----\n" + "\n".join(to_add) + "\n"
    if not src.endswith("\n"):
        src += "\n"
    open(seed, "w", encoding="utf-8").write(src + block)
    print("::group::正式版新增插件")
    print("已新增 %d 个包开关：" % len(to_add))
    for v in to_add:
        print("  +", v)
    print("::endgroup::")
else:
    print("::notice::新增清单里的包都已存在，跳过")
PY
