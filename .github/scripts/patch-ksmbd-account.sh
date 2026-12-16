#!/usr/bin/env bash
# 修复首次启用 KSMBD 时 LuCI「设置密码」弹窗不生效的问题：
#   根因——新版 luci-app-ksmbd 的 setUser 在首次启用时序下未真正写入
#   /etc/ksmbd/ksmbdpwd.db，导致取消防问后无人能认证，共享连不上。
#   做法——注入 uci-defaults 开机脚本，首启时：
#     1) 用设备自带的 ksmbd.adduser 生成账号密码（哈希由设备在真机上算，最稳），
#        生成 /etc/ksmbd/ksmbdpwd.db；
#     2) 建好共享配置（/mnt 匿名外的账号共享，force_root 便于免权限坑）。
#   幂等：已有同名用户/共享则跳过，不覆盖用户后续定制。
# 必须排在 prepare.sh 之后（源树 files/ 已就位）、build.sh 之前执行。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
SRC="$WORKSPACE/ponwrt"
OUT="$SRC/files/etc/uci-defaults/98-ksmbd-account"
mkdir -p "$(dirname "$OUT")"

cat > "$OUT" <<'KSMBDACCOUNT'
#!/bin/sh
# 首次开机预置 KSMBD 账号与共享，绕开 LuCI 首次设密码不生效的坑。
# 本脚本由 uci-defaults 机制在首次启动时执行一次，成功后自删。

KSMBD_USER="root"
KSMBD_PASS="root"
PWDDB="/etc/ksmbd/ksmbdpwd.db"

[ -x /usr/sbin/ksmbd.adduser ] || exit 0
[ -f /etc/config/ksmbd ] || exit 0

# 1) 生成账号密码：仅在用户库不存在或不含目标用户时添加，避免覆盖用户改过的密码
need_add=1
if [ -f "$PWDDB" ] && grep -q "^${KSMBD_USER}:" "$PWDDB" 2>/dev/null; then
  need_add=0
fi
if [ "$need_add" -eq 1 ]; then
  mkdir -p /etc/ksmbd
  /usr/sbin/ksmbd.adduser -a "$KSMBD_USER" -p "$KSMBD_PASS" >/dev/null 2>&1 || \
    /usr/sbin/ksmbd.adduser -u "$KSMBD_USER" -p "$KSMBD_PASS" >/dev/null 2>&1
fi

# 2) 建共享：已有 nas 共享则跳过（幂等，避免保留配置升级重复累积）
if ! uci -q show ksmbd | grep -q "\.name='nas'"; then
  uci -q set ksmbd.@globals[0].interface='lan'
  uci -q add ksmbd share >/dev/null
  uci -q set ksmbd.@share[-1].name='nas'
  uci -q set ksmbd.@share[-1].path='/mnt/sda1'
  uci -q set ksmbd.@share[-1].read_only='no'
  uci -q set ksmbd.@share[-1].force_root='1'
  uci -q set ksmbd.@share[-1].users="$KSMBD_USER"
  uci -q set ksmbd.@share[-1].guest_ok='no'
  uci -q set ksmbd.@share[-1].create_mask='0666'
  uci -q set ksmbd.@share[-1].dir_mask='0777'
  uci -q commit ksmbd
fi

# 让运行中的 mountd 重载（若服务已起），首次开机通常尚未启动，无妨
[ -x /usr/sbin/ksmbd.control ] && /usr/sbin/ksmbd.control -r >/dev/null 2>&1

exit 0
KSMBDACCOUNT

chmod +x "$OUT"

# 校验：文件已生成且含关键逻辑
grep -q "ksmbd.adduser" "$OUT" && grep -q "ksmbdpwd.db" "$OUT" && grep -q "config\|uci -q add ksmbd share" "$OUT" || {
  echo "::error::KSMBD 账号预置脚本写入校验失败"; exit 1; }
echo "KSMBD 账号预置 uci-defaults 已写入: $OUT（用户=root，首启用设备自身 adduser 生成密码）"
