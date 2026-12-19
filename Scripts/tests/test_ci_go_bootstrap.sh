#!/bin/bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
script="$repo/Scripts/ci_go_bootstrap.sh"
workflow="$repo/.github/workflows/CORE-ALL.yml"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

awk '/diffconfig.sh > seed.config/ { seed = NR }
     /uses: actions\/setup-go@/ { setup = NR }
     /ci_go_bootstrap.sh/ { configure = NR }
     /- name: Compute Cache Keys/ { cache = NR }
     END { exit !(seed && seed < setup && setup < configure && configure < cache) }' "$workflow"
grep -Fq "steps.setup_go.outcome == 'success'" "$workflow"
grep -Fq 'steps.setup_go.outputs.GOROOT' "$workflow"

cat > defaults <<'EOF'
CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT=""
CONFIG_GOLANG_BUILD_BOOTSTRAP=y
CONFIG_PACKAGE_node=y
EOF
cp defaults .config
cp defaults seed.config
export GO_BOOTSTRAP_ROOT="$tmp/hostgo"
bash "$script"
cmp defaults .config

mkdir -p hostgo/{bin,src,pkg}
cat > hostgo/bin/go <<'EOF'
#!/bin/bash
[[ "$GOTOOLCHAIN" == local && "$1" == version ]]
EOF
chmod +x hostgo/bin/go
printf 'defconfig:\n\t@touch defconfig-called\n' > Makefile
sed 's|=""|="/custom/go"|' defaults > custom
cp custom .config
bash "$script"
cmp custom .config
test ! -e defconfig-called

cp defaults .config
bash "$script"
test -e defconfig-called
grep -Fxq "CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT=\"$GO_BOOTSTRAP_ROOT\"" .config
grep -Fxq '# CONFIG_GOLANG_BUILD_BOOTSTRAP is not set' .config
grep -Fxq 'CONFIG_PACKAGE_node=y' .config
cmp defaults seed.config
echo 'test_ci_go_bootstrap: ok'
