#!/bin/bash
# 从发行 qcow2 启动，写入只发生在 QEMU 的临时快照里。
set -euo pipefail

image=${1:?missing qcow2 image}
firmware=${2:?missing firmware mode}
work=$(mktemp -d)
vm_pid=
cleanup() {
  if [[ -n "$vm_pid" ]]; then
    kill "$vm_pid" 2>/dev/null || true
    wait "$vm_pid" 2>/dev/null || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT

ssh-keygen -q -t ed25519 -N '' -f "$work/key"
printf 'instance-id: ci-%s\nlocal-hostname: boot-check\n' "$firmware" > "$work/meta-data"
printf '#cloud-config\npackage_update: false\npackages: []\nssh_authorized_keys:\n  - %s\n' \
  "$(cat "$work/key.pub")" > "$work/user-data"
genisoimage -quiet -output "$work/seed.iso" -volid cidata -joliet -rock \
  "$work/meta-data" "$work/user-data"

accel=tcg
if [[ -r /dev/kvm && -w /dev/kvm ]]; then accel=kvm; fi
args=(-machine pc -accel "$accel" -m 768 -smp 2 -display none -monitor none
      -serial "file:$work/serial.log" -boot order=c
      -drive "file=$image,format=qcow2,if=virtio,snapshot=on"
      -drive "file=$work/seed.iso,format=raw,if=virtio,readonly=on"
      -nic user,model=virtio-net-pci,restrict=on,hostfwd=tcp:127.0.0.1:2222-:22)
if [[ ${VERIFY_REBOOT:-false} != true ]]; then args+=(-no-reboot); fi
case "$firmware" in
  bios) ;;
  uefi)
    cp /usr/share/OVMF/OVMF_VARS.fd "$work/vars.fd"
    args+=(-drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE.fd
           -drive "if=pflash,format=raw,unit=1,file=$work/vars.fd")
    ;;
  *) echo "未知固件: $firmware" >&2; exit 1 ;;
esac

qemu-system-x86_64 "${args[@]}" &
vm_pid=$!
ssh_cmd=(ssh -F /dev/null -p 2222 -i "$work/key" -o IdentitiesOnly=yes
         -o BatchMode=yes -o ConnectTimeout=3 -o ServerAliveInterval=5
         -o ServerAliveCountMax=2 -o StrictHostKeyChecking=accept-new
         -o "UserKnownHostsFile=$work/known_hosts" root@127.0.0.1)
wait_for_boot() {
  local previous_id=${1:-} boot_id deadline=$((SECONDS + 420))
  while kill -0 "$vm_pid" 2>/dev/null && (( SECONDS < deadline )); do
    if boot_id=$("${ssh_cmd[@]}" cat /proc/sys/kernel/random/boot_id </dev/null 2>"$work/ssh.log") &&
       [[ -n "$boot_id" && "$boot_id" != "$previous_id" ]]; then
      echo "$boot_id"
      return 0
    fi
    sleep 3
  done
  echo "等待 $firmware 启动并通过 SSH 获取新的 boot ID 失败" >&2
  cat "$work/ssh.log" >&2
  tail -n 60 "$work/serial.log" >&2 || true
  return 1
}

check_bbr() {
  "${ssh_cmd[@]}" python3 - <<'GUEST'
from pathlib import Path
import socket

cc = Path("/proc/sys/net/ipv4/tcp_congestion_control").read_text().strip()
qdisc = Path("/proc/sys/net/core/default_qdisc").read_text().strip()
with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
    algorithm = sock.getsockopt(socket.IPPROTO_TCP, socket.TCP_CONGESTION, 16)
socket_cc = algorithm.split(b"\0", 1)[0].decode()
print(f"tcp_congestion_control={cc} default_qdisc={qdisc} new_tcp_socket={socket_cc}")
if (cc, qdisc, socket_cc) != ("bbr", "fq", "bbr"):
    raise SystemExit("BBR/fq 默认值未生效")
GUEST
}

first_boot_id=$(wait_for_boot)
echo "$firmware 首次启动 boot_id=$first_boot_id"
check_bbr

# 通过已注入的密钥检查实际根分区、固件和密码状态。
"${ssh_cmd[@]}" "bash -se -- $firmware" <<'GUEST'
test "$(id -u)" = 0
test "$(findmnt -n -o FSTYPE /)" = btrfs
test "$(findmnt -n -o FSROOT /)" = /@
root_opts=$(findmnt --kernel -n -o OPTIONS --mountpoint /)
echo "$1 根分区实际挂载选项 $root_opts"
[[ ",$root_opts," == *,compress-force=zstd:3,* ]] || { echo '根分区需要 compress-force=zstd:3' >&2; exit 1; }
if [[ $1 == uefi ]]; then test -d /sys/firmware/efi; else test ! -d /sys/firmware/efi; fi
test "$(LC_ALL=C passwd -S root | cut -d' ' -f2)" = L
GUEST

echo "$firmware: 已通过 cloud-init 注入的密钥登录 root，已确认 Btrfs 根子卷和固件类型"

# 在一次性快照内调用 Debian 控制台 login 使用的 PAM 服务。
"${ssh_cmd[@]}" 'cat > /usr/local/sbin/ci-pamtester && chmod 0700 /usr/local/sbin/ci-pamtester' < "$(command -v pamtester)"
"${ssh_cmd[@]}" 'bash -se' <<'GUEST'
if output=$(printf '\n' | LC_ALL=C /usr/local/sbin/ci-pamtester -I tty=tty1 login root authenticate 2>&1); then
  echo '控制台 PAM 接受了 root 空密码' >&2
  exit 1
fi
grep -Fqi 'Authentication failure' <<< "$output" || { echo "$output" >&2; exit 1; }
GUEST
echo "$firmware: 已验证 Btrfs 根分区、root 密钥登录和控制台空密码拒绝"

if [[ ${VERIFY_REBOOT:-false} == true ]]; then
  "${ssh_cmd[@]}" 'systemd-run --quiet --on-active=2s /usr/bin/systemctl reboot'
  second_boot_id=$(wait_for_boot "$first_boot_id")
  echo "$firmware 重启后 boot_id=$second_boot_id"
  check_bbr
fi
