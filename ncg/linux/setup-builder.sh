#!/bin/bash
# One-time setup of the Linux build area: a Debian 12 chroot (so the packages run on
# Debian 12+, Ubuntu 24.04+, Mint 22+ and GuyOS). Run as root in WSL Debian.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
R=/root/ncg-rd/bookworm

command -v debootstrap >/dev/null || { apt-get update; apt-get install -y debootstrap; }
if [ ! -e "$R/etc/ncg-ready" ]; then
  [ -e "$R/usr/bin/apt-get" ] || debootstrap bookworm "$R" http://deb.debian.org/debian
  cp /etc/resolv.conf "$R/etc/resolv.conf"
  mountpoint -q "$R/proc" || mount -t proc proc "$R/proc"
  chroot "$R" /bin/bash -euc '
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y build-essential clang cmake curl git g++ nasm yasm ninja-build pkg-config \
      python3 unzip zip wget xz-utils file ca-certificates autoconf automake libtool \
      libayatana-appindicator3-dev libasound2-dev libclang-dev libgstreamer1.0-dev \
      libgstreamer-plugins-base1.0-dev libgtk-3-dev libpulse-dev libva-dev libxcb-randr0-dev \
      libxcb-shape0-dev libxcb-xfixes0-dev libxdo-dev libxfixes-dev libssl-dev libpam0g-dev \
      libwayland-dev wayland-protocols libdbus-1-dev libudev-dev libxkbcommon-dev squashfs-tools desktop-file-utils
  '
  touch "$R/etc/ncg-ready"
fi
mountpoint -q "$R/proc" || mount -t proc proc "$R/proc"
mountpoint -q "$R/dev" || { mount --rbind /dev "$R/dev"; mount --make-rslave "$R/dev"; }

chroot "$R" /usr/bin/env -i HOME=/root PATH=/root/.cargo/bin:/usr/sbin:/usr/bin:/sbin:/bin /bin/bash -euc '
  cd /root
  [ -x .cargo/bin/cargo ] || curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain 1.75.0 -c rustfmt
  if [ ! -x /opt/flutter/bin/flutter ]; then
    wget -q https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.24.5-stable.tar.xz
    tar xf flutter_linux_3.24.5-stable.tar.xz -C /opt && rm flutter_linux_3.24.5-stable.tar.xz
    git config --global --add safe.directory "*"
  fi
  if [ ! -x /opt/vcpkg/vcpkg ]; then
    git clone -q https://github.com/microsoft/vcpkg /opt/vcpkg
    git -C /opt/vcpkg checkout -q 9e593bb18ea69cc5095e012465dcd675a822ed0d
    /opt/vcpkg/bootstrap-vcpkg.sh -disableMetrics
  fi
'
echo BUILDER READY
