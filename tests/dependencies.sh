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

# 在刚补装 jq 的同一容器内使用默认选项生成六协议配置和订阅。
DIR=$(mktemp -d)
CFG=$DIR/config.json
BIN=$DIR/bin/sing-box
download_core
mv "$BIN.new" "$BIN"
V4=192.0.2.1
V6=2001:db8::1
ask_node_name <<< '11'
printf '%s\n' "$REPLY" > "$DIR/node_name"
choose_host <<< ''
configure <<< $'\n\n\n\n\n\n\n\n\n'
mv "$DIR/next.json" "$CFG"
"$BIN" check -c "$CFG"
jq -e '([.inbounds[].listen_port]==[8700,8701,8702,8703,8704,8705]) and
    ([.inbounds[] | select(.tls.reality.enabled) | .tls.server_name] ==
     ["addons.mozilla.org", "addons.mozilla.org"])' "$CFG"
set_host "$HOST"
[[ $(grep -c -- '-11$' "$DIR/nodes.txt") == 6 ]]
echo "精简 Debian 补装 $(jq --version) 后，默认六协议、Reality 和订阅检查通过。"

# 已装齐时不应再调用包管理器。模拟 jq 损坏时只报告 jq。
packages() { return 1; }
dependencies
jq() { return 127; }
[[ $(missing_packages) == jq ]]
if dependencies; then exit 1; fi
