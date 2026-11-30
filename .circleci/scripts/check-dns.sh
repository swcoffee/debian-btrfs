#!/bin/bash
# 在独立的构建 chroot /run 内，通过镜像自带的 DHCP 和 ifupdown 钩子验证切换。
set -eo pipefail

expect_dns() {
    diff -u <(printf '%s\n' "$@") <(awk '$1 == "nameserver" {print $2}' /etc/resolv.conf)
}

expect_fallback() {
    expect_dns 1.0.0.1 8.8.4.4 2606:4700:4700::1001
    grep -Fxq 'options timeout:1 attempts:2' /etc/resolv.conf
}

resolvconf --enable-updates
resolvconf -u
expect_fallback

interface=eth0
reason=BOUND
source /etc/dhcp/dhclient-enter-hooks.d/resolvconf
new_domain_name_servers=100.100.2.136
make_resolv_conf
expect_dns 100.100.2.136

IFACE=eth0 ADDRFAM=inet IF_DNS_NAMESERVERS=192.0.2.53 /etc/network/if-up.d/000resolvconf
new_domain_name_servers=
make_resolv_conf
expect_dns 192.0.2.53
IFACE=eth0 ADDRFAM=inet /etc/network/if-down.d/resolvconf
expect_fallback
