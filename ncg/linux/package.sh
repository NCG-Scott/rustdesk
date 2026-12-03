#!/bin/bash
# Turns the Flutter Linux bundle into the .deb and AppImage. Called by inside.sh.
set -euo pipefail
VERSION="$1"
SRC=/src
APP=ncg_remote_assistance          # must equal APP_NAME in lower case (src/ncg_defaults.rs)
PKG=ncg-remote-assistance          # Debian package names cannot contain '_'
NAME="NCG Remote Assistance"
BUNDLE="$SRC/flutter/build/linux/x64/release/bundle"
OUT="$SRC/ncg/out"
W=/tmp/ncg-pkg
rm -rf "$W" "$OUT"; mkdir -p "$W" "$OUT"
[ -x "$BUNDLE/$APP" ] || { echo "missing bundle $BUNDLE/$APP"; exit 1; }

desktop_file() {
  cat <<EOF
[Desktop Entry]
Type=Application
Name=$NAME
GenericName=Remote Support
Comment=Get remote help from your Northwoods Computer Guy
Exec=$APP %u
Icon=$APP
Terminal=false
StartupNotify=true
StartupWMClass=$APP
Categories=Network;RemoteAccess;GTK;
EOF
}

# ---- .deb ----
D="$W/deb"
mkdir -p "$D/DEBIAN" "$D/usr/share/$APP/files" "$D/usr/bin" "$D/usr/lib/systemd/system" \
  "$D/usr/share/applications" "$D/usr/share/icons/hicolor/256x256/apps" "$D/usr/share/doc/$PKG"
cp -a "$BUNDLE/." "$D/usr/share/$APP/"
ln -s "/usr/share/$APP/$APP" "$D/usr/bin/$APP"
install -m644 "$SRC/flutter/assets/icon.png" "$D/usr/share/icons/hicolor/256x256/apps/$APP.png"
desktop_file > "$D/usr/share/applications/$APP.desktop"
install -m644 "$SRC/LICENCE" "$D/usr/share/doc/$PKG/copyright"
echo "Source code: https://github.com/NCG-Scott/rustdesk (modified RustDesk, AGPL-3.0)" > "$D/usr/share/doc/$PKG/SOURCE"

cat > "$D/usr/lib/systemd/system/$APP.service" <<EOF
[Unit]
Description=$NAME
Requires=network.target
After=systemd-user-sessions.service

[Service]
Type=simple
ExecStart=/usr/bin/$APP --service
# stops the --tray and --server processes too
ExecStop=/usr/bin/pkill -f "$APP --"
PIDFile=/run/$APP.pid
KillMode=mixed
TimeoutStopSec=30
User=root
LimitNOFILE=100000
Environment="PULSE_LATENCY_MSEC=60" "PIPEWIRE_LATENCY=1024/48000"

[Install]
WantedBy=multi-user.target
EOF

# "enable" also works inside an OS image build (no running systemd), so the
# service is ready on first boot of a GuyOS install; start only on a live system.
cat > "$D/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = configure ] && command -v systemctl >/dev/null; then
    systemctl enable $APP.service
    if [ -d /run/systemd/system ]; then
        systemctl daemon-reload
        systemctl restart $APP.service
    fi
fi
EOF
cat > "$D/DEBIAN/prerm" <<EOF
#!/bin/sh
set -e
case "\$1" in
  remove|upgrade|deconfigure)
    if [ -d /run/systemd/system ]; then systemctl stop $APP.service || true; fi
    if [ "\$1" = remove ] && command -v systemctl >/dev/null; then systemctl disable $APP.service || true; fi
    ;;
esac
EOF
cat > "$D/DEBIAN/postrm" <<EOF
#!/bin/sh
set -e
if [ -d /run/systemd/system ]; then systemctl daemon-reload || true; fi
# purge removes the service's own settings; each user's settings are kept
if [ "\$1" = purge ]; then rm -rf /root/.config/$APP /root/.local/share/logs/$APP; fi
EOF
chmod 755 "$D/DEBIAN/postinst" "$D/DEBIAN/prerm" "$D/DEBIAN/postrm"

cat > "$D/DEBIAN/control" <<EOF
Package: $PKG
Version: $VERSION
Section: net
Priority: optional
Architecture: amd64
Maintainer: Northwoods Computer Guy <northwoodscomputerguy@gmail.com>
Installed-Size: $(du -sk "$D/usr" | cut -f1)
Depends: libgtk-3-0t64 | libgtk-3-0, libxcb-randr0, libxdo3 | libxdo4, libxfixes3, libxcb-shape0, libxcb-xfixes0, libasound2t64 | libasound2, libsystemd0, libpam0g, curl, libva2, libva-drm2, libva-x11-2, libgstreamer-plugins-base1.0-0, gstreamer1.0-pipewire, libayatana-appindicator3-1, libxtst6, libpulse0, libdrm2, libwayland-client0, libxkbcommon0, libgstreamer1.0-0, libegl1, libgl1, procps
Description: $NAME
 Remote support from Northwoods Computer Guy. Based on RustDesk (AGPL-3.0).
EOF
dpkg-deb --root-owner-group -b "$D" "$OUT/${PKG}_${VERSION}_amd64.deb"

# ---- AppImage ----
A="$W/AppDir"
mkdir -p "$A/usr/share/$APP" "$A/usr/lib"
cp -a "$BUNDLE/." "$A/usr/share/$APP/"
# libraries many desktops do not install by default
for lib in libxdo.so.3 libayatana-appindicator3.so.1 libayatana-indicator3.so.7 \
           libayatana-ido3-0.4.so.0 libdbusmenu-glib.so.4 libdbusmenu-gtk3.so.4; do
  cp -L "/usr/lib/x86_64-linux-gnu/$lib" "$A/usr/lib/"
done
cat > "$A/AppRun" <<EOF
#!/bin/sh
HERE="\$(dirname "\$(readlink -f "\$0")")"
export LD_LIBRARY_PATH="\$HERE/usr/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
exec "\$HERE/usr/share/$APP/$APP" "\$@"
EOF
chmod 755 "$A/AppRun"
desktop_file > "$A/$APP.desktop"
cp "$SRC/flutter/assets/icon.png" "$A/$APP.png"
TOOL=/opt/appimagetool
[ -x "$TOOL" ] || { wget -q -O "$TOOL" https://github.com/AppImage/appimagetool/releases/download/1.9.0/appimagetool-x86_64.AppImage; chmod 755 "$TOOL"; }
ARCH=x86_64 "$TOOL" --appimage-extract-and-run "$A" "$OUT/NCG_Remote_Assistance-${VERSION}-x86_64.AppImage"

(cd "$OUT" && sha256sum *.deb *.AppImage > SHA256SUMS.txt)
