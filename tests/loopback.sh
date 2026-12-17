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
echo 'Linux 服务运行中，IPv4 / IPv6 均通过订阅内容与无效路径检查。'
