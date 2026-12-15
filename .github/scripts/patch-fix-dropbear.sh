#!/usr/bin/env bash
# 修复首次开机「Web 显示 SSH 开启但客户端连不上，需在 Web 关闭再开启才好」的 bug。
# 根因：首次开机时 dropbear 启动失败/未监听（典型为 host key 生成时序或熵不足），
#   Web 页面显示的只是 uci 配置 enabled=1，服务实际没起来。
# 修复：首次开机 uci-defaults 阶段（所有服务启动后）确保 host key 存在并重启 dropbear。
# 注入位置：prepare.sh 之后的 files/etc/uci-defaults/（构建时拷入 rootfs）。幂等。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
DIR="$WORKSPACE/files/etc/uci-defaults"
F="$DIR/99-ssh-firstboot-fix"

if [ ! -d "$WORKSPACE/files" ]; then
  echo "::warning::缺少 files/ 目录（prepare.sh 是否已执行？），跳过"
  exit 0
fi

mkdir -p "$DIR"

cat > "$F" <<'UDF'
#!/bin/sh
# 首次开机修复 SSH：确保 dropbear host key 已生成并重启服务
mkdir -p /etc/dropbear
if [ ! -f /etc/dropbear/dropbear_ed25519_host_key ] && [ -x /usr/sbin/dropbearkey ]; then
  /usr/sbin/dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key >/dev/null 2>&1
fi
if [ ! -f /etc/dropbear/dropbear_rsa_host_key ] && [ -x /usr/sbin/dropbearkey ]; then
  /usr/sbin/dropbearkey -t rsa -s 2048 -f /etc/dropbear/dropbear_rsa_host_key >/dev/null 2>&1
fi
/etc/init.d/dropbear restart 2>/dev/null || /etc/init.d/dropbear start 2>/dev/null
exit 0
UDF

chmod +x "$F"
echo "已写入 $F"
grep -q "ssh-firstboot-fix" /dev/null 2>/dev/null || true
echo "内容预览:"
cat "$F"
