#!/usr/bin/env bash
# 在一次性 Debian 容器内测试，初始镜像已有 tar 等命令，但缺少 jq。
set -euo pipefail
source ./install.sh
command -v tar >/dev/null
if command -v jq >/dev/null; then exit 1; fi
grep -Fxq jq < <(missing_packages)

# 包管理器报告成功、实际仍缺少工具时必须终止。
(
    packages() { return 0; }
    if dependencies; then exit 1; fi
)

dependencies
jq -ne 'true'
[[ -z $(missing_packages) ]]

# 已装齐时不应再调用包管理器。模拟 jq 损坏时只报告 jq。
packages() { return 1; }
dependencies
jq() { return 127; }
[[ $(missing_packages) == jq ]]
if dependencies; then exit 1; fi
