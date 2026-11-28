"""Offline catalog rejection tests. Never invokes ADB or touches a phone."""
import copy
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PS = str(Path(os.environ['SystemRoot']) / 'System32/WindowsPowerShell/v1.0/powershell.exe')
base = json.loads((ROOT / 'profiles/devices.json').read_text())
cases = [('valid', base, True)]
for name, field, value in [('unsupported algorithm', 'algorithm', 'guess'), ('invalid output hash', 'patchedHash', 'bad'), ('unsafe partition', 'requiredBackups', ['../../devinfo']), ('missing backup', 'requiredBackups', ['devinfo'])]:
    data = copy.deepcopy(base)
    data['profiles'][0][field] = value
    cases.append((name, data, False))
for name, catalog, succeeds in cases:
    with tempfile.TemporaryDirectory(prefix='vivo-profile-test-') as folder:
        root = Path(folder)
        (root / 'scripts').mkdir()
        (root / 'profiles').mkdir()
        script = root / 'scripts/unlock-device.ps1'
        shutil.copyfile(ROOT / 'scripts/unlock-device.ps1', script)
        (root / 'profiles/devices.json').write_text(json.dumps(catalog))
        result = subprocess.run([str(PS), '-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-File', str(script), '-ListProfiles'], capture_output=True, text=True, timeout=20)
        assert (result.returncode == 0) == succeeds, (name, result.stdout, result.stderr)
        print('PASS:', name)
