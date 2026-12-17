#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=install.sh
source ./install.sh
DIR=$(mktemp -d .tmp-check.XXXXXX)
trap 'rm -rf -- "$DIR"' EXIT
CFG=$DIR/config.json
GAI=$DIR/gai.conf
SYS=$DIR/sysctl.d/pepino.conf
BIN=sing-box
if [[ ${1:-} == --download ]]; then
    BIN=$DIR/bin/sing-box
    download_core
    mv "$BIN.new" "$BIN"
fi
if [[ $OSTYPE == msys* ]]; then
    jq() { command jq -b "$@"; }
fi
"$BIN" version
ss() { :; }
ip() { :; }
svc() { return 0; }
V4=192.0.2.8 V6=2001:db8::a

valid_ip 4 "$V4"
valid_ip 6 "$V6"
valid_ip 6 1:2:3:4:5:6:7:8
for bad in 1.1.1.999 08.1.1.0 1.2.3 0:0:0:0:0:0:0:0:0 'a::b::c' '2001:::a' '<html>' 'a/b' ''; do
    if valid_ip 4 "$bad" || valid_ip 6 "$bad"; then exit 1; fi
done
for bad in 0 01 65536 1a '-2' '1+1'; do if valid_port "$bad"; then exit 1; fi; done
valid_port 65535
for choice in 1 ''; do
    choose_host <<< "$choice"
    [[ $HOST == "$V4" ]]
done
choose_host <<< '2'
[[ $HOST == "$V6" ]]
choose_host <<< $'4\n6\n9\n1' 2> "$DIR/prompt"
[[ $(grep -c '无效编号' "$DIR/prompt") == 3 ]]
[[ $HOST == "$V4" ]]
choose_host <<< $'3\n\n3\nexample.org' 2> "$DIR/prompt"
[[ $HOST == example.org ]]
if grep -Fq IPv3 "$DIR/prompt"; then exit 1; fi
V6='' choose_host <<< $'2\n2001:db8::a'
[[ $HOST == "$V6" ]]
(
    ss() { echo 'tcp LISTEN 0 128 *:8700 *:*'; }
    choose_port SOCKS5 '8701 8702' <<< ''
    [[ $PORT == 8703 ]]
)
configure <<< $'\n2\n1\n\n11001\n11001\n11002\n11003\n11004\n11005\n11006'
mv "$DIR/next.json" "$CFG"
"$BIN" check -c "$CFG"
jq -e '[.inbounds[].listen_port]==[11001,11002,11003,11004,11005,11006]' "$CFG"
for mode in prefer_ipv4 prefer_ipv6 ipv4_only ipv6_only ''; do
    policy "$mode" < "$CFG" > "$DIR/test.json"
    "$BIN" check -c "$DIR/test.json"
    jq -e --arg s "$mode" '
        (.outbounds[0].domain_resolver.strategy // "")==$s and
        ([.route.rules[].ip_version] == (if $s=="ipv4_only" then [6] elif $s=="ipv6_only" then [4] else [] end))
    ' "$DIR/test.json"
    mv "$DIR/test.json" "$CFG"
done
set_host "$V6"
grep -Eq '^ss://2022-blake3-aes-128-gcm:.*%3D%3D@' "$DIR/nodes.txt"
[[ $(grep -Fc "@[$V6]:" "$DIR/nodes.txt") == 6 ]]
[[ $(cut -d '#' -f2 "$DIR/nodes.txt") == $'ss\nhy2\ntuic\nreality\nanytls\nsocks5' ]]
grep -Eq '^socks5://pepino:[a-f0-9]{32}@\[2001:db8::a\]:11006#socks5$' "$DIR/nodes.txt"
rename_nodes <<< '香港 01#A'
[[ $(grep -Fc -- '-%E9%A6%99%E6%B8%AF%2001%23A' "$DIR/nodes.txt") == 6 ]]
cp "$DIR/nodes.txt" "$DIR/original"
COLUMNS=80 show_links > "$DIR/links"
[[ $(grep -Exc '^[*]{20}$' "$DIR/links") == 2 ]]
grep -E '^[a-z0-9]+://' "$DIR/links" | cmp - "$DIR/original"
cmp "$DIR/nodes.txt" "$DIR/original"
base64 -d < "$DIR/sub.txt" | cmp - "$DIR/nodes.txt"
set_host "$V4"
[[ $(grep -Fc "@$V4:" "$DIR/nodes.txt") == 6 ]]
make_relay
bash -n "$DIR/relay.sh"
awk '/^PEPINO_RELAY=/{sub(/^PEPINO_RELAY=/,"",$1);print $1}' "$DIR/relay.sh" | base64 -d > "$DIR/relay.json"
configure <<< $'\n22222'
"$BIN" check -c "$DIR/next.json"
jq -e '.route.final=="relay" and .outbounds[0].server_port==11001' "$DIR/next.json"
rm "$DIR/relay.json"

restart_checked() { return 0; }
policy ipv4_only < "$CFG" > "$DIR/next.json"
apply_config
toggle_socks <<< y > /dev/null
jq -e '(.inbounds|length)==5 and .route.rules[0].inbound==[.inbounds[].tag]' "$CFG"
toggle_socks <<< $'y\n11006' > /dev/null
jq -e '(.inbounds|length)==6 and .route.rules[0].inbound==[.inbounds[].tag]' "$CFG"
policy '' < "$CFG" > "$DIR/next.json"
apply_config
ip() { echo '2: eth0 inet 192.0.2.21/24 scope global eth0'; }
bind_source 4 192.0.2.21
jq -e '.outbounds[0].inet4_bind_address=="192.0.2.21"' "$CFG"
policy prefer_ipv4 < "$CFG" > "$DIR/next.json"
apply_config
COLUMNS=80 dashboard > "$DIR/status"
grep -Eq '代理出口 +IPv4 优先 +192.0.2.21' "$DIR/status"
(
    # 模拟首选 IPv4 不可用，面板应按实际连接显示 IPv6，并允许连续检测。
    probe_connection() {
        [[ $2 == 443 ]] || return 1
        case $1 in
            dual.test) echo '2001:db8::1 2001:db8::2' ;;
            v4.test) echo '192.0.2.21 192.0.2.22' ;;
            *) return 1 ;;
        esac
    }
    menu <<< $'8\nhttps://dual.test/\nfail.test\nDUAL.test\nv4.test\n\n0' > "$DIR/menu"
    grep -Fq '请输入完整域名' "$DIR/menu"
    grep -Eq '出口策略 +IPv4 优先' "$DIR/menu"
    grep -Eq '实际连接 +IPv6' "$DIR/menu"
    grep -Eq '本机源 IP +2001:db8::1' "$DIR/menu"
    grep -Eq '目标 IP +2001:db8::2' "$DIR/menu"
    grep -Eq '实际连接 +IPv4' "$DIR/menu"
    grep -Eq '目标 IP +192.0.2.22' "$DIR/menu"
    [[ $(grep -c '管理菜单' "$DIR/menu") == 2 ]]
    strategy_info() { echo relay; }
    probe_menu </dev/null > "$DIR/menu"
    grep -Fq '请在最终出口机上检测' "$DIR/menu"
)
if bind_source 4 192.0.2.50; then exit 1; fi
bind_source 4 ''
jq -e '.outbounds[0].inet4_bind_address==null' "$CFG"
change_port <<< $'1\n34567'
grep -Fq "@$V4:34567" "$DIR/nodes.txt"
grep -q '#ss-%E9%A6%99%E6%B8%AF%2001%23A$' "$DIR/nodes.txt"
cp "$CFG" "$DIR/before"
restart_checked() { cmp -s "$CFG" "$DIR/before"; }
policy ipv6_only < "$CFG" > "$DIR/next.json"
if apply_config; then exit 1; fi
cmp "$CFG" "$DIR/before"
echo '模拟服务启动失败，已验证回退。'

echo '# keep me' > "$GAI"
(
    getconf() { return 0; }
    for choice in 4 6; do
        if system_menu <<< "$choice"; then exit 1; fi
        if source_menu <<< "$choice"; then exit 1; fi
    done
)
[[ $(<"$GAI") == '# keep me' ]]
set_system 6
[[ $(system_family) == 6 ]]
set_system 4
[[ $(system_family) == 4 && $(grep -c 'pepino-fq begin' "$GAI") == 1 ]]
set_system 0
[[ $(<"$GAI") == '# keep me' ]]
echo 'precedence ::/0 37' >> "$GAI"
if set_system 4; then exit 1; fi
grep -Fxq 'precedence ::/0 37' "$GAI"

modprobe() { :; }
mock_queue=fq_codel; mock_cc=cubic
sysctl() {
    case $* in
        "-n $QDISC") echo "$mock_queue" ;;
        "-n $CC") echo "$mock_cc" ;;
        '-n net.ipv4.tcp_available_congestion_control') echo 'reno cubic bbr' ;;
        "-q -w $QDISC="*) mock_queue=${3#*=} ;;
        "-q -w $CC="*) mock_cc=${3#*=} ;;
        *) return 1 ;;
    esac
}
enable_bbr
enable_bbr
[[ $mock_queue == fq && $mock_cc == bbr && -s $SYS ]]
restore_bbr
[[ $mock_queue == fq_codel && $mock_cc == cubic && ! -e $SYS ]]
(
    # 用本地替身验证 URL、交互输入和执行完成后退出菜单的行为。
    curl() {
        while [[ $1 != -o ]]; do shift; done
        printf '%s\n' "$3" > "$DIR/url"
        printf '%s\n' 'read -r value' 'echo "mock-$value"' > "$2"
    }
    for choice in 1 2 3 4 5 6; do
        menu <<< $'10\n'"$choice"$'\ninput\n0' > "$DIR/menu"
        grep -Fxq 'mock-input' "$DIR/menu"
        [[ $(grep -c '管理菜单' "$DIR/menu") == 1 ]]
        case $choice in
            1) grep -Fxq 'https://run.NodeQuality.com' "$DIR/url" ;;
            2) grep -Fxq 'https://raw.githubusercontent.com/ibsgss/TcpQuality/main/runTcpQuality.sh' "$DIR/url" ;;
            3) grep -Fxq 'https://gitlab.com/spiritysdx/za/-/raw/main/ecs.sh' "$DIR/url" ;;
            4) grep -Fxq 'https://raw.githubusercontent.com/Kylin010/tcpfit/main/tcpfit.sh' "$DIR/url" ;;
            5) grep -Fxq 'https://www.moerats.com/usr/shell/swap.sh' "$DIR/url" ;;
            6) grep -Fxq 'https://kejilion.pro/kejilion.sh' "$DIR/url" ;;
        esac
    done
    menu <<< $'10\n0\n0' > "$DIR/menu"
    [[ $(grep -c '管理菜单' "$DIR/menu") == 2 ]]
    curl() { return 22; }
    if run_common_script 1; then exit 1; fi
    if compgen -G "$DIR/test.??????" >/dev/null; then exit 1; fi
)
policy prefer_ipv6 < "$CFG" > "$DIR/test.json"
mv "$DIR/test.json" "$CFG"
COLUMNS=80 dashboard > "$DIR/status"
grep -q '34567' "$DIR/status"
grep -q 'cubic' "$DIR/status"
grep -q '● 运行中' "$DIR/status"
grep -Eq "代理出口 +IPv6 优先 +$V6" "$DIR/status"
grep -Eq 'SOCKS5 +11006 +TCP/UDP' "$DIR/status"
if grep -q $'\033' "$DIR/status"; then exit 1; fi
[[ $(grep -E '^  IPv' "$DIR/status" | head -1) == *"$V6"* ]]
(
    svc() { return 1; }
    V6=2001:db8:2000:18b::a92c:dcd9
    COLUMNS=40 dashboard > "$DIR/narrow"
    grep -q '● 已停止' "$DIR/narrow"
    grep -Fxq "  $V6" "$DIR/narrow"
)
python3 - "$DIR/status" "$DIR/narrow" <<'PY'
import re, sys, unicodedata
from pathlib import Path

def width(text):
    return sum(2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in text)

for path, limit in zip(sys.argv[1:], [80, 40]):
    lines = Path(path).read_text(encoding="utf-8").splitlines()
    rows = [re.match(r"^  (.+?) +([0-9]{5}) +(TCP/UDP|TCP|UDP)$", line) for line in lines]
    positions = [(m.start(2), m.start(3)) for m in rows if m]
    assert len(positions) == 6 and len(set(positions)) == 1
    # 标题两侧固定各 20 个星号，其他内容按终端宽度排版。
    titles = [line for line in lines if line.startswith("*")]
    assert titles and all(re.fullmatch(r"\*{20} .+ \*{20}", line) for line in titles)
    assert max(width(line) for line in lines if line not in titles) <= limit
    for line in lines:
        m = re.match(r"^  (代理出口|服务器偏好|IPv[46]|订阅地址|HTTP 订阅|TCP 拥塞算法|默认队列) +(?=\S)", line)
        if m:
            assert width(m.group()) == 16, line
PY
subscription_server
python3 -m py_compile "$DIR/serve.py"
if [[ ${1:-} == --download ]]; then
    # 只在独立网络命名空间中启动服务，不对外开放任何端口。
    sudo unshare --net bash tests/loopback.sh "$DIR" "$BIN"
fi
echo '检查通过。'
