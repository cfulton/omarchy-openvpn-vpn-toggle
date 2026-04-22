#!/bin/bash
set -eEo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${SCRIPT_DIR}/vpn.conf"

catch_errors() {
  echo "An error occurred. Ensure openvpn3 is installed and the service is running."
  exit 1
}

trap catch_errors ERR

import_config() {
  local config_file config_name
  read -p "Path to .ovpn file: " config_file </dev/tty
  if [[ ! -f "${config_file}" ]]; then
    echo "File not found: ${config_file}"
    exit 1
  fi
  local default_name
  default_name="$(basename "${config_file}" .ovpn)"
  read -p "Config name [${default_name}]: " config_name </dev/tty
  config_name="${config_name:-${default_name}}"
  openvpn3 config-import --config "${config_file}" --name "${config_name}" --persistent
  echo "Imported: ${config_name}"
  echo "${config_name}"
}

disconnect_current() {
  if [[ ! -f "${CONF_FILE}" ]]; then
    return
  fi
  source "${CONF_FILE}"
  if [[ -z "${VPN_NAME:-}" ]]; then
    return
  fi
  local status_line
  status_line=$(openvpn3 sessions-list 2>/dev/null | awk -v cfg="${VPN_NAME}" '
    /Config name:/ {
      val = $0; sub(/.*Config name:[[:space:]]*/, "", val)
      in_block = (val == cfg) ? 1 : 0
    }
    in_block && /Status:/ { print; in_block = 0 }
  ')
  if echo "${status_line}" | grep -qi "connected\|auth\|Connecting"; then
    echo "Disconnecting ${VPN_NAME}..."
    openvpn3 session-manage -c "${VPN_NAME}" --disconnect 2>/dev/null || true
  fi
}

echo "=== VPN Profile Manager ==="
echo ""

configs_output=$(openvpn3 configs-list 2>/dev/null || echo "")

if echo "${configs_output}" | grep -q "No configurations available"; then
  echo "No VPN configurations found in openvpn3."
  echo ""
  read -p "Import a .ovpn file now? (y/N) " -n 1 -r </dev/tty
  echo
  if [[ ! ${REPLY} =~ ^[Yy]$ ]]; then
    echo ""
    echo "To import a configuration manually:"
    echo "  openvpn3 config-import --config /path/to/file.ovpn --name myconfig --persistent"
    exit 0
  fi
  selected_name=$(import_config)
else
  mapfile -t config_names < <(echo "${configs_output}" | awk '
    NR==1 || /^-/ { next }
    {
      sub(/[[:space:]]+[^[:space:]]+[[:space:]]*$/, "")
      gsub(/^[[:space:]]+|[[:space:]]+$/, "")
      if (length($0) > 0) print
    }
  ')

  if [[ ${#config_names[@]} -eq 0 ]]; then
    echo "No configurations found. Run: openvpn3 configs-list"
    exit 1
  fi

  echo "Available VPN profiles:"
  echo ""

  options=("${config_names[@]}" "Import new config" "Cancel")
  select choice in "${options[@]}"; do
    case "${REPLY}" in
      $((${#config_names[@]} + 1)))
        selected_name=$(import_config)
        ;;
      $((${#config_names[@]} + 2)))
        echo "Cancelled"
        exit 0
        ;;
      *)
        if [[ -z "${choice}" ]]; then
          echo "Invalid selection"
          continue
        fi
        selected_name="${choice}"
        ;;
    esac
    break
  done
fi

disconnect_current

cat > "${CONF_FILE}" <<EOF
VPN_NAME="${selected_name}"
EOF
echo "VPN profile set to: ${selected_name}"

echo ""
read -p "Connect now? (Y/n) " -n 1 -r </dev/tty
echo
if [[ ! ${REPLY} =~ ^[Nn]$ ]]; then
  echo ""
  echo "Connecting to ${selected_name}..."
  echo "If SSO is required, your browser will open automatically."
  echo ""
  config_path=$(openvpn3 configs-list --verbose 2>/dev/null | awk -v cfg="${selected_name}" '
    /^\/net\/openvpn\/v3\/configuration\// { path = $1 }
    { name = $0; sub(/[[:space:]].*$/, "", name); if (name == cfg && path != "") { print path; exit } }
  ')
  if [[ -z "${config_path}" ]]; then
    echo "Error: could not find config path for '${selected_name}'"
    exit 1
  fi
  openvpn3 session-start --config-path "${config_path}"
fi

pkill -RTMIN+8 waybar 2>/dev/null || true
