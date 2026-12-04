#!/bin/bash
# Repackages the .deb from build.sh as a Fedora .rpm and an Arch package, then installs
# each on a separate clean system and screenshots the app. Run as root in WSL Debian.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
WIN=/mnt/c/NCG_Forks/rustdesk
OUT="$WIN/ncg/out"
W=/root/ncg-rd
APP=ncg_remote_assistance
PKG=ncg-remote-assistance
DEB=$(ls "$OUT/${PKG}"_*_amd64.deb)
VERSION=$(dpkg-deb -f "$DEB" Version)
command -v zstd >/dev/null && command -v curl >/dev/null || apt-get install -y zstd curl

# run a script inside a root filesystem
in_root() { # root script
  local r="$1"
  mountpoint -q "$r" || mount --bind "$r" "$r"
  mountpoint -q "$r/proc" || mount -t proc proc "$r/proc"
  mountpoint -q "$r/dev" || { mount --rbind /dev "$r/dev"; mount --make-rslave "$r/dev"; }
  rm -f "$r/etc/resolv.conf"; cp /etc/resolv.conf "$r/etc/resolv.conf"
  chroot "$r" /usr/bin/env -i HOME=/root LANG=C.UTF-8 PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    /bin/bash -euo pipefail -c "$2"
}

# ---- clean root filesystems ----
fedora_root() { # dir
  [ -e "$1/etc/fedora-release" ] && return
  if [ ! -e "$W/fedora.oci.tar.xz" ]; then
    local base=https://download.fedoraproject.org/pub/fedora/linux/releases/45/Container/x86_64/images/
    local file
    file=$(curl -sfL "$base" | grep -oE 'Fedora-Container-Base-Generic-45[^"<]*x86_64\.oci\.tar\.xz' | head -1)
    curl -fL -o "$W/fedora.oci.tar.xz" "$base$file"
  fi
  local t; t=$(mktemp -d)
  tar xf "$W/fedora.oci.tar.xz" -C "$t"
  mkdir -p "$1"
  # the image has a single filesystem layer: the largest blob
  tar xf "$(ls -S "$t"/blobs/sha256/* | head -1)" -C "$1"
  rm -rf "$t"
}
arch_root() { # dir
  [ -e "$1/etc/arch-release" ] && return
  [ -e "$W/arch.tar.zst" ] || curl -fL -o "$W/arch.tar.zst" https://geo.mirror.pkgbuild.com/iso/latest/archlinux-bootstrap-x86_64.tar.zst
  mkdir -p "$1"
  tar --zstd -xf "$W/arch.tar.zst" -C "$1" --strip-components=1
  echo 'Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch' > "$1/etc/pacman.d/mirrorlist"
  sed -i 's/^CheckSpace/#CheckSpace/; s/^DownloadUser/#DownloadUser/; s/^#DisableSandbox$/DisableSandbox/' "$1/etc/pacman.conf"
}

# staged files shared by both packages (taken from the .deb)
STAGE=$(mktemp -d)
dpkg-deb -x "$DEB" "$STAGE"

# ---- Fedora .rpm ----
FB="$W/fedora-build"; fedora_root "$FB"
rm -rf "$FB/pkg"; mkdir -p "$FB/pkg"; cp -a "$STAGE" "$FB/pkg/files"
cat > "$FB/pkg/$PKG.spec" <<EOF
%global __os_install_post %{nil}
%global debug_package %{nil}
%global _build_id_links none
Name:       $PKG
Version:    $VERSION
Release:    1
Summary:    NCG Remote Assistance
License:    AGPL-3.0-only
URL:        https://github.com/NCG-Scott/rustdesk
# the bundled Flutter libraries must not be listed as system requirements
AutoReqProv: no
Requires:   gtk3 libxcb libxdo libXfixes libXtst alsa-lib systemd-libs pam curl libva pulseaudio-libs libdrm libwayland-client libxkbcommon libglvnd-egl libglvnd-glx gstreamer1 gstreamer1-plugins-base pipewire-gstreamer libayatana-appindicator-gtk3 procps-ng

%description
Remote support from Northwoods Computer Guy. Based on RustDesk (AGPL-3.0).

%install
cp -a /pkg/files/. %{buildroot}/

%files
/usr/bin/$APP
/usr/lib/systemd/system/$APP.service
/usr/share/$APP
/usr/share/applications/$APP.desktop
/usr/share/icons/hicolor/256x256/apps/$APP.png
/usr/share/doc/$PKG

%post
systemctl enable $APP.service || :
if [ -d /run/systemd/system ]; then systemctl daemon-reload; systemctl restart $APP.service || :; fi

%preun
# 0 = real removal, not an upgrade
if [ "\$1" = 0 ]; then
  if [ -d /run/systemd/system ]; then systemctl stop $APP.service || :; fi
  systemctl disable $APP.service || :
fi

%postun
if [ -d /run/systemd/system ]; then systemctl daemon-reload || :; fi
EOF
in_root "$FB" "command -v rpmbuild >/dev/null || dnf install -y -q rpm-build
  rpmbuild -bb --define '_topdir /pkg/rpm' /pkg/$PKG.spec >/pkg/rpm.log 2>&1 || { tail -30 /pkg/rpm.log; exit 1; }"
cp "$FB"/pkg/rpm/RPMS/x86_64/*.rpm "$OUT/"

# ---- Arch package ----
AB="$W/arch-build"; arch_root "$AB"
rm -rf "$AB/pkg"; mkdir -p "$AB/pkg"; cp -a "$STAGE" "$AB/pkg/files"
cat > "$AB/pkg/PKGBUILD" <<EOF
pkgname=$PKG
pkgver=$VERSION
pkgrel=1
pkgdesc="NCG Remote Assistance (based on RustDesk)"
arch=('x86_64')
url="https://github.com/NCG-Scott/rustdesk"
license=('AGPL-3.0-only')
depends=(gtk3 libxcb xdotool libxfixes libxtst alsa-lib systemd-libs pam curl libva libpulse libdrm wayland libxkbcommon libglvnd gstreamer gst-plugins-base gst-plugin-pipewire libayatana-appindicator procps-ng)
options=(!strip !debug)
install=$PKG.install
package() { cp -a /pkg/files/. "\$pkgdir/"; }
EOF
cat > "$AB/pkg/$PKG.install" <<EOF
post_install() {
  systemctl enable $APP.service
  if [ -d /run/systemd/system ]; then systemctl daemon-reload; systemctl restart $APP.service; fi
}
post_upgrade() { post_install; }
pre_remove() {
  if [ -d /run/systemd/system ]; then systemctl stop $APP.service || true; fi
  systemctl disable $APP.service || true
}
post_remove() {
  if [ -d /run/systemd/system ]; then systemctl daemon-reload || true; fi
}
EOF
in_root "$AB" "[ -d /etc/pacman.d/gnupg/private-keys-v1.d ] || { pacman-key --init; pacman-key --populate archlinux; } >/dev/null 2>&1
  command -v fakeroot >/dev/null || pacman -Syu --noconfirm --needed fakeroot binutils >/pkg/dep.log 2>&1
  chown -R nobody /pkg
  cd /pkg && setpriv --reuid=65534 --regid=65534 --clear-groups env HOME=/tmp makepkg -d -f >/pkg/make.log 2>&1 || { tail -30 /pkg/make.log; exit 1; }"
cp "$AB"/pkg/*.pkg.tar.zst "$OUT/"
rm -rf "$STAGE"

# ---- install each on a clean system and look at it ----
run_app='export XDG_SESSION_TYPE=x11 DISPLAY=:97
Xvfb :97 -screen 0 1024x768x24 >/dev/null 2>&1 & X=$!
sleep 2
dbus-uuidgen --ensure
eval $(dbus-launch --sh-syntax)
ncg_remote_assistance --server >/root/server.log 2>&1 &
sleep 5
ncg_remote_assistance >/root/ui.log 2>&1 & U=$!
sleep 20
import -window root /root/shot.png
kill -0 $U && echo UI-ALIVE
pkill -x ncg_remote_assi || true
kill $X $DBUS_SESSION_BUS_PID || true'

FT="$W/fedora-test";
fedora_root "$FT"
cp "$OUT"/${PKG}-${VERSION}-1.x86_64.rpm "$FT/root/ncg.rpm"
in_root "$FT" "dnf install -y -q /root/ncg.rpm >/root/inst.log 2>&1 || { tail -20 /root/inst.log; exit 1; }
  dnf install -y -q xorg-x11-server-Xvfb ImageMagick dbus-x11 dejavu-sans-fonts >>/root/inst.log 2>&1
  ls /etc/systemd/system/multi-user.target.wants/ | grep ncg
  $run_app"
cp "$FT/root/shot.png" /mnt/c/NCG_Forks/_logs/linux_fedora.png
echo FEDORA DONE

AT="$W/arch-test"; arch_root "$AT"
cp "$OUT"/${PKG}-${VERSION}-1-x86_64.pkg.tar.zst "$AT/root/ncg.pkg.tar.zst"
in_root "$AT" "[ -d /etc/pacman.d/gnupg/private-keys-v1.d ] || { pacman-key --init; pacman-key --populate archlinux; } >/dev/null 2>&1
  { pacman -Syu --noconfirm && pacman -U --noconfirm /root/ncg.pkg.tar.zst; } >/root/inst.log 2>&1 || { tail -20 /root/inst.log; exit 1; }
  pacman -S --noconfirm --needed xorg-server-xvfb imagemagick dbus ttf-dejavu >>/root/inst.log 2>&1
  ls /etc/systemd/system/multi-user.target.wants/ | grep ncg
  $run_app"
cp "$AT/root/shot.png" /mnt/c/NCG_Forks/_logs/linux_arch.png
echo ARCH DONE

(cd "$OUT" && sha256sum *.deb *.AppImage *.rpm *.pkg.tar.zst > SHA256SUMS.txt)
ls -l "$OUT"
