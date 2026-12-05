# Report local Minecraft Java launch names and IDs from supplied Discord exports.
[CmdletBinding()]
param(
    [string]$MinecraftDirectory = (Join-Path $env:APPDATA '.minecraft'),
    [string]$DiscordExportDirectory = (Join-Path $PSScriptRoot 'discord-exports'),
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
$discord = @{}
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
$readLogCount = 0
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
                                $minecraft[$ign] = [System.Collections.Generic.List[string]]::new()
                            }
                            if (-not $minecraft[$ign].Contains($log.Name)) {
                                $minecraft[$ign].Add($log.Name)
                            }
                            if ($log.Extension -eq '.gz') { break }
                        }
                    }
                    $readLogCount++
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

try {
    if (Test-Path -LiteralPath $DiscordExportDirectory -PathType Container) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        foreach ($zip in Get-ChildItem -LiteralPath $DiscordExportDirectory -Filter '*.zip' -File) {
            $archive = $null
            try {
                $archive = [IO.Compression.ZipFile]::OpenRead($zip.FullName)
                $entries = @($archive.Entries | Where-Object { $_.FullName -match '^(?:[^/]+/)?account/user\.json$' })
                if ($entries.Count -ne 1) {
                    $issues.Add('A Discord export did not contain exactly one supported account record.')
                    continue
                }
                $reader = [IO.StreamReader]::new($entries[0].Open())
                try {
                    $account = $reader.ReadToEnd() | ConvertFrom-Json
                } finally {
                    $reader.Dispose()
                }
                $id = [string]$account.id
                if ($id -cnotmatch '^[0-9]{17,20}$') {
                    $issues.Add('A Discord export did not contain a valid user ID.')
                    continue
                }
                $username = [string]$account.username
                if ($username -cnotmatch '^[\p{L}\p{N}_.-]{1,32}$') { $username = '(username unavailable)' }
                $discord[$id] = $username
            } catch {
                $issues.Add('A Discord export could not be read.')
            } finally {
                if ($archive) { $archive.Dispose() }
            }
        }
    }
} catch {
    $issues.Add('The Discord exports directory could not be read.')
}

$now = Get-Date
$report = @(
    'Local account report'
    $now.ToString('o')
    'Coverage depends on retained local records. Findings do not verify ownership or establish who used an account.'
    ''
    "Minecraft Java (first 2,000 lines of each of $readLogCount client logs)"
    if ($minecraft.Count) {
        foreach ($ign in ($minecraft.Keys | Sort-Object)) { "$ign`t$($minecraft[$ign] -join ', ')" }
    } else {
        'No Minecraft launch names found in the available logs.'
    }
    ''
    'Discord (supplied data exports)'
    if ($discord.Count) {
        foreach ($id in ($discord.Keys | Sort-Object)) { "$id`t$($discord[$id])" }
    } else {
        'Discord history unavailable. No usable account record was found in the configured discord-exports folder.'
    }
    if ($issues.Count) {
        ''
        'Read issues'
        $issues | Sort-Object -Unique
    }
)

[IO.Directory]::CreateDirectory($DownloadsDirectory) | Out-Null
$suffix = [Guid]::NewGuid().ToString('N').Substring(0, 8)
$path = Join-Path $DownloadsDirectory "Account-Report-$($now.ToString('yyyyMMdd-HHmmss'))-$suffix.log"
[IO.File]::WriteAllLines($path, [string[]]$report, [Text.UTF8Encoding]::new($false))
(Get-Item -LiteralPath $path).IsReadOnly = $true
Write-Output "Saved read-only report to $path"
