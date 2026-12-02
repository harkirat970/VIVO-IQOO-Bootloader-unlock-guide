"""Run the fastboot menu against a fake executable; never contacts a phone."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PS = str(Path(os.environ['SystemRoot']) / 'System32/WindowsPowerShell/v1.0/powershell.exe')

with tempfile.TemporaryDirectory(prefix='fastboot-menu-test-') as folder:
    folder = Path(folder)
    mock = folder / 'fake-fastboot.cmd'
    log = folder / 'commands.txt'
    runner = folder / 'runner.ps1'
    runner.write_text("function Get-Command { param($Name, $ErrorAction) [pscustomobject]@{Source=$env:MOCK_FASTBOOT} }\n& $env:TEST_SCRIPT\nexit $LASTEXITCODE\n")
    env = dict(os.environ, MOCK_FASTBOOT=str(mock), TEST_SCRIPT=str(ROOT / 'scripts/fastboot-unlock.ps1'))
    cases = [
        ('cancel menu', '0\n', 0, False, 0),
        ('cancel confirmation', '1\nNO\n', 0, False, 1),
        ('normal unlock', '1\nFASTBOOT unlock TEST123 ERASE DATA\n', 0, True, 0),
        ('critical unlock', '2\nFASTBOOT unlock_critical TEST123 ERASE DATA\n', 0, True, 0),
        ('unsupported command', '1\nFASTBOOT unlock TEST123 ERASE DATA\n', 1, True, 1),
    ]
    for name, answers, native_exit, sends_unlock, expected_exit in cases:
        log.unlink(missing_ok=True)
        mock.write_text('@echo off\n'
                        'if "%1"=="devices" (\n echo TEST123 fastboot\n exit /b 0\n)\n'
                        f'echo %*>>"{log}"\n'
                        'echo bootloader response 1>&2\n'
                        f'exit /b {native_exit}\n')
        result = subprocess.run([PS, '-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-File', str(runner)],
                                input=answers, capture_output=True, text=True, env=env, timeout=20)
        assert result.returncode == expected_exit, (name, result.stdout, result.stderr)
        assert log.exists() == sends_unlock, (name, result.stdout)
        if sends_unlock:
            command = 'unlock_critical' if name == 'critical unlock' else 'unlock'
            assert log.read_text().strip() == f'-s TEST123 flashing {command}', log.read_text()
        print('PASS:', name)
