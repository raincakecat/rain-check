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
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $scannerCommit = 'ab816a0bd4e166426758f2be85b3bc87cf3d6a5f'; $scriptPath = Join-Path $env:TEMP ('RainCheck-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/rain-check/' + $scannerCommit + '/RainCheck.ps1') -OutFile $scriptPath; $expectedScannerHash = 'D7BB2C94A10949A71FCC2FA31DCDD99171D7F58498F2F954B9608AA03E7E8F85'; if ((Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256).Hash -cne $expectedScannerHash) { throw 'Scanner download failed SHA-256 verification.' }; Unblock-File -LiteralPath $scriptPath; $options = @{ ScannerCommit = $scannerCommit; ExpectedScannerSha256 = $expectedScannerHash; Combined = $true; FullScan = $true; OpenDownloads = $true }; if ($env:rainCheckLive -eq '1') { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true }; $lockedScript = [IO.File]::OpenRead($scriptPath); try { if ((Get-FileHash -InputStream $lockedScript -Algorithm SHA256).Hash -cne $expectedScannerHash) { throw 'Scanner changed before launch.' }; & $scriptPath @options } finally { $lockedScript.Dispose() } } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
