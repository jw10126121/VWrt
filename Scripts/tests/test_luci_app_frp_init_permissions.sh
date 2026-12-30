#!/bin/bash

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")/.." && pwd)
TARGET_SCRIPT="$SCRIPT_DIR/Packages.sh"

extract_function() {
	local fn="$1"

	awk -v name="$fn" '
		$0 ~ "^" name "\\(\\) \\{" { printing=1 }
		printing { print }
		printing && /^}/ { exit }
	' "$TARGET_SCRIPT"
}

grep -q '^ensure_luci_app_frp_init_permissions() {' "$TARGET_SCRIPT"

# 先引入 FRP 包，再为启动脚本补齐权限。
extract_function apply_common_package_overrides | awk '
    $1 == "update_package_list" && /luci-app-frpc/ && /luci-app-frps/ { imported=NR }
    $1 == "ensure_luci_app_frp_init_permissions" { fixed=NR }
    END { exit !(imported && fixed > imported) }
' || { echo "apply_common_package_overrides 应在引入 FRP 包后修补启动脚本权限" >&2; exit 1; }

TMPDIR=$(mktemp -d)
cleanup() {
	rm -rf "$TMPDIR"
}
trap cleanup EXIT

FUNCTIONS_FILE="$TMPDIR/functions.sh"
extract_function "ensure_luci_app_frp_init_permissions" > "$FUNCTIONS_FILE"

TEST_REPO="$TMPDIR/package"
mkdir -p "$TEST_REPO/luci-app-frpc/root/etc/init.d" "$TEST_REPO/luci-app-frps/root/etc/init.d"

cat > "$TEST_REPO/luci-app-frpc/root/etc/init.d/frpc" <<'EOF'
#!/bin/sh /etc/rc.common
exit 0
EOF

cat > "$TEST_REPO/luci-app-frps/root/etc/init.d/frps" <<'EOF'
#!/bin/sh /etc/rc.common
exit 0
EOF

chmod 0644 "$TEST_REPO/luci-app-frpc/root/etc/init.d/frpc" "$TEST_REPO/luci-app-frps/root/etc/init.d/frps"

(
	cd "$TEST_REPO"
	# shellcheck disable=SC1090
	. "$FUNCTIONS_FILE"
	ensure_luci_app_frp_init_permissions
)

test -x "$TEST_REPO/luci-app-frpc/root/etc/init.d/frpc"
test -x "$TEST_REPO/luci-app-frps/root/etc/init.d/frps"

check_modes() {
    local app file mode
    for app in frpc frps; do
        file="$TEST_REPO/luci-app-$app/root/etc/init.d/$app"
        mode=$(stat -c '%a' "$file" 2>/dev/null || stat -f '%A' "$file")
        [ "$mode" = 755 ] || { echo "$file 权限应为 755，实际为 $mode" >&2; exit 1; }
    done
}
check_modes

cp "$TEST_REPO/luci-app-frpc/root/etc/init.d/frpc" "$TMPDIR/frpc.once"
cp "$TEST_REPO/luci-app-frps/root/etc/init.d/frps" "$TMPDIR/frps.once"

(
	cd "$TEST_REPO"
	# shellcheck disable=SC1090
	. "$FUNCTIONS_FILE"
	ensure_luci_app_frp_init_permissions
)

check_modes
cmp -s "$TEST_REPO/luci-app-frpc/root/etc/init.d/frpc" "$TMPDIR/frpc.once"
cmp -s "$TEST_REPO/luci-app-frps/root/etc/init.d/frps" "$TMPDIR/frps.once"

echo "test_luci_app_frp_init_permissions: ok"
