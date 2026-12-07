# CUPS Print Server Setup and Management Toolkit

An automated, menu-driven Bash toolkit for deploying, configuring, and managing a robust **CUPS (Common Unix Printing System)** print server on **Ubuntu 22.04 LTS / 24.04 LTS**. Designed for academic Operating Systems courses, isolated systems labs, and authorized network environments.

---

## Table of Contents
1. [Project Overview & Purpose](#project-overview--purpose)
2. [Operating System Requirements](#operating-system-requirements)
3. [Architecture & Safety Design](#architecture--safety-design)
4. [Quick Start & Installation](#quick-start--installation)
5. [Complete Step-by-Step Setup & Demonstration Walkthrough](#complete-step-by-step-setup--demonstration-walkthrough)
   - [Phase 1: Environment & Permissions Setup](#phase-1-environment--permissions-setup)
   - [Phase 2: CLI Options & Syntax Checks](#phase-2-cli-options--syntax-checks)
   - [Phase 3: Dry-Run Mode Demonstration](#phase-3-dry-run-mode-demonstration)
   - [Phase 4: Live Preflight & Package Installation](#phase-4-live-preflight--package-installation)
   - [Phase 5: Creating the Virtual PDF Queue](#phase-5-creating-the-virtual-pdf-queue)
   - [Phase 6: Submitting Safe Test Print Jobs](#phase-6-submitting-safe-test-print-jobs)
   - [Phase 7: Queue State Controls (Pause, Resume, Reject, Accept)](#phase-7-queue-state-controls-pause-resume-reject-accept)
   - [Phase 8: User & Group Access Control (ACLs)](#phase-8-user--group-access-control-acls)
   - [Phase 9: Trusted Lab Subnet Network Sharing](#phase-9-trusted-lab-subnet-network-sharing)
   - [Phase 10: Queue Removal Safeguards & Cleanup](#phase-10-queue-removal-safeguards--cleanup)
6. [Interactive Menu Reference](#interactive-menu-reference)
7. [Printer & Queue Management Theory](#printer--queue-management-theory)
8. [Access Control Management](#access-control-management)
9. [Network Sharing & Security Hardening](#network-sharing--security-hardening)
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

## Quick Start & Installation

Clone the repository and enter the directory:

```bash
git clone https://github.com/munsidev/Print-Server.git
cd Print-Server
```

Ensure execute permissions are granted:

```bash
chmod +x cups-toolkit.sh
```

Launch the interactive toolkit:

```bash
./cups-toolkit.sh
```

---

## Complete Step-by-Step Setup & Demonstration Walkthrough

Follow these sequential steps to demonstrate every capability of the toolkit in an academic presentation or lab evaluation.

### Phase 1: Environment & Permissions Setup

If you downloaded or extracted the repository archive on Ubuntu, file permissions may need to be explicitly set:

```bash
cd ~/Downloads/Print-Server   # Adjust if cloned elsewhere
chmod +x cups-toolkit.sh
```

Confirm that the script parses cleanly without syntax errors:

```bash
bash -n cups-toolkit.sh
```
*(If no output appears, syntax validation passed successfully).*

---

### Phase 2: CLI Options & Syntax Checks

Demonstrate that the script complies with standard Unix CLI conventions:

```bash
# Display version information
./cups-toolkit.sh --version

# Display usage and CLI flags
./cups-toolkit.sh --help

# Run automated preflight check from CLI
./cups-toolkit.sh --check
```

---

### Phase 3: Dry-Run Mode Demonstration

Demonstrate safety mechanisms to an evaluator without modifying system packages or configuration:

```bash
./cups-toolkit.sh --dry-run
```

1. Select **`1`** (`Preflight Check`): Inspect OS release and tool detection.
2. Select **`4`** (`Add / Configure a Print Queue`):
   - Queue Name: `DemoQueue`
   - Device URI: `1` (`cups-pdf:/`)
   - Description: `Dry Run Virtual Spooler`
   - Location: `OS Lab`
   - Driver Mode: `1`
   - Confirm with `y`
   - **Key Observation**: Point out the `[DRY-RUN] Would execute: ...` log lines. The toolkit simulates `lpadmin`, `cupsaccept`, and `cupsenable` without executing them.
3. Select **`0`** to exit the dry-run session.

---

### Phase 4: Live Preflight & Package Installation

Launch the live management interface:

```bash
./cups-toolkit.sh
```

1. Select **`1`** (`System & Environment Preflight Check`):
   - Confirms Ubuntu detection.
   - Verifies user has active `sudo` privileges.
   - Detects whether `cupsd` is installed or running.
2. Select **`2`** (`Install / Update CUPS & Virtual PDF Spooler`):
   - Review the detailed package breakdown displayed on screen (`cups`, `cups-client`, `cups-bsd`, `cups-filters`, `printer-driver-cups-pdf`).
   - Confirm with **`y`**.
   - The toolkit invokes `apt-get update` and installs the CUPS suite, then enables and starts `cups.service`.
3. Select **`8`** (`View Service & Print Job Status`):
   - Confirm that `systemd` reports `active (running)`.

---

### Phase 5: Creating the Virtual PDF Queue

To test printing without physical hardware, configure a virtual PDF queue:

1. Select **`4`** (`Add / Configure a Print Queue`).
2. Input the following parameters:
   - **Queue Name**: `Lab-PDF-Spooler`
   - **Device URI Choice**: `1` (Virtual PDF Printer: `cups-pdf:/`)
   - **Description**: `OS Lab Virtual PDF Printer`
   - **Location**: `Lab Room 101`
   - **Driver Mode**: `1` (Generic CUPS-PDF)
   - **Confirm**: Type **`y`**
3. Select **`3`** (`List Print Queues & Discovered Printers`):
   - Verify that `Lab-PDF-Spooler` appears in the list with state `idle. enabled`.

---

### Phase 6: Submitting Safe Test Print Jobs

1. Select **`9`** (`Submit Safe Test Print Job`).
2. Enter the target queue name: `Lab-PDF-Spooler`
3. Confirm submission with **`y`**.
4. In another terminal window, inspect the generated PDF artifact:
   ```bash
   ls -lh ~/PDF/ || ls -lh /var/spool/cups-pdf/$USER/
   ```
5. View the PDF document using any PDF viewer:
   ```bash
   evince ~/PDF/*.pdf &
   ```
   *(The document contains a test banner with timestamp, hostname, and user authentication metadata).*

---

### Phase 7: Queue State Controls (Pause, Resume, Reject, Accept)

Demonstrate the two-dimensional state space of Unix print queues:

1. Select **`5`** (`Pause / Resume / Accept / Reject Queue State`):
   - Queue Name: `Lab-PDF-Spooler`
   - Choose **`2`** (`Pause Queue` / `cupsdisable`).
2. Select **`8`** (`View Service & Job Status`):
   - Notice the status shows: `printer Lab-PDF-Spooler disabled`.
3. Return to **`5`**:
   - Queue Name: `Lab-PDF-Spooler`
   - Choose **`1`** (`Resume Queue` / `cupsenable`).
4. Select **`8`**:
   - Notice the status transitions back to: `printer Lab-PDF-Spooler is idle. enabled`.

---

### Phase 8: User & Group Access Control (ACLs)

1. Select **`6`** (`Configure Queue Access Control`).
2. Enter Queue Name: `Lab-PDF-Spooler`.
3. Select Option **`2`** (`Allow ONLY specific users`).
4. Enter authorized usernames: `student1,alice` (or your Ubuntu username).
5. Open a separate terminal to verify the CUPS ACL directive:
   ```bash
   lpoptions -p Lab-PDF-Spooler | tr ' ' '\n' | grep 'requesting-user-name-allowed'
   ```
   *(Expected output: `requesting-user-name-allowed=student1,alice`)*.
6. Return to Option **`6`** and choose **`1`** (`Allow ALL users`) to reset the queue policy.

---

### Phase 9: Trusted Lab Subnet Network Sharing

1. Select **`7`** (`Configure Trusted Lab Subnet Network Sharing`).
2. Enter your authorized private lab IPv4 CIDR (e.g., `192.168.1.0/24` or your VM subnet `192.168.56.0/24`).
3. Review the proposed security configuration and confirm with **`y`**.
4. Highlight the security protections applied:
   - A backup was saved in `/etc/cups/toolkit_backups/cupsd.conf.bak.<TIMESTAMP>`.
   - `cupsd -t` verified configuration syntax.
   - The `<Location /admin>` block **remains locked to `localhost`**, preventing remote administrative tampering.
   - To check manually in terminal:
     ```bash
     grep -A 5 '<Location />' /etc/cups/cupsd.conf
     grep -A 5 '<Location /admin>' /etc/cups/cupsd.conf
     ```

---

### Phase 10: Queue Removal Safeguards & Cleanup

1. Select **`10`** (`Remove a Print Queue`).
2. Enter Queue Name: `Lab-PDF-Spooler`.
3. The toolkit checks for active/pending jobs before proceeding.
4. Confirm deletion with **`y`**.
5. Select **`3`** to verify the queue is no longer registered.
6. Select **`12`** (`View Toolkit Action Logs`) to review the timestamped audit trail in `cups-toolkit.log`.
7. Select **`0`** to exit the toolkit.

---

## Interactive Menu Reference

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

## Printer & Queue Management Theory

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

CUPS implements access control lists (ACLs) per queue using the `lpadmin -u` directive:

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

## Troubleshooting & Diagnostic Commands

| Issue | Cause | Resolution Command |
|---|---|---|
| `bash: ./cups-toolkit.sh: Permission denied` | Execute bit not set | `chmod +x cups-toolkit.sh` |
| Printed PDF is blank (`cups-pdf`) | Queue missing `CUPS-PDF` PPD (created as `Local Raw Printer`), `texttopdf` font failure, or deprecated `.setpdfwrite` in `/etc/cups/cups-pdf.conf` | Run Option 9 (auto-detects & repairs raw `cups-pdf` queues and `.setpdfwrite`), or bind PPD manually: `sudo lpadmin -p <queue> -P /usr/share/ppd/cups-pdf/CUPS-PDF_opt.ppd` |
| `lpstat: Bad file descriptor` or `No server` | CUPS daemon is stopped | `sudo systemctl restart cups` |
| `client-error-not-authorized` | User lacks administrative rights | Add user to `lpadmin` group: `sudo usermod -aG lpadmin $USER` |
| Job stuck in queue | Queue is paused or backend failed | Resume queue: `sudo cupsenable <queue>` or check logs: `sudo journalctl -u cups -e` |
| Access denied on network print | Subnet not listed in `/etc/cups/cupsd.conf` | Run Option 7 or inspect `/etc/cups/cupsd.conf` |
| Syntax error after manual edit | Corrupted `cupsd.conf` | Run `cupsd -t` to test syntax; restore backup from `/etc/cups/toolkit_backups/` |
