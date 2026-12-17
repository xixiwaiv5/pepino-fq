#!/usr/bin/env bash
# 仅在一次性 GitHub 托管 Ubuntu 测试机执行。
set -euo pipefail
[[ ${RUNNER_TEST:-} == ubuntu && $EUID == 0 && -d /home/runner/work ]]
[[ ! -e /etc/pepino-fq && ! -e /usr/local/bin/pepino-fq && ! -e /usr/local/bin/sb ]]
mkdir -p /run/systemd/system/pepino-fq.service.d
printf '[Service]\nPrivateNetwork=yes\n' > /run/systemd/system/pepino-fq.service.d/test.conf
log=$(mktemp)
trap 'rm -f "$log"' EXIT
# 手动地址、SS、IPv6 优先、默认加密、随机端口，退出面板。日志包含临时凭据。
bash -c "$(cat install.sh)" > "$log" <<< $'3\n127.0.0.1\n1\n2\n1\n\n0'
systemctl is-active --quiet pepino-fq
cmp install.sh /usr/local/bin/pepino-fq
grep -Fq '代理出口  IPv6 优先' "$log"
grep -Fq '@127.0.0.1:' /etc/pepino-fq/nodes.txt
/usr/local/bin/sb > "$log" <<< $'2\n3\n::1\n3\n0\n0'
grep -Fq '@[::1]:' /etc/pepino-fq/nodes.txt
grep -Fq '代理出口  默认' "$log"
systemctl is-active --quiet pepino-fq
/usr/local/bin/sb > "$log" <<< $'17\ny'
[[ ! -e /etc/pepino-fq && ! -e /usr/local/bin/pepino-fq && ! -L /usr/local/bin/sb ]]
echo '一键安装、systemd 启动、sb 修改与卸载均通过。'
