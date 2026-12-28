#!/bin/bash
set -euo pipefail

scripts=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
pkg=package/OpenWrt-nikki/nikki
mkdir -p bin "$pkg/files"
data_pkg=package/nikki-geodata
current_script_dir=$scripts
eval "$(awk '/^install_nikki_geodata_recipe\(\) \{/ {p=1} p {print} p && /^}/ {exit}' "$scripts/Packages.sh")"
(cd package && install_nikki_geodata_recipe)
grep -Eq '^PKG_VERSION:=[0-9]{8}$' "$data_pkg/Makefile"
REAL_GIT=$(command -v git)
export REAL_GIT PATH="$work/bin:$PATH"
cat > bin/git <<'EOF'
#!/bin/bash
if [ "$1" = ls-remote ]; then
    echo called >> requests
    [ "$4" = refs/heads/release ] || exit 1
    [ -z "${OFFLINE:-}" ] || exit 128
    printf '%040d\trefs/heads/release\n' "${REV:-1}"
else
    exec "$REAL_GIT" "$@"
fi
EOF
cat > bin/curl <<'EOF'
#!/bin/bash
set -eu
while [[ "$1" != https://* ]]; do shift; done
[[ "$1" = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$(printf '%040d' "${REV:-1}")/"* ]] || exit 1
name=${1##*/}
echo "$name" >> downloads
[[ "$name" = *.sha256sum ]] || exit 1
if [ "${CURL_FAIL:-}" = "$name" ]; then
    exit 22
elif [ "${CORRUPT:-}" = "$name" ]; then
    echo invalid
elif [ "${REV:-1}" -ge 4 ] && [ "$name" = geoip.dat.sha256sum ]; then
    printf '%s' "geoip.dat-v$REV" | sha256sum
else
    printf '%s' "${name%.sha256sum}" | sha256sum
fi
EOF
chmod +x bin/*
cat > "$pkg/Makefile" <<'EOF'
define Package/nikki/conffiles
/etc/config/nikki
/etc/nikki/mixin.yaml
endef

define Package/nikki/install
	$(INSTALL_DIR) $(1)/etc/nikki/profiles
	$(INSTALL_DIR) $(1)/etc/nikki/run/providers/proxy

	$(INSTALL_DATA) $(CURDIR)/files/mixin.yaml $(1)/etc/nikki/mixin.yaml
endef
install:
	$(call Package/nikki/install,$(CURDIR)/root)
EOF
touch "$pkg/files/mixin.yaml"
cat > "$pkg/files/nikki.conf" <<'EOF'
config status 'status'

config config 'config'
	option 'init' '1'
	option 'enabled' '0'
	option 'start_delay' '0'
EOF

# 用本地数据模拟 OpenWrt Download，检查固定 URL、校验值和 dl 缓存。
touch rules.mk
cat > Makefile <<'EOF'
val.DL_DIR:
	@echo $(CURDIR)/downloads-dir
package/nikki-geodata/download:
	@$(MAKE) -s -C package/nikki-geodata download TOPDIR=$(CURDIR) INCLUDE_DIR=$(CURDIR)
defconfig:
	@test -z "$(FAIL_DEFCONFIG)"
	@grep -Fxq '# CONFIG_PACKAGE_nikki-geodata is not set' .config
	@echo defconfig >> refreshed
EOF
cat > package.mk <<'EOF'
DL_DIR:=$(TOPDIR)/downloads-dir
GEOIP_SUFFIX:=$(if $(filter-out 1 2 3,$(REV)),-v$(REV))
define Download
$(eval $(Download/$(1)))
download: $(DL_DIR)/$(FILE)
$(DL_DIR)/$(FILE):
	mkdir -p $(DL_DIR)
	test "$(URL)" = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$(GEODATA_REV)"
	test "$(FAIL_FILE)" != '$(URL_FILE)'
	printf '%s' '$(URL_FILE)$(if $(filter geoip.dat,$(URL_FILE)),$(GEOIP_SUFFIX))' > $$@
	printf '%s  %s\n' '$(HASH)' '$$@' | sha256sum -c -
	if test "$(BAD_FILE)" = '$(URL_FILE)'; then echo broken > $$@; fi
	echo '$(URL_FILE)' >> $(TOPDIR)/fetched
endef
define BuildPackage
$(eval PKGARCH:=test-arch)
$(eval $(Package/$(1)))
install:
	test "$(PKGARCH)" = all
	test "$(DEPENDS)" = nikki
	$$(call Package/$(1)/install,$$(CURDIR)/root)
endef
EOF
run_make() {
    make -s -C "$data_pkg" "$@" TOPDIR="$work" INCLUDE_DIR="$work" INSTALL_DIR='mkdir -p' INSTALL_DATA='install -m0644'
}

run_preload() {
    printf 'CONFIG_PACKAGE_nikki=%s\nCONFIG_PACKAGE_nikki-geodata=%s\nCONFIG_PACKAGE_luci-app-nikki=%s\nCONFIG_PACKAGE_mihomo=%s\n' "$1" "$2" "$1" "$1" > .config
    : > "$GITHUB_OUTPUT"
    bash "$scripts/diy_after_defconfig.sh"
}

export GITHUB_OUTPUT="$work/github-output"
run_preload n n
run_preload y n
[ ! -e requests ]
grep -qF "option 'profile' 'file:vwrt-direct.yaml'" "$pkg/files/nikki.conf"
run_preload m m
grep -Fxq "GEODATA_REV:=$(printf '%040d' 1)" "$data_pkg/geodata.mk"
run_preload y m
REV=2 run_preload y y
grep -Fxq "nikki_revision=$(printf '%040d' 2)" "$GITHUB_OUTPUT"
grep -Fxq "GEODATA_REV:=$(printf '%040d' 2)" "$data_pkg/geodata.mk"
[ ! -e "$data_pkg/files" ]
[ "$(wc -l < requests)" -eq 3 ]
[ "$(wc -l < downloads)" -eq 9 ]
if grep -qi 'asn' downloads; then
    echo 'Nikki should not download ASN data' >&2
    exit 1
fi
grep -qF "option 'enabled' '0'" "$pkg/files/nikki.conf"
make -s -C "$pkg" install INSTALL_DIR='mkdir -p' INSTALL_DATA='install -m0644' CP='cp -fpR'
root="$pkg/root/etc/nikki"
grep -qF 'MATCH,DIRECT' "$root/profiles/vwrt-direct.yaml"
[ -z "$(find "$root/run" -type f -print)" ]

run_make download
run_make download
[ "$(wc -l < fetched)" -eq 3 ]
run_make install
root="$data_pkg/root/etc/nikki"
[ "$(find "$data_pkg/root" -type f | wc -l)" -eq 3 ]
[ "$(cat "$root/run/GeoSite.dat")" = geosite.dat ]
[ "$(cat "$root/run/GeoIP.dat")" = geoip.dat ]
[ "$(cat "$root/run/geoip.metadb")" = geoip.metadb ]
[ ! -e "$root/run/ASN.mmdb" ]
[ ! -e "$root/run/ui" ]

cp "$data_pkg/geodata.mk" previous.mk
# 升级前的本地构建树只有 geodata.mk 和 DL_DIR，也能找回上一套数据。
mv .nikki-geodata saved-cache
REV=3 CORRUPT=geoip.dat.sha256sum run_preload m m 2> warning
grep -Fq '::warning::' warning
grep -Fq "完整缓存 $(printf '%040d' 2)" warning
grep -Fxq 'CONFIG_PACKAGE_nikki-geodata=m' .config
[ ! -s "$GITHUB_OUTPUT" ]
cmp previous.mk "$data_pkg/geodata.mk"
[ -z "$(find "$data_pkg" -name '.geodata.*' -print)" ]

# 模拟下一台 runner 只恢复专用缓存，断网时全局下载不再请求数据。
mv saved-cache .nikki-geodata
mv downloads-dir before-restore
mv "$data_pkg/geodata.mk" before-restore/
OFFLINE=1 run_preload y y 2> warning
cmp previous.mk "$data_pkg/geodata.mk"
run_make download FAIL_FILE=geoip.dat
[ "$(wc -l < fetched)" -eq 3 ]
grep -Fxq 'CONFIG_PACKAGE_nikki-geodata=y' .config

# 下一次构建只更新 GeoIP.dat 时，其他两份应复用原生缓存。
REV=4 run_preload y y
run_make download
[ "$(wc -l < fetched)" -eq 4 ]
run_make install
[ "$(cat "$root/run/GeoIP.dat")" = geoip.dat-v4 ]

# 新版下载中断或返回错误内容时，保留整套旧版，不能覆盖成功缓存。
cp "$data_pkg/geodata.mk" previous.mk
cp .nikki-geodata/manifest previous.manifest
REV=5 FAIL_FILE=geoip.dat run_preload y y 2> warning
grep -Fq '下载或校验失败' warning
cmp previous.mk "$data_pkg/geodata.mk"
REV=5 BAD_FILE=geoip.dat run_preload y y 2> warning
cmp previous.mk "$data_pkg/geodata.mk"
cmp previous.manifest .nikki-geodata/manifest
[ ! -s "$GITHUB_OUTPUT" ]
run_make install
[ "$(cat "$root/run/GeoIP.dat")" = geoip.dat-v4 ]
[ ! -e refreshed ]

# 缓存损坏、无缓存时，仅关闭数据包，同步导出配置，不把 CI 本地路径带入 seed。
mv downloads-dir before-corruption
echo broken > .nikki-geodata/geoip.dat
printf 'CONFIG_PACKAGE_nikki=y\nCONFIG_PACKAGE_nikki-geodata=y\n' > seed.config
printf 'CONFIG_PACKAGE_nikki-geodata=y  # preloaded\n' > my_config.txt
REV=6 CURL_FAIL=geoip.metadb.sha256sum run_preload y y 2> warning
grep -Fq '::warning::' warning
grep -Fq '跳过 nikki-geodata' warning
for config in .config seed.config my_config.txt; do
    grep -Fxq '# CONFIG_PACKAGE_nikki-geodata is not set' "$config"
done
[ "$(wc -l < seed.config)" -eq 2 ]
for package in nikki luci-app-nikki mihomo; do
    grep -Fxq "CONFIG_PACKAGE_$package=y" .config
done
[ ! -e "$data_pkg/geodata.mk" ]
printf '%s\n' '$(shell touch should-not-run)' >> .nikki-geodata/manifest
printf '%s' 'geoip.dat-v4' > .nikki-geodata/geoip.dat
OFFLINE=1 run_preload y y 2> warning
grep -Fq '跳过 nikki-geodata' warning
[ ! -e should-not-run ]
[ ! -e "$data_pkg/geodata.mk" ]
mv .nikki-geodata broken-cache
REV=6 FAIL_FILE=geoip.dat run_preload m m 2> warning
grep -Fq '跳过 nikki-geodata' warning
grep -Fxq '# CONFIG_PACKAGE_nikki-geodata is not set' .config
grep -Fxq 'CONFIG_PACKAGE_nikki=m' .config
grep -qF "option 'profile' 'file:vwrt-direct.yaml'" "$pkg/files/nikki.conf"
[ "$(wc -l < refreshed)" -eq 3 ]
[ ! -e "$data_pkg/geodata.mk" ]
[ ! -s "$GITHUB_OUTPUT" ]

# 配置刷新和后端源码错误仍须上报。
if FAIL_DEFCONFIG=1 OFFLINE=1 run_preload y y 2> warning; then exit 1; fi
mv "$pkg/Makefile" "$pkg/Makefile.old"
if run_preload y y 2> warning; then exit 1; fi
grep -Fq '未找到 OpenWrt-nikki' warning

while read -r device mode; do
    SOURCE_TYPE=libwrt bash "$scripts/export_config.sh" --config-dir "$scripts/../Config" \
        --device "$device" --fw fw4 --output "$work/exported" >/dev/null
    grep -Eq "^CONFIG_PACKAGE_nikki=$mode([[:space:]]|$)" exported
    grep -Eq "^CONFIG_PACKAGE_nikki-geodata=$mode([[:space:]]|$)" exported
done <<'EOF'
gl-mt6000-nowifi y
jd-ax6600-wifi y
jd-ax1800pro-wifi m
cmiot-ax18-nowifi m
EOF
echo 'test_diy_after_defconfig_nikki: ok'
