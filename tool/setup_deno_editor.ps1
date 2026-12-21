# Restores the workspace-local Deno executable after flutter clean.
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$runtimeDirectory = Join-Path $projectRoot '.dart_tool/deno-editor'
$runtimeSource = (& npx.cmd --yes --package deno deno eval 'console.log(Deno.execPath())' | Select-Object -Last 1)
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $runtimeSource)) {
    throw 'Could not locate Deno. Check your Node.js installation and network connection.'
}
New-Item -ItemType Directory -Path $runtimeDirectory -Force | Out-Null
Copy-Item -LiteralPath $runtimeSource -Destination (Join-Path $runtimeDirectory 'deno.exe') -Force
Write-Output 'Deno editor runtime is ready. Reload the VS Code window.'
