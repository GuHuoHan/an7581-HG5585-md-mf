#!/usr/bin/env bash
# 按 .github/config/prune-official.txt 从 config/seed.config 剔除不需要的插件开关，
# 并同步从 scripts/prepare.sh 的「严格必需包校验」列表里移除这些包，避免编译期 exit 1。
# 必须排在 sync-upstream.sh 之后：seed.config 与 prepare.sh 此时才是上游最新版本。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
LIST="$WORKSPACE/.github/config/prune-official.txt"
SEED="$WORKSPACE/config/seed.config"
PREPARE="$WORKSPACE/scripts/prepare.sh"

if [ ! -f "$LIST" ]; then
  echo "::error::缺少精简清单 $LIST"; exit 1
fi
if [ ! -f "$SEED" ]; then
  echo "::error::缺少 $SEED（同步步骤是否执行？）"; exit 1
fi

python3 - "$LIST" "$SEED" "$PREPARE" <<'PY'
import os, re, sys
lst, seed, prepare = sys.argv[1], sys.argv[2], sys.argv[3]

# 读清单：忽略空行与 # 注释
remove = set()
for line in open(lst, encoding="utf-8"):
    s = line.strip()
    if s and not s.startswith("#"):
        remove.add(s)

# ---- 1) seed.config：把命中包的开关注释掉 ----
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

# ---- 2) prepare.sh：从「严格必需包校验」列表移除这些包 ----
# 背景：上游 prepare.sh 有一段 `for p in <包名...>; do grep .config; exit 1; done`，
# 里面硬编码了 SQM/QModem/udpxy/AdGuard 等包。seed 精简后若不清理，编译会在此失败。
# 只动「严格校验」锚点之后的那个 for 循环，不碰 ddnsto 文件存在性检查等其他循环。
check_removed = []
if not os.path.isfile(prepare):
    print("::warning::未找到 prepare.sh，跳过校验列表清理")
else:
    ps = open(prepare, encoding="utf-8").read()
    anchor = "# 严格校验：用户要求的包必须全部入选"
    idx = ps.find(anchor)
    if idx == -1:
        print("::warning::prepare.sh 未找到严格校验锚点，跳过校验列表清理")
    else:
        sub = ps[idx:]
        m = re.search(r'(for p in )(.*?)(; do)', sub, re.S)
        if not m:
            print("::warning::prepare.sh 未找到严格校验 for 循环，跳过")
        else:
            body = m.group(2)
            tokens = [t for t in body.split() if t != '\\']
            kept = []
            for t in tokens:
                if t in remove:
                    check_removed.append(t)
                    continue
                kept.append(t)
            # 折行重组，续行用 '\'，缩进与其他行一致（9 空格）
            per_line, chunk_lines = 6, []
            for i in range(0, len(kept), per_line):
                chunk_lines.append(" ".join(kept[i:i+per_line]))
            if chunk_lines:
                new_body = chunk_lines[0]
                for ln in chunk_lines[1:]:
                    new_body += " \\\n         " + ln
                new_sub = sub[:m.start(2)] + new_body + sub[m.end(2):]
                ps = ps[:idx] + new_sub
                open(prepare, "w", encoding="utf-8").write(ps)

if dropped or check_removed:
    print("::group::正式版插件精简")
    if dropped:
        print("seed.config 已剔除 %d 个包开关：" % len(dropped))
        for n in sorted(dropped):
            print("  -", n)
    if check_removed:
        print("prepare.sh 严格校验列表已同步移除 %d 个包：" % len(check_removed))
        for n in sorted(check_removed):
            print("  -", n)
    print("::endgroup::")
else:
    print("::notice::本次没有剔除任何包（清单里的包可能上游已移除/已清理）")
PY
