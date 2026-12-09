#!/usr/bin/env bash
# 同步上游源码（luxinxin0378-create/an7581-HG5585-md-mf）的构建输入到当前工作区。
#
# 目的：本仓库（GuHuoHan/an7581-HG5585-md-mf）只作为「发布渠道 + 编译配置载体」，
# 真正的构建输入（config/ extra/ scripts/）一律以上游仓库 main 为准，
# 这样每次编译都用的是上游最新版本，不需要在本仓库重复同步。
#
# 动作等价于 `git checkout upstream/main -- config extra scripts`，
# 但不依赖本仓库的 git 远端配置，克隆一次上游即可（上游为公开仓库，无需凭据）。
#
# 用法：bash .github/scripts/sync-upstream.sh
set -euo pipefail

UPSTREAM_REPO="${UPSTREAM_REPO:-luxinxin0378-create/an7581-HG5585-md-mf}"
UPSTREAM_REF="${UPSTREAM_REF:-main}"
WORKSPACE="${GITHUB_WORKSPACE:-$PWD}"

echo "::group::同步上游构建输入（${UPSTREAM_REPO}@${UPSTREAM_REF}）"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 上游是公开仓库，匿名克隆即可；此处显式清掉可能存在的 GitHub 凭据，
# 避免匿名访问被 401 拦下。
git -c credential.helper= -c http.extraheader= clone --depth 1 \
  --branch "$UPSTREAM_REF" "https://github.com/${UPSTREAM_REPO}.git" "$TMP/upstream"

UPSTREAM_SHA="$(git -C "$TMP/upstream" rev-parse HEAD)"
echo "上游 commit: ${UPSTREAM_SHA}"
echo "上游描述:   $(git -C "$TMP/upstream" log -1 --format='%s (%cd)' --date=short)"

# 用上游版本覆盖这三棵目录。rsync --delete 保证上游删掉的文件不会在本仓库残留。
for d in config extra scripts; do
  if [ ! -d "$TMP/upstream/$d" ]; then
    echo "::error::上游缺少目录 $d，仓库结构可能已变"
    exit 1
  fi
  mkdir -p "$WORKSPACE/$d"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "$TMP/upstream/$d/" "$WORKSPACE/$d/"
  else
    rm -rf "${WORKSPACE:?}/$d"
    cp -a "$TMP/upstream/$d" "$WORKSPACE/$d"
  fi
  echo "已同步 $d/"
done

echo "::endgroup::"

# 关键文件自检：缺任何一个都直接失败，避免用残缺输入编出坏固件
for f in config/seed.config config/REVISION \
         scripts/prepare.sh scripts/build.sh scripts/name-firmware.sh \
         extra/prepare-personal.sh extra/prepare-pon.sh extra/build-extra.sh \
         extra/seed-personal.config extra/seed-pon.config; do
  if [ ! -f "$WORKSPACE/$f" ]; then
    echo "::error::同步后缺少关键文件：$f"
    exit 1
  fi
done

echo "上游构建输入同步完成，所有配置与脚本均来自上游 ${UPSTREAM_SHA}"
