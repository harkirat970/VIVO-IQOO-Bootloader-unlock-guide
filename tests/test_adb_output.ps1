# Offline regression tests under Windows PowerShell 5.1. No ADB or phone used.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/unlock-device.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw 'Script has parse errors' }
$function = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-Adb' }, $true)
# Load only the function under test, never the unlock workflow.
. ([scriptblock]::Create($function.Extent.Text))
$folder = Join-Path ([IO.Path]::GetTempPath()) ('adb output test ' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $folder | Out-Null
try {
    $script:adb = Join-Path $folder 'mock-adb.cmd'
    $script:device = 'offline-test'
    foreach ($case in @(
        @{ Name='push progress'; Code=0; Out=''; Err='1 file pushed, 0 skipped.' },
        @{ Name='dd progress'; Code=0; Out=''; Err='2+0 records out' },
        @{ Name='stdout and stderr'; Code=0; Out='normal output'; Err='progress' },
        @{ Name='silent success'; Code=0; Out=''; Err='' },
        @{ Name='failed command'; Code=7; Out=''; Err='device offline' },
        @{ Name='silent failure'; Code=9; Out=''; Err='' }
    )) {
        $lines = @('@echo off')
        if ($case.Out) { $lines += "echo $($case.Out)" }
        if ($case.Err) { $lines += "echo $($case.Err) 1>&2" }
        $lines += "exit /b $($case.Code)"
        Set-Content -LiteralPath $script:adb -Value $lines -Encoding ASCII
        $failure = $null
        $result = ''
        try { $result = Invoke-Adb @('push', 'path with spaces.bin', '/unused') }
        catch { $failure = $_.Exception.Message }
        if ($ErrorActionPreference -ne 'Stop') { throw 'Error preference was not restored' }
        if ($case.Code -eq 0) {
            if ($failure) { throw "$($case.Name): $failure" }
            foreach ($expected in @($case.Out, $case.Err)) {
                if ($expected -and -not $result.Contains($expected)) { throw 'Missing command output' }
            }
        } else {
            if (-not $failure -or -not $failure.Contains("exit $($case.Code)")) { throw 'Nonzero exit was not rejected' }
            if ($case.Err -and -not $failure.Contains($case.Err)) { throw 'Missing failure diagnostics' }
        }
        Write-Host "PASS: $($case.Name)"
    }
} finally {
    Remove-Item -LiteralPath (Join-Path $folder 'mock-adb.cmd') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $folder -Force
}
