@echo off
setlocal DisableDelayedExpansion
set "rainCheckLive="
if /I "%~1"=="live" set "rainCheckLive=1"
set "checkerPowerShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "checkerPowerShell=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%checkerPowerShell%" (
    >&2 echo Windows PowerShell is required to run Rain Check.
    exit /b 1
)
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $scannerCommit = 'e3f4d3f78ba048a08e348e9d8dc38c65062ee2fa'; $scriptPath = Join-Path $env:TEMP ('RainCheck-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/rain-check/' + $scannerCommit + '/RainCheck.ps1') -OutFile $scriptPath; $sha = [Security.Cryptography.SHA256]::Create(); $stream = [IO.File]::OpenRead($scriptPath); try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose(); $sha.Dispose() }; if ($actual -cne '03E54097C9835F13D1ACD3B8D463472F2E765B1F9E0D71607BEC95A56AC29EA5') { throw 'Scanner download failed SHA-256 verification.' }; Unblock-File -LiteralPath $scriptPath; $options = @{ ScannerCommit = $scannerCommit; Combined = $true; FullScan = $true; OpenDownloads = $true }; if ($env:rainCheckLive -eq '1') { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true }; & $scriptPath @options } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
