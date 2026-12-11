#!/usr/bin/env bash
set -u

echo "=== System ==="
uname -a
cat /etc/os-release 2>/dev/null | grep -E '^(NAME|VERSION)=' || true
echo "Vendor:  $(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo N/A)"
echo "Product: $(cat /sys/class/dmi/id/product_name 2>/dev/null || echo N/A)"
echo "Version: $(cat /sys/class/dmi/id/product_version 2>/dev/null || echo N/A)"
echo "Board:   $(cat /sys/class/dmi/id/board_name 2>/dev/null || echo N/A)"

echo ""
echo "=== PCI & Sound Cards ==="
lspci -nnk 2>/dev/null | grep -A 3 -iE 'audio|multimedia' || true
echo "--- /proc/asound/cards ---"
cat /proc/asound/cards 2>/dev/null || true
echo "--- aplay -l ---"
aplay -l 2>/dev/null || true
echo "--- arecord -l ---"
arecord -l 2>/dev/null || true

echo ""
echo "=== Loaded Modules ==="
lsmod 2>/dev/null | grep -iE 'acp|es83|snd_soc' || true

echo ""
echo "=== UCM2 & WirePlumber ==="
wireplumber --version 2>/dev/null || true
ls -la /usr/share/alsa/ucm2/AMD/acp3x-es83xx /usr/share/alsa/ucm2/conf.d/acp3x-es83xx 2>/dev/null || echo "System UCM2 acp3x-es83xx: not installed"
ls -la "${HOME}/.local/share/alsa/ucm2/AMD/acp3x-es83xx" 2>/dev/null || echo "User UCM2 acp3x-es83xx: not installed"

echo ""
echo "=== Key ES8316 Mixer Controls ==="
CARD_ID="$(awk '/acp3x-?es83xx/ {print $1; exit}' /proc/asound/cards 2>/dev/null || echo 0)"
for ctl in 'Speaker' 'Headphone' 'Headphone Mixer' 'DAC' 'DAC Soft Ramp' 'Left Headphone Mixer Left DAC' 'Right Headphone Mixer Right DAC' 'ADC' 'ADC PGA Gain'; do
  amixer -c "${CARD_ID}" get "$ctl" 2>/dev/null || true
done

echo ""
echo "=== PipeWire Status ==="
wpctl status 2>/dev/null || true
