#!/usr/bin/env bash
# 修复 luci-app-wechatpush「基本设置」页 TypeError：
#   hosts.getMACHints is not a function or its return value is not iterable
# 原因：插件 config.js 用 RPC luci-rpc/getHostHints 拿到的是普通对象，
#   传给 tools/firewall 的 addMACOption/addIPOption 后，后者调用
#   hosts.getMACHints()/getIPHints() —— 这两个方法只存在于
#   network.getHostHints() 返回的 Hosts 类实例上。
# 修法：config.js 增加 'require network'，并把 load() 里的
#   this.callHostHints() 换成 network.getHostHints()。
# 必须排在 prepare.sh 之后（feeds 已安装）、build.sh 之前执行。幂等。
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"
F="$WORKSPACE/feeds/luci/applications/luci-app-wechatpush/htdocs/luci-static/resources/view/wechatpush/config.js"

if [ ! -f "$F" ]; then
  echo "::warning::未找到 wechatpush config.js（feeds 路径或包名可能已变），跳过"
  exit 0
fi
if grep -q 'network.getHostHints()' "$F"; then
  echo "::notice::wechatpush 已使用 network.getHostHints()，跳过"
  exit 0
fi

python3 - "$F" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
orig = s

# 1) 添加 network 模块依赖
if "'require network'" not in s:
    anchor = "'require rpc';"
    if anchor not in s:
        raise SystemExit("::error::未找到 require 锚点，插件结构可能已变")
    s = s.replace(anchor, anchor + "\n'require network';", 1)

# 2) RPC 普通对象 -> Hosts 类实例
s = s.replace("this.callHostHints()", "network.getHostHints()")

if s == orig:
    raise SystemExit("::error::未做任何修改，请人工核对")
open(p, "w", encoding="utf-8").write(s)
print("wechatpush config.js 已修复：RPC getHostHints -> network.getHostHints()")
PY

node --check "$F" && echo "JS 语法检查通过"
