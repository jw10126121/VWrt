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
    printf '%040d\trefs/heads/release\n' 1
else
    exec "$REAL_GIT" "$@"
fi
EOF
cat > bin/curl <<'EOF'
#!/bin/bash
set -eu
while [[ "$1" != https://* ]]; do shift; done
[[ "$1" = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$(printf '%040d' 1)/"* ]] || exit 1
name=${1##*/}
echo "$name" >> downloads
case "$name" in
    *.sha256sum) printf '%s' "${name%.sha256sum}" | sha256sum ;;
    *)
        [ "$2" = -o ]
        printf '%s' "$name" > "$3"
        if [ "${CORRUPT:-}" = "$name" ]; then echo bad >> "$3"; fi
        ;;
esac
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
touch "$data_pkg/files/ASN.mmdb"
run_preload y m
run_preload y y
[ "$(wc -l < requests)" -eq 3 ]
if grep -qi 'asn' downloads; then
    echo 'Nikki should not download ASN data' >&2
    exit 1
fi
grep -qF "option 'enabled' '0'" "$pkg/files/nikki.conf"
make -s -C "$pkg" install INSTALL_DIR='mkdir -p' INSTALL_DATA='install -m0644' CP='cp -fpR'
root="$pkg/root/etc/nikki"
grep -qF 'MATCH,DIRECT' "$root/profiles/vwrt-direct.yaml"
[ -z "$(find "$root/run" -type f -print)" ]

# 直接执行独立配方中的 install，确保数据库只归数据包所有。
touch rules.mk
cat > package.mk <<'EOF'
define BuildPackage
$(eval PKGARCH:=test-arch)
$(eval $(Package/$(1)))
install:
	test "$(PKGARCH)" = all
	test "$(DEPENDS)" = nikki
	$$(call Package/$(1)/install,$$(CURDIR)/root)
endef
EOF
make -s -C "$data_pkg" install TOPDIR="$work" INCLUDE_DIR="$work" INSTALL_DIR='mkdir -p' INSTALL_DATA='install -m0644'
root="$data_pkg/root/etc/nikki"
[ "$(find "$data_pkg/root" -type f | wc -l)" -eq 3 ]
[ "$(cat "$root/run/GeoSite.dat")" = geosite.dat ]
[ "$(cat "$root/run/GeoIP.dat")" = geoip.dat ]
[ "$(cat "$root/run/geoip.metadb")" = geoip.metadb ]
[ ! -e "$root/run/ASN.mmdb" ]
[ ! -e "$root/run/ui" ]

echo previous > "$data_pkg/files/GeoSite.dat"
if CORRUPT=geoip.dat run_preload m m; then
    echo 'Nikki should reject corrupted geodata' >&2
    exit 1
fi
grep -qx previous "$data_pkg/files/GeoSite.dat"
[ -z "$(find "$data_pkg" -name '.preload.*' -print)" ]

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
