#!/usr/bin/env bash
# 给 SmartDNS 预置加密上游 DNS 服务器（DoT）。
# 说明：
#   - 包默认 /etc/config/smartdns 只有 `config smartdns` enabled=0，无任何上游；
#   - 本脚本写入 files/etc/config/smartdns（prepare.sh 会编进 rootfs，首启即用）；
#   - 按用户要求：只预置服务器，enabled 保持默认 0，不自动开启（由用户在界面开启）；
#   - 国内加密上游（阿里/腾讯/360 DoT）留在默认组，快速且防劫持；
#   - 境外加密上游（Cloudflare/Google/AdGuard DoT）设 exclude_default_group=1 从默认组排除，
#     单独归 group 'oversea'，需配合代理/分组规则使用，避免国内直连不通拖慢解析。
# 字段格式依据 smartdns 48.5 的 init 脚本 load_server()：
#   type=tls -> server-tls；ip:port；tls_host_verify=SNI；exclude_default_group -> -exclude-default-group。
# 必须排在 prepare.sh 之后、build.sh 之前。幂等（已含 oversea 组则跳过）。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
SRC="$WORKSPACE/ponwrt"
OUT="$SRC/files/etc/config/smartdns"
mkdir -p "$(dirname "$OUT")"

# 幂等：已注入过则不再覆盖（避免重复编译叠加/覆盖用户后续定制）
if [ -f "$OUT" ] && grep -q "option server_group 'oversea'" "$OUT" 2>/dev/null; then
  echo "::notice::SmartDNS 加密上游已预置，跳过"
  exit 0
fi

cat > "$OUT" <<'EOF'

config 'smartdns'
	option 'enabled' '0'

# ---------- 国内加密上游（默认组，直连稳定，防运营商劫持）----------
config server
	option name 'alidns_dot'
	option type 'tls'
	option ip '223.5.5.5'
	option port '853'
	option tls_host_verify 'dns.alidns.com'
	option enabled '1'

config server
	option name 'dnspod_dot'
	option type 'tls'
	option ip '1.12.12.12'
	option port '853'
	option tls_host_verify 'dot.pub'
	option enabled '1'

config server
	option name 'dnspod_dot_2'
	option type 'tls'
	option ip '119.29.29.29'
	option port '853'
	option tls_host_verify 'dot.pub'
	option enabled '1'

# ---------- 境外加密上游（从默认组排除，单独 oversea 组，需配合代理）----------
config server
	option name 'cloudflare_dot'
	option type 'tls'
	option ip '1.1.1.1'
	option port '853'
	option tls_host_verify 'one.one.one.one'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'google_dot'
	option type 'tls'
	option ip '8.8.8.8'
	option port '853'
	option tls_host_verify 'dns.google'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'adguard_dot'
	option type 'tls'
	option ip '94.140.14.14'
	option port '853'
	option tls_host_verify 'dns.adguard.com'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'
EOF

# 校验：server 段数量、关键字段、enabled 仍为 0
n=$(grep -c '^config server' "$OUT")
[ "$n" -eq 6 ] || { echo "::error::SmartDNS server 段数量应为 6，实际 $n"; exit 1; }
grep -q "option 'enabled' '0'" "$OUT" || { echo "::error::SmartDNS 主开关应保持 0"; exit 1; }
grep -q "option exclude_default_group '1'" "$OUT" || { echo "::error::境外组排除标记缺失"; exit 1; }
echo "SmartDNS 加密上游已预置：$n 个 server（国内 3 默认组 / 境外 3 oversea 组），主开关保持关闭"
