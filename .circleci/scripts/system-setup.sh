#!/bin/bash
# 文件: .circleci/scripts/system-setup.sh
# chroot 环境内的系统安装与配置脚本

set -euo pipefail
export DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none

printf "deb https://deb.debian.org/debian ${RELEASE} main contrib non-free non-free-firmware\n" > /etc/apt/sources.list
printf "deb https://deb.debian.org/debian ${RELEASE}-updates main contrib non-free non-free-firmware\n" >> /etc/apt/sources.list
printf "deb https://security.debian.org/debian-security ${RELEASE}-security main contrib non-free non-free-firmware\n" > /etc/apt/sources.list.d/security.list
printf "deb https://deb.debian.org/debian ${RELEASE}-backports main contrib non-free non-free-firmware\n" > /etc/apt/sources.list.d/backports.list

printf '%s\n' 'Acquire::Languages "none";' > /etc/apt/apt.conf.d/99-no-translations
cat > /etc/dpkg/dpkg.cfg.d/01_nodoc <<'EOF'
path-exclude=/usr/share/doc/*
path-include=/usr/share/doc/*/copyright
path-exclude=/usr/share/man/*
path-exclude=/usr/share/info/*
path-exclude=/usr/share/locale/*
path-include=/usr/share/locale/en*
EOF

apt-get update
apt-get -y -o DPkg::Options::='--force-confdef' -o DPkg::Options::='--force-confold' install \
  cloud-init openssh-server locales tzdata linux-image-cloud-amd64 initramfs-tools dosfstools \
  btrfs-progs e2fsprogs systemd-zram-generator \
  wget iproute2 ifupdown isc-dhcp-client resolvconf python3-requests ca-certificates \
  ${GRUB_PKGS} ${EXTRA_PKGS}

# 单独安装，避免 cron 的推荐依赖引入邮件服务器。
apt-get -y --no-install-recommends install iputils-ping cron

cat > /etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = min(ram / 2, 256)
compression-algorithm = lz4
EOF

mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/99-limit.conf <<'EOF'
[Journal]
SystemMaxUse=16M
EOF

# 每次启动时先加载网络模块，再由 systemd-sysctl 应用默认值。
mkdir -p /etc/modules-load.d /etc/sysctl.d
printf '%s\n' tcp_bbr sch_fq > /etc/modules-load.d/bbr.conf
cat > /etc/sysctl.d/90-bbr.conf <<'EOF'
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
EOF

# 使用 Debian 自带的 C.UTF-8，升级 locales 时无需重新编译语言环境。
update-locale --reset LANG=C.UTF-8

passwd -l root
grep -q "^GRUB_TIMEOUT=" /etc/default/grub && sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=1/' /etc/default/grub || echo 'GRUB_TIMEOUT=1' >> /etc/default/grub
grep -q "^GRUB_TIMEOUT_STYLE=" /etc/default/grub && sed -i 's/^GRUB_TIMEOUT_STYLE=.*/GRUB_TIMEOUT_STYLE=menu/' /etc/default/grub || echo 'GRUB_TIMEOUT_STYLE=menu' >> /etc/default/grub
sed -i '/GRUB_RECORDFAIL_TIMEOUT/d' /etc/default/grub; echo 'GRUB_RECORDFAIL_TIMEOUT=0' >> /etc/default/grub

sed -i "s/^#[[:space:]]*\(umask\|export LS_OPTIONS\|eval\|alias ls\|alias ll\|alias l=\)/\1/" ~/.bashrc && source ~/.bashrc
cat > /etc/apt/apt.conf.d/99unattended-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";

// APT 会合并列表，先清除两种来源配置，再只允许当前发行版的安全更新。
#clear Unattended-Upgrade::Allowed-Origins;
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Origins-Pattern {
    "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
};

Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "true";
EOF
mkdir -p /etc/systemd/system/apt-daily.timer.d
printf "[Timer]\nOnCalendar=\nOnCalendar=*-*-* 01:50:00\nRandomizedDelaySec=5m\nPersistent=true\n" > /etc/systemd/system/apt-daily.timer.d/override.conf
mkdir -p /etc/systemd/system/apt-daily-upgrade.timer.d
printf "[Timer]\nOnCalendar=\nOnCalendar=*-*-* 02:00:00\nRandomizedDelaySec=5m\nPersistent=true\n" > /etc/systemd/system/apt-daily-upgrade.timer.d/override.conf
mkdir -p /etc/systemd/timesyncd.conf.d
printf "[Time]\nNTP=ntp.aliyun.com ntp.tencent.com time.cloudflare.com pool.ntp.org\nFallbackNTP=ntp.ubuntu.com time.nist.gov\n" > /etc/systemd/timesyncd.conf.d/99-custom.conf

# 清理
apt-get -y autoremove && apt-get -y clean
apt-get -y purge $(dpkg -l | grep '^rc' | awk '{print $2}')
# 清理 debootstrap 已解包的文档，保留 copyright 和各包共享文档目录的符号链接。
find /usr/share/doc -type f ! -name copyright -delete
find /usr/share/doc -depth -mindepth 2 ! -name copyright \( -type l -o -type d -empty \) -delete
rm -rf /var/cache/apt/* /var/lib/apt/lists/* /usr/share/man /usr/share/info /usr/share/python-babel-localedata /usr/share/i18n /usr/share/groff /usr/share/X11
find /usr/share/locale/ -mindepth 1 -maxdepth 1 ! -name 'en*' -exec rm -rf {} +
rm -f /etc/ssh/ssh_host_* ~/.bash_history ~/.ssh/authorized_keys

