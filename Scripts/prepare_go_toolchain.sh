#!/bin/bash
# 在 OpenWrt 根目录、feeds update 与 install 之间运行。
set -euo pipefail

case "$1" in
    gl-mt6000|gl-mt6000-*|cmiot-ax18|cmiot-ax18-*|jd-ax6600|jd-ax6600-*) ;;
    *) exit 0 ;;
esac
[[ "$2" == fw4 ]] || exit 0

# 仅调整目标设备的 ImmortalWrt 25.12 packages，其他分支沿用上游默认值。
config=feeds.conf.default
[[ ! -f feeds.conf ]] || config=feeds.conf
feed=$(awk '$2 == "packages" && $1 == "src-git" {print $3; exit}' "$config")
case "$feed" in
    'https://github.com/immortalwrt/packages.git^84bd86384928955b568988ca0e09e2c78c75173d') stable=true ;;
    'https://github.com/immortalwrt/packages.git;openwrt-25.12') stable=false ;;
    *) exit 0 ;;
esac

go_dir=feeds/packages/lang/golang
values="$go_dir/golang-values.mk"
recipe="$go_dir/golang1.27/Makefile"

if [[ "$stable" == true ]]; then
    # 从 v25.12.2 的 1.26.8 配方生成与 immortalwrt/packages@8d87bed9 的
    # golang1.27/Makefile 相同的文件，只补回 host 工具链及其 BUILDONLY 标记。
    mkdir -p "$go_dir/golang1.27"
    perl -pe '
        s/^PKG_NAME:=golang1\.26$/PKG_NAME:=golang1.27/;
        s/^GO_VERSION_MAJOR_MINOR:=1\.26$/GO_VERSION_MAJOR_MINOR:=1.27/;
        s/^GO_VERSION_PATCH:=8$/GO_VERSION_PATCH:=5/;
        s/^PKG_HASH:=.*$/PKG_HASH:=72b8bac669666b1a72706f0703babf8936f316183afd4cdc479adb2a59b34779/;
        print "PKG_HOST_ONLY:=1\n\n" if /^PKG_GO_PREFIX:=/;
    ' "$go_dir/golang1.26/Makefile" > "$recipe"
    # 本地重复更新 feeds 时，已跟踪的公共文件可能被 git 还原。
    build_only="  \$(if \$(PKG_HOST_ONLY),BUILDONLY:=1)"
    if ! grep -Fxq "$build_only" "$go_dir/golang-version.mk"; then
        BUILD_ONLY="$build_only" perl -ni -e '
            print;
            print "$ENV{BUILD_ONLY}\n" if /^  DEPENDS:=\$\(GO_ARCH_DEPENDS\)$/;
        ' "$go_dir/golang-version.mk"
    fi
    grep -Fxq "$build_only" "$go_dir/golang-version.mk"
fi

if ! grep -Fxq 'GO_VERSION_MAJOR_MINOR:=1.27' "$recipe" ||
   ! grep -Eq '^GO_VERSION_PATCH:=([5-9]|[1-9][0-9]+)$' "$recipe"; then
    echo '【Lin】packages 缺少 Go 1.27.5 或更高补丁版本，无法统一 Go 工具链' >&2
    exit 1
fi

# golang/host 和普通 Go 软件包都从此变量选择版本，显式依赖 1.26 的包仍可用。
perl -pi -e 's/^GO_DEFAULT_VERSION:=1\.26$/GO_DEFAULT_VERSION:=1.27/' "$values"
if ! grep -Fxq 'GO_DEFAULT_VERSION:=1.27' "$values"; then
    echo "【Lin】无法在 $values 中设置默认 Go 版本，请检查上游配置" >&2
    exit 1
fi

# scan.mk 只跟踪包 Makefile 的时间戳，修改公共 .mk 后需使旧的依赖索引失效。
touch "$go_dir/golang/Makefile" "$go_dir/golang1.26/Makefile" "$recipe"
perl ./scripts/feeds update -i packages
if ! awk '
    /^Source-Makefile:/ { alias = ($2 == "feeds/packages/lang/golang/golang/Makefile") }
    alias && $0 == "Build-Depends/host: golang1.27/host" { mapped = 1 }
    $0 == "Package: golang1.27" { found = 1 }
    END { exit !(mapped && found) }
' feeds/packages.index; then
    echo '【Lin】packages 索引未正确注册 Go 1.27 工具链' >&2
    exit 1
fi
echo "【Lin】$1 默认使用 Go 1.27.$(sed -n 's/^GO_VERSION_PATCH:=//p' "$recipe") 编译"
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo 'go_bootstrap_version=1.27.5' >> "$GITHUB_OUTPUT"
fi
