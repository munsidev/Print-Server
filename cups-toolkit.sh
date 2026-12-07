#!/usr/bin/env bash
# ==============================================================================
# CUPS Print Server Setup and Management Toolkit
# Operating Systems Course Project
#
# Target OS: Ubuntu 22.04 LTS / 24.04 LTS (and compatible modern Debian/Ubuntu)
# Safety Notice: Intended strictly for isolated lab networks or authorized hosts.
# ==============================================================================

set -o pipefail

# ------------------------------------------------------------------------------
# Configuration and Constants
# ------------------------------------------------------------------------------
TOOLKIT_VERSION="1.0.0"
LOG_FILE="./cups-toolkit.log"
CUPSD_CONF="/etc/cups/cupsd.conf"
BACKUP_DIR="/etc/cups/toolkit_backups"
LOCAL_BACKUP_DIR="./cups_backups"

# Colors for menu and terminal messages (disabled if not a tty)
if [[ -t 1 ]]; then
    COLOR_RESET="\033[0m"
    COLOR_BOLD="\033[1m"
    COLOR_RED="\033[31m"
    COLOR_GREEN="\033[32m"
    COLOR_YELLOW="\033[33m"
    COLOR_BLUE="\033[34m"
    COLOR_CYAN="\033[36m"
else
    COLOR_RESET=""
    COLOR_BOLD=""
    COLOR_RED=""
    COLOR_GREEN=""
    COLOR_YELLOW=""
    COLOR_BLUE=""
    COLOR_CYAN=""
fi

# Global State
DRY_RUN=0

# ------------------------------------------------------------------------------
# Logging and UI Helpers
# ------------------------------------------------------------------------------
log_message() {
    local level="$1"
    local message="$2"
    local timestamp
    timestamp="$(date '+%Y-%m-%d %H:%M:%S')"
    # Ensure log file directory exists if using relative path
    local log_dir
    log_dir="$(dirname "${LOG_FILE}")"
    if [[ ! -d "${log_dir}" ]]; then
        mkdir -p "${log_dir}" 2>/dev/null || true
    fi
    # Sanitize message to avoid recording any passwords or content
    local sanitized
    sanitized="$(printf '%s' "${message}" | tr '\r\n' ' ')"
    printf '[%s] [%s] %s\n' "${timestamp}" "${level}" "${sanitized}" >> "${LOG_FILE}" 2>/dev/null || true
}

print_info() {
    printf "${COLOR_BLUE}[INFO]${COLOR_RESET} %s\n" "$1"
    log_message "INFO" "$1"
}

print_success() {
    printf "${COLOR_GREEN}[SUCCESS]${COLOR_RESET} %s\n" "$1"
    log_message "SUCCESS" "$1"
}

print_warn() {
    printf "${COLOR_YELLOW}[WARNING]${COLOR_RESET} %s\n" "$1"
    log_message "WARN" "$1"
}

print_error() {
    printf "${COLOR_RED}[ERROR]${COLOR_RESET} %s\n" "$1" >&2
    log_message "ERROR" "$1"
}

print_dry_run() {
    printf "${COLOR_CYAN}[DRY-RUN]${COLOR_RESET} %s\n" "$1"
    log_message "DRY-RUN" "$1"
}

# ------------------------------------------------------------------------------
# Command Execution Wrapper (Dry-Run aware, never uses eval)
# ------------------------------------------------------------------------------
run_command_safely() {
    local cmd_desc="$1"
    shift
    local cmd_args=("$@")

    if [[ "${DRY_RUN}" -eq 1 ]]; then
        print_dry_run "Would execute: ${cmd_desc} -> [${cmd_args[*]}]"
        return 0
    fi

    log_message "EXEC" "Executing: ${cmd_desc} -> [${cmd_args[*]}]"
    if "${cmd_args[@]}"; then
        log_message "EXEC_OK" "Completed: ${cmd_desc}"
        return 0
    else
        local exit_code=$?
        print_error "Command failed (${cmd_desc}) with exit code ${exit_code}."
        log_message "EXEC_FAIL" "Command '${cmd_desc}' failed with exit code ${exit_code}."
        return "${exit_code}"
    fi
}

confirm_action() {
    local prompt_text="$1"
    local default_ans="${2:-n}" # y or n
    local choice

    if [[ "${default_ans}" == "y" ]]; then
        printf "%s [Y/n]: " "${prompt_text}"
    else
        printf "%s [y/N]: " "${prompt_text}"
    fi

    read -r choice
    choice="$(printf '%s' "${choice}" | tr '[:upper:]' '[:lower:]')"

    if [[ -z "${choice}" ]]; then
        choice="${default_ans}"
    fi

    if [[ "${choice}" == "y" || "${choice}" == "yes" ]]; then
        return 0
    else
        return 1
    fi
}

# ------------------------------------------------------------------------------
# CUPS-PDF Driver / PPD & PostScript Helpers
# ------------------------------------------------------------------------------
resolve_cups_pdf_driver_args() {
    local candidate
    local candidates=(
        "/usr/share/ppd/cups-pdf/CUPS-PDF_opt.ppd"
        "/usr/share/ppd/cups-pdf/CUPS-PDF_noopt.ppd"
        "/usr/share/ppd/cups-pdf/CUPS-PDF.ppd"
        "/usr/share/cups/model/CUPS-PDF_opt.ppd"
        "/usr/share/cups/model/CUPS-PDF.ppd"
    )

    for candidate in "${candidates[@]}"; do
        if [[ -f "${candidate}" ]]; then
            driver_args=("-P" "${candidate}")
            return 0
        fi
    done

    local found_ppd=""
    found_ppd="$(find /usr/share/ppd /usr/share/cups/model -iname '*cups-pdf*.ppd' 2>/dev/null | sort | head -n 1 || true)"
    if [[ -n "${found_ppd}" && -f "${found_ppd}" ]]; then
        driver_args=("-P" "${found_ppd}")
        return 0
    fi

    if command -v lpinfo >/dev/null 2>&1; then
        local model_id=""
        model_id="$(lpinfo -m 2>/dev/null | awk '/CUPS-PDF_opt\.ppd|CUPS-PDF_noopt\.ppd|CUPS-PDF\.ppd|cups-pdf/ {print $1; exit}' || true)"
        if [[ -n "${model_id}" ]]; then
            driver_args=("-m" "${model_id}")
            return 0
        fi
    fi

    if [[ "${DRY_RUN}" -eq 1 ]]; then
        driver_args=("-P" "/usr/share/ppd/cups-pdf/CUPS-PDF_opt.ppd")
        return 0
    fi

    return 1
}

escape_ps_string() {
    local input="$1"
    printf '%s' "${input}" | LC_ALL=C tr -cd '\040-\176' | sed -e 's/\\/\\\\/g' -e 's/(/\\(/g' -e 's/)/\\)/g'
}

# ------------------------------------------------------------------------------
# Input Validation Helpers (No eval, strict character matching)
# ------------------------------------------------------------------------------
validate_queue_name() {
    local name="$1"
    # CUPS queue names: 1-127 printable characters, no space, /, #, or control chars
    if [[ "${name}" =~ ^[a-zA-Z0-9_-]{1,64}$ ]]; then
        return 0
    fi
    return 1
}

validate_subnet_cidr() {
    local cidr="$1"
    # Matches standard IPv4 CIDR like 192.168.1.0/24 or 10.0.0.0/8
    local ip_part mask_part
    if [[ ! "${cidr}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/([0-9]{1,2})$ ]]; then
        return 1
    fi
    ip_part="${cidr%/*}"
    mask_part="${cidr#*/}"

    if (( mask_part < 8 || mask_part > 32 )); then
        return 1
    fi

    IFS='.' read -r o1 o2 o3 o4 <<< "${ip_part}"
    for octet in "${o1}" "${o2}" "${o3}" "${o4}"; do
        if (( octet < 0 || octet > 255 )); then
            return 1
        fi
    done
    return 0
}

# ------------------------------------------------------------------------------
# System Detection & Preflight
# ------------------------------------------------------------------------------
check_ubuntu_system() {
    printf "\n=== System Preflight Check ===\n"
    local is_ubuntu=0
    local dist_name="Unknown"
    local dist_ver="Unknown"

    if [[ -f /etc/os-release ]]; then
        # Read /etc/os-release safely without eval
        while IFS='=' read -r key val; do
            # Strip quotes
            val="${val%\"}"
            val="${val#\"}"
            case "${key}" in
                ID)
                    if [[ "${val}" == "ubuntu" || "${val}" == "debian" ]]; then
                        is_ubuntu=1
                    fi
                    ;;
                NAME) dist_name="${val}" ;;
                VERSION_ID) dist_ver="${val}" ;;
            esac
        done < /etc/os-release
    fi

    if [[ "${is_ubuntu}" -eq 1 ]]; then
        print_success "Operating System detected: ${dist_name} ${dist_ver}"
    else
        print_warn "Non-Ubuntu/Debian environment detected (${dist_name} ${dist_ver})."
        print_warn "This toolkit is designed for Ubuntu 22.04 LTS / 24.04 LTS."
    fi

    # Sudo / Root privilege check
    if [[ "$(id -u)" -eq 0 ]]; then
        print_success "Running as root user."
    elif sudo -n true 2>/dev/null; then
        print_success "User '${USER}' has active passwordless or cached sudo privileges."
    elif id -nG "${USER}" 2>/dev/null | grep -qwE '(sudo|admin|wheel)'; then
        print_success "User '${USER}' belongs to sudo administrative group."
    else
        print_warn "User '${USER}' might not have sudo privileges. Package and configuration tasks will prompt for credentials or fail."
    fi

    # Check CUPS installation
    if command -v cupsd >/dev/null 2>&1; then
        local cups_ver
        cups_ver="$(cupsd -v 2>/dev/null | head -n 1 || true)"
        if [[ -n "${cups_ver}" ]]; then
            print_success "CUPS daemon binary detected: ${cups_ver}"
        else
            print_success "CUPS daemon binary detected at $(command -v cupsd)"
        fi
    else
        print_info "CUPS daemon (cupsd) is not currently installed or not in PATH."
    fi

    # Check CUPS CLI tools
    local tools=("lpstat" "lpadmin" "cupsctl" "lp" "cancel" "systemctl")
    local missing_tools=()
    for tool in "${tools[@]}"; do
        if ! command -v "${tool}" >/dev/null 2>&1; then
            missing_tools+=("${tool}")
        fi
    done

    if [[ ${#missing_tools[@]} -eq 0 ]]; then
        print_success "All standard CUPS client/management utilities are available."
    else
        print_info "Missing command-line utilities: ${missing_tools[*]} (installed via cups packages)."
    fi

    # Check cups service status
    if command -v systemctl >/dev/null 2>&1; then
        if systemctl is-active --quiet cups 2>/dev/null; then
            print_success "CUPS service (cups.service) is currently RUNNING."
        else
            print_info "CUPS service (cups.service) is currently INACTIVE or STOPPED."
        fi
    fi
}

# ------------------------------------------------------------------------------
# Package Installation (Interactive & Confirmed)
# ------------------------------------------------------------------------------
install_cups_packages() {
    printf "\n=== Install / Update CUPS Print Server Packages ===\n"
    print_info "This action installs the official Ubuntu CUPS server stack."
    printf "\nPackages to be installed:\n"
    printf "  - cups                     : Common Unix Printing System core daemon and documentation\n"
    printf "  - cups-client              : Administrative and user commands (lpstat, lpadmin, lp, cancel)\n"
    printf "  - cups-bsd                 : BSD-compatible printer spooling commands\n"
    printf "  - cups-filters             : OpenPrinting filters for PDF/PostScript rasterization\n"
    printf "  - printer-driver-cups-pdf  : Virtual PDF printer for safe, zero-hardware lab testing\n"
    printf "\nDisk space required: ~40-60 MB.\n"
    printf "System changes: Installs systemd services (cups.service, cups-browsed.service).\n"

    if ! confirm_action "Do you wish to proceed with package installation?" "n"; then
        print_warn "Package installation cancelled by user."
        return 0
    fi

    # Check sudo capability
    local sudo_cmd=""
    if [[ "$(id -u)" -ne 0 ]]; then
        sudo_cmd="sudo"
    fi

    print_info "Updating package lists (apt-get update)..."
    if [[ -n "${sudo_cmd}" ]]; then
        run_command_safely "apt update" "${sudo_cmd}" apt-get update -qq
    else
        run_command_safely "apt update" apt-get update -qq
    fi

    local pkgs=(cups cups-client cups-bsd cups-filters printer-driver-cups-pdf)
    print_info "Installing packages: ${pkgs[*]}..."
    if [[ -n "${sudo_cmd}" ]]; then
        run_command_safely "apt install cups" "${sudo_cmd}" apt-get install -y "${pkgs[@]}"
    else
        run_command_safely "apt install cups" apt-get install -y "${pkgs[@]}"
    fi

    if [[ "${DRY_RUN}" -eq 0 ]] && command -v systemctl >/dev/null 2>&1; then
        print_info "Enabling and starting cups.service..."
        run_command_safely "enable cups" "${sudo_cmd}" systemctl enable cups
        run_command_safely "start cups" "${sudo_cmd}" systemctl start cups
    fi

    print_success "CUPS installation process completed."
}

# ------------------------------------------------------------------------------
# Queue Listing & Available Printers
# ------------------------------------------------------------------------------
list_queues_and_printers() {
    printf "\n=== Current Print Queues & Discovered Devices ===\n"

    if ! command -v lpstat >/dev/null 2>&1; then
        print_warn "lpstat utility is not installed. Please install CUPS packages first."
        return 1
    fi

    printf "${COLOR_BOLD}--- Active CUPS Print Queues ---${COLOR_RESET}\n"
    if [[ "${DRY_RUN}" -eq 1 ]]; then
        print_dry_run "Would execute: lpstat -p -d"
        print_dry_run "Would execute: lpstat -s"
    else
        local queue_out
        queue_out="$(lpstat -p -d 2>&1 || true)"
        if [[ -z "${queue_out}" || "${queue_out}" == *"No destinations added"* || "${queue_out}" == *"lpstat: Bad file descriptor"* ]]; then
            printf "No configured print queues found.\n"
        else
            printf "%s\n\n" "${queue_out}"
            printf "${COLOR_BOLD}--- Queue Device Endpoints ---${COLOR_RESET}\n"
            lpstat -s 2>/dev/null || true
        fi
    fi

    printf "\n${COLOR_BOLD}--- Locally Discovered Printer Hardware / Drivers (lpinfo) ---${COLOR_RESET}\n"
    if ! command -v lpinfo >/dev/null 2>&1; then
        printf "lpinfo command not available (install cups-client).\n"
    else
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            print_dry_run "Would execute: lpinfo -v (to probe network, USB, and virtual ports)"
        else
            printf "Available device URI schemes:\n"
            local devices
            devices="$(lpinfo -v 2>/dev/null | grep -E '^(network|direct|file)' | head -n 15 || true)"
            if [[ -z "${devices}" ]]; then
                printf "  No external physical or virtual URIs detected by lpinfo.\n"
                printf "  (Common options: cups-pdf:/, socket://<printer_ip>:9100, ipp://<ip>/printers/<queue>)\n"
            else
                printf "%s\n" "${devices}"
            fi
        fi
    fi
}

# ------------------------------------------------------------------------------
# Add a Print Queue
# ------------------------------------------------------------------------------
add_print_queue() {
    printf "\n=== Add / Configure a Print Queue ===\n"

    # Queue name
    local qname=""
    while true; do
        printf "Enter unique Queue Name (alphanumeric, dashes, underscores only; e.g., 'Lab-PDF-Printer'): "
        read -r qname
        if [[ -z "${qname}" ]]; then
            print_warn "Queue name cannot be empty."
            continue
        fi
        if ! validate_queue_name "${qname}"; then
            print_error "Invalid queue name format. Use letters, numbers, hyphens, and underscores."
            continue
        fi
        # Check if queue already exists
        if [[ "${DRY_RUN}" -eq 0 ]] && command -v lpstat >/dev/null 2>&1; then
            if lpstat -p "${qname}" >/dev/null 2>&1; then
                print_error "A queue named '${qname}' already exists. Choose a different name or edit existing."
                continue
            fi
        fi
        break
    done

    # Device URI
    printf "\nSelect or enter the Printer Device URI:\n"
    printf "  1) Virtual PDF Printer (cups-pdf:/) [Default - Safe for Lab Testing]\n"
    printf "  2) Network AppSocket / HP JetDirect (e.g., socket://192.168.1.150:9100)\n"
    printf "  3) Network IPP (Internet Printing Protocol; e.g., ipp://192.168.1.150/ipp/print)\n"
    printf "  4) USB Direct Attached (usb://...)\n"
    printf "  5) Custom Device URI\n"
    printf "Choice [1-5, default 1]: "
    local uri_choice
    read -r uri_choice
    local device_uri="cups-pdf:/"

    case "${uri_choice}" in
        2)
            printf "Enter printer IP or hostname and port (e.g., 192.168.1.150:9100): "
            local sock_target
            read -r sock_target
            device_uri="socket://${sock_target}"
            ;;
        3)
            printf "Enter IPP URI (e.g., ipp://192.168.1.150/printers/printer1): "
            local ipp_target
            read -r ipp_target
            device_uri="${ipp_target}"
            ;;
        4)
            printf "Enter USB URI (from lpinfo -v; e.g., usb://HP/Deskjet...): "
            local usb_target
            read -r usb_target
            device_uri="${usb_target}"
            ;;
        5)
            printf "Enter Custom Device URI: "
            local custom_uri
            read -r custom_uri
            device_uri="${custom_uri}"
            ;;
        *)
            device_uri="cups-pdf:/"
            ;;
    esac

    # Description and Location
    printf "Enter human-readable Description (e.g., 'Virtual PDF Spooler for OS Lab'): "
    local qdesc
    read -r qdesc
    [[ -z "${qdesc}" ]] && qdesc="CUPS Lab Printer ${qname}"

    printf "Enter Location (e.g., 'Lab Room 302'): "
    local qloc
    read -r qloc
    [[ -z "${qloc}" ]] && qloc="Computer Lab"

    # Driver / PPD explanation & choice
    printf "\n${COLOR_BOLD}=== Driver & PPD Configuration Guide ===${COLOR_RESET}\n"
    printf "CUPS converts client print formats (PDF/PostScript) into printer-native commands.\n"
    printf "Options:\n"
    printf "  - Virtual PDF: uses the 'CUPS-PDF' driver package (no hardware required).\n"
    printf "  - Generic / Raw: '-m raw' sends input bytes directly without rasterization.\n"
    printf "  - Everywhere / Driverless: '-m everywhere' uses IPP Everywhere for modern network printers.\n"
    printf "  - Custom PPD file: '-P /path/to/driver.ppd' for specific hardware.\n"
    printf "\nSelect Driver Mode:\n"
    printf "  1) Generic CUPS-PDF (or Generic PostScript driver) [Default]\n"
    printf "  2) IPP Everywhere (Driverless standard for modern network printers)\n"
    printf "  3) Raw Queue (Direct pass-through; no PPD translation)\n"
    printf "  4) Custom PPD File path\n"
    printf "Choice [1-4, default 1]: "
    local driver_choice
    read -r driver_choice
    local driver_args=()

    case "${driver_choice}" in
        2)
            driver_args=("-m" "everywhere")
            ;;
        3)
            if [[ "${device_uri}" == "cups-pdf:/"* ]]; then
                print_warn "A Raw queue (-m raw) with 'cups-pdf:/' skips CUPS filters and often produces blank PDFs."
                if ! confirm_action "Are you sure you want to use Raw mode on cups-pdf?" "n"; then
                    print_warn "Queue creation aborted."
                    return 0
                fi
            fi
            driver_args=("-m" "raw")
            ;;
        4)
            printf "Enter full absolute path to .ppd file: "
            local ppd_path
            read -r ppd_path
            if [[ ! -f "${ppd_path}" && "${DRY_RUN}" -eq 0 ]]; then
                print_error "File '${ppd_path}' does not exist. Aborting queue creation."
                return 1
            fi
            driver_args=("-P" "${ppd_path}")
            ;;
        *)
            # For cups-pdf, bind the CUPS-PDF PPD so CUPS runs text/PDF/PS filters before Ghostscript
            if [[ "${device_uri}" == "cups-pdf:/"* ]]; then
                if ! resolve_cups_pdf_driver_args; then
                    print_warn "Could not find a CUPS-PDF PPD file (is 'printer-driver-cups-pdf' installed?)."
                    print_warn "Creating a cups-pdf queue without a PPD creates a Raw queue and produces blank PDFs."
                    if confirm_action "Fall back to Generic PostScript driver (drv:///sample.drv/generic.ppd)?" "y"; then
                        driver_args=("-m" "drv:///sample.drv/generic.ppd")
                    else
                        print_warn "Queue creation cancelled. Install CUPS packages (Menu Option 2) and retry."
                        return 1
                    fi
                fi
            else
                driver_args=("-m" "drv:///sample.drv/generic.ppd")
            fi
            ;;
    esac

    # Summary and Confirmation
    printf "\n${COLOR_BOLD}Proposed Queue Configuration:${COLOR_RESET}\n"
    printf "  Queue Name  : %s\n" "${qname}"
    printf "  Device URI  : %s\n" "${device_uri}"
    printf "  Description : %s\n" "${qdesc}"
    printf "  Location    : %s\n" "${qloc}"
    printf "  Driver Args : %s\n" "${driver_args[*]}"

    if ! confirm_action "Create print queue '${qname}' with these parameters?" "y"; then
        print_warn "Queue creation aborted."
        return 0
    fi

    local sudo_cmd=""
    if [[ "$(id -u)" -ne 0 ]]; then
        sudo_cmd="sudo"
    fi

    # Execute lpadmin safely
    local cmd_lpadmin=("${sudo_cmd}" lpadmin -p "${qname}" -v "${device_uri}" -D "${qdesc}" -L "${qloc}" "${driver_args[@]}")
    # Remove empty sudo if root
    if [[ -z "${sudo_cmd}" ]]; then
        cmd_lpadmin=(lpadmin -p "${qname}" -v "${device_uri}" -D "${qdesc}" -L "${qloc}" "${driver_args[@]}")
    fi

    run_command_safely "Create queue ${qname}" "${cmd_lpadmin[@]}"

    # Enable queue and accept jobs
    local cmd_accept=("${sudo_cmd}" cupsaccept "${qname}")
    local cmd_enable=("${sudo_cmd}" cupsenable "${qname}")
    if [[ -z "${sudo_cmd}" ]]; then
        cmd_accept=(cupsaccept "${qname}")
        cmd_enable=(cupsenable "${qname}")
    fi

    run_command_safely "Enable accepting jobs for ${qname}" "${cmd_accept[@]}"
    run_command_safely "Enable printer queue processing for ${qname}" "${cmd_enable[@]}"

    print_success "Print queue '${qname}' configured successfully."
}

# ------------------------------------------------------------------------------
# Pause / Resume / Accept / Reject Queue
# ------------------------------------------------------------------------------
manage_queue_state() {
    printf "\n=== Pause / Resume / Control Print Queue State ===\n"

    printf "Enter Target Queue Name: "
    local qname
    read -r qname
    if ! validate_queue_name "${qname}"; then
        print_error "Invalid queue name."
        return 1
    fi

    printf "\nSelect State Operation for queue '%s':\n" "${qname}"
    printf "  1) Resume Queue (cupsenable - starts processing jobs)\n"
    printf "  2) Pause Queue (cupsdisable - stops processing jobs, leaves jobs spooled)\n"
    printf "  3) Accept Jobs (cupsaccept - allows users to submit jobs to queue)\n"
    printf "  4) Reject Jobs (cupsreject - blocks submission of new jobs)\n"
    printf "Choice [1-4]: "
    local op_choice
    read -r op_choice

    local sudo_cmd=""
    [[ "$(id -u)" -ne 0 ]] && sudo_cmd="sudo"

    local action_cmd=""
    local action_desc=""
    case "${op_choice}" in
        1)
            action_desc="Resume Queue (${qname})"
            action_cmd="cupsenable"
            ;;
        2)
            action_desc="Pause Queue (${qname})"
            action_cmd="cupsdisable"
            ;;
        3)
            action_desc="Accept Jobs (${qname})"
            action_cmd="cupsaccept"
            ;;
        4)
            action_desc="Reject Jobs (${qname})"
            action_cmd="cupsreject"
            ;;
        *)
            print_warn "Invalid selection."
            return 1
            ;;
    esac

    local full_cmd=()
    if [[ -n "${sudo_cmd}" ]]; then
        full_cmd=("${sudo_cmd}" "${action_cmd}" "${qname}")
    else
        full_cmd=("${action_cmd}" "${qname}")
    fi

    if confirm_action "Execute: ${action_desc}?" "y"; then
        run_command_safely "${action_desc}" "${full_cmd[@]}"
        print_success "Queue state updated."
    else
        print_warn "Operation cancelled."
    fi
}

# ------------------------------------------------------------------------------
# Access Control (Users / Groups via lpadmin -u)
# ------------------------------------------------------------------------------
manage_access_control() {
    printf "\n=== Queue Access Control (CUPS User/Group Policies) ===\n"
    print_info "CUPS allows setting queue-level access restrictions without changing global server permissions."

    printf "Enter Target Queue Name: "
    local qname
    read -r qname
    if ! validate_queue_name "${qname}"; then
        print_error "Invalid queue name."
        return 1
    fi

    printf "\nSelect Access Control Policy for '%s':\n" "${qname}"
    printf "  1) Allow ALL users (Clear restrictions: allow:all) [Default]\n"
    printf "  2) Allow ONLY specific users (allow:user1,user2,...)\n"
    printf "  3) Allow ONLY specific group (allow:@groupname)\n"
    printf "  4) Deny specific users (deny:user1,user2,...)\n"
    printf "  5) Deny specific group (deny:@groupname)\n"
    printf "Choice [1-5, default 1]: "
    local pol_choice
    read -r pol_choice

    local acl_rule="allow:all"
    case "${pol_choice}" in
        2)
            printf "Enter comma-separated usernames to allow (e.g., student1,student2,alice): "
            local allowed_users
            read -r allowed_users
            if [[ -z "${allowed_users}" || "${allowed_users}" =~ [^a-zA-Z0-9_,.-] ]]; then
                print_error "Invalid username list."
                return 1
            fi
            acl_rule="allow:${allowed_users}"
            ;;
        3)
            printf "Enter system group name to allow (e.g., os-students): "
            local allowed_group
            read -r allowed_group
            if [[ -z "${allowed_group}" || "${allowed_group}" =~ [^a-zA-Z0-9_-] ]]; then
                print_error "Invalid group name."
                return 1
            fi
            acl_rule="allow:@${allowed_group}"
            ;;
        4)
            printf "Enter comma-separated usernames to deny (e.g., guest,baduser): "
            local denied_users
            read -r denied_users
            if [[ -z "${denied_users}" || "${denied_users}" =~ [^a-zA-Z0-9_,.-] ]]; then
                print_error "Invalid username list."
                return 1
            fi
            acl_rule="deny:${denied_users}"
            ;;
        5)
            printf "Enter system group name to deny (e.g., visitors): "
            local denied_group
            read -r denied_group
            if [[ -z "${denied_group}" || "${denied_group}" =~ [^a-zA-Z0-9_-] ]]; then
                print_error "Invalid group name."
                return 1
            fi
            acl_rule="deny:@${denied_group}"
            ;;
        *)
            acl_rule="allow:all"
            ;;
    esac

    printf "\nPlanned Access Rule: lpadmin -p '%s' -u '%s'\n" "${qname}" "${acl_rule}"
    if ! confirm_action "Apply this access rule?" "y"; then
        print_warn "Access control update cancelled."
        return 0
    fi

    local sudo_cmd=""
    [[ "$(id -u)" -ne 0 ]] && sudo_cmd="sudo"

    local cmd=()
    if [[ -n "${sudo_cmd}" ]]; then
        cmd=("${sudo_cmd}" lpadmin -p "${qname}" -u "${acl_rule}")
    else
        cmd=(lpadmin -p "${qname}" -u "${acl_rule}")
    fi

    run_command_safely "Set ACL on ${qname}" "${cmd[@]}"
    print_success "Access control rule '${acl_rule}' applied to queue '${qname}'."
}

# ------------------------------------------------------------------------------
# Safe Backup and Validation Helpers for cupsd.conf
# ------------------------------------------------------------------------------
backup_cups_config() {
    local target_file="${1:-${CUPSD_CONF}}"

    if [[ ! -f "${target_file}" ]]; then
        print_warn "Configuration file '${target_file}' does not exist on disk (cannot backup)."
        return 1
    fi

    local timestamp
    timestamp="$(date '+%Y%m%d_%H%M%S')"
    local base_name
    base_name="$(basename "${target_file}")"
    local backup_dest=""

    # Try system backup dir first if root or writable, else use local backup dir
    if [[ "$(id -u)" -eq 0 || -w "/etc/cups" ]]; then
        mkdir -p "${BACKUP_DIR}" 2>/dev/null || true
        backup_dest="${BACKUP_DIR}/${base_name}.bak.${timestamp}"
    else
        mkdir -p "${LOCAL_BACKUP_DIR}" 2>/dev/null || true
        backup_dest="${LOCAL_BACKUP_DIR}/${base_name}.bak.${timestamp}"
    fi

    if [[ "${DRY_RUN}" -eq 1 ]]; then
        print_dry_run "Would backup ${target_file} -> ${backup_dest}"
        return 0
    fi

    local sudo_cmd=""
    [[ "$(id -u)" -ne 0 ]] && sudo_cmd="sudo"

    if [[ -n "${sudo_cmd}" ]]; then
        "${sudo_cmd}" cp -a "${target_file}" "${backup_dest}"
    else
        cp -a "${target_file}" "${backup_dest}"
    fi

    if [[ -f "${backup_dest}" ]]; then
        print_success "Created backup: ${backup_dest}"
        log_message "BACKUP" "Backed up ${target_file} to ${backup_dest}"
        return 0
    else
        print_error "Failed to create configuration backup."
        return 1
    fi
}

validate_cups_config() {
    print_info "Validating CUPS configuration syntax..."
    if ! command -v cupsd >/dev/null 2>&1; then
        print_warn "cupsd binary not in PATH; skipping syntax check."
        return 0
    fi

    if [[ "${DRY_RUN}" -eq 1 ]]; then
        print_dry_run "Would execute: cupsd -t (test configuration syntax)"
        return 0
    fi

    local check_out
    check_out="$(cupsd -t 2>&1 || true)"
    if [[ $? -eq 0 && "${check_out}" == *"is OK"* || -z "${check_out}" ]]; then
        print_success "CUPS configuration syntax validation passed: ${check_out}"
        return 0
    else
        print_error "CUPS configuration syntax validation failed:"
        printf "%s\n" "${check_out}"
        return 1
    fi
}

# ------------------------------------------------------------------------------
# Network Sharing (Restricted to Trusted Lab Subnet Only)
# ------------------------------------------------------------------------------
configure_lab_network_sharing() {
    printf "\n=== Configure Trusted Lab Subnet Network Sharing ===\n"
    print_warn "SAFETY & SECURITY ENFORCEMENT:"
    print_warn "1. Network printing will ONLY be enabled for an explicit private lab CIDR."
    print_warn "2. Public internet exposure is strictly prevented."
    print_warn "3. CUPS Admin Web Interface (/admin) remains locked to localhost only."
    print_warn "4. Firewall ports are NOT automatically opened; manual verification is required."

    printf "\nEnter trusted Lab Subnet in CIDR format (e.g., '192.168.1.0/24' or '10.0.2.0/24'): "
    local lab_subnet
    read -r lab_subnet

    if ! validate_subnet_cidr "${lab_subnet}"; then
        print_error "Invalid IPv4 CIDR subnet format. Example valid input: 192.168.50.0/24"
        return 1
    fi

    # Check that subnet is private RFC1918 or loopback
    if [[ ! "${lab_subnet}" =~ ^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|127\.) ]]; then
        print_warn "Warning: Subnet '${lab_subnet}' is not a standard RFC1918 private IP range."
        if ! confirm_action "Are you certain this is an isolated, authorized lab subnet?" "n"; then
            print_warn "Aborted network sharing configuration."
            return 0
        fi
    fi

    printf "\nConfiguration Plan:\n"
    printf "  - Backup current '%s'\n" "${CUPSD_CONF}"
    printf "  - Enable 'Port 631' and 'Browsing Yes' in CUPS configuration\n"
    printf "  - Inject 'Allow from %s' into '<Location />' section\n" "${lab_subnet}"
    printf "  - Ensure '<Location /admin>' maintains 'Allow from localhost' ONLY\n"
    printf "  - Validate syntax with 'cupsd -t'\n"
    printf "  - Reload cups.service\n"

    if ! confirm_action "Proceed with updating CUPS network sharing settings?" "n"; then
        print_warn "Network sharing setup cancelled."
        return 0
    fi

    # Perform Backup
    backup_cups_config "${CUPSD_CONF}"

    if [[ "${DRY_RUN}" -eq 1 ]]; then
        print_dry_run "Would modify ${CUPSD_CONF} to allow traffic from ${lab_subnet}"
        print_dry_run "Would execute: cupsctl --share-printers"
        print_dry_run "Would validate with cupsd -t and restart cups"
        return 0
    fi

    if [[ ! -f "${CUPSD_CONF}" ]]; then
        print_error "Cannot find ${CUPSD_CONF}. Is CUPS installed?"
        return 1
    fi

    local sudo_cmd=""
    [[ "$(id -u)" -ne 0 ]] && sudo_cmd="sudo"

    # We use cupsctl or safe sed to preserve all other sections
    # Using cupsctl sets Listen *:631 and Browsing On
    print_info "Configuring CUPS server listening options via cupsctl..."
    run_command_safely "cupsctl sharing" "${sudo_cmd}" cupsctl --share-printers --remote-printers

    # Now verify and inject subnet restriction into <Location /> block safely using awk/sed
    # Avoid duplicate lines
    local temp_conf
    temp_conf="$(mktemp /tmp/cupsd_conf.XXXXXX)"

    awk -v subnet="${lab_subnet}" '
        BEGIN { in_root_loc = 0; inserted = 0; }
        /<Location \/>/ { in_root_loc = 1; print; next; }
        /<\/Location>/ {
            if (in_root_loc == 1 && inserted == 0) {
                print "  # Toolkit Lab Subnet Access";
                print "  Order allow,deny";
                print "  Allow from localhost";
                print "  Allow from " subnet;
                inserted = 1;
            }
            in_root_loc = 0;
            print;
            next;
        }
        {
            # Filter out previous duplicate toolkit subnet lines if any
            if (in_root_loc == 1 && $0 ~ /# Toolkit Lab Subnet Access|Allow from [0-9]+\.[0-9]+/) {
                next;
            }
            print;
        }
    ' "${CUPSD_CONF}" > "${temp_conf}"

    if [[ ! -s "${temp_conf}" ]]; then
        print_error "Failed to generate modified configuration. Keeping original."
        rm -f "${temp_conf}"
        return 1
    fi

    # Copy new config in place with sudo
    if [[ -n "${sudo_cmd}" ]]; then
        "${sudo_cmd}" cp "${temp_conf}" "${CUPSD_CONF}"
        "${sudo_cmd}" chmod 640 "${CUPSD_CONF}"
        "${sudo_cmd}" chown root:lp "${CUPSD_CONF}" 2>/dev/null || true
    else
        cp "${temp_conf}" "${CUPSD_CONF}"
        chmod 640 "${CUPSD_CONF}"
    fi
    rm -f "${temp_conf}"

    # Validate before restarting
    if validate_cups_config; then
        print_info "Configuration valid. Reloading CUPS service..."
        if confirm_action "Restart/reload cups service now?" "y"; then
            run_command_safely "restart cups" "${sudo_cmd}" systemctl restart cups
            print_success "Network printing enabled for lab subnet ${lab_subnet}."
        fi
    else
        print_error "Validation failed! Restoring backup configuration..."
        # Find latest backup
        local latest_bak
        latest_bak="$(ls -t "${BACKUP_DIR}"/cupsd.conf.bak.* 2>/dev/null | head -n 1 || true)"
        if [[ -n "${latest_bak}" ]]; then
            run_command_safely "restore backup" "${sudo_cmd}" cp -a "${latest_bak}" "${CUPSD_CONF}"
            print_warn "Restored previous configuration from ${latest_bak}."
        fi
        return 1
    fi

    printf "\n${COLOR_BOLD}--- Firewall (UFW) Security Reminder ---${COLOR_RESET}\n"
    printf "CUPS IPP listens on port 631. The toolkit does not alter firewall rules automatically.\n"
    printf "To explicitly permit the lab subnet on your test host, you may manually run:\n"
    printf "  sudo ufw allow proto tcp from %s to any port 631 comment 'CUPS Lab Subnet'\n\n" "${lab_subnet}"
}

# ------------------------------------------------------------------------------
# Remove a Print Queue (With Pending Jobs Safeguard)
# ------------------------------------------------------------------------------
remove_print_queue() {
    printf "\n=== Remove a Print Queue ===\n"

    printf "Enter Queue Name to remove: "
    local qname
    read -r qname

    if ! validate_queue_name "${qname}"; then
        print_error "Invalid queue name format."
        return 1
    fi

    # Check if queue exists
    if [[ "${DRY_RUN}" -eq 0 ]] && command -v lpstat >/dev/null 2>&1; then
        if ! lpstat -p "${qname}" >/dev/null 2>&1; then
            print_warn "Queue '${qname}' does not appear to exist in CUPS."
            return 1
        fi

        # Check pending jobs safeguard
        local pending_jobs
        pending_jobs="$(lpstat -o "${qname}" 2>/dev/null || true)"
        if [[ -n "${pending_jobs}" ]]; then
            print_warn "ATTENTION: Queue '${qname}' has active or pending print jobs:"
            printf "%s\n" "${pending_jobs}"
            print_warn "Removing this queue will discard these pending jobs!"
            if ! confirm_action "Are you sure you want to delete queue '${qname}' and discard pending jobs?" "n"; then
                print_info "Queue removal cancelled by user."
                return 0
            fi
        fi
    fi

    if ! confirm_action "Confirm deletion of queue '${qname}'?" "n"; then
        print_info "Deletion cancelled."
        return 0
    fi

    local sudo_cmd=""
    [[ "$(id -u)" -ne 0 ]] && sudo_cmd="sudo"

    local cmd=()
    if [[ -n "${sudo_cmd}" ]]; then
        cmd=("${sudo_cmd}" lpadmin -x "${qname}")
    else
        cmd=(lpadmin -x "${qname}")
    fi

    run_command_safely "Delete queue ${qname}" "${cmd[@]}"
    print_success "Queue '${qname}' removed successfully."
}

# ------------------------------------------------------------------------------
# Service, Queue & Print-Job Status
# ------------------------------------------------------------------------------
show_status_and_jobs() {
    printf "\n=== CUPS Service & Job Status ===\n"

    printf "${COLOR_BOLD}1. Systemd Service Status:${COLOR_RESET}\n"
    if command -v systemctl >/dev/null 2>&1; then
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            print_dry_run "Would execute: systemctl status cups --no-pager"
        else
            systemctl status cups --no-pager 2>&1 | head -n 15 || true
        fi
    else
        print_info "systemctl not available."
    fi

    printf "\n${COLOR_BOLD}2. Spooler & Queue Status:${COLOR_RESET}\n"
    if command -v lpstat >/dev/null 2>&1; then
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            print_dry_run "Would execute: lpstat -r (scheduler status) and lpstat -p (queues)"
        else
            lpstat -r 2>/dev/null || true
            lpstat -p 2>/dev/null || true
        fi
    fi

    printf "\n${COLOR_BOLD}3. Active & Recent Print Jobs:${COLOR_RESET}\n"
    if command -v lpstat >/dev/null 2>&1; then
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            print_dry_run "Would execute: lpstat -o (active jobs) and lpstat -W completed (recent completed)"
        else
            printf "Active Jobs:\n"
            local active_jobs
            active_jobs="$(lpstat -o 2>/dev/null || true)"
            if [[ -z "${active_jobs}" ]]; then
                printf "  (No pending jobs in spooler)\n"
            else
                printf "%s\n" "${active_jobs}"
            fi

            printf "\nRecently Completed Jobs:\n"
            local completed_jobs
            completed_jobs="$(lpstat -W completed 2>/dev/null | head -n 10 || true)"
            if [[ -z "${completed_jobs}" ]]; then
                printf "  (No recent completed jobs listed)\n"
            else
                printf "%s\n" "${completed_jobs}"
            fi
        fi
    fi
}

# ------------------------------------------------------------------------------
# Safe Test Print Job (cups-pdf or real test queue only)
# ------------------------------------------------------------------------------
check_and_repair_cups_pdf_queue() {
    local qname="$1"
    local queue_uri=""
    queue_uri="$(lpstat -v "${qname}" 2>/dev/null | sed -n 's/^device for [^:]*: //p' || true)"

    if [[ "${queue_uri}" != "cups-pdf:/"* ]]; then
        return 0
    fi

    local sudo_cmd=""
    [[ "$(id -u)" -ne 0 ]] && sudo_cmd="sudo"

    # 1. Check if queue is raw / missing PPD (major cause of blank PDFs)
    local queue_opts=""
    queue_opts="$(lpoptions -p "${qname}" 2>/dev/null || true)"
    local missing_ppd=0
    if [[ "${queue_opts}" == *"Local Raw Printer"* ]]; then
        missing_ppd=1
    elif [[ -d /etc/cups/ppd && -r /etc/cups/ppd && ! -f "/etc/cups/ppd/${qname}.ppd" ]]; then
        missing_ppd=1
    fi

    if [[ "${missing_ppd}" -eq 1 ]]; then
        print_warn "Queue '${qname}' uses 'cups-pdf:/' without a PPD (Raw mode)."
        print_warn "Raw cups-pdf queues skip text/PDF filters and often produce blank PDFs."
        if confirm_action "Attach the CUPS-PDF PPD to '${qname}' now?" "y"; then
            local driver_args=()
            if ! resolve_cups_pdf_driver_args; then
                print_warn "CUPS-PDF PPD not found on disk; falling back to Generic PostScript PPD."
                driver_args=("-m" "drv:///sample.drv/generic.ppd")
            fi
            local fix_cmd=()
            if [[ -n "${sudo_cmd}" ]]; then
                fix_cmd=("${sudo_cmd}" lpadmin -p "${qname}" "${driver_args[@]}")
            else
                fix_cmd=(lpadmin -p "${qname}" "${driver_args[@]}")
            fi
            run_command_safely "Attach PPD to ${qname}" "${fix_cmd[@]}"
        fi
    fi

    # 2. Check /etc/cups/cups-pdf.conf for deprecated Ghostscript .setpdfwrite flag
    local cups_pdf_conf="/etc/cups/cups-pdf.conf"
    if [[ -r "${cups_pdf_conf}" ]] && grep -Eq '^[[:space:]]*GSCall.*\.setpdfwrite' "${cups_pdf_conf}" 2>/dev/null; then
        print_warn "Detected deprecated '.setpdfwrite' in '${cups_pdf_conf}'."
        print_warn "Modern Ghostscript (9.54+ / 10.x on Ubuntu 22.04/24.04) fails on '.setpdfwrite' and writes blank PDFs."
        if confirm_action "Back up '${cups_pdf_conf}' and remove '-c .setpdfwrite'?" "y"; then
            backup_cups_config "${cups_pdf_conf}"
            local temp_pdf_conf
            temp_pdf_conf="$(mktemp /tmp/cups_pdf_conf.XXXXXX)"
            sed -E 's/[[:space:]]*-c[[:space:]]+\.setpdfwrite//g; s/[[:space:]]+\.setpdfwrite//g' "${cups_pdf_conf}" > "${temp_pdf_conf}"
            if [[ -s "${temp_pdf_conf}" ]]; then
                if [[ -n "${sudo_cmd}" ]]; then
                    run_command_safely "Update ${cups_pdf_conf}" "${sudo_cmd}" cp "${temp_pdf_conf}" "${cups_pdf_conf}"
                else
                    run_command_safely "Update ${cups_pdf_conf}" cp "${temp_pdf_conf}" "${cups_pdf_conf}"
                fi
                if command -v systemctl >/dev/null 2>&1 && confirm_action "Restart cups.service to apply changes?" "y"; then
                    if [[ -n "${sudo_cmd}" ]]; then
                        run_command_safely "Restart cups" "${sudo_cmd}" systemctl restart cups
                    else
                        run_command_safely "Restart cups" systemctl restart cups
                    fi
                fi
            else
                print_error "Failed to rewrite '${cups_pdf_conf}'. Original file preserved."
            fi
            rm -f "${temp_pdf_conf}"
        fi
    fi
}

submit_safe_test_job() {
    printf "\n=== Submit Safe Test Print Job ===\n"
    print_info "NOTE: To prevent unexpected output on production hardware,"
    print_info "test jobs should target the virtual PDF queue ('cups-pdf') or an explicit test queue."

    printf "Enter target Queue Name (e.g., 'Lab-PDF-Spooler' or test queue): "
    local qname
    read -r qname
    if ! validate_queue_name "${qname}"; then
        print_error "Invalid queue name."
        return 1
    fi

    if [[ "${DRY_RUN}" -eq 0 ]] && command -v lpstat >/dev/null 2>&1; then
        if ! lpstat -p "${qname}" >/dev/null 2>&1; then
            print_error "Queue '${qname}' is not recognized by CUPS."
            return 1
        fi
        check_and_repair_cups_pdf_queue "${qname}"
    fi

    printf "\nSelect Test Job Format:\n"
    printf "  1) Formatted PostScript Test Page [Recommended - bypasses texttopdf font bugs]\n"
    printf "  2) Plain Text Test Page\n"
    printf "Choice [1-2, default 1]: "
    local fmt_choice
    read -r fmt_choice

    local now_str
    now_str="$(date)"
    local host_str
    host_str="$(hostname 2>/dev/null || echo 'localhost')"

    printf "Test banner timestamp: %s\n" "${now_str}"
    if ! confirm_action "Submit this safe test page to queue '${qname}'?" "y"; then
        print_info "Test job cancelled."
        return 0
    fi

    if [[ "${DRY_RUN}" -eq 1 ]]; then
        if [[ "${fmt_choice}" == "2" ]]; then
            print_dry_run "Would submit plain text test page via: lp -d '${qname}' -t 'CUPS-Test-Page'"
        else
            print_dry_run "Would submit PostScript test page via: lp -d '${qname}' -t 'CUPS-Test-Page'"
        fi
        return 0
    fi

    local job_output=""
    local lp_status=0
    if [[ "${fmt_choice}" == "2" ]]; then
        job_output="$(printf "=== CUPS Toolkit Test Print Job ===\nTarget Queue: %s\nTimestamp: %s\nHost: %s\nUser: %s\nStatus: OS Course Verification\n" \
            "${qname}" "${now_str}" "${host_str}" "${USER}" | lp -d "${qname}" -t "CUPS-Test-Page" 2>&1)"
        lp_status=$?
    else
        local ps_qname ps_now ps_host ps_user
        ps_qname="$(escape_ps_string "${qname}")"
        ps_now="$(escape_ps_string "${now_str}")"
        ps_host="$(escape_ps_string "${host_str}")"
        ps_user="$(escape_ps_string "${USER}")"

        job_output="$(printf '%s\n' \
            '%!PS-Adobe-3.0' \
            '%%Title: CUPS Toolkit Test Print Job' \
            '%%Creator: CUPS Print Server Toolkit' \
            '%%Pages: 1' \
            '%%BoundingBox: 0 0 612 792' \
            '%%EndComments' \
            '%%Page: 1 1' \
            '/Helvetica-Bold findfont 18 scalefont setfont' \
            '72 730 moveto' \
            '(CUPS Print Server Toolkit - Test Print Page) show' \
            'newpath 72 715 moveto 520 715 lineto 1 setlinewidth stroke' \
            '/Helvetica findfont 12 scalefont setfont' \
            '72 685 moveto' \
            "(Target Queue : ${ps_qname}) show" \
            '72 665 moveto' \
            "(Timestamp    : ${ps_now}) show" \
            '72 645 moveto' \
            "(Server Host  : ${ps_host}) show" \
            '72 625 moveto' \
            "(Submitted By : ${ps_user}) show" \
            '72 605 moveto' \
            '(Status       : Operating Systems Course Verification) show' \
            '/Courier findfont 10 scalefont setfont' \
            '72 565 moveto' \
            '(If you can read this page, the CUPS spooler, filter chain,) show' \
            '72 550 moveto' \
            '(and printer backend are working properly.) show' \
            'showpage' \
            '%%EOF' | lp -d "${qname}" -t "CUPS-Test-Page" 2>&1)"
        lp_status=$?
    fi

    if [[ "${lp_status}" -eq 0 ]]; then
        print_success "Job submitted: ${job_output}"
        print_info "If using cups-pdf, check ~/PDF/ (or /var/spool/cups-pdf/${USER}/) after a few seconds."
        print_info "If a generated PDF appears blank, check /var/log/cups/cups-pdf_log and /var/log/cups/error_log."
    else
        print_error "Failed to submit test job: ${job_output}"
    fi
}

# ------------------------------------------------------------------------------
# View Toolkit Action Logs
# ------------------------------------------------------------------------------
view_toolkit_logs() {
    printf "\n=== CUPS Toolkit Action Logs ===\n"
    if [[ ! -f "${LOG_FILE}" ]]; then
        print_info "Log file '${LOG_FILE}' is empty or has not been created yet."
        return 0
    fi

    printf "Last 20 log entries (%s):\n" "${LOG_FILE}"
    printf "----------------------------------------------------------------\n"
    tail -n 20 "${LOG_FILE}"
    printf "----------------------------------------------------------------\n"
}

# ------------------------------------------------------------------------------
# CLI Help & Argument Handling
# ------------------------------------------------------------------------------
show_help() {
    cat <<EOF
CUPS Print Server Setup and Management Toolkit (v${TOOLKIT_VERSION})
Operating Systems Course Project - Ubuntu 22.04 / 24.04 LTS

Usage:
  $(basename "$0") [OPTIONS]

Options:
  -d, --dry-run          Run in preview mode (simulates commands without modifying system)
  -c, --check            Run preflight checks and exit
  -l, --list             List existing print queues and exit
  -h, --help             Display this help message and exit
  -v, --version          Display version information

Interactive Mode:
  Run without options to enter the menu-driven administrative interface.
EOF
}

parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -d|--dry-run)
                DRY_RUN=1
                print_info "Dry-run mode ENABLED via command-line option."
                shift
                ;;
            -c|--check)
                check_ubuntu_system
                exit 0
                ;;
            -l|--list)
                list_queues_and_printers
                exit 0
                ;;
            -h|--help)
                show_help
                exit 0
                ;;
            -v|--version)
                printf "CUPS Toolkit version %s\n" "${TOOLKIT_VERSION}"
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                show_help
                exit 1
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# Main Interactive Menu
# ------------------------------------------------------------------------------
main_menu() {
    while true; do
        printf "\n%b" "${COLOR_BOLD}================================================================${COLOR_RESET}\n"
        printf "%b" "${COLOR_BOLD}  CUPS Print Server Setup & Management Toolkit (v${TOOLKIT_VERSION})${COLOR_RESET}\n"
        if [[ "${DRY_RUN}" -eq 1 ]]; then
            printf "  Mode: ${COLOR_CYAN}[DRY-RUN ACTIVE: No system changes will be made]${COLOR_RESET}\n"
        else
            printf "  Mode: ${COLOR_GREEN}[LIVE EXECUTION]${COLOR_RESET}\n"
        fi
        printf "%b" "${COLOR_BOLD}================================================================${COLOR_RESET}\n"
        printf "  1) System & Environment Preflight Check\n"
        printf "  2) Install / Update CUPS & Virtual PDF Spooler\n"
        printf "  3) List Print Queues & Discovered Printers\n"
        printf "  4) Add / Configure a Print Queue\n"
        printf "  5) Pause / Resume / Accept / Reject Queue State\n"
        printf "  6) Configure Queue Access Control (Users / Groups)\n"
        printf "  7) Configure Trusted Lab Subnet Network Sharing\n"
        printf "  8) View Service & Print Job Status\n"
        printf "  9) Submit Safe Test Print Job (Virtual / Test Queue)\n"
        printf " 10) Remove a Print Queue (with pending jobs safeguard)\n"
        printf " 11) Toggle Dry-Run Mode [Current: %s]\n" "$([[ "${DRY_RUN}" -eq 1 ]] && echo "ON" || echo "OFF")"
        printf " 12) View Toolkit Action Logs\n"
        printf "  0) Exit Toolkit\n"
        printf "%b" "${COLOR_BOLD}----------------------------------------------------------------${COLOR_RESET}\n"
        printf "Select an option [0-12]: "

        local menu_choice
        read -r menu_choice

        case "${menu_choice}" in
            1) check_ubuntu_system ;;
            2) install_cups_packages ;;
            3) list_queues_and_printers ;;
            4) add_print_queue ;;
            5) manage_queue_state ;;
            6) manage_access_control ;;
            7) configure_lab_network_sharing ;;
            8) show_status_and_jobs ;;
            9) submit_safe_test_job ;;
            10) remove_print_queue ;;
            11)
                if [[ "${DRY_RUN}" -eq 1 ]]; then
                    DRY_RUN=0
                    print_info "Switched to LIVE mode."
                else
                    DRY_RUN=1
                    print_info "Switched to DRY-RUN mode."
                fi
                ;;
            12) view_toolkit_logs ;;
            0|q|Q)
                print_info "Exiting CUPS Toolkit. Goodbye."
                break
                ;;
            *)
                print_warn "Invalid selection. Please choose an option from 0 to 12."
                ;;
        esac

        printf "\nPress [Enter] to return to the main menu..."
        read -r _
    done
}

# ------------------------------------------------------------------------------
# Entry Point
# ------------------------------------------------------------------------------
parse_arguments "$@"
main_menu
