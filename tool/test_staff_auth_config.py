"""Exercise the Windows PowerShell setup script without network or credentials."""
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
POWERSHELL = shutil.which('powershell.exe')


@unittest.skipUnless(POWERSHELL, 'Windows PowerShell regression test')
class StaffAuthConfigTests(unittest.TestCase):
    def test_templates_and_secret_requests_are_valid_utf8_json(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('scripts', 'env', 'supabase/templates'):
                (root / name).mkdir(parents=True)
            script = 'scripts/configure-staff-auth.ps1'
            shutil.copyfile(ROOT / script, root / script)
            for name in ('recovery.html', 'invite.html'):
                shutil.copyfile(ROOT / 'supabase/templates' / name,
                                root / 'supabase/templates' / name)
            (root / 'env/web.staging.json').write_text(json.dumps({
                'PUBLIC_SITE_URL': 'https://staging.example.org',
                'SUPABASE_URL': 'https://abcdefghijklmnopqrst.supabase.co',
            }), encoding='utf-8')
            harness = root / 'check.ps1'
            harness.write_text(r'''
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$global:staffTestAuth = $null
$global:staffTestCalls = [System.Collections.Generic.List[string]]::new()
$global:staffTestRoot = $PSScriptRoot
# Stub the native build-config check and Management API: no real calls occur.
function dart { $global:LASTEXITCODE = 0 }
function Invoke-RestMethod {
    param($Method, $Uri, $Headers, $ContentType, $Body)
    $global:staffTestCalls.Add("$Method $Uri")
    if ($Method -eq 'Get') {
        if ($Uri.EndsWith('/config/auth')) {
            if ($null -ne $global:staffTestAuth) { return $global:staffTestAuth }
            return [pscustomobject]@{site_url = ''; uri_allow_list = ''}
        }
        if ($Uri.EndsWith('/secrets')) {
            return @([pscustomobject]@{name = 'STAFF_PASSWORD_RESET_REDIRECT'})
        }
        throw 'Unexpected read endpoint.'
    }
    if ($Body -isnot [byte[]]) { throw 'Request must supply explicit bytes.' }
    if ($ContentType -ne 'application/json; charset=utf-8') {
        throw 'Missing UTF-8 content type.'
    }
    $utf8 = [System.Text.UTF8Encoding]::new($false, $true)
    $text = $utf8.GetString($Body)
    $decoded = ConvertFrom-Json -InputObject $text
    if ($Method -eq 'Patch' -and $Uri.EndsWith('/config/auth')) {
        foreach ($name in @('recovery', 'invite')) {
            $actual = $decoded."mailer_templates_${name}_content"
            $expected = [System.IO.File]::ReadAllText(
                (Join-Path $global:staffTestRoot "supabase/templates/$name.html"), $utf8)
            if ($actual -isnot [string] -or $actual -cne $expected) {
                throw "Template $name was changed or serialized as an object."
            }
        }
        if ($decoded.mailer_otp_length -ne 6 -or $decoded.mailer_otp_exp -ne 600) {
            throw 'OTP settings changed.'
        }
        $global:staffTestAuth = $decoded
    } elseif ($Method -eq 'Post' -and $Uri.EndsWith('/secrets')) {
        if ($decoded.Count -ne 3) { throw 'Expected three environment settings.' }
        if ($decoded[0].value -cne 'https://staging.example.org') {
            throw 'Incorrect public site URL.'
        }
    } elseif ($Method -eq 'Delete' -and $Uri.EndsWith('/secrets')) {
        if ($text -cne '["STAFF_PASSWORD_RESET_REDIRECT"]') {
            throw 'Unexpected secret deletion.'
        }
    } else { throw 'Unexpected write endpoint.' }
}
$env:SUPABASE_ACCESS_TOKEN = 'offline-test-placeholder'
& (Join-Path $PSScriptRoot 'scripts/configure-staff-auth.ps1') -Env staging
if ($global:staffTestCalls.Count -ne 0) { throw 'Preview called the API.' }
& (Join-Path $PSScriptRoot 'scripts/configure-staff-auth.ps1') -Env staging -Apply
if ($global:staffTestCalls.Count -ne 6) { throw 'Apply did not complete all requests.' }
Write-Output 'PASS: template bytes, API request bodies, preview and verification.'
''', encoding='utf-8')
            result = subprocess.run(
                [POWERSHELL, '-NoProfile', '-ExecutionPolicy', 'Bypass',
                 '-File', str(harness)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn('PASS: template bytes', result.stdout)


if __name__ == '__main__':
    unittest.main()
