@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $scriptPath = Join-Path $env:TEMP ('AccountReport-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/raincakecat/local-account-report/b84e2b8a3d54a5e47857733e24264d5f7f095412/AccountReport.ps1' -OutFile $scriptPath; Unblock-File -LiteralPath $scriptPath; & $scriptPath } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
