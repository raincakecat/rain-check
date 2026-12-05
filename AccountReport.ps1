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

$minecraft = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$discord = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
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
                            [void]$minecraft.Add($Matches[1])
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

try {
    foreach ($exportDirectory in (@($DiscordExportDirectory, (Join-Path $DownloadsDirectory 'discord-exports')) | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $exportDirectory -PathType Container)) { continue }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        foreach ($zip in Get-ChildItem -LiteralPath $exportDirectory -Filter '*.zip' -File) {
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
                [void]$discord.Add($id)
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
    'Minecraft IGNs'
    if ($minecraft.Count) {
        $minecraft | Sort-Object
    } else {
        'No Minecraft launch names found in the available logs.'
    }
    ''
    'Discord IDs'
    if ($discord.Count) {
        $discord | Sort-Object
    } else {
        'Unavailable. No Discord account export found.'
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
