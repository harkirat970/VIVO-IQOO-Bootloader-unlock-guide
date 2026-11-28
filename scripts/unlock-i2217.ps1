# Experimental automation of the documented I2217 procedure. Never auto-reboots.
[CmdletBinding()]
param([switch]$Unlock, [string]$Serial, [switch]$Help)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($Help) {
    Write-Host 'unlock.bat [-Serial DEVICE] [-Unlock]'
    Write-Host 'Default: read-only checks and verified local backups. -Unlock requires typed confirmation.'
    exit 0
}
$expectedFingerprint = 'iQOO/I2217/I2217:16/BP2A.250605.031.A3/compiler260710173526:user/release-keys'
$expectedAbl = '343d34ce342feae020609f9f2792ff27ddcc7963aabf4a08748384813b264878'
$expectedBoot = 'a1279a3f5a9727f0648044966f4b65fee8ee37f93a057df4c5b323d1f6c234f8'
$expectedVbmeta = 'befd5c387c445cf430e7cf9ee9262142f5ebe0bc3160090c9ab1407e6680ee1f'
$expectedDevinfo = '6bb408ee37b93e9e0a197e40150a8e71d86c9bc8ac69d1767d180094fe680743'
$expectedPatched = 'c0b62d6399056712790de4c609376beba6d3c3f5b787f464b1e0ec6784863fc6'
$script:writeAttempted = $false
function Invoke-Adb([string[]]$Arguments) {
    $output = & $script:adb -s $script:device @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "ADB failed: $($output -join ' ')" }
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
    Write-Host 'EXPERIMENTAL: I2217 exact-build unlock only. Reset/data loss and boot failure are possible.'
    Write-Host 'Existing root is required. Relocking is NOT supported by this script.'
    $script:adb = (Get-Command adb.exe -ErrorAction Stop).Source
    $inventory = & $script:adb devices
    if ($LASTEXITCODE -ne 0) { throw 'Cannot list ADB devices' }
    $ready = @($inventory | ForEach-Object { if ($_ -match '^(\S+)\s+device$') { $Matches[1] } })
    if ($Serial) {
        if ($Serial -notin $ready) { throw 'Selected device is not authorized and online in ADB' }
        $script:device = $Serial
    } else {
        if ($ready.Count -ne 1) { throw 'Connect exactly one authorized phone, or use -Serial' }
        $script:device = $ready[0]
    }
    if ($script:device -notmatch '^[A-Za-z0-9._:-]+$') { throw 'Unsupported serial syntax' }
    if ((Invoke-Adb @('shell','getprop','ro.product.device')) -ne 'I2217') { throw 'Wrong model' }
    if ((Invoke-Adb @('shell','getprop','ro.build.fingerprint')) -ne $expectedFingerprint) { throw 'Untested firmware; refusing to continue' }
    if ((Invoke-Adb @('shell','su','-c','id')) -notmatch 'uid=0\(') { throw 'Working root is required' }
    $battery = Invoke-Adb @('shell','dumpsys','battery')
    if ($battery -notmatch '(?m)^\s*level:\s*(\d+)\s*$' -or [int]$Matches[1] -lt 50) { throw 'Charge the phone to at least 50 percent' }
    $pins = @{abl=$expectedAbl; boot=$expectedBoot; vbmeta=$expectedVbmeta; devinfo=$expectedDevinfo}
    foreach ($part in $pins.Keys) {
        if ((Get-RemoteHash $part) -ne $pins[$part]) { throw "$part differs from the tested original. Do not bypass this check." }
    }
    $repo = Split-Path $PSScriptRoot -Parent
    $folder = Join-Path $repo ('backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
    New-Item -ItemType Directory -Path $folder | Out-Null
    $manifest = @{}
    foreach ($part in @('devinfo','abl','boot','vbmeta','vendor_boot','recovery')) {
        $manifest[$part] = Backup-Partition $part (Join-Path $folder "$part.img")
    }
    $manifest | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'sha256.json') -Encoding ASCII
    Write-Host "Original backups: $folder"
    if (-not $Unlock) {
        Write-Host 'CHECK COMPLETE. No phone files or partitions were changed.'
        Write-Host 'Review backups and README. To request the write, run unlock.bat -Unlock.'
        exit 0
    }
    Write-Host 'This changes BOTH normal and critical unlock flags. It may require a factory reset.'
    Write-Host 'Copy the backup folder to a second safe location now. A backup does not guarantee recovery.'
    $answer = Read-Host 'Type UNLOCK I2217 ERASE DATA to proceed'
    if ($answer -cne 'UNLOCK I2217 ERASE DATA') { throw 'Cancelled; no write attempted' }
    # Recheck the selected device and all pinned inputs immediately before mutation.
    foreach ($part in $pins.Keys) {
        if ((Get-RemoteHash $part) -ne $pins[$part]) { throw "$part changed since preflight" }
    }
    $flagFile = Join-Path $folder 'unlock-flags.bin'
    [System.IO.File]::WriteAllBytes($flagFile, [byte[]]@(1,1))
    $remote = '/data/local/tmp/i2217-unlock-' + [guid]::NewGuid().ToString('N') + '.bin'
    Invoke-Adb @('push',$flagFile,$remote) | Write-Host
    $flagHash = (Get-FileHash $flagFile -Algorithm SHA256).Hash.ToLowerInvariant()
    $uploaded = Invoke-Adb @('shell','su','-c',"sha256sum $remote")
    if (-not $uploaded.StartsWith($flagHash + ' ')) { throw 'Staged bytes failed verification' }
    $script:writeAttempted = $true
    Invoke-Adb @('shell','su','-c',"dd if=$remote of=/dev/block/by-name/devinfo bs=1 seek=13 count=2 conv=notrunc") | Write-Host
    Invoke-Adb @('shell','su','-c','sync') | Out-Null
    if ((Get-RemoteHash 'devinfo') -ne $expectedPatched) { throw 'POST-WRITE HASH MISMATCH' }
    Write-Host 'Two-byte write verified. Phone has NOT been rebooted.'
    Write-Host 'Unlock success is not confirmed until after reboot and inspection of Android/fastboot state.'
    Write-Host 'Keep the backups. Read the recovery/reset notes in README before rebooting manually.'
} catch {
    Write-Host "STOP: $($_.Exception.Message)" -ForegroundColor Red
    if ($script:writeAttempted) {
        Write-Host 'A partition write was attempted. DO NOT REBOOT or relock. Keep this session and backups for diagnosis.' -ForegroundColor Red
    }
    exit 1
}
