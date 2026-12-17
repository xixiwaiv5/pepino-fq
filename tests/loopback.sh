#!/usr/bin/env bash
set -euo pipefail
dir=$1
bin=$2
[[ $(readlink /proc/self/ns/net) != "$(readlink /proc/1/ns/net)" ]]
ip link set lo up
echo 50001 > "$dir/sub.port"
openssl rand -hex 24 > "$dir/token"
"$bin" run -c "$dir/config.json" &
core=$!
python3 -I -B "$dir/serve.py" &
web=$!
trap 'kill "$core" "$web" 2>/dev/null || true' EXIT
sleep 2
kill -0 "$core" "$web"
for addr in 127.0.0.1 '[::1]'; do
    url="http://$addr:50001"
    curl --noproxy '*' -fsS "$url/$(<"$dir/token")" | cmp - "$dir/sub.txt"
    [[ $(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' "$url/wrong") == 404 ]]
done
grep -q ':34567 ' < <(ss -lnt)
grep -q ':11002 ' < <(ss -lnu)
password=$(jq -r '.inbounds[] | select(.type=="socks") | .users[0].password' "$dir/config.json")
via_socks() {
    curl -fsS --max-time 4 --noproxy '' --socks5 127.0.0.1:11006 "$@" "http://127.0.0.1:50001/$(<"$dir/token")"
}
via_socks --proxy-user "pepino:$password" | cmp - "$dir/sub.txt"
if via_socks --proxy-user 'pepino:wrong' &>/dev/null || via_socks &>/dev/null; then exit 1; fi
echo 'SOCKS5 正确凭据连接成功，错误密码及匿名访问被拒绝。'
echo 'Linux 服务运行中，IPv4 / IPv6 均通过订阅内容与无效路径检查。'
kill "$core"
wait "$core" || true

# 在同一端口分别启动 IPv4 和 IPv6 回显服务。用双栈测试域名核实实际连接。
python3 - <<'PY' &
from http.server import BaseHTTPRequestHandler, HTTPServer
import socket, threading

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(self.server.server_address[0].encode())

v4 = HTTPServer(("127.0.0.1", 50003), Handler)
threading.Thread(target=v4.serve_forever, daemon=True).start()
HTTPServer.address_family = socket.AF_INET6
HTTPServer(("::1", 50003), Handler).serve_forever()
PY
target=$!
trap 'kill "$target" "$web" "$core" 2>/dev/null || true' EXIT
source ./install.sh
jq '.dns.servers=[{type:"hosts",tag:"local",predefined:{"dual.test":["127.0.0.1","::1"]}}] |
    .inbounds=[{type:"http",tag:"test",listen:"127.0.0.1",listen_port:50002}]' "$dir/config.json" > "$dir/dual.json"
via_proxy() {
    curl -fsS --max-time 4 --noproxy '' -x http://127.0.0.1:50002 "http://$1:50003/"
}
for mode in prefer_ipv4 prefer_ipv6 ipv4_only ipv6_only; do
    policy "$mode" < "$dir/dual.json" > "$dir/probe.json"
    "$bin" run -c "$dir/probe.json" &
    core=$!
    sleep 1
    actual=$(via_proxy dual.test)
    echo "$mode -> $actual"
    if [[ $mode == *4* ]]; then
        [[ $actual == 127.0.0.1 ]]
    else
        [[ $actual == ::1 ]]
    fi
    if [[ $mode == ipv4_only ]] && via_proxy '[::1]' 2>/dev/null; then exit 1; fi
    if [[ $mode == ipv6_only ]] && via_proxy 127.0.0.1 2>/dev/null; then exit 1; fi
    # 主服务保持运行，检测进程应独立拨号并报告真实的两端地址。
    pair=$(DIR=$dir CFG=$dir/probe.json BIN=$bin probe_connection dual.test 50003)
    [[ $pair == "$actual $actual" ]]
    if compgen -G "$dir/probe.??????" >/dev/null; then exit 1; fi
    kill -0 "$core"
    kill "$core"
    wait "$core" || true
done
jq '.outbounds[0].inet4_bind_address="127.0.0.2"' "$dir/dual.json" | policy ipv4_only > "$dir/bound.json"
pair=$(DIR=$dir CFG=$dir/bound.json BIN=$bin probe_connection dual.test 50003)
[[ $pair == '127.0.0.2 127.0.0.1' ]]
