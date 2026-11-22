# CUPS Print Server Setup and Management Toolkit

An automated, menu-driven Bash toolkit for deploying, configuring, and managing a robust **CUPS (Common Unix Printing System)** print server on **Ubuntu 22.04 LTS / 24.04 LTS**. Designed for academic Operating Systems courses, isolated systems labs, and authorized network environments.

---

## Table of Contents
1. [Project Overview & Purpose](#project-overview--purpose)
2. [Operating System Requirements](#operating-system-requirements)
3. [Architecture & Safety Design](#architecture--safety-design)
4. [Installation & Setup](#installation--setup)
5. [Usage & Menu Guide](#usage--menu-guide)
6. [Printer & Queue Management](#printer--queue-management)
7. [Access Control Management](#access-control-management)
8. [Network Sharing & Security Hardening](#network-sharing--security-hardening)
9. [Dry-Run Mode & Non-Destructive Testing](#dry-run-mode--non-destructive-testing)
10. [Troubleshooting & Diagnostic Commands](#troubleshooting--diagnostic-commands)

---

## Project Overview & Purpose

In modern Unix/Linux operating systems, printing represents a classic OS problem: **asynchronous I/O, device driver abstraction, spooling daemons, process scheduling, access control, and network protocol handling**. 

This toolkit bridges operating system theory and administrative practice by providing a menu-driven management layer over CUPS. It enables students and system administrators to:
- Inspect host environment compatibility and administrative privileges.
- Install CUPS core daemons and virtual test spoolers with explicit confirmation.
- Create, inspect, modify, pause, resume, and safely delete print queues.
- Configure granular user and group access control policies.
- Securely share print services across a dedicated, trusted lab subnet without exposing the administrative interface or opening arbitrary public ports.
- Preview changes using an integrated **Dry-Run Mode** before applying system modifications.

---

## Operating System Requirements

- **Target OS**: Ubuntu 22.04 LTS (Jammy Jellyfish) or Ubuntu 24.04 LTS (Noble Numbat).
  *(Compatible with Debian 11/12 and Ubuntu-derived Linux distributions).*
- **Shell**: Bash 4.4+ (POSIX-compliant utilities: `sed`, `awk`, `grep`, `systemctl`).
- **Privileges**: Standard user with `sudo` group membership or `root`.
- **Packages managed by the toolkit**:
  - `cups`: Core print spooler daemon and scheduler.
  - `cups-client`: Administration and user utilities (`lpstat`, `lpadmin`, `lp`, `cancel`).
  - `cups-bsd`: BSD-compatible command aliases.
  - `cups-filters`: OpenPrinting conversion filters.
  - `printer-driver-cups-pdf`: Virtual PDF print spooler for hardware-free lab experimentation.

---

## Architecture & Safety Design

### Principles:
1. **Never use `eval`**: All command executions are invoked directly using bash arrays and positional arguments, eliminating shell-injection vulnerabilities.
2. **Explicit Confirmation**: Every package installation, configuration change, service restart, and queue deletion requires explicit affirmative confirmation.
3. **Configuration Preservation & Backups**: Edits to `/etc/cups/cupsd.conf` are preceded by timestamped backups stored in `/etc/cups/toolkit_backups/` or a local fallback directory.
4. **Syntax Validation Before Reloading**: Configuration changes are verified with `cupsd -t` prior to triggering `systemctl restart cups`. If invalid, automatic rollback is initiated.
5. **Pending Jobs Safeguard**: Queues cannot be deleted if active or spooled jobs exist without an explicit warning and multi-step confirmation.
6. **Credential & Data Privacy**: Action logging strictly records command invocations and statuses; document contents, passwords, or authentication tokens are never captured.
7. **Strict Network Scoping**: Network printing can only be configured for an explicit IPv4 CIDR subnet (e.g., `192.168.1.0/24`). The administrative interface (`/admin`) is permanently restricted to `localhost`.

---

## Installation & Setup

1. **Clone or Download the Repository**:
   ```bash
   git clone <repo-url> /path/to/Print-Server
   cd /path/to/Print-Server
   ```

2. **Grant Execution Permissions**:
   ```bash
   chmod +x cups-toolkit.sh
   ```

3. **Verify Syntax (Safe on Any Host)**:
   ```bash
   bash -n cups-toolkit.sh
   ./cups-toolkit.sh --help
   ```

---

## Usage & Menu Guide

The toolkit can be executed interactively or with quick-check command-line flags.

### Command-Line Arguments:
- `./cups-toolkit.sh`: Launches the interactive menu.
- `./cups-toolkit.sh -d` or `--dry-run`: Launches the menu with Dry-Run mode enabled by default.
- `./cups-toolkit.sh -c` or `--check`: Runs non-destructive preflight checks and exits.
- `./cups-toolkit.sh -l` or `--list`: Displays existing print queues and exits.
- `./cups-toolkit.sh -h` or `--help`: Displays the help menu.
- `./cups-toolkit.sh -v` or `--version`: Displays version information.

### Main Menu Options:
```text
================================================================
  CUPS Print Server Setup & Management Toolkit (v1.0.0)
  Mode: [LIVE EXECUTION]
================================================================
  1) System & Environment Preflight Check
  2) Install / Update CUPS & Virtual PDF Spooler
  3) List Print Queues & Discovered Printers
  4) Add / Configure a Print Queue
  5) Pause / Resume / Accept / Reject Queue State
  6) Configure Queue Access Control (Users / Groups)
  7) Configure Trusted Lab Subnet Network Sharing
  8) View Service & Print Job Status
  9) Submit Safe Test Print Job (Virtual / Test Queue)
 10) Remove a Print Queue (with pending jobs safeguard)
 11) Toggle Dry-Run Mode [Current: OFF]
 12) View Toolkit Action Logs
  0) Exit Toolkit
----------------------------------------------------------------
```

---

## Printer & Queue Management

### 1. Adding a Queue (Option 4)
When adding a printer queue, the toolkit collects:
- **Queue Name**: Alphanumeric string with hyphens or underscores (e.g., `Lab-PDF-Printer`).
- **Device URI**:
  - `cups-pdf:/`: Virtual PDF spooler (writes output to `~/PDF`).
  - `socket://<ip>:<port>`: Raw network printer (AppSocket / HP JetDirect).
  - `ipp://<ip>/printers/<queue>`: Standard IPP network printer.
  - `usb://...`: Directly attached USB printer.
- **Description & Location**: Human-readable metadata stored in CUPS.
- **Driver / PPD Selection**:
  - *Generic CUPS-PDF*: For software-based PDF spooling.
  - *IPP Everywhere*: Standard driverless format for modern network printers (`-m everywhere`).
  - *Raw Queue*: Direct pass-through (`-m raw`).
  - *Custom PPD File*: Custom hardware definition file (`-P /path/to/driver.ppd`).

### 2. Queue Lifecycle & States (Option 5)
In Unix printing, queue operations fall into two distinct state dimensions:
- **Accepting vs. Rejecting (`cupsaccept` / `cupsreject`)**: Determines whether the spooler daemon accepts new incoming print jobs from users.
- **Enabled vs. Disabled / Pausing (`cupsenable` / `cupsdisable`)**: Determines whether the spooler scheduler feeds spooled jobs to the printer backend filter.

### 3. Deleting a Queue (Option 10)
- Checks `lpstat -o <queue>` for pending jobs.
- If pending jobs exist, displays them and warns that queued data will be lost.
- Calls `lpadmin -x <queue>` upon user confirmation.

---

## Access Control Management

CUPS implements access control lists (ACLs) per queue using the `lpadmin -u` directive. Option 6 allows administrators to configure:

1. **Unrestricted Access**:
   ```bash
   lpadmin -p <QueueName> -u allow:all
   ```
2. **Restrict to Specific Users**:
   ```bash
   lpadmin -p <QueueName> -u allow:student1,student2,alice
   ```
3. **Restrict to Specific System Group**:
   ```bash
   lpadmin -p <QueueName> -u allow:@os-students
   ```
4. **Deny Specific Users or Groups**:
   ```bash
   lpadmin -p <QueueName> -u deny:guest,@visitors
   ```

---

## Network Sharing & Security Hardening

The toolkit strictly enforces safe network sharing (Option 7):

1. **Isolated Subnet Specification**:
   Prompts for a strict IPv4 CIDR range (e.g., `192.168.1.0/24`). Validates octets and CIDR mask prefix.
2. **Configuration Hardening**:
   - Updates `cupsctl --share-printers --remote-printers`.
   - Injects the trusted subnet into `<Location />` inside `/etc/cups/cupsd.conf`:
     ```apache
     <Location />
       Order allow,deny
       Allow from localhost
       Allow from 192.168.1.0/24
     </Location>
     ```
   - **Crucially, `<Location /admin>` is left locked to `localhost`**, ensuring remote users on the lab network cannot alter printer definitions or read administrative logs.
3. **Firewall Protection**:
   The toolkit does not modify firewall rules automatically. It provides the exact `ufw` command for manual application:
   ```bash
   sudo ufw allow proto tcp from 192.168.1.0/24 to any port 631 comment 'CUPS Lab Subnet'
   ```

---

## Dry-Run Mode & Non-Destructive Testing

Dry-Run mode can be activated via:
- The command-line flag: `./cups-toolkit.sh --dry-run`
- Menu Option 11 (toggle on/off at runtime)

In Dry-Run mode:
- Commands that modify the operating system (`apt-get`, `systemctl`, `lpadmin`, editing `/etc/cups/cupsd.conf`) are **intercepted and previewed** with `[DRY-RUN] Would execute: ...`.
- No files are overwritten and no services are restarted.
- Allows students to explore the full lifecycle and inspect generated commands without root access or hardware.

---

## Troubleshooting & Diagnostic Commands

| Issue | Cause | Resolution Command |
|---|---|---|
| `lpstat: Bad file descriptor` or `No server` | CUPS daemon is stopped | `sudo systemctl restart cups` |
| `client-error-not-authorized` | User lacks administrative rights | Add user to `lpadmin` group: `sudo usermod -aG lpadmin $USER` |
| Job stuck in queue | Queue is paused or backend failed | Resume queue: `sudo cupsenable <queue>` or check logs: `sudo journalctl -u cups -e` |
| Access denied on network print | Subnet not listed in `/etc/cups/cupsd.conf` | Run Option 7 or inspect `/etc/cups/cupsd.conf` |
| Syntax error after manual edit | Corrupted `cupsd.conf` | Run `cupsd -t` to test syntax; restore backup from `/etc/cups/toolkit_backups/` |
