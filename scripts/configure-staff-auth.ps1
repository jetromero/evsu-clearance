[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('staging', 'production')][string]$Env,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$projectRoot = Split-Path $PSScriptRoot -Parent
$configPath = Join-Path $projectRoot "env/web.$Env.json"
& dart run (Join-Path $projectRoot 'tool/prepare_public_config.dart') $configPath
if ($LASTEXITCODE -ne 0) { throw 'Public configuration is invalid.' }
$config = Get-Content -Raw -LiteralPath $configPath | ConvertFrom-Json
$site = ([uri]$config.PUBLIC_SITE_URL).GetLeftPart([System.UriPartial]::Authority)
$otherEnv = if ($Env -eq 'staging') { 'production' } else { 'staging' }
$otherConfigPath = Join-Path $projectRoot "env/web.$otherEnv.json"
if (Test-Path -LiteralPath $otherConfigPath) {
    $otherConfig = Get-Content -Raw -LiteralPath $otherConfigPath | ConvertFrom-Json
    if ($config.SUPABASE_URL.TrimEnd('/') -eq $otherConfig.SUPABASE_URL.TrimEnd('/')) {
        throw 'Staging and production must use separate Supabase projects.'
    }
}
$projectRef = ([uri]$config.SUPABASE_URL).Host.Split('.')[0]
if ($projectRef -notmatch '^[a-z]{20}$') { throw 'Expected a hosted Supabase project URL.' }
$redirects = @("$site/auth/reset-password", 'ph.edu.evsu.clearance://auth/reset-password')
if ($Env -eq 'staging') { $redirects += 'http://localhost:7357/auth/reset-password' }
$desired = @{
    site_url = $site
    uri_allow_list = $redirects -join ','
    mailer_otp_exp = 600
    mailer_otp_length = 6
    mailer_subjects_recovery = 'Reset your EVSU Clearance password'
    mailer_subjects_invite = 'Your EVSU Clearance staff invitation'
    # Read plain strings: Windows PowerShell Get-Content attaches file metadata
    # that ConvertTo-Json otherwise includes instead of a simple template string.
    mailer_templates_recovery_content = [System.IO.File]::ReadAllText((Join-Path $projectRoot 'supabase/templates/recovery.html'), [System.Text.Encoding]::UTF8)
    mailer_templates_invite_content = [System.IO.File]::ReadAllText((Join-Path $projectRoot 'supabase/templates/invite.html'), [System.Text.Encoding]::UTF8)
}
Write-Output "Target: $Env / $projectRef"
Write-Output "Site URL: $site"
Write-Output "Redirect URLs: $($redirects -join ', ')"
Write-Output 'Reset and Invite: checked-in token-hash templates; 6 digits; expiry 600 seconds.'
if (-not $Apply) {
    Write-Output 'Preview only. Use -Apply after deploying the matching app, migration and functions.'
    return
}
# A Management API personal access token, not an anon/service-role key. Read
# it silently if absent. Never echo it or persist it in the repository.
$token = $env:SUPABASE_ACCESS_TOKEN
if (-not $token) {
    $secureToken = Read-Host 'Supabase personal access token (hidden)' -AsSecureString
    $token = [System.Net.NetworkCredential]::new('', $secureToken).Password
}
if (-not $token) { throw 'A Supabase personal access token is required.' }
$headers = @{ Authorization = "Bearer $token" }
$api = "https://api.supabase.com/v1/projects/$projectRef"
try {
    $existing = Invoke-RestMethod -Method Get -Uri "$api/config/auth" -Headers $headers
    # Print only public routing fields, never the full config (it can hold SMTP secrets).
    Write-Output "Previous Site URL: $($existing.site_url)"
    Write-Output "Previous Redirect URLs: $($existing.uri_allow_list)"
    # Send explicit UTF-8 bytes. Windows PowerShell's default string encoding can
    # turn curly quotation marks into unescaped JSON quotes and corrupt the body.
    $authBody = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $desired -Depth 5))
    $null = Invoke-RestMethod -Method Patch -Uri "$api/config/auth" -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $authBody
    $secrets = @(
        @{ name = 'PUBLIC_SITE_URL'; value = $site },
        @{ name = 'ALLOWED_WEB_ORIGINS'; value = $site },
        @{ name = 'DEVELOPMENT_WEB_ORIGINS'; value = $(if ($Env -eq 'staging') { 'http://localhost:7357' } else { '' }) }
    )
    $secretsBody = [System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $secrets))
    $null = Invoke-RestMethod -Method Post -Uri "$api/secrets" -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $secretsBody
    $secretNames = Invoke-RestMethod -Method Get -Uri "$api/secrets" -Headers $headers
    if ($secretNames.name -contains 'STAFF_PASSWORD_RESET_REDIRECT') {
        $deleteBody = [System.Text.Encoding]::UTF8.GetBytes('["STAFF_PASSWORD_RESET_REDIRECT"]')
        $null = Invoke-RestMethod -Method Delete -Uri "$api/secrets" -Headers $headers -ContentType 'application/json; charset=utf-8' -Body $deleteBody
    }
    $verified = Invoke-RestMethod -Method Get -Uri "$api/config/auth" -Headers $headers
    foreach ($key in $desired.Keys) {
        if ($verified.$key -cne $desired[$key]) { throw "Auth setting verification failed: $key" }
    }
    Write-Output 'Auth URLs and both email templates verified. Public URL/CORS secrets updated. Other secrets and SMTP settings were preserved.'
} finally {
    $token = $null
    $headers.Clear()
}
