#!/usr/bin/env bash
set -euo pipefail

MODE="system"
if [[ "${1:-}" == "--user" ]]; then
  MODE="user"
elif [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  cat <<'EOF'
Usage:
  sudo ./uninstall.sh        Remove system-wide and user-level installation
  ./uninstall.sh --user      Remove user-level installation only
EOF
  exit 0
elif [[ $# -gt 0 ]]; then
  echo "Unknown option: $1 (use --help)" >&2
  exit 1
fi

if [[ "${MODE}" == "system" && $EUID -ne 0 ]]; then
  echo "System-wide uninstall requires root. Run: sudo $0" >&2
  exit 1
fi

remove_user_files() {
  local user_home="$1"
  rm -rf "${user_home}/.local/share/alsa/ucm2"
  rm -f "${user_home}/.config/systemd/user/wireplumber.service.d/ucm2.conf"
  rm -f "${user_home}/.config/systemd/user/pipewire.service.d/ucm2.conf"
  rm -f "${user_home}/.config/pipewire/filter-chain.conf.d/10-klwl-dmic-dc-filter.conf"
  rm -f "${user_home}/.config/wireplumber/main.lua.d/51-klwl-no-suspend.lua"
  rm -f "${user_home}/.config/wireplumber/wireplumber.conf.d/51-klwl-no-suspend.conf"
}

restart_user_audio() {
  local target_user="$1"
  local user_uid
  user_uid="$(id -u "${target_user}")"
  if [[ ! -S "/run/user/${user_uid}/bus" ]]; then
    return 0
  fi
  if [[ $EUID -eq 0 && "${target_user}" != "root" ]]; then
    sudo -u "${target_user}" \
      XDG_RUNTIME_DIR="/run/user/${user_uid}" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${user_uid}/bus" \
      systemctl --user daemon-reload || true
    sudo -u "${target_user}" \
      XDG_RUNTIME_DIR="/run/user/${user_uid}" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${user_uid}/bus" \
      systemctl --user restart pipewire.service pipewire-pulse.service wireplumber.service filter-chain.service || true
  else
    systemctl --user daemon-reload || true
    systemctl --user restart pipewire.service pipewire-pulse.service wireplumber.service filter-chain.service || true
  fi
}

if [[ "${MODE}" == "system" ]]; then
  UCM2_SYS="/usr/share/alsa/ucm2"
  rm -rf "${UCM2_SYS}/AMD/acp3x-es83xx"
  rm -rf "${UCM2_SYS}/conf.d/acp3x-es83xx"
  rm -f /etc/pipewire/filter-chain.conf.d/10-klwl-dmic-dc-filter.conf
  rm -f /etc/wireplumber/main.lua.d/51-klwl-no-suspend.lua
  rm -f /etc/wireplumber/wireplumber.conf.d/51-klwl-no-suspend.conf

  TARGET_USER="${SUDO_USER:-}"
  if [[ -n "${TARGET_USER}" && "${TARGET_USER}" != "root" ]]; then
    USER_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
    remove_user_files "${USER_HOME}"
    restart_user_audio "${TARGET_USER}"
  fi
else
  remove_user_files "${HOME}"
  restart_user_audio "${USER}"
fi

echo "Uninstalled Huawei KLVL / acp3x-es83xx audio fix."
