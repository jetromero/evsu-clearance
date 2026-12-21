# Run from PowerShell. Credentials are prompted, never command-line arguments.
$ErrorActionPreference = 'Stop'
$projectUrl = (Read-Host 'Supabase project URL (https://YOUR_PROJECT.supabase.co)').TrimEnd('/')
$parsedUrl = [Uri]$projectUrl
if ($parsedUrl.Scheme -ne 'https' -or -not $parsedUrl.Host.EndsWith('.supabase.co') -or $parsedUrl.UserInfo -or $parsedUrl.Query -or $parsedUrl.Fragment -or $parsedUrl.AbsolutePath -ne '/') {
    throw 'Enter the HTTPS project URL from your Supabase dashboard.'
}
$publicKey = Read-Host 'Supabase publishable or anon key (NOT service-role)'
$adminEmail = Read-Host 'Admin sign-in email'
$recipientEmail = Read-Host 'Send the test to this email address'
$securePassword = Read-Host 'Admin password' -AsSecureString
$credential = New-Object System.Management.Automation.PSCredential($adminEmail, $securePassword)
$session = $null
$sessionHeaders = $null
try {
    $loginBody = @{ email = $adminEmail; password = $credential.GetNetworkCredential().Password } | ConvertTo-Json -Compress
    $session = Invoke-RestMethod -Uri "$projectUrl/auth/v1/token?grant_type=password" -Method Post -Headers @{ apikey = $publicKey } -ContentType 'application/json' -Body $loginBody
    $loginBody = $null
    $sessionHeaders = @{ apikey = $publicKey; Authorization = "Bearer $($session.access_token)" }
    $response = Invoke-RestMethod -Uri "$projectUrl/functions/v1/admin-test-email" -Method Post -Headers $sessionHeaders -ContentType 'application/json' -Body (@{ to = $recipientEmail } | ConvertTo-Json -Compress)
    if ($response.accepted -eq $true) {
        Write-Output 'Provider accepted the test. Check the recipient inbox and spam folder.'
    } else { Write-Output 'The test was not accepted. Check the function deployment and email settings.' }
} catch {
    # Never print raw HTTP errors, request bodies, passwords or session tokens.
    $status = $_.Exception.Response.StatusCode
    Write-Output "Test failed (HTTP $status). Check your sign-in, Admin access, deployment, and email secrets."
} finally {
    if ($sessionHeaders) {
        try {
            Invoke-RestMethod -Uri "$projectUrl/auth/v1/logout?scope=local" -Method Post -Headers $sessionHeaders | Out-Null
        } catch { Write-Output 'Could not close the test session. It will expire normally.' }
    }
    $loginBody = $null
    $credential = $null
    $securePassword = $null
    $session = $null
    $sessionHeaders = $null
}
