@echo off
setlocal DisableDelayedExpansion
set "rainCheckLive="
set "rainCheckMode="
if /I "%~1"=="live" set "rainCheckLive=1"
if /I "%~1"=="live-input" set "rainCheckLive=input"
set "checkerPowerShell=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "checkerPowerShell=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%checkerPowerShell%" (
    >&2 echo Windows PowerShell is required to run Rain Check.
    exit /b 1
)
set "localScanner=%~dp0RainCheck.ps1"
if exist "%localScanner%" if "%~1"=="" (
    echo Rain Check local scan
    echo   1  Full scan
    echo   2  Live watch
    echo   3  Live input watch
    echo   4  Inspect one JAR
    echo   5  Offline full scan
    set /p rainCheckMode=Choose 1-5: 
)
"%checkerPowerShell%" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -Command "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; $fallbackCommit = '78c6fd1b45a0d1dbbcb2fc5f42acfdfadb9e64a8'; $localScanner = $env:localScanner; $mode = [string]$env:rainCheckMode; $options = @{ Combined = $true; FullScan = $true; OpenDownloads = $true }; if ($env:rainCheckLive) { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true }; if ($env:rainCheckLive -eq 'input') { $options.WatchSyntheticInput = $true }; if ($localScanner -and (Test-Path -LiteralPath $localScanner -PathType Leaf)) { if (-not $env:rainCheckLive) { switch ($mode) { '2' { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true } '3' { $options.LiveWatchSeconds = 30; $options.WriteTimelineCsv = $true; $options.WatchSyntheticInput = $true } '4' { $jar = Read-Host 'JAR or ZIP path'; if (-not $jar) { throw 'A JAR or ZIP path is required.' }; $options = @{ InspectJar = $jar; OpenDownloads = $true } } '5' { $options.Offline = $true } default { } } }; & $localScanner @options; exit $LASTEXITCODE }; try { $commitResponse = Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Headers @{ Accept = 'application/vnd.github.sha'; 'Cache-Control' = 'no-cache' } -Uri 'https://api.github.com/repos/raincakecat/rain-check/commits/main'; $scannerCommit = [Text.Encoding]::ASCII.GetString($commitResponse.RawContentStream.ToArray()).Trim() } catch { $scannerCommit = $fallbackCommit; Write-Host ('GitHub commit lookup failed. Using pinned commit ' + $fallbackCommit + '.') }; if ($scannerCommit -cnotmatch '^[a-f0-9]{40}$') { throw 'GitHub returned an invalid Rain Check commit.' }; $scriptPath = Join-Path $env:TEMP ('RainCheck-' + [guid]::NewGuid() + '.ps1'); try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 -Uri ('https://raw.githubusercontent.com/raincakecat/rain-check/' + $scannerCommit + '/RainCheck.ps1') -OutFile $scriptPath; $expectedScannerHash = (Get-FileHash -LiteralPath $scriptPath -Algorithm SHA256).Hash; Unblock-File -LiteralPath $scriptPath; $options.ScannerCommit = $scannerCommit; $options.ExpectedScannerSha256 = $expectedScannerHash; $lockedScript = [IO.File]::OpenRead($scriptPath); try { if ((Get-FileHash -InputStream $lockedScript -Algorithm SHA256).Hash -cne $expectedScannerHash) { throw 'Scanner changed before launch.' }; & $scriptPath @options } finally { $lockedScript.Dispose() } } finally { if (Test-Path -LiteralPath $scriptPath) { Remove-Item -LiteralPath $scriptPath } }"
exit /b %ERRORLEVEL%
