@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $scriptPath = Join-Path $env:TEMP ('RainsAltChecker-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing 'https://raw.githubusercontent.com/raincakecat/rains-alt-checker/9d2d859cebb7f85898914f27cf4e0ee19aee348b/AccountReport.ps1' -OutFile $scriptPath; Unblock-File -LiteralPath $scriptPath; & $scriptPath -FullScan -OpenDownloads } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
