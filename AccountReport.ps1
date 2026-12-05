# Report local Minecraft Java launch names and check current registrations.
[CmdletBinding()]
param(
    [string]$MinecraftDirectory = (Join-Path $env:APPDATA '.minecraft'),
    [switch]$Offline,
    [switch]$FullScan,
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
$foldersChecked = [System.Collections.Generic.List[string]]::new()
$drives = @()
$skippedFolders = 0
$logDirectories = @(
    Join-Path $MinecraftDirectory 'logs'
    if (-not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
        foreach ($root in @(
            (Join-Path $env:USERPROFILE '.lunarclient\profiles'),
            (Join-Path $env:USERPROFILE 'curseforge\minecraft\Instances'),
            (Join-Path $env:APPDATA 'ModrinthApp\profiles'),
            (Join-Path $env:APPDATA 'com.modrinth.theseus\profiles'),
            (Join-Path $env:APPDATA 'PrismLauncher\instances')
        )) {
            if (Test-Path -LiteralPath $root -PathType Container) {
                Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
                    ForEach-Object {
                        Join-Path $_.FullName 'logs'
                        if ((Split-Path -Leaf $root) -eq 'instances' -and (Split-Path -Leaf (Split-Path $root)) -eq 'PrismLauncher') {
                            Join-Path $_.FullName '.minecraft\logs'
                            Join-Path $_.FullName 'minecraft\logs'
                        }
                    }
            } else {
                $foldersChecked.Add("Not found: $root")
            }
        }
    }
    if ($FullScan) {
        $drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady })
        $pending = [System.Collections.Generic.Stack[string]]::new()
        foreach ($drive in $drives) { $pending.Push($drive.RootDirectory.FullName) }
        while ($pending.Count) {
            $directory = $pending.Pop()
            try {
                foreach ($child in [IO.DirectoryInfo]::new($directory).EnumerateDirectories()) {
                    if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                        $skippedFolders++
                        continue
                    }
                    if ($child.Name -ieq 'logs' -and (
                        $child.Parent.Name -ieq '.minecraft' -or
                        [IO.File]::Exists([IO.Path]::Combine($directory, 'options.txt')) -or
                        [IO.Directory]::Exists([IO.Path]::Combine($directory, 'saves')) -or
                        [IO.Directory]::Exists([IO.Path]::Combine($directory, 'resourcepacks'))
                    )) {
                        $child.FullName
                        continue
                    }
                    $pending.Push($child.FullName)
                }
            } catch {
                $skippedFolders++
            }
        }
    }
)
foreach ($logs in ($logDirectories | Select-Object -Unique)) {
    try {
        if (Test-Path -LiteralPath $logs -PathType Container) {
            $gameLogs = @(Get-ChildItem -LiteralPath $logs -File | Where-Object {
                $_.Name -eq 'latest.log' -or $_.Name -match '^\d{4}-\d{2}-\d{2}-\d+\.log\.gz$'
            })
            $readCount = 0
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
                        if ($line.Contains(']: Setting user: ') -and $line -cmatch '^\[(?:(?:\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?\d{2}:\d{2}:\d{2}(?:\.\d{1,3})?\] \[(?:main|Render thread|Client thread)/INFO\](?::| \[[^\]\r\n]{1,120}\]:) Setting user: ([A-Za-z0-9_]{1,16})[ \t]*$') {
                            $ign = $Matches[1]
                            if (-not $minecraft.ContainsKey($ign)) {
                                $minecraft[$ign] = [pscustomobject]@{ File = $log.FullName; Line = $linesRead; Text = $line }
                            }
                            if ($log.Extension -eq '.gz') { break }
                        }
                    }
                    $readCount++
                } catch {
                    $issues.Add('A Minecraft log could not be read.')
                } finally {
                    if ($reader) { $reader.Dispose() }
                    if ($stream -and $stream -ne $file) { $stream.Dispose() }
                    if ($file) { $file.Dispose() }
                }
            }
            $foldersChecked.Add("$logs ($readCount of $($gameLogs.Count) client logs read)")
        } elseif ($logs -eq (Join-Path $MinecraftDirectory 'logs')) {
            $foldersChecked.Add("Not found: $logs")
        }
    } catch {
        $foldersChecked.Add("Could not read: $logs")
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
    '================='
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
        '------------------------------------'
        foreach ($ign in ($minecraft.Keys | Sort-Object)) {
            $match = $minecraft[$ign]
            "$ign | line $($match.Line)"
            "  $($match.File)"
        }
        ''
        'Exact log lines'
        '---------------'
        foreach ($ign in ($minecraft.Keys | Sort-Object)) {
            "${ign}: $($minecraft[$ign].Text)"
        }
    }
    ''
    'Folders checked'
    '---------------'
    if ($FullScan) {
        "Fixed drives searched: $(($drives.Name) -join ', ')"
        "Unavailable folders or links skipped during discovery: $skippedFolders"
    }
    'Up to 2,000 startup lines per client log.'
    $foldersChecked.ToArray()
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
