[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('staging', 'production')]
    [string]$Env,
    # Build, scan and package with Wrangler, without publishing anything.
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$projectRoot = Split-Path $PSScriptRoot -Parent
$wranglerVersion = '4.177.0'
$previousConsoleEncoding = [Console]::OutputEncoding
$previousOutputEncoding = $OutputEncoding
$previousWranglerOutputPath = $env:WRANGLER_OUTPUT_FILE_PATH
$wranglerOutputPath = $null

function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    $application = Get-Command $Command -CommandType Application -ErrorAction Stop |
        Select-Object -First 1
    $previousPreference = $ErrorActionPreference
    try {
        # Windows PowerShell 5 treats stderr as an error when output is redirected,
        # even for successful Flutter/Wrangler notices. Stream it as text and
        # decide success ONLY from the process exit code, never from its wording.
        $ErrorActionPreference = 'Continue'
        & $application.Source @Arguments 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) {
                $_.Exception.Message
            } else {
                $_.ToString()
            }
        }
        $nativeExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    if ($nativeExitCode -ne 0) {
        throw "$Command failed (exit $nativeExitCode). Deployment stopped."
    }
}

Push-Location $projectRoot
try {
    # Flutter and Wrangler emit UTF-8; Windows PowerShell 5 otherwise decodes
    # their checkmarks and progress text using the legacy console code page.
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $OutputEncoding = [Console]::OutputEncoding
    foreach ($command in @('flutter', 'dart', 'python', 'git', 'node', 'npx.cmd')) {
        if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
            throw "Install $command and reopen PowerShell before deploying."
        }
    }
    $nodeVersion = [version]((Invoke-Checked 'node' @('--version')).Trim().TrimStart('v'))
    if ($nodeVersion -lt [version]'22.19.0') {
        throw 'Wrangler requires Node.js 22.19.0 or newer. Install current Node LTS and reopen PowerShell.'
    }
    $publicConfig = "env/web.$Env.json"
    if (-not (Test-Path -LiteralPath $publicConfig)) {
        throw "Copy env/web.$Env.example.json to $publicConfig and fill its three PUBLIC settings."
    }

    # Validate the exact file sent to Flutter. Never print its contents.
    Invoke-Checked 'dart' @('run', 'tool/prepare_public_config.dart', $publicConfig)
    $otherEnv = if ($Env -eq 'staging') { 'production' } else { 'staging' }
    $otherConfig = "env/web.$otherEnv.json"
    if (Test-Path -LiteralPath $otherConfig) {
        $currentSettings = Get-Content -Raw -LiteralPath $publicConfig | ConvertFrom-Json
        $otherSettings = Get-Content -Raw -LiteralPath $otherConfig | ConvertFrom-Json
        if ($currentSettings.SUPABASE_URL.TrimEnd('/') -eq $otherSettings.SUPABASE_URL.TrimEnd('/')) {
            throw 'Staging and production must use separate Supabase projects. Deployment stopped.'
        }
    }
    # The ignored, untracked Android signing input may stay on this computer.
    # Both web output scans below still reject any copy included in the website.
    Invoke-Checked 'python' @('tool/check_release_secrets.py', '--deployment-repo')
    Invoke-Checked 'flutter' @('analyze')

    $buildArgs = @('build', 'web', '--release', '--csp', '--no-web-resources-cdn',
        ('--dart-define-from-file=' + $publicConfig))
    # Support the installed SDK without requiring an unrelated Flutter upgrade.
    $buildHelp = Invoke-Checked 'flutter' @('build', 'web', '--help')
    if ($buildHelp -match '--pwa-strategy') { $buildArgs += '--pwa-strategy=none' }
    if ($buildHelp -match '--web-content-hash') { $buildArgs += '--web-content-hash' }
    Invoke-Checked 'flutter' $buildArgs
    Invoke-Checked 'python' @('tool/prepare_cloudflare.py', '--env', $Env, '--config', $publicConfig)

    # Repeat after building: nothing is uploaded before all three scans pass.
    Invoke-Checked 'python' @('tool/check_release_secrets.py', '--deployment-repo')
    Invoke-Checked 'python' @('tool/check_release_secrets.py', 'build/web')
    Invoke-Checked 'python' @('tool/check_release_secrets.py', "build/cloudflare/$Env")
    $deployArgs = @('--yes', "wrangler@$wranglerVersion", 'deploy', '--config',
        'wrangler.jsonc', '--env', $Env)
    if ($DryRun) { $deployArgs += '--dry-run' }
    # Keep Wrangler attached directly to the terminal. Piping it through
    # Invoke-Checked/Tee-Object makes stdout non-interactive, so first-time
    # workers.dev registration and account selection cannot ask for input.
    # Read deployment URLs from Wrangler's separate structured output instead.
    $wranglerOutputPath = Join-Path $projectRoot (
        '.dart_tool/wrangler-deploy-' + [guid]::NewGuid().ToString('N') + '.jsonl')
    $env:WRANGLER_OUTPUT_FILE_PATH = $wranglerOutputPath
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        # npx.cmd is intentional: Windows PowerShell may block npx.ps1.
        # Do not add a pipeline, output capture or redirection to this command.
        & npx.cmd @deployArgs
        $deployExitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    if ($deployExitCode -ne 0) {
        throw ('Wrangler deployment failed (exit ' + $deployExitCode + '). ' +
            'If workers.dev is not registered, open Cloudflare Dashboard > ' +
            'Workers & Pages and complete the subdomain setup, then rerun this script. ' +
            'Run it directly in PowerShell without piping or redirecting its output.')
    }
    if ($DryRun) {
        Write-Output "Validated $Env. Nothing published."
    } else {
        Write-Output "Deployed $Env. Follow docs/cloudflare_deployment.md smoke tests."
        $deployTargets = @()
        if (Test-Path -LiteralPath $wranglerOutputPath) {
            foreach ($line in Get-Content -LiteralPath $wranglerOutputPath -Encoding UTF8) {
                try {
                    $entry = $line | ConvertFrom-Json
                    if ($entry.type -eq 'deploy' -and $entry.worker_name -eq "evsu-clearance-$Env") {
                        $deployTargets += $entry.targets
                    }
                } catch {
                    Write-Warning 'Could not read a deployment result; use the URL printed by Wrangler.'
                }
            }
        }
        $urlMatch = [regex]::Match(($deployTargets -join "`n"),
            "https://evsu-clearance-$Env\.[a-zA-Z0-9-]+\.workers\.dev")
        if ($urlMatch.Success) {
            $siteOrigin = $urlMatch.Value
            Write-Output "Supabase $Env project ONLY:"
            Write-Output "Site URL: $siteOrigin/"
            Write-Output "Redirect URL: $siteOrigin/auth/reset-password"
            Write-Output 'Redirect URL (Android): ph.edu.evsu.clearance://auth/reset-password'
            Write-Output "ALLOWED_WEB_ORIGINS=$siteOrigin"
            Write-Output 'Use scripts/configure-staff-auth.ps1 to sync PUBLIC_SITE_URL and Supabase Auth templates from this environment config.'
            if ($Env -eq 'staging') {
                Write-Output 'Redirect URL (development): http://localhost:7357/auth/reset-password'
                Write-Output 'DEVELOPMENT_WEB_ORIGINS=http://localhost:7357'
            } else {
                Write-Output 'DEVELOPMENT_WEB_ORIGINS= (leave empty on the production project)'
            }
        } else {
            Write-Warning 'Get the exact workers.dev URL from Workers & Pages in the dashboard, then follow the URL table in the deployment guide.'
        }
    }
} finally {
    $env:WRANGLER_OUTPUT_FILE_PATH = $previousWranglerOutputPath
    if ($wranglerOutputPath -and (Test-Path -LiteralPath $wranglerOutputPath)) {
        Remove-Item -LiteralPath $wranglerOutputPath
    }
    [Console]::OutputEncoding = $previousConsoleEncoding
    $OutputEncoding = $previousOutputEncoding
    Pop-Location
}
