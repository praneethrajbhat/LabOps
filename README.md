<p align="center">
  <img src="assets/labops-logo.svg" width="112" alt="LabOps logo">
</p>
<h1 align="center">LabOps</h1>
<p align="center"><strong>Spin up. Test. Reset. Repeat.</strong></p>
<p align="center">A reproducible five-VM Active Directory lab for security engineers, IT teams and developers.</p>

![LabOps architecture](assets/labops-architecture.svg)

## What is LabOps?

A local enterprise-style test environment with Windows and Linux endpoints, a domain controller and a reusable snapshot baseline. Run directly on VirtualBox, without a nested parent VM.

| VM ID | Operating system | IP address |
|---|---|---|
| LAB-DC01 | Windows Server 2022 Standard Evaluation | 192.168.150.10 |
| LAB-WIN01 | Windows 11 Pro | 192.168.150.21 |
| LAB-WIN02 | Windows 11 Pro | 192.168.150.22 |
| LAB-UBU01 | Ubuntu Server | 192.168.150.31 |
| LAB-RHEL01 | Rocky Linux | 192.168.150.32 |

**Domain:** `ad.labops.test` · **NAT network:** `192.168.150.0/24` · **DNS:** LAB-DC01

## What can you test?

| Area | Tools and use cases |
|---|---|
| Red & purple team | Red Canary's [Atomic Red Team](https://github.com/redcanaryco/atomic-red-team), MITRE CALDERA, AI-assisted red teaming (Artrex AI — integration unverified) |
| Blue team & SOC | Splunk, Wazuh, Elastic Security, Microsoft Sysmon; log collection and detection validation |
| EDR & exposure | Microsoft Defender for Endpoint, CrowdStrike Falcon, Nessus, Greenbone; Wiz with a supported connector or cloud environment |
| AD recovery | AD DS backup/restore, DNS, SYSVOL and Group Policy recovery exercises |
| DEX & IT operations | DexOps and other digital employee experience tools, endpoint telemetry, patching and remediation |

Bring your own tools, accounts and licences. Integrations are proposed use cases, not preinstalled or validated. Perform authorized testing in a controlled lab; do not connect attack simulations to production networks.

## Quick start

**Host:** Windows 11 x64 · VirtualBox 7.2.24 (match the baseline version) · 32 GB RAM recommended · D: SSD with at least 150 GiB free after download.

This repository contains the lifecycle automation, not a from-scratch OS provisioning installer. Build a compatible five-VM domain using your own licensed/evaluation installation media, or restore your own previously prepared baseline.

With an extracted, complete private baseline and a fresh host:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\LabOps.ps1 -Action Deploy -BackupFolder "D:\LabOps\Backups\YOUR-BASELINE" -Gui
```

| Action | Result |
|---|---|
| `Finalize` | Create snapshots and a baseline from an already configured compatible lab |
| `Start` / `Stop` | Start DC first / stop clients first |
| `Reset` | Restore all snapshots; discards subsequent VM changes |

Use `-Action Start`, `Stop` or `Reset` with the same script. Verify domain health after startup; the launcher checks VM state and the DC guest IP, not AD service health.

## Baseline and project status

**Reference build:** five domain-connected VMs and local snapshots created; approximately 68.47 GiB on disk, compressed to 28.44 GiB. Archive integrity verification and fresh-host deployment are pending.

The private VDI baseline, its credentials and the encrypted archive are **not included in this public repository**. Obtain Windows media from [Microsoft's Evaluation Center](https://www.microsoft.com/en-us/evalcenter/evaluate-windows-server-2022) or [Windows 11 downloads](https://www.microsoft.com/software-download/windows11), and Linux media from their official providers. Follow the applicable licence terms; snapshots do not extend evaluation periods.
