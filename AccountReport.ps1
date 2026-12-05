# Report local Minecraft Java launch names and check current registrations.
[CmdletBinding()]
param(
    [string]$MinecraftDirectory = (Join-Path $env:APPDATA '.minecraft'),
    [switch]$Offline,
    [string]$DownloadsDirectory
)

$ErrorActionPreference = 'Stop'
if (-not $DownloadsDirectory) {
    $folders = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $DownloadsDirectory = $folders.'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($DownloadsDirectory) {
        $DownloadsDirectory = [Environment]::ExpandEnvironmentVariables($DownloadsDirectory)
    } else {
        $DownloadsDirectory = Join-Path $env:USERPROFILE 'Downloads'
    }
}

$minecraft = @{}
$issues = [System.Collections.Generic.List[string]]::new()
$logDirectories = @(
    Join-Path $MinecraftDirectory 'logs'
    if (-not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
        foreach ($root in @(
            (Join-Path $env:USERPROFILE '.lunarclient\profiles'),
            (Join-Path $env:USERPROFILE 'curseforge\minecraft\Instances')
        )) {
            if (Test-Path -LiteralPath $root -PathType Container) {
                Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
                    ForEach-Object { Join-Path $_.FullName 'logs' }
            }
        }
    }
)
foreach ($logs in ($logDirectories | Select-Object -Unique)) {
    try {
        if (Test-Path -LiteralPath $logs -PathType Container) {
            $gameLogs = Get-ChildItem -LiteralPath $logs -File | Where-Object {
                $_.Name -eq 'latest.log' -or $_.Name -match '^\d{4}-\d{2}-\d{2}-\d+\.log\.gz$'
            }
            foreach ($log in $gameLogs) {
                $file = $null
                $stream = $null
                $reader = $null
                try {
                    $file = [IO.File]::Open($log.FullName, 'Open', 'Read', 'ReadWrite, Delete')
                    $stream = $file
                    if ($log.Extension -eq '.gz') {
                        $stream = [IO.Compression.GZipStream]::new($file, [IO.Compression.CompressionMode]::Decompress, $true)
                    }
                    $reader = [IO.StreamReader]::new($stream)
                    $linesRead = 0
                    while ($linesRead -lt 2000 -and $null -ne ($line = $reader.ReadLine())) {
                        $linesRead++
                        if ($line.Contains('/INFO]: Setting user: ') -and $line -cmatch '^\[(?:\d{4}-\d{2}-\d{2} )?\d{2}:\d{2}:\d{2}\] \[(?:main|Render thread|Client thread)/INFO\]: Setting user: ([A-Za-z0-9_]{1,16})\s*$') {
                            $ign = $Matches[1]
                            if (-not $minecraft.ContainsKey($ign)) {
                                $minecraft[$ign] = '{0}:{1}' -f $log.FullName, $linesRead
                            }
                            if ($log.Extension -eq '.gz') { break }
                        }
                    }
                } catch {
                    $issues.Add('A Minecraft log could not be read.')
                } finally {
                    if ($reader) { $reader.Dispose() }
                    if ($stream -and $stream -ne $file) { $stream.Dispose() }
                    if ($file) { $file.Dispose() }
                }
            }
        }
    } catch {
        $issues.Add('The Minecraft logs directory could not be read.')
    }
}

$current = [System.Collections.Generic.List[string]]::new()
$missing = [System.Collections.Generic.List[string]]::new()
$unverified = [System.Collections.Generic.List[string]]::new()
foreach ($ign in ($minecraft.Keys | Sort-Object)) {
    if ($Offline) {
        $unverified.Add($ign)
        continue
    }
    try {
        $response = Invoke-RestMethod -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 `
            -Uri "https://api.minecraftservices.com/minecraft/profile/lookup/name/$ign"
        if ($response.id -match '^[0-9a-f]{32}$' -and $response.name -ieq $ign) {
            $current.Add([string]$response.name)
        } else {
            $unverified.Add($ign)
        }
    } catch {
        $httpResponse = $_.Exception.Response
        if ($httpResponse -and [int]$httpResponse.StatusCode -eq 404) {
            $missing.Add($ign)
        } else {
            $unverified.Add($ign)
        }
    }
}

$report = @(
    'Rains Alt Checker'
    "Scan date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    ''
    'Current Minecraft Java IGNs'
    if ($current.Count) { $current.ToArray() } else { 'None verified.' }
    if ($missing.Count) {
        ''
        'Names from logs with no current profile'
        $missing.ToArray()
    }
    if ($unverified.Count) {
        ''
        'Names from logs without a completed check'
        $unverified.ToArray()
    }
    if (-not $minecraft.Count) {
        ''
        'No Minecraft launch names found in the available logs.'
    }
    if ($minecraft.Count) {
        ''
        'Evidence (one file and line per IGN)'
        foreach ($ign in ($minecraft.Keys | Sort-Object)) {
            "$ign`t$($minecraft[$ign])"
        }
    }
    if ($issues.Count) {
        ''
        'Read issues'
        $issues | Sort-Object -Unique
    }
)

[IO.Directory]::CreateDirectory($DownloadsDirectory) | Out-Null
$index = 1
while ($true) {
    $name = if ($index -eq 1) { 'Rains Alt Checker.log' } else { "Rains Alt Checker ($index).log" }
    $path = Join-Path $DownloadsDirectory $name
    try {
        $output = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
        break
    } catch [IO.IOException] {
        if (-not [IO.File]::Exists($path)) { throw }
        $index++
    }
}
$writer = [IO.StreamWriter]::new($output, [Text.UTF8Encoding]::new($false))
try {
    foreach ($line in $report) { $writer.WriteLine($line) }
} finally {
    $writer.Dispose()
}
(Get-Item -LiteralPath $path).IsReadOnly = $true
Write-Output "Saved read-only report to $path"
