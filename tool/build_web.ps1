param([string]$PublicConfig = 'env/web.json')
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
# Validate public settings before compiling; never pass a server .env to Flutter.
dart run tool/prepare_public_config.dart $PublicConfig
if ($LASTEXITCODE -ne 0) { throw 'Public configuration check failed.' }
python tool/check_release_secrets.py
if ($LASTEXITCODE -ne 0) { throw 'App source secret check failed.' }
flutter build web --release --no-web-resources-cdn --pwa-strategy=none --dart-define-from-file=.dart_tool/public_config.json
if ($LASTEXITCODE -ne 0) { throw 'Flutter web build failed.' }
python tool/prepare_web_hosting.py
if ($LASTEXITCODE -ne 0) { throw 'Hosting preparation failed.' }
python tool/check_release_secrets.py build/web
if ($LASTEXITCODE -ne 0) { throw 'Release artifact secret check failed.' }
Write-Output 'Ready to upload: build/web (upload this folder only).'
