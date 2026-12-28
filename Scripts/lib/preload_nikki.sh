#!/bin/bash
# 在 OpenWrt 根目录执行。直连配置和地理数据库分别打包。
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
patch_file="$script_dir/../patch/nikki-preload.patch"
repo=./package/OpenWrt-nikki
if [ ! -f "$repo/nikki/Makefile" ] || [ ! -f "$repo/nikki/files/nikki.conf" ]; then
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

# 只提前执行本包的原生下载，后续全局 make download 仍严格检查所有选中的包。
dl=$(make -s --no-print-directory val.DL_DIR)
[[ -n "$dl" && "$dl" != *$'\n'* ]] || { echo '无法确定 OpenWrt DL_DIR' >&2; exit 1; }
mkdir -p "$dl"
cache=./.nikki-geodata
names=(geosite.dat geoip.metadb geoip.dat)
previous=''
if [ -f "$data_pkg/geodata.mk" ]; then
    previous=$(<"$data_pkg/geodata.mk")
fi

get_hash() {
    local name=$1 checksum hash
    checksum=$(curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 "$url/$name.sha256sum") || return 1
    hash=${checksum%%[[:space:]]*}
    if ! [[ "$hash" =~ ^[0-9a-f]{64}$ ]]; then
        echo "【Lin】Nikki 数据库 SHA-256 格式错误：$name" >&2
        return 1
    fi
    printf '%s\n' "$hash"
}

latest() {
    local ref url name hash
    ref=$(GIT_TERMINAL_PROMPT=0 GIT_HTTP_LOW_SPEED_LIMIT=1 GIT_HTTP_LOW_SPEED_TIME=30 \
        git ls-remote --exit-code https://github.com/MetaCubeX/meta-rules-dat.git refs/heads/release) || return 1
    revision=${ref%%[[:space:]]*}
    [[ "$revision" =~ ^[0-9a-f]{40}$ ]] || return 1
    url="https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$revision"
    hashes=()
    for name in "${names[@]}"; do
        hash=$(get_hash "$name") || return 1
        hashes+=("$hash")
    done
}

# 兼容已有构建树的 geodata.mk。只提取固定四个字段，不执行缓存内容。
parse_manifest() {
    local pattern='^GEODATA_REV:=([0-9a-f]{40})
GEOSITE_HASH:=([0-9a-f]{64})
METADB_HASH:=([0-9a-f]{64})
GEOIP_HASH:=([0-9a-f]{64})$'
    [[ "$1" =~ $pattern ]] || return 1
    revision=${BASH_REMATCH[1]}
    hashes=("${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}")
}

valid_file() {
    [ -s "$1" ] && printf '%s  %s\n' "$2" "$1" | sha256sum -c - >/dev/null 2>&1
}

# 恢复时也按内容匹配，允许最新提交复用旧版中未变化的文件。
prepare_download() {
    files=("$dl/nikki-geosite-${hashes[0]}.dat" "$dl/nikki-geoip-${hashes[1]}.metadb" "$dl/nikki-geoip-${hashes[2]}.dat")
    local i metadata
    for i in 0 1 2; do
        if valid_file "${files[i]}" "${hashes[i]}"; then
            continue
        fi
        rm -f "${files[i]}"
        if valid_file "$cache/${names[i]}" "${hashes[i]}"; then
            cp "$cache/${names[i]}" "${files[i]}"
        fi
    done
    metadata=$(mktemp "$data_pkg/.geodata.XXXXXX")
    printf 'GEODATA_REV:=%s\nGEOSITE_HASH:=%s\nMETADB_HASH:=%s\nGEOIP_HASH:=%s\n' \
        "$revision" "${hashes[@]}" > "$metadata"
    mv -f "$metadata" "$data_pkg/geodata.mk"
}

verify_databases() {
    local i
    for i in 0 1 2; do
        valid_file "${files[i]}" "${hashes[i]}" || return 1
    done
}

save_cache() (
    local i stage
    mkdir -p "$cache" || return 1
    stage=$(mktemp -d ./.nikki-stage.XXXXXX) || return 1
    trap 'rm -rf "$stage"' EXIT
    for i in 0 1 2; do
        cp "${files[i]}" "$stage/${names[i]}" || return 1
    done
    cp "$data_pkg/geodata.mk" "$stage/manifest" || return 1
    mv -f "$stage"/*.dat "$stage"/*.metadb "$cache/" || return 1
    mv -f "$stage/manifest" "$cache/manifest"
)

reason='获取 Nikki 数据版本或校验值失败'
if latest; then
    echo "【Lin】锁定 Nikki 数据库，meta-rules-dat $revision"
    prepare_download
    if make -j3 package/nikki-geodata/download && verify_databases; then
        if ! save_cache; then
            echo '::warning::Nikki 数据已校验，但未能保存备用缓存' >&2
        elif [ -n "${GITHUB_OUTPUT:-}" ]; then
            echo "nikki_revision=$revision" >> "$GITHUB_OUTPUT"
        fi
        exit 0
    fi
    reason="Nikki 数据下载或校验失败（${revision}）"
fi

cached=''
if [ -f "$cache/manifest" ]; then
    cached=$(<"$cache/manifest")
fi
for manifest in "$previous" "$cached"; do
    parse_manifest "$manifest" || continue
    prepare_download
    if verify_databases; then
        echo "::warning::${reason}，使用已校验的完整缓存 $revision" >&2
        exit 0
    fi
done

echo "::warning::${reason}，无完整缓存，本次跳过 nikki-geodata。保留 Nikki 直连配置，使用地理规则前需另行准备数据库。" >&2
rm -f "$data_pkg/geodata.mk"
# seed 导出后 CI 会注入本机 Go 路径，只修正数据包这一项。
for config in .config seed.config my_config.txt; do
    [ -f "$config" ] || continue
    perl -pi -e 's/^CONFIG_PACKAGE_nikki-geodata=[ym](?:\s*#.*)?[ \t]*$/# CONFIG_PACKAGE_nikki-geodata is not set/' "$config"
done
make defconfig >/dev/null
if grep -Eq '^CONFIG_PACKAGE_nikki-geodata=[ym]$' .config || ! grep -Eq '^CONFIG_PACKAGE_nikki=[ym]$' .config; then
    echo '【Lin】配置刷新后未能单独取消 nikki-geodata' >&2
    exit 1
fi
