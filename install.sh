#!/usr/bin/env bash
# pepino-fq · https://github.com/xixiwaiv5/pepino-fq
set -euo pipefail
umask 077

DIR=/etc/pepino-fq
CFG=$DIR/config.json
BIN=/usr/local/lib/pepino-fq/sing-box
CLI=/usr/local/bin/pepino-fq
GAI=/etc/gai.conf
SYS=/etc/sysctl.d/99-zz-pepino-fq.conf
CC=net.ipv4.tcp_congestion_control
QDISC=net.core.default_qdisc
SERVICE=pepino-fq
SUB=pepino-fq-sub
SCRIPT_VERSION=0.4.5
VERSION=1.14.9
FIRST_PORT=8700
V4='' V6=''
names=('' Shadowsocks Hysteria2 TUIC 'VLESS Reality' 'AnyTLS Reality' SOCKS5)
types=('' shadowsocks hysteria2 tuic vless anytls socks)

fail() { printf '错误 · %s\n' "$*" >&2; return 1; }
ask() { printf '%s' "$1" >&2; IFS= read -r REPLY; }
ask_default() {
    printf '\n%s  [默认 %s]\n' "$1" "$2" >&2
    ask "请输入$3（回车使用默认值）> " || return 1
    REPLY=${REPLY:-$2}
}
ask_choice() {
    local title=$1 prompt=$2
    shift 2
    printf '\n%s\n' "$title" >&2
    printf '%s\n' "$@" >&2
    ask "$prompt "
}
confirm() { ask_choice "$1" '请选择 [N]' 'y) 是' 'n) 否' && [[ $REPLY == [yY] ]]; }

packages() {
    if command -v apk >/dev/null; then
        apk add --no-cache "$@"
    elif command -v apt-get >/dev/null; then
        apt-get update || return 1
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"
    elif command -v dnf >/dev/null; then
        dnf install -y "$@"
    else
        fail "需要 apk、apt-get 或 dnf。"
    fi
}

missing_packages() {
    local tool ip_pkg=iproute2 proc_pkg=procps-ng
    if command -v apt-get >/dev/null; then proc_pkg=procps
    elif command -v dnf >/dev/null; then ip_pkg=iproute; fi

    for tool in curl openssl tar gzip; do
        command -v "$tool" >/dev/null || echo "$tool"
    done
    jq -ne 'true' >/dev/null 2>&1 || echo jq
    if ! command -v ip >/dev/null || ! command -v ss >/dev/null; then
        echo "$ip_pkg"
    fi
    if ! command -v sysctl >/dev/null; then echo "$proc_pkg"; fi
    if ! command -v sha256sum >/dev/null || ! command -v install >/dev/null ||
        ! command -v base64 >/dev/null; then
        echo coreutils
    fi
    if [[ ! -s /etc/ssl/certs/ca-certificates.crt && ! -s /etc/pki/tls/certs/ca-bundle.crt ]]; then
        echo ca-certificates
    fi
}

dependencies() {
    local -a missing
    mapfile -t missing < <(missing_packages)
    (( ${#missing[@]} )) || return 0
    echo "[INFO] 正在安装缺失的依赖：${missing[*]}"
    if ! packages "${missing[@]}"; then
        fail "依赖安装失败：${missing[*]}。请检查上方软件源报错后重试。"
        return 1
    fi
    hash -r
    mapfile -t missing < <(missing_packages)
    if (( ${#missing[@]} )); then
        fail "以下依赖仍不可用：${missing[*]}。请检查安装结果和 PATH。"
        return 1
    fi
}

download_core() (
    local arch hash file tmp machine
    machine=$(uname -m)
    # v1.14.9 的 amd64、arm64 默认包需要 glibc 加载器，Alpine 使用 musl。
    case $machine in
        x86_64)
            if [[ -f /etc/alpine-release || ! -x /lib64/ld-linux-x86-64.so.2 ]]; then
                arch=amd64-musl; hash=c2fb424dcdea87e0e17df60dfc87d42bed3e729c8b5ef01d3343c26ac3509f71
            else
                arch=amd64; hash=24cadd90f6907ea0c5786a7dd61a3bfc1aa6b6fd0c4455fcf8737b57f6018f33
            fi ;;
        aarch64|arm64)
            if [[ -f /etc/alpine-release || ! -x /lib/ld-linux-aarch64.so.1 ]]; then
                arch=arm64-musl; hash=798cc2578d0dc756e7f0326dad9c9ec50dcfe9257cbfcda3c2cb09899e66ed06
            else
                arch=arm64; hash=4b5430e10694163a03abe0781213a4e1d9120394c21b65edcd6337d1b3a0d505
            fi ;;
        armv7*) arch=armv7; hash=10c9e594182f92185281fd7c860d50541ccbff7c2b95bfb141e7c006ab8a3cba ;;
        armv6*) arch=armv6; hash=3328a6a92a3b9a35f94a39977b688561070958a7666cfb44c9b7be55767f486d ;;
        i?86) arch=386; hash=b398d04fd8a63041278f01994c86394a2daf5f66cdabfded2887ea25a01e74ad ;;
        riscv64) arch=riscv64; hash=57866ecbc89e555e373bed8cdac946c98f5b0cd5662a94a46fa62899535c31a1 ;;
        *) fail "当前 CPU 架构暂未支持"; return 1 ;;
    esac
    file=sing-box-$VERSION-linux-$arch
    tmp=$(mktemp -d "$DIR/core.XXXXXX") || return 1
    trap 'rm -rf -- "$tmp"' EXIT
    printf '下载 sing-box %s (%s) 并校验 SHA-256\n' "$VERSION" "$arch"
    curl -q -fLsS --retry 3 --proto '=https' --proto-redir '=https' \
        "https://github.com/SagerNet/sing-box/releases/download/v$VERSION/$file.tar.gz" -o "$tmp/core.tgz" || return 1
    printf '%s  %s\n' "$hash" "$tmp/core.tgz" | sha256sum -c - || return 1
    tar -xzf "$tmp/core.tgz" -C "$tmp" "$file/sing-box" || return 1
    rm -f "$tmp/core.tgz"
    mkdir -p "${BIN%/*}" || return 1
    install -m 755 "$tmp/$file/sing-box" "$BIN.new" || return 1
    if ! "$BIN.new" version >/dev/null; then
        rm -f "$BIN.new"
        fail "sing-box $VERSION ($arch) 无法在 $machine 上启动，请检查系统加载器和安装目录执行权限。"
        return 1
    fi
    echo "[INFO] sing-box 启动检查通过 · $arch"
)

# 只接受普通十进制 IPv4 和无作用域的 IPv6。拒绝外部查询返回的 HTML 等内容。
valid_ip() {
    local addr=$2 part rest
    local -a parts
    if [[ $1 == 4 ]]; then
        [[ $addr =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
        IFS=. read -ra parts <<< "$addr"
        for part in "${parts[@]}"; do
            [[ $part == 0 || $part != 0* ]] && ((10#$part < 256)) || return 1
        done
    else
        [[ $addr =~ ^[a-fA-F0-9:]+$ && $addr != *:::* ]] || return 1
        [[ $addr != :* || $addr == ::* ]] && [[ $addr != *: || $addr == *:: ]] || return 1
        rest=${addr/::/ }
        [[ $rest != *::* ]] || return 1
        rest=${addr//:/ }
        read -ra parts <<< "$rest"
        for part in "${parts[@]}"; do ((${#part} <= 4)) || return 1; done
        if [[ $addr == *::* ]]; then ((${#parts[@]} < 8)); else ((${#parts[@]} == 8)); fi
    fi
}

valid_domain() {
    local label
    local -a labels
    [[ $1 =~ ^[a-zA-Z0-9.-]+\.[a-zA-Z][a-zA-Z0-9-]*$ && $1 != *..* && ${#1} -le 253 ]] || return 1
    IFS=. read -ra labels <<< "$1"
    for label in "${labels[@]}"; do
        [[ $label != -* && $label != *- && ${#label} -le 63 ]] || return 1
    done
}

public_ip() {
    local url addr
    for url in https://api64.ipify.org https://icanhazip.com; do
        addr=$(curl --noproxy '*' "-$1" -fsS --max-time 4 --max-filesize 100 "$url" 2>/dev/null) || continue
        addr=${addr//$'\r'/}
        if valid_ip "$1" "$addr"; then echo "$addr"; return; fi
    done
    return 0
}

refresh_ips() {
    local tmp
    tmp=$(mktemp -d "$DIR/ip.XXXXXX")
    public_ip 4 > "$tmp/4" & local p4=$!
    public_ip 6 > "$tmp/6" & local p6=$!
    wait "$p4"; wait "$p6"
    V4=$(<"$tmp/4"); V6=$(<"$tmp/6")
    rm -rf -- "$tmp"
}

choose_host() {
    local choice family addr
    printf '公网 IPv4  %s\n公网 IPv6  %s\n' "${V4:-未探测到}" "${V6:-未探测到}" >&2
    while :; do
        ask_choice '订阅和节点地址' '请选择 [回车自动]' \
            '1) IPv4' \
            '2) IPv6' \
            '3) 手动输入 IP 或域名' || return 1
        choice=$REPLY
        if [[ -z $choice ]]; then
            if [[ $V4 ]]; then choice=1; elif [[ $V6 ]]; then choice=2; else choice=3; fi
        fi
        case $choice in
            1) family=4; addr=$V4 ;;
            2) family=6; addr=$V6 ;;
            3)
                ask '输入 IP 或域名，不含端口 [回车返回] ' || return 1
                [[ -n $REPLY ]] || continue
                addr=$REPLY ;;
            *) echo '无效编号，请输入 1、2、3，或按回车自动选择。' >&2; continue ;;
        esac
        if [[ ! $addr ]]; then
            ask "未探测到公网 IPv$family，请手动输入地址 [回车返回] " || return 1
            [[ -n $REPLY ]] || continue
            addr=$REPLY
        fi
        addr=${addr#\[}; addr=${addr%\]}
        if [[ $choice == 3 ]]; then
            if ! valid_domain "$addr" && ! valid_ip 4 "$addr" && ! valid_ip 6 "$addr"; then
                echo '地址无效，请输入 IP 或域名，不要包含协议和端口。' >&2
                continue
            fi
        elif ! valid_ip "$family" "$addr"; then
            echo "地址无效，请输入正确的 IPv$family 地址。" >&2
            continue
        fi
        HOST=$addr
        break
    done
}

choose_strategy() {
    echo '手机或电脑连上节点后，代理访问网站时优先用哪种 IP？'
    echo '这不会改变客户端连接节点用的订阅地址。'
    ask_choice '代理上网偏好' '请选择 [0]' \
        '1) IPv4 优先' \
        '2) IPv6 优先' \
        '3) 仅 IPv4' \
        '4) 仅 IPv6' \
        '0) 默认'
    case $REPLY in
        1) STRATEGY=prefer_ipv4 ;; 2) STRATEGY=prefer_ipv6 ;;
        3) STRATEGY=ipv4_only ;; 4) STRATEGY=ipv6_only ;;
        0|'') STRATEGY='' ;;
        *) fail "无效选择"; return 1 ;;
    esac
    if [[ $STRATEGY == *4* && ! $V4 || $STRATEGY == *6* && ! $V6 ]]; then
        confirm '未探测到所选地址族，代理可能无法联网。继续？' || return 1
    fi
}

# 显式 IP 目标不会经过 DNS，因此仅单栈模式还要拒绝另一族的字面地址。
policy() {
    jq --arg s "$1" '
        .outbounds |= map(if .tag == "direct" and .type == "direct" then
            .domain_resolver = ({server:"local"} + (if $s=="" then {} else {strategy:$s} end))
            else . end) |
        [.inbounds[].tag] as $tags |
        .route.rules = (
            (if $s=="ipv4_only" then [{inbound:$tags,ip_version:6,action:"reject"}]
             elif $s=="ipv6_only" then [{inbound:$tags,ip_version:4,action:"reject"}]
             else [] end) +
            [.route.rules[]? | select((.action=="reject" and .inbound==$tags and has("ip_version") and length==3) | not)]
        )'
}

valid_port() { [[ $1 =~ ^[1-9][0-9]{0,4}$ ]] && (( $1 <= 65535 )); }

choose_port() {
    local label=$1 taken=$2 busy suggested=$FIRST_PORT
    busy=$(ss -H -lntu | awk '{sub(/^.*:/,"",$5);print $5}' | tr '\n' ' ')
    while [[ " $taken $busy " == *" $suggested "* ]]; do
        (( ++suggested <= 65535 )) || { fail '没有可用的默认端口。'; return 1; }
    done
    while :; do
        ask_default "$label 端口" "$suggested" '端口号' || return 1
        PORT=$REPLY
        if valid_port "$PORT" && [[ " $taken $busy " != *" $PORT "* ]]; then return; fi
        echo '端口无效或已占用，请重新选择。' >&2
    done
}

make_tls() {
    local result
    if ! result=$(openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -sha256 -nodes -days 1825 \
        -subj '/CN=www.bing.com' -addext 'subjectAltName=DNS:www.bing.com' \
        -keyout "$DIR/key.pem" -out "$DIR/cert.pem" 2>&1); then
        fail "生成证书失败：$result"
    fi
}

make_reality() {
    local keys private pub
    keys=$("$BIN" generate reality-keypair)
    private=$(awk '/^PrivateKey:/{print $2}' <<< "$keys")
    pub=$(awk '/^PublicKey:/{print $2}' <<< "$keys")
    [[ ${#private} == 43 && ${#pub} == 43 ]] || { fail 'Reality 密钥生成失败'; return 1; }
    printf '%s\n' "$pub" > "$DIR/public.key"
    jq -n --arg key "$private" --arg sid "$(openssl rand -hex 8)" --arg sni "$1" '
        {enabled:true,server_name:$sni,reality:{enabled:true,handshake:{server:$sni,server_port:443},
          private_key:$key,short_id:[$sid]}}' > "$DIR/reality.json"
}

inbound() {
    local type=$1 port=$2 method=$3 pass uuid tls=null listen='::'
    if [[ ! -e /proc/net/if_inet6 ]]; then listen=0.0.0.0; fi
    pass=$(openssl rand -hex 16)
    uuid=''
    if [[ $type == tuic || $type == vless ]]; then uuid=$("$BIN" generate uuid); fi
    case $type in
        shadowsocks) if [[ $method == 2022-* ]]; then pass=$(openssl rand -base64 16); fi ;;
        hysteria2|tuic)
            tls=$(jq -n --arg dir "$DIR" '{enabled:true,alpn:["h3"],
                certificate_path:($dir+"/cert.pem"),key_path:($dir+"/key.pem")}') ;;
        vless|anytls) tls=$(<"$DIR/reality.json") ;;
    esac
    jq -n --arg type "$type" --arg ip "$listen" --argjson port "$port" --arg method "$method" \
        --arg pass "$pass" --arg uuid "$uuid" --argjson tls "$tls" '
        {type:$type,tag:($type+"-in"),listen:$ip,listen_port:$port} +
        (if $type=="shadowsocks" then {method:$method,password:$pass}
         elif $type=="hysteria2" then {users:[{password:$pass}],tls:$tls}
         elif $type=="tuic" then {users:[{uuid:$uuid,password:$pass}],congestion_control:"bbr",tls:$tls}
         elif $type=="vless" then {users:[{uuid:$uuid,flow:"xtls-rprx-vision"}],tls:$tls}
         elif $type=="anytls" then {users:[{name:"pepino",password:$pass}],tls:$tls}
         elif $type=="socks" then {users:[{username:"pepino",password:$pass}]}
         else error("未知协议") end)'
}

base_config() {
    jq -s '{log:{level:"warn"},dns:{servers:[{type:"local",tag:"local"}]},
        inbounds:.,outbounds:[{type:"direct",tag:"direct",domain_resolver:{server:"local"}}],
        route:{final:"direct",rules:[]}}'
}

configure() {
    local selected id taken='' method=2022-blake3-aes-128-gcm sni
    local -a ids
    if [[ -f $DIR/relay.json ]]; then
        selected='4'
        STRATEGY=''
    else
        ask_choice '部署协议' '输入编号，多选用空格分隔 [回车全选]' \
            '1) Shadowsocks' \
            '2) Hysteria2' \
            '3) TUIC' \
            '4) VLESS Reality' \
            '5) AnyTLS Reality' \
            '6) SOCKS5（账号密码认证，不加密）'
        selected=${REPLY:-1 2 3 4 5 6}
        [[ $selected =~ ^[1-6]([[:space:]]+[1-6])*$ ]] || fail "无效的协议选择"
        choose_strategy
    fi
    read -ra ids <<< "$selected"
    if [[ $selected == *1* ]]; then
        ask_choice 'SS 加密方式' '请选择 [1]' \
            '1) 2022-blake3-aes-128-gcm' \
            '2) aes-128-gcm'
        case $REPLY in 2) method=aes-128-gcm ;; 1|'') ;; *) fail "无效加密方式" ;; esac
    fi
    if [[ $selected == *4* || $selected == *5* ]]; then
        while :; do
            ask_default 'Reality 握手域名' 'addons.mozilla.org' '域名'
            sni=$REPLY
            valid_domain "$sni" && break
            echo '域名无效，请输入不含协议和端口的域名。' >&2
        done
        make_reality "$sni"
    fi
    if [[ $selected == *2* || $selected == *3* ]]; then make_tls; fi
    : > "$DIR/inbounds.tmp"
    local seen=''
    for id in "${ids[@]}"; do
        [[ $seen != *"$id"* ]] || continue
        choose_port "${names[id]}" "$taken"
        inbound "${types[id]}" "$PORT" "$method" >> "$DIR/inbounds.tmp"
        taken+=" $PORT"; seen+="$id"
    done
    base_config < "$DIR/inbounds.tmp" | policy "$STRATEGY" > "$DIR/next.json"
    rm -f "$DIR/inbounds.tmp" "$DIR/reality.json"
    if [[ -f $DIR/relay.json ]]; then
        jq --slurpfile relay "$DIR/relay.json" '.outbounds=$relay | .route.final="relay"' \
            "$DIR/next.json" > "$DIR/result.json"
        mv "$DIR/result.json" "$DIR/next.json"
    fi
}

uri_host() {
    if [[ $1 == *:* ]]; then printf '[%s]' "$1"; else printf '%s' "$1"; fi
}

ask_node_name() {
    ask '请输入节点名称（留空则默认使用协议名） '
    [[ $REPLY != *[[:cntrl:]]* ]] || fail '节点名称不能包含控制字符。'
}

links() {
    local host pub='' name=''
    host=$(uri_host "$2")
    if [[ -f $DIR/public.key ]]; then pub=$(<"$DIR/public.key"); fi
    if (( $# >= 3 )); then
        name=$3
    elif [[ -f $DIR/node_name ]]; then
        name=$(<"$DIR/node_name")
    fi
    jq -er --arg host "$host" --arg pub "$pub" --arg name "$name" '
        def node_label($protocol):
            "#" + (($protocol + (if $name=="" then "" else "-" + $name end)) | @uri);
        .inbounds[] |
        ($host+":"+(.listen_port|tostring)) as $to |
        .users[0] as $user |
        ("security=reality&sni="+(.tls.server_name // "" | @uri)+"&fp=chrome&pbk="+$pub+
            "&sid="+(.tls.reality.short_id[0] // "")) as $reality |
        if .type=="shadowsocks" then
            "ss://"+(if (.method|startswith("2022-")) then
                (.method|@uri)+":"+(.password|@uri)
            else ((.method+":"+.password)|@base64|gsub("\\+";"-")|gsub("/";"_")|sub("=+$";""))
            end)+"@"+$to+node_label("ss")
        elif .type=="hysteria2" then
            "hysteria2://"+($user.password|@uri)+"@"+$to+"/?sni=www.bing.com&alpn=h3&insecure=1"+node_label("hy2")
        elif .type=="tuic" then
            "tuic://"+$user.uuid+":"+($user.password|@uri)+"@"+$to+"/?sni=www.bing.com&alpn=h3&congestion_control=bbr&insecure=1"+node_label("tuic")
        elif .type=="vless" then
            "vless://"+$user.uuid+"@"+$to+"?type=tcp&encryption=none&flow=xtls-rprx-vision&"+$reality+node_label("reality")
        elif .type=="anytls" then
            "anytls://"+($user.password|@uri)+"@"+$to+"/?"+$reality+node_label("anytls")
        elif .type=="socks" then
            "socks5://"+($user.username|@uri)+":"+($user.password|@uri)+"@"+$to+node_label("socks5")
        else error("不支持生成该协议链接") end' "$1"
}

stage_links() {
    links "$@" > "$DIR/nodes.new" || return 1
    base64 < "$DIR/nodes.new" | tr -d '\r\n' > "$DIR/sub.new" || return 1
}

publish_links() {
    mv -f "$DIR/nodes.new" "$DIR/nodes.txt" && mv -f "$DIR/sub.new" "$DIR/sub.txt"
}

set_host() {
    stage_links "$CFG" "$1" || return 1
    printf '%s\n' "$1" > "$DIR/host.new" && mv "$DIR/host.new" "$DIR/host" && publish_links
}

rename_nodes() {
    ask_node_name
    stage_links "$CFG" "$(<"$DIR/host")" "$REPLY"
    printf '%s\n' "$REPLY" > "$DIR/node_name.new"
    mv "$DIR/node_name.new" "$DIR/node_name"
    publish_links
    echo '节点名称已更新，请刷新订阅或重新导入链接。'
}

show_links() {
    panel_style
    printf '%s\n' "$panel_stars"
    cat "$DIR/nodes.txt"
    echo "Base64 订阅文件  $DIR/sub.txt"
    if [[ -s $DIR/sub.port ]]; then
        printf 'HTTP 订阅  http://%s:%s/%s\n' "$(uri_host "$(<"$DIR/host")")" "$(<"$DIR/sub.port")" "$(<"$DIR/token")"
    fi
    printf '%s\n' "$panel_stars"
}

svc() {
    local action=$1 name=${2:-$SERVICE}
    if [[ $INIT == openrc ]]; then
        case $action in
            enable) rc-update add "$name" default ;;
            disable) rc-update del "$name" default ;;
            active) rc-service "$name" status >/dev/null 2>&1 ;;
            *) rc-service "$name" "$action" ;;
        esac
    else
        case $action in
            active) systemctl is-active --quiet "$name" ;;
            *) systemctl --no-pager "$action" "$name" ;;
        esac
    fi
}

write_service() {
    local name=$1 cmd=$2 args=$3
    if [[ $INIT == openrc ]]; then
        cat > "/etc/init.d/$name" <<EOF
#!/sbin/openrc-run
command="$cmd"
command_args="$args"
supervisor="supervise-daemon"
supervise_daemon_args="--respawn-delay 5"
depend() { need net; }
EOF
        chmod 755 "/etc/init.d/$name"
    else
        cat > "/etc/systemd/system/$name.service" <<EOF
[Unit]
Description=$name
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=$cmd $args
Restart=on-failure
RestartSec=5
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true

[Install]
WantedBy=multi-user.target
EOF
        chmod 644 "/etc/systemd/system/$name.service"
        systemctl daemon-reload
    fi
    svc enable "$name"
}

remove_service() {
    local name=$1
    svc stop "$name" || return 1
    svc disable "$name" || return 1
    if [[ $INIT == openrc ]]; then
        rm -f "/etc/init.d/$name"
    else
        rm -f "/etc/systemd/system/$name.service"
        systemctl daemon-reload
    fi
}

restart_checked() {
    svc restart "${1:-$SERVICE}" || return 1
    sleep 2
    svc active "${1:-$SERVICE}"
}

# 先验证配置和订阅。新服务未能运行时继续使用上一份配置及其链接。
apply_config() {
    local next=$DIR/next.json
    "$BIN" check -c "$next" || return 1
    stage_links "$next" "$(<"$DIR/host")" || return 1
    cp "$CFG" "$CFG.bak" && mv "$next" "$CFG" || return 1
    if ! restart_checked; then
        mv "$CFG.bak" "$CFG" || return 1
        restart_checked || echo '原配置恢复后仍无法启动，请查看日志。' >&2
        fail "新配置启动失败，已还原配置。"
        return 1
    fi
    publish_links
}

# 仅按完整随机路径返回一个文件。不提供目录、文件浏览和访问日志。
subscription_server() {
    cat > "$DIR/serve.py" <<'PY'
import hmac
import socket
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

root = Path(__file__).parent
token = "/" + (root / "token").read_text().strip()
port = int((root / "sub.port").read_text())

class Handler(BaseHTTPRequestHandler):
    timeout = 5

    def log_message(self, *args):
        pass

    def do_GET(self):
        if not hmac.compare_digest(self.path.encode(), token.encode()):
            self.send_error(404)
            return
        data = (root / "sub.txt").read_bytes()
        self.send_response(200)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

class DualServer(HTTPServer):
    address_family = socket.AF_INET6

    def server_bind(self):
        self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        super().server_bind()

try:
    server = DualServer(("::", port), Handler)
except OSError as exc:
    if exc.errno in (98, 13):
        raise
    server = HTTPServer(("0.0.0.0", port), Handler)
server.serve_forever()
PY
}

toggle_subscription() {
    if [[ -s $DIR/sub.port ]]; then
        confirm '关闭订阅服务并废弃旧地址？' || return 0
        remove_service "$SUB"
        rm -f "$DIR/sub.port" "$DIR/token" "$DIR/serve.py"
        return
    fi
    echo 'HTTP 会明文传输订阅密钥和节点密码，监听所有可用地址。请限制来源或用 HTTPS 反代。'
    confirm '确定开放 HTTP 订阅？' || return 0
    if ! command -v python3 >/dev/null; then packages python3; fi
    choose_port 'HTTP 订阅' "$(jq -r '[.inbounds[].listen_port]|join(" ")' "$CFG")"
    echo "$PORT" > "$DIR/sub.port"
    openssl rand -hex 24 > "$DIR/token"
    subscription_server
    write_service "$SUB" "$(command -v python3)" "-I -B $DIR/serve.py"
    if ! restart_checked "$SUB"; then
        remove_service "$SUB"
        rm -f "$DIR/sub.port" "$DIR/token"
        fail "订阅服务启动失败"
        return 1
    fi
    show_links
}

system_family() {
    if [[ -r $GAI ]]; then
        awk '/^# pepino-fq begin [46]$/{print $4; exit}' "$GAI"
    fi
}

set_system() {
    local family=$1 tmp source=/dev/null
    [[ $family == 0 || $family == 4 || $family == 6 ]] || return 1
    [[ ! -L $GAI ]] || { fail "gai.conf 是软链接，请手动管理"; return 1; }
    if [[ -f $GAI ]]; then source=$GAI; fi
    tmp=$(mktemp "$GAI.XXXXXX")
    awk '
        /^# pepino-fq begin [46]$/ {if (block) exit 1; block=1; next}
        /^# pepino-fq end$/ {if (!block) exit 1; block=0; next}
        !block {print}
        END {if (block) exit 1}' "$source" > "$tmp" || { rm -f "$tmp"; return 1; }
    if [[ $family != 0 ]]; then
        if grep -Eq '^[[:space:]]*precedence[[:space:]]' "$tmp"; then
            rm -f "$tmp"
            fail "已有自定义 precedence 规则，未更改系统。"
            return 1
        fi
        # glibc 中第一条自定义 precedence 会替换整张默认表。
        cat >> "$tmp" <<EOF
# pepino-fq begin $family
precedence ::1/128 100
precedence ::/0 40
precedence 2002::/16 30
precedence ::/96 20
precedence ::ffff:0:0/96 $([[ $family == 4 ]] && echo 60 || echo 10)
# pepino-fq end
EOF
    fi
    chmod 644 "$tmp"
    mv "$tmp" "$GAI"
}

system_menu() {
    getconf GNU_LIBC_VERSION >/dev/null 2>&1 || { fail "仅 glibc 支持 gai.conf，当前系统请用代理出口菜单。"; return 1; }
    echo '服务器自己下载文件、更新软件时，优先用哪种 IP？'
    echo '仅影响遵循系统地址排序的程序，已运行的程序可能需要重启。'
    ask_choice '服务器自身上网偏好' '请选择 [回车取消]' \
        '1) IPv4 优先' \
        '2) IPv6 优先' \
        '0) 恢复默认'
    case $REPLY in
        1) set_system 4 ;;
        2) set_system 6 ;;
        0) set_system 0 ;;
        '') return 0 ;;
        *) fail '请输入 1、2 或 0。' ;;
    esac
}

kernel_pair() {
    if [[ $(sysctl -n "$QDISC") != "$1" ]]; then sysctl -q -w "$QDISC=$1" || return 1; fi
    if [[ $(sysctl -n "$CC") != "$2" ]]; then sysctl -q -w "$CC=$2" || return 1; fi
    [[ $(sysctl -n "$QDISC") == "$1" && $(sysctl -n "$CC") == "$2" ]]
}

enable_bbr() {
    local oldq oldcc available
    oldq=$(sysctl -n "$QDISC") || return 1
    oldcc=$(sysctl -n "$CC") || return 1
    modprobe tcp_bbr 2>/dev/null || :
    modprobe sch_fq 2>/dev/null || :
    available=$(sysctl -n net.ipv4.tcp_available_congestion_control) || return 1
    [[ " $available " == *' bbr '* ]] || { fail '内核未提供 BBR，未修改参数。'; return 1; }
    if [[ -e $SYS && ! -f $DIR/kernel.before ]]; then fail "已有 $SYS，未覆盖"; return 1; fi
    mkdir -p "${SYS%/*}" || return 1
    printf '%s = fq\n%s = bbr\n' "$QDISC" "$CC" > "$SYS.new" || return 1
    chmod 644 "$SYS.new" || return 1
    if [[ ! -s $DIR/kernel.before ]]; then
        printf '%s %s\n' "$oldq" "$oldcc" > "$DIR/kernel.before" || return 1
    fi
    if ! kernel_pair fq bbr || ! mv "$SYS.new" "$SYS"; then
        rm -f "$SYS.new"
        if kernel_pair "$oldq" "$oldcc"; then
            [[ -e $SYS ]] || rm -f "$DIR/kernel.before"
        else
            echo "未能恢复原值，已保留 $DIR/kernel.before。" >&2
        fi
        fail "无法启用 BBR + FQ，请检查内核与容器权限。"
        return 1
    fi
    echo '已启用 BBR + FQ。现有网卡队列可能在重启后才使用新默认值。'
}

restore_bbr() {
    local q cc
    read -r q cc < "$DIR/kernel.before"
    if ! kernel_pair "$q" "$cc"; then
        fail "无法恢复 TCP 参数，已保留 $DIR/kernel.before。请检查内核权限。"
        return 1
    fi
    rm -f "$SYS" "$DIR/kernel.before"
    echo "已恢复 TCP 拥塞算法 $cc，默认队列 $q。"
}

strategy_info() {
    jq -r 'if .route.final=="relay" then "relay"
        else [.outbounds[]|select(.tag=="direct")|.domain_resolver.strategy][0] // "auto" end' "$CFG"
}

strategy_label() {
    case $1 in
        prefer_ipv4) echo 'IPv4 优先' ;;
        prefer_ipv6) echo 'IPv6 优先' ;;
        ipv4_only) echo '仅 IPv4' ;;
        ipv6_only) echo '仅 IPv6' ;;
        relay) echo 'SS 中转（下列为本机地址）' ;;
        *) echo '默认' ;;
    esac
}

# 独立进程只接收一次本机 CONNECT，按 PID 取出站套接字，避免混入其他用户的连接。
probe_connection() (
    local host=$1 port=$2 tmp pid='' token auth listener='' response pair='' i
    tmp=$(mktemp -d "$DIR/probe.XXXXXX") || return 1
    trap 'if [[ $pid ]]; then kill "$pid" 2>/dev/null || :; wait "$pid" 2>/dev/null || :; fi
          rm -rf -- "$tmp"' EXIT
    trap 'exit 1' INT TERM HUP
    token=$(openssl rand -hex 16) || return 1
    auth=$(printf 'probe:%s' "$token" | base64) || return 1
    # 保留 DNS、源地址绑定和路由。只支持脚本生成的直连出口，避免把中转或 DNS 连接当作目标。
    if ! jq -e --arg token "$token" '
        select(.route.final=="direct" and (.outbounds|length)==1 and
            .outbounds[0].type=="direct" and all(.dns.servers[]; .type=="local" or .type=="hosts")) |
        {dns,route,outbounds,log:{level:"error"},inbounds:[{
            type:"http",tag:.inbounds[0].tag,listen:"127.0.0.1",listen_port:0,
            users:[{username:"probe",password:$token}]
        }]}' "$CFG" > "$tmp/config.json"; then
        fail '仅支持脚本默认的直连出站和本地 DNS 配置。'
        return 1
    fi
    "$BIN" run -c "$tmp/config.json" </dev/null >"$tmp/log" 2>&1 &
    pid=$!
    for ((i=0; i<40; i++)); do
        kill -0 "$pid" 2>/dev/null || break
        listener=$(ss -H -lntp | awk -v pid="pid=$pid," '
            index($0,pid) {for(i=1;i<=NF;i++) if($i ~ /^127\.0\.0\.1:[0-9]+$/) {
                sub(/^.*:/,"",$i); print $i; exit
            }}')
        [[ $listener ]] && break
        sleep 0.1
    done
    if ! valid_port "$listener"; then
        fail '检测进程未能启动，请检查 sing-box 配置和 ss 权限。'
        return 1
    fi
    exec 7<>"/dev/tcp/127.0.0.1/$listener" || return 1
    printf 'CONNECT %s:%s HTTP/1.1\r\nHost: %s:%s\r\nProxy-Authorization: Basic %s\r\n\r\n' \
        "$host" "$port" "$host" "$port" "$auth" >&7 || return 1
    if ! IFS= read -r -t 10 response <&7 || [[ $response != HTTP/*' 200 '* ]]; then
        fail "未能连接 $host:$port，请检查域名、DNS 和出口策略。"
        return 1
    fi
    # CONNECT 可能先于目标拨号完成。只读取已建立的 TCP 连接，保留完整 IPv6 地址。
    for ((i=0; i<100; i++)); do
        pair=$(ss -H -ntp state established "( dport = :$port )" | awk -v pid="pid=$pid," -v port="$port" '
            index($0,pid) {for(i=2;i<=NF;i++) if($i ~ (":" port "$")) {
                a=$(i-1); b=$i; sub(/:[0-9]+$/,"",a); sub(/:[0-9]+$/,"",b)
                gsub(/[][]/,"",a); gsub(/[][]/,"",b); print a,b; exit
            }}')
        if [[ $pair ]]; then printf '%s\n' "$pair"; return 0; fi
        sleep 0.1
    done
    fail "未检测到 $host:$port 的已建立连接，请检查目标和网络。"
)

probe_menu() {
    local host strategy pair src dst family
    panel_title '代理出口检测'
    strategy=$(strategy_info)
    if [[ $strategy == relay ]]; then
        echo '本机使用 SS 中转，请在最终出口机上检测。'
        return 0
    fi
    echo '  按当前代理配置连接目标 TCP 443 端口。'
    while :; do
        ask '  请输入域名，如 www.google.com [回车返回] > ' || return 0
        [[ $REPLY ]] || return 0
        host=${REPLY,,}
        if ! valid_domain "$host" || [[ $host == .* ]]; then
            echo '  请输入完整域名，不带 https://、端口或路径。'
            continue
        fi
        echo "  正在连接 $host:443 …"
        if pair=$(probe_connection "$host" 443); then
            read -r src dst <<< "$pair"
            if valid_ip 4 "$src" && valid_ip 4 "$dst"; then family=IPv4
            elif valid_ip 6 "$src" && valid_ip 6 "$dst"; then family=IPv6
            else fail '无法识别检测到的连接地址。'; return 1; fi
            panel_value '检测域名    ' "$host"
            panel_value '出口策略    ' "$(strategy_label "$strategy")"
            panel_value '实际连接    ' "$family" "$good"
            panel_value '本机源 IP   ' "$src" "$accent"
            panel_value '目标 IP     ' "$dst" "$accent"
            echo '  经 NAT 转换后，网站看到的公网 IP 可能不同。'
        fi
    done
}

local_ips() {
    ip "-$1" -o addr show scope global 2>/dev/null |
        awk '!/ tentative | dadfailed /{split($4,a,"/");print a[1]}' | sort -u
}

bind_source() {
    local family=$1 addr=$2
    [[ $family == 4 || $family == 6 ]] || return 1
    if [[ $addr ]] && ! grep -Fxq -- "$addr" < <(local_ips "$family"); then
        fail "只能绑定本机网卡已分配的地址。"
        return 1
    fi
    jq --arg k "inet${family}_bind_address" --arg addr "$addr" '
        .outbounds |= map(if .tag=="direct" and .type=="direct" then
            if $addr=="" then del(.[$k]) else .[$k]=$addr end
        else . end)' "$CFG" > "$DIR/next.json"
    apply_config
}

source_menu() {
    [[ $(strategy_info) != relay ]] || fail '请在出口机上设置。'
    echo '同一台服务器有多个 IPv4 或多个 IPv6 时，可指定代理从哪个本机地址发出连接。'
    echo '每种只有一个地址时，通常不用设置。'
    local family
    ask_choice '绑定代理出口源地址' '请选择 [回车取消]' \
        '1) IPv4' \
        '2) IPv6'
    case $REPLY in
        1) family=4 ;;
        2) family=6 ;;
        '') return 0 ;;
        *) fail '请输入 1 或 2。'; return 1 ;;
    esac
    local_ips "$family"
    ask '输入上方完整 IP，输入 0 解除绑定 [取消] '
    [[ $REPLY ]] || return 0
    if [[ $REPLY == 0 ]]; then REPLY=''; fi
    bind_source "$family" "$REPLY"
}

# 颜色只用于交互终端。重定向到文件时保留纯文本。
panel_style() {
    local cols=${COLUMNS:-}
    accent='' strong='' muted='' good='' bad='' gold='' reset=''
    if [[ -t 1 ]]; then
        if [[ -z $cols ]]; then
            cols=$(stty size 2>/dev/null || :)
            cols=${cols##* }
        fi
        if [[ -z ${NO_COLOR:-} && ${TERM:-} != dumb ]]; then
            accent=$'\033[1;36m' strong=$'\033[1m' muted=$'\033[90m'
            good=$'\033[1;32m' bad=$'\033[1;31m' gold=$'\033[1;33m' reset=$'\033[0m'
        fi
    fi
    [[ $cols =~ ^[1-9][0-9]{1,3}$ ]] || cols=62
    terminal_width=$cols
    panel_stars='********************'
    if ((cols > 62)); then cols=62; fi
    if ((cols < 36)); then cols=36; fi
    panel_width=$((cols - 4))
}

panel_title() {
    printf '%s %s%s%s %s\n' "$panel_stars" "$accent" "$1" "$reset" "$panel_stars"
}

panel_value() {
    # 标签在调用处补齐至 12 个显示列，不对含汉字或 ANSI 转义的文本使用 %-Ns。
    local indent=2
    if [[ $2 =~ ^[A-Za-z0-9.:-]+$ ]] && (( ${#2} + 14 > panel_width )); then
        # 窄屏给长地址单独一行，以便选中完整地址。
        if [[ $1 != '            ' ]]; then printf '  %s%s%s\n' "$strong" "${1%%  *}" "$reset"; fi
        if (( ${#2} > panel_width )); then indent=0; fi
        printf '%*s' "$indent" ''
    else
        printf '  %s%s%s  ' "$strong" "$1" "$reset"
    fi
    printf '%s%s%s' "${3:-}" "$2" "$reset"
    if [[ -n ${4:-} ]]; then printf '  %s%s%s' "$muted" "$4" "$reset"; fi
    printf '\n'
}

protocol_table() {
    local protocol port transport gap=8 name_width=20
    if ((panel_width < 41)); then gap=3; name_width=16
    elif ((panel_width >= 52)); then gap=12; name_width=24; fi
    printf '  %s协议%*s 端口%*s传输方式%s\n' "$accent" "$((name_width - 4))" '' "$gap" '' "$reset"
    while IFS=$'\t' read -r protocol port transport; do
        printf '  %-*s%s%5s%s%*s%s\n' "$name_width" "$protocol" "$gold" "$port" "$reset" "$gap" '' "$transport"
    done < <(jq -r '.inbounds[] | [
        ({"shadowsocks":"Shadowsocks","tuic":"TUIC","hysteria2":"Hysteria2",
          "vless":"VLESS Reality","anytls":"AnyTLS Reality","socks":"SOCKS5"}[.type] // .type),
        .listen_port,
        (if .type=="shadowsocks" or .type=="socks" then "TCP/UDP" elif .type=="tuic" or .type=="hysteria2" then "UDP" else "TCP" end)
    ] | @tsv' "$CFG")
}

ip_line() {
    local family=$1 addr=$2 policy=$3 bound=$4 suffix='' ip
    if [[ $policy == ipv4_only && $family == 6 || $policy == ipv6_only && $family == 4 ]]; then
        suffix='代理禁用'
    fi
    if [[ $bound ]]; then
        panel_value "IPv$family        " "$bound" "$accent" "代理绑定${suffix:+ · $suffix}"
        if [[ $addr && $addr != "$bound" ]]; then panel_value '            ' "$addr" '' '系统公网'; fi
    else
        panel_value "IPv$family        " "${addr:-公网未探测到}" "$accent" "$suffix"
    fi
    while read -r ip; do
        if [[ -n $ip && $ip != "$addr" && $ip != "$bound" ]]; then panel_value '            ' "$ip" '' '网卡'; fi
    done < <(local_ips "$family")
}

dashboard() {
    panel_style
    local state=已停止 state_color=$bad strategy label family syslabel first=4 cc queue
    local bound4 bound6 preferred=''
    bound4=$(jq -r '.outbounds[]|select(.tag=="direct")|.inet4_bind_address // empty' "$CFG")
    bound6=$(jq -r '.outbounds[]|select(.tag=="direct")|.inet6_bind_address // empty' "$CFG")
    if svc active; then state=运行中; state_color=$good; fi
    strategy=$(strategy_info)
    family=$(system_family)
    case $family in
        4|6) syslabel="IPv$family 优先"; first=$family ;;
        *) syslabel='系统默认或外部配置' ;;
    esac
    label=$(strategy_label "$strategy")
    case $strategy in
        prefer_ipv4|ipv4_only) first=4 ;;
        prefer_ipv6|ipv6_only) first=6 ;;
        auto) if [[ ! $family && -n $V6 && ! $V4 ]]; then first=6; fi ;;
    esac
    printf '\n  %spepino-fq%s  /  sing-box%*s%s● %s%s\n' \
        "$accent" "$reset" "$((panel_width - 30))" '' "$state_color" "$state" "$reset"
    protocol_table
    panel_title '网络配置'
    case $strategy in
        prefer_ipv4|ipv4_only) preferred=${bound4:-$V4} ;;
        prefer_ipv6|ipv6_only) preferred=${bound6:-$V6} ;;
    esac
    # 窄屏放不下时，紧随策略展示首选地址，避免截断 IPv6。
    if [[ $preferred ]] && (( 27 + ${#preferred} < terminal_width )); then
        label+="  $accent$preferred$reset"
    fi
    panel_value '代理出口    ' "$label"
    if [[ $first == 6 ]]; then
        ip_line 6 "$V6" "$strategy" "$bound6"; ip_line 4 "$V4" "$strategy" "$bound4"
    else
        ip_line 4 "$V4" "$strategy" "$bound4"; ip_line 6 "$V6" "$strategy" "$bound6"
    fi
    panel_value '服务器偏好  ' "$syslabel"
    panel_value '订阅地址    ' "$(<"$DIR/host")"
    if [[ -s $DIR/sub.port ]] && svc active "$SUB"; then
        panel_value 'HTTP 订阅   ' "已开启 · 端口 $(<"$DIR/sub.port")" "$good"
    else
        panel_value 'HTTP 订阅   ' '关闭' "$muted"
    fi
    panel_title '系统参数'
    cc=$(sysctl -n "$CC" 2>/dev/null || echo 未知)
    queue=$(sysctl -n "$QDISC" 2>/dev/null || echo 未知)
    panel_value 'TCP 拥塞算法' "$cc" "$gold"
    panel_value '默认队列    ' "$queue" "$gold"
    panel_title '管理菜单'
}

configured_ports() {
    jq -j '[.inbounds[].listen_port]|join(" ")' "$CFG"
    if [[ -f $DIR/sub.port ]]; then printf ' %s' "$(<"$DIR/sub.port")"; fi
}

change_port() {
    local n
    jq -r '.inbounds | to_entries[] | "\(.key+1)) \(.value.type)  \(.value.listen_port)"' "$CFG"
    ask '选择协议编号 '
    n=$REPLY
    [[ $n =~ ^[1-9]$ && $n -le $(jq '.inbounds|length' "$CFG") ]] || fail '无效编号'
    choose_port '新' "$(configured_ports)"
    jq --argjson port "$PORT" --argjson n "$n" '.inbounds[$n-1].listen_port=$port' "$CFG" > "$DIR/next.json"
    apply_config
}

toggle_socks() {
    local entry=null
    if jq -e 'any(.inbounds[]; .type=="socks")' "$CFG" >/dev/null; then
        if ! jq -e 'any(.inbounds[]; .type!="socks")' "$CFG" >/dev/null; then
            fail 'SOCKS5 是唯一协议，无法移除。'
            return 1
        fi
        confirm '移除 SOCKS5 并重启服务？' || return 0
    else
        echo 'SOCKS5 使用账号和随机密码，连接不加密。建议限制来源 IP。'
        confirm '添加 SOCKS5 并重启服务？' || return 0
        choose_port SOCKS5 "$(configured_ports)"
        entry=$(inbound socks "$PORT" '')
    fi
    # 单栈模式的拒绝规则需要与入站标签同步。
    jq --argjson entry "$entry" '
        [.inbounds[].tag] as $old |
        .inbounds |= (if $entry==null then map(select(.type!="socks")) else .+[$entry] end) |
        [.inbounds[].tag] as $new |
        .route.rules |= map(if .action=="reject" and .inbound==$old and has("ip_version") and length==3
            then .inbound=$new else . end)' "$CFG" > "$DIR/next.json"
    apply_config
    show_links
}

edit_config() {
    echo '请保留 direct 出站、local DNS、Reality 密钥和每个协议的单用户结构。'
    cp "$CFG" "$DIR/next.json"
    "${EDITOR:-vi}" "$DIR/next.json"
    apply_config
}

make_relay() {
    local encoded
    encoded=$(jq -ec --arg server "$(<"$DIR/host")" '
        first(.inbounds[] | select(.type=="shadowsocks")) |
        {type:"shadowsocks",tag:"relay",server:$server,server_port:.listen_port,
        method,password,domain_resolver:{server:"local"}} | @base64' -r "$CFG") ||
        { fail '需先部署 Shadowsocks 作为出口。'; return 1; }
    cat > "$DIR/relay.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
code=\$(curl -fsSL https://raw.githubusercontent.com/xixiwaiv5/pepino-fq/main/install.sh)
PEPINO_RELAY=$encoded bash -c "\$code"
EOF
    echo "在另一台服务器执行 bash relay.sh。$DIR/relay.sh 含 SS 密码，请私密传输。"
}

save_cli() {
    local src=${BASH_SOURCE[0]:-}
    mkdir -p /usr/local/bin
    if [[ ${BASH_EXECUTION_STRING:-} == '#!/usr/bin/env bash'* ]]; then
        printf '%s\n' "$BASH_EXECUTION_STRING" > "$CLI.new"
    elif [[ -f $src ]]; then
        cp "$src" "$CLI.new"
    else
        fail '请用 bash install.sh 或 README 中的命令运行。'
        return 1
    fi
    bash -n "$CLI.new"
    chmod 755 "$CLI.new"
    mv "$CLI.new" "$CLI"
    if [[ ! -e /usr/local/bin/sb && ! -L /usr/local/bin/sb ]] && ! command -v sb >/dev/null; then
        ln -s "$CLI" /usr/local/bin/sb
    fi
}

# 仅在成功替换管理脚本后返回成功，交给主菜单重新执行。
install_cli_update() (
    local tmp version
    local -a fetch=(curl -q -fsSL --proto '=https' --proto-redir '=https'
        --connect-timeout 10 --max-time 45 --retry 1)
    echo "当前脚本 v$SCRIPT_VERSION，正在检查更新…"
    tmp=$(mktemp "$CLI.update.XXXXXX") || return 1
    trap 'rm -f -- "$tmp"' EXIT
    if ! "${fetch[@]}" -H 'Accept: application/vnd.github.raw+json' -o "$tmp" \
        'https://api.github.com/repos/xixiwaiv5/pepino-fq/contents/install.sh?ref=main' &&
       ! "${fetch[@]}" -o "$tmp" 'https://raw.githubusercontent.com/xixiwaiv5/pepino-fq/main/install.sh'; then
        fail '下载失败，已保留当前脚本。'
        return 1
    fi
    version=$(sed -n 's/^SCRIPT_VERSION=//p' "$tmp")
    if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        [[ $(head -n 1 "$tmp") != '#!/usr/bin/env bash' ]] ||
        [[ $(tail -n 1 "$tmp") != '# end pepino-fq' ]] ||
        ! grep -Fxq '# pepino-fq · https://github.com/xixiwaiv5/pepino-fq' "$tmp" ||
        ! bash -n "$tmp"; then
        fail '下载内容或脚本语法异常，已保留当前脚本。'
        return 1
    fi
    if [[ $(sha256sum < "$tmp") == "$(sha256sum < "$CLI")" ]]; then
        echo "已是最新脚本 v$SCRIPT_VERSION。"
        return 1
    fi
    if ! jq -en --arg new "$version" --arg current "$SCRIPT_VERSION" \
        'def parts: split(".") | map(tonumber); ($new|parts) >= ($current|parts)' >/dev/null; then
        fail "下载版本 v$version 低于当前版本，已取消更新。"
        return 1
    fi
    if ! chmod 755 "$tmp" || ! mv -f "$tmp" "$CLI"; then
        fail '无法替换管理脚本，请检查目录权限。'
        return 1
    fi
    echo "管理脚本已更新至 v$version，正在打开新版菜单。"
)

update_core() {
    download_core
    "$BIN.new" check -c "$CFG"
    cp "$BIN" "$BIN.bak"
    mv "$BIN.new" "$BIN"
    if ! restart_checked; then
        mv "$BIN.bak" "$BIN"
        restart_checked
        fail '新内核启动失败，已回退。'
    fi
    rm -f "$BIN.bak"
}

uninstall() {
    if [[ -f $DIR/kernel.before ]]; then restore_bbr; fi
    if [[ -n $(system_family) ]]; then set_system 0; fi
    if [[ -e $DIR/sub.port ]]; then remove_service "$SUB"; fi
    remove_service "$SERVICE"
    if [[ $(readlink /usr/local/bin/sb || :) == "$CLI" ]]; then rm -f /usr/local/bin/sb; fi
    rm -f "$CLI" "$BIN" "$BIN.new" "$BIN.bak"
    rm -rf -- /etc/pepino-fq
    echo '已卸载 pepino-fq。'
}

run_common_script() (
    local url tmp script
    case $1 in
        1) url='https://run.NodeQuality.com' ;;
        2) url='https://raw.githubusercontent.com/ibsgss/TcpQuality/main/runTcpQuality.sh' ;;
        3) url='https://gitlab.com/spiritysdx/za/-/raw/main/ecs.sh' ;;
        4) url='https://raw.githubusercontent.com/Kylin010/tcpfit/main/tcpfit.sh' ;;
        5) url='https://www.moerats.com/usr/shell/swap.sh' ;;
        6) url='https://kejilion.pro/kejilion.sh' ;;
        *) return 1 ;;
    esac
    tmp=$(mktemp -d "$DIR/test.XXXXXX") || return 1
    trap 'rm -rf -- "$tmp"' EXIT
    script=$tmp/run.sh
    if [[ $1 == 6 ]]; then script=$tmp/kejilion.sh; fi
    # 下载完成后再运行，保留终端输入给测试脚本。
    if ! curl -q -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 \
        --max-time 90 --retry 2 -o "$script" "$url"; then
        fail "下载失败，未执行脚本。来源 $url"
        return 1
    fi
    if [[ ! -s $script ]] || ! bash -n "$script"; then
        fail '下载内容为空或 Bash 语法检查失败，未执行脚本。'
        return 1
    fi
    if [[ $1 == 6 ]]; then
        # 科技 Lion 从当前目录复制 ./kejilion.sh 来安装快捷命令 k。
        chmod 755 "$script" || return 1
        (cd "$tmp" && bash ./kejilion.sh)
    else
        if [[ $1 == 5 ]]; then echo 'Swap 大小按 MB 输入，例如 1024 表示 1 GB。'; fi
        bash "$script"
    fi
)

menu_action() {
    case $1 in
        1) show_links ;;
        2) choose_host; set_host "$HOST"; show_links ;;
        3)
            [[ $(strategy_info) != relay ]] || fail '请在 SS 出口机上修改代理出口。'
            choose_strategy
            policy "$STRATEGY" < "$CFG" > "$DIR/next.json"
            apply_config ;;
        4) system_menu ;;
        5)
            ask_choice 'TCP 拥塞控制' '请选择 [回车取消]' \
                '1) 启用 BBR + FQ' \
                '2) 恢复原值'
            case $REPLY in
                1) enable_bbr ;;
                2) [[ -s $DIR/kernel.before ]] || fail '没有保存的原值'; restore_bbr ;;
            esac ;;
        6) change_port ;;
        7) rename_nodes ;;
        8) probe_menu ;;
        9.1) svc start ;;
        9.2) svc stop ;;
        9.3) restart_checked ;;
        9.4)
            echo "配置文件  $CFG"
            "$BIN" version
            svc status || [[ $? == 3 ]] ;;
        11.1) toggle_subscription ;;
        11.2) edit_config ;;
        11.3) make_relay ;;
        11.5) source_menu ;;
        11.6)
            echo "重新下载并安装 sing-box v$VERSION，保留配置并重启服务。"
            echo '用于修复程序，不会自动查找最新版。'
            if confirm '确定重装？'; then update_core; fi ;;
        11.7) toggle_socks ;;
        13) uninstall ;;
        *) echo '请输入菜单编号。' ;;
    esac
}

menu_item() {
    local color=$accent
    if [[ $1 == 13 ]]; then color=$bad; fi
    printf '  %s%2d)%s %s\n' "$color" "$1" "$reset" "$2"
}

submenu() {
    echo
    case $1 in
        11)
            panel_title '高级设置'
            menu_item 1 '开关 HTTP 订阅'
            menu_item 2 '编辑配置并检查'
            menu_item 3 '生成中转机脚本'
            menu_item 4 '刷新公网 IP'
            menu_item 5 '指定代理使用的本机 IP'
            menu_item 6 "重装 sing-box v$VERSION"
            menu_item 7 '添加或移除 SOCKS5' ;;
        9)
            panel_title '服务设置'
            menu_item 1 '启动服务'
            menu_item 2 '停止服务'
            menu_item 3 '重启服务'
            menu_item 4 '查看状态、版本和配置路径' ;;
        10)
            panel_title '常用脚本'
            echo '  选择后退出菜单，以 root 运行第三方脚本。'
            menu_item 1 'NQ 测试'
            menu_item 2 'TQ 测试'
            menu_item 3 '融合怪测试'
            menu_item 4 'TCPFit 网络调优'
            menu_item 5 'Swap 虚拟内存配置（单位 MB）'
            menu_item 6 '科技 Lion 面板（BBR3 + FQ）' ;;
    esac
    menu_item 0 '返回主菜单'
    ask "  ${strong}请选择${reset} "
}

menu() {
    local choice rc
    while [[ -f $CFG ]]; do
        dashboard
        menu_item 1 '查看节点和订阅链接'
        menu_item 2 '更换订阅地址'
        menu_item 3 '代理上网优先用 IPv4 还是 IPv6'
        menu_item 4 '服务器自身优先用 IPv4 还是 IPv6'
        menu_item 5 '启用或恢复 BBR + FQ'
        menu_item 6 '修改协议端口'
        menu_item 7 '修改节点名称'
        menu_item 8 '代理出口检测'
        menu_item 9 '服务设置'
        menu_item 10 '常用脚本'
        menu_item 11 '高级设置'
        menu_item 12 '更新脚本'
        menu_item 13 '卸载'
        menu_item 0 '退出'
        ask "  ${strong}请选择${reset} " || break
        choice=$REPLY
        case $choice in
            0) break ;;
            12)
                if install_cli_update; then exec "$CLI"; fi
                continue ;;
            9|10|11)
                submenu "$choice" || break
                [[ -n $REPLY && $REPLY != 0 ]] || continue
                if [[ $choice == 10 ]]; then
                    case $REPLY in
                        [1-6]) run_common_script "$REPLY"; return ;;
                        *) echo '请输入 1 至 6 或 0。' >&2; continue ;;
                    esac
                fi
                choice="$choice.$REPLY"
                # 公网地址需要留在主进程，供下一次面板渲染和地址选择使用。
                if [[ $choice == 11.4 ]]; then refresh_ips; continue; fi ;;
        esac
        # 子进程内保留 errexit，单项操作失败不退出整个管理面板。
        set +e
        ( set -e; menu_action "$choice" )
        rc=$?
        set -e
        if ((rc)); then echo '操作未完成，请检查上方提示。' >&2; fi
    done
}

main() {
    [[ $(uname -s) == Linux && $EUID == 0 ]] || fail '请在 Linux 服务器上使用 root 运行。'
    printf '[INFO] pepino-fq 安装管理脚本 v%s\n' "$SCRIPT_VERSION"
    if [[ -d /run/systemd/system ]]; then INIT=systemd
    elif command -v rc-service >/dev/null; then INIT=openrc
    else fail '需要正在运行的 systemd 或 OpenRC。'; fi
    if [[ -f $CFG && -f $DIR/installed ]]; then
        [[ ! ${PEPINO_RELAY:-} ]] || fail '该机器已安装，不能直接改作中转。'
        dependencies
        if [[ ! ${BASH_SOURCE[0]:-} || ! ${BASH_SOURCE[0]:-} -ef $CLI ]]; then save_cli; fi
        refresh_ips
        menu
        return
    fi
    if [[ -e $DIR && ! -f $DIR/installing ]]; then fail "已有 $DIR，已停止以保护原配置。"; fi
    if [[ ! -e $DIR && ( -e $BIN || -e $CLI || -e /etc/systemd/system/$SERVICE.service || -e /etc/init.d/$SERVICE ) ]]; then
        fail '检测到同名文件或服务，已停止安装。'
    fi
    mkdir -p "$DIR"
    chmod 700 "$DIR"
    touch "$DIR/installing"
    dependencies
    local jq_version
    jq_version=$(jq --version) || fail 'jq 无法执行，请检查安装结果和 PATH。'
    printf '[INFO] 依赖检查通过 · %s\n' "$jq_version"
    ask_node_name
    printf '%s\n' "$REPLY" > "$DIR/node_name"
    download_core
    mv "$BIN.new" "$BIN"
    if [[ -n ${PEPINO_RELAY:-} ]]; then
        printf '%s' "$PEPINO_RELAY" | base64 -d | jq -e 'select(.type=="shadowsocks" and .tag=="relay")' > "$DIR/relay.json"
    else
        rm -f "$DIR/relay.json"
    fi
    refresh_ips
    choose_host
    configure
    "$BIN" check -c "$DIR/next.json"
    mv "$DIR/next.json" "$CFG"
    set_host "$HOST"
    save_cli
    write_service "$SERVICE" "$BIN" "run -c $CFG"
    restart_checked || fail '启动失败，请查看服务日志，修复后可重新运行安装。'
    mv "$DIR/installing" "$DIR/installed"
    if ! enable_bbr; then
        echo '自动启用 BBR + FQ 未成功，服务已安装。可在菜单 5 重试。' >&2
    fi
    echo '部署完成。使用 pepino-fq 打开面板，请在防火墙和安全组放行所选端口。'
    if [[ /usr/local/bin/sb -ef $CLI ]]; then echo '快捷命令  sb'; fi
    show_links
    menu
}

if [[ -z ${BASH_SOURCE[0]:-} || ${BASH_SOURCE[0]:-} == "$0" ]]; then main "$@"; fi
# end pepino-fq
