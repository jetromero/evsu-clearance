[CmdletBinding()]
param(
    [string]$PublicConfig = 'env/web.staging.json',
    [switch]$AppBundle
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$projectRoot = Split-Path $PSScriptRoot -Parent
$oldEncoding = [Console]::OutputEncoding

function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    $program = Get-Command $Command -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $oldPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $program.Source @Arguments 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message }
            else { $_.ToString() }
        }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $oldPreference }
    if ($code -ne 0) { throw "$Command failed (exit $code). Do not distribute this build." }
}

function Show-Artifact([string]$Path) {
    $item = Get-Item -LiteralPath $Path
    $versionLine = Get-Content -LiteralPath 'pubspec.yaml' |
        Where-Object { $_ -match '^version:\s*\S+\s*$' } | Select-Object -First 1
    Write-Output "Output: $($item.FullName)"
    Write-Output ('Version: ' + ($versionLine -replace '^version:\s*', '').Trim())
    Write-Output ('Size: {0:N2} MiB ({1} bytes)' -f ($item.Length / 1MB), $item.Length)
    Write-Output "SHA-256: $((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash)"
}

Push-Location $projectRoot
try {
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    # Scan app inputs, then repository content. Signing files remain local inputs;
    # the strict web deployment scanner intentionally has different filename rules.
    Invoke-Checked 'python' @('tool/check_release_secrets.py')
    Invoke-Checked 'python' @('tool/check_release_secrets.py', '--repo')
    Invoke-Checked 'flutter' @('analyze')
    Invoke-Checked 'flutter' @('test')
    if (-not (Test-Path -LiteralPath 'android/key.properties')) {
        throw 'Missing android/key.properties. Follow docs/android_release.md; reuse your existing release key.'
    }
    Invoke-Checked 'git' @('check-ignore', '--no-index', 'android/key.properties')
    $tracked = @(Invoke-Checked 'git' @('ls-files', '--', 'android/key.properties'))
    if ($tracked.Count) { throw 'android/key.properties is tracked by Git. Remove it from tracking before building.' }
    if ($env:EVSU_KEY_PROPERTIES) { throw 'Unset EVSU_KEY_PROPERTIES: this script verifies android/key.properties.' }
    $certDigest = (Invoke-Checked 'java' @('tool/AndroidReleaseCheck.java', $projectRoot)).Trim()
    if ($certDigest -notmatch '^[a-f0-9]{64}$') { throw 'Could not verify the release certificate.' }
    Invoke-Checked 'dart' @('run', 'tool/prepare_public_config.dart', $PublicConfig)

    # local.properties uses Java escaping; SDK paths from Flutter are normally
    # absolute Windows paths. Also accept SDK environment settings.
    $sdk = $env:ANDROID_HOME
    if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
    if (-not $sdk) {
        $sdkLine = Get-Content android/local.properties | Where-Object { $_ -match '^sdk\.dir=' } | Select-Object -First 1
        if ($sdkLine) { $sdk = $sdkLine.Substring(8).Replace('\\', '\').Replace('\:', ':') }
    }
    if (-not $sdk) { throw 'Android SDK not found. Run flutter doctor.' }
    $buildTools = Get-ChildItem -LiteralPath (Join-Path $sdk 'build-tools') -Directory |
        Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
    if (-not $buildTools) { throw 'Install Android SDK Build-Tools using Android Studio.' }
    $signer = Join-Path $buildTools.FullName 'apksigner.bat'
    $aapt = Join-Path $buildTools.FullName 'aapt.exe'
    Invoke-Checked 'python' @('tool/check_android_release.py')
    Invoke-Checked 'flutter' @('build', 'apk', '--release', '--dart-define-from-file=.dart_tool/public_config.json')
    $apk = 'build/app/outputs/flutter-apk/app-release.apk'
    Invoke-Checked 'python' @('tool/check_release_secrets.py', $apk)
    $signature = @(Invoke-Checked $signer @('verify', '--verbose', '--print-certs', $apk))
    $digests = @($signature | Select-String '^Signer #\d+ certificate SHA-256 digest: ([a-fA-F0-9]+)$' | ForEach-Object { $_.Matches[0].Groups[1].Value.ToLowerInvariant() })
    if ($digests.Count -ne 1 -or $digests[0] -ne $certDigest -or ($signature -match 'CN=Android Debug')) {
        throw 'APK certificate does not match the validated private release key. Do not distribute.'
    }
    $badging = @(Invoke-Checked $aapt @('dump', 'badging', $apk))
    Invoke-Checked 'python' @('tool/check_android_release.py', '--apk', $apk, '--aapt', $aapt)
    Write-Output 'APK signature verified against your release key; debug signing rejected.'
    $badging | Where-Object { $_ -match '^package:|^application-label:' }
    Show-Artifact $apk
    if ($AppBundle) {
        Invoke-Checked 'flutter' @('build', 'appbundle', '--release', '--dart-define-from-file=.dart_tool/public_config.json')
        $bundle = 'build/app/outputs/bundle/release/app-release.aab'
        Invoke-Checked 'python' @('tool/check_release_secrets.py', $bundle)
        # JAR verification plus certificate equality; Play App Signing may use a
        # different distribution key after upload, but this is our upload key.
        Invoke-Checked 'jarsigner' @('-verify', $bundle)
        $bundleCert = @(Invoke-Checked 'keytool' @('-J-Duser.language=en', '-printcert', '-jarfile', $bundle))
        $bundleHashes = @($bundleCert | Select-String 'SHA256:\s*([A-Fa-f0-9:]+)' | ForEach-Object { $_.Matches[0].Groups[1].Value.Replace(':','').ToLowerInvariant() })
        if ($bundleHashes.Count -ne 1 -or $bundleHashes[0] -ne $certDigest) { throw 'Bundle signer does not match the release key.' }
        Write-Output 'App bundle signature verified against your release key.'
        Show-Artifact $bundle
    }
} finally {
    [Console]::OutputEncoding = $oldEncoding
    Pop-Location
}
