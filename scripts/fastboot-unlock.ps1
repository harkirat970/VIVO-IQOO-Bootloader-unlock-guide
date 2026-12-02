# Optional standard fastboot commands. No partition patching or automatic fallback.
[CmdletBinding()]
param([string]$Serial)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Invoke-Fastboot([string[]]$Arguments) {
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = & $script:fastboot @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $savedPreference
    }
    $text = (($output | ForEach-Object { "$_" }) -join "`n").Trim()
    if ($exitCode -ne 0) { throw "Fastboot failed (exit $exitCode): $text" }
    return $text
}

try {
    Write-Host 'Optional standard fastboot unlock commands'
    Write-Host 'These are not required after an already successful unlock.'
    Write-Host 'Enter bootloader fastboot mode first. Android/ADB mode is separate.'
    Write-Host '1. fastboot flashing unlock'
    Write-Host '2. fastboot flashing unlock_critical'
    Write-Host '0. Cancel'
    $choice = Read-Host 'Choose an option'
    if ($choice -eq '0') { exit 0 }
    $command = switch ($choice) {
        '1' { 'unlock' }
        '2' { 'unlock_critical' }
        default { throw 'Invalid option; no command sent' }
    }
    $script:fastboot = (Get-Command fastboot.exe -ErrorAction Stop).Source
    $inventory = Invoke-Fastboot @('devices')
    $devices = @($inventory -split '\r?\n' | ForEach-Object {
        if ($_ -match '^(\S+)\s+fastboot\s*$') { $Matches[1] }
    })
    if (-not $devices.Count) { throw 'No fastboot device found. Enter bootloader mode and check the fastboot USB driver.' }
    if (-not $Serial) {
        if ($devices.Count -eq 1) { $Serial = $devices[0] }
        else {
            for ($n = 0; $n -lt $devices.Count; $n++) { Write-Host "$($n + 1). $($devices[$n])" }
            $selection = Read-Host 'Select device number'
            $index = 0
            if (-not [int]::TryParse($selection, [ref]$index) -or $index -lt 1 -or $index -gt $devices.Count) { throw 'Invalid device selection' }
            $Serial = $devices[$index - 1]
        }
    }
    if ($Serial -notin $devices -or $Serial -notmatch '^[A-Za-z0-9._:-]+$') { throw 'Selected serial is invalid or not connected in fastboot' }
    Write-Host "Selected device: $Serial"
    Write-Host "Command: fastboot -s $Serial flashing $command"
    Write-Host 'This can factory-reset the phone and erase data. Back up first.' -ForegroundColor Yellow
    if ($command -eq 'unlock_critical') { Write-Host 'Critical unlock permits changes to bootloader-critical partitions.' -ForegroundColor Yellow }
    Write-Host 'Support depends on the bootloader. Unknown/unsupported commands stop; no alternative is tried.'
    $phrase = "FASTBOOT $command $Serial ERASE DATA"
    if ((Read-Host "Type $phrase to proceed") -cne $phrase) { throw 'Cancelled; no unlock command sent' }
    Write-Host 'Check the phone for a physical confirmation prompt.'
    Invoke-Fastboot @('-s', $Serial, 'flashing', $command) | Write-Host
    Write-Host 'Command returned successfully. Verify the bootloader lock state; this alone does not prove a successful unlock.'
} catch {
    Write-Host "STOP: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
