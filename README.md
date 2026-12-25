<p align="center">
  <img src="assets/labops-logo.svg" width="112" alt="LabOps logo">
</p>
<h1 align="center">LabOps</h1>
<p align="center"><strong>Spin up. Test. Reset. Repeat.</strong></p>
<p align="center">A reproducible five-VM Active Directory lab for security engineers, IT teams and developers.</p>

![LabOps architecture](assets/labops-architecture.svg)

## What is LabOps?

A local enterprise-style test environment with Windows and Linux endpoints, a domain controller and a reusable snapshot baseline. Run directly on VirtualBox, without a nested parent VM.

## Download here

[**Download LabOps Full Baseline (28.44 GiB)**](http://raj-bhat.com/)

- Archive: `LabOps-Full-20261225-154238.7z`
- Archive password: `LabOps` (owner-supplied; integrity test still pending)
- SHA-256 checksum: pending verification

> **Private authorized access only.** Host the archive and this credential-containing README behind authentication and HTTPS. Do not make them publicly accessible. Keep the original backup safe. Evaluation versions remain subject to their licence terms and expiry.

## System requirements

Windows 11 x64 · VirtualBox **7.2.24r175303** · 32 GB RAM recommended · 4 cores / 8 threads · D: SSD with at least 150 GiB free after downloading · 7-Zip.

## Deploy in three steps

1. Install the matching VirtualBox version on a fresh Windows PC.
2. Download the archive, open it with 7-Zip, enter the archive password, run **Test**, then extract the entire baseline to `D:\LabOps\Backups\`. Retain all folders and snapshots.
3. Run this command in Windows PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "D:\LabOps\Backups\LabOps-Baseline-20261225-150342\LabOps.ps1" -Action Deploy -Gui
```

Adjust the extracted backup path if needed. Deployment requires no existing LabOps VM registrations or `D:\LabOps\Virtual-Machines\VirtualBox` destination. The script restores all five VMs, recreates the NAT network and starts the DC before its clients. No additional domain joining is intended.

## VM inventory

| VM ID | OS | IP | RAM | vCPU | Disk |
|---|---|---|---:|---:|---:|
| LAB-DC01 | Windows Server 2022 Standard Eval | 192.168.150.10 | 4 GB | 3 | 60 GB |
| LAB-WIN01 | Windows 11 Pro | 192.168.150.21 | 4 GB | 3 | 64 GB |
| LAB-WIN02 | Windows 11 Pro | 192.168.150.22 | 4 GB | 3 | 64 GB |
| LAB-UBU01 | Ubuntu Server 26.04.1 | 192.168.150.31 | 2 GB | 1 | 25 GB |
| LAB-RHEL01 | Rocky Linux 10.3 | 192.168.150.32 | 2 GB | 1 | 25 GB |

**Domain:** `ad.labops.test` (`LABOPS`) · **NAT:** `LabOps-NAT`, `192.168.150.0/24` · **Gateway:** `192.168.150.1` · **DNS:** `192.168.150.10`.

## Lab credentials (private)

| VM ID | Login | Password |
|---|---|---|
| LAB-DC01 | `LABOPS\Administrator` | `WinServer2022` |
| LAB-WIN01 | `.\labadmin` | `Win11lab` |
| LAB-WIN02 | `.\labadmin` | `Win2022` |
| LAB-UBU01 | `labadmin` | `Linux2022` |
| LAB-RHEL01 | `labadmin` | `rhelLinux2022` (provided during Rocky setup; confirm if changed) |

To sign in to a Windows member as the domain administrator, use `LABOPS\Administrator` with the DC password. DSRM password was not recorded. Keep passwords confined to the lab.

**Linux SSH from host:**

```powershell
ssh -p 2222 labadmin@127.0.0.1  # Ubuntu
ssh -p 2223 labadmin@127.0.0.1  # Rocky
```

<details>
<summary>VirtualBox machine UUIDs</summary>

| VM | UUID |
|---|---|
| LAB-DC01 | `2e704445-f68d-446b-b68f-1a1bd29bca15` |
| LAB-WIN01 | `2428c333-6074-458e-96c0-e432b18e50be` |
| LAB-WIN02 | `9714a08c-e733-43bb-8473-a4f594d3ad62` |
| LAB-UBU01 | `787022b2-aecb-462d-8ae9-9f584164b45f` |
| LAB-RHEL01 | `e4e74dc9-24d5-47a9-8863-5a4527791dfb` |

</details>

## Start, stop or reset

```powershell
$Lab = "D:\LabOps\Scripts\LabOps.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Lab -Action Start -Gui
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Lab -Action Stop
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Lab -Action Reset -Gui
```

Run only the action you need. Reset discards changes since the baseline. On the DC run `dcdiag /q`; on Windows clients run `Test-ComputerSecureChannel`; on Linux run `sudo adcli testjoin`.

## What can you test?

| Area | Tools and use cases |
|---|---|
| Red & purple team | Red Canary's [Atomic Red Team](https://github.com/redcanaryco/atomic-red-team), MITRE CALDERA, AI-assisted red teaming (Artrex AI — integration unverified) |
| Blue team & SOC | Splunk, Wazuh, Elastic Security, Microsoft Sysmon; log collection and detection validation |
| EDR & exposure | Microsoft Defender for Endpoint, CrowdStrike Falcon, Nessus, Greenbone; Wiz with a supported connector or cloud environment |
| AD recovery | AD DS backup/restore, DNS, SYSVOL and Group Policy recovery exercises |
| DEX & IT operations | DexOps and other digital employee experience tools, endpoint telemetry, patching and remediation |

Bring your own tools, accounts and licences. Integrations are proposed use cases, not preinstalled or validated. Perform authorized testing in a controlled lab; do not connect attack simulations to production networks.

## Status

All five VMs were joined and running on the original host; snapshots and compression completed. The archive integrity test and deployment on a fresh PC have not yet passed verification. Tools listed above are optional, not preinstalled.

## Baseline and project status

**Reference build:** five domain-connected VMs and local snapshots created; approximately 68.47 GiB on disk, compressed to 28.44 GiB. Archive integrity verification and fresh-host deployment are pending.

The private VDI baseline, its credentials and the encrypted archive are **not included in this public repository**. Obtain Windows media from [Microsoft's Evaluation Center](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-server-2022) or [Windows 11 downloads](https://www.microsoft.com/software-download/windows11), and Linux media from their official providers. Follow the applicable licence terms; snapshots do not extend evaluation periods.
