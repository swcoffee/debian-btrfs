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
> **重装将清空当前系统盘的全部分区。** 先备份并确认能进入救援模式。仅适用于 x86_64 Linux、单网卡、重装后 MAC 不变且能通过 DHCPv4 联网的 VPS。系统盘至少 1 GiB，逻辑扇区为 512 字节。静态 IP、多网卡或依赖 IPv6 时请勿使用此命令。

在目标 VPS 上确认已安装 `curl` 和 `ssh-keygen`，用 root 在 Bash 中执行以下命令。将引号内的示例替换为完整的 SSH **公钥**，私钥留在本机。

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/swcoffee/debian-btrfs/main/dd.sh) --ssh-key 'ssh-ed25519 AAAA...'
```

[dd.sh](dd.sh) 会为 BIOS 选择最新的 BIOS 镜像，为 UEFI 选择最新的双模式镜像。核对目标盘、网卡和公钥指纹后，输入 `DD` 确认。[reinstall](https://github.com/bin456789/reinstall#功能-2-dd-raw-镜像到硬盘) 准备成功后会自动重启并写盘。只想预览，给命令末尾加 `--dry-run`。

脚本会同时为安装环境和新系统配置这把公钥。重装完成后，核对新主机密钥指纹，用对应的私钥登录，例如 `ssh -i ~/.ssh/id_ed25519 root@VPS_IP`。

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

