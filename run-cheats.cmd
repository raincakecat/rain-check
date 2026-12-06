@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $scriptPath = Join-Path $env:TEMP ('RainsCheatFinder-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/raincakecat/rains-alt-checker/65f9d7dead3bee8c006dd5039c51c602aa407b15/AccountReport.ps1' -OutFile $scriptPath; Unblock-File -LiteralPath $scriptPath; & $scriptPath -CheatScan -FullScan -OpenDownloads } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
