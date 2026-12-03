#!/bin/bash
# Builds the NCG Remote Assistance .deb and AppImage. Run as root in WSL Debian after
# setup-builder.sh. Bridge files come from the Windows checkout (run the Windows
# codegen first), so both platforms are built from the same generated interface.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
R=/root/ncg-rd/bookworm
WIN=/mnt/c/NCG_Forks/rustdesk

mountpoint -q "$R/proc" || mount -t proc proc "$R/proc"
mountpoint -q "$R/dev" || { mount --rbind /dev "$R/dev"; mount --make-rslave "$R/dev"; }
cp /etc/resolv.conf "$R/etc/resolv.conf"

command -v git >/dev/null && command -v rsync >/dev/null || apt-get install -y git rsync
# source: the committed HEAD of the Windows checkout, with Linux line endings
# (commit first; uncommitted edits are not built)
G="git -c safe.directory=* -c core.autocrlf=false"
[ -d "$R/src/.git" ] || $G clone -q --no-checkout "$WIN" "$R/src"
$G -C "$R/src" fetch -q "$WIN" HEAD
$G -C "$R/src" checkout -q -f FETCH_HEAD
H="$R/src/libs/hbb_common"
[ -d "$H/.git" ] || $G clone -q --no-checkout "$WIN/.git/modules/libs/hbb_common" "$H"
SHA=$($G -C "$R/src" rev-parse HEAD:libs/hbb_common)
$G -C "$H" fetch -q "$WIN/.git/modules/libs/hbb_common" || true
$G -C "$H" checkout -q -f "$SHA"
for f in src/bridge_generated.rs src/bridge_generated.io.rs          flutter/lib/generated_bridge.dart flutter/lib/generated_bridge.freezed.dart; do
  if [ -f "$WIN/$f" ]; then tr -d '\r' < "$WIN/$f" > "$R/src/$f"; fi
done

chroot "$R" /usr/bin/env -i HOME=/root LANG=C.UTF-8 PATH=/opt/flutter/bin:/root/.cargo/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  VCPKG_ROOT=/opt/vcpkg /bin/bash /src/ncg/linux/inside.sh

OUT="$WIN/ncg/out"
mkdir -p "$OUT"
cp "$R"/src/ncg/out/* "$OUT/"
ls -l "$OUT"
