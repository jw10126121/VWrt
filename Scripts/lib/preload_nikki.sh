#!/bin/bash
# 在 OpenWrt 根目录执行。直连配置和地理数据库分别打包。
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
patch_file="$script_dir/../patch/nikki-preload.patch"
repo=./package/OpenWrt-nikki
files="$repo/nikki/files"
if [ ! -f "$repo/nikki/Makefile" ] || [ ! -f "$files/nikki.conf" ]; then
    echo '【Lin】已选择 Nikki，但未找到 OpenWrt-nikki 后端源码' >&2
    exit 1
fi

if ! git -C "$repo" apply --reverse --check "$patch_file" 2>/dev/null; then
    git -C "$repo" apply "$patch_file"
fi

grep -Eq '^CONFIG_PACKAGE_nikki-geodata=[ym]$' ./.config || exit 0
data_pkg=./package/nikki-geodata
if [ ! -f "$data_pkg/Makefile" ]; then
    echo '【Lin】未找到 nikki-geodata 配方，请先执行 Packages.sh' >&2
    exit 1
fi

# release 每日更新，固定本次构建的提交，避免文件和校验值跨版本。
ref=$(git ls-remote --exit-code https://github.com/MetaCubeX/meta-rules-dat.git refs/heads/release)
revision=${ref%%[[:space:]]*}
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 1
url="https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$revision"
echo "【Lin】预置 Nikki 数据库，meta-rules-dat $revision"
stage=$(mktemp -d "$data_pkg/.preload.XXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/run"

download_database() {
    local name=$1 target=$2 checksum actual
    curl -fsSL --retry 3 --connect-timeout 15 --max-time 180 "$url/$name" -o "$stage/$name"
    checksum=$(curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 "$url/$name.sha256sum")
    actual=$(sha256sum "$stage/$name")
    if [ ! -s "$stage/$name" ] || [ "${actual%% *}" != "${checksum%% *}" ]; then
        echo "【Lin】Nikki 数据库校验失败：$name" >&2
        exit 1
    fi
    mv "$stage/$name" "$stage/run/$target"
}

download_database geosite.dat GeoSite.dat
# Mihomo 默认使用 MetaDB，geodata-mode: true 的配置使用 DAT。
download_database geoip.metadb geoip.metadb
download_database geoip.dat GeoIP.dat

target="$data_pkg/files"
if [ -d "$target" ]; then
    mv "$target" "$stage/previous"
fi
if ! mv "$stage/run" "$target"; then
    [ ! -d "$stage/previous" ] || mv "$stage/previous" "$target"
    exit 1
fi
