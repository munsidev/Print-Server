# Test Plan: CUPS Print Server Setup and Management Toolkit

**Project**: CUPS Print Server Setup and Management Toolkit  
**Target Environment**: Ubuntu 22.04 LTS / 24.04 LTS (Physical Lab PC or Virtual Machine)  
**Safety Scope**: Non-destructive checks during development; safe virtual printer (`cups-pdf`) testing in the lab.

---

## 1. Safety & Operational Constraints
- **Development Stage**: Only Bash syntax checks (`bash -n`), non-destructive dry-run runs (`--dry-run`), and CLI argument checks are executed on the current machine.
- **Lab Execution**: Live package installation, daemon restarts, and queue creation are carried out on an authorized Ubuntu lab system or VM.
- **Hardware-Free Testing**: To protect physical printer hardware, all functional printing tests use the virtual PDF printer driver (`printer-driver-cups-pdf`), which writes output files to `~/PDF` or `/var/spool/cups-pdf/`.

---

## 2. Test Matrix Summary

| Test ID | Category | Objective | Mode | Expected Outcome |
|---|---|---|---|---|
| **TC-01** | Syntax & CLI | Verify script syntax and command-line options | Host / Dev | Pass `bash -n`, display version and help |
| **TC-02** | Preflight | Detect Ubuntu version, sudo rights, and tools | Dry-Run / Live | Accurate diagnostic report, no crashes |
| **TC-03** | Dry-Run Safety | Preview package install and queue setup | Dry-Run | Commands logged as `[DRY-RUN]`, no system changes |
| **TC-04** | Package Setup | Install CUPS, client tools, and cups-pdf | Live (Ubuntu) | Packages installed, `cups.service` active |
| **TC-05** | Queue Creation | Configure virtual PDF queue (`Lab-PDF`) | Live (Ubuntu) | Queue registered in `lpstat -p -d` |
| **TC-06** | Queue States | Test pause (`cupsdisable`) and resume (`cupsenable`) | Live (Ubuntu) | Queue state transitions confirmed |
| **TC-07** | Access Control | Restrict queue to authorized users / groups | Live (Ubuntu) | ACL applied via `lpadmin -u` |
| **TC-08** | Network Sharing | Configure trusted lab CIDR subnet in `cupsd.conf` | Live (Ubuntu) | Config backed up, verified by `cupsd -t`, `/admin` kept local |
| **TC-09** | Safe Test Job | Submit banner print job to virtual queue | Live (Ubuntu) | Job processed; PDF document created in `~/PDF` |
| **TC-10** | Removal Guard | Attempt deleting queue with spooled job | Live (Ubuntu) | Warning displayed; requires explicit confirmation |
| **TC-11** | Clean Rollback | Remove test queue and restore configuration | Live (Ubuntu) | Clean system state, backup verified |

---

## 3. Detailed Test Procedures

### Test Case 1: Script Syntax and CLI Options (TC-01)
- **Goal**: Ensure script is free from syntax errors and responds correctly to standard flags.
- **Execution**:
  ```bash
  bash -n cups-toolkit.sh
  ./cups-toolkit.sh --version
  ./cups-toolkit.sh --help
  ```
- **Validation Criteria**:
  - Exit code `0`.
  - Version outputs `1.0.0`.
  - Help text clearly outlines all available CLI options.

---

### Test Case 2: Preflight & Environment Detection (TC-02)
- **Goal**: Confirm detection of OS distribution, administrative privileges, and existing CUPS binaries.
- **Execution**:
  ```bash
  ./cups-toolkit.sh --check
  # Or select Option 1 from the interactive menu
  ```
- **Validation Criteria**:
  - Correctly detects whether the operating system is Ubuntu/Debian.
  - Verifies presence or absence of `cupsd`, `lpstat`, `lpadmin`, `cupsctl`, and `systemctl`.
  - Checks if user has `sudo` privileges.

---

### Test Case 3: Dry-Run Engine Verification (TC-03)
- **Goal**: Verify that Dry-Run mode intercepts and logs destructive actions without modifying system state.
- **Execution**:
  ```bash
  ./cups-toolkit.sh --dry-run
  ```
  1. Select **Option 2** (Install CUPS packages) and confirm prompt.
  2. Select **Option 4** (Add Queue: `DryRunTest`, URI: `cups-pdf:/`).
  3. Select **Option 7** (Configure Network Sharing: Subnet `192.168.10.0/24`).
  4. Select **Option 10** (Remove Queue: `DryRunTest`).
- **Validation Criteria**:
  - Every destructive step outputs `[DRY-RUN] Would execute: ...`.
  - No files in `/etc/cups` are altered.
  - No `apt-get` commands are executed.
  - Toolkit log (`cups-toolkit.log`) records `[DRY-RUN]` entries.

---

### Test Case 4: Package Installation (TC-04) - *Run in Ubuntu Lab VM*
- **Goal**: Safely install the CUPS print stack and virtual PDF driver.
- **Execution**:
  - Run `./cups-toolkit.sh` (Live mode).
  - Select **Option 2** (Install / Update CUPS & Virtual PDF Spooler).
  - Review the package list displayed and confirm with `y`.
- **Validation Commands**:
  ```bash
  dpkg -s cups cups-client printer-driver-cups-pdf | grep 'Status:'
  systemctl is-active cups
  ```
- **Validation Criteria**:
  - Packages installed with status `install ok installed`.
  - `cups.service` reports `active (running)`.

---

### Test Case 5: Virtual PDF Queue Creation (TC-05) - *Run in Ubuntu Lab VM*
- **Goal**: Create and verify a dedicated software test queue without requiring physical printers.
- **Execution**:
  - Select **Option 4** (Add / Configure a Print Queue).
  - Enter Queue Name: `Lab-PDF-Spooler`.
  - Select Device URI: `1` (`cups-pdf:/`).
  - Description: `Operating Systems Lab Virtual Printer`.
  - Location: `Lab Room 101`.
  - Driver: `1` (Generic CUPS-PDF).
  - Confirm creation with `y`.
- **Validation Commands**:
  ```bash
  lpstat -p Lab-PDF-Spooler
  lpstat -v Lab-PDF-Spooler
  lpoptions -p Lab-PDF-Spooler | tr ' ' '\n' | grep 'printer-make-and-model'
  ```
- **Validation Criteria**:
  - Output displays: `printer Lab-PDF-Spooler is idle. enabled since ...`.
  - Device URI is bound to `cups-pdf:/`.
  - `printer-make-and-model` reflects `Generic CUPS-PDF Printer` (not `Local Raw Printer`).

---

### Test Case 6: Queue State Control (TC-06) - *Run in Ubuntu Lab VM*
- **Goal**: Validate pausing, resuming, rejecting, and accepting queue states.
- **Execution**:
  1. Select **Option 5** $\to$ Queue: `Lab-PDF-Spooler` $\to$ Option `2` (Pause Queue).
     - Run `lpstat -p Lab-PDF-Spooler` $\to$ Verify: `disabled`.
  2. Select **Option 5** $\to$ Queue: `Lab-PDF-Spooler` $\to$ Option `1` (Resume Queue).
     - Run `lpstat -p Lab-PDF-Spooler` $\to$ Verify: `idle. enabled`.
  3. Select **Option 5** $\to$ Queue: `Lab-PDF-Spooler` $\to$ Option `4` (Reject Jobs).
     - Run `lpstat -a Lab-PDF-Spooler` $\to$ Verify: `not accepting requests`.
  4. Select **Option 5** $\to$ Queue: `Lab-PDF-Spooler` $\to$ Option `3` (Accept Jobs).
     - Run `lpstat -a Lab-PDF-Spooler` $\to$ Verify: `accepting requests`.

---

### Test Case 7: Access Control Restriction (TC-07) - *Run in Ubuntu Lab VM*
- **Goal**: Verify user and group access restrictions via CUPS ACLs.
- **Execution**:
  1. Select **Option 6** (Configure Access Control).
  2. Target Queue: `Lab-PDF-Spooler`.
  3. Select Option `2` (Allow ONLY specific users) $\to$ enter `student1,alice`.
- **Validation Command**:
  ```bash
  lpoptions -p Lab-PDF-Spooler | tr ' ' '\n' | grep 'requesting-user-name-allowed'
  ```
- **Validation Criteria**:
  - Output contains: `requesting-user-name-allowed=student1,alice`.
  - Reset to all: Select Option `6` $\to$ Option `1` (`allow:all`).

---

### Test Case 8: Trusted Subnet Network Sharing (TC-08) - *Run in Ubuntu Lab VM*
- **Goal**: Verify subnet restriction and administrative interface isolation.
- **Execution**:
  1. Select **Option 7** (Configure Trusted Lab Subnet Network Sharing).
  2. Enter Subnet: `192.168.1.0/24` (or your actual lab subnet).
  3. Review the proposed changes and confirm.
- **Validation Commands**:
  ```bash
  # Check configuration syntax
  cupsd -t
  # Verify root location allows lab subnet
  grep -A 5 '<Location />' /etc/cups/cupsd.conf
  # Verify admin location remains restricted to localhost
  grep -A 5 '<Location /admin>' /etc/cups/cupsd.conf
  # Check backup creation
  ls -l /etc/cups/toolkit_backups/
  ```
- **Validation Criteria**:
  - `cupsd -t` returns syntax OK.
  - `<Location />` includes `Allow from 192.168.1.0/24`.
  - `<Location /admin>` contains ONLY `Allow from localhost`.
  - A timestamped backup exists in `/etc/cups/toolkit_backups/`.

---

### Test Case 9: Safe Test Job Submission (TC-09) - *Run in Ubuntu Lab VM*
- **Goal**: Submit a test print job and verify output artifact generation without hardware.
- **Execution**:
  - Select **Option 9** (Submit Safe Test Print Job).
  - Target Queue: `Lab-PDF-Spooler`.
  - Confirm job submission.
- **Validation Commands**:
  ```bash
  # Check job status
  lpstat -W completed
  # Check PDF artifact in user PDF directory
  ls -lh ~/PDF/ || ls -lh /var/spool/cups-pdf/$USER/
  ```
- **Validation Criteria**:
  - Print job appears in completed queue.
  - A readable `.pdf` file is generated containing the test banner.

---

### Test Case 10: Queue Removal Safeguard (TC-10) - *Run in Ubuntu Lab VM*
- **Goal**: Confirm that the toolkit warns the user if a queue contains pending jobs.
- **Execution**:
  1. Pause queue: Select **Option 5** $\to$ Pause `Lab-PDF-Spooler`.
  2. Spool a dummy job while paused:
     ```bash
     echo "Test Pending Job" | lp -d Lab-PDF-Spooler -t "Pending-Job-Test"
     ```
  3. Attempt queue deletion: Select **Option 10** $\to$ enter `Lab-PDF-Spooler`.
- **Validation Criteria**:
  - The toolkit warns: `ATTENTION: Queue 'Lab-PDF-Spooler' has active or pending print jobs: ...`.
  - Prompts whether to discard jobs before deletion.
  - If cancelled (`n`), queue remains intact.

---

### Test Case 11: Cleanup & System Rollback (TC-11) - *Run in Ubuntu Lab VM*
- **Goal**: Restore the system to its pre-testing state.
- **Execution**:
  ```bash
  # 1. Cancel remaining test jobs
  cancel -a Lab-PDF-Spooler
  # 2. Remove test queue
  sudo lpadmin -x Lab-PDF-Spooler
  # 3. Restore original cupsd.conf from backup if desired
  sudo cp /etc/cups/toolkit_backups/cupsd.conf.bak.<TIMESTAMP> /etc/cups/cupsd.conf
  sudo systemctl restart cups
  ```
- **Validation Criteria**:
  - `lpstat -p Lab-PDF-Spooler` returns `lpstat: Invalid destination`.
  - CUPS service returns to default configuration cleanly.
