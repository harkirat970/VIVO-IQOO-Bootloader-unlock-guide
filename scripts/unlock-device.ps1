# Android inspection and profile-gated vivo/iQOO unlock. Reboots after verified writes.
[CmdletBinding()]
param([switch]$Unlock, [switch]$ExperimentalSharedBootloader, [switch]$Backup, [switch]$ListProfiles, [string]$Serial, [switch]$Help)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($Help) {
    Write-Host 'unlock.bat [-Serial DEVICE] [-Backup | -Unlock [-ExperimentalSharedBootloader]] [-ListProfiles]'
    Write-Host 'Default: identification only. -Backup saves available firmware partitions. -Unlock requires an exact profile and typed confirmation.'
    exit 0
}
if ($ExperimentalSharedBootloader -and -not $Unlock) { throw '-ExperimentalSharedBootloader requires -Unlock' }
$repo = Split-Path $PSScriptRoot -Parent
$catalog = Get-Content -Raw -LiteralPath (Join-Path $repo 'profiles/devices.json') | ConvertFrom-Json
if ($catalog.schemaVersion -ne 1) { throw 'Unsupported profile catalog version' }
$profiles = @($catalog.profiles)
foreach ($entry in $profiles) {
    if ($entry.algorithm -ne 'devinfo-two-flags-v1') { throw 'Unsupported profile algorithm' }
    if ($entry.device -notmatch '^[A-Za-z0-9._-]+$' -or [string]::IsNullOrWhiteSpace($entry.fingerprint)) { throw 'Invalid profile identity' }
    foreach ($part in @('abl','boot','vbmeta','devinfo')) {
        if ($entry.hashes.$part -notmatch '^[a-f0-9]{64}$') { throw "Invalid profile hash: $part" }
    }
    if ($entry.patchedHash -notmatch '^[a-f0-9]{64}$') { throw 'Invalid output hash' }
    foreach ($part in $entry.requiredBackups) {
        if ($part -notmatch '^(devinfo|abl|boot|init_boot|vbmeta|vendor_boot|recovery)(_[ab])?$') { throw 'Invalid backup partition in profile' }
    }
    foreach ($part in @('devinfo','abl','boot','vbmeta')) {
        if ($part -notin $entry.requiredBackups) { throw "Profile must back up $part" }
    }
}
if ($ListProfiles) {
    $profiles | Select-Object id,device,fingerprint,status | Format-List
    exit 0
}
$script:writeAttempted = $false
$script:writeVerified = $false
function Invoke-Adb([string[]]$Arguments) {
    # Windows PowerShell treats native stderr as ErrorRecord objects. ADB push
    # and dd report successful progress there, so judge success by exit code.
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = & $script:adb -s $script:device @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $savedPreference
    }
    if ($exitCode -ne 0) { throw "ADB failed (exit $exitCode): $($output -join ' ')" }
    return (($output | ForEach-Object { "$_" }) -join "`n").Trim()
}
function Get-RemoteHash([string]$Partition) {
    $value = Invoke-Adb @('shell','su','-c',"sha256sum /dev/block/by-name/$Partition")
    if ($value -notmatch '^([a-fA-F0-9]{64})\s') { throw "Invalid hash response for $Partition" }
    return $Matches[1].ToLowerInvariant()
}
function Backup-Partition([string]$Partition, [string]$Destination) {
    # Copy bytes directly, avoiding PowerShell's binary-to-text redirection.
    $before = Get-RemoteHash $Partition
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:adb
    $psi.Arguments = "-s $script:device exec-out su -c `"cat /dev/block/by-name/$Partition`""
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $errorTask = $proc.StandardError.ReadToEndAsync()
    $stream = $null
    try {
        $stream = [System.IO.File]::Open($Destination, 'CreateNew', 'Write', 'None')
        $proc.StandardOutput.BaseStream.CopyTo($stream)
        $stream.Dispose(); $stream = $null
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) { throw "Backup failed: $($errorTask.Result)" }
    } finally {
        if ($stream) { $stream.Dispose() }
        $proc.Dispose()
    }
    $local = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash.ToLowerInvariant()
    $after = Get-RemoteHash $Partition
    if ($before -ne $local -or $after -ne $local) { throw "Unstable or corrupt $Partition backup" }
    Write-Host "Verified backup: $Partition"
    return $local
}
try {
    Write-Host 'Android diagnostics and experimental profile-gated unlock. Reset/data loss and boot failure are possible.'
    Write-Host 'Existing root is required. Relocking is NOT supported by this script.'
    $script:adb = (Get-Command adb.exe -ErrorAction Stop).Source
    $inventory = & $script:adb devices
    if ($LASTEXITCODE -ne 0) { throw 'Cannot list ADB devices' }
    $ready = @($inventory | ForEach-Object { if ($_ -match '^(\S+)\s+device$') { $Matches[1] } })
    if ($Serial) {
        if ($Serial -notin $ready) { throw 'Selected device is not authorized and online in ADB' }
        $script:device = $Serial
    } else {
        if ($ready.Count -eq 0) { throw 'No authorized Android device in ADB. Use the connections menu; fastboot is a separate mode.' }
        if ($ready.Count -eq 1) { $script:device = $ready[0] }
        else {
            for ($n=0; $n -lt $ready.Count; $n++) { Write-Host "$($n+1). $($ready[$n])" }
            $selection = Read-Host 'Select the device number (or use -Serial from the command line)'
            $index = 0
            if (-not [int]::TryParse($selection,[ref]$index) -or $index -lt 1 -or $index -gt $ready.Count) { throw 'Invalid device selection' }
            $script:device = $ready[$index-1]
        }
    }
    if ($script:device -notmatch '^[A-Za-z0-9._:-]+$') { throw 'Unsupported serial syntax' }
    $model = Invoke-Adb @('shell','getprop','ro.product.device')
    $manufacturer = Invoke-Adb @('shell','getprop','ro.product.manufacturer')
    $brand = Invoke-Adb @('shell','getprop','ro.product.brand')
    $fingerprint = Invoke-Adb @('shell','getprop','ro.build.fingerprint')
    $report = [ordered]@{
        device=$model; manufacturer=$manufacturer; brand=$brand; fingerprint=$fingerprint
        kernel=(Invoke-Adb @('shell','uname','-r'))
        flashLocked=(Invoke-Adb @('shell','getprop','ro.boot.flash.locked'))
        verifiedBoot=(Invoke-Adb @('shell','getprop','ro.boot.verifiedbootstate'))
    }
    $report | ConvertTo-Json | Write-Host
    $matching = @($profiles | Where-Object { $_.device -ceq $model -and $_.fingerprint -ceq $fingerprint })
    if ($matching.Count -gt 1) { throw 'Ambiguous profiles; refusing operation' }
    $profile = $null
    if ($matching.Count -eq 1) { $profile = $matching[0]; Write-Host "Candidate profile: $($profile.id). Partition hashes still need verification." }
    else { Write-Host 'No verified unlock profile. Inspection and optional backups only.' }
    $sharedMode = $false
    if ($Unlock -and -not $profile -and $ExperimentalSharedBootloader) {
        if ($manufacturer -notmatch '^(vivo|iqoo)$' -and $brand -notmatch '^(vivo|iqoo)$') { throw 'Experimental shared-bootloader mode is limited to vivo/iQOO' }
        $templates = @($profiles | Where-Object { $_.id -ceq 'iqoo-i2217-16.3.13' })
        if ($templates.Count -ne 1) { throw 'Missing or ambiguous reference bootloader profile' }
        $profile = $templates[0]
        $sharedMode = $true
        Write-Host 'EXPERIMENTAL OTHER MODEL: no successful unlock/boot has been verified on this device.' -ForegroundColor Yellow
        Write-Host 'This requires byte-identical reference ABL and devinfo. Shared code does not guarantee a working boot.' -ForegroundColor Yellow
        Write-Host 'A reset, bootloop or loss of recovery access is possible. Do not use this on your primary phone.' -ForegroundColor Yellow
    }
    if ($Unlock -and -not $profile) { throw 'Unlock refused: no exact device/build profile. Nothing was written.' }
    if (-not $Unlock -and -not $Backup) { Write-Host 'Inspection complete. Use -Backup for local firmware backups; root is required.'; exit 0 }
    if ((Invoke-Adb @('shell','su','-c','id')) -notmatch 'uid=0\(') { throw 'Working root is required' }
    $battery = Invoke-Adb @('shell','dumpsys','battery')
    if ($battery -notmatch '(?m)^\s*level:\s*(\d+)\s*$' -or [int]$Matches[1] -lt 50) { throw 'Charge the phone to at least 50 percent' }
    $pins = @{}
    if ($Unlock) {
        $pinNames = @('abl','boot','vbmeta','devinfo')
        if ($sharedMode) { $pinNames = @('abl','devinfo') }
        foreach ($part in $pinNames) { $pins[$part] = $profile.hashes.$part }
    }
    foreach ($part in $pins.Keys) {
        if ((Get-RemoteHash $part) -ne $pins[$part]) { throw "$part differs from the tested original. Do not bypass this check." }
    }
    $repo = Split-Path $PSScriptRoot -Parent
    $folder = Join-Path $repo ('backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
    New-Item -ItemType Directory -Path $folder | Out-Null
    $manifest = @{}
    $report | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'device.json') -Encoding UTF8
    $partitionText = Invoke-Adb @('shell','su','-c','ls /dev/block/by-name')
    $available = @($partitionText -split '\s+' | Where-Object { $_ -match '^(devinfo|abl|boot|init_boot|vbmeta|vendor_boot|recovery)(_[ab])?$' })
    if (-not $available.Count) { throw 'No recognized partition names. No block addresses will be guessed.' }
    if ($Unlock) {
        foreach ($part in $profile.requiredBackups) {
            if ($part -notin $available) { throw "Required backup partition absent: $part" }
        }
        $available = @($profile.requiredBackups)
    }
    foreach ($part in $available) {
        $manifest[$part] = Backup-Partition $part (Join-Path $folder "$part.img")
    }
    if ($sharedMode) {
        # Keep these device-specific images unchanged between backup and write.
        $pins['boot'] = $manifest['boot']
        $pins['vbmeta'] = $manifest['vbmeta']
    }
    $manifest | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'sha256.json') -Encoding ASCII
    Write-Host "Original backups: $folder"
    if (-not $Unlock) {
        Write-Host 'CHECK COMPLETE. No phone files or partitions were changed.'
        Write-Host 'Backups do not establish unlock compatibility. Check the profile catalog and README.'
        exit 0
    }
    Write-Host 'This changes BOTH normal and critical unlock flags. It may require a factory reset.'
    Write-Host 'After the write is verified, the phone will reboot automatically.'
    Write-Host 'Copy the backup folder to a second safe location now. A backup does not guarantee recovery.'
    $phrase = "UNLOCK $model ERASE DATA"
    if ($sharedMode) { $phrase = "EXPERIMENTAL $model I ACCEPT BOOT FAILURE AND DATA LOSS" }
    $answer = Read-Host "Type $phrase to proceed"
    if ($answer -cne $phrase) { throw 'Cancelled; no write attempted' }
    # Recheck the selected device and all pinned inputs immediately before mutation.
    foreach ($part in $pins.Keys) {
        if ((Get-RemoteHash $part) -ne $pins[$part]) { throw "$part changed since preflight" }
    }
    $candidate = [System.IO.File]::ReadAllBytes((Join-Path $folder 'devinfo.img'))
    if ($candidate.Length -ne 4096 -or [System.Text.Encoding]::ASCII.GetString($candidate,0,13) -cne 'ANDROID-BOOT!' -or $candidate[13] -ne 0 -or $candidate[14] -ne 0) { throw 'Metadata layout does not match supported algorithm' }
    $candidate[13]=1; $candidate[14]=1
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $candidateHash = ([BitConverter]::ToString($sha.ComputeHash($candidate))).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
    if ($candidateHash -ne $profile.patchedHash) { throw 'Candidate content does not match profile output hash' }
    $flagFile = Join-Path $folder 'unlock-flags.bin'
    [System.IO.File]::WriteAllBytes($flagFile, [byte[]]@(1,1))
    $remote = '/data/local/tmp/vivo-unlock-' + [guid]::NewGuid().ToString('N') + '.bin'
    Invoke-Adb @('push',$flagFile,$remote) | Write-Host
    $flagHash = (Get-FileHash $flagFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $uploaded = Invoke-Adb @('shell','su','-c',"sha256sum $remote")
    if (-not $uploaded.StartsWith($flagHash + ' ')) { throw 'Staged bytes failed verification' }
    $script:writeAttempted = $true
    Invoke-Adb @('shell','su','-c',"dd if=$remote of=/dev/block/by-name/devinfo bs=1 seek=13 count=2 conv=notrunc") | Write-Host
    Invoke-Adb @('shell','su','-c','sync') | Out-Null
    if ((Get-RemoteHash 'devinfo') -ne $profile.patchedHash) { throw 'POST-WRITE HASH MISMATCH' }
    $script:writeVerified = $true
    Write-Host 'Two-byte write verified. Rebooting the selected phone...'
    Invoke-Adb @('reboot') | Out-Null
    Write-Host 'Reboot request sent. Unlock success still requires inspection of Android/fastboot state after boot.'
    Write-Host 'Keep the backups. If recovery appears, follow the recovery/reset notes in README.'
} catch {
    Write-Host "STOP: $($_.Exception.Message)" -ForegroundColor Red
    if ($script:writeVerified) {
        Write-Host 'The unlock write was verified, but the reboot request failed. Check the phone and ADB connection; do not rerun the unlock write.' -ForegroundColor Yellow
    } elseif ($script:writeAttempted) {
        Write-Host 'A partition write was attempted. DO NOT REBOOT or relock. Keep this session and backups for diagnosis.' -ForegroundColor Red
    }
    exit 1
}
