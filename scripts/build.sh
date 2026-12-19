#!/usr/bin/env bash
# 下载全部源码包并编译单机型固件，产物按机型分目录收集。
set -euo pipefail

MODEL="${1:?缺少机型名}"
PROFILE="${2:?缺少 target profile}"
SUBTARGET="${3:-an7581}"
case "$SUBTARGET" in
  an7581|an7583) ;;
  *) echo "::error::不支持的 Airoha 子目标: ${SUBTARGET}"; exit 1 ;;
esac
REPO="${GITHUB_WORKSPACE:?缺少 GITHUB_WORKSPACE}"
SRC="$REPO/ponwrt"
BIN="bin/targets/airoha/${SUBTARGET}"
cd "$SRC"

group(){ echo "::group::$*"; }
endg(){ echo "::endgroup::"; }

group "下载源码包"
# 首次并行下载，个别源失败时用单任务重试补齐
make -j"$(nproc)" download || make -j1 download
endg

group "编译固件 ($MODEL / $SUBTARGET)"
set +e
make -j"$(nproc)" V=s > "$REPO/build-${MODEL}.log" 2>&1
RC=$?
set -e
tail -n 25 "$REPO/build-${MODEL}.log"
if [ "$RC" -ne 0 ]; then
  echo "::error::编译失败，关键错误："
  grep -nE "Error [0-9]|error:|failed to build|No such file|fatal:|Killed" \
    "$REPO/build-${MODEL}.log" | tail -n 60 || true
  echo "::error::末尾 200 行日志："
  tail -n 200 "$REPO/build-${MODEL}.log"
  exit "$RC"
fi
endg

group "收集产物并按规则重命名"
OUT="$REPO/output/$MODEL"
mkdir -p "$OUT"
find "$BIN" -maxdepth 1 -type f \
  \( -name "*${PROFILE}*sysupgrade*" -o -name "*${PROFILE}*squashfs*" \) \
  -exec cp -v {} "$OUT/" \;
# 兜底：若 profile 名未出现在文件名里，收集该机型全部 sysupgrade 固件
if [ -z "$(ls -A "$OUT")" ]; then
  find "$BIN" -maxdepth 1 -type f \
    -name "*sysupgrade*" -exec cp -v {} "$OUT/" \;
fi
if [ -z "$(ls -A "$OUT")" ]; then
  echo "::error::未找到 sysupgrade 固件"
  exit 1
fi

# 命名规则：arioha-<机型>-R<NN 递加>-B26-<月>-<日>
# R 号来自 config/REVISION（每轮发版 +1），日期按北京时间
source "$REPO/scripts/name-firmware.sh"
FWNAME="$(firmware_basename "$MODEL" "$REPO/config/REVISION")"
MAIN="$(find "$OUT" -maxdepth 1 -type f -name '*sysupgrade*.itb' -print -quit)"
[ -n "$MAIN" ] || MAIN="$(find "$OUT" -maxdepth 1 -type f -name '*sysupgrade*' -print -quit)"
if [ -z "$MAIN" ]; then
  echo "::error::未定位到 sysupgrade 主固件"
  exit 1
fi
mv -v "$MAIN" "$OUT/${FWNAME}.itb"
echo "固件名: ${FWNAME}.itb"

{
  echo "固件名:   ${FWNAME}.itb"
  echo "机型:     $MODEL"
  echo "Profile:  $PROFILE"
  echo "子目标:   airoha/$SUBTARGET"
  echo "原始产物: $(basename "$MAIN")"
  SRC_URL=$(git -C "$SRC" config --get remote.origin.url 2>/dev/null | sed -E 's#^https://github.com/##; s#^git@github.com:##; s#\.git$##')
  [ -n "$SRC_URL" ] || SRC_URL="unknown"
  echo "源码:     $(git -C "$SRC" log -1 --format="$SRC_URL %h %cd" --date=short 2>/dev/null || echo "$SRC_URL")"
  echo "构建:     GitHub Actions run ${GITHUB_RUN_NUMBER:-local}"
} > "$OUT/${FWNAME}-BUILD-INFO.txt"
# 只保留统一命名后的固件与构建信息，避免旧名产物混进 Release
find "$OUT" -maxdepth 1 -type f \
  ! -name "${FWNAME}.itb" ! -name "${FWNAME}-BUILD-INFO.txt" -delete
ls -lh "$OUT"
endg

group "临时改 =m 单独编出 ONU/PON apk"
# 主固件里这几个包是 =y（直接进镜像），OpenWrt 不会为 =y 的包产出独立 apk，
# 所以原流程只收 .itb 时 apk 目录必然是空的。
# 固件产物已在上面落盘并重命名；此时临时把 PON/ONU 包改成 =m，让它们产出可单独
# 安装的 apk。内核 tree / 工具链 / 依赖都在刚才的主编译中已就绪，不会再触发
# “单独编译内核 tree 未准备”的失败。apk 与固件同源码、同工具链，ABI 一致。
cp -f .config .config.fw.bak
APK_KEYS="
CONFIG_PACKAGE_airoha-pond
CONFIG_PACKAGE_airoha-ponctl
CONFIG_PACKAGE_airoha-pon-debug
CONFIG_PACKAGE_airoha-pon-daemons
CONFIG_PACKAGE_luci-app-onu
CONFIG_PACKAGE_luci-app-pon-status
"
for k in $APK_KEYS; do
  sed -i "s/^${k}=y$/${k}=m/" .config
done
# 让 kconfig 接受 =m，并自动补齐被它拉入的依赖（kmod 等）。
# 这一步即使失败也只告警、跳过 apk，绝不让已编好的固件跟着失败。
APK_OK=1
if ! make defconfig > "$REPO/apk-defconfig-${SUBTARGET}.log" 2>&1; then
  echo "::warning::apk 用 defconfig 失败，跳过 apk 编译（不影响固件发布）"
  tail -n 40 "$REPO/apk-defconfig-${SUBTARGET}.log" || true
  APK_OK=0
fi
if [ "$APK_OK" -eq 1 ]; then
  # 只编 package（内核已就绪），把 =m 的包产出为 apk。
  # 个别包单独编译失败不阻塞：下面按实际产物收集，缺哪些会在日志里告警。
  set +e
  make -j"$(nproc)" package/compile > "$REPO/apk-build-${SUBTARGET}.log" 2>&1
  APK_RC=$?
  set -e
  tail -n 25 "$REPO/apk-build-${SUBTARGET}.log"
  if [ "$APK_RC" -ne 0 ]; then
    echo "::warning::单独编 apk 存在失败（rc=$APK_RC），按实际产物收集"
    grep -nE "Error [0-9]|error:|failed to build" "$REPO/apk-build-${SUBTARGET}.log" | tail -n 20 || true
  fi
fi
# 恢复固件配置，保持工作区整洁（编译已结束，不影响已产出的固件和 apk）
cp -f .config.fw.bak .config
rm -f .config.fw.bak
endg

group "收集 ONU/PON apk 安装包"
# apk 由上面的 =m 单独编译产出，落到 bin/packages/<arch>/<feed>/。
# 放到独立目录，避免被前面的固件清理规则删掉；由单独 artifact / Release 发布。
APK_OUT="$REPO/output/apk-${SUBTARGET}"
mkdir -p "$APK_OUT"
find "$SRC/bin/packages" -type f \( \
    -name 'airoha-pond*.apk' -o \
    -name 'airoha-ponctl*.apk' -o \
    -name 'airoha-pon-debug*.apk' -o \
    -name 'airoha-pon-daemons*.apk' -o \
    -name 'luci-app-onu*.apk' -o \
    -name 'luci-app-pon-status*.apk' -o \
    -name 'luci-i18n-onu-*.apk' -o \
    -name 'luci-i18n-pon-status-*.apk' \
  \) -exec cp -v {} "$APK_OUT/" \;
if [ -z "$(ls -A "$APK_OUT")" ]; then
  echo "::warning::仍未找到 ONU/PON apk，请检查 apk-build-${SUBTARGET}.log"
else
  ls -lh "$APK_OUT"
fi
endg
