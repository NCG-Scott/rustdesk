#!/bin/bash
# Runs inside the Debian 12 build chroot (see build.sh): compile, then package.
set -euo pipefail
cd /src
git config --global --add safe.directory '*'
VERSION=$(grep -oP 'NCG_VERSION: &str = "\K[0-9.]+' src/ncg_defaults.rs)
FEATURES=hwcodec,flutter,unix-file-copy-paste

"$VCPKG_ROOT/vcpkg" install --triplet x64-linux --x-install-root="$VCPKG_ROOT/installed"

# only a shared library is needed
sed -i 's/\["cdylib", "staticlib", "rlib"\]/["cdylib"]/' Cargo.toml
cargo build --locked --features "$FEATURES" --lib --release

# same Flutter fix the upstream build and our Windows build apply
if [ ! -e /opt/flutter/.ncg-patched ]; then
  tr -d '\r' < .github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff | git -C /opt/flutter apply
  touch /opt/flutter/.ncg-patched
fi
sed -i 's/ffi.NativeFunction<ffi.Bool Function(DartPort/ffi.NativeFunction<ffi.Uint8 Function(DartPort/g' flutter/lib/generated_bridge.dart
(cd flutter && flutter pub get && flutter build linux --release)

bash ncg/linux/package.sh "$VERSION"
