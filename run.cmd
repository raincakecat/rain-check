@echo off
setlocal DisableDelayedExpansion
set "rainCheckLive="
if /I "%~1"=="live" set "rainCheckLive=1"
if /I "%~1"=="live-input" set "rainCheckLive=input"
set "checkerPowerShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "checkerPowerShell=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%checkerPowerShell%" (
    >&2 echo Windows PowerShell is required to run Rain Check.
    exit /b 1
)
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; try { $commitResponse = Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Headers @{ Accept = 'application/vnd.github.sha'; 'Cache-Control' = 'no-cache' } -Uri 'https://api.github.com/repos/raincakecat/rain-check/commits/main'; $scannerCommit = [Text.Encoding]::ASCII.GetString($commitResponse.RawContentStream.ToArray()).Trim() } catch { throw 'Could not resolve the latest Rain Check commit on GitHub. Try again shortly.' }; if ($scannerCommit -cnotmatch '^[a-f0-9]{40}$') { throw 'GitHub returned an invalid Rain Check commit.' }; $scriptPath = Join-Path $env:TEMP ('RainCheck-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/rain-check/' + $scannerCommit + '/RainCheck.ps1') -OutFile $scriptPath; $expectedScannerHash = (Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256).Hash; Unblock-File -LiteralPath $scriptPath; $options = @{ ScannerCommit = $scannerCommit; ExpectedScannerSha256 = $expectedScannerHash; Combined = $true; FullScan = $true; OpenDownloads = $true }; if ($env:rainCheckLive) { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true }; if ($env:rainCheckLive -eq 'input') { $options.WatchSyntheticInput = $true }; $lockedScript = [IO.File]::OpenRead($scriptPath); try { if ((Get-FileHash -InputStream $lockedScript -Algorithm SHA256).Hash -cne $expectedScannerHash) { throw 'Scanner changed before launch.' }; & $scriptPath @options } finally { $lockedScript.Dispose() } } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
