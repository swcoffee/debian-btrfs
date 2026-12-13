# Debian Btrfs 极简滚动镜像

基于 Debian 官方源制作，采用 `debootstrap --variant=minbase` 精简构建。提供用于阿里云等云平台导入的 QCOW2 镜像，以及用于 VPS 整盘重装的 Zstandard 压缩 RAW 镜像（`.img.zst`）。

---

## 🚀 核心特性

- **Btrfs 透明压缩**在构建时使用 ZSTD:9 压缩基础系统，启动后使用 ZSTD:3 压缩新增或重写的数据。两个阶段都保留 `compress-force`。
- **官方滚动源**：始终基于 Debian 官方最新包构建，支持平滑跨版本滚动升级。
- **原生安全 (Zero-Trust)**：
  - **无预设密码、无预设用户、使用密钥**。
  - 彻底杜绝默认凭据泄露风险，强制通过 **Cloud-init** 在首次启动时初始化凭据。
- **自动扩容**：集成 **Cloud-init**，首次启动时会自动识别并扩展至阿里云 ECS 分配的磁盘容量。
- **全模式引导**：支持 **BIOS (Legacy)** 与 **UEFI** 双模式启动，完美适配阿里云全系列实例。
- **轻量紧凑**：仅保留系统核心组件，空闲/最小运行约 **100MB+**。

---

## 📊 技术规格 (基于实测数据)


| 维度 | 技术参数 |
| :--- | :--- |
| **系统版本** | Debian GNU/Linux x86_64 |
| **文件系统** | Btrfs（构建 `compress-force=zstd:9`，运行 `compress-force=zstd:3`） |
| **磁盘空间** | 1 GiB 总容量 (支持自动/手工扩容) |
| **内存占用** | 空闲/最小运行约 **100MB+** |
| **初始化引擎** | **Cloud-init (唯一配置入口)** |

---

## 📸 系统运行实测

![系统参数与磁盘布局汇总](https://i0.du0.org/i/11f0/169eb1f48667ac.webp)
---

## 📥 镜像下载

[**👉 点击前往 Releases 页面查看全部版本**](https://github.com/swcoffee/debian-btrfs/releases)

| 引导模式 | 云平台导入 | reinstall 整盘写入 |
|---|---|---|
| BIOS（MBR） | [BIOS QCOW2](https://github.com/swcoffee/debian-btrfs/releases/latest/download/debian-trixie-btrfs-bios-latest.qcow2) | [BIOS .img.zst](https://github.com/swcoffee/debian-btrfs/releases/latest/download/debian-trixie-btrfs-bios-latest.img.zst) |
| BIOS + UEFI（GPT） | [双模式 QCOW2](https://github.com/swcoffee/debian-btrfs/releases/latest/download/debian-trixie-btrfs-bios-uefi-latest.qcow2) | [双模式 .img.zst](https://github.com/swcoffee/debian-btrfs/releases/latest/download/debian-trixie-btrfs-bios-uefi-latest.img.zst) |

同一行的两个文件来自同一份 1 GiB 整盘镜像。发布前会校验虚拟磁盘大小，比较 RAW 与 QCOW2 的内容，并将 `.img.zst` 解压后与 RAW 逐字节比对。

手动下载时，请从**同一次发布**取得镜像和 [SHA256SUMS](https://github.com/swcoffee/debian-btrfs/releases/latest/download/SHA256SUMS)。在仅放有待校验文件和清单的目录中，用 Linux 执行 `sha256sum --ignore-missing -c SHA256SUMS`，确认目标文件显示 `OK`。清单包含 4 个 QCOW2 文件名和 2 个 `.img.zst` 文件名。

---

## 用 reinstall 一键 DD 并注入 SSH 公钥

> [!CAUTION]
> **DD 会清空目标硬盘上的所有分区。** 先备份，核对目标盘，确认能使用云控制台或救援模式。以下示例适用于 x86_64、512 字节逻辑扇区、系统盘至少 1 GiB（1,073,741,824 字节）的 Linux VPS，假设只有一张网卡，重装后 MAC 地址不变，通过 DHCPv4 联网。可先用 `lsblk -bd -o NAME,SIZE,LOG-SEC,MODEL` 查看磁盘。

使用 [bin456789/reinstall 的 DD 模式](https://github.com/bin456789/reinstall#功能-2-dd-raw-镜像到硬盘)时，请传入表中的 **`.img.zst` 直链**，脚本会自动解压。镜像锁定了 root 密码。DD 模式的 `--ssh-key` 和 `--password` 只用于安装环境，新系统通过 `--cloud-data` 里的公钥登录。

**1. 在自己的电脑上**，把 `VPS_IP` 换成目标地址，上传一把已有的 SSH **公钥**。私钥留在本机。

```bash
ssh-keygen -lf ~/.ssh/id_ed25519.pub
scp ~/.ssh/id_ed25519.pub root@VPS_IP:/root/dd-login.pub
```

**2. 在待重装的 VPS 上**，以 root 身份核对公钥指纹和引导模式，下载并检查安装脚本。

```bash
ssh-keygen -lf /root/dd-login.pub
if [ -d /sys/firmware/efi ]; then echo UEFI; else echo BIOS; fi
ip -4 route show default
curl -fL https://raw.githubusercontent.com/bin456789/reinstall/main/reinstall.sh -o /root/reinstall.sh
```

**3. 确认指纹一致后**，在 VPS 上执行下面的命令。默认选择双模式镜像。仅支持传统 BIOS/MBR 的机器请将 `mode=bios-uefi` 改为 `mode=bios`。

> 使用 `--cloud-data` 后，脚本会将 cloud-init 数据源限制为 NoCloud 和 None。示例按当前默认路由的网卡 MAC 配置 DHCPv4，避免在没有 DHCPv6 的网络上等待超时。**使用静态 IP、多网卡或依赖 IPv6 时请勿直接照抄**。按服务商要求准备 [network-config](https://cloudinit.readthedocs.io/en/latest/reference/datasources/nocloud.html)，将下方从 `iface=` 到 `EOF` 的网络配置段替换为 `cp /root/network-config "$seed/network-config"`。

```bash
(
  set -eu
  umask 077
  mode=bios-uefi
  url="https://github.com/swcoffee/debian-btrfs/releases/latest/download/debian-trixie-btrfs-${mode}-latest.img.zst"
  key=$(awk 'NF {print $1, $2; n++} END {exit n != 1}' /root/dd-login.pub)
  printf '%s\n' "$key" | ssh-keygen -lf -
  seed=$(mktemp -d /root/dd-seed.XXXXXXXX)
  printf 'instance-id: debian-btrfs-%s\n' "$(date +%s)" > "$seed/meta-data"
  printf '#cloud-config\nssh_authorized_keys:\n  - %s\n' "$key" > "$seed/user-data"
  iface=$(ip -4 route show default | awk '{for (i=1; i<NF; i++) if ($i=="dev") print $(i+1)}')
  mac=$(cat "/sys/class/net/$iface/address")
  cat > "$seed/network-config" <<EOF
version: 2
ethernets:
  eth0:
    match:
      macaddress: "$mac"
    dhcp4: true
    dhcp6: false
EOF
  bash /root/reinstall.sh dd --img "$url" --cloud-data "$seed"
)
```

核对脚本显示的目标盘和下载地址，确认无误后按提示重启。重装完成后，先通过控制台核对新系统的 SSH 主机密钥指纹，再在自己的电脑上运行 `ssh -i ~/.ssh/id_ed25519 root@VPS_IP`。

---

## ⚙️ 阿里云部署指引 (Cloud-init)

**⚠️ 重要：** 由于镜像未内置密码，在阿里云创建 ECS 实例时，请务必执行以下 **其中一种** 初始化方式：

### 方式一：使用阿里云原生凭据 (推荐)
在 **“管理设置”** 步骤中（如下图所示），直接选择：

 **密钥对**：选择您现有的 SSH 密钥对（推荐）。
>镜像已通过 `disable_root: false` 优化，支持 root 直接登录，无需跳转 debian 。

![阿里云登录凭证设置](https://i0.du0.org/i/11f0/169ecbae258083.webp)

### 方式二：使用自定义数据
若需更高级的配置，请展开页面下方的 **“高级选项”**，在 **“自定义数据”** 中填入：

```yaml
#cloud-config
ssh_authorized_keys:
  - ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQ...你的公钥内容...
```

---

## 🏁 快速上手 (必看)

默认用户 `root`。

每次开机后，新建 TCP 连接默认使用 BBR，默认队列规则为 `fq`。使用本版镜像重建的抢占式实例也会应用这两个默认值。可运行 `sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc` 查看当前设置。

DNS 默认采用 DHCP 下发的地址或静态接口配置中的 `dns-nameservers`。两者都没有提供 DNS 时，镜像依次使用 `1.0.0.1`、`8.8.4.4` 和 `2606:4700:4700::1001`，并应用 `options timeout:1 attempts:2`。收到接口提供的 DNS 后，系统自动移除这组备用地址。

> **💡 提示：** 首次通过 SSH 密钥登录后，建议执行 `passwd` 为 `root` 设置密码，以便后续通过阿里云 VNC 控制台管理。

由于是滚动版镜像，进入系统后的**第一步操作**必须是同步官方软件包索引：

```bash
apt update
```

---

## 🛠 进阶操作

### 1. 磁盘空间管理
由于开启了 ZSTD 压缩，`df -h` 无法反映物理空间真实情况，请通过以下命令查看真实余量：
```bash
# 查看物理磁盘真实余量
btrfs filesystem usage /

# 查看根目录下所有文件的压缩统计
compsize -x /
```

### 2. 磁盘扩容说明
本镜像支持两种方式识别阿里云控制台新增的磁盘空间：

- **自动扩容（推荐）**：在控制台调大磁盘后，直接在系统内执行 `reboot`。`Cloud-init` 会在开机阶段自动识别并完成分区表拉伸与文件系统扩容，实现零操作同步。
- **手动在线扩容（无需重启）**：若不方便重启，请先通过 `lsblk` 或 `df -h /` 确认根目录 `/` 所在的分区编号，然后执行：

  ```bash
  # 1. 扩展底层分区
  # 注意：BIOS 引导镜像通常为 1，UEFI 引导镜像通常为 3
  growpart /dev/vda <分区编号>

  # 2. 告知 Btrfs 文件系统占满整个新分区
  btrfs filesystem resize max /
  ```

---

## 📜 兼容性验证
- [x] **阿里云 (Aliyun Cloud)**：自定义镜像导入测试通过，支持全系实例。
- [x] **引导模式**：UEFI/GPT & BIOS/MBR 双支持。
- [x] **运行时压缩**可用 `findmnt -n -o OPTIONS /` 核对，根分区应显示 `compress-force=zstd:3`。

---

