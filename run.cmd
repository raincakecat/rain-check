@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $scriptPath = Join-Path $env:TEMP ('RainsAltChecker-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/raincakecat/rains-alt-checker/038568404d35edfb4af5ccf7f20640d749673c6e/AccountReport.ps1' -OutFile $scriptPath; Unblock-File -LiteralPath $scriptPath; & $scriptPath } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
