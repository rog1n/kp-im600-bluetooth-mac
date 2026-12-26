#!/bin/bash
# Compila (Apple Silicon + Intel) e gera dist/KP-IM600-Bluetooth-1.0.pkg
set -euo pipefail
export COPYFILE_DISABLE=1
R=$(cd "$(dirname "$0")/.." && pwd)
B=${BUILD_DIR:-$(mktemp -d)}; mkdir -p "$B/root" "$B/scripts" "$R/dist"
APP="$B/root/Applications/KP-IM600 Bluetooth.app"
F="$B/root/Library/Printers/KPIM600"; P="$B/root/Library/Printers/PPDs/Contents/Resources"; L="$B/root/Library/LaunchAgents"
mkdir -p "$APP/Contents/MacOS" "$F" "$P" "$L"
pids=()
for a in arm64 x86_64; do
  swiftc -O -target $a-apple-macos12.0 "$R/src/KPIM600Bluetooth.swift" -o "$B/app-$a" & pids+=($!)
done
clang -O2 -Wall -arch arm64 -arch x86_64 -mmacosx-version-min=12.0 "$R/src/rastertokpim600.c" -lcups -o "$F/rastertokpim600" & pids+=($!)
for p in "${pids[@]}"; do wait "$p"; done
lipo -create "$B/app-arm64" "$B/app-x86_64" -output "$APP/Contents/MacOS/KPIM600Bluetooth"
cat "$R/src/Info.plist" > "$APP/Contents/Info.plist"
cat "$R/src/KP-IM600-Bluetooth.ppd" > "$P/KP-IM600-Bluetooth.ppd"
cat "$R/src/local.kpim600.bluetooth.plist" > "$L/local.kpim600.bluetooth.plist"
for s in preinstall postinstall; do cat "$R/instalador/scripts/$s" > "$B/scripts/$s"; done
chmod 755 "$B/scripts/"* "$F/rastertokpim600"; chmod 644 "$P"/* "$L"/*
codesign --force -s - "$F/rastertokpim600"; codesign --force -s - "$APP"
pkgbuild --analyze --root "$B/root" "$B/comp.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$B/comp.plist"
pkgbuild --root "$B/root" --component-plist "$B/comp.plist" --scripts "$B/scripts" --ownership recommended \
  --identifier local.kpim600.bluetooth --version 1.0 "$B/c.pkg" >/dev/null
productbuild --synthesize --package "$B/c.pkg" "$B/dist.xml" >/dev/null
/usr/bin/sed -i '' 's|</installer-gui-script>|<title>KP-IM600 Bluetooth</title></installer-gui-script>|' "$B/dist.xml"
productbuild --distribution "$B/dist.xml" --package-path "$B" "$B/f.pkg" >/dev/null
# Reempacota sem usuario, grupo e atributos da maquina que compilou.
rm -rf "$B/flat"; mkdir "$B/flat"
(cd "$B/flat" && xar -xf "$B/f.pkg" && xar --distribution --compression none -cf "$B/clean.pkg" *)
cat "$B/clean.pkg" > "$R/dist/KP-IM600-Bluetooth-1.0.pkg"
echo "gerado: dist/KP-IM600-Bluetooth-1.0.pkg"
