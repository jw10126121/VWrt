#!/bin/bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
script="$repo/Scripts/prepare_go_toolchain.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GITHUB_OUTPUT="$tmp/outputs"

for entry in "$repo/.github/workflows/CORE-ALL.yml" "$repo/Scripts/local_menuconfig.sh"; do
    awk '/scripts\/feeds update -a/ { update = NR }
         /prepare_go_toolchain.sh/ { prepare = NR }
         /scripts\/feeds install -a/ { install = NR }
         END { exit !(update && update < prepare && prepare < install) }' "$entry"
done

go_dir=feeds/packages/lang/golang
mkdir -p scripts "$go_dir/golang" "$go_dir/golang1.26"
touch "$go_dir/golang/Makefile"
cat > "$go_dir/golang1.26/Makefile" <<'EOF'
PKG_NAME:=golang1.26
GO_VERSION_MAJOR_MINOR:=1.26
GO_VERSION_PATCH:=8
GO_BOOTSTRAP_VERSION:=bootstrap
PKG_HASH:=original
PKG_GO_PREFIX:=/usr
EOF
cp "$go_dir/golang1.26/Makefile" original
echo "  DEPENDS:=\$(GO_ARCH_DEPENDS)" > "$go_dir/golang-version.mk"
echo 'GO_DEFAULT_VERSION:=1.26' > "$go_dir/golang-values.mk"

# 离线模拟 feeds 重新扫描，只有默认工具链和配方都生效时索引才会匹配。
cat > scripts/feeds <<'EOF'
use strict;
die unless "@ARGV" eq 'update -i packages';
my $dir = 'feeds/packages/lang/golang';
open my $values, '<', "$dir/golang-values.mk" or die;
my ($v) = <$values> =~ /^GO_DEFAULT_VERSION:=(.*)$/;
open my $out, '>', 'feeds/packages.index' or die;
print $out "Source-Makefile: $dir/golang/Makefile\nBuild-Depends/host: golang$v/host\n";
print $out "Package: golang$v\n" if -f "$dir/golang$v/Makefile";
EOF

echo 'src-git packages https://github.com/immortalwrt/packages.git^84bd86384928955b568988ca0e09e2c78c75173d' > feeds.conf.default
bash "$script" gl-mt6000-wifi fw3
bash "$script" jd-ax1800pro-wifi fw4
test ! -e feeds/packages.index
test ! -e "$go_dir/golang1.27"
test ! -s "$GITHUB_OUTPUT"

for device in gl-mt6000-nowifi gl-mt6000-wifi; do
    : > "$GITHUB_OUTPUT"
    bash "$script" "$device" fw4
    grep -Fxq 'go_bootstrap_version=1.27.5' "$GITHUB_OUTPUT"
    cmp original "$go_dir/golang1.26/Makefile"
    grep -Fxq 'Build-Depends/host: golang1.27/host' feeds/packages.index
    grep -Fxq 'PKG_HOST_ONLY:=1' "$go_dir/golang1.27/Makefile"
    grep -Fxq 'GO_VERSION_PATCH:=5' "$go_dir/golang1.27/Makefile"
    grep -Fxq 'PKG_HASH:=72b8bac669666b1a72706f0703babf8936f316183afd4cdc479adb2a59b34779' "$go_dir/golang1.27/Makefile"
    test "$(grep -Fc 'BUILDONLY:=1' "$go_dir/golang-version.mk")" = 1
done

echo 'src-git packages https://github.com/immortalwrt/packages.git;openwrt-25.12' > feeds.conf.default
sed 's/GO_VERSION_PATCH:=5/GO_VERSION_PATCH:=6/' "$go_dir/golang1.27/Makefile" > upstream
cp upstream "$go_dir/golang1.27/Makefile"
for device in cmiot-ax18-nowifi jd-ax6600-wifi; do
    : > "$GITHUB_OUTPUT"
    echo 'GO_DEFAULT_VERSION:=1.26' > "$go_dir/golang-values.mk"
    bash "$script" "$device" fw4
    grep -Fxq 'go_bootstrap_version=1.27.5' "$GITHUB_OUTPUT"
    grep -Fxq 'GO_DEFAULT_VERSION:=1.27' "$go_dir/golang-values.mk"
    cmp upstream "$go_dir/golang1.27/Makefile"
done

echo 'exit 0;' > scripts/feeds
echo 'Build-Depends/host: golang1.26/host' > feeds/packages.index
if bash "$script" jd-ax6600-wifi fw4 2>/dev/null; then
    echo '旧索引不应通过检查' >&2
    exit 1
fi
echo 'src-git packages https://github.com/immortalwrt/packages.git' > feeds.conf
echo 'GO_DEFAULT_VERSION:=1.28' > "$go_dir/golang-values.mk"
bash "$script" jd-ax6600-wifi fw4
grep -Fxq 'GO_DEFAULT_VERSION:=1.28' "$go_dir/golang-values.mk"
echo 'test_prepare_go_toolchain: ok'
