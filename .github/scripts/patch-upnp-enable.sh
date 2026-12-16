#!/usr/bin/env bash
# 让 UPnP 默认开启：
#   miniupnpd 包默认 /etc/config/upnpd 里 `option enabled 0`，
#   导致固件刷好后 UPnP 界面显示关闭、需手动开一次。
#   本脚本从源树复制包默认 upnpd.config 到 files/etc/config/upnpd
#   （files/ 会被 prepare.sh 编进 rootfs，首启即生效），仅把 enabled 改为 1，
#   其余默认项（NAT-PMP、端口范围、权限规则等）原样保留，避免自己拼配置出错。
# 必须排在 prepare.sh 之后（源树/feeds 已就位）、build.sh 之前执行。幂等。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
SRC="$WORKSPACE/ponwrt"
CFG="$SRC/package/network/services/miniupnpd/files/upnpd.config"

# feeds 安装后 miniupnpd 在 feeds/packages/net/miniupnpd/，源码树 path 可能不同，逐个探测
if [ ! -f "$CFG" ]; then
  for candidate in \
    "$SRC/feeds/packages/net/miniupnpd/files/upnpd.config" \
    "$SRC/package/network/services/miniupnpd/files/upnpd.config"; do
    [ -f "$candidate" ] && { CFG="$candidate"; break; }
  done
fi
if [ ! -f "$CFG" ]; then
  echo "::error::未找到 miniupnpd 的 upnpd.config，无法设置 UPnP 默认开启"
  exit 1
fi

OUT="$SRC/files/etc/config/upnpd"
mkdir -p "$(dirname "$OUT")"
cp "$CFG" "$OUT"

# 把 config upnpd 段里的 enabled 0 改为 1（只改这一处，权限规则段不含 enabled）
python3 - "$OUT" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
import re
new, n = re.subn(r'(config upnpd[^\n]*\n(?:[ \t]*option[^\n]*\n)*?[ \t]*option enabled\s+)0\b',
                 r'\g<1>1', s, count=1)
# 兜底：若上面正则没命中（格式差异），用逐行定位 config upnpd 段处理
if n == 0:
    lines, in_section, done = s.splitlines(True), False, False
    for i, ln in enumerate(lines):
        if ln.strip().startswith('config upnpd'):
            in_section = True
        elif in_section and ln.strip().startswith('config '):
            in_section = False
        if in_section and not done and re.match(r'^\s*option\s+enabled\s+0\s*$', ln):
            lines[i] = re.sub(r'(\b0\b)', '1', ln)
            done = True
    new = ''.join(lines)
if not re.search(r'(config upnpd[\s\S]*?option enabled\s+1\b)', new):
    raise SystemExit("::error::未能把 upnpd enabled 改成 1，请人工核对配置格式")
open(p, "w", encoding="utf-8").write(new)
PY

grep -q "option enabled" "$OUT" && grep -q "config upnpd" "$OUT" || {
  echo "::error::upnpd 配置写入校验失败"; exit 1; }
echo "UPnP 默认开启已写入 files/etc/config/upnpd（enabled=1）"
echo "--- 关键项 ---"
grep -E "config upnpd|option enabled|option enable_upnp|option enable_natpmp" "$OUT"
