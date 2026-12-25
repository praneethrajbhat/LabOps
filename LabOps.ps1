<#
.SYNOPSIS
  Private LabOps VirtualBox baseline lifecycle (Windows PowerShell 5.1).
.DESCRIPTION
  Finalize: gracefully stop five VMs, detach Windows Guest Additions ISO,
  take a named snapshot on every VM, copy the complete VM files and scripts
  into a new backup folder, then boot the lab.
  Start / Stop: start DC first or gracefully stop clients first.
  Reset: with confirmation, stop all, restore every named snapshot, boot.
  Deploy: restore a completed backup on an empty Windows/VirtualBox host
  at the ORIGINAL D:\LabOps path, preserving machine UUIDs and MAC addresses.
  Do not deploy duplicate instances of this AD forest onto the same network.
  No protected Windows image redistribution is authorised by this script.
.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\LabOps\Scripts\LabOps.ps1 -Action Finalize
.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\LabOps\Scripts\LabOps.ps1 -Action Start -Gui
.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File D:\LabOps\Scripts\LabOps.ps1 -Action Reset
.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File E:\LabOps-Baseline-20261225-150000\LabOps.ps1 -Action Deploy
.NOTES
  Default starts are headless; use -Gui for visible VM windows.
  Startup checks the DC IP reported by Guest Additions and allows 60 seconds
  for stabilization when starting guests. This is a boot/network signal,
  not proof of AD DS/DNS/LDAP readiness or client machine trust.
  Copy the COMPLETE backup folder to another drive for disaster recovery.
  The backup contains operating systems, the private AD database, machine
  secrets and local accounts; keep it private and encrypted at rest.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('Finalize','Start','Stop','Reset','Deploy')]
    [string]$Action,
    [switch]$Gui,
    [string]$BackupFolder
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$Root = 'D:\LabOps'
$VmRoot = Join-Path $Root 'Virtual-Machines\VirtualBox'
$VBox = 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe'
$VMs = @('LAB-DC01','LAB-WIN01','LAB-WIN02','LAB-UBU01','LAB-RHEL01')
$Clients = @('LAB-WIN01','LAB-WIN02','LAB-UBU01','LAB-RHEL01')
$WinVMs = @('LAB-DC01','LAB-WIN01','LAB-WIN02')
$Baseline = 'LabOps-Clean-Baseline'
$Net = 'LabOps-NAT'
$Cidr = '192.168.150.0/24'
$DcIP = '192.168.150.10'
$VMPaths = @{}
foreach ($vm in $VMs) {
    $VMPaths[$vm] = Join-Path $VmRoot "LabOps\$vm\$vm.vbox"
}
if (!(Test-Path -LiteralPath $VBox -PathType Leaf)) {
    throw "VirtualBox not found: $VBox. Install the matching VirtualBox release first."
}
function Say([string]$Message) { Write-Host $Message -ForegroundColor Cyan }
function VB {
    # Windows PowerShell 5.1 can turn stderr progress into errors. Use actual exit code.
    $ErrorActionPreference = 'Continue'
    $result = @(& $script:VBox @args 2>&1 | ForEach-Object { $_.ToString() })
    $rc = $LASTEXITCODE
    if ($rc -ne 0) {
        throw "VBoxManage $($args -join ' ') failed (exit $rc): $($result -join [Environment]::NewLine)"
    }
    $result
}
function RunVB { VB @args | ForEach-Object { Write-Host $_ } }
function Get-State([string]$VM) {
    $line = @(VB showvminfo $VM --machinereadable | Where-Object { $_ -match '^VMState=' })
    if ($line.Count -ne 1 -or $line[0] -notmatch '^VMState="([^"]+)"') {
        throw "Could not determine VM state: $VM"
    }
    return $Matches[1]
}
function Assert-LabRegistered {
    foreach ($vm in $VMs) {
        if (!(Test-Path -LiteralPath $VMPaths[$vm] -PathType Leaf)) {
            throw "Missing expected VM configuration: $($VMPaths[$vm])"
        }
        $info = @(VB showvminfo $vm --machinereadable)
        $cfgLine = @($info | Where-Object { $_ -match '^CfgFile=' })
        if ($cfgLine.Count -ne 1 -or $cfgLine[0] -notmatch '^CfgFile="(.+)"') {
            throw "Cannot verify registered path for $vm"
        }
        $reported = $Matches[1].Replace('\\','\')
        if ([IO.Path]::GetFullPath($reported) -ine [IO.Path]::GetFullPath($VMPaths[$vm])) {
            throw "Registered $vm is not located under the expected LabOps folder: $reported"
        }
    }
}
function Wait-Off([string[]]$Names) {
    $deadline = (Get-Date).AddMinutes(4)
    do {
        $remaining = @($Names | Where-Object { (Get-State $_) -ne 'poweroff' })
        if ($remaining.Count -eq 0) { return }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
    throw "No forced shutdown was performed. Gracefully shut down these guests in their consoles, then rerun: $($remaining -join ', ')"
}
function Stop-Group([string[]]$Names) {
    # Validate all states before sending any shutdown requests for this group.
    foreach ($vm in $Names) {
        $s = Get-State $vm
        if ($s -notin @('running','poweroff')) {
            throw "$vm is in state '$s'. Resume it if needed and shut it down cleanly."
        }
    }
    foreach ($vm in $Names) {
        if ((Get-State $vm) -eq 'running') {
            Say "Requesting graceful shutdown: $vm"
            RunVB controlvm $vm acpipowerbutton
        }
    }
    Wait-Off $Names
}
function Stop-Lab {
    Assert-LabRegistered
    Stop-Group $Clients
    Stop-Group @('LAB-DC01')
    Say 'All five VMs are powered off cleanly.'
}
function Assert-Off {
    foreach ($vm in $VMs) {
        if ((Get-State $vm) -ne 'poweroff') { throw "$vm must be powered off." }
    }
}
function Get-NetText {
    return ((VB natnetwork list) -join [Environment]::NewLine)
}
function Assert-Network {
    $t = Get-NetText
    # VBoxManage lists each NAT network in a separate Name block.
    $block = @(([regex]::Split($t, '(?m)(?=^[ \t]*Name:)')) | Where-Object { $_ -match '(?m)^\s*Name:\s*LabOps-NAT\s*$' })
    if ($block.Count -ne 1) { throw 'LabOps-NAT is missing or ambiguous.' }
    if ($block[0] -notmatch '(?m)^\s*Network:\s*192\.168\.150\.0/24\s*$' -or
        $block[0] -notmatch '(?m)^\s*Enabled:\s*Yes\s*$') {
        throw 'LabOps-NAT is not enabled with the expected 192.168.150.0/24 network. Check VirtualBox Network Manager.'
    }
}
function Wait-DCGuestIP([bool]$Stabilize) {
    Say 'Waiting for Guest Additions to report the DC static IP (up to five minutes)...'
    $deadline = (Get-Date).AddMinutes(5)
    $pattern = '(?i)^\s*Value:\s*' + [regex]::Escape($DcIP) + '\s*$'
    $last = ''
    do {
        if ((Get-State 'LAB-DC01') -ne 'running') {
            throw 'LAB-DC01 stopped during startup. Clients not started.'
        }
        try {
            $last = (VB guestproperty get 'LAB-DC01' '/VirtualBox/GuestInfo/Net/0/V4/IP') -join ' '
        } catch { $last = $_.Exception.Message }
        if ($last -match $pattern) {
            Say "DC Guest Additions reports expected IP $DcIP."
            if ($Stabilize) {
                Say 'Allowing 60 seconds for AD DS and DNS startup...'
                Start-Sleep -Seconds 60
            }
            if ((Get-State 'LAB-DC01') -ne 'running') {
                throw 'LAB-DC01 stopped during stabilization. Clients not started.'
            }
            return
        }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
    throw "DC guest IP could not be verified. Clients not started. Last guest property: $last. Check DC console and Guest Additions."
}
function Start-One([string]$VM) {
    $state = Get-State $VM
    if ($state -eq 'running') { Say "$VM already running"; return }
    if ($state -ne 'poweroff') { throw "$VM is in state '$state'. Resolve this before starting the lab." }
    $type = if ($Gui) { 'gui' } else { 'headless' }
    Say "Starting $VM ($type)"
    RunVB startvm $VM --type=$type
}
function Start-Lab {
    Assert-LabRegistered
    Assert-Network
    $needsGrace = ((Get-State 'LAB-DC01') -ne 'running')
    foreach ($vm in $Clients) {
        if ((Get-State $vm) -ne 'running') { $needsGrace = $true }
    }
    Start-One 'LAB-DC01'
    Wait-DCGuestIP $needsGrace
    foreach ($vm in $Clients) {
        if ((Get-State $vm) -eq 'running') {
            Say "$vm already running"
            continue
        }
        Start-One $vm
        Start-Sleep -Seconds 25
    }
    foreach ($vm in $VMs) {
        if ((Get-State $vm) -ne 'running') { throw "$vm is not running after startup." }
    }
    Say 'All five VirtualBox VMs are running.'
    RunVB list runningvms
    Write-Host 'DC IP reported by Guest Additions. Verify DC services and client trust/logon inside guests after redeployment or reset.'
}
function Has-Baseline([string]$VM) {
    try {
        $items = @(VB snapshot $VM list --machinereadable)
    } catch {
        # VirtualBox 7.2 on Windows returns exit 1 for an empty snapshot tree.
        # Only that specific message is normal; all other errors must stop.
        if ($_.Exception.Message -match '(?i)\(exit 1\):\s*This machine does not have any snapshots') {
            return $false
        }
        throw
    }
    return [bool]($items | Where-Object { $_ -match '^SnapshotName(?:-[0-9]+)*="LabOps-Clean-Baseline"$' })
}
function Assert-Baselines {
    foreach ($vm in $VMs) {
        if (!(Has-Baseline $vm)) { throw "Named baseline snapshot is missing: $vm" }
    }
}
function Copy-Tree([string]$Source,[string]$Destination) {
    if (!(Test-Path -LiteralPath $Source -PathType Container)) { throw "Missing copy source: $Source" }
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $ErrorActionPreference = 'Continue'
    # No /MIR: don't delete files in the destination. Exclude installation media and transient
    # logs/answer files; VM state, NVRAM and all snapshot disk files are retained.
    & robocopy.exe $Source $Destination /E /COPY:DAT /DCOPY:DAT /R:2 /W:2 /XJ /NP /XD Logs '/XF' '*.vbox-prev' '*.iso' '*.viso' '*.flp' 'Unattended-*' '*autounattend*' | ForEach-Object { Write-Host $_ }
    $rc = $LASTEXITCODE
    if ($rc -ge 8) { throw "Robocopy failed (exit $rc): $Source" }
}
function Copy-LabFiles([string]$SourceRoot,[string]$DestRoot) {
    # Only the five known VM directories and five base VDIs are copied.
    foreach ($vm in $VMs) {
        Copy-Tree (Join-Path $SourceRoot "LabOps\$vm") (Join-Path $DestRoot "LabOps\$vm")
        $srcDisk = Join-Path $SourceRoot "Disks\$vm.vdi"
        $dstDisk = Join-Path $DestRoot "Disks\$vm.vdi"
        if (!(Test-Path -LiteralPath $srcDisk -PathType Leaf)) { throw "Base disk missing: $srcDisk" }
        New-Item -ItemType Directory -Path (Split-Path -Parent $dstDisk) -Force | Out-Null
        if (Test-Path -LiteralPath $dstDisk) { throw "Destination base disk already exists: $dstDisk" }
        Say "Copying base VDI: $vm"
        Copy-Item -LiteralPath $srcDisk -Destination $dstDisk
        if ((Get-Item -LiteralPath $srcDisk).Length -ne (Get-Item -LiteralPath $dstDisk).Length) {
            throw "Disk copy size mismatch: $vm"
        }
        $srcConfig = Join-Path $SourceRoot "LabOps\$vm\$vm.vbox"
        $dstConfig = Join-Path $DestRoot "LabOps\$vm\$vm.vbox"
        if (!(Test-Path -LiteralPath $dstConfig -PathType Leaf) -or
            (Get-FileHash -LiteralPath $srcConfig -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $dstConfig -Algorithm SHA256).Hash) {
            throw "VM configuration copy verification failed: $vm"
        }
        # Check the entire snapshot subtree (disk chain and saved settings).
        $snapshotDir = Join-Path $SourceRoot "LabOps\$vm\Snapshots"
        if (Test-Path -LiteralPath $snapshotDir) {
            foreach ($item in @(Get-ChildItem -LiteralPath $snapshotDir -Recurse -File -Force)) {
                $rel = $item.FullName.Substring($SourceRoot.Length).TrimStart('\')
                $other = Join-Path $DestRoot $rel
                if (!(Test-Path -LiteralPath $other -PathType Leaf) -or (Get-Item -LiteralPath $other).Length -ne $item.Length) {
                    throw "Snapshot file copy verification failed: $rel"
                }
            }
        }
    }
}
function Get-SourceBytes([string]$SourceRoot) {
    [long]$total = 0
    foreach ($vm in $VMs) {
        $dir = Join-Path $SourceRoot "LabOps\$vm"
        $disk = Join-Path $SourceRoot "Disks\$vm.vdi"
        if (!(Test-Path -LiteralPath $disk -PathType Leaf)) { throw "Missing base disk: $disk" }
        $total += (Get-Item -LiteralPath $disk).Length
        foreach ($file in @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force)) { $total += $file.Length }
    }
    return $total
}
function Assert-Space([string]$SourceRoot) {
    $need = (Get-SourceBytes $SourceRoot) + 5GB
    $free = (Get-PSDrive D).Free
    Say ("Estimated required space including 5 GiB reserve: {0:N1} GiB; D: free: {1:N1} GiB" -f ($need/1GB),($free/1GB))
    if ($free -lt $need) { throw 'Insufficient space on D:. No file deletion will be attempted.' }
}
function Finalize-Lab {
    Assert-LabRegistered
    Assert-Network
    Assert-Space $VmRoot
    foreach ($vm in $VMs) {
        if (Has-Baseline $vm) { throw "Baseline '$Baseline' already exists on $vm. Will not overwrite or create an inconsistent second baseline." }
        $info = @(VB showvminfo $vm --machinereadable)
        $text = $info -join [Environment]::NewLine
        $expectedDisk = Join-Path $VmRoot "Disks\$vm.vdi"
        # Verify documented controller/port layout and absence of another attached disk.
        $diskLine = @($info | Where-Object { $_ -match '^"SATA-0-0"=' })
        if ($diskLine.Count -ne 1 -or $diskLine[0].Replace('\\','\') -notmatch [regex]::Escape($expectedDisk)) {
            throw "Unexpected base disk or SATA controller layout on $vm; inspect its storage before baseline."
        }
        $opt = @($info | Where-Object { $_ -match '^"SATA-1-0"=' })
        if ($opt.Count -ne 1 -or $opt[0] -notmatch '(?i)(emptydrive|none|VBoxGuestAdditions\.iso)' ) {
            throw "Unexpected optical media on $vm; eject installation media in VirtualBox first."
        }
        # Any other hard disk/ISO, including an unattended VISO, would make this backup incomplete.
        $extra = @()
        foreach ($controllerLine in @($info | Where-Object { $_ -match '^storagecontrollername\d+=' })) {
            if ($controllerLine -notmatch '^storagecontrollername\d+="([^"]+)"$') { throw "Cannot parse controller name on $vm" }
            $controller = [regex]::Escape($Matches[1])
            $portPattern = '^"' + $controller + '-\d+-\d+"='
            $extra += @($info | Where-Object { $_ -match $portPattern -and $_ -notmatch '^"SATA-[01]-0"=' -and $_ -notmatch '(?i)="(?:none|emptydrive)"$' })
        }
        if ($extra.Count -gt 0) { throw "Unexpected additional attached media on ${vm}: $($extra -join '; ')" }
    }

    Stop-Lab
    Assert-Off
    foreach ($vm in $WinVMs) {
        Say "Ejecting Guest Additions media from $vm"
        RunVB storageattach $vm --storagectl=SATA --port=1 --device=0 --type=dvddrive --medium=emptydrive
    }
    foreach ($vm in $VMs) {
        Say "Taking powered-off snapshot: $vm"
        RunVB snapshot $vm take $Baseline --description "Coordinated LabOps clean AD baseline; all VMs powered off"
    }
    Assert-Off
    Assert-Baselines

    Assert-Space $VmRoot
    $backup = Join-Path (Join-Path $Root 'Backups') ('LabOps-Baseline-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    if (Test-Path -LiteralPath $backup) { throw "Backup folder already exists: $backup" }
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    $backupVmRoot = Join-Path $backup 'Virtual-Machines\VirtualBox'
    Copy-LabFiles $VmRoot $backupVmRoot
    Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $backup 'LabOps.ps1')
    $manifest = [ordered]@{
        FormatVersion=1
        Complete=$true
        Created=(Get-Date).ToString('o')
        OriginalRoot=$Root
        Network=$Net
        Cidr=$Cidr
        Gateway='192.168.150.1'
        DhcpLower='192.168.150.100'
        DhcpUpper='192.168.150.199'
        Dns=$DcIP
        Domain='ad.labops.test'
        Snapshot=$Baseline
        VMs=$VMs
        VirtualBoxVersion=((VB --version) -join ' ')
        Integrity='Robocopy success, VDI/snapshot size checks and .vbox SHA256 checks; not full VDI hashes'
        PrivateBackup=$true
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $backup 'LabOps-Manifest.json') -Encoding UTF8
    Say "BASELINE BACKUP COMPLETE: $backup"
    Write-Host 'Keep the complete folder private. Copy it to a separate physical drive for resilience.'
    Start-Lab
}
function Reset-Lab {
    Assert-LabRegistered
    Assert-Baselines
    if ((Read-Host 'This DISCARDS all changes since the baseline across all five VMs. Type RESET to continue') -cne 'RESET') {
        Say 'Reset cancelled. Nothing changed.'
        return
    }
    Stop-Lab
    Assert-Off
    foreach ($vm in $VMs) {
        Say "Restoring baseline: $vm"
        RunVB snapshot $vm restore $Baseline
    }
    Assert-Off
    Start-Lab
}
function IPv4-Number([string]$Address) {
    $bytes = [Net.IPAddress]::Parse($Address).GetAddressBytes()
    if ($bytes.Length -ne 4) { throw "Not an IPv4 address: $Address" }
    return ([uint64]$bytes[0]*16777216 + [uint64]$bytes[1]*65536 + [uint64]$bytes[2]*256 + [uint64]$bytes[3])
}
function Assert-NoRouteConflict {
    $labFirst = IPv4-Number '192.168.150.0'
    $labLast = $labFirst + 255
    foreach ($route in @(Get-NetRoute -AddressFamily IPv4 -ErrorAction Stop)) {
        $parts = $route.DestinationPrefix.Split('/')
        $prefix = [int]$parts[1]
        if ($prefix -eq 0) { continue } # default route isn't a conflict
        $first = IPv4-Number $parts[0]
        $last = $first + [uint64]([math]::Pow(2,32-$prefix)-1)
        if ($first -le $labLast -and $last -ge $labFirst) {
            throw "Host route $($route.DestinationPrefix) overlaps LabOps-NAT. Resolve collision before deployment."
        }
    }
}
function Ensure-DeployNetwork {
    $netText = Get-NetText
    if ($netText -match '(?m)^\s*Name:\s*LabOps-NAT\s*$') {
        Assert-Network
        Say 'Using existing enabled LabOps-NAT with the correct subnet.'
        # Do not redefine an existing network or silently change its port forwards.
        $dhcp = (VB list dhcpservers) -join [Environment]::NewLine
        $block = @(([regex]::Split($dhcp, '(?m)(?=^[ \t]*NetworkName:)')) | Where-Object {$_ -match '(?m)^\s*NetworkName:\s*LabOps-NAT\s*$'})
        if ($block.Count -ne 1 -or $block[0] -notmatch '(?m)^\s*LowerIPAddress:\s*192\.168\.150\.100\s*$' -or $block[0] -notmatch '(?m)^\s*UpperIPAddress:\s*192\.168\.150\.199\s*$' -or $block[0] -notmatch '(?m)^\s*Enabled:\s*Yes\s*$') {
            throw 'Existing LabOps-NAT DHCP configuration differs from the baseline. Correct it before deploy.'
        }
    } else {
        RunVB natnetwork add --netname=$Net --network=$Cidr --enable --dhcp=on
        RunVB dhcpserver modify --network=$Net --lower-ip=192.168.150.100 --upper-ip=192.168.150.199
    }
    Assert-Network
}
function Ensure-ManagementForwards {
    # Loopback only; expose no LAN-facing port. Preserve ready-to-use SSH for admin.
    $netText = Get-NetText
    if ($netText -notmatch '(?m)^\s*ubu-setup:') {
        RunVB natnetwork modify --netname=$Net --port-forward-4 'ubu-setup:tcp:[127.0.0.1]:2222:[192.168.150.31]:22'
    }
    $netText = Get-NetText
    if ($netText -notmatch '(?m)^\s*rhel-setup:') {
        RunVB natnetwork modify --netname=$Net --port-forward-4 'rhel-setup:tcp:[127.0.0.1]:2223:[192.168.150.32]:22'
    }
}
function Deploy-Lab {
    $source = if ($BackupFolder) { (Resolve-Path -LiteralPath $BackupFolder).Path } else { $PSScriptRoot }
    $manifestFile = Join-Path $source 'LabOps-Manifest.json'
    if (!(Test-Path -LiteralPath $manifestFile -PathType Leaf)) { throw 'Run Deploy from the completed backup copy of LabOps.ps1, or specify -BackupFolder.' }
    $manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
    if (!$manifest.Complete -or $manifest.OriginalRoot -ne $Root -or $manifest.Snapshot -ne $Baseline -or $manifest.FormatVersion -ne 1 -or $manifest.Cidr -ne $Cidr) {
        throw 'Unexpected or incomplete backup manifest. Deployment stopped.'
    }
    $installedVersion = (VB --version) -join ' '
    if ($installedVersion -ne $manifest.VirtualBoxVersion) {
        throw "This backup was created on VirtualBox $($manifest.VirtualBoxVersion); installed is $installedVersion. Install the matching release before deployment."
    }
    $registered = (VB list vms) -join [Environment]::NewLine
    foreach ($vm in $VMs) {
        if ($registered -match ('(?im)^"' + [regex]::Escape($vm) + '"\s')) {
            throw "$vm is already registered. Deployment won't overwrite existing VMs."
        }
    }
    if (Test-Path -LiteralPath $VmRoot) { throw "Destination already exists: $VmRoot. Deploy requires a fresh destination; preserve or relocate existing files manually." }
    $sourceVmRoot = Join-Path $source 'Virtual-Machines\VirtualBox'
    foreach ($vm in $VMs) {
        if (!(Test-Path -LiteralPath (Join-Path $sourceVmRoot "LabOps\$vm\$vm.vbox") -PathType Leaf)) { throw "Incomplete source config: $vm" }
        if (!(Test-Path -LiteralPath (Join-Path $sourceVmRoot "Disks\$vm.vdi") -PathType Leaf)) { throw "Incomplete source base disk: $vm" }
    }
    Assert-NoRouteConflict
    Assert-Space $sourceVmRoot
    Ensure-DeployNetwork
    Ensure-ManagementForwards
    Copy-LabFiles $sourceVmRoot $VmRoot

    # Register the original .vbox settings, not cloned/imported VMs. Keep UUIDs, MACs,
    # virtual TPM/NVRAM and snapshot chain intact. No original backup file is modified.
    foreach ($vm in $VMs) {
        Say "Registering $vm"
        RunVB registervm $VMPaths[$vm]
    }
    Assert-LabRegistered
    Assert-Baselines
    Assert-Off
    $scripts = Join-Path $Root 'Scripts'
    New-Item -ItemType Directory -Path $scripts -Force | Out-Null
    $destScript = Join-Path $scripts 'LabOps.ps1'
    if (!(Test-Path -LiteralPath $destScript)) {
        Copy-Item -LiteralPath $PSCommandPath -Destination $destScript
    } else { Write-Warning "Existing $destScript was preserved." }
    # Explicitly restore the baseline on the deployed copies before boot.
    foreach ($vm in $VMs) { RunVB snapshot $vm restore $Baseline }
    Say 'Deployment registered all baseline VMs. Starting lab...'
    Start-Lab
}

try {
    switch ($Action) {
        'Finalize' { Finalize-Lab }
        'Start'    { Start-Lab }
        'Stop'     { Stop-Lab }
        'Reset'    { Reset-Lab }
        'Deploy'   { Deploy-Lab }
    }
} catch {
    Write-Host "LABOPS STOPPED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'No force-poweroff, snapshot deletion, VM unregistration or destination overwrite is performed by this script.'
    exit 1
}
