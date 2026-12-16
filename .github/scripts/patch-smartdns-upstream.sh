#!/usr/bin/env bash
# 给 SmartDNS 预置大量加密上游 DNS 服务器（DoT + DoH + DoQ）。
# 说明：
#   - 包默认 /etc/config/smartdns 只有 `config smartdns` enabled=0，无任何上游；
#   - 本脚本写入 files/etc/config/smartdns（prepare.sh 会编进 rootfs，首启即用）；
#   - 按用户要求：只预置服务器，enabled 保持默认 0，不自动开启（由用户在界面开启）；
#   - 国内加密上游（阿里/腾讯/360）留在默认组，快速且防劫持；
#   - 境外加密上游设 exclude_default_group=1 从默认组排除，单独归 group 'oversea'，
#     需配合代理/分组规则使用，避免国内直连不通拖慢解析。
# 字段格式依据 smartdns 48.5 的 init 脚本 load_server()：
#   type=tls -> server-tls；ip:port；tls_host_verify=SNI；
#   type=https -> server-https；ip 可为完整 URL（含 :// 时为 URI 模式，忽略 port）；
#   type=quic -> server-quic（DoQ，UDP 853）；ip + port + tls_host_verify=SNI；
#   exclude_default_group -> -exclude-default-group；server_group -> -group。
# 注：国内目前仅阿里云提供 DoQ（quic://dns.alidns.com:853 / 223.5.5.5 / 223.6.6.6），
#     腾讯 DNSPod、360 均无 DoQ；DoQ 受部分运营商 UDP 限制，作为可选补充留在默认组。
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

# ==================== 国内加密上游（默认组，直连稳定，防运营商劫持）====================
# 阿里 DoT
config server
	option name 'ali_dot_1'
	option type 'tls'
	option ip '223.5.5.5'
	option port '853'
	option tls_host_verify 'dns.alidns.com'
	option enabled '1'

config server
	option name 'ali_dot_2'
	option type 'tls'
	option ip '223.6.6.6'
	option port '853'
	option tls_host_verify 'dns.alidns.com'
	option enabled '1'

# 阿里 DoH
config server
	option name 'ali_doh'
	option type 'https'
	option ip 'https://dns.alidns.com/dns-query'
	option enabled '1'

# 阿里 DoQ（DNS over QUIC，UDP 853；国内仅阿里提供，腾讯/360 无）
config server
	option name 'ali_quic_1'
	option type 'quic'
	option ip '223.5.5.5'
	option port '853'
	option tls_host_verify 'dns.alidns.com'
	option enabled '1'

config server
	option name 'ali_quic_2'
	option type 'quic'
	option ip '223.6.6.6'
	option port '853'
	option tls_host_verify 'dns.alidns.com'
	option enabled '1'

config server
	option name 'ali_quic_domain'
	option type 'quic'
	option ip 'dns.alidns.com'
	option port '853'
	option tls_host_verify 'dns.alidns.com'
	option enabled '1'

# 腾讯 DNSPod DoT
config server
	option name 'dnspod_dot_1'
	option type 'tls'
	option ip '1.12.12.12'
	option port '853'
	option tls_host_verify 'dot.pub'
	option enabled '1'

config server
	option name 'dnspod_dot_2'
	option type 'tls'
	option ip '120.53.53.53'
	option port '853'
	option tls_host_verify 'dot.pub'
	option enabled '1'

config server
	option name 'dnspod_dot_3'
	option type 'tls'
	option ip '119.29.29.29'
	option port '853'
	option tls_host_verify 'dot.pub'
	option enabled '1'

# 腾讯 DNSPod DoH
config server
	option name 'dnspod_doh'
	option type 'https'
	option ip 'https://doh.pub/dns-query'
	option enabled '1'

# 360 DoH
config server
	option name '360_doh'
	option type 'https'
	option ip 'https://doh.360.cn/dns-query'
	option enabled '1'

# ==================== 境外加密上游（从默认组排除，单独 oversea 组，需配合代理）====================
# Cloudflare DoT
config server
	option name 'cf_dot_1'
	option type 'tls'
	option ip '1.1.1.1'
	option port '853'
	option tls_host_verify 'one.one.one.one'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'cf_dot_2'
	option type 'tls'
	option ip '1.0.0.1'
	option port '853'
	option tls_host_verify 'one.one.one.one'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# Cloudflare 安全版 DoT
config server
	option name 'cf_sec_dot'
	option type 'tls'
	option ip '1.1.1.2'
	option port '853'
	option tls_host_verify 'security.cloudflare-dns.com'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# Cloudflare DoH
config server
	option name 'cf_doh'
	option type 'https'
	option ip 'https://cloudflare-dns.com/dns-query'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# Google DoT
config server
	option name 'google_dot_1'
	option type 'tls'
	option ip '8.8.8.8'
	option port '853'
	option tls_host_verify 'dns.google'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'google_dot_2'
	option type 'tls'
	option ip '8.8.4.4'
	option port '853'
	option tls_host_verify 'dns.google'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# Google DoH
config server
	option name 'google_doh'
	option type 'https'
	option ip 'https://dns.google/dns-query'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# Quad9 DoT
config server
	option name 'quad9_dot_1'
	option type 'tls'
	option ip '9.9.9.9'
	option port '853'
	option tls_host_verify 'dns.quad9.net'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'quad9_dot_2'
	option type 'tls'
	option ip '149.112.112.112'
	option port '853'
	option tls_host_verify 'dns.quad9.net'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# Quad9 DoH
config server
	option name 'quad9_doh'
	option type 'https'
	option ip 'https://dns.quad9.net/dns-query'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# AdGuard DoT
config server
	option name 'adguard_dot_1'
	option type 'tls'
	option ip '94.140.14.14'
	option port '853'
	option tls_host_verify 'dns.adguard.com'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'adguard_dot_2'
	option type 'tls'
	option ip '94.140.15.15'
	option port '853'
	option tls_host_verify 'dns.adguard.com'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# AdGuard 家庭版 DoT
config server
	option name 'adguard_family_dot'
	option type 'tls'
	option ip '94.140.14.15'
	option port '853'
	option tls_host_verify 'dns-family.adguard.com'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# AdGuard DoH
config server
	option name 'adguard_doh'
	option type 'https'
	option ip 'https://dns.adguard.com/dns-query'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# DNS.SB DoT
config server
	option name 'dnssb_dot_1'
	option type 'tls'
	option ip '185.222.222.222'
	option port '853'
	option tls_host_verify 'dot.sb'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

config server
	option name 'dnssb_dot_2'
	option type 'tls'
	option ip '45.11.45.11'
	option port '853'
	option tls_host_verify 'dot.sb'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'

# CleanBrowsing DoT
config server
	option name 'cleanbrowsing_dot'
	option type 'tls'
	option ip '185.228.168.9'
	option port '853'
	option tls_host_verify 'dns.cleanbrowsing.org'
	option server_group 'oversea'
	option exclude_default_group '1'
	option enabled '1'
EOF

# 校验：server 段数量、关键字段、enabled 仍为 0
n=$(grep -c '^config server' "$OUT")
[ "$n" -eq 28 ] || { echo "::error::SmartDNS server 段数量应为 28，实际 $n"; exit 1; }
q=$(grep -c "option type 'quic'" "$OUT")
[ "$q" -eq 3 ] || { echo "::error::阿里 DoQ 应为 3 个，实际 $q"; exit 1; }
grep -q "option 'enabled' '0'" "$OUT" || { echo "::error::SmartDNS 主开关应保持 0"; exit 1; }
grep -q "option exclude_default_group '1'" "$OUT" || { echo "::error::境外组排除标记缺失"; exit 1; }
echo "SmartDNS 加密上游已预置：$n 个 server（国内 11 默认组含 3 个阿里 DoQ / 境外 17 oversea 组），主开关保持关闭"
