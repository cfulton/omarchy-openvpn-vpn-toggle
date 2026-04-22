#!/bin/bash
set -eEo pipefail

# OpenVPN3 VPN Toggle Installer for Omarchy's Waybar
# Supports CloudConnexa SSO via user sessions (no sudo required)

# Can be used as:
# 1. Local install: ./install.sh
# 2. One-liner: curl -fsSL https://raw.githubusercontent.com/cfulton/omarchy-openvpn-vpn-toggle/main/install.sh | bash
# 3. Uninstall: ./install.sh --uninstall

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# GitHub configuration for one-liner mode
GITHUB_USER="cfulton"
GITHUB_REPO="omarchy-openvpn-vpn-toggle"
GITHUB_BRANCH="openvpn3"

# Runtime configuration
WAYBAR_OVPN_SELECTOR="custom-ovpn3"
WAYBAR_OVPN_MODULE_NAME="custom/ovpn3"
WAYBAR_CONFIG_DIR="${HOME}/.config/waybar"
SCRIPTS_DIR="${WAYBAR_CONFIG_DIR}/scripts"
OVPN_SCRIPTS_DIR="${SCRIPTS_DIR}/ovpn-toggle"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || echo "/tmp")"
REPO_SCRIPTS_DIR="${SCRIPT_DIR}/scripts"
TEMP_INSTALL_DIR=""

# Error handling
catch_errors() {
  local exit_code=$?
  if [[ ${exit_code} -ne 0 ]]; then
    print_error "Installation failed with exit code ${exit_code}"
    # Clean up temp directory if it exists
    if [[ -n "${TEMP_INSTALL_DIR}" ]] && [[ -d "${TEMP_INSTALL_DIR}" ]]; then
      rm -rf "${TEMP_INSTALL_DIR}"
    fi
  fi
  return "${exit_code}"
}

exit_handler() {
  local exit_code=$?
  # Clean up temp directory if it exists and installation was successful
  if [[ ${exit_code} -eq 0 ]] && [[ -n "${TEMP_INSTALL_DIR}" ]] && [[ -d "${TEMP_INSTALL_DIR}" ]]; then
    rm -rf "${TEMP_INSTALL_DIR}"
  fi
  exit "${exit_code}"
}

trap catch_errors ERR INT TERM
trap exit_handler EXIT

# Print functions
print_success() {
  echo -e "${GREEN}✓${NC} $1"
}

print_error() {
  echo -e "${RED}✗${NC} $1" >&2
}

print_warning() {
  echo -e "${YELLOW}⚠${NC} $1"
}

print_info() {
  echo -e "${BLUE}ℹ${NC} $1"
}

# Check if scripts need to be downloaded (not running from repo)
need_download() {
  # Check if scripts directory exists
  if [[ ! -d "${REPO_SCRIPTS_DIR}" ]]; then
    return 0
  fi
  
  return 1
}

# Download repository for oneliner mode
download_repository() {
  print_info "Downloading repository..."
  
  TEMP_INSTALL_DIR="/tmp/omarchy-openvpn-vpn-toggle-$$"
  
  # Try git clone first
  if command -v git &>/dev/null; then
    if git clone --depth 1 --branch "${GITHUB_BRANCH}" \
        "https://github.com/${GITHUB_USER}/${GITHUB_REPO}.git" \
        "${TEMP_INSTALL_DIR}" &>/dev/null; then
      print_success "Repository downloaded via git"
      REPO_SCRIPTS_DIR="${TEMP_INSTALL_DIR}/scripts"
      return 0
    fi
  fi
  
  # Fallback to tarball download
  print_info "Downloading repository tarball..."
  local tarball_url="https://github.com/${GITHUB_USER}/${GITHUB_REPO}/archive/refs/heads/${GITHUB_BRANCH}.tar.gz"
  
  mkdir -p "${TEMP_INSTALL_DIR}"
  
  if command -v curl &>/dev/null; then
    if curl -fsSL "${tarball_url}" | tar -xz -C "${TEMP_INSTALL_DIR}" --strip-components=1 2>/dev/null; then
      print_success "Repository downloaded via curl"
      REPO_SCRIPTS_DIR="${TEMP_INSTALL_DIR}/scripts"
      return 0
    fi
  elif command -v wget &>/dev/null; then
    if wget -qO- "${tarball_url}" | tar -xz -C "${TEMP_INSTALL_DIR}" --strip-components=1 2>/dev/null; then
      print_success "Repository downloaded via wget"
      REPO_SCRIPTS_DIR="${TEMP_INSTALL_DIR}/scripts"
      return 0
    fi
  fi
  
  print_error "Failed to download repository"
  print_error "Please install git, curl, or wget"
  exit 1
}

# Uninstall logic
uninstall() {
  echo -e "${BLUE}========================================${NC}"
  echo -e "${BLUE}Uninstalling OpenVPN3 Toggle${NC}"
  echo -e "${BLUE}========================================${NC}\n"

  # 1. Remove scripts
  print_info "Removing scripts..."
  local -a scripts=("vpn-status.sh" "vpn-toggle.sh" "vpn-select.sh" "vpn.conf")
  for script in "${scripts[@]}"; do
    if [[ -f "${OVPN_SCRIPTS_DIR}/${script}" ]]; then
      rm "${OVPN_SCRIPTS_DIR}/${script}"
      print_success "Removed ${script}"
    fi
  done

  # 2. Remove from Waybar config
  print_info "Updating Waybar configuration..."
  local config_file="${WAYBAR_CONFIG_DIR}/config.jsonc"
  if [[ ! -f "${config_file}" ]]; then
    config_file="${WAYBAR_CONFIG_DIR}/config"
  fi

  if [[ -f "${config_file}" ]]; then
    local backup_file="${config_file}.backup.uninstall.$(date +%Y%m%d-%H%M%S)"
    cp "${config_file}" "${backup_file}"
    print_success "Backed up config to ${backup_file}"

    # Remove custom module from modules-right
    if jq -e ".['modules-right'] | index(\"${WAYBAR_OVPN_MODULE_NAME}\")" "${config_file}" &>/dev/null; then
      jq ".['modules-right'] -= [\"${WAYBAR_OVPN_MODULE_NAME}\"]" "${config_file}" > "${config_file}.tmp"
      mv "${config_file}.tmp" "${config_file}"
      print_success "Removed ${WAYBAR_OVPN_MODULE_NAME} from modules-right"
    fi

    # Remove custom module definition
    if jq -e ".['${WAYBAR_OVPN_MODULE_NAME}']" "${config_file}" &>/dev/null; then
      jq "del(.['${WAYBAR_OVPN_MODULE_NAME}'])" "${config_file}" > "${config_file}.tmp"
      mv "${config_file}.tmp" "${config_file}"
      print_success "Removed ${WAYBAR_OVPN_MODULE_NAME} module definition"
    fi
  else
    print_warning "Waybar config file not found"
  fi

  # 3. Remove from Waybar styles
  print_info "Updating Waybar styles..."
  local style_file="${WAYBAR_CONFIG_DIR}/style.css"
  if [[ -f "${style_file}" ]]; then
    local backup_file="${style_file}.backup.uninstall.$(date +%Y%m%d-%H%M%S)"
    cp "${style_file}" "${backup_file}"
    print_success "Backed up style to ${backup_file}"

    if grep -q "#${WAYBAR_OVPN_SELECTOR}" "${style_file}"; then
      sed -i "s/#custom-omarchy,\n#${WAYBAR_OVPN_SELECTOR}/#custom-omarchy/g" "${style_file}"
      # Fallback cleanup if the exact match failed (e.g. user modified it)
      if grep -q "#${WAYBAR_OVPN_SELECTOR}" "${style_file}"; then
         sed -i "/#${WAYBAR_OVPN_SELECTOR}/d" "${style_file}"
      fi
      print_success "Removed #${WAYBAR_OVPN_SELECTOR} from style.css"
    fi
  else
    print_warning "style.css not found"
  fi

  echo ""
  print_success "Uninstallation complete!"
  restart_waybar
  exit 0
}

# Main installation logic
main() {
  # Check for uninstall flag
  if [[ "$1" == "--uninstall" ]]; then
    uninstall
  fi

  echo -e "${BLUE}========================================${NC}"
  echo -e "${BLUE}OpenVPN3 Toggle for Omarchy${NC}"
  echo -e "${BLUE}========================================${NC}\n"

  # Download repository if scripts not present
  if need_download; then
    print_info "Running in one-liner mode"
    download_repository
    echo ""
  fi

  # Check if running as root
  if [[ ${EUID} -eq 0 ]]; then
    print_error "Please do not run this script as root."
    exit 1
  fi

  check_dependencies
  check_openvpn3_configs
  create_waybar_directory
  verify_repo_scripts
  install_scripts
  create_vpn_config
  update_waybar_config
  update_waybar_styles
  show_completion_message
  restart_waybar
}
check_dependencies() {
  print_info "Checking dependencies..."

  local -a missing_deps=()

  if ! command -v openvpn3 &>/dev/null; then
    missing_deps+=("openvpn3")
  fi

  if ! command -v waybar &>/dev/null; then
    missing_deps+=("waybar")
  fi

  if ! command -v jq &>/dev/null; then
    missing_deps+=("jq")
  fi

  if [[ ${#missing_deps[@]} -ne 0 ]]; then
    print_error "Missing dependencies: ${missing_deps[*]}"
    echo ""
    print_info "Install missing dependencies:"
    echo "  sudo pacman -S openvpn3 waybar jq"
    exit 1
  fi

  print_success "All dependencies are installed"
}

check_openvpn3_configs() {
  print_info "Checking for openvpn3 configurations..."

  local configs_output
  configs_output=$(openvpn3 configs-list 2>/dev/null || echo "")

  if echo "${configs_output}" | grep -q "No configurations available"; then
    print_warning "No VPN profiles imported into openvpn3 yet."
    print_info "After installation, import your .ovpn file with:"
    echo "  openvpn3 config-import --config /path/to/file.ovpn --name myconfig --persistent"
    print_info "Or right-click the Waybar VPN icon to import interactively."
    echo ""
    read -p "Continue anyway? (y/N) " -n 1 -r </dev/tty
    echo
    if [[ ! ${REPLY} =~ ^[Yy]$ ]]; then
      exit 1
    fi
  else
    local config_count
    config_count=$(echo "${configs_output}" | awk 'NR==1 || /^-/ {next} /[^[:space:]]/ {count++} END {print count+0}')
    print_success "Found ${config_count} openvpn3 configuration(s)"
  fi
}

create_waybar_directory() {
  if [[ ! -d "${WAYBAR_CONFIG_DIR}" ]]; then
    print_info "Creating Waybar config directory..."
    mkdir -p "${WAYBAR_CONFIG_DIR}"
    print_success "Created ${WAYBAR_CONFIG_DIR}"
  fi
  
  if [[ ! -d "${SCRIPTS_DIR}" ]]; then
    print_info "Creating Waybar scripts directory..."
    mkdir -p "${SCRIPTS_DIR}"
    print_success "Created ${SCRIPTS_DIR}"
  fi

  if [[ ! -d "${OVPN_SCRIPTS_DIR}" ]]; then
    print_info "Creating Waybar VPN scripts directory..."
    mkdir -p "${OVPN_SCRIPTS_DIR}"
    print_success "Created ${OVPN_SCRIPTS_DIR}"
  fi
}

verify_repo_scripts() {
  if [[ ! -d "${REPO_SCRIPTS_DIR}" ]]; then
    print_error "Scripts directory not found: ${REPO_SCRIPTS_DIR}"
    print_error "Please ensure you're running this script from the repository root."
    exit 1
  fi
}

install_scripts() {
  print_info "Installing VPN toggle scripts..."

  local -a scripts=("vpn-status.sh" "vpn-toggle.sh" "vpn-select.sh")
  
  for script in "${scripts[@]}"; do
    if [[ -f "${REPO_SCRIPTS_DIR}/${script}" ]]; then
      cp "${REPO_SCRIPTS_DIR}/${script}" "${OVPN_SCRIPTS_DIR}/"
      chmod +x "${OVPN_SCRIPTS_DIR}/${script}"
      print_success "Installed ${script}"
    else
      print_error "Script not found: ${REPO_SCRIPTS_DIR}/${script}"
      exit 1
    fi
  done
}

create_vpn_config() {
  if [[ ! -f "${OVPN_SCRIPTS_DIR}/vpn.conf" ]]; then
    local first_config=""
    local configs_output
    configs_output=$(openvpn3 configs-list 2>/dev/null || echo "")
    first_config=$(echo "${configs_output}" | awk '
      NR==1 || /^-/ { next }
      {
        sub(/[[:space:]]+[^[:space:]]+[[:space:]]*$/, "")
        gsub(/^[[:space:]]+|[[:space:]]+$/, "")
        if (length($0) > 0) { print; exit }
      }
    ')

    if [[ -n "${first_config}" ]]; then
      cat > "${OVPN_SCRIPTS_DIR}/vpn.conf" <<EOF
VPN_NAME="${first_config}"
EOF
      print_success "Created vpn.conf with default profile: ${first_config}"
    else
      cat > "${OVPN_SCRIPTS_DIR}/vpn.conf" <<EOF
VPN_NAME=""
EOF
      print_warning "Created empty vpn.conf. Right-click the VPN icon to select a profile."
    fi
  else
    print_info "vpn.conf already exists, skipping..."
  fi
}

update_waybar_config() {
  print_info "Updating Waybar configuration..."

  local config_file="${WAYBAR_CONFIG_DIR}/config.jsonc"
  if [[ ! -f "${config_file}" ]]; then
    config_file="${WAYBAR_CONFIG_DIR}/config"
  fi

  if [[ ! -f "${config_file}" ]]; then
    print_warning "Waybar config file not found at ${config_file}"
    return 0
  fi

  local backup_file="${config_file}.backup.$(date +%Y%m%d-%H%M%S)"
  cp "${config_file}" "${backup_file}"
  print_success "Backed up existing config to ${backup_file}"

  # Check if the configured module already exists
  if jq -e --arg module_name "${WAYBAR_OVPN_MODULE_NAME}" '.[ $module_name ]' "${config_file}" &>/dev/null; then
    print_info "${WAYBAR_OVPN_MODULE_NAME} already present in Waybar config"
    return 0
  fi

  # Add the configured module to modules-right after network
  if jq -e '.["modules-right"]' "${config_file}" &>/dev/null; then
    # Find network and insert the configured module right after it, preserving order
    jq --arg module_name "${WAYBAR_OVPN_MODULE_NAME}" '.["modules-right"] = (
      .["modules-right"] | 
      to_entries | 
      map(
        if .value == "network" then 
          [., {"key": (.key + 0.5), "value": $module_name}]
        else 
          .
        end
      ) | 
      flatten | 
      sort_by(.key) | 
      map(.value)
    )' "${config_file}" > "${config_file}.tmp"
    mv "${config_file}.tmp" "${config_file}"
    print_success "Added ${WAYBAR_OVPN_MODULE_NAME} to modules-right after network"
  else
    print_warning "Could not find modules-right in config"
  fi

  # Add the configured module definition
  jq \
    --arg module_name "${WAYBAR_OVPN_MODULE_NAME}" \
    --arg scripts_dir "${OVPN_SCRIPTS_DIR}" '. += {
    ($module_name): {
      "format": "{icon}",
      "format-icons": {
        "default": "",
        "none": "󰻍",
        "connected": "󰦝",
        "disconnected": "󰦜",
        "authenticating": "󱦛",
        "connecting": "󱆣",
        "error": "󰫝"
      },
      "interval": 3,
      "return-type": "json",
      "exec": ($scripts_dir + "/vpn-status.sh"),
      "on-click": ($scripts_dir + "/vpn-toggle.sh"),
      "on-click-right": ("omarchy-launch-floating-terminal-with-presentation " + $scripts_dir + "/vpn-select.sh"),
      "signal": 8
    }
  }' "${config_file}" > "${config_file}.tmp"
  
  mv "${config_file}.tmp" "${config_file}"
  print_success "Added ${WAYBAR_OVPN_MODULE_NAME} module definition"
}

update_waybar_styles() {
  print_info "Updating Waybar styles..."

  local style_file="${WAYBAR_CONFIG_DIR}/style.css"

  if [[ -f "${style_file}" ]]; then
    local backup_file="${style_file}.backup.$(date +%Y%m%d-%H%M%S)"
    cp "${style_file}" "${backup_file}"
    print_success "Backed up existing style to ${backup_file}"
    
    # Add module selector alongside #custom-omarchy
    if grep -q "#${WAYBAR_OVPN_SELECTOR}" "${style_file}"; then
      print_info "#${WAYBAR_OVPN_SELECTOR} already present in style.css"
    elif grep -q "#custom-omarchy" "${style_file}"; then
      sed -i "s/#custom-omarchy/#custom-omarchy,\\n#${WAYBAR_OVPN_SELECTOR}/g" "${style_file}"
      print_success "Added #${WAYBAR_OVPN_SELECTOR} to style.css alongside #custom-omarchy"
    else
      print_warning "Could not find #custom-omarchy in style.css"
    fi
  else
    print_warning "style.css not found at ${style_file}"
  fi
}
show_completion_message() {
  echo ""
  print_success "Installation complete!"
  echo ""
  print_info "Next steps:"
  echo "  1. Restart Waybar (you'll be prompted next)"
  echo "  2. Import your CloudConnexa .ovpn profile if not already done:"
  echo "     openvpn3 config-import --config ~/Downloads/myprofile.ovpn --name myprofile --persistent"
  echo "  3. Right-click the VPN icon to select a profile"
  echo "  4. Left-click the VPN icon to connect — your browser will open for SSO login"
  echo ""
  print_info "No sudo configuration required — openvpn3 runs as a user service."
  echo ""
}

restart_waybar() {
  echo ""
  read -p "Would you like to restart Waybar now? (Y/n) " -n 1 -r </dev/tty
  echo
  
  if [[ ${REPLY} =~ ^[Nn]$ ]]; then
    print_info "Skipping Waybar restart"
    print_info "Remember to restart Waybar manually: killall waybar && waybar &"
    return 0
  fi
  
  print_info "Restarting Waybar..."
  if pgrep -x waybar >/dev/null; then
    killall waybar
    sleep 0.5
  fi
  
  waybar &>/dev/null &
  print_success "Waybar restarted"
}

main "$@"
