#!/usr/bin/env bash
# 为单网卡 DHCPv4 VPS 准备 reinstall DD 和 NoCloud 首启配置。
set -euo pipefail

die() { echo "错误：$*" >&2; exit 1; }
usage() { echo "用法：bash dd.sh [--dry-run] --ssh-key 'ssh-ed25519 AAAA... [备注]'"; }

dry_run=false
key=
while (( $# )); do
  case "$1" in
    --ssh-key)
      [[ -z $key && -n ${2:-} ]] || die "请提供一把 SSH 公钥"
      key=$2
      shift 2
      ;;
    --dry-run) dry_run=true; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 1 ;;
  esac
done

[[ -n $key ]] || { usage >&2; exit 1; }
[[ $key != *$'\n'* && $key != *$'\r'* ]] || die "只接受单行 SSH 公钥"
read -r kind data _ <<< "$key"
case "$kind" in
  ssh-ed25519|ssh-rsa|ecdsa-sha2-nistp256|ecdsa-sha2-nistp384|ecdsa-sha2-nistp521) ;;
  *) die "请使用 OpenSSH 格式的 Ed25519、RSA 或 ECDSA 公钥" ;;
esac
[[ $data =~ ^[A-Za-z0-9+/]+=*$ ]] || die "公钥内容无效"
# 丢弃备注，避免把注释中的 YAML 特殊字符写进 user-data。
key="$kind $data"
fingerprint=$(printf '%s\n' "$key" | ssh-keygen -lf -) || die "请检查公钥是否完整"

[[ $EUID == 0 ]] || die "请以 root 运行"
[[ $(uname -sm) == 'Linux x86_64' ]] || die "仅支持 x86_64 Linux"
for cmd in findmnt lsblk awk ip curl mktemp reboot; do
  command -v "$cmd" >/dev/null || die "缺少命令 $cmd"
done

mode=bios
if [[ -d /sys/firmware/efi ]]; then mode=bios-uefi; fi
image="https://github.com/swcoffee/debian-btrfs/releases/latest/download/debian-trixie-btrfs-${mode}-latest.img.zst"

# 只沿根文件系统查找物理盘，避免误选独立数据盘。去掉 Btrfs 的 [/@] 后缀。
rootdev=$(findmnt -nro SOURCE --nofsroot /)
[[ -b $rootdev ]] || die "无法识别当前系统盘"
info=$(lsblk -sbnrpo NAME,TYPE,SIZE,LOG-SEC "$rootdev" | awk '$2=="disk" {print $1,$3,$4}')
[[ -n $info && $info != *$'\n'* ]] || die "根文件系统必须位于一块可识别的磁盘上"
read -r disk bytes sector <<< "$info"
[[ -b $disk && $sector == 512 && $bytes -ge 1073741824 ]] || die "系统盘需至少 1 GiB，逻辑扇区需为 512 字节"

nic=$(ip -4 route show default | awk '{for (i=1;i<NF;i++) if ($i=="dev") print $(i+1)}')
[[ $nic =~ ^[a-zA-Z0-9_.-]+$ && -e /sys/class/net/$nic/device ]] || die "无法确定唯一的 IPv4 默认网卡"
read -r mac < "/sys/class/net/$nic/address"
[[ $mac =~ ^([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}$ ]] || die "无法识别网卡 MAC"

printf '目标盘 %s (%s 字节)\n网卡 %s (%s)，使用 DHCPv4\n镜像 %s\n公钥 %s\n' \
  "$disk" "$bytes" "$nic" "$mac" "$image" "$fingerprint"
if $dry_run; then echo "仅检查，未准备重装。"; exit 0; fi

echo "警告！将清空 $disk 的全部分区。仅适用于单网卡、MAC 不变、使用 DHCPv4 的 VPS。"
read -r -p "确认已备份，输入 DD 以准备重装并在成功后自动重启 > " answer </dev/tty || die "需要交互确认"
[[ $answer == DD ]] || die "已取消重装"

work=$(mktemp -d /tmp/debian-btrfs.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
seed=$work/seed
mkdir -m 700 "$seed"
printf 'instance-id: debian-btrfs-%s\n' "$(date +%s)" > "$seed/meta-data"
printf '#cloud-config\nssh_authorized_keys:\n  - %s\n' "$key" > "$seed/user-data"
cat > "$seed/network-config" <<EOF
version: 2
ethernets:
  eth0:
    match:
      macaddress: "$mac"
    dhcp4: true
    dhcp6: false
EOF

# --ssh-key 用于安装环境。新系统的 root 公钥由 --cloud-data 注入。
curl -fsSL --proto '=https' https://raw.githubusercontent.com/bin456789/reinstall/main/reinstall.sh \
  -o "$work/reinstall.sh"
[[ -s $work/reinstall.sh ]] || die "未能取得 reinstall.sh"
bash "$work/reinstall.sh" dd --img "$image" --target-disk "$disk" \
  --username root --ssh-key "$key" --cloud-data "$seed"
reboot
