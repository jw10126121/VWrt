#!/bin/bash
set -euo pipefail

scripts=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
pkg=package/OpenWrt-nikki/nikki
mkdir -p bin "$pkg/files"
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
    echo "CONFIG_PACKAGE_nikki=$1" > .config
    bash "$scripts/diy_after_defconfig.sh"
}

run_preload n
[ ! -e requests ]
run_preload m
touch "$pkg/files/vwrt-run/ASN.mmdb"
run_preload y
[ "$(wc -l < requests)" -eq 2 ]
if grep -qi 'asn' downloads; then
    echo 'Nikki should not download ASN data' >&2
    exit 1
fi
grep -qF "option 'enabled' '0'" "$pkg/files/nikki.conf"
grep -qF "option 'profile' 'file:vwrt-direct.yaml'" "$pkg/files/nikki.conf"
make -s -C "$pkg" install INSTALL_DIR='mkdir -p' INSTALL_DATA='install -m0644' CP='cp -fpR'
root="$pkg/root/etc/nikki"
grep -qF 'MATCH,DIRECT' "$root/profiles/vwrt-direct.yaml"
[ "$(cat "$root/run/GeoSite.dat")" = geosite.dat ]
[ "$(cat "$root/run/GeoIP.dat")" = geoip.dat ]
[ "$(cat "$root/run/geoip.metadb")" = geoip.metadb ]
[ ! -e "$root/run/ASN.mmdb" ]
[ ! -e "$root/run/ui" ]

echo previous > "$pkg/files/vwrt-run/GeoSite.dat"
if CORRUPT=geoip.dat run_preload m; then
    echo 'Nikki should reject corrupted geodata' >&2
    exit 1
fi
grep -qx previous "$pkg/files/vwrt-run/GeoSite.dat"
[ -z "$(find "$pkg/files" -name '.preload.*' -print)" ]
echo 'test_diy_after_defconfig_nikki: ok'
