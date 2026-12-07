@echo off
setlocal DisableDelayedExpansion
set "checkerPowerShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "checkerPowerShell=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%checkerPowerShell%" (
    >&2 echo Windows PowerShell is required to run Raincake's Checker.
    exit /b 1
)
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $scannerCommit = '1bc796d5671dee375adaffcb6e40cee343fd79ee'; $scriptPath = Join-Path $env:TEMP ('RaincakesChecker-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/raincakes-checker/' + $scannerCommit + '/AccountReport.ps1') -OutFile $scriptPath; $sha = [Security.Cryptography.SHA256]::Create(); $stream = [IO.File]::OpenRead($scriptPath); try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose(); $sha.Dispose() }; if ($actual -cne 'E2B24459BC26FD8B9C05D05BD34C4396333C2BE7A04A7777F1C1D6E3F024D6EC') { throw 'Scanner download failed SHA-256 verification.' }; Unblock-File -LiteralPath $scriptPath; & $scriptPath -ScannerCommit $scannerCommit -Combined -FullScan -OpenDownloads } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
