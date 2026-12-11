#!/usr/bin/env bash
set -euo pipefail

MODE="system"
if [[ "${1:-}" == "--user" ]]; then
  MODE="user"
elif [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage:
  sudo ./install.sh          Install system-wide (recommended)
  ./install.sh --user        Install for current user only (no sudo required)
EOF
  exit 0
elif [[ $# -gt 0 ]]; then
  echo "Unknown option: $1 (use --help)" >&2
  exit 1
fi

if [[ "${MODE}" == "system" && $EUID -ne 0 ]]; then
  echo "System-wide installation requires root. Run:" >&2
  echo "  sudo $0" >&2
  echo "Or install for current user only:" >&2
  echo "  $0 --user" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

detect_card_id() {
  if [[ -r /proc/asound/cards ]]; then
    awk '/acp3x-?es83xx/ {print $1; exit}' /proc/asound/cards || true
  fi
}

detect_acp_pci_bdf_underscore() {
  local card_id="$1"
  local dev_path=""
  if [[ -n "${card_id}" && -e "/sys/class/sound/card${card_id}/device" ]]; then
    dev_path="$(readlink -f "/sys/class/sound/card${card_id}/device" 2>/dev/null || true)"
  fi
  if [[ -z "${dev_path}" ]]; then
    local p
    for p in /sys/bus/pci/drivers/snd_acp_pci/0000:* /sys/bus/pci/drivers/snd_rn_pci_acp3x/0000:*; do
      if [[ -e "$p" ]]; then
        dev_path="$p"
        break
      fi
    done
  fi
  local bdf
  bdf="$(echo "${dev_path}" | grep -oE '0000:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-9a-fA-F]' | tail -n 1 || true)"
  if [[ -n "${bdf}" ]]; then
    echo "${bdf//:/_}"
  else
    echo "0000_03_00.5"
  fi
}

detect_wp_minor() {
  if command -v wireplumber >/dev/null 2>&1; then
    wireplumber --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+' | head -n 1 || echo "0.4"
  else
    echo "0.4"
  fi
}

run_user_systemctl() {
  local target_user="$1"
  shift
  local user_uid
  user_uid="$(id -u "${target_user}")"
  if [[ ! -S "/run/user/${user_uid}/bus" ]]; then
    return 0
  fi
  if [[ $EUID -eq 0 && "${target_user}" != "root" ]]; then
    sudo -u "${target_user}" \
      XDG_RUNTIME_DIR="/run/user/${user_uid}" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${user_uid}/bus" \
      systemctl --user "$@" || true
  else
    systemctl --user "$@" || true
  fi
}

CARD_ID="$(detect_card_id)"
if [[ -z "${CARD_ID}" ]]; then
  echo "Warning: 'acp3x-es83xx' sound card was not found in /proc/asound/cards." >&2
  echo "Make sure you are running Linux kernel >= 6.8/6.9 with snd_acp_legacy_mach support." >&2
fi

PCI_BDF_US="$(detect_acp_pci_bdf_underscore "${CARD_ID}")"
DMIC_NODE="alsa_input.pci-${PCI_BDF_US}-platform-acp3x-es83xx.HiFi__hw_acp3xes83xx_1__source"
WP_VER="$(detect_wp_minor)"
WP_MAJOR="${WP_VER%%.*}"
WP_MINOR="${WP_VER#*.}"

render_dmic_filter() {
  local dest="$1"
  sed "s|alsa_input\.pci-[^\" ]*-platform-acp3x-es83xx\.HiFi__hw_acp3xes83xx_1__source|${DMIC_NODE}|g" \
    "${SCRIPT_DIR}/pipewire/10-klwl-dmic-dc-filter.conf" > "${dest}"
  chmod 0644 "${dest}"
}

if [[ "${MODE}" == "system" ]]; then
  UCM2_SYS="/usr/share/alsa/ucm2"
  echo "[1/5] Installing ALSA UCM2 profile to ${UCM2_SYS}..."
  install -d "${UCM2_SYS}/AMD/acp3x-es83xx"
  install -m 0644 "${SCRIPT_DIR}/ucm2/AMD/acp3x-es83xx/acp3x-es83xx.conf" "${UCM2_SYS}/AMD/acp3x-es83xx/acp3x-es83xx.conf"
  install -m 0644 "${SCRIPT_DIR}/ucm2/AMD/acp3x-es83xx/HiFi.conf" "${UCM2_SYS}/AMD/acp3x-es83xx/HiFi.conf"
  install -d "${UCM2_SYS}/conf.d/acp3x-es83xx"
  ln -sfn "../../AMD/acp3x-es83xx/acp3x-es83xx.conf" "${UCM2_SYS}/conf.d/acp3x-es83xx/acp3x-es83xx.conf"

  echo "[2/5] Installing PipeWire DMIC filter (${DMIC_NODE}) and WirePlumber (${WP_VER}) rule..."
  install -d /etc/pipewire/filter-chain.conf.d
  render_dmic_filter /etc/pipewire/filter-chain.conf.d/10-klwl-dmic-dc-filter.conf

  if [[ "${WP_MAJOR}" -eq 0 && "${WP_MINOR}" -lt 5 ]]; then
    install -d /etc/wireplumber/main.lua.d
    install -m 0644 "${SCRIPT_DIR}/wireplumber/51-klwl-no-suspend.lua" /etc/wireplumber/main.lua.d/51-klwl-no-suspend.lua
  else
    install -d /etc/wireplumber/wireplumber.conf.d
    install -m 0644 "${SCRIPT_DIR}/wireplumber/51-klwl-no-suspend.conf" /etc/wireplumber/wireplumber.conf.d/51-klwl-no-suspend.conf
  fi

  echo "[3/5] Cleaning up user-level overrides if present..."
  TARGET_USER="${SUDO_USER:-}"
  if [[ -n "${TARGET_USER}" && "${TARGET_USER}" != "root" ]]; then
    USER_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
    rm -rf "${USER_HOME}/.local/share/alsa/ucm2"
    rm -f "${USER_HOME}/.config/systemd/user/wireplumber.service.d/ucm2.conf"
    rm -f "${USER_HOME}/.config/systemd/user/pipewire.service.d/ucm2.conf"
    rm -f "${USER_HOME}/.config/pipewire/filter-chain.conf.d/10-klwl-dmic-dc-filter.conf"
    rm -f "${USER_HOME}/.config/wireplumber/main.lua.d/51-klwl-no-suspend.lua"
    rm -f "${USER_HOME}/.config/wireplumber/wireplumber.conf.d/51-klwl-no-suspend.conf"
  fi

  echo "[4/5] Initializing ALSA UCM2 state..."
  if [[ -n "${CARD_ID}" ]]; then
    alsaucm -c "hw:${CARD_ID}" reset || true
    alsactl store "${CARD_ID}" || true
  fi

  echo "[5/5] Restarting user PipeWire/WirePlumber services..."
  if [[ -n "${TARGET_USER}" && "${TARGET_USER}" != "root" ]]; then
    run_user_systemctl "${TARGET_USER}" daemon-reload
    run_user_systemctl "${TARGET_USER}" restart pipewire.service pipewire-pulse.service wireplumber.service filter-chain.service
  fi
else
  UCM2_USER="${HOME}/.local/share/alsa/ucm2"
  echo "[1/4] Creating user ALSA UCM2 overlay at ${UCM2_USER}..."
  mkdir -p "${UCM2_USER}/AMD" "${UCM2_USER}/conf.d"
  for item in /usr/share/alsa/ucm2/*; do
    base="$(basename "$item")"
    if [[ "$base" != "AMD" && "$base" != "conf.d" ]]; then
      ln -sfn "$item" "${UCM2_USER}/${base}"
    fi
  done
  for item in /usr/share/alsa/ucm2/AMD/*; do
    ln -sfn "$item" "${UCM2_USER}/AMD/$(basename "$item")"
  done
  for item in /usr/share/alsa/ucm2/conf.d/*; do
    ln -sfn "$item" "${UCM2_USER}/conf.d/$(basename "$item")"
  done
  rm -rf "${UCM2_USER}/AMD/acp3x-es83xx" "${UCM2_USER}/conf.d/acp3x-es83xx"
  cp -a "${SCRIPT_DIR}/ucm2/AMD/acp3x-es83xx" "${UCM2_USER}/AMD/acp3x-es83xx"
  mkdir -p "${UCM2_USER}/conf.d/acp3x-es83xx"
  ln -sfn "../../AMD/acp3x-es83xx/acp3x-es83xx.conf" "${UCM2_USER}/conf.d/acp3x-es83xx/acp3x-es83xx.conf"

  mkdir -p "${HOME}/.config/systemd/user/wireplumber.service.d" "${HOME}/.config/systemd/user/pipewire.service.d"
  cat <<'EOF' > "${HOME}/.config/systemd/user/wireplumber.service.d/ucm2.conf"
[Service]
Environment=ALSA_CONFIG_UCM2=%h/.local/share/alsa/ucm2
EOF
  cp "${HOME}/.config/systemd/user/wireplumber.service.d/ucm2.conf" "${HOME}/.config/systemd/user/pipewire.service.d/ucm2.conf"

  echo "[2/4] Installing PipeWire DMIC filter (${DMIC_NODE}) and WirePlumber (${WP_VER}) rule..."
  mkdir -p "${HOME}/.config/pipewire/filter-chain.conf.d"
  render_dmic_filter "${HOME}/.config/pipewire/filter-chain.conf.d/10-klwl-dmic-dc-filter.conf"

  if [[ "${WP_MAJOR}" -eq 0 && "${WP_MINOR}" -lt 5 ]]; then
    mkdir -p "${HOME}/.config/wireplumber/main.lua.d"
    install -m 0644 "${SCRIPT_DIR}/wireplumber/51-klwl-no-suspend.lua" "${HOME}/.config/wireplumber/main.lua.d/51-klwl-no-suspend.lua"
  else
    mkdir -p "${HOME}/.config/wireplumber/wireplumber.conf.d"
    install -m 0644 "${SCRIPT_DIR}/wireplumber/51-klwl-no-suspend.conf" "${HOME}/.config/wireplumber/wireplumber.conf.d/51-klwl-no-suspend.conf"
  fi

  echo "[3/4] Initializing ALSA UCM2 state..."
  if [[ -n "${CARD_ID}" ]]; then
    ALSA_CONFIG_UCM2="${UCM2_USER}" alsaucm -c "hw:${CARD_ID}" reset || true
  fi

  echo "[4/4] Restarting PipeWire/WirePlumber services..."
  run_user_systemctl "${USER}" daemon-reload
  run_user_systemctl "${USER}" restart pipewire.service pipewire-pulse.service wireplumber.service filter-chain.service
fi

echo ""
echo "Installation complete!"
echo "Check audio devices with: wpctl status"
