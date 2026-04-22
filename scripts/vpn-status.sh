#!/bin/bash
set -eEo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${SCRIPT_DIR}/vpn.conf"

output_status() {
  local alt="$1"
  local text="$2"
  local tooltip="$3"
  echo "{\"text\":\"${text}\",\"alt\":\"${alt}\",\"class\":\"${alt}\",\"tooltip\":\"${tooltip}\"}"
}

catch_errors() {
  output_status "error" "VPN?" "VPN status check failed"
  exit 0
}

trap catch_errors ERR INT TERM

if [[ ! -f "${CONF_FILE}" ]]; then
  output_status "none" "" "VPN not configured. Right-click to select a profile."
  exit 0
fi

source "${CONF_FILE}"

if [[ -z "${VPN_NAME:-}" ]]; then
  output_status "none" "" "No VPN profile selected. Right-click to select a profile."
  exit 0
fi

sessions_output=$(openvpn3 sessions-list 2>/dev/null || echo "")

if [[ -z "${sessions_output}" ]] || echo "${sessions_output}" | grep -q "No sessions available"; then
  output_status "disconnected" "" "${VPN_NAME}: Disconnected"
  exit 0
fi

status_line=$(echo "${sessions_output}" | awk -v cfg="${VPN_NAME}" '
  /Config name:/ {
    val = $0; sub(/.*Config name:[[:space:]]*/, "", val)
    in_block = (val == cfg) ? 1 : 0
  }
  in_block && /Status:/ { print; in_block = 0 }
' | head -1)

if [[ -z "${status_line}" ]]; then
  output_status "disconnected" "" "${VPN_NAME}: Disconnected"
elif echo "${status_line}" | grep -qi "Client connected"; then
  output_status "connected" "" "${VPN_NAME}: Connected"
elif echo "${status_line}" | grep -qi "auth\|Authenticat"; then
  output_status "authenticating" "" "${VPN_NAME}: Authenticating — check your browser"
elif echo "${status_line}" | grep -qi "Connecting\|Reconnecting"; then
  output_status "connecting" "" "${VPN_NAME}: Connecting..."
else
  output_status "disconnected" "" "${VPN_NAME}: Disconnected"
fi
