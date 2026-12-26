#!/bin/sh
# Remove somente o que o instalador da KP-IM600 Bluetooth criou.
echo "Remover a impressora KP-IM600 Bluetooth deste Mac (pede a senha de administrador)."
sudo -v || exit 1
launchctl bootout "gui/$(id -u)/local.kpim600.bluetooth" 2>/dev/null
sudo lpadmin -x KP_IM600_Bluetooth 2>/dev/null
sudo rm -f /Library/LaunchAgents/local.kpim600.bluetooth.plist \
  "/Library/Printers/PPDs/Contents/Resources/KP-IM600-Bluetooth.ppd" /Library/Printers/KPIM600/rastertokpim600
sudo rmdir /Library/Printers/KPIM600 2>/dev/null
sudo rm -rf "/Applications/KP-IM600 Bluetooth.app"
sudo pkgutil --forget local.kpim600.bluetooth >/dev/null 2>&1
echo "Pronto."
