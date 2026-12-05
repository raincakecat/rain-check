# Report local Minecraft Java launch names and check current registrations.
[CmdletBinding()]
param(
    [string]$MinecraftDirectory = (Join-Path $env:APPDATA '.minecraft'),
    [switch]$Offline,
    [switch]$FullScan,
    [switch]$OpenDownloads,
    [string]$DownloadsDirectory
)

$ErrorActionPreference = 'Stop'
$interactive = -not [Console]::IsOutputRedirected
$lastStatusWidth = 0
$lastStatusAt = [DateTime]::MinValue
function Show-ScanStatus([int]$Percent, [string]$Message, [switch]$Stage) {
    if (-not $interactive -and -not $Stage) { return }
    $now = [DateTime]::UtcNow
    if (-not $Stage -and ($now - $script:lastStatusAt).TotalMilliseconds -lt 180) { return }
    $script:lastStatusAt = $now
    $filled = [int][Math]::Floor($Percent / 5)
    $status = '[{0}{1}] {2,3}%  {3}' -f ('#' * $filled), ('.' * (20 - $filled)), $Percent, $Message
    if ($interactive) {
        $width = [Math]::Max(24, [Console]::WindowWidth - 1)
        if ($status.Length -gt $width) { $status = $status.Substring(0, $width) }
        Write-Host ("`r" + $status.PadRight([Math]::Min($width, [Math]::Max($script:lastStatusWidth, $status.Length)))) -NoNewline -ForegroundColor Cyan
        $script:lastStatusWidth = $status.Length
    } else {
        Write-Host $status -ForegroundColor Cyan
    }
}

Write-Host '  RAINS ALT CHECKER  |  MINECRAFT JAVA' -ForegroundColor Green
Show-ScanStatus 0 'Checking launcher folders' -Stage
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
$loggedUuids = @{}
$dateFormats = [string[]]@('yyyy-MM-dd', 'ddMMMyyyy')
$dateCulture = [Globalization.CultureInfo]::InvariantCulture
$issues = [System.Collections.Generic.List[string]]::new()
$systemDrives = @([IO.DriveInfo]::GetDrives())
$checkedDrives = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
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
            }
        }
    }
)
if ($FullScan) {
    $drives = @($systemDrives | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady })
    if (-not ('RainsAltChecker.DriveSearch' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

namespace RainsAltChecker {
    public sealed class DriveSearch {
        public readonly ConcurrentBag<string> Logs = new ConcurrentBag<string>();
        public readonly ConcurrentBag<string> Checked = new ConcurrentBag<string>();
        public readonly ConcurrentDictionary<string, byte> Active = new ConcurrentDictionary<string, byte>();
        public int Completed, Visited;

        public Task Start(string[] roots) {
            return Task.Factory.StartNew(() => Parallel.ForEach(roots,
                new ParallelOptions { MaxDegreeOfParallelism = 4 }, ScanDrive));
        }

        private void ScanDrive(string root) {
            Active.TryAdd(root, 0);
            try {
                var pending = new Stack<DirectoryInfo>();
                pending.Push(new DirectoryInfo(root));
                while (pending.Count != 0) {
                    var directory = pending.Pop();
                    Interlocked.Increment(ref Visited);
                    try {
                        foreach (var child in directory.EnumerateDirectories()) {
                            if ((child.Attributes & FileAttributes.ReparsePoint) != 0 ||
                                IsNamed(child, "Codex") || IsNamed(child, "Codex-Archive")) continue;
                            if (IsNamed(child, "logs") && IsGameFolder(directory)) {
                                Logs.Add(child.FullName);
                                continue;
                            }
                            pending.Push(child);
                        }
                        if (directory.FullName == root) Checked.Add(root);
                    } catch (IOException) {
                        // A directory may disappear or become unavailable while scanning.
                    } catch (UnauthorizedAccessException) {
                        // Keep scanning the directories that the current user can read.
                    }
                }
            } finally {
                byte ignored;
                Active.TryRemove(root, out ignored);
                Interlocked.Increment(ref Completed);
            }
        }

        private static bool IsNamed(DirectoryInfo path, string name) {
            return path.Name.Equals(name, StringComparison.OrdinalIgnoreCase);
        }

        private static bool IsGameFolder(DirectoryInfo path) {
            return IsNamed(path, ".minecraft") ||
                File.Exists(Path.Combine(path.FullName, "options.txt")) ||
                Directory.Exists(Path.Combine(path.FullName, "saves")) ||
                Directory.Exists(Path.Combine(path.FullName, "resourcepacks"));
        }
    }
}
'@
    }
    $scanner = [RainsAltChecker.DriveSearch]::new()
    Show-ScanStatus 2 "Checking $($drives.Count) fixed drives" -Stage
    $search = $scanner.Start([string[]]@($drives.Name))
    while (-not $search.IsCompleted) {
        $percent = 2 + [int][Math]::Floor(62 * $scanner.Completed / [Math]::Max(1, $drives.Count))
        $activeDrives = @($scanner.Active.Keys | Sort-Object) -join ' '
        Show-ScanStatus $percent "Checking $activeDrives | $($scanner.Visited) folders"
        Start-Sleep -Milliseconds 250
    }
    $null = $search.GetAwaiter().GetResult()
    $checkedDrives.UnionWith($scanner.Checked)
    $logDirectories += @($scanner.Logs)
}

$logDirectories = @($logDirectories | Sort-Object -Unique)
$folderIndex = 0
Show-ScanStatus 65 'Checking Minecraft client logs' -Stage
foreach ($logs in $logDirectories) {
    $folderIndex++
    try {
        if (Test-Path -LiteralPath $logs -PathType Container) {
            $gameLogs = @(Get-ChildItem -LiteralPath $logs -File | Where-Object {
                $_.Name -eq 'latest.log' -or $_.Name -match '^\d{4}-\d{2}-\d{2}-\d+\.log\.gz$'
            })
            $driveRoot = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($logs))
            if ($driveRoot -in $systemDrives.Name) { [void]$checkedDrives.Add($driveRoot) }
            $logIndex = 0
            foreach ($log in $gameLogs) {
                $logIndex++
                $fraction = ($folderIndex - 1 + $logIndex / $gameLogs.Count) / $logDirectories.Count
                Show-ScanStatus (65 + [int][Math]::Floor(24 * $fraction)) "Checking client logs | folder $folderIndex/$($logDirectories.Count)"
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
                    $forgeProfiles = @{}
                    $archiveDate = $null
                    if ($log.Name -match '^\d{4}-\d{2}-\d{2}') { $archiveDate = $Matches[0] }
                    while ($linesRead -lt 2000 -and $null -ne ($line = $reader.ReadLine())) {
                        $linesRead++
                        if ($line.Contains('/MODLAUNCHER]: Launching target ') -and $line -cmatch "^\[[^\]]+\] \[main/INFO\] \[cpw\.mods\.modlauncher\.LaunchServiceHandler/MODLAUNCHER\]: Launching target '(?:forgeclient|neoforgeclient|fmlclient)' with arguments \[") {
                            # Launch arguments may include credentials. Keep only the validated name and UUID.
                            $nameArg = [regex]::Match($line, '(?:\[|, )--username, ([A-Za-z0-9_]{1,16})(?:,|\])')
                            $uuidArg = [regex]::Match($line, '(?:\[|, )--uuid, ([a-fA-F0-9-]{32,36})(?:,|\])')
                            $uuid = [guid]::Empty
                            if ($nameArg.Success -and $uuidArg.Success -and [guid]::TryParse($uuidArg.Groups[1].Value, [ref]$uuid)) {
                                $id = $uuid.ToString('N')
                                if ($id[12] -eq '4') { $forgeProfiles[$nameArg.Groups[1].Value] = $id }
                            }
                        }
                        if ($line.Contains(']: Setting user: ') -and $line -cmatch '^\[(?:(?<date>\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?(?<time>\d{2}:\d{2}:\d{2})(?:\.\d{1,3})?\] \[(?:main|Render thread|Client thread)/INFO\](?::| \[[^\]\r\n]{1,120}\]:) Setting user: (?<ign>[A-Za-z0-9_]{1,16})[ \t]*$') {
                            $ign = $Matches['ign']
                            $time = $Matches['time']
                            $launchDate = [datetime]::MinValue
                            $dateSource = 'log timestamp'
                            if (-not [datetime]::TryParseExact([string]$Matches['date'], $dateFormats, $dateCulture, 'None', [ref]$launchDate)) {
                                if ($archiveDate -and [datetime]::TryParseExact($archiveDate, 'yyyy-MM-dd', $dateCulture, 'None', [ref]$launchDate)) {
                                    $dateSource = 'archive date'
                                } else {
                                    $launchDate = $log.LastWriteTime.Date
                                    $dateSource = 'estimated from file date'
                                }
                            }
                            $seenAt = $launchDate.Add([timespan]::ParseExact($time, 'hh\:mm\:ss', $dateCulture))
                            if (-not $minecraft.ContainsKey($ign) -or $seenAt -gt $minecraft[$ign].SeenAt) {
                                $minecraft[$ign] = [pscustomobject]@{ File = $log.FullName; Line = $linesRead; Text = $line; SeenAt = $seenAt; DateSource = $dateSource }
                            }
                            if ($forgeProfiles.ContainsKey($ign)) {
                                if (-not $loggedUuids.ContainsKey($ign)) { $loggedUuids[$ign] = [System.Collections.Generic.HashSet[string]]::new() }
                                [void]$loggedUuids[$ign].Add($forgeProfiles[$ign])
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
        $issues.Add('A Minecraft log folder could not be read.')
    }
}

$current = [System.Collections.Generic.List[string]]::new()
$profileIds = @{}
$namesByUuid = @{}
$missing = [System.Collections.Generic.List[string]]::new()
$unverified = [System.Collections.Generic.List[string]]::new()
$nameIndex = 0
Show-ScanStatus 90 'Checking Minecraft profile registrations' -Stage
foreach ($ign in ($minecraft.Keys | Sort-Object)) {
    $nameIndex++
    Show-ScanStatus (90 + [int][Math]::Floor(8 * $nameIndex / $minecraft.Count)) "Checking profile $nameIndex/$($minecraft.Count)"
    if ($Offline) {
        $unverified.Add($ign)
        continue
    }
    try {
        $response = Invoke-RestMethod -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 `
            -Uri "https://api.minecraftservices.com/minecraft/profile/lookup/name/$ign"
        if ($response.id -match '^[0-9a-f]{32}$' -and $response.name -ieq $ign) {
            $current.Add([string]$response.name)
            $profileIds[$response.name] = $response.id
            $namesByUuid[$response.id] = $response.name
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

$renames = @{}
foreach ($oldName in $missing) {
    if ($loggedUuids.ContainsKey($oldName) -and $loggedUuids[$oldName].Count -eq 1) {
        $id = @($loggedUuids[$oldName])[0]
        if ($namesByUuid.ContainsKey($id)) {
            $renames[$oldName] = [pscustomobject]@{ Name = $namesByUuid[$id]; Source = 'UUID match' }
        }
    }
}
$renamePath = Join-Path $env:LOCALAPPDATA 'Rains Alt Checker\renames.json'
try {
    if (Test-Path -LiteralPath $renamePath -PathType Leaf) {
        $entries = Get-Content -LiteralPath $renamePath -Raw | ConvertFrom-Json
        foreach ($entry in $entries.PSObject.Properties) {
            $target = $current | Where-Object { $_ -ieq [string]$entry.Value } | Select-Object -First 1
            if ($entry.Name -in $missing -and $target -and -not $loggedUuids.ContainsKey($entry.Name)) {
                $renames[$entry.Name] = [pscustomobject]@{ Name = $target; Source = 'local rename mapping' }
            }
        }
    }
} catch {
    $issues.Add('Local rename mappings could not be read.')
}
$ignored = $missing.Count - $renames.Count
$evidenceNames = @((@($current.ToArray()) + @($renames.Keys) + @($unverified.ToArray())) | Sort-Object -Unique)
$checked = @($checkedDrives | Sort-Object)
$unchecked = @($systemDrives.Name | Where-Object { -not $checkedDrives.Contains($_) } | Sort-Object)

$report = @(
    'Rains Alt Checker'
    '================='
    "Scan date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    ''
    'Current Minecraft Java IGNs'
    if ($current.Count) {
        foreach ($ign in $current) {
            $aliases = @($renames.Keys | Where-Object { $renames[$_].Name -ieq $ign } | Sort-Object)
            $latest = @((@($ign) + $aliases) | ForEach-Object { $minecraft[$_] } | Sort-Object SeenAt -Descending)[0]
            "$ign | UUID: $($profileIds[$ign]) | Last launch seen: $($latest.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($latest.DateSource))"
            foreach ($name in $aliases) {
                $alias = $minecraft[$name]
                "  Former IGN: $name ($($renames[$name].Source)) | Last seen under this name: $($alias.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($alias.DateSource))"
            }
        }
    } else {
        'None verified.'
    }
    if ($ignored) {
        "Excluded $ignored log names that have no current Minecraft profile or confirmed rename."
    }
    if ($unverified.Count) {
        ''
        'Names from logs without a completed check'
        foreach ($ign in $unverified) {
            $hit = $minecraft[$ign]
            "$ign | Last launch seen: $($hit.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($hit.DateSource))"
        }
    }
    if (-not $minecraft.Count) {
        ''
        'No Minecraft launch names found in the available logs.'
    }
    if ($evidenceNames.Count) {
        ''
        'Evidence (one file and line per IGN)'
        '------------------------------------'
        foreach ($ign in $evidenceNames) {
            $match = $minecraft[$ign]
            "$ign | line $($match.Line)"
            "  $($match.File)"
        }
        ''
        'Exact log lines'
        '---------------'
        foreach ($ign in $evidenceNames) {
            "${ign}: $($minecraft[$ign].Text)"
        }
    }
    ''
    'Drive coverage'
    '---------------'
    'Drives checked: ' + $(if ($checked.Count) { $checked -join ', ' } else { 'None' })
    'Drives not checked: ' + $(if ($unchecked.Count) { $unchecked -join ', ' } else { 'None' })
    if ($issues.Count) {
        ''
        'Read issues'
        $issues | Sort-Object -Unique
    }
)

Show-ScanStatus 99 'Saving the read-only report' -Stage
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
Show-ScanStatus 100 'Complete' -Stage
if ($interactive) { Write-Host '' }
Write-Output "Saved read-only report to $path"
if ($OpenDownloads) {
    try {
        $explorer = Join-Path $env:WINDIR 'explorer.exe'
        Start-Process -FilePath $explorer -ArgumentList ('/select,"{0}"' -f $path)
    } catch {
        Write-Warning 'The report was saved, but File Explorer could not be opened.'
    }
}
