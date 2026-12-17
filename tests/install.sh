#!/usr/bin/env bash
# 仅在一次性 GitHub 托管 Ubuntu 测试机执行。
set -euo pipefail
[[ ${RUNNER_TEST:-} == ubuntu && $EUID == 0 && -d /home/runner/work ]]
[[ ! -e /etc/pepino-fq && ! -e /usr/local/bin/pepino-fq && ! -e /usr/local/bin/sb ]]
mkdir -p /run/systemd/system/pepino-fq.service.d
printf '[Service]\nPrivateNetwork=yes\n' > /run/systemd/system/pepino-fq.service.d/test.conf
sandbox=$(mktemp -d)
log=$sandbox/log
trap 'rm -rf -- "$sandbox"' EXIT
# 模拟 sysctl 和 modprobe，在安装、管理和卸载之间保留同一组测试值。
export PATH="$sandbox:$PATH"
echo cubic > "$sandbox/net.ipv4.tcp_congestion_control"
echo fq_codel > "$sandbox/net.core.default_qdisc"
echo 'reno cubic bbr' > "$sandbox/net.ipv4.tcp_available_congestion_control"
cat > "$sandbox/sysctl" <<'MOCK'
#!/usr/bin/env bash
set -eu
case $1 in
    -n) cat "${0%/*}/$2" ;;
    -q) echo "${3#*=}" > "${0%/*}/${3%%=*}" ;;
    *) exit 1 ;;
esac
MOCK
ln -s /bin/true "$sandbox/modprobe"
chmod +x "$sandbox/sysctl"
# 地址族已由 loopback.sh 独立测试，这里不假设运行器具有公网 IPv6。
bash -c "$(cat install.sh)" > "$log" 2>&1 <<< $'HK01\n3\n127.0.0.1\n\n\n\n\n\n\n\n\n\n\n0'
grep -Fq 'pepino-fq 安装管理脚本 v' "$log"
grep -Fq '依赖检查通过 · jq-' "$log"
grep -Fxq 'Reality 握手域名  [默认 addons.mozilla.org]' "$log"
grep -q '^请输入域名' "$log"
grep -Fxq 'Shadowsocks 端口  [默认 8700]' "$log"
grep -Fxq 'SOCKS5 端口  [默认 8705]' "$log"
[[ $(grep -c '^请输入端口号' "$log") == 6 ]]
[[ $(grep -c -- '-HK01$' /etc/pepino-fq/nodes.txt) == 6 ]]
grep -Fq '请输入节点名称' "$log"
grep -Fq '已启用 BBR + FQ' "$log"
grep -Fxq 'fq_codel cubic' /etc/pepino-fq/kernel.before
[[ $(sysctl -n net.ipv4.tcp_congestion_control) == bbr && $(sysctl -n net.core.default_qdisc) == fq ]]
grep -Fq '10) 常用脚本' "$log"
grep -Fq '11) 高级设置' "$log"
grep -Fq '12) 更新脚本' "$log"
grep -Fq '13) 卸载' "$log"
grep -q '#ss-HK01$' /etc/pepino-fq/nodes.txt
for option in '1) IPv4' '2) IPv6' '3) 手动输入 IP 或域名' '1) Shadowsocks' '5) AnyTLS Reality' '2) IPv6 优先' '2) aes-128-gcm' '   1) 查看节点和订阅链接' '   8) 代理出口检测' '   9) 服务设置'; do
    grep -Fxq "$option" "$log"
done
if grep -Eq '启动服务|停止服务|重启服务|开关 HTTP 订阅|编辑配置并检查|生成中转机脚本|刷新公网 IP|指定代理使用的本机 IP|重装 sing-box' "$log"; then
    echo '子菜单选项出现在主菜单' >&2
    exit 1
fi
if grep -Eq '^[[:space:]]*[0-9]+\) .* [0-9]+\) ' "$log"; then
    echo '发现同一行包含多个选项' >&2
    exit 1
fi
systemctl is-active --quiet pepino-fq
cmp install.sh /usr/local/bin/pepino-fq
grep -Eq '代理出口 +默认' "$log"
grep -Fq '@127.0.0.1:' /etc/pepino-fq/nodes.txt
/usr/local/bin/sb > "$log" <<< $'2\n3\n::1\n3\n0\n0'
grep -Fq '@[::1]:' /etc/pepino-fq/nodes.txt
grep -q '#ss-HK01$' /etc/pepino-fq/nodes.txt
TERM=xterm-256color script -qec /usr/local/bin/sb /dev/null > "$log" <<< $'7\n\n0'
grep -q '#ss$' /etc/pepino-fq/nodes.txt
grep -Fq $'\033[1;32m● 运行中' "$log"
grep -Fq $'\033[1;36m网络配置' "$log"
systemctl is-active --quiet pepino-fq
before=$(jq -c '[.inbounds[] | select(.type!="socks")]' /etc/pepino-fq/config.json)
/usr/local/bin/sb > "$log" 2>&1 <<< $'11\n7\ny\n11\n7\ny\n\n0'
[[ $(jq -c '[.inbounds[] | select(.type!="socks")]' /etc/pepino-fq/config.json) == "$before" ]]
grep -Eq '^socks5://pepino:.*@\[::1\]:8705#socks5$' /etc/pepino-fq/nodes.txt
# 连续切换出口、移除和添加 SOCKS5 已触发多次重启。
# 观察服务能否保持运行，再测手动启停，避免短时间内触发 systemd 启动频率限制。
sleep 5
systemctl is-active --quiet pepino-fq
/usr/local/bin/sb > "$log" <<< $'11\n0\n9\n0\n9\n2\n9\n4\n0'
grep -Fq '指定代理使用的本机 IP' "$log"
grep -Fq '查看状态、版本和配置路径' "$log"
grep -Fq '/etc/pepino-fq/config.json' "$log"
[[ $(systemctl is-active pepino-fq) == inactive ]]
/usr/local/bin/sb > "$log" <<< $'9\n1\n9\n3\n0'
systemctl is-active --quiet pepino-fq
/usr/local/bin/sb > "$log" <<< '13'
[[ $(sysctl -n net.ipv4.tcp_congestion_control) == cubic && $(sysctl -n net.core.default_qdisc) == fq_codel ]]
[[ ! -e /etc/sysctl.d/99-zz-pepino-fq.conf ]]
[[ ! -e /etc/pepino-fq && ! -e /usr/local/bin/pepino-fq && ! -L /usr/local/bin/sb ]]
echo '一键安装、systemd 启动、sb 修改与卸载均通过。'
