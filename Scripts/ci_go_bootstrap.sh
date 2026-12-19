#!/bin/bash
# 在导出 seed 后，只修改本次 CI 的 .config。保留 OpenWrt 对 host Go 的编译和安装。
set -euo pipefail

root=${GO_BOOTSTRAP_ROOT:-}
if [[ -z "$root" || ! -x "$root/bin/go" || ! -d "$root/src" || ! -d "$root/pkg" ]] ||
   ! GOTOOLCHAIN=local "$root/bin/go" version; then
    echo '::warning::外部 Go 不可用，沿用源码的引导配置'
    exit 0
fi

if ! grep -Fxq 'CONFIG_GOLANG_BUILD_BOOTSTRAP=y' .config ||
   ! grep -Fxq 'CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT=""' .config; then
    echo '【Lin】未使用默认 Go 引导配置，跳过加速'
    exit 0
fi

perl -pi -e '
    s/^CONFIG_GOLANG_BUILD_BOOTSTRAP=y$/# CONFIG_GOLANG_BUILD_BOOTSTRAP is not set/;
    s/^CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT=""$/CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT="$ENV{GO_BOOTSTRAP_ROOT}"/;
' .config
make defconfig > /dev/null
grep -Fxq '# CONFIG_GOLANG_BUILD_BOOTSTRAP is not set' .config
grep -Fxq "CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT=\"$root\"" .config
echo "【Lin】使用 $root 引导编译 host Go，跳过多阶段 bootstrap"
