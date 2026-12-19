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
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $scannerCommit = '60916a61a211b1bbf24da50496ca1b94ad5f255e'; $scriptPath = Join-Path $env:TEMP ('RainCheck-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/rain-check/' + $scannerCommit + '/RainCheck.ps1') -OutFile $scriptPath; $sha = [Security.Cryptography.SHA256]::Create(); $stream = [IO.File]::OpenRead($scriptPath); try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose(); $sha.Dispose() }; if ($actual -cne 'D0BB588957AD1F6BA6D6FD567E93D85C020875CF68DE4CDC35703BA9F19F869D') { throw 'Scanner download failed SHA-256 verification.' }; Unblock-File -LiteralPath $scriptPath; $options = @{ ScannerCommit = $scannerCommit; Combined = $true; FullScan = $true; OpenDownloads = $true }; if ($env:rainCheckLive -eq '1') { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true }; & $scriptPath @options } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
