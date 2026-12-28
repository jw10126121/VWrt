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

# 每次构建只解析一次 release。这里只获取元数据，数据库由 make download 处理。
ref=$(git ls-remote --exit-code https://github.com/MetaCubeX/meta-rules-dat.git refs/heads/release)
revision=${ref%%[[:space:]]*}
if ! [[ "$revision" =~ ^[0-9a-f]{40}$ ]]; then
    echo '【Lin】无法解析 meta-rules-dat 的 release 提交' >&2
    exit 1
fi
url="https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$revision"
echo "【Lin】锁定 Nikki 数据库，meta-rules-dat $revision"
metadata=$(mktemp "$data_pkg/.geodata.XXXXXX")
trap 'rm -f "$metadata"' EXIT

write_hash() {
    local name=$1 key=$2 checksum hash
    checksum=$(curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 "$url/$name.sha256sum")
    hash=${checksum%%[[:space:]]*}
    if ! [[ "$hash" =~ ^[0-9a-f]{64}$ ]]; then
        echo "【Lin】Nikki 数据库 SHA-256 格式错误：$name" >&2
        exit 1
    fi
    printf '%s:=%s\n' "$key" "$hash"
}

{
    printf 'GEODATA_REV:=%s\n' "$revision"
    write_hash geosite.dat GEOSITE_HASH
    write_hash geoip.metadb METADB_HASH
    write_hash geoip.dat GEOIP_HASH
} > "$metadata"
mv -f "$metadata" "$data_pkg/geodata.mk"
