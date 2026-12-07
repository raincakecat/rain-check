@echo off
setlocal DisableDelayedExpansion
set "checkerPowerShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "checkerPowerShell=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%checkerPowerShell%" (
    >&2 echo Windows PowerShell is required to run Raincake's Checker.
    exit /b 1
)
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $scannerCommit = '1bec673ad7b0bd3572c65335b186b674e70ab173'; $scriptPath = Join-Path $env:TEMP ('RaincakesChecker-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/raincakes-checker/' + $scannerCommit + '/AccountReport.ps1') -OutFile $scriptPath; $sha = [Security.Cryptography.SHA256]::Create(); $stream = [IO.File]::OpenRead($scriptPath); try { $actual = [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '') } finally { $stream.Dispose(); $sha.Dispose() }; if ($actual -cne '3BCA95F6547BA62D07DD430E1A60D36430FDAA9738D7D4FD14673CD3868F9379') { throw 'Scanner download failed SHA-256 verification.' }; Unblock-File -LiteralPath $scriptPath; & $scriptPath -ScannerCommit $scannerCommit -Combined -FullScan -OpenDownloads } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
