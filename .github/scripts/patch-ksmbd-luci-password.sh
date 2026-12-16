#!/usr/bin/env bash
# 修复上游 LuCI KSMBD「首次设置密码不生效」：
#   根因：在 Users 弹窗里点「保存」只把密码写进内存 JSONMap，
#         真正调用 luci.ksmbd.setUser 写 /etc/ksmbd/ksmbdpwd.db 的
#         syncKsmbdUsers() 只在页面级 Save / Save&Apply 时触发；
#         而 validateKsmbdUsers() 又会先弹窗并 reject 掉第一次保存，
#         用户以为设好了，实际密码库从未生成。
#   做法：给 GridSection 的弹窗保存挂钩，弹窗保存后立即 syncKsmbdUsers()，
#         由设备自身的 ksmbd.adduser 真正写入密码库，一次点击即可生效。
#   注意：不预置任何账号密码，密码完全由用户在 Web 界面自行设置。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
JS="$WORKSPACE/ponwrt/feeds/luci/applications/luci-app-ksmbd/htdocs/luci-static/resources/view/ksmbd.js"

[ -f "$JS" ] || { echo "::error::找不到 KSMBD 页面源码: $JS"; exit 1; }

if grep -q 'ksmbd-modal-save-fix' "$JS"; then
  echo "KSMBD 弹窗保存修复已存在，跳过"
  exit 0
fi

python3 - "$JS" <<'PYEOF'
import sys

path = sys.argv[1]
with open(path, encoding='utf-8') as f:
    src = f.read()

anchor = "\t\tthis.usersSection = us;\n\t\tthis.usersMap = um;\n"
if anchor not in src:
    sys.exit("::error::未找到 usersSection 锚点，上游源码结构可能已变，请人工检查")

patch = """\t\t/* [ksmbd-modal-save-fix] 上游 Bug：Users 弹窗保存只更新内存 JSONMap，
\t\t   不会调用 luci.ksmbd.setUser 写 /etc/ksmbd/ksmbdpwd.db；配合
\t\t   validateKsmbdUsers() 的首次 reject，导致首次设置密码看似无效。
\t\t   这里让弹窗保存后立即同步用户密码，一次点击即可生效。 */
\t\tus.handleModalSave = function() {
\t\t\treturn this.super('handleModalSave', arguments).then(L.bind(function() {
\t\t\t\treturn self.syncKsmbdUsers();
\t\t\t}, this));
\t\t};
"""

src = src.replace(anchor, anchor + patch, 1)
with open(path, 'w', encoding='utf-8') as f:
    f.write(src)
PYEOF

grep -q 'ksmbd-modal-save-fix' "$JS" || { echo "::error::KSMBD 弹窗保存修复注入失败"; exit 1; }
echo "KSMBD 弹窗保存修复已注入: $JS"
