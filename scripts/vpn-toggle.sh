#!/bin/bash
set -eEo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_FILE="${SCRIPT_DIR}/vpn.conf"
LOG_FILE="/tmp/vpn-toggle.log"
SESSION_OUTPUT="/tmp/vpn-session-start.log"

catch_errors() {
  local exit_code=$?
  echo "[$(date)] vpn-toggle.sh error (exit ${exit_code})" >> "${LOG_FILE}"
  pkill -RTMIN+8 waybar 2>/dev/null || true
}

exit_handler() {
  pkill -RTMIN+8 waybar 2>/dev/null || true
}

trap catch_errors ERR
trap exit_handler EXIT

get_config_path() {
  local config_name="$1"
  openvpn3 configs-list --verbose 2>/dev/null | awk -v cfg="${config_name}" '
    /^\/net\/openvpn\/v3\/configuration\// { path = $1 }
    {
      name = $0; sub(/[[:space:]].*$/, "", name)
      if (name == cfg && path != "") { print path; exit }
    }
  '
}

get_session_status() {
  local config_name="$1"
  local output
  output=$(openvpn3 sessions-list 2>/dev/null || echo "")

  if [[ -z "${output}" ]] || echo "${output}" | grep -q "No sessions available"; then
    echo "disconnected"
    return
  fi

  local status_line
  status_line=$(echo "${output}" | awk -v cfg="${config_name}" '
    /Config name:/ {
      val = $0; sub(/.*Config name:[[:space:]]*/, "", val)
      in_block = (val == cfg) ? 1 : 0
    }
    in_block && /Status:/ { print; in_block = 0 }
  ')

  if [[ -z "${status_line}" ]]; then
    echo "disconnected"
  elif echo "${status_line}" | grep -qi "Client connected"; then
    echo "connected"
  elif echo "${status_line}" | grep -qi "auth\|Authenticat"; then
    echo "authenticating"
  elif echo "${status_line}" | grep -qi "Connecting\|Reconnecting"; then
    echo "connecting"
  else
    echo "disconnected"
  fi
}

echo "[$(date)] vpn-toggle.sh started" >> "${LOG_FILE}"

if [[ ! -f "${CONF_FILE}" ]]; then
  echo "[$(date)] vpn.conf not found" >> "${LOG_FILE}"
  exit 1
fi

source "${CONF_FILE}"

if [[ -z "${VPN_NAME:-}" ]]; then
  echo "[$(date)] VPN_NAME not set in vpn.conf" >> "${LOG_FILE}"
  exit 1
fi

current_status=$(get_session_status "${VPN_NAME}")
echo "[$(date)] Current status: ${current_status}" >> "${LOG_FILE}"

if [[ "${current_status}" == "connected" ]] || \
   [[ "${current_status}" == "authenticating" ]] || \
   [[ "${current_status}" == "connecting" ]]; then
  echo "[$(date)] Disconnecting ${VPN_NAME}..." >> "${LOG_FILE}"
  openvpn3 session-manage -c "${VPN_NAME}" --disconnect >> "${LOG_FILE}" 2>&1 || true
  echo "[$(date)] Disconnected" >> "${LOG_FILE}"
else
  echo "[$(date)] Connecting to ${VPN_NAME}..." >> "${LOG_FILE}"

  config_path=$(get_config_path "${VPN_NAME}")
  if [[ -z "${config_path}" ]]; then
    echo "[$(date)] Config path not found for: ${VPN_NAME}" >> "${LOG_FILE}"
    exit 1
  fi
  echo "[$(date)] Config path: ${config_path}" >> "${LOG_FILE}"

  rm -f "${SESSION_OUTPUT}"
  openvpn3 session-start --config-path "${config_path}" > "${SESSION_OUTPUT}" 2>&1 &

  auth_opened=false
  for attempt in $(seq 1 60); do
    sleep 2
    pkill -RTMIN+8 waybar 2>/dev/null || true

    new_status=$(get_session_status "${VPN_NAME}")
    echo "[$(date)] Poll ${attempt}: ${new_status}" >> "${LOG_FILE}"

    if [[ "${new_status}" == "connected" ]]; then
      echo "[$(date)] Connected successfully" >> "${LOG_FILE}"
      break
    fi

    if [[ "${auth_opened}" == "false" ]]; then
      auth_url=$(grep -o 'https\?://[^[:space:]]*' "${SESSION_OUTPUT}" 2>/dev/null | head -1 || echo "")
      if [[ -n "${auth_url}" ]]; then
        echo "[$(date)] Opening auth URL: ${auth_url}" >> "${LOG_FILE}"
        xdg-open "${auth_url}" &
        auth_opened=true
      fi
    fi
  done

  rm -f "${SESSION_OUTPUT}"
fi
