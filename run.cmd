@echo off
setlocal DisableDelayedExpansion
set "checkerPowerShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "checkerPowerShell=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%checkerPowerShell%" (
    >&2 echo Windows PowerShell is required to run Rain Check.
    exit /b 1
)
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $scannerCommit = '3c988dd7cfc553e817ac5473707d8df153d5a66b'; $scriptPath = Join-Path $env:TEMP ('RainCheck-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/rain-check/' + $scannerCommit + '/RainCheck.ps1') -OutFile $scriptPath; $sha = [Security.Cryptography.SHA256]::Create(); $stream = [IO.File]::OpenRead($scriptPath); try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose(); $sha.Dispose() }; if ($actual -cne '544C74CB992362D6351294B604B3F94C68A703FA6E715CD9530FBE25CD12192A') { throw 'Scanner download failed SHA-256 verification.' }; Unblock-File -LiteralPath $scriptPath; & $scriptPath -ScannerCommit $scannerCommit -Combined -FullScan -OpenDownloads } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
