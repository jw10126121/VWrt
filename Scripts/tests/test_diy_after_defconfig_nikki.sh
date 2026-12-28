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
if [ "${CORRUPT:-}" = "$name" ]; then
    echo invalid
elif [ "${REV:-1}" = 4 ] && [ "$name" = geoip.dat.sha256sum ]; then
    printf '%s' 'geoip.dat-v4' | sha256sum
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

run_preload() {
    printf 'CONFIG_PACKAGE_nikki=%s\nCONFIG_PACKAGE_nikki-geodata=%s\n' "$1" "$2" > .config
    bash "$scripts/diy_after_defconfig.sh"
}

run_preload n n
run_preload y n
[ ! -e requests ]
grep -qF "option 'profile' 'file:vwrt-direct.yaml'" "$pkg/files/nikki.conf"
run_preload m m
grep -Fxq "GEODATA_REV:=$(printf '%040d' 1)" "$data_pkg/geodata.mk"
run_preload y m
REV=2 run_preload y y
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

# 用本地数据模拟 OpenWrt Download，检查固定 URL、校验值和 dl 缓存。
touch rules.mk
cat > package.mk <<'EOF'
DL_DIR:=$(TOPDIR)/dl
define Download
$(eval $(Download/$(1)))
download: $(DL_DIR)/$(FILE)
$(DL_DIR)/$(FILE):
	mkdir -p $(DL_DIR)
	test "$(URL)" = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$(GEODATA_REV)"
	printf '%s' '$(URL_FILE)$(if $(filter geoip.dat,$(URL_FILE)),$(GEOIP_SUFFIX))' > $$@
	printf '%s  %s\n' '$(HASH)' '$$@' | sha256sum -c -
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
if REV=3 CORRUPT=geoip.dat.sha256sum run_preload m m; then
    echo 'Nikki should reject invalid checksums' >&2
    exit 1
fi
cmp previous.mk "$data_pkg/geodata.mk"
[ -z "$(find "$data_pkg" -name '.geodata.*' -print)" ]

# 下一次构建只更新 GeoIP.dat 时，其他两份应复用原生缓存。
REV=4 run_preload y y
run_make download GEOIP_SUFFIX=-v4
[ "$(wc -l < fetched)" -eq 4 ]
run_make install
[ "$(cat "$root/run/GeoIP.dat")" = geoip.dat-v4 ]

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
