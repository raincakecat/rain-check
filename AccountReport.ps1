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
$elapsed = [Diagnostics.Stopwatch]::StartNew()
$interactive = -not [Console]::IsOutputRedirected
$lastStatusWidth = 0
$lastStatusAt = [DateTime]::MinValue
function Show-ScanStatus([int]$Percent, [string]$Message, [switch]$Stage) {
    if (-not $interactive -and -not $Stage) { return }
    $now = [DateTime]::UtcNow
    if (-not $Stage -and ($now - $script:lastStatusAt).TotalMilliseconds -lt 180) { return }
    $script:lastStatusAt = $now
    $filled = [int][Math]::Floor($Percent / 5)
    $status = '  {0,3}%  [{1}{2}]  {3}  {4}' -f $Percent, ('=' * $filled), ('.' * (20 - $filled)), $elapsed.Elapsed.ToString('hh\:mm\:ss'), $Message
    $color = if ($Percent -eq 100) { 'Green' } else { 'Cyan' }
    if ($interactive) {
        $width = [Math]::Max(24, [Console]::WindowWidth - 1)
        if ($status.Length -gt $width) { $status = $status.Substring(0, $width) }
        Write-Host ("`r" + $status.PadRight([Math]::Min($width, [Math]::Max($script:lastStatusWidth, $status.Length)))) -NoNewline -ForegroundColor $color
        $script:lastStatusWidth = $status.Length
    } else {
        Write-Host $status -ForegroundColor $color
    }
}

Write-Host ''
Write-Host '  RAINS ALT CHECKER' -ForegroundColor Green
$scope = if ($FullScan) { 'FULL DRIVE SCAN' } else { 'LAUNCHER FOLDERS' }
$profileMode = if ($Offline) { 'OFFLINE' } else { 'PROFILE VERIFICATION' }
Write-Host "  MINECRAFT JAVA  /  $scope  /  $profileMode" -ForegroundColor DarkCyan
Write-Host '  ------------------------------------------------' -ForegroundColor DarkCyan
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
$identityRecords = @{}
$launchRecords = @{}
$offlineLaunches = @{}
$dateFormats = [string[]]@('yyyy-MM-dd', 'ddMMMyyyy')
$dateCulture = [Globalization.CultureInfo]::InvariantCulture
$issues = [System.Collections.Generic.List[string]]::new()
$systemDrives = @([IO.DriveInfo]::GetDrives())
$checkedDrives = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$prismRoot = Join-Path $env:APPDATA 'PrismLauncher'
$prismInstances = Join-Path $prismRoot 'instances'
$modrinthRoots = @((Join-Path $env:APPDATA 'ModrinthApp'), (Join-Path $env:APPDATA 'com.modrinth.theseus'))
$instanceRoots = [System.Collections.Generic.List[string]]::new()

function Add-IdentityRecord([string]$Name, [string]$Id, [string]$File, [int]$Line, [string]$Kind) {
    if (-not $identityRecords.ContainsKey($Name)) { $identityRecords[$Name] = @{} }
    $key = "$Kind|$Id"
    if (-not $identityRecords[$Name].ContainsKey($key)) {
        $identityRecords[$Name][$key] = [pscustomobject]@{ Id = $Id; File = $File; Line = $Line; Kind = $Kind }
    }
}

function Resolve-ConfiguredDirectory([string]$Path) {
    if ($Path -notmatch '^[A-Za-z]:[\\/]') { return }
    $absolute = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($absolute)
    if ($systemDrives | Where-Object { $_.Name -eq $root -and $_.DriveType -in 'Fixed', 'Removable' -and $_.IsReady }) {
        $absolute
    }
}

if (-not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
    $prismConfig = Join-Path $prismRoot 'prismlauncher.cfg'
    try {
        if (Test-Path -LiteralPath $prismConfig -PathType Leaf) {
            $entry = Select-String -LiteralPath $prismConfig -Pattern '^InstanceDir=(.+)$' | Select-Object -First 1
            if ($entry) {
                $path = $entry.Matches[0].Groups[1].Value.Trim().Trim('"')
                if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $prismRoot $path }
                $configured = Resolve-ConfiguredDirectory $path
                if ($configured) { $prismInstances = $configured }
                else { $issues.Add('The configured Prism instance directory was not on an available local drive.') }
            }
        }
    } catch { $issues.Add('Prism instance settings could not be read.') }

    if (@($modrinthRoots | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'app.db') -PathType Leaf }).Count) {
        try {
            if (-not ('RainsAltChecker.ModrinthSettings' -as [type])) {
                Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace RainsAltChecker {
    public static class ModrinthSettings {
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_open_v2(byte[] name, out IntPtr db, int flags, IntPtr vfs);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_prepare_v2(IntPtr db, string sql, int size, out IntPtr stmt, IntPtr tail);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_step(IntPtr stmt);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern IntPtr sqlite3_column_text16(IntPtr stmt, int column);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_finalize(IntPtr stmt);
        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
        private static extern int sqlite3_close(IntPtr db);

        public static string[] Paths(string file) {
            return Read(file, "SELECT custom_dir FROM settings LIMIT 1", 1);
        }

        public static string[] Profiles(string file) {
            return Read(file, "SELECT username, uuid FROM minecraft_users LIMIT 512", 2);
        }

        private static string[] Read(string file, string query, int columns) {
            IntPtr db = IntPtr.Zero;
            IntPtr stmt = IntPtr.Zero;
            try {
                if (sqlite3_open_v2(Encoding.UTF8.GetBytes(file + "\0"), out db, 1, IntPtr.Zero) != 0 ||
                    sqlite3_prepare_v2(db, query, -1, out stmt, IntPtr.Zero) != 0)
                    throw new InvalidOperationException("Unsupported Modrinth database.");
                var values = new List<string>();
                int result;
                while ((result = sqlite3_step(stmt)) == 100) {
                    for (int i = 0; i < columns; i++)
                        values.Add(Marshal.PtrToStringUni(sqlite3_column_text16(stmt, i)));
                }
                if (result != 101) throw new InvalidOperationException("Could not read Modrinth metadata.");
                return values.ToArray();
            } finally {
                if (stmt != IntPtr.Zero) sqlite3_finalize(stmt);
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }
    }
}
'@
            }
            foreach ($root in $modrinthRoots) {
                $database = Join-Path $root 'app.db'
                if (-not (Test-Path -LiteralPath $database -PathType Leaf)) { continue }
                try {
                    foreach ($customDir in [RainsAltChecker.ModrinthSettings]::Paths($database)) {
                        if ($customDir) {
                            $configured = Resolve-ConfiguredDirectory $customDir
                            if ($configured) { $instanceRoots.Add((Join-Path $configured 'profiles')) }
                            else { $issues.Add('A configured Modrinth directory was not on an available local drive.') }
                        }
                    }
                } catch { $issues.Add('A Modrinth custom instance path could not be read.') }
                try {
                    $profiles = [RainsAltChecker.ModrinthSettings]::Profiles($database)
                    for ($index = 0; $index -lt $profiles.Length; $index += 2) {
                        $id = [guid]::Empty
                        if ($profiles[$index] -cmatch '^[A-Za-z0-9_]{1,16}$' -and [guid]::TryParse($profiles[$index + 1], [ref]$id) -and $id -ne [guid]::Empty) {
                            $kind = if ($id.ToString('N')[12] -eq '3') { 'Offline Modrinth profile' } else { 'Modrinth profile listed' }
                            Add-IdentityRecord $profiles[$index] $id.ToString('N') $database 0 $kind
                        }
                    }
                } catch { $issues.Add('Modrinth profile metadata could not be read.') }
            }
        } catch { $issues.Add('Windows could not load the read-only Modrinth metadata reader.') }
    }
}

$logDirectories = @(
    Join-Path $MinecraftDirectory 'logs'
    if (-not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
        foreach ($profileFile in @('launcher_profiles.json', 'launcher_profiles_microsoft_store.json')) {
            $path = Join-Path $MinecraftDirectory $profileFile
            try {
                if (Test-Path -LiteralPath $path -PathType Leaf) {
                    $profiles = (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).profiles
                    foreach ($profile in $profiles.PSObject.Properties) {
                        $gameDir = [string]$profile.Value.gameDir
                        if ($gameDir) {
                            $configured = Resolve-ConfiguredDirectory $gameDir
                            if ($configured) { Join-Path $configured 'logs' }
                            else { $issues.Add('A configured Minecraft Launcher game directory was not on an available local drive.') }
                        }
                    }
                }
            } catch { $issues.Add('A Minecraft Launcher game directory could not be read.') }
        }
        foreach ($root in (@(
            (Join-Path $env:USERPROFILE '.lunarclient\profiles'),
            (Join-Path $env:USERPROFILE 'curseforge\minecraft\Instances'),
            (Join-Path $env:APPDATA 'ModrinthApp\profiles'),
            (Join-Path $env:APPDATA 'com.modrinth.theseus\profiles'),
            $prismInstances
        ) + $instanceRoots.ToArray() | Sort-Object -Unique)) {
            if (Test-Path -LiteralPath $root -PathType Container) {
                Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
                    ForEach-Object {
                        Join-Path $_.FullName 'logs'
                        if ($root -ieq $prismInstances) {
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
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace RainsAltChecker {
    public sealed class DriveSearch {
        private const int BasicFileInfo = 1;
        private const int MatchNames = 0;
        private const int LargeFetch = 2;
        private const int NoMoreFiles = 18;
        private const int FileNotFound = 2;
        private const int NotSupported = 50;
        private const int InvalidParameter = 87;
        private static readonly IntPtr InvalidHandle = new IntPtr(-1);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct FindData {
            public FileAttributes Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Modified;
            public uint SizeHigh, SizeLow, Reserved0, Reserved1;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string AlternateName;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr FindFirstFileEx(string pattern, int info, out FindData data,
            int search, IntPtr filter, int flags);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool FindNextFile(IntPtr handle, out FindData data);
        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool FindClose(IntPtr handle);

        public readonly ConcurrentBag<string> Logs = new ConcurrentBag<string>();
        public readonly ConcurrentBag<string> Checked = new ConcurrentBag<string>();
        public readonly ConcurrentDictionary<string, byte> Active = new ConcurrentDictionary<string, byte>();
        public int Completed, Visited;

        public Task Start(string[] roots) {
            return Task.Factory.StartNew(() => Parallel.ForEach(roots,
                new ParallelOptions { MaxDegreeOfParallelism = Math.Min(6, Math.Max(1, roots.Length)) }, ScanDrive));
        }

        private void ScanDrive(string root) {
            Active.TryAdd(root, 0);
            try {
                var pending = new Stack<string>();
                pending.Push(root);
                while (pending.Count != 0) {
                    string directory = pending.Pop();
                    Interlocked.Increment(ref Visited);
                    if (QueueChildren(directory, pending) && directory == root) Checked.Add(root);
                }
            } finally {
                byte ignored;
                Active.TryRemove(root, out ignored);
                Interlocked.Increment(ref Completed);
            }
        }

        private bool QueueChildren(string directory, Stack<string> pending) {
            string prefix = directory.TrimEnd('\\') + "\\";
            string pattern = prefix + "*";
            if (pattern.Length >= 248) pattern = @"\\?\" + pattern;
            FindData data;
            IntPtr handle = FindFirstFileEx(pattern, BasicFileInfo, out data, MatchNames, IntPtr.Zero, LargeFetch);
            if (handle == InvalidHandle) {
                int error = Marshal.GetLastWin32Error();
                if (error != NotSupported && error != InvalidParameter) return error == FileNotFound || error == NoMoreFiles;
                handle = FindFirstFileEx(pattern, BasicFileInfo, out data, MatchNames, IntPtr.Zero, 0);
                if (handle == InvalidHandle) {
                    error = Marshal.GetLastWin32Error();
                    return error == FileNotFound || error == NoMoreFiles;
                }
            }
            try {
                do {
                    const FileAttributes mask = FileAttributes.Directory | FileAttributes.ReparsePoint;
                    string name = data.Name;
                    if ((data.Attributes & mask) != FileAttributes.Directory || name == "." || name == ".." ||
                        IsNamed(name, "Codex") || IsNamed(name, "Codex-Archive")) continue;
                    string child = prefix + name;
                    if (IsNamed(name, "logs") && IsGameFolder(directory)) Logs.Add(child);
                    else pending.Push(child);
                } while (FindNextFile(handle, out data));
                return Marshal.GetLastWin32Error() == NoMoreFiles;
            } finally {
                FindClose(handle);
            }
        }

        private static bool IsNamed(string value, string name) {
            return value.Equals(name, StringComparison.OrdinalIgnoreCase);
        }

        private static bool IsGameFolder(string path) {
            return IsNamed(Path.GetFileName(path), ".minecraft") ||
                File.Exists(Path.Combine(path, "options.txt")) ||
                Directory.Exists(Path.Combine(path, "saves")) ||
                Directory.Exists(Path.Combine(path, "resourcepacks"));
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
                                if ($id[12] -in '3', '4') { $forgeProfiles[$nameArg.Groups[1].Value] = [pscustomobject]@{ Id = $id; Line = $linesRead } }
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
                            $evidence = [pscustomobject]@{ File = $log.FullName; Line = $linesRead; Text = $line; SeenAt = $seenAt; DateSource = $dateSource }
                            $forge = $forgeProfiles[$ign]
                            if ($forge -and $forge.Id[12] -eq '3') {
                                if (-not $offlineLaunches.ContainsKey($ign) -or $seenAt -gt $offlineLaunches[$ign].SeenAt) { $offlineLaunches[$ign] = $evidence }
                                Add-IdentityRecord $ign $forge.Id $log.FullName $forge.Line 'Offline Forge launch'
                                if ($log.Extension -eq '.gz') { break }
                                continue
                            }
                            if (-not $launchRecords.ContainsKey($ign)) { $launchRecords[$ign] = [System.Collections.Generic.HashSet[long]]::new() }
                            [void]$launchRecords[$ign].Add($seenAt.Ticks)
                            if (-not $minecraft.ContainsKey($ign) -or $seenAt -gt $minecraft[$ign].SeenAt) {
                                $minecraft[$ign] = $evidence
                            }
                            if ($forge) {
                                Add-IdentityRecord $ign $forge.Id $log.FullName $forge.Line 'Forge launch UUID'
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
$conflicts = @{}
$knownIds = @{}
$candidateNames = @((@($minecraft.Keys) + @($identityRecords.Keys)) | Sort-Object -Unique)
$nameIndex = 0
Show-ScanStatus 90 'Checking Minecraft profiles' -Stage
foreach ($ign in $candidateNames) {
    $nameIndex++
    Show-ScanStatus (90 + [int][Math]::Floor(7 * $nameIndex / $candidateNames.Count)) "Checking profile $nameIndex/$($candidateNames.Count)"
    $records = if ($identityRecords.ContainsKey($ign)) { $identityRecords[$ign].Values }
    $knownIds[$ign] = @($records | Where-Object { $_ -and $_.Kind -notlike 'Offline *' } | ForEach-Object Id | Sort-Object -Unique)
    if ($knownIds[$ign].Count -gt 1) {
        $conflicts[$ign] = $knownIds[$ign]
        continue
    }
    if (-not $minecraft.ContainsKey($ign) -and -not $knownIds[$ign].Count) { continue }
    if ($Offline) {
        $unverified.Add($ign)
        continue
    }
    try {
        $response = Invoke-RestMethod -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 `
            -Uri "https://api.minecraftservices.com/minecraft/profile/lookup/name/$ign"
        if ($response.id -match '^[0-9a-f]{32}$' -and $response.name -ieq $ign) {
            if ($knownIds[$ign].Count -eq 1 -and $knownIds[$ign][0] -ine $response.id) {
                $conflicts[$ign] = @($knownIds[$ign][0], "$($response.id) (current Minecraft profile)")
                continue
            }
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
$reverseLookups = @{}
Show-ScanStatus 98 'Resolving UUIDs and renames' -Stage
foreach ($oldName in $missing) {
    if ($knownIds[$oldName].Count -eq 1) {
        $id = $knownIds[$oldName][0]
        if (-not $namesByUuid.ContainsKey($id) -and -not $reverseLookups.ContainsKey($id)) {
            $reverseLookups[$id] = $true
            try {
                $profile = Invoke-RestMethod -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 `
                    -Uri "https://sessionserver.mojang.com/session/minecraft/profile/$id"
                if ($profile.id -ieq $id -and $profile.name -cmatch '^[A-Za-z0-9_]{1,16}$' -and
                    -not $conflicts.ContainsKey($profile.name) -and
                    (-not $knownIds[$profile.name].Count -or $id -in $knownIds[$profile.name]) -and
                    (-not $profileIds.ContainsKey($profile.name) -or $profileIds[$profile.name] -ieq $id)) {
                    $namesByUuid[$id] = $profile.name
                    if (-not $profileIds.ContainsKey($profile.name)) {
                        $profileIds[$profile.name] = $id
                        $current.Add([string]$profile.name)
                        [void]$unverified.Remove([string]$profile.name)
                    }
                }
            } catch {
                $issues.Add('A historical UUID could not be resolved.')
            }
        }
        if ($namesByUuid.ContainsKey($id)) {
            $renames[$oldName] = [pscustomobject]@{ Name = $namesByUuid[$id]; Source = 'UUID match' }
        } else {
            $unverified.Add($oldName)
        }
    }
}
$renamePath = Join-Path $env:LOCALAPPDATA 'Rains Alt Checker\renames.json'
try {
    if (Test-Path -LiteralPath $renamePath -PathType Leaf) {
        $entries = Get-Content -LiteralPath $renamePath -Raw | ConvertFrom-Json
        foreach ($entry in $entries.PSObject.Properties) {
            $target = $current | Where-Object { $_ -ieq [string]$entry.Value } | Select-Object -First 1
            if ($entry.Name -in $missing -and $target -and -not $knownIds[$entry.Name].Count) {
                $renames[$entry.Name] = [pscustomobject]@{ Name = $target; Source = 'local rename mapping' }
            }
        }
    }
} catch {
    $issues.Add('Local rename mappings could not be read.')
}
$ignored = @($missing | Where-Object { -not $renames.ContainsKey($_) -and $_ -notin $unverified }).Count
$evidenceNames = @((@($current.ToArray()) + @($renames.Keys) + @($unverified.ToArray()) + @($conflicts.Keys)) |
    Where-Object { $minecraft.ContainsKey($_) -or $identityRecords.ContainsKey($_) } | Sort-Object -Unique)
$checked = @($checkedDrives | Sort-Object)
$unchecked = @($systemDrives.Name | Where-Object { -not $checkedDrives.Contains($_) } | Sort-Object)

$report = @(
    'Rains Alt Checker'
    '================='
    "Scan date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    ''
    'Current Minecraft Java IGNs'
    if ($current.Count) {
        foreach ($ign in ($current | Sort-Object)) {
            $aliases = @($renames.Keys | Where-Object { $renames[$_].Name -ieq $ign } | Sort-Object)
            $latest = (@($ign) + $aliases) | Where-Object { $minecraft.ContainsKey($_) } |
                ForEach-Object { $minecraft[$_] } | Sort-Object SeenAt -Descending | Select-Object -First 1
            $lastSeen = if ($latest) { "Last launch seen: $($latest.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($latest.DateSource))" } else { 'Launcher profile listed. No launch observed.' }
            "$ign | UUID: $($profileIds[$ign]) | $lastSeen"
            foreach ($name in $aliases) {
                $alias = $minecraft[$name]
                $oldSeen = if ($alias) { "Last seen under this name: $($alias.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($alias.DateSource))" } else { 'Launcher profile listed. No launch observed.' }
                "  Former IGN: $name ($($renames[$name].Source)) | $oldSeen"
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
            if ($hit) { "$ign | Last launch seen: $($hit.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($hit.DateSource))" }
            else { "$ign | Launcher profile listed. No launch observed." }
        }
    }
    if ($conflicts.Count) {
        ''
        'Conflicting UUID evidence (accounts left unmerged)'
        foreach ($ign in ($conflicts.Keys | Sort-Object)) { "$ign | $($conflicts[$ign] -join ' vs ')" }
    }
    $offlineNames = @($identityRecords.Keys | Where-Object { $identityRecords[$_].Values.Kind -like 'Offline *' } | Sort-Object)
    if ($offlineNames.Count) {
        ''
        'Offline profiles and launches'
        foreach ($ign in $offlineNames) {
            $hit = $offlineLaunches[$ign]
            if ($hit) { "$ign | Offline launch at $($hit.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) | $($hit.File):$($hit.Line)" }
            foreach ($record in $identityRecords[$ign].Values | Where-Object Kind -eq 'Offline Modrinth profile') {
                "$ign | Offline Modrinth profile | $($record.File)"
            }
        }
    }
    if (-not $minecraft.Count -and -not $identityRecords.Count) {
        ''
        'No Minecraft launch names found in the available logs.'
    }
    if ($evidenceNames.Count) {
        ''
        'Evidence by IGN'
        '---------------'
        foreach ($ign in $evidenceNames) {
            $match = $minecraft[$ign]
            $count = if ($launchRecords.ContainsKey($ign)) { $launchRecords[$ign].Count } else { 0 }
            "$ign | Distinct launch times: $count"
            if ($match) {
                "  Latest launch: $($match.SeenAt.ToString('yyyy-MM-dd HH:mm:ss')) ($($match.DateSource))"
                "  Source: $($match.File):$($match.Line)"
            }
            foreach ($record in $identityRecords[$ign].Values | Where-Object Kind -notlike 'Offline *' | Sort-Object Kind, Id) {
                $location = $record.File
                if ($record.Line) { $location += ":$($record.Line)" }
                "  $($record.Kind) | $($record.Id) | $location"
            }
        }
        ''
        'Exact log lines'
        '---------------'
        foreach ($ign in $evidenceNames) {
            if ($minecraft.ContainsKey($ign)) { "${ign}: $($minecraft[$ign].Text)" }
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
$reportBytes = [IO.File]::OpenRead($path)
$sha256 = [Security.Cryptography.SHA256]::Create()
try {
    $fingerprint = [BitConverter]::ToString($sha256.ComputeHash($reportBytes)).Replace('-', '')
} finally {
    $sha256.Dispose()
    $reportBytes.Dispose()
}
Show-ScanStatus 100 'Complete' -Stage
if ($interactive) { Write-Host '' }
Write-Host '  ------------------------------------------------' -ForegroundColor DarkCyan
$resultSummary = if ($Offline) { "$($candidateNames.Count) names found  /  offline scan" }
    else { "$($current.Count) verified  /  $($unverified.Count + $conflicts.Count) need review" }
Write-Host ('  {0}  /  {1:0.0}s elapsed' -f $resultSummary, $elapsed.Elapsed.TotalSeconds) -ForegroundColor Green
Write-Output "Saved read-only report to $path"
Write-Output "SHA-256: $fingerprint"
if ($OpenDownloads) {
    try {
        $explorer = Join-Path $env:WINDIR 'explorer.exe'
        Start-Process -FilePath $explorer -ArgumentList ('/select,"{0}"' -f $path)
    } catch {
        Write-Warning 'The report was saved, but File Explorer could not be opened.'
    }
}
