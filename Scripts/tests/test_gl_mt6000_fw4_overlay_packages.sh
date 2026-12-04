#!/bin/bash

# 仅指定机型的 iwrt FW4 配置默认选中 mwan3 LuCI。

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")/.." && pwd)
EXPORT_SCRIPT="$SCRIPT_DIR/export_config.sh"

TMPDIR=$(mktemp -d)
cleanup() {
	rm -rf "$TMPDIR"
}
trap cleanup EXIT

CONFIG_OUT="$TMPDIR/config.txt"

while read -r source_type device firewall expected; do
	SOURCE_TYPE="$source_type" bash "$EXPORT_SCRIPT" \
		--config-dir "$SCRIPT_DIR/../Config" \
		--device "$device" \
		--fw "$firewall" \
		--output "$CONFIG_OUT" >/dev/null

	selected=no
	if grep -Fxq 'CONFIG_PACKAGE_luci-app-mwan3=y' "$CONFIG_OUT"; then
		selected=yes
	fi
	if [ "$selected" != "$expected" ]; then
		echo "$source_type $device $firewall: expected mwan3 selection $expected, got $selected" >&2
		exit 1
	fi
	grep -Eq '^CONFIG_PACKAGE_luci-app-sqm=y([[:space:]]|$)' "$CONFIG_OUT"
	if grep -q '^CONFIG_PACKAGE_luci-app-mwan3helper=' "$CONFIG_OUT"; then
		echo "$device $firewall should not include luci-app-mwan3helper" >&2
		exit 1
	fi
done <<'EOF'
vikingyfy gl-mt6000-wifi fw4 yes
vikingyfy gl-mt6000-nowifi fw4 yes
libwrt jd-ax6600-wifi fw4 yes
libwrt jd-ax6600-nowifi fw4 yes
libwrt cmiot-ax18-wifi fw4 no
libwrt jd-ax1800pro-wifi fw4 no
lean gl-mt6000-wifi fw3 no
lean jd-ax6600-wifi fw3 no
EOF

echo "test_mt6000_fw4_overlay_packages: ok"
