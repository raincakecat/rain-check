# Report local Minecraft Java account evidence and inspect mods and tools.
[CmdletBinding()]
param(
    [string]$MinecraftDirectory,
    [switch]$Offline,
    [switch]$NoModrinth,
    [switch]$NoMegabase,
    [string]$CurseForgeReferences,
    [switch]$FullScan,
    [switch]$Combined,
    [switch]$CheatScan,
    [string]$InspectJar,
    [string]$TraceArchive,
    [string]$InspectNativeFile,
    [string]$NativeStringsJson,
    [string]$NativeModuleHistory,
    [string]$NativeFlossTool,
    [ValidatePattern('^[a-fA-F0-9]{64}$')] [string]$NativeFlossSha256,
    [switch]$NoDecompile,
    [ValidateRange(1,4)] [int]$ArchiveWorkers = $(if ([Environment]::ProcessorCount -ge 8) { 4 } elseif ([Environment]::ProcessorCount -ge 4) { 2 } else { 1 }),
    [switch]$KeepReviewZip,
    [switch]$DetailedReport = $true,
    [ValidateRange(5,300)] [int]$LiveWatchSeconds,
    [switch]$WatchSyntheticInput,
    [string]$LiveBaseline,
    [switch]$RecordLiveBaseline,
    [string]$CheatCatalog,
    [string]$ReferencePack,
    [ValidateRange(1,720)] [int]$HistoryHours = 168,
    [ValidateRange(1,43200)] [int]$TestWindowMinutes = 120,
    [string]$MatchStartUtc,
    [string]$MatchEndUtc,
    [string]$FileHistoryCsv,
    [string]$StandaloneRules,
    [string]$JvmClassLog,
    [string]$JfrRecording,
    [switch]$NoBamPrompt,
    [switch]$NoPrefetchPrompt,
    [switch]$NoAdminPrompt,
    [switch]$ShowAllSkippedArchives,
    [switch]$ShowCoverageDetails,
    [switch]$ShowGenericReviewDetails,
    [ValidatePattern('^[a-f0-9]{40}$')] [string]$ScannerCommit,
    [ValidatePattern('^[a-fA-F0-9]{64}$')] [string]$ExpectedScannerSha256,
    [switch]$OpenDownloads,
    [string]$DownloadsDirectory,
    [ValidateCount(2,2)] [string[]]$CompareReports,
    [string]$RecheckReport,
    [ValidatePattern('^F[0-9]{3,}$')] [string]$FindingId,
    [string]$RecheckPath,
    [switch]$WriteReportManifest,
    [switch]$WriteTimelineCsv,
    [string]$VerifyReportManifest,
    [string]$AmcacheCsv,
    [string]$SrumCsv
)

$ErrorActionPreference = 'Stop'
if ($VerifyReportManifest) {
    if ($CompareReports -or $RecheckReport -or $FindingId -or $RecheckPath -or $WriteReportManifest -or $Combined -or $CheatScan -or $InspectJar -or $InspectNativeFile) {
        throw 'Use -VerifyReportManifest by itself.'
    }
    $manifestFile = Get-Item -LiteralPath $VerifyReportManifest
    if ($manifestFile.PSIsContainer -or ($manifestFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Expected a regular Rain Check manifest file.' }
    $inputStream = [IO.File]::Open($manifestFile.FullName,'Open','Read','Read')
    try {
        if ($inputStream.Length -gt 16KB) { throw 'The report manifest exceeds 16 KiB.' }
        $manifestReader = [IO.StreamReader]::new($inputStream)
        try { $manifest = ConvertFrom-Json -InputObject $manifestReader.ReadToEnd() }
        finally { $manifestReader.Dispose() }
    } finally { $inputStream.Dispose() }
    if ($manifest.Schema -cne 'rain-check-report-pair/1' -or @($manifest.Files).Count -ne 2) { throw 'Unsupported Rain Check report manifest.' }
    $reportedLog,$reportedHtml = $manifest.Files
    if ($reportedLog.Name -cnotmatch '^[A-Za-z0-9 ()-]{1,120}\.log$' -or
        $reportedHtml.Name -cne [IO.Path]::ChangeExtension($reportedLog.Name,'.html') -or
        $reportedLog.Sha256 -notmatch '^[a-f0-9]{64}$' -or $reportedHtml.Sha256 -notmatch '^[a-f0-9]{64}$') {
        throw 'The manifest must name one log and its matching HTML file.'
    }
    foreach ($entry in $manifest.Files) {
        $reportFile = Get-Item -LiteralPath (Join-Path $manifestFile.DirectoryName $entry.Name)
        if ($reportFile.PSIsContainer -or ($reportFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Expected a regular report file: $($entry.Name)"
        }
        $reportStream = [IO.File]::Open($reportFile.FullName,'Open','Read','Read')
        try {
            if ($reportStream.Length -gt 128MB) { throw "Report exceeds 128 MiB: $($entry.Name)" }
            $actualHash = (Get-FileHash -InputStream $reportStream -Algorithm SHA256).Hash
        } finally { $reportStream.Dispose() }
        if ($actualHash -ine $entry.Sha256) { throw "SHA-256 mismatch: $($entry.Name)" }
        "Verified SHA-256 | $($entry.Name) | $actualHash"
    }
    return
}
function Read-ReportFindings([string]$ReportPath) {
    $file = Get-Item -LiteralPath $ReportPath
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -gt 32MB) { throw "Expected a checker log up to 32 MiB: $ReportPath" }
    $reportText = [IO.File]::ReadAllText($file.FullName)
    if ($reportText -notmatch "(?m)^(?:Rain Check|Raincake's Checker)\r?$" -or
        $reportText -notmatch '(?m)^Findings that need review \(\d+\)\r?$') { throw "Expected a combined checker report: $ReportPath" }
    $findings = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $coverage = [Collections.Generic.List[string]]::new()
    $findingSection = $false
    $findingId = $null
    $paths = [Collections.Generic.List[string]]::new()
    foreach ($line in ($reportText -split '\r?\n')) {
        if ($line -match '^(?:Scan date:|Scanner commit:|Catalog SHA-256:|Drives (?:not )?checked:|Coverage:|Bundled archives:|Archive inspection incomplete for |Windows (?:BAM|Prefetch):|NTFS USN Journal:|USN journal range \||Platform coverage|Windows privileges:)') {
            $coverage.Add($line)
        }
        if ($line -match '^Findings that need review \(\d+\)$') { $findingSection = $true; continue }
        if (-not $findingSection) { continue }
        if ($line -match '^(?<id>F\d{3,}) \| ') {
            $findingId = $Matches.id
            $paths.Clear()
        } elseif ($findingId -and $line -match '^  (?<kind>Identical copy|Path): (?<path>.+)$') {
            $paths.Add($Matches.path)
            $findings[$Matches.path] = [pscustomobject]@{ Id=$findingId; Hash=$null; Primary=$Matches.kind -eq "Path" }
        } elseif ($findingId -and $line -match '^  Scan SHA-256: (?<hash>[0-9A-Fa-f]{64})$') {
            $hash = $Matches.hash.ToUpperInvariant()
            foreach ($path in $paths) { $findings[$path].Hash = $hash }
        } elseif ($line -and $line -notmatch '^(?:\s|---)') {
            $findingSection = $false
        }
    }
    [pscustomobject]@{ File=$file.FullName; Findings=$findings; Coverage=$coverage }
}

if ($CompareReports) {
    if ($RecheckReport -or $FindingId -or $RecheckPath) { throw 'Choose either report comparison or finding recheck.' }
    $before = Read-ReportFindings $CompareReports[0]
    $after = Read-ReportFindings $CompareReports[1]
    $afterByHash = @{}
    foreach ($path in $after.Findings.Keys) {
        $hash = $after.Findings[$path].Hash
        if (-not $hash) { continue }
        if (-not $afterByHash.ContainsKey($hash)) { $afterByHash[$hash] = [Collections.Generic.List[string]]::new() }
        $afterByHash[$hash].Add($path)
    }
    "Earlier report | $($before.File)"
    "Later report   | $($after.File)"
    ''
    'Finding changes'
    $changes = @(foreach ($path in ($before.Findings.Keys | Sort-Object)) {
        $old = $before.Findings[$path]
        if ($after.Findings.ContainsKey($path)) {
            $new = $after.Findings[$path]
            if ($old.Hash -and $new.Hash -and $old.Hash -ne $new.Hash) {
                "Bytes changed | $($old.Id) -> $($new.Id) | $path"
            } elseif (-not $old.Hash -or -not $new.Hash) {
                "Path in both reports, content unverified | $($old.Id) -> $($new.Id) | $path"
            }
        } elseif ($old.Hash -and $afterByHash.ContainsKey($old.Hash)) {
            foreach ($otherPath in ($afterByHash[$old.Hash] | Sort-Object)) {
                "Same hash at another reported path | $($old.Id) -> $($after.Findings[$otherPath].Id) | $path -> $otherPath"
            }
        } else {
            "Absent from later findings | $($old.Id) | $path"
        }
    }
    foreach ($path in ($after.Findings.Keys | Sort-Object)) {
        if (-not $before.Findings.ContainsKey($path)) { "New finding path | $($after.Findings[$path].Id) | $path" }
    })
    if ($changes.Count) { $changes } else { 'No path or hash changes in the listed findings.' }
    ''
    'Coverage and scan version changes'
    $earlierCoverage = @($before.Coverage -notlike 'USN journal range |*')
    $laterCoverage = @($after.Coverage -notlike 'USN journal range |*')
    $coverageChanges = @(Compare-Object -ReferenceObject $earlierCoverage -DifferenceObject $laterCoverage)
    if (-not $coverageChanges.Count) { 'No changes in the reported coverage and version fields.' }
    foreach ($change in $coverageChanges) {
        $label = if ($change.SideIndicator -eq '<=') { 'Earlier' } else { 'Later' }
        "$label | $($change.InputObject)"
    }
    $earlierJournals = @{}
    $journalLine = '^USN journal range \| (?<drive>[A-Z]:\\) \| ID (?<id>[0-9A-F]{16}) \| Volume (?<volume>[a-f0-9-]{36}) \| Retained (?<first>\d+) to (?<end>\d+)'
    foreach ($line in $before.Coverage) {
        if ($line -match $journalLine) {
            $earlierJournals[$Matches.volume] = @{ Id=$Matches.id; First=[long]$Matches.first }
        }
    }
    foreach ($line in $after.Coverage) {
        if ($line -match $journalLine -and $earlierJournals.ContainsKey($Matches.volume)) {
            $prior = $earlierJournals[$Matches.volume]
            if ($prior.Id -ne $Matches.id) {
                "Journal ID changed on the same identified volume ($($Matches.drive) in the later scan)."
            } elseif ([long]$Matches.first -gt $prior.First) {
                "The retained journal starts later on $($Matches.drive) (USN $($prior.First) to $($Matches.first))."
            }
        }
    }
    return
}
if ($FindingId -or $RecheckReport -or $RecheckPath) {
    if (-not ($FindingId -and $RecheckReport) -or $CompareReports -or $Combined -or $CheatScan -or
        $FullScan -or $InspectJar -or $InspectNativeFile -or $TraceArchive -or $LiveWatchSeconds) {
        throw 'Use -RecheckReport and -FindingId together. Optionally supply -RecheckPath.'
    }
    $priorReport = Read-ReportFindings $RecheckReport
    $original = $priorReport.Findings.Keys | Where-Object {
        $priorReport.Findings[$_].Id -eq $FindingId -and $priorReport.Findings[$_].Primary
    } | Select-Object -First 1
    if (-not $original) { throw "Finding $FindingId has no primary file path in the selected report." }
    $selected = if ($RecheckPath) { $RecheckPath } else { $original }
    $currentPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($selected)
    $extension = [IO.Path]::GetExtension($original)
    if ($extension -notin '.jar','.zip','.disabled','.dll','.exe') { $extension = [IO.Path]::GetExtension($currentPath) }
    if ($extension -notin '.jar','.zip','.disabled','.dll','.exe') { throw 'Select a JAR, ZIP, disabled mod, DLL or EXE.' }
    $isWindowsPath = $PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows
    if ($isWindowsPath -and $currentPath -notmatch '^[A-Za-z]:\\[^\x00-\x1f:|<>"?*]+$') { throw 'Select a local file path.' }
    if ($isWindowsPath -and [IO.DriveInfo]::new([IO.Path]::GetPathRoot($currentPath)).DriveType -notin 'Fixed','Removable') {
        throw 'Select a file on a local or removable drive.'
    }
    $previousFinding = @{ Id=$FindingId; Report=$priorReport.File; Path=$original; Hash=$priorReport.Findings[$original].Hash }
    $file = Get-Item -LiteralPath $currentPath -Force -ErrorAction SilentlyContinue
    if (-not $file) {
        "Recheck $FindingId | $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
        "Earlier report: $($previousFinding.Report)"
        "Earlier path: $original"
        if ($previousFinding.Hash) { "Earlier SHA-256: $($previousFinding.Hash)" }
        "Selected path missing or inaccessible: $currentPath"
        return
    }
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Select a regular file.' }
    for ($directory = $file.Directory; $directory; $directory = $directory.Parent) {
        if ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Select a file outside linked directories.' }
    }
    if ($extension -in '.jar','.zip','.disabled') { $InspectJar = $currentPath }
    else { $InspectNativeFile = $currentPath }
}

function Format-FindingRecheck($Earlier, [string]$Path, [string]$Hash) {
    if (-not $Earlier) { return }
    "Finding recheck $($Earlier.Id) | $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')"
    "Earlier report: $($Earlier.Report)"
    "Earlier path: $($Earlier.Path)"
    if ($Earlier.Hash) { "Earlier SHA-256: $($Earlier.Hash)" }
    if ($Hash) { "Recheck SHA-256: $Hash" }
    $comparison = if (-not $Hash -or -not $Earlier.Hash) { 'Content comparison unavailable; one or both hashes are missing.' }
        elseif ($Hash -ine $Earlier.Hash) { 'File contents differ from the earlier report.' }
        elseif ($Path -ne $Earlier.Path) { 'Identical bytes at the selected alternate path.' }
        else { 'Identical bytes at the earlier path.' }
    "Comparison: $comparison"
    'This recheck covers the selected file. Launch and runtime status were outside its scope.'
    ''
}

$windowsHost = $PSVersionTable.PSEdition -eq 'Desktop' -or $IsWindows
if ($LiveWatchSeconds -and (-not $windowsHost -or -not ($Combined -or $CheatScan) -or $InspectJar -or $InspectNativeFile)) {
    throw 'Use -LiveWatchSeconds with a combined or mods scan on Windows.'
}
if ($WatchSyntheticInput -and -not $LiveWatchSeconds) { throw 'Use -WatchSyntheticInput with -LiveWatchSeconds.' }
if (-not ($windowsHost -or $IsLinux -or $IsMacOS)) { throw 'The checker supports Windows, Linux, and macOS.' }
$tempDirectory = [IO.Path]::GetTempPath()
$dataHome = if ($windowsHost) { $env:APPDATA } elseif ($IsMacOS) { Join-Path $HOME 'Library/Application Support' }
    elseif ($env:XDG_DATA_HOME -and [IO.Path]::IsPathRooted($env:XDG_DATA_HOME)) { $env:XDG_DATA_HOME }
    else { Join-Path $HOME '.local/share' }
$configHome = if ($windowsHost) { $env:LOCALAPPDATA } elseif ($IsMacOS) { $dataHome }
    elseif ($env:XDG_CONFIG_HOME -and [IO.Path]::IsPathRooted($env:XDG_CONFIG_HOME)) { $env:XDG_CONFIG_HOME }
    else { Join-Path $HOME '.config' }
if (-not $MinecraftDirectory) {
    $MinecraftDirectory = if ($windowsHost) { Join-Path $dataHome '.minecraft' } elseif ($IsMacOS) { Join-Path $dataHome 'minecraft' }
        else { Join-Path $HOME '.minecraft' }
}
$elapsed = [Diagnostics.Stopwatch]::StartNew()
$scanPhases = [ordered]@{}
function Start-ScanPhase([string]$Name) {
    if ($scanPhases.Count) { $scanPhases[$scanPhases.Count - 1].Stop() }
    if ($Name) { $scanPhases[$Name] = [Diagnostics.Stopwatch]::StartNew() }
}
Start-ScanPhase 'Find Minecraft installations'
if ($TraceArchive) {
    if ($InspectJar -or -not ($Combined -or $CheatScan)) { throw 'Use -TraceArchive with -Combined or -CheatScan.' }
    $tracePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TraceArchive)
}
$traceStage = ''
$sharedAccountLogs = @{}
$sharedAccountLogLines = 0
$reusedAccountLogs = 0
$interactive = $rainCheckParentConsoleWidth -gt 0 -or -not [Console]::IsOutputRedirected
$lastStatusWidth = 0
$lastStatusPercent = 0
$lastStatusAt = [DateTime]::MinValue
$progressSection = ''
$productName = "Rain Check"
$scanDate = Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'
$testWindow = (Get-Date).AddMinutes(-$TestWindowMinutes)
$sessionEvidenceStart = (Get-Date).AddHours(-$HistoryHours)
$timeline = @{}
$matchWindow = $null
$matchEvidenceLabels = [ordered]@{ Execution='Execution'; ModLoad='Mod load'; NativeLoad='Native module load'; Input='Input delivery'; Context='Other observations' }
$matchJvmLimited = $false
if ($PSBoundParameters.ContainsKey('MatchStartUtc') -or $PSBoundParameters.ContainsKey('MatchEndUtc')) {
    $bounds = @(foreach ($value in $MatchStartUtc,$MatchEndUtc) {
        $parsed = [datetimeoffset]::MinValue
        if ($value -notmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|\+00:00)$' -or
            -not [datetimeoffset]::TryParse($value,[Globalization.CultureInfo]::InvariantCulture,'None',[ref]$parsed)) {
            throw 'Supply both match times in UTC, for example 2026-12-22T20:10:00Z.'
        }
        $parsed.UtcDateTime
    })
    if ($bounds[0] -ge $bounds[1]) { throw 'Match end must be after match start.' }
    $matchWindow = @{ Start=$bounds[0]; End=$bounds[1] }
}
function Format-LocalTimestamp([datetime]$Time) {
    if ($Time.Kind -eq [DateTimeKind]::Utc) { $Time = $Time.ToLocalTime() }
    $Time.ToString('yyyy-MM-dd HH:mm:ss zzz', [Globalization.CultureInfo]::InvariantCulture)
}
function Add-Timeline([datetime]$At, [string]$Kind, [string]$Subject, [string]$Source, [string]$Attribution = 'Context', $End, [string]$GamePid) {
    $cutoff = if ($Attribution -eq 'Context') { $testWindow } else { $sessionEvidenceStart }
    if (($At -lt $cutoff -and (-not $End -or $End -le $cutoff)) -or $At -gt (Get-Date) -or -not $Subject) { return }
    $key = "$($At.ToUniversalTime().Ticks)|$Kind|$Subject|$Source"
    $timeline[$key] = [pscustomobject]@{ At=$At; Kind=$Kind; Subject=$Subject; Source=$Source; Attribution=$Attribution; End=$End; GamePid=$GamePid }
}

function Protect-TimelineCsvCell([string]$Value) {
    $clean = $Value -replace '[\p{C}]',' '
    if ($clean -match '^\s*[=+\-@]') { return "'" + $clean }
    $clean
}
function Get-TimelineCsv {
    $rows = @(foreach ($entry in ($timeline.Values | Sort-Object At,Kind,Subject,Source | Select-Object -Last 2048)) {
        [pscustomobject][ordered]@{
            TimestampUtc = $entry.At.ToUniversalTime().ToString('o')
            Event = Protect-TimelineCsvCell $entry.Kind
            Subject = Protect-TimelineCsvCell $entry.Subject
            Source = Protect-TimelineCsvCell $entry.Source
        }
    })
    if ($rows.Count) {
        $csvOptions = @{}
        if ($PSVersionTable.PSEdition -eq 'Desktop') { $csvOptions.NoTypeInformation = $true }
        $rows | ConvertTo-Csv @csvOptions
    }
    else { '"TimestampUtc","Event","Subject","Source"' }
}
function Get-ReportTimelineEntries {
    $timeline.Values | Where-Object { $_.At -ge $testWindow -or $_.End -gt $testWindow } |
        Sort-Object @{Expression='At';Descending=$true},Kind,Subject,Source | Select-Object -First 60
}

function Get-TestTimeline {
    ''
    'Test-window timeline'
    '--------------------'
    "Starting $(Format-LocalTimestamp $testWindow)"
    $count = @($timeline.Values | Where-Object { $_.At -ge $testWindow -or $_.End -gt $testWindow }).Count
    if (-not $count) { 'No matching timestamped evidence was found in this window.' }
    foreach ($entry in (Get-ReportTimelineEntries)) {
        "$(Format-LocalTimestamp $entry.At) | $($entry.Kind) | $($entry.Subject) | $($entry.Source)"
    }
    if ($count -gt 60) { "Showing 60 of $count entries." }
}

function Get-MinecraftSessionEvidence($LiveInstances, $RecordedIntervals, $Watch) {
    $sessions = @(foreach ($gamePid in $LiveInstances.Keys) {
        $game = $LiveInstances[$gamePid]
        if (-not $game.Invalid -and $game.Start -and $game.Observed -ge $game.Start) {
            [pscustomobject]@{ Pid=$gamePid; Start=$game.Start; End=$game.Observed; EndKind='last observed'; Source='Live Minecraft process' }
        }
    })
    foreach ($scope in $Watch.Processes) {
        if (-not $scope.Samples -or -not $scope.Started -or -not $scope.Last -or $scope.Last -lt $scope.Started) { continue }
        $same = $sessions | Where-Object {
            $_.Pid -eq $scope.Pid -and [Math]::Abs($_.Start.ToFileTimeUtc() - $scope.Started.ToFileTimeUtc()) -le [TimeSpan]::TicksPerMillisecond
        } | Select-Object -First 1
        if ($same) {
            if ($scope.Last -gt $same.End) { $same.End = $scope.Last }
        } else {
            $sessions += [pscustomobject]@{ Pid=$scope.Pid; Start=$scope.Started; End=$scope.Last; EndKind='last observed'; Source='Live Minecraft watch' }
        }
    }
    if (-not $sessions.Count) {
        $sessions = @($RecordedIntervals | Where-Object { $_.Pid -match '^[1-9]\d*$' -and $_.End -gt $_.Start } |
            Sort-Object End,Start -Descending | Select-Object -First 1)
    }
    foreach ($session in ($sessions | Sort-Object Start -Descending)) {
        $from = $session.Start.ToUniversalTime()
        $until = $session.End.ToUniversalTime()
        $endExclusive = $session.EndKind -eq 'exit'
        if ($matchWindow) {
            if ($matchWindow.Start -gt $from) { $from = $matchWindow.Start }
            if ($matchWindow.End -le $until) { $until = $matchWindow.End; $endExclusive = $true }
        }
        if ($from -gt $until -or ($from -eq $until -and $endExclusive)) { continue }
        $events = @($timeline.Values | Where-Object {
            $at = $_.At.ToUniversalTime()
            (-not $_.GamePid -or $_.GamePid -eq $session.Pid) -and
            ($at -lt $until -or ($at -eq $until -and -not $endExclusive)) -and
            ($at -ge $from -or ($_.End -and $_.End.ToUniversalTime() -gt $from))
        } | Sort-Object @{Expression='At';Descending=$true},Kind,Subject,Source)
        $groups = @(foreach ($category in $matchEvidenceLabels.Keys) {
            $rows = @($events | Where-Object Attribution -eq $category)
            [pscustomobject]@{ Label=$matchEvidenceLabels[$category]; Rows=@($rows | Select-Object -First 60); Count=$rows.Count }
        })
        [pscustomobject]@{
            Heading="Minecraft PID $($session.Pid) | $($session.Source)"
            Range="Started $(Format-LocalTimestamp $session.Start) | $($session.EndKind) $(Format-LocalTimestamp $session.End)"
            From=$from; Groups=$groups
        }
    }
}

function Get-MinecraftSessionReport($Sessions) {
    ''
    'Minecraft session evidence'
    '--------------------------'
    if (-not $Sessions.Count) { 'No Minecraft process lifetime could be established for these records.' }
    "Runtime lookback starts $(Format-LocalTimestamp $sessionEvidenceStart). Other observations start $(Format-LocalTimestamp $testWindow)."
    if ($matchJvmLimited) { 'JVM class-load attribution reached its retention limit.' }
    foreach ($session in $Sessions) {
        $session.Heading
        $session.Range
        foreach ($group in $session.Groups) {
            "$($group.Label) ($($group.Count))"
            if (-not $group.Count) { '  No retained records in this session.' }
            foreach ($entry in $group.Rows) {
                $timing = if ($entry.At.ToUniversalTime() -lt $session.From) { 'Started earlier; recorded lifetime overlaps | ' } else { '' }
                $end = if ($entry.End) { " | Ended $(Format-LocalTimestamp $entry.End)" } else { '' }
                "  $timing$(Format-LocalTimestamp $entry.At) | $($entry.Kind) | $($entry.Subject) | $($entry.Source)$end"
            }
            if ($group.Count -gt $group.Rows.Count) { "  Showing $($group.Rows.Count) of $($group.Count) records." }
        }
    }
    'File flags are listed under Findings and Windows history. Each flag describes the file at its recorded path.'
    'These are Minecraft process lifetimes. Time overlap alone cannot establish cheat activation or tie an external process to Minecraft.'
}

function Get-LiveEndStatus($Instances, [ref]$StillRunning) {
    $StillRunning.Value = 0
    $checkedAt = Format-LocalTimestamp (Get-Date)
    ''
    'Live process recheck'
    '--------------------'
    "Checked at $checkedAt"
    if (-not $Instances.Count) { 'Incomplete. No Minecraft process was identified during live inspection.' }
    foreach ($gamePid in ($Instances.Keys | Sort-Object)) {
        $instance = $Instances[$gamePid]
        $status = if ($instance.Invalid) { 'Incomplete. PID changed during live inspection.' }
        elseif (-not $instance.Start) { 'Incomplete. Original process start time unavailable.' }
        else {
            try {
                $actualStart = (Get-Process -Id $gamePid -ErrorAction Stop).StartTime
                if (-not $actualStart) { 'Incomplete. Final process start time unavailable.' }
                elseif ([Math]::Abs(($actualStart.ToFileTimeUtc() - $instance.Start.ToFileTimeUtc())) -gt $instance.StartTolerance) {
                    'Incomplete. PID now belongs to a different process.'
                } else {
                    $instance.Observed = Get-Date
                    $StillRunning.Value++
                    'Same Minecraft process still running.'
                }
            } catch {
                if ($_.FullyQualifiedErrorId -like 'NoProcessFoundForGivenId*') { 'Incomplete. Minecraft exited before the report was saved.' }
                else { 'Incomplete. Could not verify the process at the end of the scan.' }
            }
        }
        "PID $gamePid | $status"
    }
    'Live findings reflect the time they were observed.'
}
function Get-LiveWatchSample([int]$GamePid, $Instance) {
    $process = $null
    $modules = $null
    $memory = $null
    try {
        $process = Get-Process -Id $GamePid -ErrorAction Stop
        $processStart = $process.StartTime
        if ([Math]::Abs($processStart.ToFileTimeUtc() - $Instance.Start.ToFileTimeUtc()) -gt $Instance.StartTolerance) {
            return @{ Stopped='PID was reused' }
        }
        $memory = try {
            [RainCheck.ArchiveIndicators]::CountPrivateExecutableRegions($GamePid,$processStart.ToFileTimeUtc())
        } catch { $null }
        try {
            $dlls = @{}
            $loaded = @($process.Modules)
            if ($loaded.Count -gt 2048 -or -not $loaded.Count) { throw 'Module snapshot unavailable or limited.' }
            foreach ($module in $loaded) {
                $name = $module.FileName
                if ($name -match '^[A-Z]:\\[^\p{C}|]+\.dll$') { $dlls[$name] = $module.BaseAddress.ToInt64() }
            }
            if ($process.HasExited) { return @{ Stopped='Minecraft exited' } }
            $modules = $dlls
        } catch {}
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoProcessFoundForGivenId*') { return @{ Stopped='Minecraft exited' } }
        return @{ Stopped='Process identity could not be reverified' }
    } finally { if ($process -is [Diagnostics.Process]) { $process.Dispose() } }

    $files = $null
    if ($Instance.Root -match '^[A-Z]:\\[^\p{C}|]+$') {
        try {
            $root = Join-Path $Instance.Root 'mods'
            if ([RainCheck.ArchiveIndicators]::LocalDirectoryTarget($root) -ine $root) { throw 'Unavailable or linked mods directory.' }
            $entries = @{}
            $pending = [Collections.Generic.Stack[string]]::new()
            $pending.Push($root)
            $count = 0
            while ($pending.Count) {
                foreach ($entry in [IO.DirectoryInfo]::new($pending.Pop()).EnumerateFileSystemInfos()) {
                    $count++
                    if ($count -gt 4096) { throw 'Folder snapshot limit reached.' }
                    if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    if ($entry -is [IO.DirectoryInfo]) { $pending.Push($entry.FullName); continue }
                    if ($entry.Name -match '\.(?:jar|zip)(?:\.disabled)?$') {
                        $entries[$entry.FullName] = "$($entry.Length):$($entry.LastWriteTimeUtc.Ticks):$($entry.CreationTimeUtc.Ticks)"
                    }
                }
            }
            $files = $entries
        } catch {}
    }
    @{ 'Loaded DLL list'=$modules; 'Mods folder'=$files; Memory=$memory; ProcessStartUtcTicks=$processStart.ToUniversalTime().Ticks }
}

function Compare-LiveWatchSnapshot([hashtable]$Before, [hashtable]$After, [bool]$ModuleList) {
    foreach ($path in ($After.Keys | Sort-Object)) {
        if (-not $Before.ContainsKey($path)) {
            $change = if ($ModuleList) { 'DLL appeared in module list' } else { 'Archive appeared in mods folder' }
        } elseif ($Before[$path] -ne $After[$path]) {
            $change = if ($ModuleList) { 'DLL mapping address changed' } else { 'Archive metadata changed' }
        } else { continue }
        [pscustomobject]@{ Action=$change; Path=$path; Native=$ModuleList }
    }
    foreach ($path in ($Before.Keys | Where-Object { -not $After.ContainsKey($_) } | Sort-Object)) {
        $change = if ($ModuleList) { 'DLL no longer listed' } else { 'Archive no longer in mods folder' }
        [pscustomobject]@{ Action=$change; Path=$path; Native=$false }
    }
}

function Add-LiveWatchObservation($Watch, [string]$Kind, [datetime]$At, [int]$GamePid, [string]$Action, [string]$Detail) {
    if ($Kind -eq 'Change') { $Watch.Changes++ }
    $rows = $Watch.Coverage
    if ($Kind -eq 'Change') { $rows = $Watch.Events }
    if ($rows.Count -ge 160) {
        if ($Kind -ne 'Change') { $Watch.CoverageOmitted++ }
        return
    }
    $rows.Add([pscustomobject]@{ At=$At; Pid=$GamePid; Action=$Action; Detail=$Detail; Kind=$Kind })
}

function Add-LiveWatchExecutables([hashtable]$Instances, [int]$Session,
    [Collections.Generic.HashSet[int]]$Seen, [Collections.Generic.HashSet[string]]$Paths) {
    foreach ($process in (Get-Process -ErrorAction SilentlyContinue)) {
        if ($Paths.Count -ge 24) { break }
        try {
            if ($process.SessionId -ne $Session -or $Instances.ContainsKey($process.Id) -or $Seen.Contains($process.Id) -or
                -not $process.MainWindowHandle) { continue }
            $path = $process.Path
            if ($path -match '^[A-Z]:\\[^|\p{C}]+\.exe$') {
                [void]$Seen.Add($process.Id)
                [void]$Paths.Add($path)
            }
        } catch {}
    }
}

function Invoke-LiveWatch([int]$Seconds, [Threading.ManualResetEventSlim]$Finish,
    [Collections.Generic.HashSet[string]]$NativePaths, [Collections.Generic.HashSet[string]]$ExecutablePaths, $InputObserver) {
    $watch = [pscustomobject]@{
        Started=Get-Date; Ended=$null; Processes=[Collections.Generic.List[object]]::new()
        Skipped=0; DiscoveryFailures=0; Changes=0; CoverageOmitted=0
        Events=[Collections.Generic.List[object]]::new(); Coverage=[Collections.Generic.List[object]]::new()
    }
    $active = @{}
    $seen = [Collections.Generic.HashSet[string]]::new()
    $limited = [Collections.Generic.HashSet[string]]::new()
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $watchSession = (Get-Process -Id $PID).SessionId
    $seenWindows = [Collections.Generic.HashSet[int]]::new()
    do {
        try {
            foreach ($instance in (Get-LiveWatchInstances | Sort-Object Start,Pid)) {
                $gamePid = $instance.Pid
                $key = "$gamePid|$($instance.Start.ToUniversalTime().Ticks)"
                if ($active.ContainsKey($gamePid) -and $active[$gamePid].Key -eq $key) {
                    if ($instance.Root -and -not $active[$gamePid].Instance.Root) { $active[$gamePid].Instance.Root = $instance.Root }
                    continue
                }
                if ($seen.Contains($key)) { continue }
                if ($active.ContainsKey($gamePid) -or $active.Count -ge 4 -or $watch.Processes.Count -ge 160) {
                    [void]$limited.Add($key)
                    continue
                }
                [void]$seen.Add($key)
                $scope = [pscustomobject]@{ Pid=$gamePid; Started=$instance.Start; First=$null; Last=$null; Samples=0; EndReason=$null }
                $watch.Processes.Add($scope)
                $active[$gamePid] = @{ Key=$key; Instance=$instance; Scope=$scope; Previous=@{}; IdentityGap=$null }
            }
        } catch { $watch.DiscoveryFailures++ }
        foreach ($gamePid in @($active.Keys | Sort-Object)) {
            $state = $active[$gamePid]
            $sample = Get-LiveWatchSample $gamePid $state.Instance
            $at = Get-Date
            if ($sample.Stopped -eq 'Process identity could not be reverified') {
                if (-not $state.IdentityGap) {
                    $state.IdentityGap = $at
                    $state.Previous.Clear()
                    Add-LiveWatchObservation $watch Coverage $at $gamePid 'Process identity unavailable; sampling paused'
                }
                continue
            }
            if ($sample.Stopped) {
                $state.Scope.EndReason = $sample.Stopped
                Add-LiveWatchObservation $watch Stopped $at $gamePid $sample.Stopped
                $active.Remove($gamePid)
                continue
            }
            if ($state.IdentityGap) {
                Add-LiveWatchObservation $watch Coverage $at $gamePid 'Process identity recovered; baseline reset'
                $state.IdentityGap = $null
            } elseif ($state.Scope.Last -and ($at - $state.Scope.Last).TotalSeconds -gt 3) {
                Add-LiveWatchObservation $watch Coverage $at $gamePid 'Sampling gap' "Previous sample at $($state.Scope.Last.ToString('o'))"
            }
            if (-not $state.Scope.First) { $state.Scope.First = $at }
            $state.Scope.Last = $at
            $state.Scope.Samples++
            $state.ProcessStartUtcTicks = $sample.ProcessStartUtcTicks
            $previous = $state.Previous
            if (-not $previous.ContainsKey('Memory') -or $previous.Memory -ne $sample.Memory) {
                if ($null -eq $sample.Memory) {
                    Add-LiveWatchObservation $watch Coverage $at $gamePid 'Private executable memory map unavailable or limited'
                } elseif ($null -eq $previous.Memory) {
                    Add-LiveWatchObservation $watch Coverage $at $gamePid 'Private executable memory baseline' "$($sample.Memory) regions"
                } else {
                    Add-LiveWatchObservation $watch Change $at $gamePid 'Private executable region count changed' "$($previous.Memory) to $($sample.Memory) regions"
                }
            }
            $previous.Memory = $sample.Memory
            foreach ($source in 'Loaded DLL list','Mods folder') {
                $snapshot = $sample[$source]
                if ($null -eq $snapshot) {
                    if (-not $previous.ContainsKey($source) -or $null -ne $previous[$source]) {
                        Add-LiveWatchObservation $watch Coverage $at $gamePid "$source unavailable or limited"
                    }
                } elseif ($null -eq $previous[$source]) {
                    Add-LiveWatchObservation $watch Coverage $at $gamePid "$source baseline" "$($snapshot.Count) paths"
                } else {
                    foreach ($event in (Compare-LiveWatchSnapshot $previous[$source] $snapshot ($source -eq 'Loaded DLL list'))) {
                        Add-LiveWatchObservation $watch Change $at $gamePid $event.Action ($event.Path -replace '[\p{C}|]', ' ')
                        if ($event.Native -and $NativePaths.Count -lt 24) { [void]$NativePaths.Add($event.Path) }
                    }
                }
                $previous[$source] = $snapshot
            }
        }
        if ($active.Count -and $null -ne $ExecutablePaths -and $ExecutablePaths.Count -lt 24) {
            Add-LiveWatchExecutables $active $watchSession $seenWindows $ExecutablePaths
        }
        if ($InputObserver) {
            $targets = [Collections.Generic.Dictionary[int,long]]::new()
            foreach ($state in $active.Values) {
                if ($state.ProcessStartUtcTicks -and -not $state.IdentityGap) {
                    $targets[[int]$state.Scope.Pid] = $state.ProcessStartUtcTicks
                }
            }
            $InputObserver.SetTargets($targets)
        }
        if (-not $Finish.IsSet -or $timer.Elapsed.TotalSeconds -lt $Seconds) { Start-Sleep -Milliseconds 1000 }
    } while ((-not $Finish.IsSet -or $timer.Elapsed.TotalSeconds -lt $Seconds))
    foreach ($state in $active.Values) {
        $state.Scope.EndReason = if ($state.IdentityGap) { 'Identity unavailable when watch ended' } else { 'Watch ended' }
    }
    $watch.Skipped = @($limited | Where-Object { -not $seen.Contains($_) }).Count
    $watch.Ended = Get-Date
    $watch
}

function Format-InputTrace($Trace) {
    if (-not $Trace) { return }
    if ($Trace.Coverage) { $Trace.Coverage }
    foreach ($row in $Trace.Rows) {
        if ($row.Receipt) {
            "Verified delivery | Controlled test | Minecraft PID $($row.Pid)"
            "  Sender PID $($row.SenderPid) | Pipe trigger $($row.TriggeredAt.ToString('o')) | Minecraft receipt $($row.Receipt.ToString('o'))"
            if ($row.SenderPath -match '^[A-Z]:\\[^|\p{C}]+$') { "  Sender executable path: $($row.SenderPath)" }
        } else {
            "Sender unverified | Synthetic input while Minecraft PID $($row.Pid) had foreground focus"
            "  $($row.Keyboard) keyboard events | $($row.Mouse) mouse button events | $($row.First.ToString('o')) to $($row.Last.ToString('o'))"
        }
        if ($row.MinecraftPath -match '^[A-Z]:\\[^|\p{C}]+$') { "  Minecraft executable path: $($row.MinecraftPath)" }
    }
}

function Get-LiveWatchNotes($Watch) {
    if ($Watch.Skipped) { "$($Watch.Skipped) eligible JVMs skipped by the watch limits (four concurrent JVMs)." }
    if ($Watch.Changes -gt $Watch.Events.Count) { "Showing the first $($Watch.Events.Count) of $($Watch.Changes) changes." }
    if ($Watch.DiscoveryFailures) { "$($Watch.DiscoveryFailures) Minecraft process discovery polls failed." }
    if ($Watch.CoverageOmitted) { "$($Watch.CoverageOmitted) coverage messages omitted." }
    'Times show when a sample first observed a change. Short-lived changes can fall between samples.'
    'DLL and archive changes need separate evidence of injection or use. Private executable region counts can change during ordinary Java activity. The watch reads memory-map metadata.'
}

function Format-LiveWatchScope($Process) {
    $sampled = if ($Process.First) {
        "Sampled $(Format-LocalTimestamp $Process.First) to $(Format-LocalTimestamp $Process.Last) ($($Process.Samples) samples)"
    } else { 'No verified samples' }
    "PID $($Process.Pid) | JVM started $(Format-LocalTimestamp $Process.Started) | $sampled | $($Process.EndReason)"
}

function Format-LiveWatchReport($Watch) {
    'Windows live watch'
    '------------------'
    if ($Watch.Error) { "Watch unavailable: $($Watch.Error)"; return }
    if (-not $Watch.Processes.Count) { 'No Minecraft Java process with a verified start time was observed during the watch.' }
    "Observed changes: $($Watch.Changes) | Minecraft processes: $($Watch.Processes.Count)"
    "Started: $(Format-LocalTimestamp $Watch.Started)"
    "Ended:   $(Format-LocalTimestamp $Watch.Ended)"
    ''
    'Observed changes'
    if (-not $Watch.Events.Count) { '  No changes observed during the sampled window.' }
    foreach ($row in $Watch.Events) {
        "  $(Format-LocalTimestamp $row.At) | PID $($row.Pid) | $($row.Action)"
        if ($row.Detail) { "    $($row.Detail)" }
    }
    ''
    'Scope and coverage'
    foreach ($process in $Watch.Processes) { "  $(Format-LiveWatchScope $process)" }
    foreach ($row in $Watch.Coverage) {
        $detail = if ($row.Detail) { " | $($row.Detail)" } else { '' }
        "  $(Format-LocalTimestamp $row.At) | PID $($row.Pid) | $($row.Action)$detail"
    }
    Get-LiveWatchNotes $Watch
}
function Get-RecycleFindingMetadata($Metadata, $Payload) {
    if ($Metadata.Path -match '^[A-Z]:\\[^\p{C}|]+$' -and $Payload -and -not $Payload.PSIsContainer -and
        -not ($Payload.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $Payload.Length -eq $Metadata.Bytes) {
        $Metadata
    }
}

function Get-PostLaunchFileChange([string]$Path, [object[]]$Launches, [object[]]$Changes) {
    $launchesForPath = @($Launches | Where-Object { $_ -and $_.At -and $_.Path -eq $Path } | Sort-Object At -Descending)
    if (-not $launchesForPath.Count) { return }
    $change = $Changes | Where-Object {
        $_ -and $_.At -gt $launchesForPath[-1].At -and
        ($_.Path -eq $Path -or $_.PreviousPath -eq $Path)
    } | Sort-Object At -Descending | Select-Object -First 1
    if ($change) {
        $launch = $launchesForPath | Where-Object { $_.At -lt $change.At } | Select-Object -First 1
        [pscustomobject]@{ Launch=$launch; Change=$change }
    }
}

function Find-TrackedTaskAction([string]$Command, [string]$Arguments, [hashtable]$Targets) {
    $exe = [Environment]::ExpandEnvironmentVariables($Command.Trim('"'))
    if ($exe -match '[\p{C}|]' -or $exe.Length -gt 4096) { return }
    if ($exe -match '^[A-Z]:\\') {
        try { $exe = [IO.Path]::GetFullPath($exe) } catch { return }
    } elseif ($exe -notmatch '^(?:powershell|pwsh|cmd|wscript|cscript|javaw?|autohotkey(?:32|64)?|autoit3)(?:\.exe)?$') { return }
    $paths = @(if ($Targets.ContainsKey($exe)) { $Targets[$exe] }
        if ($Arguments -and $Arguments.Length -le 8192) {
            foreach ($argument in ([RainCheck.JavaArguments]::FromCommandLine('task ' + $Arguments) | Select-Object -Skip 1)) {
                $expanded = [Environment]::ExpandEnvironmentVariables($argument)
                if ($expanded -match '^[A-Z]:\\.+\.(?:ps1|cmd|bat|ahk2?|au3|vbs|js|jar|exe)$' -and $Targets.ContainsKey($expanded)) { $Targets[$expanded] }
            }
        })
    if ($paths.Count) { [pscustomobject]@{ Execute=$exe; Paths=@($paths | Sort-Object -Unique) } }
}
function Get-AuditedTaskChanges([datetime]$Since, [hashtable]$Targets) {
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName='Security'; ProviderName='Microsoft-Windows-Security-Auditing'; Id=4698,4702; StartTime=$Since} -MaxEvents 256 -ErrorAction Stop)
        $seen = 0
        foreach ($event in $events) {
            if ($seen -ge 32 -or -not $event.TimeCreated -or $event.Id -notin 4698,4702) { continue }
            try {
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                $name = $fields['TaskName']
                $content = if ($event.Id -eq 4698) { $fields['TaskContent'] } else { $fields['TaskContentNew'] }
                if ($name -notmatch '^\\[^\p{C}|]{1,512}$' -or -not $content -or $content.Length -gt 128KB) { continue }
                $settings = [Xml.XmlReaderSettings]::new()
                $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
                $settings.MaxCharactersInDocument = 128KB
                $reader = [Xml.XmlReader]::Create([IO.StringReader]::new($content),$settings)
                try {
                    $document = [Xml.XmlDocument]::new()
                    $document.Load($reader)
                } finally { $reader.Dispose() }
                foreach ($action in ($document.SelectNodes("/*[local-name()='Task']/*[local-name()='Actions']/*[local-name()='Exec']") | Select-Object -First 16)) {
                    $command = $action.SelectSingleNode("./*[local-name()='Command']")
                    $arguments = $action.SelectSingleNode("./*[local-name()='Arguments']")
                    $match = Find-TrackedTaskAction $command.InnerText $arguments.InnerText $Targets
                    if (-not $match) { continue }
                    $kind = if ($event.Id -eq 4698) { 'Scheduled task created' } else { 'Scheduled task updated' }
                    "$(Format-LocalTimestamp $event.TimeCreated) | $kind | $name | $($match.Paths -join ', ') | Security event $($event.Id) | Record $($event.RecordId)"
                    Add-Timeline $event.TimeCreated $kind $name "Security event $($event.Id)"
                    $seen++
                    if ($seen -ge 32) { break }
                }
            } catch { continue }
        }
        if (-not $seen) { 'Scheduled task change history: No retained definitions matched tracked files.' }
        if ($events.Count -ge 256 -or $seen -ge 32) { 'Scheduled task change history reached a read or display limit.' }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'Scheduled task change history: No retained creation or update events.' }
        else { 'Scheduled task change history: Security audit log unavailable.' }
    }
}

function Resolve-BamDeletion($Fields, [string]$UserSid, [hashtable]$DriveMap) {
    if ($Fields.OperationType -ne '%%1906' -or -not $UserSid -or
        $Fields.ObjectName -notmatch ('^\\REGISTRY\\MACHINE\\SYSTEM\\(?:CurrentControlSet|ControlSet\d{3})\\Services\\bam\\(?:State\\)?UserSettings\\' + [regex]::Escape($UserSid) + '$')) { return }
    $value = [string]$Fields.ObjectValueName
    if ($value -match '^(\\Device\\[^\\]+)(\\[^:\p{C}|]+\.exe)$' -and $DriveMap.ContainsKey($Matches[1])) {
        $value = $DriveMap[$Matches[1]] + $Matches[2]
    }
    if ($value -match '^[A-Z]:\\[^:\p{C}|]+\.exe$' -and $value -notmatch '(?:^|\\)\.{1,2}(?:\\|$)') { $value }
}
function Get-BamDeletionEvidence([datetime]$Since, [string]$UserSid, [hashtable]$DriveMap) {
    if (-not $UserSid -or $null -eq $DriveMap) { 'BAM deletion audit: Current user or drive mapping unavailable.'; return }
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName='Security'; ProviderName='Microsoft-Windows-Security-Auditing'; Id=4657; StartTime=$Since} -MaxEvents 512 -ErrorAction Stop)
        $count = 0
        foreach ($event in $events) {
            if ($event.Id -ne 4657 -or -not $event.TimeCreated) { continue }
            try {
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                $path = Resolve-BamDeletion $fields $UserSid $DriveMap
                if (-not $path -or -not (Test-TrackedPath $path)) { continue }
                "$(Format-LocalTimestamp $event.TimeCreated) | BAM registry value deleted | $path | Security event 4657 | Record $($event.RecordId)"
                Add-Timeline $event.TimeCreated 'BAM registry value deleted' $path 'Security event 4657'
                $count++
                if ($count -ge 20) { break }
            } catch { continue }
        }
        if (-not $count) { 'BAM deletion audit: No matching values in the records read.' }
        if ($count -ge 20 -or $events.Count -ge 512) { 'BAM deletion audit reached a read or display limit.' }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'BAM deletion audit: No retained registry audit events.' }
        else { 'BAM deletion audit: Security audit log unavailable.' }
    }
}

function Get-FindingTaskHistory([datetime]$Since, [string[]]$FindingPaths) {
    $targets = @{}
    foreach ($path in $FindingPaths) { $targets[$path] = $path }
    if (-not $targets.Count) { 'Scheduled task coverage: No file findings to match.'; return }
    Get-AuditedTaskChanges $Since $targets
    $registered = @{}
    try {
        $tasks = @(Get-ScheduledTask -ErrorAction Stop | Select-Object -First 2049)
        foreach ($task in ($tasks | Select-Object -First 2048)) {
            $taskName = $task.TaskPath + $task.TaskName
            foreach ($action in $task.Actions) {
                $match = Find-TrackedTaskAction ([string]$action.Execute) ([string]$action.Arguments) $targets
                if (-not $match) { continue }
                $key = "$taskName|$($match.Execute)"
                $registered[$key] = [pscustomobject]@{ Name=$taskName; State=$task.State; Paths=$match.Paths; Execute=$match.Execute }
                if ($registered.Count -ge 32) { break }
            }
            if ($registered.Count -ge 32) { break }
        }
    } catch { 'Scheduled task coverage: Registered tasks could not be read.'; return }
    'Scheduled task coverage: Checked registered actions against file findings.'
    if ($tasks.Count -gt 2048 -or $registered.Count -ge 32) { 'Scheduled task coverage: Read or match limit reached.' }
    if (-not $registered.Count) { return }
    foreach ($task in ($registered.Values | Sort-Object Name, Execute)) {
        $name = $task.Name -replace '[\p{C}|]', ' '
        "Registered task | $name | $($task.State) | $($task.Paths -join ', ')"
    }
    try {
        $channel = 'Microsoft-Windows-TaskScheduler/Operational'
        $events = @(Get-WinEvent -FilterHashtable @{LogName=$channel; ProviderName='Microsoft-Windows-TaskScheduler'; Id=200; StartTime=$Since} -MaxEvents 256 -ErrorAction Stop)
        foreach ($event in $events) {
            if (-not $event.TimeCreated) { continue }
            try {
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                $task = $registered["$($fields['TaskName'])|$($fields['ActionName'])"]
                if (-not $task) { continue }
                $name = $task.Name -replace '[\p{C}|]', ' '
                "$(Format-LocalTimestamp $event.TimeCreated) | Scheduled task action started | $name | $($task.Execute) | Task Scheduler event 200 (arguments unverified)"
                Add-Timeline $event.TimeCreated 'Scheduled task action started' $name 'Task Scheduler event 200'
            } catch { continue }
        }
        if ($events.Count -eq 256) { 'Scheduled task execution history reached the 256-event read limit.' }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'Scheduled task execution history: No retained action events.' }
        else { 'Scheduled task execution history unavailable.' }
    }
}

function Get-ServiceHistory([datetime]$Since, [datetime]$TestWindow) {
    $sysmonImpact = 'Disabling Sysmon can leave gaps in process starts, module loads, and file activity that its rules would otherwise record.'
    $impact = [ordered]@{
        EventLog = 'Windows Event Log writes and serves records used to reconstruct system activity. Disabling it can leave gaps across several event logs.'
        SysMain = 'SysMain is associated with Prefetch, which can supply program launch evidence. Changes to SysMain can affect what evidence is available. Performance tuning is also a possible reason.'
        PcaSvc = 'The Program Compatibility Assistant can record recent application launches on supported Windows versions. Disabling it can leave gaps in that launch history.'
        DPS = 'Windows diagnostic workflows may be affected. Rain Check does not use this service as a launch history source.'
        Schedule = 'Scheduled tasks may be affected. The startup setting alone supplies no task execution evidence.'
        DusmSvc = 'Data usage collection may be affected. Rain Check does not use it to verify execution.'
        Appinfo = 'Windows elevation requests may be affected, including access to protected scan sources.'
        CDPSvc = 'Connected-device features may be affected. Rain Check checks storage evidence separately.'
        DcomLaunch = 'COM-backed Windows queries may fail, including some device and process queries.'
        PlugPlay = 'Device enumeration may be affected. Check retained storage events separately.'
        WSearch = 'Windows indexing may be affected. Rain Check reads files directly.'
        bam = 'The Background Activity Moderator driver can supply retained application activity. Check the BAM read status for this scan.'
        Sysmon = $sysmonImpact
        Sysmon64 = $sysmonImpact
    }
    $tracked = @($impact.Keys)
    $services = @{}
    $displayNames = @{}
    $startTypes = @{}
    $observed = Format-LocalTimestamp (Get-Date)
    $currentAvailable = $true
    try {
        foreach ($service in (Get-Service -ErrorAction Stop)) {
            if ($service.Name -notin $tracked) { continue }
            $services[$service.Name] = $service
            if ($service.DisplayName) { $displayNames[$service.DisplayName] = $service.Name }
        }
    } catch { $currentAvailable = $false }
    if ($currentAvailable -and -not $services['bam']) {
        $mode = $null
        $state = $null
        $driverName = $null
        try {
            $driver = Get-Service -Name bam -ErrorAction Stop
            $state = [string]$driver.Status
            $driverName = $driver.DisplayName
            $mode = [string]$driver.StartType
        } catch {}
        if (-not $mode) {
            try {
                $value = Get-ItemPropertyValue -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\bam' -Name Start -ErrorAction Stop
                $mode = @{ 0='Boot'; 1='System'; 2='Automatic'; 3='Manual'; 4='Disabled' }[[int]$value]
            } catch {}
        }
        if (-not $state) {
            try {
                $bamDriver = Get-CimInstance -ClassName Win32_SystemDriver -Filter "Name='bam'" -OperationTimeoutSec 3 -ErrorAction Stop
                if ($bamDriver) {
                    $state = $bamDriver.State
                    $driverName = $bamDriver.DisplayName
                    if (-not $mode) { $mode = $bamDriver.StartMode }
                }
            } catch {}
        }
        $services['bam'] = [pscustomobject]@{
            StartType=if ($mode) { $mode } else { 'Unavailable' }
            Status=if ($state) { $state } else { 'Unavailable' }
        }
        if ($driverName) { $displayNames[$driverName] = 'bam' }
    }
    'Windows service history'
    '-----------------------'
    "Current configuration checked at $observed"
    if ($currentAvailable) {
        foreach ($name in $tracked) {
            $service = $services[$name]
            if ($service) {
                $mode = try { $service.StartType } catch {}
                if (-not $mode) { $mode = 'Unavailable' }
                $startTypes[$name] = [string]$mode
                "$name | Startup: $mode | State: $($service.Status)"
            } elseif ($name -notin 'Sysmon','Sysmon64') { "$name | Service not found" }
        }
        if (-not $services['Sysmon'] -and -not $services['Sysmon64']) { 'Sysmon | No service found under the standard names' }
    } else { 'Current service configuration unavailable.' }
    $changes = [Collections.Generic.List[string]]::new()
    $lastChange = @{}
    $lastDisabled = @{}
    $coverage = 'Checked'
    $unreadable = 0
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName='System';Id=104,7040;StartTime=$Since} -MaxEvents 1000 -ErrorAction Stop)
        if ($events.Count -eq 1000) { $coverage = '1,000-event read limit reached' }
        foreach ($event in $events) {
            if (-not $event.TimeCreated) { continue }
            $time = Format-LocalTimestamp $event.TimeCreated
            try {
                $xml = [xml]$event.ToXml()
                if ($event.Id -eq 7040 -and $event.ProviderName -eq 'Service Control Manager') {
                    $fields = @{}
                    foreach ($field in $xml.Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                    $name = $fields['param4']
                    if (-not $name -and $fields['param1']) { $name = $displayNames[$fields['param1']] }
                    if ($name -notin $tracked -or -not $fields['param2'] -or -not $fields['param3']) { continue }
                    $previous = $fields['param2'] -replace '[\p{C}|]',' '
                    $next = $fields['param3'] -replace '[\p{C}|]',' '
                    $changes.Add("$time | $name | $previous -> $next | System event 7040")
                    Add-Timeline $event.TimeCreated 'Service startup change' "$name | $previous -> $next" 'System event 7040'
                    $record = [pscustomobject]@{ At=$event.TimeCreated; Previous=$previous.Trim(); Next=$next.Trim() }
                    if (-not $lastChange[$name] -or $lastChange[$name].At -lt $record.At) { $lastChange[$name] = $record }
                    if ($record.Next -eq 'disabled' -and (-not $lastDisabled[$name] -or $lastDisabled[$name].At -lt $record.At)) {
                        $lastDisabled[$name] = $record
                    }
                } elseif ($event.Id -eq 104 -and $event.ProviderName -eq 'Microsoft-Windows-Eventlog') {
                    $channel = [string]$xml.Event.UserData.LogFileCleared.Channel
                    if ($channel -in 'System','Microsoft-Windows-Sysmon/Operational') {
                        $changes.Add("$time | $channel log cleared | System event 104")
                        Add-Timeline $event.TimeCreated 'Log cleared' $channel 'System event 104'
                    }
                }
            } catch { $unreadable++ }
        }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { $coverage = 'No matching System events' }
        else { $coverage = 'System history unavailable' }
    }
    "System history: $coverage"
    if ($unreadable) { "$unreadable System event(s) could not be decoded." }
    $auditCoverage = 'Checked'
    try {
        $auditClears = @(Get-WinEvent -FilterHashtable @{LogName='Security';ProviderName='Microsoft-Windows-Eventlog';Id=1102;StartTime=$Since} -MaxEvents 10 -ErrorAction Stop)
        if ($auditClears.Count -eq 10) { $auditCoverage = '10-event read limit reached' }
        foreach ($event in $auditClears) {
            if ($event.Id -eq 1102 -and $event.ProviderName -eq 'Microsoft-Windows-Eventlog' -and $event.TimeCreated) {
                "$(Format-LocalTimestamp $event.TimeCreated) | Security audit log cleared | Security event 1102"
                Add-Timeline $event.TimeCreated 'Log cleared' 'Security' 'Security event 1102'
            }
        }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { $auditCoverage = 'No retained clear events' }
        else { $auditCoverage = 'Security log unavailable' }
    }
    "Security audit log clear history: $auditCoverage"
    foreach ($spec in @(
        @{LogName='System';ProviderName='Service Control Manager';Id=7036;StartTime=$TestWindow}
        @{LogName='Security';ProviderName='Microsoft-Windows-Security-Auditing';Id=4616;StartTime=$TestWindow}
    )) {
        $source = "$($spec.LogName) | $($spec.ProviderName) | event $($spec.Id)"
        try {
            $rows = @(Get-WinEvent -FilterHashtable $spec -MaxEvents 256 -ErrorAction Stop)
            $shown = 0
            foreach ($event in $rows) {
                if (-not $event.TimeCreated -or $event.ProviderName -ne $spec.ProviderName -or $event.Id -ne $spec.Id) { continue }
                $detail = Get-SessionContextDetail ([xml]$event.ToXml()) $event.Id $displayNames $tracked
                if (-not $detail) { continue }
                Add-Timeline $event.TimeCreated $detail.Kind $detail.Subject $source
                if ($shown++ -lt 6) { "$(Format-LocalTimestamp $event.TimeCreated) | $($detail.Subject) | $source" }
            }
            if ($shown -gt 6 -or $rows.Count -eq 256) { "Match-window $($spec.Id) history limited (showing up to six records; read cap 256)." }
        } catch {
            if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { "Match-window history unavailable | $source" }
        }
    }
    $changes | Select-Object -First 60
    if (-not $changes.Count) { 'No tracked startup changes or log clears found in the available System log.' }
    if ($changes.Count -gt 60) { "Showing 60 of $($changes.Count) matching events." }
    $disabledServices = @($tracked | Where-Object { $startTypes[$_] -eq 'Disabled' -or $lastDisabled[$_] })
    if ($disabledServices.Count) {
        ''
        'Disabled service review'
        foreach ($name in $disabledServices) {
            $mode = $startTypes[$name]
            $disable = $lastDisabled[$name]
            $latest = $lastChange[$name]
            $still = if ($mode -eq 'Disabled') { 'Yes' } elseif ($mode -and $mode -ne 'Unavailable') { "No ($mode)" } else { 'Unknown (current startup setting unavailable)' }
            "  $name | Still disabled: $still"
            if ($disable) {
                $window = if ($disable.At -ge $TestWindow) { ' [test window]' } else { '' }
                "    Last recorded disable: $(Format-LocalTimestamp $disable.At)$window | $($disable.Previous) -> $($disable.Next) | System event 7040"
                if ($latest.At -gt $disable.At) {
                    "    Later recorded change: $(Format-LocalTimestamp $latest.At) | $($latest.Previous) -> $($latest.Next)"
                    if ($mode -eq 'Disabled') { '    The start time of the current disabled setting is unknown.' }
                }
            } else { '    Disabled since: Unknown. No matching disable event was retained.' }
            "    Why it matters: $($impact[$name])"
        }
    }
    'Service settings and log gaps describe evidence coverage. They do not establish why a change was made.'
}

function Get-SessionContextDetail([xml]$EventXml, [int]$Id, [hashtable]$DisplayNames, [string[]]$Tracked) {
    $fields = @{}
    foreach ($field in $EventXml.Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
    if ($Id -eq 7036) {
        if (-not $fields['param1']) { return }
        $name = $DisplayNames[$fields['param1']]
        if (-not $name) { $name = $fields['param1'] }
        if ($name -in $Tracked -and $fields['param2']) {
            $state = ($fields['param2'] -replace '[\p{C}|]', ' ').Trim()
            return @{Kind='Service state changed';Subject="$name | $state"}
        }
    }
    if ($Id -eq 4616) {
        $previous = [datetimeoffset]::MinValue
        $current = [datetimeoffset]::MinValue
        if ([datetimeoffset]::TryParse($fields['PreviousTime'], [ref]$previous) -and
            [datetimeoffset]::TryParse($fields['NewTime'], [ref]$current)) {
            return @{Kind='System clock changed';Subject="Clock adjusted | $($previous.UtcDateTime.ToString('o')) -> $($current.UtcDateTime.ToString('o'))"}
        }
    }
}

function Read-LocalShortcutTarget([byte[]]$Bytes) {
    if ($Bytes.Length -lt 104 -or $Bytes.Length -gt 128KB -or [BitConverter]::ToUInt32($Bytes,0) -ne 76 -or
        [BitConverter]::ToString($Bytes,4,16) -cne '01-14-02-00-00-00-00-00-C0-00-00-00-00-00-00-46') { return }
    $flags = [BitConverter]::ToUInt32($Bytes,20)
    if (-not ($flags -band 2) -or ($flags -band 256)) { return }
    $offset = 76
    if ($flags -band 1) { $offset += 2 + [BitConverter]::ToUInt16($Bytes,$offset) }
    if ($offset + 28 -gt $Bytes.Length) { return }
    $size = [long][BitConverter]::ToUInt32($Bytes,$offset)
    $header = [BitConverter]::ToUInt32($Bytes,$offset + 4)
    if ($size -lt 28 -or $offset + $size -gt $Bytes.Length -or $header -gt $size -or
        ($header -ne 28 -and $header -lt 36) -or [BitConverter]::ToUInt32($Bytes,$offset + 8) -ne 1) { return }
    $unicode = $header -ge 36 -and [BitConverter]::ToUInt32($Bytes,$offset + 28) -gt 0
    $localField = if ($unicode) { 28 } else { 16 }
    $suffixField = if ($unicode) { 32 } else { 24 }
    $width = if ($unicode) { 2 } else { 1 }
    $segments = @(foreach ($field in $localField,$suffixField) {
        $relative = [BitConverter]::ToUInt32($Bytes,$offset + $field)
        if ($relative -lt $header -or $relative -ge $size) { return }
        $start = $offset + [int]$relative
        $end = $start
        while ($end + $width -le $offset + $size -and $end - $start -le 4096) {
            if ($Bytes[$end] -eq 0 -and (-not $unicode -or $Bytes[$end + 1] -eq 0)) { break }
            if (-not $unicode -and $Bytes[$end] -gt 127) { return }
            $end += $width
        }
        if ($end + $width -gt $offset + $size -or $end - $start -gt 4096) { return }
        $encoding = if ($unicode) { [Text.Encoding]::Unicode } else { [Text.Encoding]::ASCII }
        $encoding.GetString($Bytes,$start,$end - $start)
    })
    if ($segments.Count -ne 2 -or $segments[0] -notmatch '^[A-Z]:\\[^\p{C}|<>:"?*]*$' -or
        $segments[1] -match '[\p{C}|<>:"?*]|(?:^|\\)\.{1,2}(?:\\|$)') { return }
    if (-not $segments[1] -or $segments[0].EndsWith('\' + $segments[1].TrimStart('\'),[StringComparison]::OrdinalIgnoreCase)) {
        return $segments[0]
    }
    $segments[0].TrimEnd('\') + '\' + $segments[1].TrimStart('\')
}

function Read-JumpListShortcutTargets([byte[]]$Bytes) {
    if ($Bytes.Length -gt 512KB -or $Bytes.Length -lt 104) { return }
    $marker = [Text.Encoding]::Latin1
    if (-not $marker) { $marker = [Text.Encoding]::GetEncoding(28591) }
    $content = $marker.GetString($Bytes)
    $header = $marker.GetString([byte[]](76,0,0,0,1,20,2,0,0,0,0,0,192,0,0,0,0,0,0,70))
    $offset = 0
    for ($index = 0; $index -lt 32; $index++) {
        $found = $content.IndexOf($header, $offset, [StringComparison]::Ordinal)
        if ($found -lt 0) { break }
        $offset = $found + $header.Length
        $length = [Math]::Min(16KB, $Bytes.Length - $found)
        $buffer = [byte[]]::new($length)
        [Array]::Copy($Bytes, $found, $buffer, 0, $length)
        Read-LocalShortcutTarget $buffer
    }
}

function Test-RelevantShortcutTarget([string]$Path, [hashtable]$Findings, [string[]]$Roots, [string]$CatalogNames) {
    if (-not $Path -or $Path -notmatch '^[A-Z]:\\' -or $Path -match '(?:^|\\)\.{1,2}(?:\\|$)') { return $false }
    if ($Findings.ContainsKey($Path)) { return $true }
    $leaf = ($Path -split '\\')[-1]
    if ($CatalogNames -and $leaf -match $CatalogNames) { return $true }
    if ($leaf -notmatch '\.jar(?:\.disabled)?$') { return $false }
    foreach ($root in $Roots) {
        $mods = $root.TrimEnd('\','/') + '\mods\'
        if ($Path.StartsWith($mods, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Get-MinecraftCrashEvidence([string[]]$Roots, [datetime]$Since) {
    $patterns = @('crash-*.txt','hs_err_pid*.log')
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $count = 0
    foreach ($root in $Roots) {
        foreach ($folder in $root,(Join-Path $root 'crash-reports')) {
            try {
                $directory = Get-Item -LiteralPath $folder -ErrorAction Stop
                if (-not $directory.PSIsContainer -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            } catch { continue }
            foreach ($pattern in $patterns) {
                foreach ($file in (Get-ChildItem -LiteralPath $folder -Filter $pattern -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.LastWriteTime -ge $Since -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                    Sort-Object LastWriteTime -Descending | Select-Object -First 8)) {
                    if (-not $paths.Add($file.FullName)) { continue }
                    $reader = $null
                    try {
                        $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
                        $reader = [IO.StreamReader]::new([IO.File]::Open($file.FullName,'Open','Read',$share))
                        if ($reader.BaseStream.Length -gt 4MB) { continue }
                        $header = $reader.ReadLine()
                        $kind = if ($header -eq '---- Minecraft Crash Report ----') { 'Minecraft crash report' }
                        elseif ($header -eq '#' -and $reader.ReadLine() -match '^# A fatal error has been detected by the Java Runtime Environment:') { 'JVM fatal error log' }
                        if (-not $kind) { continue }
                        $detail = $null
                        $stamp = $null
                        for ($i = 0; $i -lt 120 -and -not $reader.EndOfStream; $i++) {
                            $line = $reader.ReadLine()
                            if ($line -match '^Time:\s*(?<stamp>[\d:/ .TZ+\-]{8,48})\s*$') { $stamp = $Matches.stamp.Trim() }
                            if ($line -match '^# Problematic frame:') {
                                if ($reader.ReadLine() -match '^#\s+C\s+\[(?<module>[A-Za-z0-9_.+ -]{1,120}\.(?:dll|so|dylib))(?:\+[^\]]+)?\]') {
                                    $detail = "Native frame: $($Matches.module)"
                                }
                                break
                            }
                            if (-not $detail -and $line -match '^\s*Suspected Mods?:\s*(?<mod>[A-Za-z0-9_. ()\-,]{1,120})$') {
                                $detail = "Crash report named: $($Matches.mod)"
                            }
                        }
                        $time = if ($stamp) { "Reported time: $stamp" } else { "Report modified $(Format-LocalTimestamp $file.LastWriteTime)" }
                        $suffix = if ($detail) { " | $detail" } else { '' }
                        "$kind | $time | $($file.FullName)$suffix"
                        if (++$count -ge 16) { 'Crash report display reached the 16-file limit.'; return }
                    } catch {} finally { if ($reader) { $reader.Dispose() } }
                }
            }
        }
    }
}

function Get-AutoItMacroEvidence([string[]]$Lines) {
    $actions = [Collections.Generic.List[string]]::new()
    $loopLine = 0
    $delayLine = 0
    $hotkeyLine = 0
    $commentBlock = $false
    $mask = [regex]::new('"(?:""|[^"])*"|''(?:''''|[^''])*''|;.*$')
    for ($index = 0; $index -lt $Lines.Count; $index++) {
        $line = $Lines[$index].Trim()
        if ($line -match '^#(?:comments-start|cs)\b') { $commentBlock = $true; continue }
        if ($line -match '^#(?:comments-end|ce)\b') { $commentBlock = $false; continue }
        if ($commentBlock -or $line.StartsWith(';')) { continue }
        $code = $mask.Replace($line,'')
        if (-not $loopLine -and $code -match '^(?:For|While|Do)\b') { $loopLine = $index + 1 }
        if (-not $delayLine -and $code -match '^Sleep\s*\(\s*[1-9]\d*\s*\)') { $delayLine = $index + 1 }
        if (-not $hotkeyLine -and $code -match '^HotKeySet\s*\(') { $hotkeyLine = $index + 1 }
        if ($actions.Count -lt 8 -and $code -match '^(?<action>MouseClick|ControlClick|MouseDown|MouseUp|Send|ControlSend)\s*\(') {
            $actions.Add("$($Matches.action) at line $($index + 1)")
        }
    }
    if (($actions.Count -and $loopLine -and $delayLine) -or ($actions.Count -ge 2 -and $hotkeyLine -and $delayLine)) {
        $context = @(if ($loopLine) { "loop at line $loopLine" }; if ($hotkeyLine) { "hotkey registration at line $hotkeyLine" }; "delay at line $delayLine")
        "AutoIt timed input indicator | $($actions -join ', ') | $($context -join ', ')"
    }
}

function Get-SystemIncidentHistory([datetime]$Since) {
    'Windows system incidents'
    '------------------------'
    $labels = @{
        'Microsoft-Windows-Kernel-Power:41' = 'Restart after an unclean shutdown'
        'EventLog:6008' = 'Unexpected shutdown recorded'
        'Microsoft-Windows-WER-SystemErrorReporting:1001' = 'Restart after a Windows bug check'
        'User32:1074' = 'Shutdown or restart requested'
    }
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=41,6008,1001,1074; StartTime=$Since} -MaxEvents 80 -ErrorAction Stop)
        $incidents = @(foreach ($event in $events) {
            $kind = $labels["$($event.ProviderName):$($event.Id)"]
            if (-not $kind -or -not $event.TimeCreated) { continue }
            $source = "System event $($event.Id)"
            "$(Format-LocalTimestamp $event.TimeCreated) | $kind | $source"
            Add-Timeline $event.TimeCreated $kind 'Windows' $source
        })
        if ($incidents.Count) { $incidents } else { 'No matching restart or shutdown records.' }
        if ($events.Count -eq 80) { 'System incident history reached the 80-event read limit.' }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'No matching restart or shutdown records.' }
        else { 'System incident history unavailable.' }
    }
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='Application Error'; Id=1000; StartTime=$Since} -MaxEvents 80 -ErrorAction Stop)
        foreach ($event in $events) {
            if (-not $event.TimeCreated) { continue }
            try {
                $fields = ([xml]$event.ToXml()).Event.EventData.Data
                $app = [string]($fields | Where-Object Name -eq 'AppName' | Select-Object -First 1).'#text'
                if ($app -notin 'java.exe','javaw.exe') { continue }
                "$(Format-LocalTimestamp $event.TimeCreated) | Java application crash | $app | Application event 1000 (game attribution unknown)"
                Add-Timeline $event.TimeCreated 'Java application crash' $app 'Application event 1000 (game attribution unknown)'
            } catch { continue }
        }
        if ($events.Count -eq 80) { 'Application crash history reached the 80-event read limit.' }
    } catch {
        if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { 'Application crash history unavailable.' }
    }
}

function Get-StorageRemovalHistory([datetime]$Since, [hashtable]$Devices) {
    if (-not $Devices.Count) {
        'Storage removal history: No mounted USB disk could be linked to a finding.'
        return
    }
    $channel = 'Microsoft-Windows-Partition/Diagnostic'
    $source = 'Partition/Diagnostic event 1006'
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName=$channel; ProviderName='Microsoft-Windows-Partition'; Id=1006; StartTime=$Since} -MaxEvents 120 -ErrorAction Stop)
        $records = @(foreach ($event in $events) {
            if (-not $event.TimeCreated) { continue }
            try {
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                $identity = $fields['ParentId']
                if ($fields['Capacity'] -ne '0' -or -not $identity -or -not $Devices.ContainsKey($identity)) { continue }
                $names = $Devices[$identity]
                "$(Format-LocalTimestamp $event.TimeCreated) | USB storage removal record | Related finding on mounted device: $names | $source"
                Add-Timeline $event.TimeCreated 'USB storage removal record' $names $source
            } catch { continue }
        })
        'Storage removal history: Checked retained records for mounted USB disks with matching device IDs.'
        if ($records.Count) { $records } else { 'No matching USB storage removal records.' }
        if ($events.Count -eq 120) { 'Storage removal history reached the 120-event read limit.' }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'Storage removal history: No retained partition events in the test window.' }
        else { 'Storage removal history: Partition/Diagnostic unavailable.' }
    }
}
if ($InspectNativeFile -and $InspectJar) { throw 'Choose either -InspectNativeFile or -InspectJar.' }
if ($NativeStringsJson -and -not $InspectNativeFile) { throw 'Use -NativeStringsJson with -InspectNativeFile.' }
if ([bool]$NativeFlossTool -ne [bool]$NativeFlossSha256) { throw 'Supply both -NativeFlossTool and -NativeFlossSha256.' }
if ($NativeFlossTool -and -not ($Combined -or $CheatScan -or $InspectNativeFile)) { throw 'Use -NativeFlossTool with -Combined, -CheatScan or -InspectNativeFile.' }
if ($NativeModuleHistory -and -not ($Combined -or $CheatScan)) { throw 'Use -NativeModuleHistory with -Combined or -CheatScan.' }
$singleFileReview = $InspectJar -or $InspectNativeFile
$elevationStatus = ''
$restoreConsoleMode = $false
$consoleInput = [IntPtr]::Zero
[uint32]$originalConsoleMode = 0
if ($windowsHost -and $interactive -and -not $rainCheckParentConsoleWidth) {
    try {
        if (-not ('RainCheck.ConsoleInput' -as [type])) {
            Add-Type -Namespace RainCheck -Name ConsoleInput -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetStdHandle(int handle);
[DllImport("kernel32.dll")] public static extern bool GetConsoleMode(IntPtr handle, out uint mode);
[DllImport("kernel32.dll")] public static extern bool SetConsoleMode(IntPtr handle, uint mode);
'@
        }
        $consoleInput = [RainCheck.ConsoleInput]::GetStdHandle(-10)
        if ([RainCheck.ConsoleInput]::GetConsoleMode($consoleInput, [ref]$originalConsoleMode) -and ($originalConsoleMode -band 0x40)) {
            # Preserve the other input flags and enable extended flags when changing QuickEdit.
            $restoreConsoleMode = [RainCheck.ConsoleInput]::SetConsoleMode($consoleInput, ($originalConsoleMode -bor 0x80) -band (-bnot 0x40))
        }
    } catch {}
}
try {
function Start-AdministratorScan([string]$Path, [string]$OriginalSid, [System.Collections.IDictionary]$Parameters) {
    $options = @{}
    foreach ($name in $Parameters.Keys) {
        $value = $Parameters[$name]
        if ($value -is [Management.Automation.SwitchParameter]) { $value = [bool]$value }
        $options[$name] = $value
    }
    $options.NoAdminPrompt = $true
    $pipeName = 'RainCheckConsole-' + [guid]::NewGuid().ToString('N')
    $parentWidth = try { [Math]::Max(1,[Console]::WindowWidth - 1) } catch { 79 }
    $request = @{
        Path = $Path
        Location = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.Path
        Sid = $OriginalSid
        Hash = if ($ExpectedScannerSha256) { $ExpectedScannerSha256 } else { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
        Options = $options
        PipeName = $pipeName
        ConsoleWidth = $parentWidth
    } | ConvertTo-Json -Depth 6 -Compress
    $payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($request))
    $command = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$request = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('__REQUEST__')) | ConvertFrom-Json
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
try {
    if ($identity.User.Value -ne $request.Sid -or
        -not [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 65 }
} finally { $identity.Dispose() }
$pipe = [IO.Pipes.NamedPipeClientStream]::new('.', $request.PipeName, [IO.Pipes.PipeDirection]::Out)
$writer = $null
try {
    $pipe.Connect(10000)
    $writer = [IO.StreamWriter]::new($pipe)
    $writer.AutoFlush = $true
    $stream = [IO.File]::OpenRead($request.Path)
    try {
        if ((Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ine $request.Hash) { exit 66 }
        $options = @{}
        foreach ($property in $request.Options.PSObject.Properties) { $options[$property.Name] = $property.Value }
        Set-Location -LiteralPath $request.Location
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $rainCheckParentConsoleWidth = [int]$request.ConsoleWidth
        & $request.Path @options *>&1 | ForEach-Object {
            $message = $_.MessageData
            $line = if ($_ -is [Management.Automation.InformationRecord] -and $_.Tags -contains 'PSHOST') {
                @{ Text = [string]$message.Message; Color = [string]$message.ForegroundColor; NoNewline = [bool]$message.NoNewLine }
            } else { @{ Text = [string]$_ } }
            $writer.WriteLine(($line | ConvertTo-Json -Compress))
        }
    } finally { $stream.Dispose() }
} catch {
    if ($writer) { $writer.WriteLine((@{Text=$_.Exception.Message; Color='Red'} | ConvertTo-Json -Compress)) }
    exit 1
} finally {
    if ($writer) { $writer.Dispose() }
    $pipe.Dispose()
}
exit 0
'@
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command.Replace('__REQUEST__',$payload)))
    $exe = Join-Path $PSHOME $(if ($PSVersionTable.PSEdition -eq 'Desktop') { 'powershell.exe' } else { 'pwsh.exe' })
    $arguments = '-NoLogo','-NoProfile','-ExecutionPolicy',(Get-ExecutionPolicy),'-EncodedCommand',$encoded
    $acl = [IO.Pipes.PipeSecurity]::new()
    $sid = [Security.Principal.SecurityIdentifier]::new($OriginalSid)
    $acl.AddAccessRule([IO.Pipes.PipeAccessRule]::new($sid,'ReadWrite','Allow'))
    $direction = [IO.Pipes.PipeDirection]::In
    $transmission = [IO.Pipes.PipeTransmissionMode]::Byte
    $pipeOptions = [IO.Pipes.PipeOptions]::Asynchronous
    $server = if ($PSVersionTable.PSEdition -eq 'Desktop') {
        [IO.Pipes.NamedPipeServerStream]::new($pipeName, $direction, 1, $transmission, $pipeOptions, 0, 0, $acl)
    } else {
        [IO.Pipes.NamedPipeServerStreamAcl]::Create($pipeName, $direction, 1, $transmission, $pipeOptions, 0, 0, $acl)
    }
    try {
        $connection = $server.WaitForConnectionAsync()
        $process = Start-Process -FilePath $exe -WorkingDirectory $PSHOME -WindowStyle Hidden -Verb RunAs -PassThru -ErrorAction Stop -ArgumentList $arguments
        [pscustomobject]@{ Process=$process; Pipe=$server; Connection=$connection }
        $server = $null
    } finally { if ($server) { $server.Dispose() } }
}
function Show-AdministratorScanOutput($Scan) {
    $reader = $null
    try {
        while (-not $Scan.Connection.IsCompleted -and -not $Scan.Process.WaitForExit(100)) {}
        if (-not $Scan.Connection.IsCompleted) { return }
        $Scan.Connection.GetAwaiter().GetResult()
        $reader = [IO.StreamReader]::new($Scan.Pipe)
        while ($null -ne ($line = $reader.ReadLine())) {
            $message = $line | ConvertFrom-Json
            $style = @{ NoNewline = [bool]$message.NoNewline }
            if ($message.Color -in [Enum]::GetNames([ConsoleColor])) { $style.ForegroundColor = $message.Color }
            Write-Host $message.Text @style
        }
    } finally {
        if ($reader) { $reader.Dispose() }
        $Scan.Pipe.Dispose()
    }
}
if ($windowsHost -and ($Combined -or $CheatScan) -and -not $singleFileReview -and $interactive -and
    -not ($NoAdminPrompt -or $NoBamPrompt -or $NoPrefetchPrompt)) {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    try {
        $originalSid = $identity.User.Value
        $alreadyAdmin = [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } finally { $identity.Dispose() }
    if (-not $alreadyAdmin) {
        Write-Host '  Windows may ask for Administrator access to read protected history. Choose No to continue with standard access.'
        $administratorProcess = $null
        try { $administratorProcess = Start-AdministratorScan $PSCommandPath $originalSid $PSBoundParameters }
        catch {
            $cause = $_.Exception.GetBaseException()
            $elevationStatus = if ($cause -is [ComponentModel.Win32Exception] -and $cause.NativeErrorCode -eq 1223) {
                'Administrator access declined'
            } else { 'Administrator launch unavailable' }
        }
        if ($administratorProcess) {
            try {
                Show-AdministratorScanOutput $administratorProcess
                $administratorProcess.Process.WaitForExit()
                $result = $administratorProcess.Process.ExitCode
            } finally { $administratorProcess.Process.Dispose() }
            switch ($result) {
                0 { return }
                65 { $elevationStatus = 'Administrator session did not match the current Windows account' }
                66 { $elevationStatus = 'Administrator launch could not verify the scanner file' }
                default { throw "The Administrator scan ended with exit code $result." }
            }
        }
        Write-Host "  $elevationStatus. Continuing with standard access."
    }
}
if ($InspectNativeFile) { $FullScan = $false }
if ($Combined -or $InspectNativeFile) { $CheatScan = $true }
if ($InspectJar) {
    $jarToInspect = Get-Item -LiteralPath $InspectJar -Force
    if ($jarToInspect.PSIsContainer -or ($jarToInspect.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (-not $previousFinding -and [IO.Path]::GetExtension($jarToInspect.Name) -notin '.jar','.zip','.disabled')) { throw 'Select a regular JAR or ZIP archive.' }
    $CheatScan = $true
    $Combined = $false
    $FullScan = $false
    $NoDecompile = $true
}
$buildDescription = if ($ScannerCommit) { "Scanner commit: $ScannerCommit" }
    else { 'Scanner SHA-256 (local script): ' + (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash }
function Show-ScanStatus([int]$Percent, [string]$Message, [switch]$Stage) {
    if (-not $interactive -and -not $Stage) { return }
    if ($Combined) {
        if ($progressSection -eq 'Mods') { $Percent = 52 + [int][Math]::Floor(37 * ($Percent - 64) / 32) }
        elseif ($progressSection -eq 'Accounts') { $Percent = 90 + [int][Math]::Floor(8 * ($Percent - 65) / 33) }
    }
    if ((-not $FullScan -or -not $windowsHost) -and $Percent -lt 99) {
        $start = if ($Combined) { 52 } else { 64 }
        if ($Percent -ge $start) { $Percent = 2 + [int][Math]::Floor(96 * ($Percent - $start) / (98 - $start)) }
    }
    $now = [DateTime]::UtcNow
    if (-not $Stage -and ($now - $script:lastStatusAt).TotalMilliseconds -lt 180) { return }
    $Percent = [Math]::Min(100, [Math]::Max($script:lastStatusPercent, $Percent))
    $script:lastStatusPercent = $Percent
    $script:lastStatusAt = $now
    $width = if ($rainCheckParentConsoleWidth -gt 0) { $rainCheckParentConsoleWidth } elseif ($interactive) {
        try { [Math]::Max(1,[Console]::WindowWidth - 1) } catch { 79 }
    } else { 79 }
    $barLength = if ($width -lt 65) { 8 } elseif ($width -lt 100) { 16 } else { 22 }
    $filled = [int][Math]::Floor($Percent * $barLength / 100)
    $status = '  [{0}{1}] {2,3}%  {3}  {4}' -f ('#' * $filled), ('-' * ($barLength - $filled)), $Percent,
        $elapsed.Elapsed.ToString('hh\:mm\:ss'), $Message
    $color = if ($Percent -eq 100) { 'Green' } else { 'Gray' }
    if ($interactive) {
        if ($status.Length -gt $width) { $status = $status.Substring(0, $width) }
        Write-Host ("`r" + $status.PadRight([Math]::Min($width, [Math]::Max($script:lastStatusWidth, $status.Length)))) -NoNewline -ForegroundColor $color
        $script:lastStatusWidth = $status.Length
    } else {
        Write-Host $status -ForegroundColor $color
    }
}

Write-Host ''
$title = if ($InspectJar) { "$productName - JAR inspection" } elseif ($Combined) { $productName } elseif ($CheatScan) { "$productName - Mods and tools" } else { "$productName - Minecraft accounts" }
$scanMode = if ($FullScan -and $windowsHost) { 'Full PC scan' }
    elseif ($InspectJar -or $InspectNativeFile) { 'Single-file review' } else { 'Focused scan' }
Write-Host "  $title" -ForegroundColor White
Write-Host "  $scanMode | Estimated overall progress" -ForegroundColor DarkGray
Write-Host ''
Show-ScanStatus 0 'Checking launchers' -Stage
if (-not $DownloadsDirectory -and -not $windowsHost) { $DownloadsDirectory = Join-Path $HOME 'Downloads' }
if (-not $DownloadsDirectory) {
    $folders = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $DownloadsDirectory = $folders.'{374DE290-123F-4565-9164-39C4925E467B}'
    if ($DownloadsDirectory) {
        $DownloadsDirectory = [Environment]::ExpandEnvironmentVariables($DownloadsDirectory)
    } else {
        $DownloadsDirectory = Join-Path $env:USERPROFILE 'Downloads'
    }
}
function Get-CheckerConfigPath([string]$FileName, [string]$LegacyFolder) {
    $currentPath = Join-Path (Join-Path $configHome $productName) $FileName
    if (Test-Path -LiteralPath $currentPath -PathType Leaf) { return $currentPath }
    foreach ($folder in "Raincake's Checker", $LegacyFolder) {
        $legacyPath = Join-Path (Join-Path $configHome $folder) $FileName
        if (Test-Path -LiteralPath $legacyPath -PathType Leaf) { return $legacyPath }
    }
    $currentPath
}

function Get-ModrinthReleaseEvidence([object[]]$Archives, [hashtable]$Megabase) {
    $result = @{}
    $byHash = @{}
    $releaseByHash = @{}
    $sha1ByPath = @{}
    foreach ($archive in $Archives) {
        if (-not $archive.Path) { continue }
        $path = $archive.Path
        if ($Offline -or ($NoModrinth -and ($null -eq $Megabase -or $NoMegabase))) {
            $result[$path] = 'Skipped by scan options.'
            if ($null -ne $Megabase) { $Megabase[$path] = 'Skipped by scan options.' }
            continue
        }
        $stream = $sha256 = $sha512 = $sha1 = $null
        try {
            $file = Get-Item -LiteralPath $path -Force
            if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Not a regular file' }
            $snapshot = $archive.Snapshot
            if ($snapshot -and -not $archive.Sha256 -and $snapshot.Length -eq $file.Length -and
                $snapshot.Written -eq $file.LastWriteTimeUtc -and $snapshot.Created -eq $file.CreationTimeUtc -and
                $snapshot.Hashes.Sha512) {
                $byHash[$path] = $snapshot.Hashes.Sha512
                if ($snapshot.Hashes.Sha1 -and $null -ne $Megabase -and -not $NoMegabase) {
                    $sha1ByPath[$path] = $snapshot.Hashes.Sha1
                }
                continue
            }
            $stream = [IO.File]::Open($file.FullName, 'Open', 'Read', 'Read')
            if ('RainCheck.ArchiveIndicators+ReleaseDigests' -as [type]) {
                $digests = [RainCheck.ArchiveIndicators+ReleaseDigests]::Read($stream, ($null -ne $Megabase -and -not $NoMegabase))
                if ($archive.Sha256 -and $digests.Sha256 -ine $archive.Sha256) {
                    $result[$path] = 'Skipped because the file no longer matched the scan hash.'
                    continue
                }
                $byHash[$path] = $digests.Sha512
                if ($digests.Sha1) { $sha1ByPath[$path] = $digests.Sha1 }
                continue
            }
            $sha256 = [Security.Cryptography.SHA256]::Create()
            $sha512 = [Security.Cryptography.SHA512]::Create()
            if ($null -ne $Megabase -and -not $NoMegabase) { $sha1 = [Security.Cryptography.SHA1]::Create() }
            $buffer = [byte[]]::new(65536)
            $remaining = $stream.Length
            while ($remaining -gt 0 -and ($count = $stream.Read($buffer, 0, [int][Math]::Min($remaining, $buffer.Length))) -gt 0) {
                [void]$sha256.TransformBlock($buffer, 0, $count, $null, 0)
                [void]$sha512.TransformBlock($buffer, 0, $count, $null, 0)
                if ($sha1) { [void]$sha1.TransformBlock($buffer, 0, $count, $null, 0) }
                $remaining -= $count
            }
            [void]$sha256.TransformFinalBlock($buffer, 0, 0)
            [void]$sha512.TransformFinalBlock($buffer, 0, 0)
            $original = [BitConverter]::ToString($sha256.Hash).Replace('-', '')
            if ($remaining -or $stream.ReadByte() -ne -1 -or ($archive.Sha256 -and $original -ine $archive.Sha256)) {
                $result[$path] = 'Skipped because the file no longer matched the scan hash.'
                continue
            }
            $byHash[$path] = [BitConverter]::ToString($sha512.Hash).Replace('-', '').ToLowerInvariant()
            if ($sha1) {
                [void]$sha1.TransformFinalBlock($buffer, 0, 0)
                $sha1ByPath[$path] = [BitConverter]::ToString($sha1.Hash).Replace('-', '').ToLowerInvariant()
            }
        } catch {
            $result[$path] = 'Unavailable because the file could not be verified.'
        } finally {
            if ($stream) { $stream.Dispose() }
            if ($sha256) { $sha256.Dispose() }
            if ($sha512) { $sha512.Dispose() }
            if ($sha1) { $sha1.Dispose() }
        }
    }
    $hashes = @(if (-not $NoModrinth) { $byHash.Values | Sort-Object -Unique })
    for ($offset = 0; $offset -lt $hashes.Count; $offset += 50) {
        $batch = @($hashes | Select-Object -Skip $offset -First 50)
        try {
            $response = Invoke-RestMethod -UseBasicParsing -Method Post -TimeoutSec 5 -MaximumRedirection 0 -ErrorAction Stop `
                -Uri 'https://api.modrinth.com/v2/version_files' -UserAgent 'raincakecat/rain-check (+https://ss.raincakecat.com/)' `
                -ContentType 'application/json' -Body (@{ hashes = $batch; algorithm = 'sha512' } | ConvertTo-Json -Compress)
            if ($null -eq $response -or $response -isnot [pscustomobject]) { throw 'Unexpected Modrinth response' }
            foreach ($hash in $batch) {
                $version = $response.PSObject.Properties[$hash].Value
                if (-not $version) { $releaseByHash[$hash] = 'No published release matched this file hash.'; continue }
                $matchingFile = $version.files | Where-Object { $_.hashes.sha512 -ieq $hash } | Select-Object -First 1
                if (-not $matchingFile -or $version.project_id -cnotmatch '^[A-Za-z0-9]{1,32}$' -or
                    $version.id -cnotmatch '^[A-Za-z0-9]{1,32}$') {
                    $releaseByHash[$hash] = 'Unavailable because Modrinth returned an unverifiable match.'
                    continue
                }
                $name = [string]$version.version_number -replace '[\x00-\x1f\x7f|]', ' '
                if ($name.Length -gt 120) { $name = $name.Substring(0, 120) }
                $releaseByHash[$hash] = "Exact release match ($name) | https://modrinth.com/project/$($version.project_id)/version/$($version.id)"
            }
        } catch {
            foreach ($hash in $batch) { $releaseByHash[$hash] = 'Lookup unavailable (Modrinth request failed).' }
            break
        }
    }
    foreach ($path in $byHash.Keys) {
        $status = $releaseByHash[$byHash[$path]]
        $result[$path] = if ($NoModrinth) { 'Skipped by scan options.' } elseif ($status) { $status } else { 'Skipped after a Modrinth request failed.' }
    }
    if ($null -ne $Megabase -and -not $Offline) {
        $megabaseResults = if (-not $NoMegabase -and $sha1ByPath.Count) { Get-MegabaseHashEvidence @($sha1ByPath.Values | Sort-Object -Unique) }
        foreach ($path in $result.Keys) {
            $Megabase[$path] = if ($NoMegabase) { 'Skipped by scan options.' }
                elseif ($sha1ByPath.ContainsKey($path) -and $megabaseResults[$sha1ByPath[$path]]) { $megabaseResults[$sha1ByPath[$path]] }
                else { 'Lookup unavailable.' }
        }
    }
    return $result
}

function Get-MegabaseHashEvidence([string[]]$Hashes) {
    $results = @{}
    Add-Type -AssemblyName System.Net.Http
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds(5)
    $client.MaxResponseContentBufferSize = 64KB
    [void]$client.DefaultRequestHeaders.TryAddWithoutValidation('User-Agent', 'raincakecat/rain-check')
    try {
        for ($offset = 0; $offset -lt $Hashes.Count; $offset += 12) {
            $pending = @{}
            foreach ($hash in ($Hashes | Select-Object -Skip $offset -First 12)) {
                if ($hash -cmatch '^[a-f0-9]{40}$') { $pending[$hash] = $client.GetAsync("https://megabase.vercel.app/api/query?hash=$hash") }
            }
            $unavailable = 0
            foreach ($hash in $pending.Keys) {
                $response = $null
                try {
                    $response = $pending[$hash].GetAwaiter().GetResult()
                    if (-not $response.IsSuccessStatusCode) { throw 'HTTP error' }
                    $info = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
                    if ($info.error -eq $true -and $info.message -eq 'Mod not found') {
                        $results[$hash] = 'No database match.'
                    } elseif (($null -eq $info.error -or $info.error -eq $false) -and $info.data.name -is [string] -and $info.data.name.Trim()) {
                        $name = $info.data.name -replace '[\p{C}|]', ' '
                        $results[$hash] = 'SHA-1 database match (' + $name.Substring(0,[Math]::Min(100,$name.Length)) + ').'
                    } else { throw 'Unexpected response' }
                } catch {
                    $unavailable++
                    $results[$hash] = 'Lookup unavailable.'
                } finally { if ($response) { $response.Dispose() } }
            }
            if ($unavailable -eq $pending.Count) { break }
        }
    } finally { $client.Dispose() }
    return $results
}

function Wait-ScanProcess($Process,[int]$Timeout,[int]$Percent,[string]$Activity) {
    if (-not $interactive) { return $Process.WaitForExit($Timeout) }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $remaining = [Math]::Max(0,$Timeout - [int]$clock.ElapsedMilliseconds)
        if ($Process.WaitForExit([Math]::Min(500,$remaining))) { return $true }
        if (-not $remaining) { return $false }
        Show-ScanStatus $Percent "$Activity | $([int]$clock.Elapsed.TotalSeconds)s"
    }
}

function Get-TicketModuleLabelEvidence([string[]]$Evidence) {
    $prefix = 'Related module labels | '
    $recovered = [Collections.Generic.List[string]]::new()
    $otherLabels = [Collections.Generic.List[string]]::new()
    foreach ($row in ($Evidence | Where-Object { $_ -like "$prefix*" } | Sort-Object -Unique)) {
        foreach ($label in ($row.Substring($prefix.Length) -split '(?<=\]); ')) {
            if ($label -match ', (?:constant|rolling) XOR\]$') { $recovered.Add($label) }
            else { $otherLabels.Add($label) }
        }
    }
    $labels = @($recovered.ToArray() + $otherLabels.ToArray() | Select-Object -Unique)
    if ($labels.Count) { $prefix + ($labels -join '; ') }
}

function Get-ReportSection([string[]]$Lines, [string]$Heading) {
    for ($start = 0; $start + 1 -lt $Lines.Count; $start++) {
        if ($Lines[$start] -ne $Heading -or $Lines[$start + 1] -notmatch '^(?:-{3,}|={3,})$') { continue }
        for ($index = $start + 2; $index -lt $Lines.Count; $index++) {
            if ($index + 1 -lt $Lines.Count -and $Lines[$index] -match '^[A-Za-z]' -and
                $Lines[$index + 1] -match '^(?:-{3,}|={3,})$') { break }
            $Lines[$index]
        }
        break
    }
}

function Get-BanServerLabel([string]$Endpoint) {
    if (-not $Endpoint) { return 'Server unknown' }
    $hostName = $Endpoint
    $port = $null
    if ($Endpoint -match '^\[(?<host>[a-f0-9:.]+)\](?::(?<port>\d{1,5}))?$' -or
        $Endpoint -match '^(?<host>[^:]+):(?<port>\d{1,5})$') {
        $hostName = $Matches.host
        $port = $Matches.port
        if ($port -and ([int]$port -lt 1 -or [int]$port -gt 65535)) { return 'Server unknown' }
    }
    $hostName = $hostName.TrimEnd('.').ToLowerInvariant()
    $address = $null
    if ([Net.IPAddress]::TryParse($hostName,[ref]$address)) {
        if ($address.IsIPv4MappedToIPv6) { $address = $address.MapToIPv4() }
        $octets = $address.GetAddressBytes()
        if ([Net.IPAddress]::IsLoopback($address) -or $address.IsIPv6LinkLocal -or
            ($octets.Length -eq 16 -and ($octets[0] -band 254) -eq 252) -or
            ($octets.Length -eq 4 -and ($octets[0] -in 0,10,127 -or
                ($octets[0] -eq 192 -and $octets[1] -eq 168) -or
                ($octets[0] -eq 172 -and $octets[1] -in 16..31) -or
                ($octets[0] -eq 169 -and $octets[1] -eq 254) -or
                ($octets[0] -eq 100 -and $octets[1] -in 64..127)))) { return 'Private server' }
        $hostName = $address.ToString()
    } elseif ($hostName -notmatch '^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$' -or
        $hostName -match '\.(?:local|lan|internal|home|localhost|home\.arpa)$') { return 'Private server' }
    if ($port -and $port -ne '25565') {
        if ($hostName.Contains(':')) { return ('[{0}]:{1}' -f $hostName,$port) }
        return ('{0}:{1}' -f $hostName,$port)
    }
    $name = switch ($hostName) {
        'mc.hypixel.net' { 'Hypixel' }
        'play.pvplegacy.net' { 'PvP Legacy' }
        'mcpvp.club' { 'PvP Club' }
        { $_ -in 'stray.gg','eu.stray.gg','as.stray.gg' } { 'Stray PvP' }
        { $_ -in 'minemen.club','na.minemen.club','eu.minemen.club','as.minemen.club' } { 'Minemen Club' }
        'donutsmp.net' { 'DonutSMP' }
        'hoplite.gg' { 'Hoplite' }
        'play.mccisland.net' { 'MCC Island' }
        'play.cubecraft.net' { 'CubeCraft' }
    }
    if ($name) { "$name ($hostName)" } else { $hostName }
}

function Read-BanTextComponent([string]$Json) {
    if ($Json.Length -gt 4096) { return '' }
    try { $component = ConvertFrom-Json -InputObject $Json -ErrorAction Stop } catch { return '' }
    $text = [Text.StringBuilder]::new()
    $budget = @{ Nodes = 0 }
    function Add-BanComponentText($Node, [int]$Depth) {
        $budget.Nodes++
        if ($null -eq $Node -or $Depth -gt 12 -or $budget.Nodes -gt 64 -or $text.Length -ge 1024) { return }
        if ($Node -is [string]) {
            [void]$text.Append($Node.Substring(0,[Math]::Min($Node.Length,1024-$text.Length)))
            return
        }
        if ($Node -is [array]) {
            foreach ($child in $Node) { Add-BanComponentText $child ($Depth + 1) }
            return
        }
        if ($Node -isnot [pscustomobject]) { return }
        if ($Node.text -is [string]) { Add-BanComponentText $Node.text ($Depth + 1) }
        elseif ($Node.translate -is [string] -and $Node.translate -cmatch '^[a-z0-9_.-]{1,100}$') {
            Add-BanComponentText $Node.translate ($Depth + 1)
            foreach ($argument in $Node.with) {
                Add-BanComponentText ' ' ($Depth + 1)
                Add-BanComponentText $argument ($Depth + 1)
            }
        }
        foreach ($child in $Node.extra) { Add-BanComponentText $child ($Depth + 1) }
    }
    Add-BanComponentText $component 0
    return ($text.ToString() -replace '\r\n|[\r\n]',' | ')
}

function Format-DownloadProvenance([string[]]$Lines) {
    $inZone = $false
    $zone = $null
    $hosts = @{}
    foreach ($line in $Lines) {
        if ($line -match '^\s*\[([^\]]+)\]\s*$') { $inZone = $Matches[1] -eq 'ZoneTransfer'; continue }
        if (-not $inZone) { continue }
        if (-not $zone -and $line -match '^\s*ZoneId\s*=\s*([0-4])\s*$') { $zone = $Matches[1]; continue }
        if ($line -notmatch '^\s*(HostUrl|ReferrerUrl)\s*=\s*(.{1,2048})$') { continue }
        $field = $Matches[1]
        $uri = $null
        if ([uri]::TryCreate($Matches[2],[UriKind]::Absolute,[ref]$uri) -and $uri.Scheme -in 'http','https') {
            $site = switch -Regex ($uri.IdnHost) {
                '(^|\.)modrinth\.(com|net)$' { 'Modrinth'; break }
                '(^|\.)(curseforge\.com|forgecdn\.net)$' { 'CurseForge'; break }
                '(^|\.)(github\.com|githubusercontent\.com)$' { 'GitHub'; break }
            }
            if ($site -and -not $hosts[$field]) { $hosts[$field] = $site }
        }
    }
    if ($null -eq $zone) { return }
    $provider = @($hosts['HostUrl'],$hosts['ReferrerUrl'] | Where-Object { $_ } | Select-Object -Unique) -join ', '
    if (-not $provider) { $provider = 'unrecognized or absent' }
    "Download metadata | Zone $zone | Provider: $provider (recorded by Windows)"
}

function Get-CurseForgeDownloadId([string[]]$Lines) {
    foreach ($line in $Lines) {
        if ($line -notmatch '^\s*(?:HostUrl|ReferrerUrl)\s*=\s*(.{1,2048})$') { continue }
        $url = $null
        if (-not [uri]::TryCreate($Matches[1], [UriKind]::Absolute, [ref]$url) -or $url.Scheme -ne 'https') { continue }
        if ($url.Host -in 'curseforge.com','www.curseforge.com' -and $url.AbsolutePath -match '^/minecraft/[^/]+/[^/]+/files/([1-9]\d{0,8})/?$') {
            return $Matches[1]
        }
        if ($url.Host -in 'edge.forgecdn.net','media.forgecdn.net','mediafilez.forgecdn.net' -and
            $url.AbsolutePath -match '^/files/([1-9]\d{0,5})/(\d{1,3})/[^/]+$') {
            return $Matches[1] + ([int]$Matches[2]).ToString('D3')
        }
    }
}

function Get-CurseForgeReleaseEvidence([object[]]$Archives, [string]$ApiKey) {
    $result = @{}
    $candidates = @($Archives | Where-Object { $_.Id -match '^[1-9]\d{0,8}$' } | Select-Object -First 30)
    if (-not $candidates.Count -or $Offline) { return $result }
    $response = $null
    if ($ApiKey) {
        try {
            $ids = @($candidates.Id | Sort-Object -Unique | ForEach-Object { [int]$_ })
            $response = Invoke-RestMethod -UseBasicParsing -Method Post -TimeoutSec 5 -MaximumRedirection 0 -ErrorAction Stop `
                -Uri 'https://api.curseforge.com/v1/mods/files' -Headers @{'x-api-key'=$ApiKey} -ContentType 'application/json' `
                -Body (@{fileIds=$ids} | ConvertTo-Json -Compress)
        } catch {}
    }
    $remaining = 128MB
    foreach ($item in $candidates) {
        if (-not $ApiKey) { $result[$item.Path] = "Release $($item.Id) referenced (API key unavailable)."; continue }
        if (-not $response) { $result[$item.Path] = 'Lookup unavailable.'; continue }
        $release = $response.data | Where-Object { [string]$_.id -ceq [string]$item.Id -and $_.gameId -eq 432 } | Select-Object -First 1
        $expected = $release.hashes | Where-Object { $_.algo -eq 1 -and $_.value -match '^[a-f0-9]{40}$' } | Select-Object -First 1
        if (-not $expected) { $result[$item.Path] = "Release $($item.Id) has no usable SHA-1."; continue }
        $stream = $null
        try {
            $file = Get-Item -LiteralPath $item.Path -Force
            if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsupported file' }
            $stream = [IO.File]::Open($file.FullName, 'Open', 'Read', 'Read')
            $length = $stream.Length
            if ($length -gt $remaining) { $result[$item.Path] = 'Skipped after reaching the hashing limit.'; continue }
            $remaining -= $length
            if (-not $item.Sha256 -or (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ine $item.Sha256) {
                $result[$item.Path] = 'Skipped because the file no longer matched the scan hash.'
                continue
            }
            $stream.Position = 0
            $hash = (Get-FileHash -InputStream $stream -Algorithm SHA1).Hash
            $result[$item.Path] = if ($hash -ieq $expected.value -and $length -eq $release.fileLength) {
                "Published release $($item.Id) matched by SHA-1 and size."
            } else { "File differs from referenced release $($item.Id)." }
        } catch { $result[$item.Path] = 'Local file could not be verified.' }
        finally { if ($stream) { $stream.Dispose() } }
    }
    return $result
}

function Get-IcueProfileEvidence([IO.FileInfo]$File) {
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.MaxCharactersInDocument = 2MB
    $document = [Xml.XmlDocument]::new()
    $document.XmlResolver = $null
    $reader = [Xml.XmlReader]::Create($File.FullName, $settings)
    try { $document.Load($reader) } finally { $reader.Dispose() }
    if ($document.DocumentElement.Name -cne 'cereal' -or -not $document.SelectSingleNode('/cereal/*/profile')) {
        throw 'Unsupported iCUE profile structure.'
    }
    $types = @{}
    foreach ($node in $document.SelectNodes('/cereal//polymorphic_name')) {
        if ($node.InnerText -cnotin 'MacroAction','KeyboardMacroActionEvent','DelayMacroActionEvent') { continue }
        $id = 0L
        if ([long]::TryParse($node.ParentNode.polymorphic_id,[ref]$id) -and $id -ge 2147483648 -and $id -le 4294967295) {
            $types[($id -band 2147483647)] = $node.InnerText
        }
    }
    $rows = [Collections.Generic.List[string]]::new()
    foreach ($data in $document.SelectNodes('/cereal/*/profile//ptr_wrapper/data[events]')) {
        $action = $data.ParentNode.ParentNode
        $id = 0L
        if (-not [long]::TryParse($action.polymorphic_id,[ref]$id) -or $id -lt 0 -or $id -gt 4294967295 -or
            $types[($id -band 2147483647)] -cne 'MacroAction') { continue }
        $keys = 0
        $delays = 0
        $events = $data.SelectNodes('events/*')
        if ($events.Count -gt 4096) { continue }
        foreach ($event in $events) {
            $eventId = 0L
            if (-not [long]::TryParse($event.polymorphic_id,[ref]$eventId) -or $eventId -lt 0 -or $eventId -gt 4294967295) { continue }
            $kind = $types[($eventId -band 2147483647)]
            if ($kind -ceq 'KeyboardMacroActionEvent' -and $event.SelectSingleNode("ptr_wrapper/data[sub='KeyPress']/keys/*")) { $keys++ }
            if ($kind -ceq 'DelayMacroActionEvent' -and $event.SelectSingleNode('ptr_wrapper/data/delay[number(.) > 0]')) { $delays++ }
        }
        if ($keys -lt 2 -or -not $delays) { continue }
        $binding = if ($action.Name -ceq 'first') { $action.ParentNode.SelectSingleNode('second/key | second/first') }
        $assignment = if ($binding -and $binding.InnerText -cmatch '^[A-Za-z0-9_+-]{1,40}$') { "saved assignment $($binding.InnerText)" }
            else { 'assignment unverified' }
        $mode = $data.SelectSingleNode('base/repeatOptions/repeatMode')
        $repeat = if ($mode -and $mode.InnerText -cmatch '^[A-Za-z]{1,30}$') { "repeat mode $($mode.InnerText)" } else { 'repeat mode unavailable' }
        $rows.Add("Corsair iCUE saved macro | $keys keyboard presses | $delays delay events | $repeat | $assignment")
        if ($rows.Count -ge 24) { break }
    }
    $rows.ToArray()
}

function Get-PuloverMacroDetails([string]$Text) {
    $groups = @([regex]::Split($Text, '(?im)(?=^\uFEFF?\[PMC Code v[\d.]+\]\|)') | Select-Object -First 24)
    foreach ($group in $groups) {
        if ($group -notmatch '(?i)^\uFEFF?\[PMC Code v[\d.]+\]\|([^|\r\n]*)\|([^|\r\n]*)\|') { continue }
        $binds = @($Matches[1],$Matches[2] | Where-Object { $_ -match '^[+!^#~*$<>]*[A-Za-z0-9_]{1,24}$' } | Select-Object -Unique)
        $steps = @(foreach ($line in ($group -split '\r?\n' | Select-Object -First 1024)) {
            if ($line -match '(?i)^\d+\|[^|]*\|[^|]*\|\d+\|(\d{1,8})\|(Click|MouseClick|Send(?:Input|Event|Play|Raw)?|ControlSend(?:Raw)?|Sleep)\|') {
                $action = $Matches[2]
                if ($action -eq 'Sleep') { "$action $($Matches[1]) ms" } else { $action }
            }
        })
        if (@($steps -notmatch '^Sleep ').Count -lt 2) { continue }
        $binding = if ($binds.Count) { ' | Saved bind: ' + ($binds -join ', ') } else { '' }
        'Pulover Macro Creator saved input sequence' + $binding + ' | ' + (($steps | Select-Object -First 10) -join ' -> ') +
            $(if ($steps.Count -gt 10) { ' ...' } else { '' })
    }
}

function Merge-BanLogCopies($Records) {
    $copies = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($ban in ($Records | Sort-Object @{Expression={ $_.Source -match '[\\/]\$Recycle\.Bin[\\/]' }},Debug,Source)) {
        if (-not $ban.CopyKey -or $ban.AccountSources.Count -ne 1) {
            $ban
            continue
        }
        $account = @($ban.AccountSources.Keys)[0].ToLowerInvariant()
        $key = "$account|$($ban.CopyKey)"
        if ($copies.ContainsKey($key)) {
            $primary = $copies[$key]
            if ($ban.Source -ne $primary.Source) { [void]$primary.OtherSources.Add($ban.Source) }
        } else {
            $copies.Add($key,$ban)
            $ban
        }
    }
}

function Format-BanAccount($Ban) {
    if (-not $Ban.AccountSources.Count) { return 'Account unknown' }
    $accounts = @($Ban.AccountSources.Keys | Sort-Object)
    if ($accounts.Count -eq 1) {
        $ign = $accounts[0]
        return "Session account: $ign | $($Ban.AccountSources[$ign])"
    }
    $evidence = foreach ($ign in $accounts) { "$ign at $($Ban.AccountSources[$ign])" }
    "Account ambiguous | $($evidence -join ' | ')"
}

function Get-NativeStringReview([string]$Path, [long]$MaxBytes, [switch]$RequireHash, [switch]$SampleSections, [switch]$RecheckHash) {
    $stream = $null
    try {
        $file = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            return [pscustomobject]@{ Status='Linked or non-file path'; Bytes=0 }
        }
        $stream = [IO.File]::Open($file.FullName, 'Open', 'Read', 'Read')
        $recheckDigest = $null
        if ($RecheckHash -and $stream.Length -le 512MB) {
            $recheckDigest = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash
            $stream.Position = 0
        }
        $sampled = $stream.Length -gt $MaxBytes
        if ($sampled -and (-not $SampleSections -or $MaxBytes -lt 64KB)) {
            return [pscustomobject]@{ Status='File or remaining byte limit reached'; Bytes=0; Hash=$recheckDigest }
        }
        $reader = [IO.BinaryReader]::new($stream,[Text.Encoding]::UTF8,$true)
        try {
            $header = $reader.ReadBytes(64)
            if ($header.Length -lt 64 -or [BitConverter]::ToUInt16($header,0) -ne 0x5A4D) {
                return [pscustomobject]@{ Status='Not a supported PE image'; Bytes=$header.Length; Hash=$recheckDigest }
            }
            $pe = [BitConverter]::ToInt32($header,60)
            if ($pe -lt 64 -or $pe -gt $stream.Length - 4) {
                return [pscustomobject]@{ Status='Not a supported PE image'; Bytes=$header.Length; Hash=$recheckDigest }
            }
            $stream.Position = $pe
            if ($reader.ReadUInt32() -ne 0x4550) {
                return [pscustomobject]@{ Status='Not a supported PE image'; Bytes=68; Hash=$recheckDigest }
            }
            if ($sampled) {
                $review = [RainCheck.ArchiveIndicators]::InspectNativeSectionSample($stream,$pe,[int][Math]::Min(4MB,$MaxBytes-68))
                $bytesRead = 68 + $review.SampleBytes
            } else {
                $stream.Position = 0
                $bytes = $reader.ReadBytes([int]$stream.Length)
                $bytesRead = 68 + $bytes.Length
                if ($bytes.Length -ne $stream.Length) { return [pscustomobject]@{ Status='File changed while reading'; Bytes=$bytesRead } }
                $review = [RainCheck.ArchiveIndicators]::InspectNativeStrings($bytes)
            }
        } finally { $reader.Dispose() }
        $digest = $recheckDigest
        $signature = $null
        if (-not $sampled -and ($review.Hits.Length -or $review.InputImports.Length -or ($RequireHash -and $review.Status -eq 'Inspected'))) {
            if (-not $digest) {
                $hasher = [Security.Cryptography.SHA256]::Create()
                try { $digest = [BitConverter]::ToString($hasher.ComputeHash($bytes)).Replace('-','') } finally { $hasher.Dispose() }
            }
            if ($windowsHost) {
                try { $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName -ErrorAction Stop } catch {}
            }
        }
        [pscustomobject]@{
            Status=$review.Status; Bytes=$bytesRead; Limited=$review.Limited; Sampled=$sampled; Hits=$review.Hits; InputImports=$review.InputImports
            NamedPipeImports=$review.NamedPipeImports
            Hash=$digest; Signer=$signature.SignerCertificate.Subject; Signature=if ($signature) { [string]$signature.Status } else { 'Unavailable' }
        }
    } catch { [pscustomobject]@{ Status='File unreadable'; Bytes=0 } }
    finally { if ($stream) { $stream.Dispose() } }
}

function Format-NativeStringReview([string]$Path, $Result) {
    if (-not ($Result.Hits.Count -or $Result.InputImports.Count)) { return }
    $reasons = @($Result.Hits | ForEach-Object Family)
    if ($Result.InputImports.Count) {
        $reasons += if ($Result.NamedPipeImports.Count) { 'Possible Minecraft input automation with named-pipe IPC' }
        else { 'Possible Minecraft input automation' }
    }
    "$Path | Review: $(@($reasons | Sort-Object -Unique) -join ', ')"
    if ($Result.Sampled) { '  Coverage: Partial PE section sample. Full-file SHA-256 and signature were skipped.' }
    else { "  File SHA-256: $($Result.Hash) | Signature: $($Result.Signature)" }
    if ($Result.Signer) { "  Signer: $($Result.Signer -replace '[\p{C}]',' ')" }
    if ($Result.InputImports.Count) {
        "  Evidence: Minecraft string and USER32 imports $($Result.InputImports -join ', ')"
        if ($Result.NamedPipeImports.Count) {
            "  Evidence: Named-pipe imports in the same executable: $($Result.NamedPipeImports -join ', ')"
            '  Review lead only. The scanner did not establish that pipe messages trigger inputs or that the program ran.'
        } else {
            '  Review the code path to establish whether the program sends input to Minecraft.'
        }
    }
    foreach ($group in ($Result.Hits | Group-Object Family,Text,Encoding)) {
        $hit = $group.Group | Where-Object CodeReference -ge 0 | Sort-Object DecodedReference -Descending | Select-Object -First 1
        if (-not $hit) { $hit = $group.Group[0] }
        $reference = if ($hit.DecodedReference) { ' | Decoded x64 entry-block reference at file offset 0x{0:X}' -f $hit.CodeReference }
            elseif ($hit.CodeReference -ge 0) { ' | Possible x64 code reference at file offset 0x{0:X}' -f $hit.CodeReference }
            else { '' }
        $copies = if ($group.Count -gt 1) { " | $($group.Count) occurrences" } else { '' }
        '  {0} | 0x{1:X} | {2} | {3}{4}{5}' -f $hit.Text,$hit.Offset,$hit.Section,$hit.Encoding,$copies,$reference
    }
}

function Get-ImportedNativeStrings([string]$Path, [string]$ExpectedHash, [string]$HelperSample) {
    if (-not $ExpectedHash) { 'Imported strings skipped because the selected file could not be verified.'; return }
    $stream = $null
    $reader = $null
    try {
        $file = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            'Imported strings require a regular, local JSON file.'
            return
        }
        $stream = [IO.File]::Open($file.FullName,'Open','Read','Read')
        if ($stream.Length -gt 8MB) { 'Imported strings exceed the 8 MiB limit.'; return }
        $reader = [IO.StreamReader]::new($stream)
        $report = $reader.ReadToEnd() | ConvertFrom-Json -ErrorAction Stop
        $modernReport = $report.metadata.version -match '^v?4\.[0-9]+(?:\.[0-9]+)?(?:[a-z0-9.+-]{0,18})$'
        $verifiedLegacyReport = $HelperSample -and $report.metadata.version -match '^v?3\.2\.\d{1,3}(?:-0-g[a-f0-9]{7,40})?$' -and
            $report.metadata.file_path -ieq $HelperSample
        if ((-not $modernReport -and -not $verifiedLegacyReport) -or -not $report.strings -or
            ($modernReport -and $report.metadata.sha256 -notmatch '^[a-fA-F0-9]{64}$')) {
            'Unsupported FLOSS report. External imports require FLOSS 4 JSON with a sample SHA-256.'
            return
        }
        if ($modernReport -and $report.metadata.sha256 -ine $ExpectedHash) {
            'Imported strings not attributed. The declared sample SHA-256 differs from the scanned file.'
            return
        }
        if ($modernReport) { "Imported FLOSS $($report.metadata.version) | Declared sample SHA-256 matches $ExpectedHash" }
        else { "Local FLOSS $($report.metadata.version) | Verified input snapshot SHA-256 $ExpectedHash" }
        if ($HelperSample) { 'Recovered by the verified local helper. Static review evidence.' }
        else { 'Imported results are reviewer-supplied static evidence.' }
        $hits = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $examined = 0
        foreach ($kind in 'decoded_strings','stack_strings','tight_strings') {
            foreach ($entry in $report.strings.$kind) {
                $examined++
                if ($examined -gt 10000 -or $hits.Count -ge 40) { break }
                if ($entry.string -isnot [string] -or $entry.string.Length -gt 1024) { continue }
                foreach ($label in [RainCheck.ArchiveIndicators]::FindImportedNativeLabels($entry.string)) {
                    $address = if ($entry.decoding_routine -is [int] -or $entry.decoding_routine -is [long]) {
                        ' | Decoder image address 0x{0:X}' -f $entry.decoding_routine
                    } elseif ($entry.function -is [int] -or $entry.function -is [long]) {
                        ' | Function image address 0x{0:X}' -f $entry.function
                    } else { '' }
                    $row = "  Imported $($kind.Replace('_strings','')) string | $label$address"
                    if ($hits.Add($row)) { $row }
                    if ($hits.Count -ge 40) { break }
                }
            }
        }
        if ($examined -gt 10000 -or $hits.Count -ge 40) { 'Imported string review reached its inspection limit.' }
        if (-not $hits.Count) { 'No matching gameplay labels in the imported strings inspected.' }
    } catch { 'FLOSS JSON could not be read.' }
    finally {
        if ($reader) { $reader.Dispose() }
        elseif ($stream) { $stream.Dispose() }
    }
}

function Invoke-NativeFloss([string]$Path, [string]$ExpectedHash) {
    if (-not $windowsHost) { 'Local FLOSS execution is available on Windows only.'; return }
    if (-not $ExpectedHash) { 'Deep recovery skipped because the file hash is unavailable.'; return }
    $toolStream = $null
    $source = $null
    $process = $null
    $started = $false
    $timeoutSeconds = if ($InspectNativeFile) { 60 } else { 15 }
    $scratch = $null
    $snapshot = $null
    $jsonPath = $null
    try {
        $tool = Get-Item -LiteralPath $NativeFlossTool -Force -ErrorAction Stop
        if ($tool.PSIsContainer -or ($tool.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            $tool.FullName -notmatch '^[A-Z]:\\[^|\p{C}:]+\.exe$' -or $tool.Length -gt 256MB -or
            [RainCheck.ArchiveIndicators]::LocalDirectoryTarget($tool.DirectoryName) -ine $tool.DirectoryName) {
            'FLOSS helper must be a regular local Windows executable within the size limit.'
            return
        }
        $toolStream = [IO.File]::Open($tool.FullName,'Open','Read','Read')
        if ((Get-FileHash -InputStream $toolStream -Algorithm SHA256).Hash -ine $NativeFlossSha256) {
            'FLOSS helper SHA-256 verification failed.'
            return
        }
        $source = [IO.File]::Open($Path,'Open','Read','Read')
        if ($source.Length -gt 16MB -or (Get-FileHash -InputStream $source -Algorithm SHA256).Hash -ine $ExpectedHash) {
            'Deep recovery skipped because the selected file changed or exceeds the size limit.'
            return
        }
        $source.Position = 0
        $scratch = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('RainCheckNative-' + [guid]::NewGuid().ToString('N'))))
        $snapshot = Join-Path $scratch.FullName 'sample.dll'
        $jsonPath = Join-Path $scratch.FullName 'result.json'
        $destination = [IO.File]::Open($snapshot,'CreateNew','Write','None')
        try { $source.CopyTo($destination) } finally { $destination.Dispose() }
        $source.Dispose()
        $source = $null
        $startInfo = [Diagnostics.ProcessStartInfo]::new()
        $startInfo.FileName = $tool.FullName
        $startInfo.WorkingDirectory = $scratch.FullName
        $startInfo.Arguments = '-q -j "' + $snapshot + '"'
        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
        $startInfo.EnvironmentVariables['FLOSS_LOAD_VIV_WORKSPACE'] = '0'
        $startInfo.EnvironmentVariables['FLOSS_SAVE_WORKSPACE'] = '0'
        $process = [Diagnostics.Process]::new()
        $process.StartInfo = $startInfo
        $started = $process.Start()
        if (-not $started) { 'FLOSS helper could not be started.'; return }
        $stdout = [RainCheck.ArchiveIndicators]::ReadBoundedNativeOutput($process.StandardOutput, 8MB)
        $stderr = [RainCheck.ArchiveIndicators]::ReadBoundedNativeOutput($process.StandardError, 64KB)
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while ($timer.Elapsed.TotalSeconds -lt $timeoutSeconds -and -not ($process.HasExited -and $stdout.IsCompleted -and $stderr.IsCompleted)) {
            if ($stdout.IsFaulted -or $stderr.IsFaulted) { 'FLOSS helper output exceeded the inspection limit or could not be read.'; return }
            [Threading.Thread]::Sleep(50)
        }
        if (-not ($process.HasExited -and $stdout.IsCompleted -and $stderr.IsCompleted)) { "FLOSS helper reached the $timeoutSeconds-second time limit."; return }
        if ($process.ExitCode -ne 0) { "FLOSS helper exited with code $($process.ExitCode)."; return }
        if ($stdout.IsFaulted -or $stderr.IsFaulted) { 'FLOSS helper output exceeded the inspection limit or could not be read.'; return }
        $json = $stdout.GetAwaiter().GetResult()
        if ([Text.Encoding]::UTF8.GetByteCount($json) -gt 8MB) { 'FLOSS helper JSON exceeds the 8 MiB limit.'; return }
        [IO.File]::WriteAllText($jsonPath,$json,[Text.UTF8Encoding]::new($false))
        "Local FLOSS helper SHA-256: $NativeFlossSha256"
        Get-ImportedNativeStrings $jsonPath $ExpectedHash -HelperSample $snapshot
    } catch { 'Local FLOSS helper unavailable.' }
    finally {
        if ($process) {
            if ($started) { try { if (-not $process.HasExited) { $process.Kill(); [void]$process.WaitForExit(1000) } } catch {} }
            $process.Dispose()
        }
        if ($source) { $source.Dispose() }
        if ($toolStream) { $toolStream.Dispose() }
        if ($scratch) {
            foreach ($ownedFile in $snapshot,$jsonPath) {
                if ($ownedFile -and [IO.File]::Exists($ownedFile)) { Remove-Item -LiteralPath $ownedFile -Force -ErrorAction SilentlyContinue }
            }
            try { $scratch.Delete() } catch {}
        }
    }
}

function ConvertTo-NativeAddress([string]$Address) {
    $value = [uint64]0
    if ($Address -match '^0x([0-9a-fA-F]{1,16})$' -and
        [uint64]::TryParse($Matches[1],[Globalization.NumberStyles]::AllowHexSpecifier,[Globalization.CultureInfo]::InvariantCulture,[ref]$value)) {
        return $value
    }
    if ($Address -match '^\d{1,20}$' -and [uint64]::TryParse($Address,[ref]$value)) { return $value }
}

function Read-NativeModuleHistory([string]$Path) {
    $intervals = @{}
    if (-not $Path) { return @{ Status='No module interval export supplied'; Intervals=$intervals } }
    try {
        $inputFile = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($inputFile.PSIsContainer -or ($inputFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $inputFile.Length -gt 2MB) {
            return @{ Status='Module interval export is linked, unsupported or above the 2 MiB limit'; Intervals=$intervals }
        }
        $rows = @(Import-Csv -LiteralPath $inputFile.FullName -ErrorAction Stop)
        $valid = 0
        $rowNumber = 0
        foreach ($row in ($rows | Select-Object -First 4096)) {
            $rowNumber++
            $guid = [guid]::Empty
            $from = [datetimeoffset]::MinValue
            $to = [datetimeoffset]::MinValue
            $culture = [Globalization.CultureInfo]::InvariantCulture
            $styles = [Globalization.DateTimeStyles]::None
            if (-not [guid]::TryParse([string]$row.ProcessGuid,[ref]$guid) -or $guid -eq [guid]::Empty -or
                $row.Path -notmatch '^[A-Z]:\\[^|\p{C}:]+\.dll$' -or
                $row.From -notmatch '(?:Z|[+-]\d\d:\d\d)$' -or $row.Until -notmatch '(?:Z|[+-]\d\d:\d\d)$' -or
                -not [datetimeoffset]::TryParse($row.From,$culture,$styles,[ref]$from) -or
                -not [datetimeoffset]::TryParse($row.Until,$culture,$styles,[ref]$to) -or $from -ge $to) { continue }
            $base = ConvertTo-NativeAddress $row.BaseAddress
            $size = ConvertTo-NativeAddress $row.ImageSize
            if (-not $base -or -not $size -or $size -gt 1GB) { continue }
            $key = $guid.ToString('D')
            if (-not $intervals[$key]) { $intervals[$key] = [Collections.Generic.List[object]]::new() }
            $intervals[$key].Add([pscustomobject]@{
                From=$from.UtcDateTime; Until=$to.UtcDateTime; Base=$base; Size=$size; Path=$row.Path; Row=$rowNumber
            })
            $valid++
        }
        @{ Status="$valid valid module interval rows of $($rows.Count) supplied (limit 4096)"; Intervals=$intervals }
    } catch { @{ Status='Supplied module interval export could not be read'; Intervals=@{} } }
}

function Resolve-NativeThreadAddress($Thread, $Intervals) {
    $address = ConvertTo-NativeAddress $Thread.Address
    $guid = [guid]::Empty
    if (-not $address -or -not [guid]::TryParse([string]$Thread.TargetGuid,[ref]$guid) -or -not $Thread.Game.Time) { return }
    $moment = $Thread.At.ToUniversalTime()
    $start = $Thread.Game.Time.ToUniversalTime()
    @($Intervals[$guid.ToString('D')]) | Where-Object {
        $_ -and $_.From -ge $start -and $_.From -le $moment -and $moment -lt $_.Until -and
            $address -ge $_.Base -and ($address - $_.Base) -lt $_.Size
    }
}

function New-HtmlScanReport([string]$Name, [string[]]$Lines, [string]$LogName, [string]$LogHash, [hashtable]$Evidence) {
    $encode = { param([string]$Value) [Net.WebUtility]::HtmlEncode($Value) }
    $findings = @($Evidence.Findings | Where-Object { $_ })
    $byId = @{}
    foreach ($finding in $findings) { $byId[$finding.Id] = $finding }
    $currentCount = @($findings | Where-Object { $_.Current }).Count
    $exactCount = @($findings | Where-Object { $_.ExactMatch }).Count
    $reviewCount = @($findings | Where-Object { -not $_.ExactMatch }).Count
    $timingLines = @(Get-ReportSection $Lines 'Scan timings')
    $bans = @($Evidence.Bans | Where-Object { $_ })
    $banAccounts = @(@(foreach ($ban in $bans) { $ban.AccountSources.Keys }) | Sort-Object -Unique)
    $banServers = @($bans | ForEach-Object { $_.Server } | Sort-Object -Unique)
    $copyControls = '<div class="copy-actions" data-enhanced hidden><button type="button" data-copy>Copy {0}</button> <button type="button" data-copy="full">Copy with full paths</button><span class="copy-status" role="status"></span></div>'
    $fileReference = {
        param([string]$Value)
        $Value -replace '^.*[\\/](?=[^\\/]+$)', ''
    }
    $sections = [ordered]@{}
    if ($Evidence.ContainsKey('Current')) { $sections.current = 'Current instance' }
    if ($Evidence.ContainsKey('Findings')) { $sections.findings = 'Flagged files' }
    if ($Evidence.ContainsKey('Mods')) { $sections.mods = 'Mods' }
    if ($Evidence.Accounts) { $sections.accounts = 'Minecraft accounts' }
    if ($Evidence.ContainsKey('Bans')) { $sections.bans = 'Bans' }
    $nativeLines = @(Get-ReportSection $Lines 'Native file review')
    $runtimeLines = @(Get-ReportSection $Lines 'Minecraft native runtime evidence')
    $inputTraceLines = @(Get-ReportSection $Lines 'Minecraft input trace')
    $verifiedStarts = @($nativeLines -match '^  Execution verified by matching SHA-256 and path \| Sysmon event 1, record ')
    $pathObservations = @($nativeLines -match '^  Running process observed \| PID ')
    $loadedFindings = @($findings | Where-Object Current -eq 'Loaded in current instance (class-load record)')
    $verifiedInputs = @($inputTraceLines -match '^Verified delivery \| Controlled test \| Minecraft PID \d+$')
    $unattributedInputs = @($inputTraceLines -match '^Sender unverified \| Synthetic input while Minecraft PID \d+ had foreground focus$')
    $executionPaths = @(foreach ($row in @($verifiedStarts) + @($pathObservations)) {
        if ($row -match '^\s*(.+) \| Executable path: (.+)$') {
            [pscustomobject]@{ Path=$Matches[2]; Record=$Matches[1] }
        }
    })
    $inputPaths = @($inputTraceLines -match '^  (?:Sender|Minecraft) executable path: ' | Sort-Object -Unique)
    $watch = $Evidence.Watch
    if ($watch) { $sections.watch = 'Windows live watch' }
    if ($Evidence.ContainsKey('MinecraftSessions')) { $sections.match = 'Minecraft session' }
    if ($nativeLines.Count) { $sections.native = 'Native file review' }
    if ($runtimeLines.Count) { $sections.runtime = 'Native runtime evidence' }
    if ($inputTraceLines.Count) { $sections.input = 'Input evidence' }
    $historyLines = @(foreach ($heading in 'Windows history','Windows service history','Windows system incidents','Minecraft crash reports','Scheduled tasks','Deleted files and Recycle Bin') {
        $rows = @(Get-ReportSection $Lines $heading)
        if ($rows.Count) { $heading; $rows; '' }
    })
    if ($historyLines -contains 'Windows history') { $sections.history = 'Windows history' }
    elseif ($historyLines -contains 'Minecraft crash reports') { $sections.history = 'Minecraft crash reports' }
    $coverage = @(foreach ($heading in 'Drive coverage','Scan coverage','Platform coverage','Coverage','Archive trace','Read issues') {
        $sectionLines = @(Get-ReportSection $Lines $heading)
        if ($sectionLines.Count) { $heading; $sectionLines; '' }
    })
    $coverageSummary = @($Lines | Where-Object { $_ -like 'Coverage: *' } | Select-Object -First 1)
    if ($coverageSummary.Count) { $coverage = $coverageSummary + @('') + $coverage }
    if ($coverage.Count -or $timingLines.Count) { $sections.coverage = 'Coverage' }
    if (-not ($Evidence.ContainsKey('Findings') -or $Evidence.Accounts -or $sections.Contains('bans') -or $sections.Contains('native'))) { $sections.diagnostic = 'Inspection details' }
    $style = @'
:root {
  color-scheme: dark;
  --page: #151515;
  --panel: #1d1d1d;
  --hover: #262626;
  --edge: #3b3b3b;
  --strong-edge: #777;
  --text: #ededed;
  --muted: #b4b4b4;
  --mono: ui-monospace, Consolas, "Liberation Mono", monospace;
}
* { box-sizing: border-box; }
[hidden] { display: none !important; }
html { scrollbar-gutter: stable; }
body { margin: 0; background: var(--page); color: var(--text); font: 15px/1.55 system-ui, sans-serif; }
a { color: inherit; text-underline-offset: .2em; }
a:hover { text-decoration-thickness: 2px; }
:focus-visible { outline: 2px solid #eee; outline-offset: 3px; }
.skip { position: absolute; top: -5rem; left: 1rem; padding: .5rem .75rem; background: var(--panel); }
.skip:focus { top: .75rem; }
.shell { max-width: 78rem; margin-inline: auto; padding-inline: clamp(1rem, 4vw, 3rem); }
.report { display: grid; grid-template-columns: 10rem minmax(0, 1fr); column-gap: clamp(1.4rem, 4vw, 3rem); }
header { grid-column: 1 / -1; display: flex; justify-content: space-between; align-items: baseline; flex-wrap: wrap; gap: .4rem 2rem; padding-block: 1.25rem .8rem; border-bottom: 1px solid var(--strong-edge); }
h1, h2, p { margin: 0; }
h1 { font-size: 1.5rem; font-weight: 650; line-height: 1.25; }
.meta { color: var(--muted); font: .75rem/1.65 var(--mono); }
.report-nav { position: sticky; top: .75rem; align-self: start; margin-top: 1.25rem; font-size: .8125rem; border-right: 1px solid var(--edge); padding-right: 1rem; z-index: 1; }
.report-nav .desktop-nav { display: grid; }
.report-nav .section-menu { display: none; }
.report-nav a { color: var(--muted); padding-block: .35rem; text-decoration: none; }
.report-nav a:hover, .report-nav a:focus-visible, .report-nav a[aria-current="page"] { color: var(--text); text-decoration: underline; }
.report-nav a[aria-current="page"] { font-weight: 650; }
.report-nav a[href="#top"] { display: none; }
html[data-navigation] .report-nav a[href="#top"] { display: inline-block; }
main { min-width: 0; padding-bottom: 1.65rem; }
section { margin-top: 1.4rem; scroll-margin-top: .85rem; }
h2 { font-size: 1.0625rem; font-weight: 650; line-height: 1.4; margin-bottom: .5rem; }
.section-heading { display: flex; align-items: baseline; justify-content: space-between; gap: .5rem; }
.section-heading p { color: var(--muted); font-size: .75rem; }
.current-row { display: flex; align-items: baseline; flex-wrap: wrap; gap: .15rem 1.1rem; font-size: .875rem; border-bottom: 1px solid var(--edge); padding-block: .16rem .65rem; }
.current-row .id { margin-inline-end: .35rem; }
.current-row a { overflow-wrap: anywhere; }
.current-row time { color: var(--muted); }
.watch-summary { margin-block: .35rem .55rem; }
.watch-download { margin-bottom: 1rem; }
.watch-timeline { list-style: none; padding: 0; margin-block: .5rem 1rem; }
.watch-timeline li { display: grid; grid-template-columns: minmax(10.5rem, 12.5rem) minmax(0, 1fr); gap: .15rem 1rem; padding: .65rem 0; border-bottom: 1px solid var(--edge); }
.watch-timeline .event-meta { color: var(--muted); font: .75rem/1.5 var(--mono); }
.watch-timeline .event-detail { display: block; font: .8125rem/1.5 var(--mono); overflow-wrap: anywhere; margin-top: .2rem; }
.watch-coverage { margin-block: 1rem; }
@media (max-width: 540px) {
  .watch-timeline li { grid-template-columns: minmax(0, 1fr); }
}
.overview { max-width: 48rem; }
.overview dt, .overview dd { padding-block: .35rem; border-bottom: 1px solid var(--edge); }
.overview dd { color: var(--text); }
.overview .note { margin-block: .55rem; }
.overview-verification { margin-block: 1.2rem .65rem; font-size: .95rem; }
.verification-paths { margin-top: .25rem; border: 0; }
.verification-paths li { overflow-wrap: anywhere; padding-block: .2rem; }
.status, .note { color: var(--muted); }
.note { font-size: .875rem; }
.ban-record { border-bottom: 1px solid var(--edge); padding-block: .8rem; overflow-wrap: anywhere; }
.ban-record h3, .ban-record p { margin: 0 0 .3rem; }
.mono, time, pre, .id { font-family: var(--mono); overflow-wrap: anywhere; }
time, .mono { font-size: .8125rem; }
.id { color: var(--muted); font-size: .75rem; }
.row { display: grid; grid-template-columns: 3.2rem minmax(0, 1.65fr) minmax(0, 1fr) minmax(0, .8fr) 1rem; align-items: baseline; gap: .3rem .65rem; padding: .5rem .75rem; }
.column-labels { border-block: 1px solid var(--edge); background: var(--panel); color: var(--muted); font-size: .75rem; }
details { border-bottom: 1px solid var(--edge); scroll-margin-top: 1rem; }
summary.row { list-style: none; cursor: pointer; overflow-wrap: anywhere; font-size: .8125rem; }
summary::-webkit-details-marker { display: none; }
summary:hover, details[open] > summary { background: var(--hover); }
summary:focus-visible { outline-offset: -2px; }
.caret::after { content: "+"; }
details[open] .caret::after { content: "\2212"; }
.finding-file { font-weight: 600; }
.finding-file small { display: block; color: var(--muted); font-size: .75rem; font-weight: 400; }
.evidence { padding: .75rem .85rem .95rem; background: var(--panel); border-top: 1px solid var(--edge); }
dl { margin: 0; display: grid; grid-template-columns: 7.65rem minmax(0, 1fr); row-gap: .32rem; column-gap: .8rem; }
dt { color: var(--muted); font-size: .8125rem; }
dd { margin: 0; font-size: .875rem; overflow-wrap: anywhere; }
pre { white-space: pre-wrap; margin: .75rem 0 0; padding-top: .65rem; border-top: 1px solid var(--edge); font-size: .8rem; }
.issue { font-weight: 650; }
footer { grid-column: 1 / -1; border-top: 1px solid var(--edge); padding-block: .75rem 1.5rem; color: var(--muted); font-size: .8125rem; }
@media (max-width: 715px) {
  .report { display: block; }
  .report-nav { top: 0; border: 0; border-bottom: 1px solid var(--edge); margin: 0; padding: .3rem 0; background: var(--page); }
  .report-nav .desktop-nav { display: flex; flex-wrap: wrap; gap: 0 .85rem; }
  html[data-navigation] .report-nav .desktop-nav { display: none; }
  html[data-navigation] .report-nav .section-menu { display: block; border: 0; }
  .section-menu summary { cursor: pointer; padding: .45rem .25rem; }
  .section-menu summary span { color: var(--muted); margin-inline-start: .45rem; }
  .section-menu div { display: flex; flex-wrap: wrap; gap: 0 1rem; padding-inline: .25rem; }
  section, .finding-list details { scroll-margin-top: 3.4rem; }
}
@media (max-width: 480px) {
  .column-labels { display: none; }
  .finding-list { border-top: 1px solid var(--edge); }
  .row { grid-template-columns: 2.5rem minmax(0, 1fr) 1rem; padding: .5rem 0; }
  .row .id { grid-column: 1; }
  .row .finding-file { grid-column: 2; }
  .row .caret { grid-column: 3; grid-row: 1; }
  .row .basis, .row .status { grid-column: 2; }
  .evidence { padding-inline: .65rem; }
  dl { grid-template-columns: minmax(0, 1fr); gap: .1rem; }
  dd { margin-bottom: .38rem; }
}
.evidence > pre:only-child { border: 0; padding-top: 0; margin: 0; }
.evidence:target { outline: 1px solid var(--strong-edge); outline-offset: -1px; }
.filter-bar { position: sticky; top: 0; z-index: 2; display: flex; flex-wrap: wrap; align-items: end; gap: .45rem .9rem; padding: .55rem 0; background: var(--page); border-bottom: 1px solid var(--edge); }
.filter-bar label { display: grid; min-width: 0; gap: .2rem; color: var(--muted); font-size: .75rem; }
.filter-bar .search { flex: 1 1 14rem; }
input, select, button { max-width: 100%; color: var(--text); background: var(--panel); border: 1px solid var(--strong-edge); border-radius: .2rem; padding: .35rem .55rem; font: inherit; }
button, select { cursor: pointer; }
button:hover { background: var(--hover); }
.filter-bar input[type="search"] { width: 100%; }
.filter-bar select { max-width: 14rem; }
.mod-activity { display: block; color: var(--muted); margin: .15rem 0 .3rem 1rem; }
.mod-verification { display: flex; flex-wrap: wrap; column-gap: .8rem; margin: .2rem 0 0 1rem; color: #79d49b; }
.mod-finding { display: block; margin: .2rem 0 0 1rem; }
.filter-bar button, .copy-actions { font-size: .8rem; }
.result-count { flex-basis: 100%; color: var(--muted); font-size: .8rem; }
.copy-actions { display: flex; flex-wrap: wrap; align-items: center; gap: .4rem .7rem; margin-top: .65rem; }
.copy-actions a { padding: .3rem; }
.ban-record dl { margin-top: .45rem; }
.ban-record summary { cursor: pointer; }
.ban-record details { margin-top: .4rem; border-bottom: 0; }
.finding-file small { overflow-wrap: anywhere; }
@media (min-width: 716px) { .finding-record { scroll-margin-top: 5.4rem; } }
.evidence .why { margin-bottom: .65rem; }
.evidence .why p { margin-top: .35rem; }
.evidence .why h3 { margin: 0; font-size: .9rem; }
.manual-copy { width: 100%; font: .8rem/1.4 var(--mono); background: var(--panel); color: var(--text); }
@media (max-width: 715px) {
  .report-nav { z-index: 3; }
  .filter-bar { position: static; }
}

.match-events { list-style: none; margin: 1rem 0; padding: 0; }
.match-events li { border-top: 1px solid var(--edge); padding: .65rem 0 .65rem .75rem; overflow-wrap: anywhere; }
.match-events time, .match-events small { display: block; color: var(--muted); }

'@
    $navigationScript = @'
(() => {
  const main = document.getElementById('main');
  const views = Array.from(main.children);
  const links = document.querySelectorAll('.report-nav a');
  const menu = document.querySelector('.section-menu');
  const menuLabel = menu.querySelector('summary span');
  const overview = document.getElementById('overview');
  let renderedHash;
  let scrollFrame;

  if ('scrollRestoration' in history) history.scrollRestoration = 'manual';
  document.documentElement.dataset.navigation = '';

  const filters = new Map();
  for (const bar of document.querySelectorAll('.filter-bar')) {
    const view = bar.closest('section');
    const inputs = Array.from(bar.querySelectorAll('input, select'));
    const rows = Array.from(view.querySelectorAll('[data-filter-row]'), row => ({
      row, search: row.textContent.toLowerCase()
    }));
    const count = bar.querySelector('.result-count');
    const empty = view.querySelector('.no-filter-results');
    function apply() {
      const terms = inputs.find(input => input.type === 'search').value.trim().toLowerCase().split(/\s+/).filter(Boolean);
      let shown = 0;
      for (const { row, search } of rows) {
        row.hidden = !terms.every(term => search.includes(term)) || inputs.some(input => {
          const value = input.value;
          switch (input.name) {
            case 'category': return value && !row.dataset.category.split(' ').includes(value);
            case 'account': return value && !row.dataset.accounts.split(' ').includes(value);
            case 'server': return value && value !== row.dataset.server;
            case 'from': return value && (!row.dataset.date || row.dataset.date < value);
            case 'to': return value && (!row.dataset.date || row.dataset.date > value);
            default: return false;
          }
        });
        if (!row.hidden) shown++;
      }
      count.textContent = shown + ' of ' + rows.length + ' shown';
      empty.hidden = shown !== 0;
    }
    const reset = () => { for (const input of inputs) input.value = ''; };
    filters.set(view.id, { apply, reset, inputs });
    bar.addEventListener('input', apply);
    bar.addEventListener('change', apply);
    bar.querySelector('[data-clear]').addEventListener('click', () => { reset(); apply(); inputs[0].focus(); });
    apply();
  }
  for (const control of document.querySelectorAll('[data-enhanced]')) control.hidden = false;

  function showView(moveFocus, topOnly = false) {
    cancelAnimationFrame(scrollFrame);
    renderedHash = location.hash;
    let id = renderedHash.slice(1);
    try { id = decodeURIComponent(id); } catch {}
    const target = document.getElementById(id);
    const finding = target && target.classList.contains('evidence') ? target.closest('details') : null;
    const candidate = target && target.closest('section');
    const selected = views.includes(candidate) ? candidate : overview;
    for (const view of views) view.hidden = view !== selected;
    for (const link of links) {
      if (link.hash === '#' + selected.id) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    }
    const heading = selected.querySelector('h2');
    menuLabel.textContent = heading.textContent;
    menu.open = false;
    if (finding && !topOnly) {
      if (finding.hidden) {
        const filter = filters.get('findings');
        filter.reset();
        filter.apply();
      }
      finding.open = true;
      if (moveFocus) finding.querySelector('summary').focus({ preventScroll: true });
    } else {
      if (moveFocus) {
        heading.tabIndex = -1;
        heading.focus({ preventScroll: true });
      }
    }
    const scrollToView = () => {
      if (finding && !topOnly) finding.scrollIntoView({ block: 'start', behavior: 'instant' });
      else window.scrollTo({ top: 0, left: 0, behavior: 'instant' });
    };
    scrollToView();
    scrollFrame = requestAnimationFrame(scrollToView);
  }

  function selectText(text, parent) {
    const field = document.createElement('textarea');
    field.className = 'manual-copy';
    field.readOnly = true;
    field.rows = 5;
    field.setAttribute('aria-label', 'Evidence text to copy');
    field.value = text;
    parent.after(field);
    field.focus();
    field.select();
    return field;
  }

  async function copyText(button) {
    const parent = button.closest('[data-copy-scope]');
    const source = parent.querySelector(button.dataset.copy === 'full' ? '[data-full-copy]' : '[data-short-copy]');
    const summary = button.dataset.copy === 'full' && parent.querySelector('summary.row');
    const lines = summary ? [
      summary.querySelector('.id').textContent + ' | ' + summary.querySelector('.finding-file').firstChild.textContent,
      ...Array.from(parent.querySelectorAll('[data-copy-heading]'), node => node.textContent)
    ] : [];
    lines.push(source.textContent.trim());
    const text = lines.filter(Boolean).join('\n');
    const notice = button.closest('.copy-actions').querySelector('.copy-status');
    parent.querySelector('.manual-copy')?.remove();
    try {
      await navigator.clipboard.writeText(text);
      notice.textContent = 'Copied.';
    } catch {
      const field = selectText(text, button.closest('.copy-actions'));
      let copied = false;
      try { copied = document.execCommand('copy'); } catch {}
      if (copied) {
        field.remove();
        button.focus({ preventScroll: true });
      }
      notice.textContent = copied ? 'Copied.' : 'Text selected. Use your copy shortcut.';
    }
  }

  document.addEventListener('click', event => {
    const copy = event.target.closest('button[data-copy]');
    if (copy) { copyText(copy); return; }
    const link = event.target.closest('a[href^="#"]');
    if (menu.open && !menu.contains(event.target)) menu.open = false;
    if (!link || event.defaultPrevented || event.button !== 0 ||
        event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    if (link.hash === '#main') {
      event.preventDefault();
      cancelAnimationFrame(scrollFrame);
      main.focus();
      return;
    }
    if (link.hash === '#top') {
      event.preventDefault();
      showView(true, true);
      return;
    }
    event.preventDefault();
    if (link.hash !== location.hash) {
      try { history.pushState(null, '', link.hash); }
      catch { location.hash = link.hash; }
    }
    if (link.dataset.filter) {
      const filter = filters.get('findings');
      if (filter) {
        filter.reset();
        filter.inputs.find(input => input.name === 'category').value = link.dataset.filter;
        filter.apply();
      }
    }
    showView(true);
  });
  menu.addEventListener('keydown', event => {
    if (event.key === 'Escape' && menu.open) {
      menu.open = false;
      menu.querySelector('summary').focus({ preventScroll: true });
    }
  });
  const restore = () => {
    if (renderedHash !== location.hash) showView(true);
  };
  window.addEventListener('popstate', restore);
  window.addEventListener('hashchange', restore);
  window.addEventListener('pageshow', () => showView(false));
  showView(false);
})();
'@
    $navigationScript = ($navigationScript -replace '\r\n', "`n")
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $scriptHash = [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($navigationScript))) }
    finally { $sha.Dispose() }
    $navLinks = @(
        '<a href="#overview">Overview</a>'
        foreach ($id in $sections.Keys) { '<a href="#{0}">{1}</a>' -f $id,$sections[$id] }
        if (-not $sections.Contains('diagnostic')) { '<a href="#output">Full scan output</a>' }
        '<a href="#top">Back to top</a>'
    )
    $currentText = if ($Evidence.CurrentStatus) { $Evidence.CurrentStatus }
        else { $Evidence.Current | Select-Object -Skip 2 | Where-Object { $_.Trim() } | Select-Object -First 1 }
    $priorityCoverage = @($historyLines | Where-Object {
        $_ -match '^(?:Windows (?:BAM|Prefetch):|NTFS USN Journal:|Sysmon history|Amcache:|Storage removal history:)'
    })
    $limits = @((@($priorityCoverage) + @($coverage | Where-Object { $_ -notlike 'Coverage: *' })) | Where-Object {
        $_ -match '(?i)unavailable|declined|denied|could not|missing|incomplete|[1-9]\d* skipped|not checked: (?!none\b)\S'
    } | Select-Object -Unique -First 6)
    $markup = @(
        '<!doctype html>'
        '<html lang="en"><head><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<meta name="color-scheme" content="dark">'
        ('<meta http-equiv="Content-Security-Policy" content="default-src ''none''; script-src ''sha256-{0}''; style-src ''unsafe-inline''; base-uri ''none''; form-action ''none''">' -f $scriptHash)
        ('<title>{0}</title><style>{1}</style></head><body>' -f (& $encode $Name),$style)
        '<a class="skip" href="#main">Skip to results</a>'
        '<div class="shell report"><header>'
        ('<h1>{0}</h1><p class="meta">{1}</p></header>' -f (& $encode $Name),(& $encode $scanDate))
        '<nav class="report-nav" aria-label="Report sections">'
        '<div class="desktop-nav">'
        $navLinks
        '</div><details class="section-menu"><summary>Sections <span>Overview</span></summary><div>'
        $navLinks
        '</div></details>'
        '</nav><main id="main" tabindex="-1">'
        '<section id="overview" class="overview" data-copy-scope><h2>Overview</h2><dl>'
        '<dt>Scan date</dt><dd class="mono">{0}</dd>' -f (& $encode $scanDate)
        if ($sections.Contains('current')) {
            '<dt><a href="#current">Current instance</a></dt><dd>{0}<br>{1} flagged file groups linked to this session</dd>' -f (& $encode $currentText),$currentCount
        }
        if ($sections.Contains('findings')) {
            '<dt><a href="#findings">Flagged files</a></dt><dd><a href="#findings" data-filter="exact">{0} exact file matches</a> | <a href="#findings" data-filter="review">{1} to review</a></dd>' -f $exactCount,$reviewCount
        }
        if ($watch) {
            $watchSummary = if ($watch.Processes.Count) {
                if ($watch.Changes -eq 1) { '1 change observed.' } else { "$($watch.Changes) changes observed." }
            }
            elseif ($watch.Error) { 'Watch unavailable.' }
            else { 'No verified Minecraft process observed.' }
            '<dt><a href="#watch">Windows live watch</a></dt><dd>{0}</dd>' -f (& $encode $watchSummary)
        }
        if ($sections.Contains('bans')) {
            '<dt><a href="#bans">Bans</a></dt><dd>{0}</dd>' -f (& $encode $Evidence.BanCoverage)
        }
        if ($sections.Contains('accounts')) {
            $accountSummary = if ($Evidence.AccountSummary) { $Evidence.AccountSummary } else { 'View account records.' }
            '<dt><a href="#accounts">Minecraft accounts</a></dt><dd>{0}</dd>' -f (& $encode $accountSummary)
        }
        if ($sections.Contains('coverage')) {
            '<dt><a href="#coverage">Coverage</a></dt><dd>'
            if ($Evidence.ScanPrivileges) { '<p>{0}</p>' -f (& $encode $Evidence.ScanPrivileges) }
            if ($limits.Count) {
                foreach ($limit in $limits) { '<p>{0}</p>' -f (& $encode $limit.Trim()) }
            } else { 'View checked sources and scan limits.' }
            '</dd>'
        }
        if ($sections.Contains('diagnostic')) {
            $inspection = if ($Evidence.InspectionName) { $Evidence.InspectionName } else { 'View scan details.' }
            '<dt><a href="#diagnostic">Inspection details</a></dt><dd>{0}</dd>' -f (& $encode $inspection)
        }
        '</dl>'
        if ($sections.Contains('findings') -or $sections.Contains('input')) {
            $executionSummary = if ($verifiedStarts.Count) {
                '{0} SHA-256-matched launch {1}.' -f $verifiedStarts.Count, $(if ($verifiedStarts.Count -eq 1) { 'record' } else { 'records' })
            } else { 'No SHA-256-matched executable launch in the available evidence.' }
            if ($pathObservations.Count) {
                $executionSummary += ' Running processes were also observed by path. Their file identity is unverified.'
            }
            $modLoadSummary = if ($loadedFindings.Count -eq 1) { 'A JVM record links one flagged file group to a class loaded in the current instance.' }
                elseif ($loadedFindings.Count) { "JVM records link $($loadedFindings.Count) flagged file groups to classes loaded in the current instance." }
                else { 'No JVM class-load record for a flagged file in the current instance.' }
            $inputSummary = if ($verifiedInputs.Count) { 'Verified delivery in a controlled test.' } else { 'Input delivery unverified.' }
            if ($unattributedInputs.Count) { $inputSummary += ' Synthetic input was observed with Minecraft focused. Sender unverified.' }
            elseif (-not $inputTraceLines.Count) { $inputSummary += ' No live input trace in this report.' }
            '<h3 id="what-was-verified" class="overview-verification">What was verified</h3>'
            '<dl aria-labelledby="what-was-verified">'
            if ($sections.Contains('native')) { '<dt><a href="#native">Execution</a></dt>' } else { '<dt>Execution</dt>' }
            '<dd>{0}' -f (& $encode $executionSummary)
            if ($executionPaths.Count) {
                '<details class="verification-paths"><summary>Executable paths and records</summary><ul>'
                foreach ($item in $executionPaths) {
                    '<li><code>{0}</code><br><small>{1}</small></li>' -f (& $encode $item.Path),(& $encode $item.Record)
                }
                '</ul></details>'
            }
            '</dd>'
            if ($sections.Contains('current')) { '<dt><a href="#current">Mod load</a></dt>' } else { '<dt>Mod load</dt>' }
            '<dd>{0}' -f (& $encode $modLoadSummary)
            $loadedArchives = @($loadedFindings | ForEach-Object { $_.LoadedArchives } | Where-Object { $_ })
            if ($loadedArchives.Count) {
                '<details class="verification-paths"><summary>Loaded archive paths and records</summary><ul>'
                foreach ($item in $loadedArchives) {
                    '<li><code>{0}</code>' -f (& $encode $item.Path)
                    foreach ($record in $item.Records) { '<br><small>{0}</small>' -f (& $encode $record) }
                    '</li>'
                }
                '</ul></details>'
            }
            '</dd>'
            if ($sections.Contains('input')) { '<dt><a href="#input">Input delivery</a></dt>' } else { '<dt>Input delivery</dt>' }
            '<dd>{0}' -f (& $encode $inputSummary)
            if ($inputPaths.Count) {
                '<details class="verification-paths"><summary>Input trace paths</summary><ul>'
                foreach ($line in $inputPaths) { '<li><code>{0}</code></li>' -f (& $encode $line.Trim()) }
                '</ul></details>'
            }
            '</dd>'
            '</dl>'
            '<p class="note">Match use requires evidence from the match.</p>'
        }
        $summaryExcerpt = @(
            $Name
            "Scan date: $scanDate"
            if ($sections.Contains('current')) { "$currentCount flagged file groups linked to the current session" }
            if ($sections.Contains('findings')) { "$exactCount exact file matches | $reviewCount to review" }
            if ($executionSummary) {
                "Execution: $executionSummary"
                "Mod load: $modLoadSummary"
                "Input delivery: $inputSummary"
            }
            if ($sections.Contains('accounts')) { "Minecraft accounts: $accountSummary" }
            if ($sections.Contains('bans')) { $Evidence.BanCoverage }
            if ($limits.Count) { 'Some sources had limited coverage. See the Coverage section.' }
        ) -join "`n"
        '<pre data-short-copy hidden>{0}</pre>' -f (& $encode $summaryExcerpt)
        '<div class="copy-actions" data-enhanced hidden><button type="button" data-copy>Copy summary</button><span class="copy-status" role="status"></span></div>'
        '</section>'
        if ($sections.Contains('current')) {
            '<section id="current" tabindex="-1"><h2>Current instance</h2>'
            foreach ($line in ($Evidence.Current | Select-Object -Skip 2)) {
                if (-not $line.Trim()) { continue }
                if ($line -match '^(F\d+) \| ' -and $byId.ContainsKey($Matches[1])) {
                    $id = $Matches[1]
                    $parts = $line -split ' \| ', 3
                    '<div class="current-row"><span><span class="id">{0}</span> <a href="#{0}">{1}</a></span><span class="status">{2}</span></div>' -f
                        $id,(& $encode $parts[1]),(& $encode $parts[2])
                } else {
                    '<p class="note">{0}</p>' -f (& $encode $line.Trim())
                }
            }
            '</section>'
        }
        if ($sections.Contains('findings')) {
            '<section id="findings" tabindex="-1"><div class="section-heading"><h2>Flagged files</h2>'
            if ($findings.Count) { '<p>{0} file groups</p>' -f $findings.Count }
            '</div>'
            '<p class="note">File flags explain what matched on disk. Check the session column or runtime evidence for what was observed running or loaded.</p>'
            if ($findings.Count) {
                '<div class="filter-bar" role="group" aria-label="Filter findings" data-enhanced hidden>'
                '<label class="search">Search findings<input type="search" placeholder="File, mod ID, path, behavior"></label>'
                '<label>Evidence or status<select name="category"><option value="">All findings</option><option value="current">Linked to current session</option><option value="disabled">Disabled on disk</option><option value="exact">Exact file match</option><option value="review">Needs review</option></select></label>'
                '<button type="button" data-clear>Clear filters</button><p class="result-count" role="status"></p></div>'
                '<p class="note no-filter-results" hidden>No findings match these filters.</p>'
                '<div class="column-labels row" aria-hidden="true"><span>ID</span><span>File and suspected behavior</span><span>Evidence</span><span>Session</span></div>'
                '<div class="finding-list">'
                foreach ($finding in $findings) {
                    $categories = @(
                        if ($finding.Current) { 'current' }
                        if ($finding.Disabled) { 'disabled' }
                        if ($finding.ExactMatch) { 'exact' } else { 'review' }
                    ) -join ' '
                    $detail = ($finding.Details | Where-Object { $_ -notmatch '^\s*(?:Suspected cheat:|Why(?: \([^)]+\))?:|Evidence basis:|Runtime context:|Match use:)' } | ForEach-Object { $_ -replace '^  ', '' }) -join "`n"
                    $detail = $detail.TrimEnd()
                    $detailLines = @($finding.Details | ForEach-Object { $_.Trim() })
                    $suspected = @($detailLines | Where-Object { $_ -like 'Suspected cheat:*' } | Select-Object -First 1)
                    $why = @($detailLines | Where-Object { $_ -match '^Why(?: \([^)]+\))?:' })
                    $timestamp = @($detailLines | Where-Object { $_ -match '^(?:Last launch seen|Last listing for this mod ID): .*(?:log timestamp|archive date|file date)' } | Select-Object -First 1)
                    $ambiguous = @($detailLines | Where-Object { $_ -match 'shared by \d+ enabled archives|Shared game directory, possible PIDs' }).Count
                    $disk = if ($finding.Disabled) { '<small>Disabled on disk</small>' } else { '' }
                    $session = if ($finding.Current) { $finding.Current }
                        elseif ($ambiguous) { 'Session listing ambiguous' }
                        elseif ($timestamp.Count) { 'Earlier listing recorded' }
                        else { 'Session evidence unavailable' }
                    '<details class="finding-record" data-filter-row data-category="{0}" data-copy-scope><summary class="row"><span class="id">{1}</span><span class="finding-file">{2}<small data-copy-heading>{3}</small>{4}</span><span class="basis">{5}</span><span class="status">{6}</span><span class="caret" aria-hidden="true"></span></summary>' -f
                        $categories,$finding.Id,(& $encode $finding.Name),(& $encode ($suspected -join '')),$disk,(& $encode $finding.Headline),(& $encode $session)
                    '<div class="evidence" id="{0}" tabindex="-1">' -f $finding.Id
                    if ($finding.EvidenceSummary) {
                        '<div class="why"><h3>Evidence summary</h3>'
                        foreach ($line in $finding.EvidenceSummary) {
                            '<p data-copy-heading>{0}</p>' -f (& $encode $line)
                        }
                        '</div>'
                    }
                    if ($why.Count) {
                        '<div class="why"><h3>Why it matched</h3>'
                        foreach ($line in $why) {
                            '<p data-copy-heading>{0}</p>' -f (& $encode ($line -replace '^Why \(([^)]+)\):','$1:' -replace '^Why:\s*',''))
                        }
                        '</div>'
                    }
                    $excerpt = @(
                        "$($finding.Id) | $($finding.Name)"
                        $finding.TicketModuleEvidence
                        $suspected
                        $why
                        "Evidence: $($finding.Headline)"
                        $finding.EvidenceSummary
                        "Session: $session"
                        if ($finding.Disabled) { 'Disabled on disk' }
                        $timestamp
                        $detailLines | Where-Object { $_ -match '^Scan SHA-256: [A-Fa-f0-9]{64}$' }
                        foreach ($line in $detailLines) {
                            if ($line -match '^((?:Loader|Resource manager) listed ID [A-Za-z0-9_.:-]+): (.+)$') {
                                "$($Matches[1]): $(& $fileReference $Matches[2])"
                            }
                        }
                    ) -join "`n"
                    '<pre hidden data-short-copy>{0}</pre>' -f (& $encode $excerpt)
                    '<div class="copy-actions" data-enhanced hidden><button type="button" data-copy>Copy finding</button> <button type="button" data-copy="full">Copy with full paths</button><a href="#{0}">Link to finding</a><span class="copy-status" role="status"></span></div>' -f $finding.Id
                    '<pre data-full-copy>{0}</pre></div></details>' -f (& $encode $detail)
                }
                '</div>'
            } else {
                '<p class="note">No file findings in the inspected sources.</p>'
            }
            '</section>'
        }
        if ($sections.Contains('mods')) {
            '<section id="mods" tabindex="-1"><h2>Mods</h2>'
            '<p class="note">{0} mod files found in scanned instances. The list shows files on disk.</p>' -f $Evidence.Mods.Count
            if ($Evidence.Mods.Count) {
                $findingsByPath = [Collections.Generic.Dictionary[string,object]]::new($(if ($windowsHost) {
                    [StringComparer]::OrdinalIgnoreCase
                } else { [StringComparer]::Ordinal }))
                foreach ($finding in $findings) {
                    foreach ($path in $finding.Paths) { $findingsByPath[$path] = $finding }
                }
                '<div class="filter-bar" role="group" aria-label="Filter mods" data-enhanced hidden>'
                '<label class="search">Search mods<input type="search" placeholder="Name, mod ID, or path"></label>'
                '<label>Status<select name="category"><option value="">All mods</option><option value="flagged">Flagged</option><option value="unflagged">Unflagged</option><option value="disabled">Disabled</option></select></label>'
                '<span class="result-count" role="status"></span></div>'
                '<p class="no-filter-results" hidden>No mods match your search.</p>'
                $modOrder = @(
                    @{ Expression = { $findingsByPath.ContainsKey($_.File) }; Descending = $true }
                    @{ Expression = { [IO.Path]::GetFileName($_.File) } }
                    'File'
                )
                foreach ($mod in $Evidence.Mods | Sort-Object -Property $modOrder) {
                    $name = [IO.Path]::GetFileName($mod.File)
                    $finding = $null
                    $flagged = $findingsByPath.TryGetValue($mod.File, [ref]$finding)
                    $category = if ($flagged) { 'flagged' } else { 'unflagged' }
                    $summary = $name
                    $findingLabel = if ($flagged -and $finding.Headline) { $finding.Headline }
                        elseif ($flagged) { 'Needs review' } else { '' }
                    if ($name.EndsWith('.disabled', [StringComparison]::OrdinalIgnoreCase)) {
                        $category += ' disabled'
                        $summary += ' · Disabled on disk'
                    }
                    $ids = if ($mod.Ids.Count) { "Mod IDs: $($mod.Ids -join ', ')`n" } else { '' }
                    $activity = $mod.Activity
                    $details = "${ids}Instance: $($mod.Root)`nPath: $($mod.File)"
                    $details += "`nCurrent instance: $($activity.CurrentEvidence)`nLast seen in logs: $($activity.LastSeen)"
                    if ($activity.LastSource) { $details += "`n$($activity.LastSource)" }
                    $verificationLabels = @(foreach ($provider in 'Modrinth','Megabase') {
                        $catalog = $Evidence[$provider]
                        $status = if ($catalog -and $catalog.ContainsKey($mod.File)) { $catalog[$mod.File] }
                        if ($status) { $details += "`n${provider}: $status" }
                        if (($provider -eq 'Modrinth' -and $status -like 'Exact release match*') -or
                            ($provider -eq 'Megabase' -and $status -like 'SHA-1 database match*')) {
                            '<span>Verified on {0}</span>' -f $provider
                        }
                    })
                    $verification = if ($verificationLabels.Count) { '<small class="mod-verification">' + ($verificationLabels -join '') + '</small>' } else { '' }
                    $findingText = if ($findingLabel) { '<small class="mod-finding">' + (& $encode $findingLabel) + '</small>' } else { '' }
                    '<details data-filter-row data-category="{0}"><summary>{1}{2}{3}<small class="mod-activity">Current instance: {4} | Last seen in logs: {5}</small></summary><pre>{6}</pre>' -f
                        $category, (& $encode $summary), $verification, $findingText, (& $encode $activity.Current), (& $encode $activity.LastSeen), (& $encode $details)
                    if ($flagged) { '<p><a href="#{0}">View finding {0}</a></p>' -f (& $encode $finding.Id) }
                    '</details>'
                }
            }
            if ($Evidence.Modrinth) {
                $instancePaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                foreach ($mod in $Evidence.Mods) { [void]$instancePaths.Add($mod.File) }
                $loose = @($Evidence.Modrinth.Keys | Where-Object { -not $instancePaths.Contains($_) } | Sort-Object)
                if ($loose.Count) {
                    '<details><summary>Other discovered JARs ({0})</summary><pre>' -f $loose.Count
                    foreach ($path in $loose) {
                        & $encode "$path`nModrinth: $($Evidence.Modrinth[$path])`nMegabase: $($Evidence.Megabase[$path])`n`n"
                    }
                    '</pre></details>'
                }
            }
            '</section>'
        }
        if ($sections.Contains('accounts')) {
            '<section id="accounts" tabindex="-1"><h2>Minecraft accounts</h2><pre>{0}</pre></section>' -f
                (& $encode (($Evidence.Accounts | Select-Object -Skip 2) -join "`n").Trim())
        }
        if ($sections.Contains('bans')) {
            '<section id="bans" tabindex="-1"><h2>Bans</h2>'
            '<p class="note">{0}</p>' -f (& $encode $Evidence.BanCoverage)
            if ($bans.Count) {
                '<div class="filter-bar" role="group" aria-label="Filter bans" data-enhanced hidden>'
                '<label class="search">Search bans<input type="search" placeholder="Reason or message"></label>'
                '<label>Account<select name="account"><option value="">All accounts</option>'
                foreach ($account in $banAccounts) { '<option>{0}</option>' -f (& $encode $account) }
                if (@($bans | Where-Object { -not $_.AccountSources.Count }).Count) { '<option value="?">Account unknown</option>' }
                '</select></label><label>Server<select name="server"><option value="">All servers</option>'
                foreach ($server in $banServers) { '<option>{0}</option>' -f (& $encode $server) }
                '</select></label><label>From date<input name="from" type="date"></label><label>To date<input name="to" type="date"></label>'
                '<button type="button" data-clear>Clear filters</button><p class="result-count" role="status"></p></div>'
                '<p class="note no-filter-results" hidden>No ban messages match these filters.</p>'
            }
            foreach ($ban in $bans) {
                $kind = if ($ban.ChatNotice) { 'System chat notice' } else { 'Disconnect record' }
                $accounts = @($ban.AccountSources.Keys | Sort-Object)
                $accountLabel = switch ($accounts.Count) {
                    0 { 'Account unknown' }
                    1 { $accounts[0] }
                    default { "Account ambiguous ($($accounts -join ', '))" }
                }
                $accountKeys = if ($accounts.Count) { $accounts -join ' ' } else { '?' }
                $date = if ($ban.At -and $ban.At -ne [datetime]::MinValue) { $ban.At.ToString('yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture) } else { '' }
                '<article class="ban-record" data-copy-scope data-filter-row data-server="{0}" data-accounts="{1}" data-date="{2}"><h3>{0}</h3>' -f
                    (& $encode $ban.Server),(& $encode $accountKeys),$date
                '<dl><dt>Account</dt><dd>{0}</dd><dt>Time</dt><dd>{1}</dd><dt>Reason</dt><dd>{2}</dd></dl>' -f
                    (& $encode $accountLabel),(& $encode $ban.Time),(& $encode $ban.Reason)
                $accountSource = Format-BanAccount $ban
                $shortBan = "$($ban.Server) | $accountLabel | $($ban.Time)`n$($ban.Reason)`n$kind | $(& $fileReference $ban.Source)"
                $fullBan = "$($ban.Server) | $($ban.Time)`n$accountSource`n$($ban.Reason)`n$kind | $($ban.Source)"
                $otherSources = @($ban.OtherSources | Sort-Object)
                $sourceLabel = if ($otherSources.Count) { "Message and sources ($($otherSources.Count + 1))" } else { 'Message and source' }
                '<details><summary>{0}</summary><pre>{1}</pre><p class="note">{2}</p>' -f
                    $sourceLabel,(& $encode $ban.Message),(& $encode "$kind | $($ban.Source) | $accountSource")
                foreach ($source in $otherSources) {
                    '<p class="note">Copy | {0}</p>' -f (& $encode $source)
                    $fullBan += [Environment]::NewLine + "Copy | $source"
                }
                '</details>'
                '<pre data-short-copy hidden>{0}</pre><pre data-full-copy hidden>{1}</pre>' -f (& $encode $shortBan),(& $encode $fullBan)
                $copyControls -f 'ban'
                '</article>'
            }
            if ($bans.Count) { '<p class="note">Current ban status is unknown.</p>' }
            '</section>'
        }
        if ($sections.Contains('native')) {
            '<section id="native" tabindex="-1"><h2>Native file review</h2><pre>{0}</pre></section>' -f (& $encode ($nativeLines -join "`n").Trim())
        }
        if ($sections.Contains('watch')) {
            '<section id="watch" tabindex="-1"><h2>Windows live watch</h2>'
            $download = if ($Evidence.TimelineCsv) {
                '<p class="watch-download"><a href="{0}" download>Download timeline CSV</a></p>' -f (& $encode ([uri]::EscapeDataString($Evidence.TimelineCsv)))
            }
            if ($watch.Error) {
                '<p>Watch unavailable. {0}</p>' -f (& $encode $watch.Error)
                $download
            } elseif (-not $watch.Processes.Count) {
                '<p>No Minecraft Java process with a verified start time was observed.</p>'
                '<p class="note">{0} to {1}</p>' -f (& $encode (Format-LocalTimestamp $watch.Started)),(& $encode (Format-LocalTimestamp $watch.Ended))
                foreach ($note in (Get-LiveWatchNotes $watch)) { '<p class="note">{0}</p>' -f (& $encode $note) }
                $download
            } else {
                $changeLabel = if ($watch.Changes -eq 1) { 'change' } else { 'changes' }
                $processLabel = if ($watch.Processes.Count -eq 1) { 'process' } else { 'processes' }
                '<p class="watch-summary"><strong>{0} {1}</strong> observed across {2} Minecraft {3}.<br><span class="note">{4} to {5}</span></p>' -f
                    $watch.Changes,$changeLabel,$watch.Processes.Count,$processLabel,(& $encode (Format-LocalTimestamp $watch.Started)),(& $encode (Format-LocalTimestamp $watch.Ended))
                $download
                if (-not $watch.Events.Count) { '<p>No changes observed during the sampled window.</p>' }
                else {
                    '<ol class="watch-timeline" aria-label="Observed changes">'
                    foreach ($row in $watch.Events) {
                        '<li><span class="event-meta"><time datetime="{0}">{1}</time><br>PID {2}</span><span><strong>{3}</strong>' -f
                            $row.At.ToUniversalTime().ToString('o'),(& $encode (Format-LocalTimestamp $row.At)),$row.Pid,(& $encode $row.Action)
                        if ($row.Detail) { '<span class="event-detail">{0}</span>' -f (& $encode $row.Detail) }
                        '</span></li>'
                    }
                    '</ol>'
                }
                '<details class="watch-coverage"><summary>Scope and coverage</summary><ul>'
                foreach ($process in $watch.Processes) {
                    '<li>{0}</li>' -f (& $encode (Format-LiveWatchScope $process))
                }
                foreach ($row in $watch.Coverage) {
                    $detail = if ($row.Detail) { " | $($row.Detail)" } else { '' }
                    '<li>{0} | PID {1} | {2}</li>' -f (& $encode (Format-LocalTimestamp $row.At)),$row.Pid,(& $encode ($row.Action + $detail))
                }
                '</ul></details>'
                foreach ($note in (Get-LiveWatchNotes $watch)) { '<p class="note">{0}</p>' -f (& $encode $note) }
            }
            '</section>'
        }
        if ($sections.Contains('match')) {
            '<section id="match" tabindex="-1"><h2>Minecraft session</h2>'
            '<p>Rain Check uses the Minecraft process lifetime automatically. Time overlap alone cannot establish cheat activation or tie an external process to Minecraft.</p>'
            '<p class="note">Runtime lookback starts {0}. Other observations start {1}. Class logs record the JAR path at load time. The JAR bytes at that time are unverified.</p>' -f
                (& $encode (Format-LocalTimestamp $sessionEvidenceStart)),(& $encode (Format-LocalTimestamp $testWindow))
            if ($matchJvmLimited) { '<p class="note">JVM class-load attribution reached its retention limit.</p>' }
            if (-not $Evidence.MinecraftSessions.Count) { '<p>No Minecraft process lifetime could be established for these records.</p>' }
            foreach ($session in $Evidence.MinecraftSessions) {
                '<h3>{0}</h3><p>{1}</p>' -f (& $encode $session.Heading),(& $encode $session.Range)
                foreach ($group in $session.Groups) {
                    '<h4>{0} ({1})</h4>' -f (& $encode $group.Label),$group.Count
                    if (-not $group.Count) { '<p class="note">No retained records in this session.</p>'; continue }
                    if ($group.Count -gt $group.Rows.Count) {
                        '<p class="note">Showing {0} of {1} retained records.</p>' -f $group.Rows.Count,$group.Count
                    }
                    '<ul class="match-events">'
                    foreach ($entry in $group.Rows) {
                        $source = if ($entry.End) { "$($entry.Source) | Ended $(Format-LocalTimestamp $entry.End)" } else { $entry.Source }
                        $timing = if ($entry.At.ToUniversalTime() -lt $session.From) { ' | Started earlier; recorded lifetime overlaps' } else { '' }
                        '<li><time datetime="{0}">{1}{2}</time><strong>{3}</strong><div>{4}</div><small>{5}</small></li>' -f
                            $entry.At.ToUniversalTime().ToString('o'),(& $encode (Format-LocalTimestamp $entry.At)),(& $encode $timing),(& $encode $entry.Kind),(& $encode $entry.Subject),(& $encode $source)
                    }
                    '</ul>'
                }
            }
            '<h3>File flags</h3><p>These findings describe files on disk. The session records above show observed runtime activity.</p>'
            if ($Evidence.Findings.Count) { '<p><a href="#findings">Open flagged files ({0})</a></p>' -f $Evidence.Findings.Count }
            if ($Evidence.MacroFiles.Count) {
                '<details><summary>Macro file flags ({0})</summary><ul class="match-events">' -f $Evidence.MacroFiles.Count
                foreach ($file in $Evidence.MacroFiles) { '<li>{0}</li>' -f (& $encode $file) }
                '</ul></details>'
            }
            '</section>'
        }
        if ($sections.Contains('runtime')) {
            '<section id="runtime" tabindex="-1"><h2>Native runtime evidence</h2><pre>{0}</pre></section>' -f (& $encode ($runtimeLines -join "`n").Trim())
        }
        if ($sections.Contains('input')) {
            '<section id="input" tabindex="-1"><h2>Input evidence</h2>'
            foreach ($line in $inputTraceLines) {
                if ($line -match '^(Verified delivery|Sender unverified) \| (.+)$') {
                    '<h3>{0}</h3><p>{1}</p>' -f (& $encode $Matches[1]),(& $encode $Matches[2])
                } elseif ($line.Trim()) { '<p class="note">{0}</p>' -f (& $encode $line.Trim()) }
            }
            '</section>'
        }
        if ($sections.Contains('history')) {
            '<section id="history" tabindex="-1"><h2>{0}</h2><pre>{1}</pre></section>' -f (& $encode $sections.history),(& $encode ($historyLines -join "`n").Trim())
        }
        if ($sections.Contains('coverage')) {
            '<section id="coverage" tabindex="-1"><h2>Coverage</h2>'
            if ($coverage.Count) { '<pre>{0}</pre>' -f (& $encode ($coverage -join "`n").Trim()) }
            if ($timingLines.Count) { '<h3>Scan timings</h3><pre>{0}</pre>' -f (& $encode ($timingLines -join "`n").Trim()) }
            '</section>'
        }
        if ($sections.Contains('diagnostic')) {
            '<section id="diagnostic" tabindex="-1"><h2>Inspection details</h2><pre>{0}</pre></section>' -f (& $encode ($Lines -join "`n"))
        } else {
            '<section id="output"><h2>Full scan output</h2><pre>{0}</pre></section>' -f (& $encode ($Lines -join "`n"))
        }
        '</main><footer>'
        ('<div>{0}</div><div class="mono">Log SHA-256 {1}</div>' -f (& $encode $LogName),$LogHash)
        '<p>File and launch records describe what the scan could observe. Match use needs its own evidence.</p>'
        '</footer></div>'
        "<script>$navigationScript</script>"
        '</body></html>'
    )
    $markup -join "`n"
}

function Save-ScanReport([string]$ReportName, [string[]]$Report, [string[]]$ConsoleDetails, [hashtable]$LiveInstances, [hashtable]$HtmlEvidence = @{}) {
    Show-ScanStatus 99 'Saving report' -Stage
    if ($null -ne $LiveInstances) {
        $stillRunning = 0
        $Report += @(Get-LiveEndStatus $LiveInstances ([ref]$stillRunning))
        if ($LiveInstances.Count) {
            $ConsoleDetails += "Recheck    $stillRunning/$($LiveInstances.Count) original Minecraft processes still verified"
        }
    }
    if ($HtmlEvidence.ContainsKey('RecordedGameIntervals')) {
        $HtmlEvidence.MinecraftSessions = @(Get-MinecraftSessionEvidence $LiveInstances $HtmlEvidence.RecordedGameIntervals $HtmlEvidence.Watch)
        $Report += @(Get-MinecraftSessionReport $HtmlEvidence.MinecraftSessions)
    }
    Start-ScanPhase
    $Report += @(
        ''
        'Scan timings'
        '------------'
        foreach ($phase in $scanPhases.GetEnumerator()) { '{0} | {1:0.00}s' -f $phase.Key, $phase.Value.Elapsed.TotalSeconds }
        if ($CheatScan) { "Archive bytecode analyses reused | $($combatCacheStats.Hits)" }
        if ($CheatScan) { "Archive identity checks reused | $($archiveContentReuse.Hits)" }
        if ($Combined) { "Account logs reused | $reusedAccountLogs" }
        'Elapsed before writing report | {0:0.00}s' -f $elapsed.Elapsed.TotalSeconds
    )
    $encoding = [Text.UTF8Encoding]::new($false)
    $newline = [Environment]::NewLine
    $body = $encoding.GetBytes(($Report -join $newline) + $newline)
    $hashForName = [Security.Cryptography.SHA256]::Create()
    try {
        $contentHash = [BitConverter]::ToString($hashForName.ComputeHash($body)).Replace('-', '')
        $footerForName = $encoding.GetBytes("SHA-256 (report content): $contentHash$newline")
        $allReportBytes = [byte[]]::new($body.Length + $footerForName.Length)
        [Array]::Copy($body, 0, $allReportBytes, 0, $body.Length)
        [Array]::Copy($footerForName, 0, $allReportBytes, $body.Length, $footerForName.Length)
        $suffix = ([BitConverter]::ToString($hashForName.ComputeHash($allReportBytes)).Replace('-', '')).Substring(59, 5)
    } finally { $hashForName.Dispose() }
    [IO.Directory]::CreateDirectory($DownloadsDirectory) | Out-Null
    $index = 1
    while ($true) {
        $name = if ($index -eq 1) { "$ReportName - $suffix.log" } else { "$ReportName - $suffix ($index).log" }
        $path = Join-Path $DownloadsDirectory $name
        $htmlPath = [IO.Path]::ChangeExtension($path, '.html')
        $csvPath = [IO.Path]::ChangeExtension($path,'.timeline.csv')
        if ([IO.File]::Exists($htmlPath) -or ($WriteTimelineCsv -and [IO.File]::Exists($csvPath))) { $index++; continue }
        try {
            $output = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite)
            break
        } catch [IO.IOException] {
            if (-not [IO.File]::Exists($path)) { throw }
            $index++
        }
    }
    $sha256 = $null
    try {
        $sha256 = [Security.Cryptography.SHA256]::Create()
        $bodyFingerprint = [BitConverter]::ToString($sha256.ComputeHash($body)).Replace('-', '')
        $footer = $encoding.GetBytes("SHA-256 (report content): $bodyFingerprint$newline")
        $output.Write($body, 0, $body.Length)
        $output.Write($footer, 0, $footer.Length)
        $output.Position = 0
        $fingerprint = [BitConverter]::ToString($sha256.ComputeHash($output)).Replace('-', '')
    } finally {
        if ($sha256) { $sha256.Dispose() }
        $output.Dispose()
    }
    if ($windowsHost) { (Get-Item -LiteralPath $path).IsReadOnly = $true }
    else {
        & chmod 400 ([IO.Path]::GetFullPath($path))
        if ($LASTEXITCODE) { throw 'The report was saved, but its permissions could not be set.' }
    }
    if ($WriteTimelineCsv) {
        try {
            $csvText = ((Get-TimelineCsv) -join $newline) + $newline
            $csvStream = [IO.File]::Open($csvPath,'CreateNew','Write','None')
            try {
                $csvBytes = $encoding.GetBytes($csvText)
                $csvStream.Write($csvBytes,0,$csvBytes.Length)
            } finally { $csvStream.Dispose() }
            $HtmlEvidence.TimelineCsv = [IO.Path]::GetFileName($csvPath)
            Write-Output "Saved timeline CSV to $csvPath"
            if ($timeline.Count -gt 2048) { Write-Warning 'The timeline CSV contains the latest 2,048 test-window entries.' }
        } catch { Write-Warning 'The reports were saved. The timeline CSV could not be written.' }
    }
    $htmlSaved = $false
    $htmlTimer = [Diagnostics.Stopwatch]::StartNew()
    $htmlTemp = Join-Path $DownloadsDirectory ('.rain-check-report-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        $html = New-HtmlScanReport $ReportName $Report $name $fingerprint $HtmlEvidence
        [IO.File]::WriteAllText($htmlTemp, $html, $encoding)
        $htmlHash = (Get-FileHash -LiteralPath $htmlTemp -Algorithm SHA256).Hash
        if ($windowsHost) { (Get-Item -LiteralPath $htmlTemp).IsReadOnly = $true }
        else {
            & chmod 400 ([IO.Path]::GetFullPath($htmlTemp))
            if ($LASTEXITCODE) { throw 'HTML report permissions could not be set.' }
        }
        [IO.File]::Move($htmlTemp, $htmlPath)
        $htmlSaved = $true
    } catch {
        Write-Warning "The log was saved, but the HTML report could not be saved. $($_.Exception.Message)"
    } finally {
        if ([IO.File]::Exists($htmlTemp)) { Remove-Item -LiteralPath $htmlTemp -Force -ErrorAction SilentlyContinue }
    }
    $htmlTimer.Stop()
    if ($WriteReportManifest -and $htmlSaved) {
        $manifestPath = [IO.Path]::ChangeExtension($path,'.manifest.json')
        $manifestBody = [ordered]@{
            Schema = 'rain-check-report-pair/1'
            ScannerCommit = $ScannerCommit
            Files = @(
                [ordered]@{ Name = $name; Sha256 = $fingerprint }
                [ordered]@{ Name = [IO.Path]::GetFileName($htmlPath); Sha256 = $htmlHash }
            )
        } | ConvertTo-Json -Depth 3
        try {
            $manifestStream = [IO.File]::Open($manifestPath,'CreateNew','Write','None')
            try {
                $manifestBytes = $encoding.GetBytes($manifestBody + $newline)
                $manifestStream.Write($manifestBytes,0,$manifestBytes.Length)
            } finally { $manifestStream.Dispose() }
            Write-Output "Saved report manifest to $manifestPath"
        } catch { Write-Warning 'The reports were saved. The manifest could not be written.' }
    }
    Show-ScanStatus 100 'Scan complete' -Stage
    if ($interactive) { Write-Host '' }
    Write-Host ''
    foreach ($detail in $ConsoleDetails) { Write-Host "  $detail" }
    Write-Host ''
    Write-Output "Saved read-only report to $path"
    Write-Output "SHA-256 (report content): $bodyFingerprint"
    Write-Output "SHA-256: $fingerprint"
    if ($htmlSaved) {
        Write-Output "Saved read-only HTML report to $htmlPath"
        Write-Output "HTML SHA-256: $htmlHash"
        Write-Output ('HTML report generated and saved in {0:0.00}s' -f $htmlTimer.Elapsed.TotalSeconds)
    }
    if ($OpenDownloads -and -not $windowsHost) {
        $opener = if ($IsMacOS) { 'open' } else { 'xdg-open' }
        if ((Get-Command $opener -CommandType Application -ErrorAction SilentlyContinue) -and ($IsMacOS -or $env:DISPLAY -or $env:WAYLAND_DISPLAY)) {
            try { & $opener $DownloadsDirectory } catch { Write-Warning 'The report was saved, but Downloads could not be opened.' }
        }
    }
    if ($OpenDownloads -and $windowsHost) {
        try {
            $explorer = Join-Path $env:WINDIR 'explorer.exe'
            Start-Process -FilePath $explorer -ArgumentList ('/select,"{0}"' -f $path)
        } catch {
            Write-Warning 'The report was saved, but File Explorer could not be opened.'
        }
    }
}

$minecraft = @{}
$identityRecords = @{}
$launchRecords = @{}
$offlineLaunches = @{}
$uuidLaunches = @{}
$dateFormats = [string[]]@('yyyy-MM-dd', 'ddMMMyyyy')
$dateCulture = [Globalization.CultureInfo]::InvariantCulture
$issues = [System.Collections.Generic.List[string]]::new()
$systemDrives = @([IO.DriveInfo]::GetDrives())
function Get-WatchJavaIdentity($candidate) {
    $launch = Read-JavaLaunchArguments $candidate.CommandLine
    $launchTarget = [Array]::IndexOf($launch.Args,'--launchTarget')
    $entry = $launch.Args -cmatch $clientEntryPattern | Select-Object -First 1
    $vanillaDirectory = Get-LaunchGameDirectory $launch.Args
    $reason = if ($entry) { $entry } elseif (($launchTarget -ge 0 -and $launch.Args[$launchTarget + 1] -in 'forgeclient','neoforgeclient','fmlclient') -or
        ($launch.Args -cmatch '^--launchTarget=(?:forgeclient|neoforgeclient|fmlclient)$')) { 'Forge launch target' }
    elseif ($vanillaDirectory -and ($launch.Args -cmatch '^--username(?:=|$)') -and ($launch.Args -cmatch '^--version(?:=|$)') -and ($launch.Args -cmatch '^--(?:assetIndex|assetsDir)(?:=|$)')) { 'Minecraft client launch arguments' }
    else {
        try {
            $window = (Get-Process -Id $candidate.ProcessId -ErrorAction Stop).MainWindowTitle
            if ($window -match '^(?:Minecraft(?: Java Edition)?\s+\d+\.\d+|Lunar Client\s*(?:\(|\d))') { 'Minecraft game window' }
        } catch {}
    }
    if (-not $reason) { return }
    @{ Launch=$launch; Root=$vanillaDirectory; Reason=$reason }
}

function Get-LiveWatchInstances {
    $candidates = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction Stop)
    foreach ($candidate in $candidates) {
        if (-not $candidate.CreationDate) { continue }
        $identity = Get-WatchJavaIdentity $candidate
        if (-not $identity) { continue }
        $root = $identity.Root
        if ($identity.Reason -ceq 'com.moonsworth.lunar.genesis.Genesis') {
            foreach ($argument in $identity.Launch.Args) {
                if ($argument -cmatch '^-Dichor\.logsFile=(.+)$') {
                    $logPath = Get-LocalJavaPath $Matches[1].Replace('/','\')
                    if ($logPath -and [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($logPath)) -eq 'logs') {
                        $root = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($logPath))
                        break
                    }
                } elseif (-not $root -and $argument -cmatch '^-Dichor\.fabric\.localModPath=(.+)$') {
                    $modPath = Get-LocalJavaPath ($Matches[1].Replace('/','\').TrimEnd('\'))
                    if ($modPath -and [IO.Path]::GetFileName($modPath) -eq 'mods') { $root = [IO.Path]::GetDirectoryName($modPath) }
                }
            }
        }
        [pscustomobject]@{
            Pid=[int]$candidate.ProcessId; Start=[datetime]$candidate.CreationDate
            StartTolerance=[TimeSpan]::TicksPerMillisecond; Root=$root
        }
    }
}

function New-SyntheticInputObserver {
    if (-not ('RainCheck.SyntheticInputObserver' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace RainCheck {
    public sealed class SyntheticInputObserver : IDisposable {
        private delegate IntPtr Hook(int code, IntPtr message, IntPtr data);
        [StructLayout(LayoutKind.Sequential)]
        private struct Message {
            public IntPtr Window;
            public uint Id;
            public UIntPtr WParam;
            public IntPtr LParam;
            public uint Time;
            public int X, Y;
            public uint Private;
        }
        [DllImport("user32.dll")] private static extern IntPtr SetWindowsHookEx(int id, Hook hook, IntPtr module, uint thread);
        [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
        [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr message, IntPtr data);
        [DllImport("user32.dll")] private static extern bool PeekMessage(out Message message, IntPtr window, uint first, uint last, uint remove);
        [DllImport("user32.dll")] private static extern int GetMessage(out Message message, IntPtr window, uint first, uint last);
        [DllImport("user32.dll")] private static extern bool PostThreadMessage(uint thread, uint message, UIntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
        [DllImport("kernel32.dll")] private static extern uint GetCurrentThreadId();
        [DllImport("kernel32.dll", CharSet=CharSet.Unicode)] private static extern IntPtr GetModuleHandle(string name);

        public sealed class Observation {
            public int Pid, Keyboard, Mouse;
            public DateTime First, Last;
        public string MinecraftPath;
        }
        private readonly Dictionary<Tuple<int, long>, Observation> rows = new Dictionary<Tuple<int, long>, Observation>();
        private volatile Dictionary<int, long> targets = new Dictionary<int, long>();
        private readonly ManualResetEventSlim ready = new ManualResetEventSlim();
        private readonly Thread thread;
        private readonly Hook keyboard, mouse;
        private uint threadId;
        private volatile bool stopping;
        public bool Available { get; private set; }
        public bool Limited { get; private set; }

        public SyntheticInputObserver() {
            keyboard = (code, message, data) => Observe(code, message, data, true);
            mouse = (code, message, data) => Observe(code, message, data, false);
            thread = new Thread(Run) { IsBackground = true };
            thread.Start();
            if (!ready.Wait(3000)) Dispose();
        }
        public void SetTargets(Dictionary<int, long> value) { targets = value; }
        public Observation[] Results() {
            lock (rows) { return new List<Observation>(rows.Values).ToArray(); }
        }
        private void Run() {
            Message message;
            PeekMessage(out message, IntPtr.Zero, 0, 0, 0);
            threadId = GetCurrentThreadId();
            IntPtr module = GetModuleHandle(null);
            IntPtr keys = SetWindowsHookEx(13, keyboard, module, 0);
            IntPtr buttons = SetWindowsHookEx(14, mouse, module, 0);
            Available = keys != IntPtr.Zero && buttons != IntPtr.Zero;
            ready.Set();
            try {
                if (Available && !stopping) while (GetMessage(out message, IntPtr.Zero, 0, 0) > 0) {}
            } finally {
                if (keys != IntPtr.Zero) UnhookWindowsHookEx(keys);
                if (buttons != IntPtr.Zero) UnhookWindowsHookEx(buttons);
            }
        }
        private IntPtr Observe(int code, IntPtr message, IntPtr data, bool key) {
            int kind = message.ToInt32();
            bool down = key ? kind == 256 || kind == 260 : kind == 513 || kind == 516 || kind == 519 || kind == 523;
            if (code >= 0 && down && (Marshal.ReadInt32(data, key ? 8 : 12) & (key ? 16 : 1)) != 0) {
                int pid;
                long started;
                GetWindowThreadProcessId(GetForegroundWindow(), out pid);
                if (targets.TryGetValue(pid, out started)) {
                    try {
                        using (Process process = Process.GetProcessById(pid)) {
                            if (process.StartTime.ToUniversalTime().Ticks == started) {
                                lock (rows) {
                                    Observation row;
                                    var identity = Tuple.Create(pid, started);
                                    if (rows.TryGetValue(identity, out row) || rows.Count < 32) {
                                        DateTime now = DateTime.UtcNow;
                                        if (row == null) {
                                            row = new Observation { Pid = pid, First = now };
                                            try {
                                                ProcessModule image = process.MainModule;
                                                if (image != null) row.MinecraftPath = image.FileName;
                                            }
                                            catch (System.ComponentModel.Win32Exception) {} catch (InvalidOperationException) {}
                                            rows.Add(identity, row);
                                        }
                                        if (key) row.Keyboard++; else row.Mouse++;
                                        row.Last = now;
                                    } else Limited = true;
                                }
                            }
                        }
                    } catch (ArgumentException) {} catch (InvalidOperationException) {} catch (System.ComponentModel.Win32Exception) {}
                }
            }
            return CallNextHookEx(IntPtr.Zero, code, message, data);
        }
        public void Dispose() {
            stopping = true;
            if (thread.IsAlive && threadId != 0) PostThreadMessage(threadId, 18, UIntPtr.Zero, IntPtr.Zero);
            thread.Join(3000);
        }
    }
}
'@
    }
    [RainCheck.SyntheticInputObserver]::new()
}

function Start-LiveWatchWorker([int]$Seconds, [bool]$ObserveInput) {
    $helperNames = @('Get-LocalJavaPath','Read-JavaLaunchArguments','Get-LaunchGameDirectory','Get-WatchJavaIdentity',
        'Get-LiveWatchInstances','Get-LiveWatchSample','Compare-LiveWatchSnapshot','Add-LiveWatchObservation',
        'Add-LiveWatchExecutables','Invoke-LiveWatch','New-SyntheticInputObserver')
    $definitions = foreach ($name in $helperNames) {
        $function = Get-Command -Name $name -CommandType Function
        "function $name {$($function.Definition)}"
    }
    $worker = [powershell]::Create()
    $finish = [Threading.ManualResetEventSlim]::new($false)
    try {
        $bootstrap = {
            $windowsHost = $true
            $ErrorActionPreference = 'Stop'
            $native = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $executables = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $observer = $null
            if ($ObserveInput) { try { $observer = New-SyntheticInputObserver } catch {} }
            try { $watch = Invoke-LiveWatch $Seconds $Finish $native $executables $observer }
            finally { if ($observer) { $observer.Dispose() } }
            $inputTrace = if ($ObserveInput) {
                $rows = if ($observer -and $observer.Available) { @($observer.Results()) }
                [pscustomobject]@{
                    Rows = $rows
                    Coverage = if (-not $observer -or -not $observer.Available) { 'Synthetic input observation unavailable in this desktop session.' }
                        elseif ($observer.Limited) { 'Synthetic input observation reached its process limit.' }
                        elseif (-not $rows.Count) { 'No synthetic input was observed while an identified Minecraft window had focus.' }
                }
            }
            [pscustomobject]@{ Watch=$watch; Native=$native; Executables=$executables; InputTrace=$inputTrace }
        }
        $parameters = 'param($Seconds,$Finish,$clientEntryPattern,$javaOptionEndPattern,$localJavaDrives,$ObserveInput)'
        $workerScript = (@($parameters) + $definitions + @($bootstrap.ToString())) -join "`n"
        [void]$worker.AddScript($workerScript).AddArgument($Seconds).AddArgument($finish).AddArgument($clientEntryPattern).AddArgument($javaOptionEndPattern).AddArgument($localJavaDrives).AddArgument($ObserveInput)
        @{ Worker=$worker; Invocation=$worker.BeginInvoke(); Finish=$finish }
    } catch {
        $worker.Dispose()
        $finish.Dispose()
        throw
    }
}

if ($CheatScan) {
    if (-not ('RainCheck.JavaArguments' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace RainCheck {
    public static class JavaArguments {
        [DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CommandLineToArgvW(string command, out int count);
        [DllImport("kernel32.dll")]
        private static extern IntPtr LocalFree(IntPtr memory);

        public static string[] FromCommandLine(string command) {
            if (String.IsNullOrEmpty(command)) return new string[0];
            int count;
            IntPtr memory = CommandLineToArgvW(command, out count);
            if (memory == IntPtr.Zero) return new string[0];
            try {
                var args = new string[count];
                for (int i = 0; i < count; i++) args[i] = Marshal.PtrToStringUni(Marshal.ReadIntPtr(memory, i * IntPtr.Size));
                return args;
            } finally { LocalFree(memory); }
        }

        public static string[] FromArgumentFile(string text) {
            var args = new List<string>();
            var token = new StringBuilder();
            char quote = '\0';
            bool started = false;
            for (int i = 0; i < text.Length; i++) {
                char ch = text[i];
                if (quote != '\0') {
                    if (ch == quote) quote = '\0';
                    else if (ch == '\\' && i + 1 < text.Length) {
                        char escaped = text[++i];
                        if (escaped == '\r' || escaped == '\n') {
                            while (i + 1 < text.Length && Char.IsWhiteSpace(text[i + 1])) i++;
                        } else if (escaped == 'n') token.Append('\n');
                        else if (escaped == 'r') token.Append('\r');
                        else if (escaped == 't') token.Append('\t');
                        else if (escaped == 'f') token.Append('\f');
                        else token.Append(escaped);
                    } else token.Append(ch);
                } else if (ch == '"' || ch == '\'') {
                    quote = ch;
                    started = true;
                } else if (Char.IsWhiteSpace(ch) || ch == '#') {
                    if (started) { args.Add(token.ToString()); token.Clear(); started = false; }
                    if (ch == '#') while (i + 1 < text.Length && text[i + 1] != '\r' && text[i + 1] != '\n') i++;
                } else {
                    token.Append(ch);
                    started = true;
                }
            }
            if (quote != '\0') throw new FormatException("Unclosed Java argument-file quote.");
            if (started) args.Add(token.ToString());
            return args.ToArray();
        }
    }

    public static class ActiveLog {
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct Owner {
            public int Pid;
            public System.Runtime.InteropServices.ComTypes.FILETIME Start;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string App;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string Service;
            public uint Type, Status, Session;
            [MarshalAs(UnmanagedType.Bool)] public bool Restartable;
        }
        [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
        private static extern int RmStartSession(out uint session, int flags, StringBuilder key);
        [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
        private static extern int RmRegisterResources(uint session, uint files, string[] paths, uint apps, IntPtr appList, uint services, IntPtr serviceList);
        [DllImport("rstrtmgr.dll")]
        private static extern int RmGetList(uint session, out uint needed, ref uint count, [In, Out] Owner[] owners, ref uint reason);
        [DllImport("rstrtmgr.dll")]
        private static extern int RmEndSession(uint session);

        public static bool HeldByProcess(string path, int pid, long started) {
            uint session;
            if (RmStartSession(out session, 0, new StringBuilder(33)) != 0) return false;
            try {
                if (RmRegisterResources(session, 1, new[] { path }, 0, IntPtr.Zero, 0, IntPtr.Zero) != 0) return false;
                uint needed, count = 0, reason = 0;
                if (RmGetList(session, out needed, ref count, null, ref reason) != 234 || needed > 64) return false;
                count = needed;
                var owners = new Owner[count];
                if (RmGetList(session, out needed, ref count, owners, ref reason) != 0) return false;
                for (int i = 0; i < count; i++) {
                    var owner = owners[i];
                    long actual = ((long)owner.Start.dwHighDateTime << 32) | (uint)owner.Start.dwLowDateTime;
                    if (owner.Pid == pid && Math.Abs(actual - started) <= TimeSpan.TicksPerSecond * 2) return true;
                }
                return false;
            } finally { RmEndSession(session); }
        }
    }
}
'@
    }
    $clientEntryPattern = '^(?:net\.minecraft\.client\.main\.Main|net\.minecraft\.client\.Minecraft|net\.fabricmc\.loader(?:\.impl)?\.launch\.knot\.KnotClient|org\.quiltmc\.loader\.impl\.launch\.knot\.KnotClient|com\.moonsworth\.lunar\.genesis\.Genesis|org\.(?:prismlauncher|multimc|polymc)\.EntryPoint)$'
    $javaOptionEndPattern = $clientEntryPattern + '|^(?:net\.minecraft\.launchwrapper\.Launch|cpw\.mods\.bootstraplauncher\.BootstrapLauncher|cpw\.mods\.modlauncher\.Launcher)$'
    $localJavaDrives = @{}
    foreach ($drive in $systemDrives) {
        if ($drive.IsReady -and $drive.DriveType -in 'Fixed','Removable') { $localJavaDrives[$drive.Name] = $true }
    }
    function Get-LocalJavaPath([string]$Path) {
        if (-not $windowsHost) { return (Resolve-ConfiguredDirectory $Path) }
        if ($Path -notmatch '^[A-Za-z]:\\[^\x00-\x1f:|<>"?*]+$') { return }
        try {
            $full = [IO.Path]::GetFullPath($Path)
            $driveRoot = [IO.Path]::GetPathRoot($full)
            if ($localJavaDrives.ContainsKey($driveRoot)) { $full }
        } catch {}
    }
    function Get-ArchiveEvidencePath([string]$Value) {
        $path = $Value.Trim('"')
        if (($windowsHost -and $path -match '^(?:jar:)?file:/+[A-Za-z]:/') -or
            (-not $windowsHost -and $path -match '^(?:jar:)?file:///')) {
            $uriPath = ($path -replace '^jar:','') -replace '!/.*$',''
            $uri = $null
            if (-not [uri]::TryCreate($uriPath,[UriKind]::Absolute,[ref]$uri) -or -not $uri.IsFile -or $uri.IsUnc) { return }
            $path = $uri.LocalPath
        }
        if ($path -notmatch '\.(?:jar|zip)$') { return }
        if ($windowsHost) { Get-LocalJavaPath $path.Replace('/','\') } else { Get-LocalJavaPath $path }
    }
    function Read-JavaLaunchArguments([string]$Command) {
        $result = [Collections.Generic.List[string]]::new()
        $argFiles = [Collections.Generic.List[string]]::new()
        $unavailable = 0
        $attempts = 0
        $expand = $true
        foreach ($arg in ([RainCheck.JavaArguments]::FromCommandLine($Command) | Select-Object -Skip 1)) {
            if ($expand -and $arg.StartsWith('@') -and -not $arg.StartsWith('@@')) {
                $attempts++
                $path = if ($attempts -le 8) { Get-LocalJavaPath $arg.Substring(1).Replace('/','\') }
                if (-not $path) { $unavailable++; continue }
                $reader = $null
                try {
                    $reader = [IO.StreamReader]::new([IO.File]::OpenRead($path))
                    if ($reader.BaseStream.Length -gt 256KB) { throw 'Argument file exceeds the read limit.' }
                    $tokens = [RainCheck.JavaArguments]::FromArgumentFile($reader.ReadToEnd())
                    $result.AddRange($tokens)
                    $argFiles.Add($path)
                    if ($tokens -ccontains '--disable-@files' -or $tokens -cmatch $javaOptionEndPattern) { $expand = $false }
                } catch { $unavailable++ }
                finally { if ($reader) { $reader.Dispose() } }
            } else {
                $result.Add($arg)
                if ($arg -ceq '--disable-@files' -or $arg -cmatch $javaOptionEndPattern) { $expand = $false }
            }
        }
        [pscustomobject]@{ Args = $result.ToArray(); Files = $argFiles.ToArray(); Unavailable = $unavailable }
    }
    function Get-LaunchGameDirectory([string[]]$Arguments) {
        for ($j = 0; $j -lt $Arguments.Count; $j++) {
            if ($Arguments[$j] -ceq '--gameDir' -and $j + 1 -lt $Arguments.Count) {
                return (Get-LocalJavaPath $Arguments[$j + 1].Replace('/','\'))
            }
            if ($Arguments[$j] -cmatch '^--gameDir=(.+)$') { return (Get-LocalJavaPath $Matches[1].Replace('/','\')) }
        }
    }
}
$liveWatchWorker = $null
try {
if ($LiveWatchSeconds) {
    try { $liveWatchWorker = Start-LiveWatchWorker $LiveWatchSeconds $WatchSyntheticInput.IsPresent }
    catch { $liveWatchStartError = $_.Exception.Message }
}
$checkedDrives = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$prismRoots = @(
    Join-Path $dataHome 'PrismLauncher'
    if ($IsLinux) { Join-Path $HOME '.var/app/org.prismlauncher.PrismLauncher/data/PrismLauncher' }
)
$modrinthRoots = @(
    Join-Path $dataHome 'ModrinthApp'
    Join-Path $dataHome 'com.modrinth.theseus'
    if ($IsLinux) {
        Join-Path $HOME '.var/app/com.modrinth.ModrinthApp/data/ModrinthApp'
        Join-Path $HOME '.var/app/com.modrinth.ModrinthApp/data/com.modrinth.theseus'
    }
)
$prismInstanceRoots = [Collections.Generic.List[string]]::new()
$instanceRoots = [System.Collections.Generic.List[string]]::new()

function Add-IdentityRecord([string]$Name, [string]$Id, [string]$File, [int]$Line, [string]$Kind) {
    if (-not $identityRecords.ContainsKey($Name)) { $identityRecords[$Name] = @{} }
    $key = "$Kind|$Id"
    if (-not $identityRecords[$Name].ContainsKey($key)) {
        $identityRecords[$Name][$key] = [pscustomobject]@{ Id = $Id; File = $File; Line = $Line; Kind = $Kind }
    }
}

function Read-IasProfileMetadata([string]$Path) {
    $file = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $file) { return }
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -gt 16MB) {
        throw 'Unsupported IAS account store.'
    }
    $stream = [IO.File]::OpenRead($file.FullName)
    try {
        # Java's InflaterInputStream uses zlib. Windows PowerShell's DeflateStream reads raw DEFLATE.
        $method = $stream.ReadByte()
        $flags = $stream.ReadByte()
        if ($method -lt 0 -or $flags -lt 0 -or ($method -band 15) -ne 8 -or
            ($flags -band 32) -or ((256 * $method + $flags) % 31)) { throw 'Unsupported IAS compression header.' }
        $deflate = [IO.Compression.DeflateStream]::new($stream, [IO.Compression.CompressionMode]::Decompress)
        $reader = [IO.BinaryReader]::new($deflate)
        try {
            $count = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
            if ($count -gt 512) { throw 'IAS record limit reached.' }
            $discard = [byte[]]::new(4096)
            for ($i = 0; $i -lt $count; $i++) {
                $typeLength = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
                if ($typeLength -gt 32) { throw 'Unknown IAS record type.' }
                $type = [Text.Encoding]::ASCII.GetString($reader.ReadBytes($typeLength))
                $id = ''
                switch -CaseSensitive ($type) {
                    'ias:microsoft_v1' {
                        $null = $reader.ReadByte()
                        $uuid = $reader.ReadBytes(16)
                        if ($uuid.Length -ne 16) { throw 'Truncated IAS UUID.' }
                        $id = [BitConverter]::ToString($uuid).Replace('-', '').ToLowerInvariant()
                    }
                    'ias:offline_v1' {}
                    'ias:offline_v2' {}
                    default { throw 'Unknown IAS record type.' }
                }
                $nameLength = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
                if ($nameLength -gt 256) { throw 'Unsupported IAS profile name.' }
                $nameBytes = $reader.ReadBytes($nameLength)
                if ($nameBytes.Length -ne $nameLength) { throw 'Truncated IAS profile name.' }
                $name = [Text.Encoding]::UTF8.GetString($nameBytes)
                $skip = 0
                if ($type -eq 'ias:microsoft_v1') {
                    $skip = 256 * [int]$reader.ReadByte() + [int]$reader.ReadByte()
                } elseif ($type -eq 'ias:offline_v2' -and $reader.ReadBoolean()) { $skip = 16 }
                # Discard private fields without decoding or reporting them.
                try {
                    while ($skip -gt 0) {
                        $read = $reader.Read($discard, 0, [Math]::Min($skip, $discard.Length))
                        if (-not $read) { throw 'Truncated IAS record.' }
                        $skip -= $read
                    }
                } finally { [Array]::Clear($discard, 0, $discard.Length) }
                if ($name -cmatch '^[A-Za-z0-9_]{1,16}$' -and $id -ne ('0' * 32)) {
                    $kind = if ($id) { 'In-Game Account Switcher profile listed' } else { 'Offline In-Game Account Switcher profile' }
                    Add-IdentityRecord $name $id $file.FullName 0 $kind
                }
            }
        } finally { $reader.Dispose() }
    } finally { $stream.Dispose() }
}

function Resolve-ConfiguredDirectory([string]$Path) {
    if (-not $windowsHost) {
        if ($Path.StartsWith('/') -and -not $Path.StartsWith('//') -and $Path -notmatch '[\x00-\x1f|]') { [IO.Path]::GetFullPath($Path) }
        return
    }
    if ($Path -notmatch '^[A-Za-z]:[\\/]') { return }
    $absolute = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($absolute)
    if ($systemDrives | Where-Object { $_.Name -eq $root -and $_.DriveType -in 'Fixed', 'Removable' -and $_.IsReady }) {
        $absolute
    }
}

function Initialize-CheckerSqlite {
    if (-not ('RainCheck.SettingsDatabase' -as [type])) {
        $sqliteSource = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace RainCheck {
    public static class SettingsDatabase {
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

        public static string[] LogitechSettings(string file) {
            // Inspect just the settings document and bound the amount decoded from the database.
            return Read(file, "SELECT CASE WHEN length(CAST(FILE AS BLOB)) <= 16777216 THEN CAST(FILE AS TEXT) END FROM DATA LIMIT 1", 1);
        }

        private static string[] Read(string file, string query, int columns) {
            IntPtr db = IntPtr.Zero;
            IntPtr stmt = IntPtr.Zero;
            try {
                if (sqlite3_open_v2(Encoding.UTF8.GetBytes(file + "\0"), out db, 1, IntPtr.Zero) != 0 ||
                    sqlite3_prepare_v2(db, query, -1, out stmt, IntPtr.Zero) != 0)
                    throw new InvalidOperationException("Unsupported settings database.");
                var values = new List<string>();
                int result;
                while ((result = sqlite3_step(stmt)) == 100) {
                    for (int i = 0; i < columns; i++)
                        values.Add(Marshal.PtrToStringUni(sqlite3_column_text16(stmt, i)));
                }
                if (result != 101) throw new InvalidOperationException("Could not read settings database.");
                return values.ToArray();
            } finally {
                if (stmt != IntPtr.Zero) sqlite3_finalize(stmt);
                if (db != IntPtr.Zero) sqlite3_close(db);
            }
        }
    }
}
'@
        if (-not $windowsHost) {
            $library = if ($IsMacOS) { '/usr/lib/libsqlite3.dylib' } else { 'libsqlite3.so.0' }
            $sqliteSource = $sqliteSource.Replace('winsqlite3.dll', $library)
        }
        Add-Type -TypeDefinition $sqliteSource
    }
}

if (-not $singleFileReview -and -not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
    foreach ($prismRoot in $prismRoots) {
    $prismInstances = Join-Path $prismRoot 'instances'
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
    $prismInstanceRoots.Add($prismInstances)
    }

    if (@($modrinthRoots | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'app.db') -PathType Leaf }).Count) {
        try {
            Initialize-CheckerSqlite
            foreach ($root in $modrinthRoots) {
                $database = Join-Path $root 'app.db'
                if (-not (Test-Path -LiteralPath $database -PathType Leaf)) { continue }
                try {
                    foreach ($customDir in [RainCheck.SettingsDatabase]::Paths($database)) {
                        if ($customDir) {
                            $configured = Resolve-ConfiguredDirectory $customDir
                            if ($configured) { $instanceRoots.Add((Join-Path $configured 'profiles')) }
                            else { $issues.Add('A configured Modrinth directory was not on an available local drive.') }
                        }
                    }
                } catch { $issues.Add('A Modrinth custom instance path could not be read.') }
                if ($CheatScan -and -not $Combined) { continue }
                try {
                    $profiles = [RainCheck.SettingsDatabase]::Profiles($database)
                    for ($index = 0; $index -lt $profiles.Length; $index += 2) {
                        $id = [guid]::Empty
                        if ($profiles[$index] -cmatch '^[A-Za-z0-9_]{1,16}$' -and [guid]::TryParse($profiles[$index + 1], [ref]$id) -and $id -ne [guid]::Empty) {
                            $kind = if ($id.ToString('N')[12] -eq '3') { 'Offline Modrinth profile' } else { 'Modrinth profile listed' }
                            Add-IdentityRecord $profiles[$index] $id.ToString('N') $database 0 $kind
                        }
                    }
                } catch { $issues.Add('Modrinth profile metadata could not be read.') }
            }
        } catch { $issues.Add('The read-only Modrinth metadata reader was unavailable.') }
    }
}

function Read-LauncherProfileMetadata($File, [string]$Launcher) {
    if ($File.PSIsContainer -or $File.Length -gt 4MB -or ($File.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return }
    $document = Get-Content -LiteralPath $File.FullName -Raw | ConvertFrom-Json -ErrorAction Stop
    if ($document.accounts -is [array]) {
        $accounts = $document.accounts
    } elseif ($document.accounts -is [pscustomobject]) {
        $accounts = @($document.accounts.PSObject.Properties | ForEach-Object Value)
    } else { return }
    foreach ($account in $accounts) {
        $profile = switch ($Launcher) {
            'Prism' { $account.profile }
            'Essential account manager' { @{ name = $account.name; id = $account.uuid } }
            default { $account.minecraftProfile }
        }
        $uuid = [guid]::Empty
        if ($profile.name -isnot [string] -or $profile.name -cnotmatch '^[A-Za-z0-9_]{1,16}$' -or
            -not [guid]::TryParse([string]$profile.id, [ref]$uuid) -or $uuid -eq [guid]::Empty) { continue }
        $id = $uuid.ToString('N')
        $kind = if ($account.type -ieq 'offline' -or $id[12] -eq '3') { "Offline $Launcher profile" }
            else { "$Launcher profile listed" }
        Add-IdentityRecord $profile.name $id $File.FullName 0 $kind
    }
}

if (-not $singleFileReview -and (-not $CheatScan -or $Combined)) {
    $profileSources = @(
        @{ Path = (Join-Path $MinecraftDirectory 'launcher_accounts.json'); Launcher = 'Minecraft Launcher' }
        @{ Path = (Join-Path $MinecraftDirectory 'launcher_accounts_microsoft_store.json'); Launcher = 'Minecraft Launcher (Microsoft Store)' }
        if (-not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
            foreach ($root in $prismRoots) { @{ Path = (Join-Path $root 'accounts.json'); Launcher = 'Prism' } }
            @{ Path = (Join-Path $HOME '.lunarclient/settings/game/accounts.json'); Launcher = 'Lunar Client account manager' }
            @{ Path = (Join-Path $dataHome 'gg.essential.mod/microsoft_accounts.json'); Launcher = 'Essential account manager' }
        }
    )
    foreach ($source in $profileSources) {
        try {
            $file = Get-Item -LiteralPath $source.Path -ErrorAction SilentlyContinue
            if (-not $file -or $file.PSIsContainer -or $file.Length -gt 4MB -or
                ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            Read-LauncherProfileMetadata $file $source.Launcher
        } catch { $issues.Add("$($source.Launcher) profile metadata could not be read.") }
    }
}

$logDirectories = @(
    Join-Path $MinecraftDirectory 'logs'
    if (-not $singleFileReview -and -not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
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
            Join-Path $HOME '.lunarclient/profiles'
            Join-Path $HOME 'curseforge/minecraft/Instances'
            if ($IsMacOS) { Join-Path $dataHome 'curseforge/minecraft/Instances' }
            foreach ($root in $modrinthRoots) { Join-Path $root 'profiles' }
            $prismInstanceRoots.ToArray()
        ) + $instanceRoots.ToArray() | Sort-Object -Unique)) {
            if (Test-Path -LiteralPath $root -PathType Container) {
                Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
                    ForEach-Object {
                        Join-Path $_.FullName 'logs'
                        if ($root -in $prismInstanceRoots) {
                            Join-Path $_.FullName '.minecraft\logs'
                            Join-Path $_.FullName 'minecraft\logs'
                        }
                    }
            }
        }
    }
)
function Get-AdditionalLauncherLogs([string]$HomeDirectory, [string]$DataDirectory, [string]$GameDirectory) {
    foreach ($base in @(
        (Join-Path $DataDirectory 'MultiMC/instances'),
        (Join-Path $HomeDirectory 'MultiMC/instances'),
        (Join-Path $HomeDirectory '.local/share/multimc/instances')
    ) | Sort-Object -Unique) {
        foreach ($instance in (Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue)) {
            foreach ($name in '.minecraft','minecraft') {
                $logs = Join-Path (Join-Path $instance.FullName $name) 'logs'
                if ([IO.Directory]::Exists($logs)) { $logs }
            }
        }
    }
    foreach ($folder in @(
        (Join-Path $HomeDirectory '.lunarclient/offline/multiver/logs'),
        (Join-Path $GameDirectory 'logs/blclient'),
        (Join-Path $GameDirectory 'feather/logs'),
        (Join-Path $HomeDirectory '.feather/logs'),
        (Join-Path $DataDirectory '.feather/logs')
    )) {
        if ([IO.Directory]::Exists($folder)) { $folder }
    }
}
if ($singleFileReview) { $logDirectories = @() }
elseif (-not $PSBoundParameters.ContainsKey('MinecraftDirectory')) {
    $logDirectories += @(Get-AdditionalLauncherLogs $HOME $dataHome $MinecraftDirectory)
}
$configuredLogDirectories = @($logDirectories)
$driveMacroPaths = @()
$driveMacroLimit = $false
$configuredSignatures = @{}
if ($CheatScan) {
    if (-not $CheatCatalog) { $CheatCatalog = Get-CheckerConfigPath 'hashes.csv' 'Rains Cheat Finder' }
    try {
        if (Test-Path -LiteralPath $CheatCatalog -PathType Leaf) {
            foreach ($row in (Import-Csv -LiteralPath $CheatCatalog)) {
                $size = [long]0
                if ($row.SHA256 -notmatch '^[a-f0-9]{64}$' -or $row.Kind -notin 'Jar','Standalone' -or
                    $row.Name -notmatch '^[\p{L}\p{N} ._()\-]{1,100}$' -or
                    ($row.Bytes -and (-not [long]::TryParse($row.Bytes,[ref]$size) -or $size -le 0)) -or
                    ($row.Source -and $row.Source -notmatch '^[^\p{C}|]{1,250}$')) {
                    $issues.Add('A hash catalog row was skipped. Check Name, SHA256, Kind, and optional Bytes and Source.')
                    continue
                }
                $amcacheSha1 = if ($row.Kind -eq 'Standalone' -and $size -gt 0 -and $size -le 31MB -and $row.SHA1 -match '^[a-f0-9]{40}$') {
                    $row.SHA1.ToUpperInvariant()
                }
                $configuredSignatures[$row.SHA256] = @{ Name=$row.Name; Kind=$row.Kind; Bytes=$size; Source=$row.Source; AmcacheSha1=$amcacheSha1 }
            }
        }
    } catch { $issues.Add('The optional hash catalog could not be read.') }
}
$driveClientPaths = @()
$driveClientLimit = $false
$standaloneNames = '^(?:prestige(?:[ ._-]*(?:client|launcher|injector))?|doomsday(?:[ ._-]*(?:client|launcher))?|vape(?:[ ._-]*(?:v4|lite|client))?|slinky(?:[ ._-]*(?:client|launcher|loader))?|entropy[ ._-]*(?:client|launcher|loader)|drip[ ._-]*(?:lite|x))(?:[ ._-]*v?\d[0-9a-z._-]*)?(?:[ ._-]+(?:setup|installer|windows|win64|x64)){0,3}(?: \(\d+\))?$'
$archiveFilenameLeads = 'dqrkis(?:[-_ ]client)?|rusherhack(?:[-_ ]?(?:client|loader|installer))?|future[-_ ]client|shoreline[-_ ]client|raven[-_ ]?b4(?:[-_ ]loader)?'
$archiveNameSuffix = '(?:[-_. ][A-Za-z0-9][A-Za-z0-9_. +()\-]*)?\.(?:jar|zip)(?:\.disabled)?$'
$archiveLeadNames = "^(?:$archiveFilenameLeads)$archiveNameSuffix"
$knownArchiveNames = "^(?:(?:tridents[-_ ])?(?:macecore|spearcore|crystalcore|cartcore|totemcore|bridgecore)(?:[-_ ]mini)?|clickcrystals|prestige[-_ ]+injector|doomsday|aoba(?:[-_ ]client)?|3arthh4ck|earthhack|forgehax|kami[-_ ]?blue|fdp[-_ ]?client|jex[-_ ]client|[0-9]?trouser[-_ ]?streak|meteor[-_ ]rejects|seppuku|$archiveFilenameLeads)$archiveNameSuffix"
$shippedSignatures = @{
    # Release hashes and public sample references. Sources are recorded in the coverage guide.
    'BD4D28BBBA073840A084C8D2C77C401C1D5A3B63D077D483124FA88528C32672' = @{ Name = 'FDPClient b18'; Kind = 'Jar'; Bytes = 31647766; Source = 'SkidderMC GitHub release b18' }
    'C102D43A70A70F5EA616B42F98897C682D98C38A52D54EEEA192FF9AA77BE475' = @{ Name = 'FDPClient b18 Lunar inject'; Kind = 'Jar'; Bytes = 36791765; Source = 'SkidderMC GitHub release b18' }
    '76315E9082D7FEAE78E5A979537CB15491E33364AB9BE90C74A65E132066521F' = @{ Name = 'KAMI Blue 2.04.21-3c581c22b'; Kind = 'Jar'; Bytes = 8863924; Source = 'kami-blue GitHub release 2.04.21-3c581c22b' }
    'C096EDE5C93C617E19B410944129C859A91ECDC2BC2FB38EEA018E05F020500E' = @{ Name = 'CrystalCore 20.1 for 26.3'; Kind = 'Jar'; Bytes = 5108966; Source = 'CurseForge file 10021017' }
    '138023006371D9050066DBF983F6084439499939A1391E8656C31C10B162B44F' = @{ Name = 'CrystalCore 26.1 for 26.4'; Kind = 'Jar'; Bytes = 5111212; Source = 'CurseForge file 10426226' }
    '757637796ab34d8d0de62d55d001c2305975ca7d09a8349a8fcaa00e50c730b5' = @{ Name = 'ThunderHack 1.6 for 1.20.6'; Kind = 'Jar'; Bytes = 6339918; Source = 'Pan4ur GitHub release 1.20.6' }
    '91f16a43f85db7726e2694df12db7bc85156e9ba8047fe6eedfefda37f244ed3' = @{ Name = 'BleachHack 1.2.5 for 1.17.1'; Kind = 'Jar'; Bytes = 1494693; Source = 'BleachDev GitHub release 1.2.5' }
    '9c5d85a0fd41f6090d437dd49b7ecb9c3b314b4bac21012cf4487e72d33417c5' = @{ Name = 'BleachHack 1.2.5 for 1.18.1'; Kind = 'Jar'; Bytes = 1493941; Source = 'BleachDev GitHub release 1.2.5' }
    '6EA5F7A24865D755AC789568B9B946889335DD270F364C8D994FD3A948EE20C3' = @{ Name = 'Disguised Clumps sample'; Kind = 'Jar'; Bytes = 6733004; Source = 'Inspected local sample' }
    '559f58c61bc2a82731ac7029626179ffc5eded4f1c203f6e84db23aeb4d75fb2' = @{ Name = 'RavenBS Fabric 1.1.0'; Kind = 'Jar'; Bytes = 369181; Source = 'ByteFlipper-58 release v1.1.0' }
    '2b580b3746034581d736e48da5b23b39f8b2e7a0b5820ed9ceed67cea2007a9e' = @{ Name = 'RavenBS Fabric 1.0.1'; Kind = 'Jar'; Bytes = 297937; Source = 'ByteFlipper-58 release v1.0.1' }
    '25702910afa286cfbbb68dcf8da5b5d7f92cc8e527a8c78ff5d407cd56162718' = @{ Name = 'RavenBS Fabric 1.0.0'; Kind = 'Jar'; Bytes = 284231; Source = 'ByteFlipper-58 release v1.0.0' }
    'fb5a67523799da385996fb983236614f12d78cd27c32e9a6be3610fc2844cd56' = @{ Name = 'Osiris 1.0.6 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 31538555; Source = 'qe7 GitHub release' }
    'bf33a8c30c110164f6a5d559da511bf914314db9426632b2922b48ce3cd1ebc8' = @{ Name = 'Osiris 1.0.5 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 31529517; Source = 'qe7 GitHub release' }
    '8a4276a4a72494dcb20962f03e433643e59c386a739b1c2a0f7927c6dd20defc' = @{ Name = 'Osiris 1.0.4 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 8282101; Source = 'qe7 GitHub release' }
    '546e0cd6a3bdea3edcc7763fdb0a4a01617ca7cc7b89cb3831e25e055a9b1c23' = @{ Name = 'Osiris 1.0.3 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 8282102; Source = 'qe7 GitHub release' }
    'ecbed4ffb6eb6c92123d1604cbee1675abeecbeadd8f242c9934874fe39e593f' = @{ Name = 'Osiris 1.0.2 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 7773906; Source = 'qe7 GitHub release' }
    '4d96a08757484d34e9fce2a7c3645c6c65941f10fe133725423dc633daa48cc7' = @{ Name = 'Osiris 1.0.1 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 7770721; Source = 'qe7 GitHub release' }
    '903c758cb48f8104b1e528198fb85502f5d9e5cd6f29073c4b2abb5577ad4a0f' = @{ Name = 'Osiris 1.0.0 for Minecraft 1.2.5'; Kind = 'Jar'; Bytes = 7763902; Source = 'qe7 GitHub release' }
    '7e4bcd35ba69658144dcae968c4db1c65c81dde9298df0f9c91679484f9f928a' = @{ Name = 'Malicious JAR labeled Novoware (public sample)'; Kind = 'Jar'; Bytes = 0; Source = 'Joe Sandbox analysis 1937598 (publisher unverified)' }
    '5cd2b3dcec209d7377cf45887fba2cd74a2e9e5ee7a59632ce0824918e457d02' = @{ Name = 'Raven B4 (public sample)'; Kind = 'Jar'; Bytes = 0; Source = 'MalwareTips file report (publisher unverified)' }
    '57f61ebecbb34a88f9bed18f4436cb11a96c99aa36c18e5add04b4399cb7328a' = @{ Name = 'Lambda 0.1.0+1.21.11'; Kind = 'Jar'; Bytes = 19789984 }
    '660c2679a30be51a7e4cbf38b73e563de9d08997c92f8f6dc0c180bb17d8cb81' = @{ Name = 'Lambda 0.0.2+1.21.5'; Kind = 'Jar'; Bytes = 19072154 }
    '035e71c95a755ef7aa1abe0815d652c8f99bcaa5fb421a7fd940d33e3ba070a5' = @{ Name = 'Lambda 0.0.1+1.21.5'; Kind = 'Jar'; Bytes = 18841405 }
    'B1CEAE66059E7648C82A1D1B7151BB47C8BECF2183CC4480A4B56F3F38FCA0C7' = @{ Name = 'MaceCore 8.8.0 for 26.2'; Kind = 'Jar'; Bytes = 3327027 }
    '2FA9B9D26594F942D4CCFF3AFE2D873E95F886F00F5209F6AE2ED6FB6FFB70A7' = @{ Name = 'MaceCore 20.1 for 26.3'; Kind = 'Jar'; Bytes = 6623353 }
    'EC6D281DA8D2865B6AFE40833CF55EF015C08F86F87A3BE75AC42C59229C11BF' = @{ Name = 'MaceCore 20.1 for 1.21.11'; Kind = 'Jar'; Bytes = 6638058 }
    '3A41CCA348303C664306EB0E3E22679CF6E5B3A890DAF3DC3EF3ABA38AD433FD' = @{ Name = 'SpearCore 20.1 for 1.21.11'; Kind = 'Jar'; Bytes = 4762405 }
    'A2F1D09CBA97C6D63861B31104489E2568FB90E8B16C9C3D0BE2ECE6637232D5' = @{ Name = 'SpearCore 8.8.0 for 26.2'; Kind = 'Jar'; Bytes = 4762761 }
    '98474CBBC9E096D0A8ABC043CF83CAD466D69C260027F71A12A9C1BA2B85D47C' = @{ Name = 'SpearCore 20.1 for 26.3'; Kind = 'Jar'; Bytes = 4762420 }
    '6031EDEE5C02B365C30E873F96151DB85FDFAA7EBED2040E73F3A24C0524C1C1' = @{ Name = 'CartCore 20.1 for 26.3'; Kind = 'Jar'; Bytes = 4513716 }
    '7457645E46C4BBE9C7159D8CD1CA37239A1B567B858FA56FECA42E7A8AAC9F57' = @{ Name = 'CartCore 20.1 for 1.21.11'; Kind = 'Jar'; Bytes = 4519866 }
    'C10C2D96CBD3D71E40FC86A49B51DC7677348FE6CE70BC60EE0388969A75D734' = @{ Name = 'CartCore 8.8.0 for 26.2'; Kind = 'Jar'; Bytes = 4462550 }
    '171DFA48494178F469DDE5E9E8295777889B34DC0A383CA797F0EF0927B3EC16' = @{ Name = 'Trident TotemCore 8.0.0 for 26.2'; Kind = 'Jar'; Bytes = 2647999 }
    'C36786CDBB18DC48EB3A9F12B90C1FE0D64795BEB1D80227F2CBA28725321F36' = @{ Name = 'Trident TotemCore 20.1 for 1.21.11'; Kind = 'Jar'; Bytes = 3611427 }
    'E688D979148223F20D9ED6AEF30BEA01CCF88FC67D8D011B8ADBF9C76D16217E' = @{ Name = 'Trident TotemCore 20.1 for 26.3'; Kind = 'Jar'; Bytes = 2647144 }
    '0297088532165103C2E81B265DD3978C33E9CA98C29F34F317B2B51F57FC7AD7' = @{ Name = 'BridgeCore 20.1 for 1.21.11'; Kind = 'Jar'; Bytes = 1286379 }
    '94D8ED4DF17ACFB3E646D005D2416B7FAB94ADFBD0205A0B06A8E96A8A83B7B0' = @{ Name = 'BridgeCore 20.1 for 26.3'; Kind = 'Jar'; Bytes = 1286598 }
    'BAD97EF4A5DEFC3A3BA9716451DAB2D12CB7A3C2D017FC4C26001ACDC64B4C66' = @{ Name = 'BridgeCore 8.6.0 for 26.2'; Kind = 'Jar'; Bytes = 1295756 }
    '853295426e65d54c967a383520b3fb360310121ec44f7d6a9360866601677bda' = @{ Name = 'ClickCrystals 1.4.3 for 26.2 (Modrinth)'; Kind = 'Jar'; Bytes = 2648256 }
    '7316df77601b9860c39e8f35b76e70344105423672a94cf8aae295448bcf3071' = @{ Name = 'ClickCrystals 1.4.3 for 26.2'; Kind = 'Jar'; Bytes = 2648152 }
    '67ac9b05d88f095b0baf77b1a7d8037ac1907e05e6f5cc2f8601938d4187d8f1' = @{ Name = 'ClickCrystals 1.4.2 for 26.2 (Modrinth)'; Kind = 'Jar'; Bytes = 2646249 }
    '35563cb415b7520c46308fb968a8e062d4a8bf3ad4699ecf78d127e0a38c8a6e' = @{ Name = 'ClickCrystals 1.4.2 for 26.2'; Kind = 'Jar'; Bytes = 2646151 }
    'd7508c0022d959e4566d2cc1742cc0b7752b6fd1e692ecab7cef7ac6b9d8eec3' = @{ Name = 'Prestige Launcher'; Kind = 'Standalone'; Bytes = 237848 }
    '1c367093f29078e62286f10fe9514479bdcc1594b95d35458c4d9a14faffcb3c' = @{ Name = 'Prestige Injector'; Kind = 'Jar'; Bytes = 11567 }
    '4cfe6e550f42de91e389eb36bb8f78aba4351f4b6570343fb292f466880539af' = @{ Name = 'Prestige psloader'; Kind = 'Standalone'; Bytes = 13312 }
    'B7FACE8F799B9B8C97A5A3367447FA8ECC9D6E36FDFB917826846D44BBC78B31' = @{ Name = 'Doomsday vendor loader (2026-12-06)'; Kind = 'Jar'; Bytes = 3061232; Source = 'Doomsday official download' }
    '5772C668E4519E8698DFFBBF733A833021FD7407C460950CD9AE6B64A202388F' = @{ Name = 'Inertia 3.1.3 for 1.12.2'; Kind = 'Jar'; Bytes = 5591617; Source = 'OpenEye SHA-256 and Wonderland Library archive' }
    'BC371F5E9F6C2DA7C715D1F52B15593C838D2DB85CA62F732750E86DAF382244' = @{ Name = 'Inertia 3.1.3 for 1.14.4'; Kind = 'Jar'; Bytes = 3919111; Source = 'Wonderland Library archive' }
    'F258F8D7251B5BE6039FB2E69CD953608785D6CCA02EBA04F10D98AEB8DC6F62' = @{ Name = 'Inertia 3.1.3 for 1.16.5'; Kind = 'Jar'; Bytes = 4273674; Source = 'Wonderland Library archive' }
    'D2BF21C069565AB8506121BAE8897CB82C13B636B94E2DD28C14A126742B1071' = @{ Name = 'Konas (archived build)'; Kind = 'Jar'; Bytes = 6648637; Source = 'Wonderland Library archive' }
    'B3ACCEDB909FB460DC3552DF28E4B3B1D2B4EB4C5F88E04C4C0D06A3CB35E5DD' = @{ Name = 'Rise 5.100r1 (archived build)'; Kind = 'Jar'; Bytes = 31779767; Source = 'Wonderland Library archive' }
    '0BCE4E6832A3DDB729A69FF49EFAE8BE85C663BDFF6D4F0F8E2039882E14E8AD' = @{ Name = 'Aristois free v546'; Kind = 'Jar'; Bytes = 4681565; Source = 'Aristois publisher Maven' }
    '1FB93E0E7B2041079D060F4B149069C0DE261573D372C38A3624E3235D561153' = @{ Name = 'Flow 1.1 (archived build)'; Kind = 'Jar'; Bytes = 52237082; Source = 'Wonderland Library archive' }
    '747978D22B343DC999D3ECECD6D0183C8B52CBF27D8CC6BCCA772DA58AF0CC48' = @{ Name = 'Dqrkis official download (2026-12-06)'; Kind = 'Jar'; Bytes = 1563190; Source = 'Dqrkis official site' }
    '928a3ca933b66b967e1cbd051f6f240817338656619208dc3c94d885591604f8' = @{ Name = 'Aoba 26.3 (2026-11-28)'; Kind = 'Jar'; Bytes = 16448760; Source = 'Cocolots GitHub releases' }
    '29c69e9f75542c49b7c35d4a4323ffea9687cb161dc1093a9ba2c8f1239b5c2b' = @{ Name = 'Aoba 26.3 (2026-10-31)'; Kind = 'Jar'; Bytes = 16442689; Source = 'Cocolots GitHub releases' }
    'c0558aed1e07e7ca27285b9fc0d62a2a0876ef413d577f2c496eb7af8b21ee6e' = @{ Name = 'Trouser Streak 1.7.0 for 26.3'; Kind = 'Jar'; Bytes = 955410; Source = 'etianl GitHub releases' }
    'b3c89266882e1e7ff1eda4a23f710efd1db07a0722d9b6dcb51fed49b5d856f4' = @{ Name = 'Trouser Streak 1.7.0 for 26.2'; Kind = 'Jar'; Bytes = 951281; Source = 'etianl GitHub releases' }
    'b2d8a077d579dcb6e7eac99c8569491e127b7fd57d6463be27d63cf054b88ef4' = @{ Name = 'Meteor Rejects 0.3'; Kind = 'Jar'; Bytes = 3163659; Source = 'AntiCope GitHub releases' }
    '7aa5e6c22664eeea6f2927727c82c67206c29495eebbb2e3c29e8c134278d94f' = @{ Name = 'Meteor Rejects 0.3'; Kind = 'Jar'; Bytes = 3177032; Source = 'AntiCope GitHub releases' }
    '0e07b9f2025755bf0819ac209d4c60f48b6d356e3a3418a269623f7d2b83ae59' = @{ Name = 'Raven XD 3.2'; Kind = 'Jar'; Bytes = 3850742; Source = 'Open-Raven GitHub releases' }
    '13f5706b5c641a20d38ae1492b00b50bef79bcb171da2fad49506b4d47d6ddfd' = @{ Name = 'Raven XD 3.1'; Kind = 'Jar'; Bytes = 2225202; Source = 'Open-Raven GitHub releases' }
    '3615d6316d47f27026d81e686ecd38bd6b7a375bd41fd65bb06769e3801a8aa3' = @{ Name = 'TrollHack 1.3.1'; Kind = 'Jar'; Bytes = 3970886; Source = 'Luna5ama GitHub releases' }
    'b3643c9aff096fea917fa23f5600116b0d691a1dadb6f271faa2bb0322e3b47b' = @{ Name = 'CrossSine B47'; Kind = 'Jar'; Bytes = 18221191; Source = 'shxp3 GitHub releases' }
    '07f85d34845ca97ac56f4d11f79ecd33ed8bd21872df5903a856f7d74ec08122' = @{ Name = 'Seppuku 3.3.0'; Kind = 'Jar'; Bytes = 1637426; Source = 'SeppukuDevelopment GitHub releases' }
    '87ffc5dd23e0ca1aef519a97c810da95e822cf1a7f6023be639ea46ce6db4404' = @{ Name = 'MeteorBounce 0.42.0'; Kind = 'Jar'; Bytes = 83122385; Source = 'MeteorBounce GitHub releases' }
    '8ecbc3400a96c3492a4016db79da08ef64968ed34f50d6fafd4e37436ce5522d' = @{ Name = 'Vector Addon 0.4.0'; Kind = 'Jar'; Bytes = 246118; Source = 'cally72jhb GitHub releases' }
    '7f141216365829128c097dd7cd0256f29065b81ea12365824819cf574e255a3d' = @{ Name = 'Vector Addon 0.3.9'; Kind = 'Jar'; Bytes = 246181; Source = 'cally72jhb GitHub releases' }
    'e6e0712ac2505d8f40ff6551fbe287a290b717fa5ae51422a0e174beaf270e2a' = @{ Name = 'Combatant Client 0.4.2 full'; Kind = 'Jar'; Bytes = 164620404; Source = 'Combatant GitHub releases' }
    'b407e9fe8b0d9d025c258125a590fe54f82dcdfd0fc947e537c851ebfe1e362f' = @{ Name = 'Combatant Client 0.4.2 Windows'; Kind = 'Jar'; Bytes = 76209264; Source = 'Combatant GitHub releases' }
    '9c7388b934151a844b9e6b7a490afbdd5745c85a40d5986714c6e0d7b179515c' = @{ Name = 'Impact 4.9.1 for 1.16.5'; Kind = 'Jar'; Bytes = 3435542; Source = 'ImpactDevelopment GitHub releases' }
    '28026e19b1021b8970f741e01e44418d2d4ad82af513a6aaf5ff0e8f4ea50367' = @{ Name = 'Impact 4.9.1 for 1.15.2'; Kind = 'Jar'; Bytes = 3436914; Source = 'ImpactDevelopment GitHub releases' }
    '5ec004e8ee735cd5085beb6033d4f88c3aedb63b103defcea67611deaf2473d8' = @{ Name = 'Impact 4.9.1 for 1.14.4'; Kind = 'Jar'; Bytes = 3458473; Source = 'ImpactDevelopment GitHub releases' }
    '5f5215960e6f280e5428437f99ebb585fabdb741d6ed32218ee8337d09bd9438' = @{ Name = 'Raven B++ 1.0.2'; Kind = 'Jar'; Bytes = 4881709; Source = 'K-ov' }
    'dd4371cb2827b02b56a184cdcb0d3b4ea119a98c0c923d97aaa5a9abb9a6af36' = @{ Name = 'Raven B++ 1.0.0'; Kind = 'Jar'; Bytes = 5165065; Source = 'K-ov' }
    '2e063c99c71784ab5c477c97c4acaa172cedb8bfc57a249c8d3f719313e5a11e' = @{ Name = 'Meteor Client 26.3-46'; Kind = 'Jar'; Bytes = 5087734; Source = 'Meteor client official site' }
    'b420f33e8402dfee3383654d645bd043985ac71340c58627eab66e1de287bdc4' = @{ Name = 'Wurst 7.57 for 26.3'; Kind = 'Jar'; Bytes = 1915028; Source = 'Wurst Imperium release' }
    '66e7285aeb51b820cfbe30cc10d81cac20871f0ca51e9ba2f54a1d7014780317' = @{ Name = 'Wurst 7.57 for 1.21.11'; Kind = 'Jar'; Bytes = 1895681; Source = 'Wurst Imperium release' }
    '96c69c3658565fc9dada2c39d361e9061ad8c4fee1e3d62752a823e9f188b243' = @{ Name = 'BleachHack 1.2.6 for 1.19.4'; Kind = 'Jar'; Bytes = 1180919; Source = 'BleachDev GitHub releases' }
    '45b1669a4422e35a3badaed31c8e15a496684c21e32758611f3c6feeac684354' = @{ Name = 'BleachHack 1.2.6 for 1.18.2'; Kind = 'Jar'; Bytes = 866807; Source = 'BleachDev GitHub releases' }
    '027e6416484838a69da359714ba6e99ade5c06153cc4e5b55901ce7fa20c6e11' = @{ Name = 'ThunderHack 1.7 for 1.21'; Kind = 'Jar'; Bytes = 6377588; Source = 'Pan4ur GitHub releases' }
    '0bdc2e7f1e1798d8b1dc1bd7ee96204f1fef8ce080a21544282c2c810f2d01fa' = @{ Name = 'Impact Java installer 0.9.5'; Kind = 'Jar'; Bytes = 2219638; Source = 'ImpactDevelopment Installer releases' }
    'e60e46352c711d876d38e5f413c7fc1037517bc03659a9aa86809fbe5882c9dd' = @{ Name = 'Impact Windows installer 0.9.5'; Kind = 'Standalone'; Bytes = 2505846; Source = 'ImpactDevelopment Installer releases'; AmcacheSha1 = 'E2334ADC6231207F8A69011710F6CACBB7ADA322' }
}
$driveReadFailures = @{}
function Get-DriveReadLimits {
    foreach ($drive in ($driveReadFailures.Keys | Sort-Object)) {
        if ($driveReadFailures[$drive]) { "Drive $drive | $($driveReadFailures[$drive]) folders could not be fully read" }
    }
}
if ($FullScan -and $windowsHost) {
    $drives = @($systemDrives | Where-Object { $_.IsReady -and ($_.DriveType -eq 'Fixed' -or ($CheatScan -and $_.DriveType -eq 'Removable')) })
    if (-not ('RainCheck.DriveSearch' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Text.RegularExpressions;

namespace RainCheck {
    public sealed class DriveSearch {
        private const int BasicFileInfo = 1;
        private const int MatchNames = 0;
        private const int LargeFetch = 2;
        private const int NoMoreFiles = 18;
        private const int FileNotFound = 2;
        private const int NotSupported = 50;
        private const int InvalidParameter = 87;
        private static readonly IntPtr InvalidHandle = new IntPtr(-1);
        // WIN32_FIND_DATAW uses fixed UTF-16 name buffers. The alternate name is unused.
        private const int FindDataSize = 592, FileSizeHighOffset = 28, FileSizeLowOffset = 32, FileNameOffset = 44;
        private const int CandidateLimit = 4096;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr FindFirstFileEx(string pattern, int info, IntPtr data,
            int search, IntPtr filter, int flags);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool FindNextFile(IntPtr handle, IntPtr data);

        [DllImport("kernel32.dll")]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool FindClose(IntPtr handle);

        public readonly ConcurrentBag<string> Logs = new ConcurrentBag<string>();
        public readonly ConcurrentBag<string> AutoHotkey = new ConcurrentBag<string>();
        public readonly ConcurrentBag<string> ClientFiles = new ConcurrentBag<string>();
        public readonly ConcurrentBag<string> Checked = new ConcurrentBag<string>();
        public readonly ConcurrentDictionary<string, int> ReadFailures = new ConcurrentDictionary<string, int>();
        public readonly ConcurrentDictionary<string, byte> Active = new ConcurrentDictionary<string, byte>();
        public sealed class DriveProgress {
            public int Folders;
            public long Bytes;
        }
        public readonly ConcurrentDictionary<string, DriveProgress> Progress =
            new ConcurrentDictionary<string, DriveProgress>(StringComparer.OrdinalIgnoreCase);
        public int Completed, Visited, MacroFilesFound, ClientFilesFound;
        public bool IncludeModFolders;
        public HashSet<long> ClientSizes;
        public Regex ClientExecutableNames, ClientArchiveNames;

        public void SetClientFilters(long[] sizes, string executables, string archives) {
            ClientSizes = new HashSet<long>(sizes);
            var options = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
            ClientExecutableNames = new Regex(executables, options);
            ClientArchiveNames = new Regex(archives, options);
        }

        private bool IsNamedClientCandidate(string name) {
            if (name.EndsWith(".jar", StringComparison.OrdinalIgnoreCase) || name.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) ||
                name.EndsWith(".disabled", StringComparison.OrdinalIgnoreCase))
                return ClientArchiveNames.IsMatch(name);
            return (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) || name.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) ||
                name.EndsWith(".msi", StringComparison.OrdinalIgnoreCase)) &&
                ClientExecutableNames.IsMatch(name.Substring(0, name.Length - 4));
        }

        public Task Start(string[] roots) {
            return Task.Factory.StartNew(() => Parallel.ForEach(roots,
                new ParallelOptions { MaxDegreeOfParallelism = Math.Min(6, Math.Max(1, roots.Length)) }, ScanDrive));
        }

        private void ScanDrive(string root) {
            var progress = new DriveProgress();
            Progress[root] = progress;
            Active.TryAdd(root, 0);
            int readFailures = 0;
            int visited = 0;
            long bytes = 0;
            IntPtr data = IntPtr.Zero;
            try {
                data = Marshal.AllocHGlobal(FindDataSize);
                var pending = new Stack<string>();
                pending.Push(root);
                while (pending.Count != 0) {
                    string directory = pending.Pop();
                    if (!QueueChildren(directory, pending, data, ref bytes)) readFailures++;
                    else if (directory == root) Checked.Add(root);
                    if (++visited == 64) {
                        Interlocked.Add(ref Visited, visited);
                        Volatile.Write(ref progress.Folders, progress.Folders + visited);
                        Volatile.Write(ref progress.Bytes, progress.Bytes + bytes);
                        visited = 0;
                        bytes = 0;
                    }
                }
            } finally {
                if (data != IntPtr.Zero) Marshal.FreeHGlobal(data);
                Interlocked.Add(ref Visited, visited);
                Volatile.Write(ref progress.Folders, progress.Folders + visited);
                Volatile.Write(ref progress.Bytes, progress.Bytes + bytes);
                ReadFailures[root] = readFailures;
                byte ignored;
                Active.TryRemove(root, out ignored);
                Interlocked.Increment(ref Completed);
            }
        }

        private bool QueueChildren(string directory, Stack<string> pending, IntPtr data, ref long bytes) {
            string prefix = directory.EndsWith("\\", StringComparison.Ordinal) ? directory : directory + "\\";
            string pattern = prefix + "*";
            if (pattern.Length >= 248) pattern = @"\\?\" + pattern;
            IntPtr handle = FindFirstFileEx(pattern, BasicFileInfo, data, MatchNames, IntPtr.Zero, LargeFetch);
            if (handle == InvalidHandle) {
                int error = Marshal.GetLastWin32Error();
                if (error != NotSupported && error != InvalidParameter) return error == FileNotFound || error == NoMoreFiles;
                handle = FindFirstFileEx(pattern, BasicFileInfo, data, MatchNames, IntPtr.Zero, 0);
                if (handle == InvalidHandle) {
                    error = Marshal.GetLastWin32Error();
                    return error == FileNotFound || error == NoMoreFiles;
                }
            }
            bool? gameFolder = null;
            try {
                do {
                    var attributes = (FileAttributes)Marshal.ReadInt32(data);
                    if ((attributes & FileAttributes.Directory) == 0) {
                        if ((attributes & FileAttributes.ReparsePoint) != 0) continue;
                        long size = ((long)(uint)Marshal.ReadInt32(data, FileSizeHighOffset) << 32) |
                            (uint)Marshal.ReadInt32(data, FileSizeLowOffset);
                        bytes += size;
                        if (!IncludeModFolders) continue;
                        bool checkMacro = Volatile.Read(ref MacroFilesFound) <= CandidateLimit;
                        bool checkClient = ClientSizes != null && Volatile.Read(ref ClientFilesFound) <= CandidateLimit;
                        if (!checkClient && !checkMacro) continue;
                        string fileName = Marshal.PtrToStringUni(IntPtr.Add(data, FileNameOffset));
                        if (checkMacro && (fileName.EndsWith(".ahk", StringComparison.OrdinalIgnoreCase) ||
                            fileName.EndsWith(".ahk2", StringComparison.OrdinalIgnoreCase) ||
                            fileName.EndsWith(".au3", StringComparison.OrdinalIgnoreCase)) &&
                            Interlocked.Increment(ref MacroFilesFound) <= CandidateLimit) AutoHotkey.Add(prefix + fileName);
                        if (checkClient && (ClientSizes.Contains(size) || IsNamedClientCandidate(fileName)) &&
                            Interlocked.Increment(ref ClientFilesFound) <= CandidateLimit) ClientFiles.Add(prefix + fileName);
                        continue;
                    }
                    string name = Marshal.PtrToStringUni(IntPtr.Add(data, FileNameOffset));
                    if (name == "." || name == ".." || IsNamed(name, "Codex") || IsNamed(name, "Codex-Archive")) continue;
                    if (IncludeModFolders && IsNamed(name, "mods")) {
                        if (!gameFolder.HasValue) gameFolder = IsGameFolder(directory);
                        if (gameFolder.Value) Logs.Add(prefix + "logs");
                    }
                    if ((attributes & FileAttributes.ReparsePoint) == 0) {
                        bool gameLogs = false;
                        if (IsNamed(name, "logs")) {
                            if (!gameFolder.HasValue) gameFolder = IsGameFolder(directory);
                            gameLogs = gameFolder.Value;
                        }
                        string child = prefix + name;
                        if (gameLogs) Logs.Add(child);
                        if (IncludeModFolders || !gameLogs) pending.Push(child);
                    }
                } while (FindNextFile(handle, data));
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
    $scanner = [RainCheck.DriveSearch]::new()
    $scanner.IncludeModFolders = [bool]$CheatScan
    if ($CheatScan) {
        $candidateSizes = @($shippedSignatures.Values | Where-Object Bytes | ForEach-Object Bytes) + @($configuredSignatures.Values | Where-Object Bytes | ForEach-Object Bytes)
        $scanner.SetClientFilters([long[]]$candidateSizes, $standaloneNames, $knownArchiveNames)
    }
    Start-ScanPhase 'Discover files across drives'
    $driveWork = @(foreach ($drive in $drives) {
        $used = try { [Math]::Max(0L, $drive.TotalSize - $drive.TotalFreeSpace) } catch { 0L }
        [pscustomobject]@{ Name = $drive.Name; Used = $used; Weight = [Math]::Sqrt([Math]::Max(1, $used / 1GB)) }
    })
    $totalDriveWeight = ($driveWork | Measure-Object Weight -Sum).Sum
    Show-ScanStatus 2 "Scanning $($drives.Count) drives" -Stage
    $search = $scanner.Start([string[]]@($drives.Name))
    while (-not $search.IsCompleted) {
        $driveProgress = 0.0
        foreach ($drive in $driveWork) {
            if ($scanner.ReadFailures.ContainsKey($drive.Name)) {
                $driveProgress += $drive.Weight
                continue
            }
            $progress = $scanner.Progress[$drive.Name]
            if (-not $progress) { continue }
            # File bytes and visited folders are estimates until directory enumeration finishes.
            $folderScale = 8192 + $drive.Used / 4MB
            $byFolder = $progress.Folders / ($progress.Folders + $folderScale)
            $byBytes = if ($drive.Used) { [Math]::Min(1, $progress.Bytes / $drive.Used) } else { $byFolder }
            $driveProgress += $drive.Weight * (0.52 * $byBytes + 0.40 * $byFolder)
        }
        $percent = 2 + [int][Math]::Floor(50 * $driveProgress / [Math]::Max(1, $totalDriveWeight))
        $completion = "$($scanner.Completed)/$($drives.Count)"
        $activeDrives = @($scanner.Active.Keys | Sort-Object) -join ' '
        $location = if ($activeDrives) { " | $activeDrives" } else { '' }
        Show-ScanStatus $percent ("Drives $completion | {0:N0} folders$location" -f $scanner.Visited)
        Start-Sleep -Milliseconds 250
    }
    $null = $search.GetAwaiter().GetResult()
    Show-ScanStatus 52 ("Drive scan complete | $($drives.Count) drives | {0:N0} folders" -f $scanner.Visited) -Stage
    $checkedDrives.UnionWith($scanner.Checked)
    foreach ($failure in $scanner.ReadFailures.GetEnumerator()) { $driveReadFailures[$failure.Key] = $failure.Value }
    $logDirectories += @($scanner.Logs)
    $driveMacroPaths = @($scanner.AutoHotkey)
    $driveMacroLimit = $scanner.MacroFilesFound -gt 4096
    $driveClientPaths = @($scanner.ClientFiles)
    $driveClientLimit = $scanner.ClientFilesFound -gt 4096
}

$logDirectories = @($logDirectories | Sort-Object -Unique)
$iasStores = [Collections.Generic.List[string]]::new()
if (-not $singleFileReview -and (-not $CheatScan -or $Combined)) {
    $gameRoots = @($MinecraftDirectory) + @($logDirectories | ForEach-Object { Split-Path -Parent $_ })
    foreach ($root in $gameRoots | Where-Object { $_ } | Sort-Object -Unique) {
        try {
            $essentialPath = Join-Path $root 'essential/microsoft_accounts.json'
            $essentialFile = Get-Item -LiteralPath $essentialPath -Force -ErrorAction SilentlyContinue
            if ($essentialFile) { Read-LauncherProfileMetadata $essentialFile 'Essential account manager' }
        } catch { $issues.Add("Essential account manager metadata could not be read: $root") }
        try {
            $altPath = Join-Path $root 'config/altmanager.json'
            $altFile = Get-Item -LiteralPath $altPath -Force -ErrorAction SilentlyContinue
            if ($altFile -and -not $altFile.PSIsContainer -and $altFile.Length -le 1MB -and
                -not ($altFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                $alts = (Get-Content -LiteralPath $altFile.FullName -Raw | ConvertFrom-Json -ErrorAction Stop).alts
                foreach ($name in $alts) {
                    if ($name -is [string] -and $name -cmatch '^[A-Za-z0-9_]{1,16}$') {
                        Add-IdentityRecord $name '' $altFile.FullName 0 'Offline AltManager profile'
                    }
                }
            }
        } catch { $issues.Add("AltManager profile metadata could not be read: $root") }
        $store = Join-Path $root '_IAS_ACCOUNTS_DO_NOT_SEND_TO_ANYONE/.hidden/accounts_v1.do_not_send_to_anyone'
        if (-not [IO.File]::Exists($store)) { continue }
        $iasStores.Add($root)
        try { Read-IasProfileMetadata $store }
        catch { $issues.Add("In-Game Account Switcher profile metadata could not be fully read: $root") }
    }
}
if ($CheatScan) {
    if ($Combined) {
        $progressSection = 'Mods'
        $accountIssues = $issues
        $issues = [Collections.Generic.List[string]]::new()
    }
    if ($driveMacroLimit) { $issues.Add('AutoHotkey and AutoIt drive discovery reached the 4,096-file limit.') }
    $javaArchivePaths = @{}
    $liveInstances = @{}
    $liveReferences = @{}
    $liveModules = @{}
    $javaPathNotes = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    function Add-JavaLaunchPath([string]$Path, [string]$Role, [string]$Instance, [int]$ProcessId) {
        $value = $Path.Replace('/','\')
        $wildcard = $value.EndsWith('\*') -and $Role -eq 'Classpath'
        $local = if ($wildcard) { Get-LocalJavaPath $value.Substring(0,$value.Length - 2) } else { Get-LocalJavaPath $value }
        if (-not $local -or $javaArchivePaths.Count -ge 512) {
            [void]$javaPathNotes.Add('Some Java paths were relative, unsupported, or above the 512-file inspection limit.')
            return
        }
        try {
            $item = Get-Item -LiteralPath $local -ErrorAction Stop
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                [void]$javaPathNotes.Add("Linked Java path skipped: $local")
                return
            }
            if ($item.PSIsContainer) {
                if (-not $wildcard -and $Role -eq 'Classpath') {
                    [void]$javaPathNotes.Add("Classpath directory. Loose classes were not inspected: $local")
                    return
                }
                $items = Get-ChildItem -LiteralPath $local -Filter '*.jar' -File -Force -ErrorAction Stop | Select-Object -First 513
            } elseif ($wildcard) { return }
            else { $items = @($item) }
            foreach ($file in $items) {
                if ($javaArchivePaths.Count -ge 512) {
                    [void]$javaPathNotes.Add('Some Java paths were relative, unsupported, or above the 512-file inspection limit.')
                    break
                }
                if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint -or $file.Extension -notin '.jar','.zip','.dll') { continue }
                if (-not $liveReferences.ContainsKey($file.FullName)) { $liveReferences[$file.FullName] = @{} }
                if (-not $liveReferences[$file.FullName].ContainsKey($ProcessId) -or $Role -in 'Java agent','Native agent') {
                    $liveReferences[$file.FullName][$ProcessId] = $Role
                }
                if (-not $javaArchivePaths.ContainsKey($file.FullName) -or $Role -in 'Java agent','Native agent') {
                    $javaArchivePaths[$file.FullName] = [pscustomobject]@{ File = $file; Role = $Role; Instance = $Instance; AlreadyDiscovered = $false }
                }
            }
        } catch {
            [void]$javaPathNotes.Add("Referenced Java path unavailable: $local")
        }
    }
    $signatures = $shippedSignatures.Clone()
    foreach ($digest in $configuredSignatures.Keys) { $signatures[$digest] = $configuredSignatures[$digest] }
    $liveEvidence = [Collections.Generic.List[string]]::new()
    $declaredJvmLogs = @{}
    $declaredJfrRecordings = @{}

    function Add-DeclaredJvmLog([string[]]$Arguments,[int]$GamePid) {
        foreach ($argument in $Arguments) {
            if ($argument -cmatch '^-Xlog:(?<selectors>[^:]+):file=(?<path>[A-Za-z]:[\\/][^:]+)(?::(?<decorators>[^:]*)(?::[^:]*)?)?$') {
                if (-not (($Matches.selectors -split ',') -cmatch '^class\+load\*?(?:=(?!off$)[a-z]+)?$')) { continue }
                $logPath = $Matches.path.Replace('%p',[string]$GamePid)
                if ($logPath.Contains('%')) { continue }
                $path = Get-LocalJavaPath $logPath
                if (-not $path) { continue }
                if (-not $declaredJvmLogs.ContainsKey($path)) { $declaredJvmLogs[$path] = @{} }
                $declaredJvmLogs[$path][$GamePid] = $true
            }
        }
    }

    function Get-JavaVersionArgument([string[]]$Arguments) {
        $index = [Array]::IndexOf($Arguments,'--version')
        if ($index -ge 0 -and $index + 1 -lt $Arguments.Length -and $Arguments[$index + 1] -match '^[0-9][a-z0-9._+\-]{1,79}$') {
            return $Arguments[$index + 1]
        }
        foreach ($argument in $Arguments) {
            if ($argument -match '^--version=(?<version>[0-9][a-z0-9._+\-]{1,79})$') { return $Matches.version }
        }
    }
    $moduleChecks = @{}
    $moduleSections = [Collections.Generic.List[hashtable]]::new()
    $verifyModules = {
        param([string[]]$Paths)
        $ErrorActionPreference = 'Stop'
        foreach ($path in $Paths) {
            $signature = 'Unavailable'
            $signer = $null
            $digest = $null
            $moduleStream = $null
            if ($path -match '^[A-Za-z]:\\') {
                try {
                    $moduleStream = [IO.File]::OpenRead($path)
                    try {
                        $authenticode = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
                        $signature = [string]$authenticode.Status
                        $signer = [string]$authenticode.SignerCertificate.Subject
                        if ($signer) { $signer = ($signer -replace '[\p{C}|]',' ') -replace '^(.{180}).+$','$1' }
                    } catch {}
                    $digest = (Get-FileHash -InputStream $moduleStream -Algorithm SHA256 -ErrorAction Stop).Hash
                } catch {} finally {
                    if ($moduleStream) { $moduleStream.Dispose() }
                }
            }
            [pscustomobject]@{ Path = $path; Signature = $signature; Signer = $signer; Hash = $digest }
        }
    }
    function Format-ModuleEvidence($moduleRecords) {
        $rows = [Collections.Generic.List[string]]::new()
        if ($RecordLiveBaseline -and $games.Count -eq 1 -and $LiveBaseline) {
            try {
                $baselineOutput = [IO.File]::Open($LiveBaseline, 'CreateNew', 'Write', 'None')
                $baselineWriter = [IO.StreamWriter]::new($baselineOutput)
                try {
                    foreach ($module in $moduleRecords) {
                        if ($module.Hash) { $baselineWriter.WriteLine("$($module.Path)`t$($module.Hash)") }
                        else { $baselineWriter.WriteLine($module.Path) }
                    }
                } finally { $baselineWriter.Dispose() }
                $rows.Add("  Clean-launch baseline saved: $LiveBaseline")
            } catch { $rows.Add('  Clean-launch baseline was not saved. Check the path and use a new filename.') }
        }
        if ($baselinePaths -and -not @($baselinePaths.Values | Where-Object { $_ }).Count) {
            $rows.Add('  Existing baseline has paths only. Record a new baseline to compare file hashes.')
        }
        foreach ($module in $moduleRecords) {
            $notes = @(if ($module.Signature -ne 'Valid') { "Review: signature $($module.Signature)" } else { 'Valid signature' })
            if ($module.Signer) { $notes += "Signer: $($module.Signer)" }
            if ([IO.Path]::GetFileName($module.Path) -match '^(?:lib)?jnativehook(?:[-_][A-Za-z0-9]+)*\.dll$') {
                $notes += 'Input hook library filename (review only)'
            }
            $expected = if ($baselinePaths) { $baselinePaths[$module.Path] }
            $known = if ($module.Hash) { $signatures[$module.Hash] }
            if ($known.Kind -eq 'Standalone') { $notes += "Exact catalog hash: $($known.Name)" }
            if (-not $module.Hash) { $notes += 'File hash unavailable' }
            elseif ($expected -and $module.Hash -ne $expected) { $notes += 'Review: SHA-256 differs from clean baseline' }
            elseif ($expected) { $notes += 'SHA-256 matches clean baseline' }
            if ($ShowCoverageDetails -or $module.Signature -ne 'Valid' -or $notes -match 'Review|Exact catalog|unavailable') {
                $rows.Add("    $($module.Path) | $($notes -join ' | ')")
            }
        }
        return ,$rows
    }
    $liveAgentOptions = 0
    Start-ScanPhase 'Live Minecraft and scan setup'
    if (-not $singleFileReview) { Show-ScanStatus 64 'Looking for running Minecraft' -Stage }
    if ($windowsHost -and -not $singleFileReview) {
    try {
        try {
            $javaProcesses = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction Stop)
        } catch {
            $liveEvidence.Add('Java launch arguments unavailable. Checking game windows and open logs.')
            $javaProcesses = @(foreach ($java in (Get-Process -Name java,javaw -ErrorAction SilentlyContinue)) {
                $started = try { $java.StartTime } catch {}
                $javaPath = try { $java.Path } catch {}
                [pscustomobject]@{ ProcessId=$java.Id; CreationDate=$started; ExecutablePath=$javaPath; CommandLine=$null }
            })
        }
        $games = @(foreach ($candidate in $javaProcesses) {
            $identity = Get-WatchJavaIdentity $candidate
            if (-not $identity) { continue }
            $launch = $identity.Launch
            $vanillaDirectory = $identity.Root
            $reason = $identity.Reason
            $candidate | Add-Member -NotePropertyMembers @{ RainsLaunch=$launch; GameDirectory=$vanillaDirectory; GameSignal=$reason } -PassThru
        })
        if (-not $games.Count) {
            if ($javaProcesses.Count) { $liveEvidence.Add('Java processes were running, but no Minecraft client could be identified from accessible launch information.') }
            else { $liveEvidence.Add('No running Minecraft Java client found. Live module and agent checks were skipped.') }
        }
        $sysmonLog = $null
        if ($games.Count) {
            try { $sysmonLog = Get-WinEvent -ListLog 'Microsoft-Windows-Sysmon/Operational' -ErrorAction Stop }
            catch { $liveEvidence.Add('Sysmon history unavailable. The event log is missing or inaccessible.') }
        }
        $baselinePaths = $null
        if ($LiveBaseline -and -not $RecordLiveBaseline) {
            try {
                $baselineFile = Get-Item -LiteralPath $LiveBaseline -ErrorAction Stop
                if ($baselineFile.Length -gt 1MB) { throw 'Baseline exceeds the read limit.' }
                $baselinePaths = @{}
                foreach ($line in (Get-Content -LiteralPath $baselineFile.FullName)) {
                    if ($line -match '^([A-Za-z]:\\[^\t]+\.dll)(?:\t([a-f0-9]{64}))?$') { $baselinePaths[$Matches[1]] = $Matches[2] }
                }
                if (-not $baselinePaths.Count) { throw 'No DLL paths in baseline.' }
            } catch {
                $baselinePaths = $null
                $liveEvidence.Add('Clean-launch baseline could not be read.')
            }
        }
        $liveIndex = 0
        foreach ($game in $games) {
            $liveIndex++
            Show-ScanStatus 64 "Checking live game $liveIndex/$($games.Count)"
            $gamePid = [int]$game.ProcessId
            $observedAt = Get-Date
            $processStart = if ($game.CreationDate) { [datetime]$game.CreationDate }
            $launch = $game.RainsLaunch
            $instance = $game.GameDirectory
            $instanceSource = if ($instance) { 'game directory argument' }
            if ($game.GameSignal -ceq 'com.moonsworth.lunar.genesis.Genesis') {
                foreach ($arg in $launch.Args) {
                    if ($arg -cmatch '^-Dichor\.logsFile=(.+)$') {
                        $bootLog = Get-LocalJavaPath $Matches[1].Replace('/','\')
                        if ($bootLog) {
                            $parent = Split-Path -Parent $bootLog
                            if ((Split-Path -Leaf $parent) -eq 'logs') {
                                $instance = Split-Path -Parent $parent
                                $instanceSource = 'Lunar profile log argument'
                                break
                            }
                        }
                    }
                }
                if ($instanceSource -ne 'Lunar profile log argument') {
                    foreach ($arg in $launch.Args) {
                        if ($arg -cmatch '^-Dichor\.fabric\.localModPath=(.+)$') {
                            $modDirectory = Get-LocalJavaPath $Matches[1].Replace('/','\')
                            if ($modDirectory -and (Split-Path -Leaf $modDirectory) -eq 'mods') {
                                $instance = Split-Path -Parent $modDirectory
                                $instanceSource = 'Lunar profile mods argument'
                                break
                            }
                        }
                    }
                }
            }
            if (-not $instance -and $processStart) {
                $candidateLogs = foreach ($directory in $logDirectories) {
                    Get-Item -LiteralPath (Join-Path $directory 'latest.log') -ErrorAction SilentlyContinue |
                        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $_.LastWriteTime -ge $processStart.AddSeconds(-2) }
                }
                $openLogs = @(foreach ($log in ($candidateLogs | Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
                    if ([RainCheck.ActiveLog]::HeldByProcess($log.FullName, $gamePid, $processStart.ToFileTimeUtc())) { $log }
                })
                if ($openLogs.Count -eq 1) {
                    $instance = $openLogs[0].Directory.Parent.FullName
                    $instanceSource = 'latest.log held open by this process'
                }
            }
            $versionId = Get-JavaVersionArgument $launch.Args
            $runtimeVersion = try {
                if ($game.ExecutablePath) {
                    $productVersion = [Diagnostics.FileVersionInfo]::GetVersionInfo($game.ExecutablePath).ProductVersion
                    if ($productVersion -match '^[0-9][a-z0-9._+\- ]{1,58}$') { $productVersion }
                }
            } catch {}
            $launcher = switch -Regex ($game.GameSignal) {
                'Lunar|moonsworth' { 'Lunar'; break }
                'KnotClient' { 'Fabric or Quilt'; break }
                'Forge|ModLauncher' { 'Forge or NeoForge'; break }
                '^net\.minecraft\.client\.main\.Main$' { 'Vanilla-style entrypoint'; break }
                default { 'Launcher family unavailable' }
            }
            $liveInstances[$gamePid] = [pscustomobject]@{
                Root=$instance; Start=$processStart; StartTolerance=[TimeSpan]::TicksPerMillisecond; Observed=$observedAt; Invalid=$false
                Launcher=$launcher; Version=$versionId; Runtime=$runtimeVersion; Executable=$game.ExecutablePath
            }
            Add-DeclaredJvmLog $launch.Args $gamePid
            foreach ($argument in $launch.Args) {
                if ($argument -cmatch '^-XX:StartFlightRecording=(?:[^,]*,)*filename=(?<path>[A-Za-z]:[\\/][^,]+\.jfr)(?:,.*)?$') {
                    $recording = Get-LocalJavaPath $Matches.path.Replace('/','\')
                    if ($recording) { $declaredJfrRecordings[$recording] = $true }
                }
            }
            $startText = if ($processStart) { Format-LocalTimestamp $processStart } else { 'unavailable' }
            $liveEvidence.Add("Minecraft Java process | PID $gamePid | Started: $startText | Observed: $(Format-LocalTimestamp $observedAt)")
            $liveEvidence.Add("  Identified from: $($game.GameSignal)")
            if ($versionId) { $liveEvidence.Add("  Game version/profile: $versionId") }
            if ($runtimeVersion) { $liveEvidence.Add("  Java runtime file version: $runtimeVersion") }
            if ($instance) { $liveEvidence.Add("  Instance: $instance | $instanceSource") }
            else { $liveEvidence.Add('  Instance directory could not be verified.') }
            foreach ($argFile in $launch.Files) { $liveEvidence.Add("  Java argument file read: $argFile") }
            if ($launch.Unavailable) { $liveEvidence.Add("  Java argument files unavailable or outside limits: $($launch.Unavailable)") }
            if ($instance -and (Test-Path -LiteralPath $instance -PathType Container -ErrorAction SilentlyContinue)) {
                $instanceLogs = Join-Path $instance 'logs'
                if ($instanceLogs -notin $logDirectories) { $logDirectories += $instanceLogs }
                if ($instanceLogs -notin $configuredLogDirectories) { $configuredLogDirectories += $instanceLogs }
            }
            $agentCount = 0
            for ($i = 0; $i -lt $launch.Args.Count; $i++) {
                $argument = $launch.Args[$i]
                if ($argument -cmatch $javaOptionEndPattern) { break }
                if ($argument -match '^-(?<type>javaagent|agentpath|agentlib):(?<value>[^=]+)') {
                    $type = $Matches.type
                    $value = $Matches.value
                    $agentCount++
                    if ($type -eq 'agentlib' -and $value -match '^[A-Za-z0-9_.-]+$') { $liveEvidence.Add("  Explicit native agent library: $value") }
                    elseif ($type -ne 'agentlib') {
                        $role = if ($type -eq 'javaagent') { 'Java agent' } else { 'Native agent' }
                        $agentPath = Get-LocalJavaPath $value.Replace('/','\')
                        if ($agentPath) { $liveEvidence.Add("  Explicit ${role}: $agentPath") }
                        Add-JavaLaunchPath $value $role $instance $gamePid
                    }
                    continue
                }
                if ($argument -notmatch '^(?<option>-cp|-classpath|--class-path|-p|--module-path|--upgrade-module-path|--patch-module|-jar)(?:=(?<value>.+))?$') { continue }
                $option = $Matches.option
                $value = $Matches.value
                if (-not $value -and $i + 1 -lt $launch.Args.Count) { $i++; $value = $launch.Args[$i] }
                if (-not $value) { continue }
                $role = if ($option -in '-cp','-classpath','--class-path') { 'Classpath' } elseif ($option -eq '-jar') { 'Launch archive' } else { 'Module path' }
                if ($option -eq '--patch-module') { $value = ($value -split '=',2)[1] }
                foreach ($path in ($value -split ';')) {
                    if ($path) { Add-JavaLaunchPath $path $role $instance $gamePid }
                }
                if ($option -eq '-jar') { break }
            }
            $liveAgentOptions += $agentCount
            if (-not $agentCount) { $liveEvidence.Add('  No explicit Java agents in launch options.') }
            $gameStart = $null
            $process = $null
            try {
                $process = Get-Process -Id $gamePid -ErrorAction Stop
                $gameStart = $process.StartTime
                if ($gameStart -and $processStart -and [Math]::Abs($gameStart.ToFileTimeUtc() - $processStart.ToFileTimeUtc()) -gt $liveInstances[$gamePid].StartTolerance) {
                    $gameStart = $null
                    $liveInstances[$gamePid].Invalid = $true
                    throw 'The process ID changed.'
                }
                if ($gameStart) {
                    $liveInstances[$gamePid].Start = $gameStart
                    $liveInstances[$gamePid].StartTolerance = 0
                }
                $modules = @($process.Modules | Where-Object { $_.FileName -like '*.dll' })
                if (-not $modules.Count) { throw 'No readable module list.' }
                $windowsRoot = $env:WINDIR.TrimEnd('\') + '\'
                $javaRoot = if ($game.ExecutablePath) { (Split-Path -Parent (Split-Path -Parent $game.ExecutablePath)).TrimEnd('\') + '\' }
                $reviewModules = @($modules | Where-Object {
                    -not $_.FileName.StartsWith($windowsRoot, [StringComparison]::OrdinalIgnoreCase) -and
                    (-not $javaRoot -or -not $_.FileName.StartsWith($javaRoot, [StringComparison]::OrdinalIgnoreCase))
                } | Sort-Object FileName -Unique)
                $moduleObserved = Get-Date
                $liveEvidence.Add("  Loaded DLLs: $($modules.Count) | Outside Windows and Java folders: $($reviewModules.Count) | Observed: $(Format-LocalTimestamp $moduleObserved)")
                if ($baselinePaths) {
                    $newPaths = @($modules.FileName | Where-Object { -not $baselinePaths.ContainsKey($_) } | Sort-Object -Unique)
                    $liveEvidence.Add("  DLL paths absent from clean-launch baseline: $($newPaths.Count)")
                    foreach ($path in ($newPaths | Select-Object -First 25)) { $liveEvidence.Add("    New path: $path") }
                }
                $modulePaths = [string[]]@($modules.FileName | Sort-Object -Unique)
                foreach ($path in $modulePaths) {
                    if (-not $liveModules.ContainsKey($path)) { $liveModules[$path] = @{} }
                    $liveModules[$path][$gamePid] = $moduleObserved
                }
                $moduleSections.Add(@{ After = $liveEvidence.Count; Paths = $modulePaths })
            } catch { $liveEvidence.Add('  Loaded DLLs unavailable. The process may have closed or Windows denied access.') }
            finally { if ($process) { $process.Dispose() } }

            if ($sysmonLog -and $gameStart) {
                $utc = $gameStart.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [Globalization.CultureInfo]::InvariantCulture)
                $xpath = "*[System[(EventID=7 or EventID=8 or EventID=10) and TimeCreated[@SystemTime >= '$utc']]] and *[EventData[Data[@Name='TargetProcessId']='$gamePid' or Data[@Name='ProcessId']='$gamePid']]"
                try {
                    $events = @(Get-WinEvent -LogName $sysmonLog.LogName -FilterXPath $xpath -MaxEvents 80 -ErrorAction Stop)
                    $liveEvidence.Add("  Sysmon events checked: $($events.Count) (up to 80 since this process started)")
                    foreach ($event in $events) {
                        $data = @{}
                        foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $data[[string]$field.Name] = [string]$field.'#text' }
                        if ($event.Id -eq 8) {
                            $liveEvidence.Add("    $(Format-LocalTimestamp $event.TimeCreated) | Remote thread | Source: $($data['SourceImage']) | Start module: $($data['StartModule'])")
                        } elseif ($event.Id -eq 10 -and $ShowCoverageDetails) {
                            $liveEvidence.Add("    $(Format-LocalTimestamp $event.TimeCreated) | Process access (context) | Source: $($data['SourceImage'])")
                        } elseif ($event.Id -eq 7 -and $ShowCoverageDetails) {
                            $liveEvidence.Add("    $(Format-LocalTimestamp $event.TimeCreated) | Module loaded | $($data['ImageLoaded']) | Signature: $($data['SignatureStatus'])")
                        }
                    }
                } catch {
                    if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') {
                        $liveEvidence.Add('  No matching Sysmon events in the available log. Event coverage depends on its configuration.')
                    } else { $liveEvidence.Add('  Sysmon events could not be queried for this process.') }
                }
            }
        }
        if ($RecordLiveBaseline -and ($games.Count -ne 1 -or -not $LiveBaseline)) {
            $liveEvidence.Add('Recording a clean-launch baseline requires one identified Minecraft process and an explicit output path.')
        }
    } catch { $liveEvidence.Add('Live process information could not be read.') }
    $liveEvidence.Add('Loaded DLLs, agents, and process events are review evidence. Legitimate software can produce them.')

    } elseif ($IsLinux -and -not $singleFileReview) {
        try {
            $uidLine = (Get-Content -LiteralPath /proc/self/status -ErrorAction Stop) -match '^Uid:'
            $uid = ($uidLine -split '\s+')[2]
            if ($uid -notmatch '^\d+$') { throw 'Current user ID was unavailable.' }
            foreach ($process in (Get-Process -Name java,javaw -ErrorAction SilentlyContinue | Select-Object -First 32)) {
                try {
                    $procPath = "/proc/$($process.Id)"
                    $start = $process.StartTime
                    $processUid = ((Get-Content -LiteralPath "$procPath/status" -ErrorAction Stop) -match '^Uid:') -split '\s+'
                    if ($processUid[1] -ne $uid -or $processUid[2] -ne $uid) { continue }
                    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead("$procPath/cmdline"))
                    try { $command = $reader.ReadBytes(65537) } finally { $reader.Dispose() }
                    if ($command.Length -gt 65536) { continue }
                    $arguments = [Text.Encoding]::UTF8.GetString($command).TrimEnd([char]0).Split([char]0)
                    $signal = $arguments | Where-Object { $_ -cmatch $clientEntryPattern } | Select-Object -First 1
                    if (-not $signal -and ($arguments -cmatch $javaOptionEndPattern).Count -and
                        ($arguments -match '^(?:forgeclient|neoforgeclient|fmlclient|fmlclientuserdev)$').Count) {
                        $signal = 'Forge or NeoForge bootstrap'
                    }
                    if (-not $signal) { continue }
                    $cwd = [IO.DirectoryInfo]::new("$procPath/cwd").ResolveLinkTarget($true)
                    $instance = $null
                    for ($index = 1; $index -lt $arguments.Count; $index++) {
                        $arg = $arguments[$index]
                        $gameDir = if ($arg -ceq '--gameDir' -and $index + 1 -lt $arguments.Count) { $arguments[$index + 1] }
                            elseif ($arg -cmatch '^--gameDir=(.+)$') { $Matches[1] }
                        if (-not $gameDir) { continue }
                        if (-not [IO.Path]::IsPathRooted($gameDir)) {
                            if (-not $cwd) { break }
                            $gameDir = [IO.Path]::Combine($cwd.FullName,$gameDir)
                        }
                        $instance = Get-LocalJavaPath $gameDir
                        break
                    }
                    $instanceSource = 'game directory launch argument'
                    if (-not $instance -and $cwd -and [IO.File]::Exists((Join-Path $cwd.FullName 'logs/latest.log')) -and
                        [IO.File]::Exists((Join-Path $cwd.FullName 'options.txt'))) {
                        $instance = $cwd.FullName
                        $instanceSource = 'process working directory with Minecraft logs and options'
                    }
                    if ($instance -and -not [IO.Directory]::Exists($instance)) { $instance = $null }
                    if ((Get-Process -Id $process.Id -ErrorAction Stop).StartTime -ne $start) { continue }
                    $observed = Get-Date
                    $version = Get-JavaVersionArgument $arguments
                    $liveInstances[$process.Id] = [pscustomobject]@{
                        Root=$instance; Start=$start; StartTolerance=0; Observed=$observed; Invalid=$false
                        Launcher=$signal; Version=$version; Runtime=$null
                    }
                    $liveEvidence.Add("Minecraft Java process | PID $($process.Id) | Started: $(Format-LocalTimestamp $start) | Observed: $(Format-LocalTimestamp $observed)")
                    if ($instance) {
                        $liveEvidence.Add("  Instance: $instance | $instanceSource")
                        $instanceLogs = Join-Path $instance 'logs'
                        if ($instanceLogs -cnotin $logDirectories) { $logDirectories += $instanceLogs }
                        if ($instanceLogs -cnotin $configuredLogDirectories) { $configuredLogDirectories += $instanceLogs }
                    }
                } catch { continue } finally { $process.Dispose() }
            }
            if (-not $liveInstances.Count) { $liveEvidence.Add('No readable same-user Minecraft Java process identified.') }
        } catch { $liveEvidence.Add('Linux process information could not be read.') }
    } else {
        $liveEvidence.Add('Live process inspection is unavailable for this platform or scan mode.')
    }
    $modulePathsToVerify = [string[]]@($liveModules.Keys | Sort-Object)
    $moduleWorker = $null
    if ($modulePathsToVerify.Count -and (Get-Command Get-AuthenticodeSignature).CommandType -eq 'Cmdlet' -and
        (Get-Command Get-FileHash).ModuleName -eq 'Microsoft.PowerShell.Utility') {
        try {
            $moduleWorker = [PowerShell]::Create()
            [void]$moduleWorker.AddScript($verifyModules.ToString()).AddArgument($modulePathsToVerify)
            $moduleJob = $moduleWorker.BeginInvoke()
        } catch {
            if ($moduleWorker) { $moduleWorker.Dispose(); $moduleWorker = $null }
        }
    }

    Add-Type -AssemblyName System.IO.Compression
    if (-not ('RainCheck.ArchiveIndicators' -as [type])) {
        $archiveIndicatorSource = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

namespace RainCheck {
    public static class ArchiveIndicators {

        public sealed class NativeStringHit {
            public string Family;
            public string Text;
            public string Encoding;
            public string Section;
            public long Offset;
            public long CodeReference = -1;
            public bool DecodedReference;
        }

        public sealed class NativeInspection {
            public string Status;
            public NativeStringHit[] Hits = new NativeStringHit[0];
            public string[] InputImports = new string[0];
            public string[] NamedPipeImports = new string[0];
            public int SampleBytes;
            public bool Limited;
        }

        private sealed class NativeSection {
            public string Name;
            public int Start;
            public int End;
            public uint Rva;
            public bool Executable;
        }

        private sealed class NativeLabel {
            public string Family;
            public string Text;
            public byte[] Bytes;
            public bool Wide;
        }

        private static readonly string[][] NativeFeatureNames = {
            new[] { "Aim assist", "AimAssist", "AimAssistV2", "SilentAim", "AimAimbot" },
            new[] { "Automatic clicking", "AutoClicker", "TriggerBot" },
            new[] { "Crystal automation", "CrystalAura", "AutoCrystal", "ClickCrystals" },
            new[] { "Automatic totem equip", "AutoTotem", "TotemEquip" },
            new[] { "Anchor automation", "AnchorAura", "AutoAnchor" },
            new[] { "Combat automation", "KillAura", "AutoMace", "BreachSwap" }
        };

        private static ulong NativePatternKey(byte[] bytes, int at) {
            uint first = bytes[at];
            return ((ulong)(first ^ bytes[at + 1]) << 32) | ((ulong)(first ^ bytes[at + 2]) << 24) |
                ((ulong)(first ^ bytes[at + 3]) << 16) | ((ulong)(first ^ bytes[at + 4]) << 8) | (first ^ bytes[at + 5]);
        }

        private static Dictionary<ulong,List<NativeLabel>> CreateNativeLabels() {
            var labels = new Dictionary<ulong,List<NativeLabel>>();
            foreach (var family in NativeFeatureNames) {
                for (int i = 1; i < family.Length; i++) {
                    foreach (bool wide in new[] { false, true }) {
                        var bytes = (wide ? Encoding.Unicode : Encoding.ASCII).GetBytes(family[i]);
                        ulong key = NativePatternKey(bytes, 0);
                        List<NativeLabel> candidates;
                        if (!labels.TryGetValue(key, out candidates)) labels[key] = candidates = new List<NativeLabel>();
                        candidates.Add(new NativeLabel { Family=family[0], Text=family[i], Bytes=bytes, Wide=wide });
                    }
                }
            }
            return labels;
        }
        private static readonly Dictionary<ulong,List<NativeLabel>> NativeLabels = CreateNativeLabels();

        private static bool NativeIdentifierByte(int value) {
            return (value >= 'A' && value <= 'Z') || (value >= 'a' && value <= 'z') ||
                (value >= '0' && value <= '9') || value == '_';
        }

        private static bool NativePatternMatches(byte[] bytes, NativeSection section, int at, NativeLabel label, int key) {
            int end = at + label.Bytes.Length;
            if (end > section.End || (key != 0 && label.Bytes.Length < (label.Wide ? 16 : 8))) return false;
            for (int i = 0; i < label.Bytes.Length; i++)
                if ((bytes[at + i] ^ key) != label.Bytes[i]) return false;

            if (key != 0) {
                // Require a complete, terminated encoded string. Embedded fragments can be accidental.
                int size = label.Wide ? 2 : 1;
                return end + size <= section.End && bytes[end] == key && (!label.Wide || bytes[end + 1] == key) &&
                    (at < section.Start + size || (bytes[at - size] == key && (!label.Wide || bytes[at - 1] == key)));
            }

            int width = label.Wide ? 2 : 1;
            if (end + width <= section.End && (!label.Wide || bytes[end + 1] == 0) &&
                NativeIdentifierByte(bytes[end])) return false;
            if (at < section.Start + width || (label.Wide && bytes[at - 1] != 0) ||
                !NativeIdentifierByte(bytes[at - width])) return true;
            // MSVC type descriptors such as .?AVAimAssist@modules@@.
            return !label.Wide && end < section.End && bytes[end] == '@';
        }

        private static void FindNativeCodeReferences(byte[] bytes, List<NativeSection> sections, List<NativeStringHit> hits, uint entry, uint tableRva, uint tableSize) {
            var destinations = new Dictionary<long,List<NativeStringHit>>();
            foreach (NativeSection section in sections) {
                foreach (NativeStringHit hit in hits) {
                    if (hit.Offset < section.Start || hit.Offset >= section.End) continue;
                    long rva = (long)section.Rva + hit.Offset - section.Start;
                    List<NativeStringHit> matches;
                    if (!destinations.TryGetValue(rva, out matches)) destinations[rva] = matches = new List<NativeStringHit>();
                    matches.Add(hit);
                }
            }
            var functionBounds = new Dictionary<uint,uint>();
            if (entry != 0) functionBounds[entry] = UInt32.MaxValue;
            if (tableRva != 0 && tableSize >= 12 && tableSize % 12 == 0 && tableSize <= 4096 * 12) {
                var table = sections.FirstOrDefault(x => tableRva >= x.Rva &&
                    (long)tableRva + tableSize <= (long)x.Rva + x.End - x.Start);
                if (table != null) {
                    int start = table.Start + (int)(tableRva - table.Rva);
                    for (int i = start; i < start + tableSize; i += 12) {
                        uint begin = BitConverter.ToUInt32(bytes, i);
                        uint end = BitConverter.ToUInt32(bytes, i + 4);
                        uint unwind = BitConverter.ToUInt32(bytes, i + 8);
                        if (begin == 0 || end <= begin || (unwind & 3) != 0 || unwind == 0) continue;
                        bool validCodeRange = sections.Any(x => x.Executable && begin >= x.Rva &&
                            end <= (long)x.Rva + x.End - x.Start);
                        bool validUnwindRange = sections.Any(x => unwind >= x.Rva &&
                            (long)unwind + 4 <= (long)x.Rva + x.End - x.Start);
                        if (validCodeRange && validUnwindRange) functionBounds[begin] = end;
                    }
                }
            }

            var decodedSites = new HashSet<int>();
            foreach (var function in functionBounds) {
                var section = sections.FirstOrDefault(x => x.Executable && function.Key >= x.Rva &&
                    (long)function.Key < (long)x.Rva + x.End - x.Start);
                if (section == null) continue;
                int offset = section.Start + (int)(function.Key - section.Rva);
                int end = offset + (int)Math.Min(Math.Min(section.End - offset, 64), (long)function.Value - function.Key);
                while (offset < end) {
                    int length = NativeEntryInstructionLength(bytes, offset, end);
                    if (length == 0) break;
                    if (length == 7) decodedSites.Add(offset);
                    offset += length;
                }
            }
            foreach (NativeSection section in sections.Where(s => s.Executable)) {
                for (int i = section.Start; i <= section.End - 7; i++) {
                    // Recognize the x64 RIP-relative LEA encoding only. This is a
                    // possible reference from bytes, not instruction-boundary proof.
                    if ((bytes[i] & 0xF8) != 0x48 || bytes[i + 1] != 0x8D || (bytes[i + 2] & 0xC7) != 0x05) continue;
                    long destination = (long)section.Rva + i - section.Start + 7 + BitConverter.ToInt32(bytes, i + 3);
                    List<NativeStringHit> matches;
                    if (!destinations.TryGetValue(destination, out matches)) continue;
                    bool decoded = decodedSites.Contains(i);
                    foreach (NativeStringHit hit in matches) {
                        if (hit.CodeReference >= 0 && (!decoded || hit.DecodedReference)) continue;
                        hit.CodeReference = i;
                        hit.DecodedReference = decoded;
                    }
                }
            }
        }

        private static int NativeEntryInstructionLength(byte[] bytes, int at, int end) {
            // Decode only common straight-line prefixes. Stop rather than crossing
            // control flow or extrapolating an unsupported instruction length.
            int op = bytes[at];
            int left = end - at;
            if (op == 0x90 || (op >= 0x50 && op <= 0x5F)) return 1;
            if (left >= 2 && op == 0x41 && bytes[at + 1] >= 0x50 && bytes[at + 1] <= 0x5F) return 2;
            if (left >= 4 && op == 0xF3 && bytes[at + 1] == 0x0F && bytes[at + 2] == 0x1E && bytes[at + 3] == 0xFA) return 4;
            if (left >= 4 && op == 0x48 && bytes[at + 1] == 0x83 && (bytes[at + 2] == 0xEC || bytes[at + 2] == 0xC4)) return 4;
            if (left >= 3 && (op & 0xF8) == 0x48 && (bytes[at + 1] == 0x89 || bytes[at + 1] == 0x8B) &&
                (bytes[at + 2] & 0xC0) == 0xC0) return 3;
            if (left >= 7 && (op & 0xF8) == 0x48 && bytes[at + 1] == 0x8D && (bytes[at + 2] & 0xC7) == 0x05) return 7;
            return 0;
        }

        public static async Task<string> ReadBoundedNativeOutput(StreamReader reader, int limit) {
            var output = new StringBuilder();
            var buffer = new char[4096];
            int length;
            while ((length = await reader.ReadAsync(buffer, 0, buffer.Length).ConfigureAwait(false)) != 0) {
                if (output.Length + length > limit) throw new InvalidDataException("Native helper output limit reached.");
                output.Append(buffer, 0, length);
            }
            return output.ToString();
        }

        public static string[] FindImportedNativeLabels(string text) {
            var matches = new List<string>();
            foreach (var family in NativeFeatureNames) {
                for (int i = 1; i < family.Length; i++) {
                    if (Regex.IsMatch(text, "(?<![A-Za-z0-9_])" + family[i] + "(?![A-Za-z0-9_])",
                        RegexOptions.CultureInvariant)) matches.Add(family[i] + " | " + family[0]);
                }
            }
            return matches.ToArray();
        }

        private static bool NativeWindowName(byte[] bytes, NativeSection section, int at, byte[] name) {
            int width = name[1] == 0 ? 2 : 1;
            if (at + name.Length + width > section.End ||
                (at - width >= section.Start && NativeIdentifierByte(bytes[at - width]))) return false;
            for (int i = 0; i < name.Length; i++) if (bytes[at + i] != name[i]) return false;
            int following = at + name.Length;
            return (bytes[following] == 0 || bytes[following] == ' ') && (width == 1 || bytes[following + 1] == 0);
        }

        private static int NativeOffset(List<NativeSection> sections, uint rva, int size) {
            foreach (NativeSection section in sections) {
                long delta = (long)rva - section.Rva;
                if (delta >= 0 && delta + size <= section.End - section.Start)
                    return section.Start + (int)delta;
            }
            return -1;
        }

        private static string NativeAscii(byte[] bytes, List<NativeSection> sections, uint rva) {
            foreach (NativeSection section in sections) {
                long delta = (long)rva - section.Rva;
                if (delta < 0 || delta >= section.End - section.Start) continue;
                int offset = section.Start + (int)delta;
                int end = offset;
                while (end < section.End && end - offset < 128 && bytes[end] >= 32 && bytes[end] <= 126) end++;
                return end < section.End && bytes[end] == 0 ? Encoding.ASCII.GetString(bytes, offset, end - offset) : "";
            }
            return "";
        }

        private static string[] FindNativeInputImports(byte[] bytes, List<NativeSection> sections, int optional, int optionalSize, bool wide,
            out string[] namedPipeImports) {
            namedPipeImports = new string[0];
            int directory = wide ? 112 : 96;
            if (optionalSize < directory + 16 || BitConverter.ToUInt32(bytes, optional + directory - 4) < 2) return new string[0];
            uint imports = BitConverter.ToUInt32(bytes, optional + directory + 8);
            uint size = BitConverter.ToUInt32(bytes, optional + directory + 12);
            if (imports == 0 || size < 20) return new string[0];
            var input = new SortedSet<string>(StringComparer.Ordinal);
            var windows = new SortedSet<string>(StringComparer.Ordinal);
            var namedPipes = new SortedSet<string>(StringComparer.Ordinal);
            uint width = wide ? 8u : 4u;
            for (uint i = 0; i < Math.Min(size / 20, 128u) && (ulong)imports + i * 20 <= UInt32.MaxValue; i++) {
                int descriptor = NativeOffset(sections, imports + i * 20, 20);
                if (descriptor < 0) break;
                uint library = BitConverter.ToUInt32(bytes, descriptor + 12);
                if (library == 0) break;
                string libraryName = NativeAscii(bytes, sections, library);
                bool user32 = String.Equals(libraryName, "user32.dll", StringComparison.OrdinalIgnoreCase);
                bool pipeLibrary = String.Equals(libraryName, "kernel32.dll", StringComparison.OrdinalIgnoreCase)
                    || String.Equals(libraryName, "kernelbase.dll", StringComparison.OrdinalIgnoreCase)
                    || libraryName.StartsWith("api-ms-win-core-namedpipe-", StringComparison.OrdinalIgnoreCase);
                if (!user32 && !pipeLibrary) continue;
                uint table = BitConverter.ToUInt32(bytes, descriptor);
                if (table == 0) table = BitConverter.ToUInt32(bytes, descriptor + 16);
                if (table == 0) continue;
                for (uint j = 0; j < 512 && (ulong)table + j * width <= UInt32.MaxValue; j++) {
                    int thunk = NativeOffset(sections, table + j * width, (int)width);
                    if (thunk < 0) break;
                    ulong name = wide ? BitConverter.ToUInt64(bytes, thunk) : BitConverter.ToUInt32(bytes, thunk);
                    if (name == 0) break;
                    if (name > 0x7ffffffd) continue; // Ordinal or an invalid name RVA.
                    string api = NativeAscii(bytes, sections, (uint)name + 2);
                    if (pipeLibrary) {
                        switch (api) {
                            case "CreateNamedPipeA": case "CreateNamedPipeW": case "ConnectNamedPipe":
                            case "CallNamedPipeA": case "CallNamedPipeW": case "TransactNamedPipe":
                            case "WaitNamedPipeA": case "WaitNamedPipeW":
                                namedPipes.Add(api); break;
                        }
                        continue;
                    }
                    switch (api) {
                        case "SendInput": case "mouse_event": case "keybd_event":
                            input.Add(api); break;
                        case "FindWindowA": case "FindWindowW": case "GetWindowTextA": case "GetWindowTextW":
                            windows.Add(api); break;
                    }
                }
            }
            if (input.Count == 0 || windows.Count == 0) return new string[0];
            namedPipeImports = namedPipes.ToArray();
            return input.Concat(windows).ToArray();
        }

        private sealed class NativeSectionSample {
            public int Header;
            public uint Source;
            public int Size;
            public int Priority;
            public int Destination;
            public int Copied;
        }

        public static NativeInspection InspectNativeSectionSample(Stream stream, int pe, int budget) {
            var result = new NativeInspection { Status = "Not a supported PE image" };
            // Store the original offsets separately. The regular inspector can then read a compact image with the original RVAs.
            stream.Position = pe;
            using (var reader = new BinaryReader(stream, Encoding.UTF8, true)) {
                var header = reader.ReadBytes(24);
                result.SampleBytes += header.Length;
                if (header.Length != 24 || BitConverter.ToUInt32(header, 0) != 0x4550) return result;
                int count = BitConverter.ToUInt16(header, 6);
                int optional = BitConverter.ToUInt16(header, 20);
                int tableSize = optional + count * 40;
                if (count < 1 || count > 96 || optional < 96 || optional > 4096 || 24 + tableSize >= budget)
                    return result;
                var table = reader.ReadBytes(tableSize);
                result.SampleBytes += table.Length;
                if (table.Length != tableSize) return result;
                var sections = new List<NativeSectionSample>();
                for (int i = 0; i < count; i++) {
                    int row = optional + i * 40;
                    uint size = BitConverter.ToUInt32(table, row + 16);
                    uint start = BitConverter.ToUInt32(table, row + 20);
                    Array.Clear(table, row + 16, 8);
                    if (size == 0 || start < (long)pe + 24 + tableSize || start + (long)size > stream.Length) continue;
                    string name = Encoding.ASCII.GetString(table, row, 8).TrimEnd('\0');
                    int priority = name == ".rdata" || name == ".idata" || name == ".data" ? 0 :
                        (BitConverter.ToUInt32(table, row + 36) & 0x20000000) != 0 || name == ".pdata" || name == ".xdata" ? 1 : 2;
                    sections.Add(new NativeSectionSample {
                        Header = 88 + row, Source = start, Size = (int)Math.Min(size, 2 * 1024 * 1024u), Priority = priority
                    });
                }
                if (sections.Count == 0) return result;
                int next = 88 + tableSize;
                int available = budget - result.SampleBytes;
                int payloadSize = (int)Math.Min(available, sections.Sum(section => (long)section.Size));
                var sample = new byte[next + payloadSize];
                sample[0] = 0x4d;
                sample[1] = 0x5a;
                Array.Copy(BitConverter.GetBytes(64), 0, sample, 60, 4);
                Array.Copy(header, 0, sample, 64, header.Length);
                Array.Copy(table, 0, sample, 88, table.Length);
                foreach (var section in sections.OrderBy(section => section.Priority).ThenBy(section => section.Size)) {
                    int length = Math.Min(sample.Length - next, section.Size);
                    if (length == 0) break;
                    stream.Position = section.Source;
                    int copied = 0;
                    while (copied < length) {
                        int read = stream.Read(sample, next + copied, length - copied);
                        if (read == 0) break;
                        copied += read;
                    }
                    if (copied == 0) continue;
                    section.Destination = next;
                    section.Copied = copied;
                    Array.Copy(BitConverter.GetBytes(copied), 0, sample, section.Header + 16, 4);
                    Array.Copy(BitConverter.GetBytes(next), 0, sample, section.Header + 20, 4);
                    next += copied;
                    result.SampleBytes += copied;
                }
                if (next == 88 + tableSize) return result;
                var review = InspectNativeStrings(sample);
                review.Limited = true;
                review.SampleBytes = result.SampleBytes;
                foreach (var hit in review.Hits) {
                    hit.Offset = OriginalNativeOffset(sections, hit.Offset);
                    if (hit.CodeReference >= 0) hit.CodeReference = OriginalNativeOffset(sections, hit.CodeReference);
                }
                return review;
            }
        }

        private static long OriginalNativeOffset(List<NativeSectionSample> sections, long offset) {
            foreach (var section in sections) {
                long delta = offset - section.Destination;
                if (delta >= 0 && delta < section.Copied) return section.Source + delta;
            }
            return -1;
        }

        public static NativeInspection InspectNativeStrings(byte[] bytes) {
            var result = new NativeInspection { Status = "Not a supported PE image" };
            if (bytes == null || bytes.Length < 64 || BitConverter.ToUInt16(bytes, 0) != 0x5A4D) return result;
            int pe = BitConverter.ToInt32(bytes, 60);
            if (pe < 64 || pe > bytes.Length - 26 || BitConverter.ToUInt32(bytes, pe) != 0x4550) return result;
            int machine = BitConverter.ToUInt16(bytes, pe + 4);
            int count = BitConverter.ToUInt16(bytes, pe + 6);
            int optionalSize = BitConverter.ToUInt16(bytes, pe + 20);
            int magic = BitConverter.ToUInt16(bytes, pe + 24);
            if ((BitConverter.ToUInt16(bytes, pe + 22) & 2) == 0 || count < 1 || count > 96 ||
                (magic != 0x10B && magic != 0x20B) || optionalSize < (magic == 0x10B ? 96 : 112) ||
                (long)pe + 24 + optionalSize + 40L * count > bytes.Length) return result;

            var sections = new List<NativeSection>();
            for (int i = 0; i < count; i++) {
                int header = pe + 24 + optionalSize + 40 * i;
                uint size = BitConverter.ToUInt32(bytes, header + 16);
                if (size == 0) continue;
                uint start = BitConverter.ToUInt32(bytes, header + 20);
                if (start < pe + 24 + optionalSize + 40L * count || start + (long)size > bytes.Length) {
                    result.Limited = true;
                    continue;
                }
                sections.Add(new NativeSection {
                    Name = Regex.Replace(Encoding.ASCII.GetString(bytes, header, 8).TrimEnd('\0'), "[^A-Za-z0-9_.-]", "_"),
                    Start = (int)start, End = (int)(start + size), Rva = BitConverter.ToUInt32(bytes, header + 12),
                    Executable = (BitConverter.ToUInt32(bytes, header + 36) & 0x20000000) != 0
                });
            }

            var hits = new List<NativeStringHit>();
            bool executable = (BitConverter.ToUInt16(bytes, pe + 22) & 0x2000) == 0;
            string[] namedPipeImports = new string[0];
            string[] inputImports = executable
                ? FindNativeInputImports(bytes, sections, pe + 24, optionalSize, magic == 0x20B, out namedPipeImports) : new string[0];
            bool minecraftTarget = false;
            byte[] target = Encoding.ASCII.GetBytes("Minecraft");
            byte[] targetWide = Encoding.Unicode.GetBytes("Minecraft");
            var offsets = new HashSet<int>();
            foreach (NativeSection section in sections) {
                for (int at = section.Start; at <= section.End - 6; at++) {
                    if (!minecraftTarget && inputImports.Length != 0 && !section.Executable && bytes[at] == 'M') {
                        minecraftTarget = NativeWindowName(bytes, section, at, target) || NativeWindowName(bytes, section, at, targetWide);
                    }
                    List<NativeLabel> labels;
                    if (!NativeLabels.TryGetValue(NativePatternKey(bytes, at), out labels)) continue;
                    foreach (NativeLabel label in labels) {
                        int key = bytes[at] ^ label.Bytes[0];
                        if (!NativePatternMatches(bytes, section, at, label, key) || !offsets.Add(at)) continue;
                        string encoding = label.Wide ? "UTF-16LE" : "ASCII";
                        if (key != 0) encoding += ", constant XOR";
                        hits.Add(new NativeStringHit {
                            Family = label.Family, Text = label.Text, Section = section.Name, Offset = at, Encoding = encoding
                        });
                    }
                    if (hits.Count >= 64) { result.Limited = true; break; }
                }
                if (hits.Count >= 64) break;
            }
            if (machine == 0x8664 && magic == 0x20B && hits.Count != 0) {
                int optional = pe + 24;
                uint entry = BitConverter.ToUInt32(bytes, optional + 16);
                bool hasExceptions = optionalSize >= 144 && BitConverter.ToUInt32(bytes, optional + 108) > 3;
                uint tableRva = hasExceptions ? BitConverter.ToUInt32(bytes, optional + 136) : 0;
                uint tableSize = hasExceptions ? BitConverter.ToUInt32(bytes, optional + 140) : 0;
                FindNativeCodeReferences(bytes, sections, hits, entry, tableRva, tableSize);
            }
            result.Status = "Inspected";
            result.Hits = hits.ToArray();
            if (minecraftTarget) {
                result.InputImports = inputImports;
                result.NamedPipeImports = namedPipeImports;
            }
            return result;
        }

        [DllImport("advapi32.dll", CharSet = CharSet.Unicode, EntryPoint = "RegLoadAppKeyW")]
        private static extern int RegLoadAppKey(string path, out SafeRegistryHandle key, int access, int options, int reserved);

        [DllImport("advapi32.dll", EntryPoint = "RegQueryInfoKeyW")]
        private static extern int RegQueryInfoKey(SafeRegistryHandle key, IntPtr className, IntPtr classLength,
            IntPtr reserved, IntPtr subKeys, IntPtr maxSubKeyLength, IntPtr maxClassLength, IntPtr values,
            IntPtr maxValueNameLength, IntPtr maxValueLength, IntPtr securityDescriptor, out long lastWrite);

        public static SafeRegistryHandle OpenAppHive(string path) {
            SafeRegistryHandle key;
            int result = RegLoadAppKey(path, out key, 0x20019, 0x1, 0);
            if (result != 0) {
                if (key != null) key.Dispose();
                throw new System.ComponentModel.Win32Exception(result);
            }
            return key;
        }

        public static DateTime? RegistryLastWrite(SafeRegistryHandle key) {
            long fileTime;
            if (RegQueryInfoKey(key, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero,
                IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, out fileTime) != 0 || fileTime <= 0) return null;
            return DateTime.FromFileTimeUtc(fileTime);
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern int QueryDosDevice(string name, StringBuilder target, int capacity);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(string path, uint access, uint share, IntPtr security, uint mode, uint flags, IntPtr template);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern uint GetFinalPathNameByHandle(SafeFileHandle handle, StringBuilder path, uint capacity, uint flags);

        [StructLayout(LayoutKind.Sequential)]
        private struct LiveMemoryRegion {
            public IntPtr Base, AllocationBase;
            public uint AllocationProtect;
            public UIntPtr Size;
            public uint State, Protect, Type;
        }

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern SafeFileHandle OpenProcess(uint access, bool inheritHandle, int processId);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetProcessTimes(SafeFileHandle process, out long created, out long exited,
            out long kernel, out long user);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint WaitForSingleObject(SafeFileHandle process, uint milliseconds);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern UIntPtr VirtualQueryEx(SafeFileHandle process, IntPtr address, out LiveMemoryRegion region, UIntPtr length);

        public static int? CountPrivateExecutableRegions(int processId, long expectedStart) {
            if (IntPtr.Size != 8 || expectedStart <= 0) return null;
            const uint queryAndSynchronize = 0x100400, waitTimeout = 258, committed = 0x1000, privateMemory = 0x20000;
            const uint executable = 0xF0;
            using (var handle = OpenProcess(queryAndSynchronize, false, processId)) {
                long created, exited, kernel, user;
                if (handle.IsInvalid || !GetProcessTimes(handle, out created, out exited, out kernel, out user) ||
                    created != expectedStart || WaitForSingleObject(handle, 0) != waitTimeout) return null;
                var budget = System.Diagnostics.Stopwatch.StartNew();
                long address = 0;
                int count = 0;
                UIntPtr size = (UIntPtr)Marshal.SizeOf(typeof(LiveMemoryRegion));
                for (int i = 0; i < 32768 && budget.ElapsedMilliseconds < 100; i++) {
                    LiveMemoryRegion region;
                    if (VirtualQueryEx(handle, new IntPtr(address), out region, size) == UIntPtr.Zero) {
                        const int InvalidParameter = 87;
                        return address > 0 && Marshal.GetLastWin32Error() == InvalidParameter &&
                            WaitForSingleObject(handle, 0) == waitTimeout
                            ? (int?)count : null;
                    }
                    if (region.State == committed && region.Type == privateMemory && (region.Protect & executable) != 0) count++;
                    long start = region.Base.ToInt64();
                    ulong length = region.Size.ToUInt64();
                    if (start < 0 || length == 0 || length > (ulong)(long.MaxValue - start)) return null;
                    long next = start + (long)length;
                    if (next <= address) return null;
                    address = next;
                }
                return null;
            }
        }

        public static string DevicePath(string drive) {
            var target = new StringBuilder(1024);
            return QueryDosDevice(drive, target, target.Capacity) > 0 ? target.ToString().Split('\0')[0] : null;
        }
        public static string LocalDirectoryTarget(string path) {
            const uint readAttributes = 0x80, shareAll = 7, openExisting = 3, directoryHandle = 0x02000000;
            using (var handle = CreateFile(path, readAttributes, shareAll, IntPtr.Zero, openExisting, directoryHandle, IntPtr.Zero)) {
                if (handle.IsInvalid) return null;
                var canonical = new StringBuilder(512);
                uint length = GetFinalPathNameByHandle(handle, canonical, (uint)canonical.Capacity, 0);
                if (length >= canonical.Capacity && length < 32768) {
                    canonical = new StringBuilder((int)length + 1);
                    length = GetFinalPathNameByHandle(handle, canonical, (uint)canonical.Capacity, 0);
                }
                if (length < 7 || length >= canonical.Capacity) return null;
                string resolved = canonical.ToString();
                if (!resolved.StartsWith(@"\\?\", StringComparison.Ordinal) || resolved[5] != ':' || resolved[6] != '\\') return null;
                return resolved.Substring(4);
            }
        }
        public static string FindDuplicateCodeEntry(ZipArchive archive, string[] metadataPaths) {
            var metadata = new HashSet<string>(metadataPaths, StringComparer.Ordinal);
            var seen = new HashSet<string>(StringComparer.Ordinal);
            foreach (var entry in archive.Entries) {
                string path = entry.FullName;
                if ((path.EndsWith(".class", StringComparison.Ordinal) || metadata.Contains(path)) && !seen.Add(path)) {
                    return path;
                }
            }
            return null;
        }
        public static IEnumerable<ZipArchiveEntry> PrioritizedBundles(ZipArchive archive, HashSet<string> declared) {
            if (declared.Count > 0) {
                foreach (var entry in archive.Entries) {
                    if (declared.Contains(entry.FullName)) yield return entry;
                }
            }
            foreach (var entry in archive.Entries) {
                string path = entry.FullName;
                if (!declared.Contains(path) && (path.EndsWith(".jar", StringComparison.OrdinalIgnoreCase) ||
                    path.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))) yield return entry;
            }
        }
        public static MemoryStream ReadBundledArchive(ZipArchiveEntry entry, byte[] buffer) {
            var memory = new MemoryStream();
            try {
                using (var input = entry.Open()) {
                    long length = entry.Length;
                    int read;
                    while ((read = input.Read(buffer, 0, buffer.Length)) != 0) {
                        if (memory.Length + read > length) throw new InvalidDataException("Archive exceeded declared length.");
                        memory.Write(buffer, 0, read);
                    }
                }
                memory.Position = 0;
                return memory;
            } catch {
                memory.Dispose();
                throw;
            }
        }
        public static string FabricContentDigest(ZipArchive archive) {
            if (archive.Entries.Count > 2000) throw new InvalidDataException("Library archive limit.");
            var entries = new SortedDictionary<string, string>(StringComparer.Ordinal);
            long total = 0;
            using (var hash = SHA256.Create()) {
                foreach (var entry in archive.Entries) {
                    string path = entry.FullName;
                    if (entry.Name.Length == 0) continue;
                    if (path.StartsWith("META-INF/", StringComparison.Ordinal) &&
                        path.IndexOf('/', 9) < 0 &&
                        (path.EndsWith(".RSA", StringComparison.OrdinalIgnoreCase) ||
                         path.EndsWith(".SF", StringComparison.OrdinalIgnoreCase) ||
                         path.EndsWith(".DSA", StringComparison.OrdinalIgnoreCase) ||
                         path.EndsWith(".EC", StringComparison.OrdinalIgnoreCase))) continue;
                    if ((total += entry.Length) > 32 * 1024 * 1024) throw new InvalidDataException("Library archive limit.");
                    using (var stream = entry.Open()) {
                        if (path == "META-INF/MANIFEST.MF") {
                            if (entry.Length > 65536) throw new InvalidDataException("Manifest limit.");
                            using (var reader = new StreamReader(stream)) {
                                string manifest = reader.ReadToEnd().Replace("\r\n", "\n").TrimEnd('\n');
                                string[] sections = manifest.Split(new[] { "\n\n" }, StringSplitOptions.None);
                                for (int i = 1; i < sections.Length; i++) {
                                    foreach (string line in sections[i].Split('\n')) {
                                        if (!line.StartsWith("Name: ", StringComparison.Ordinal) &&
                                            !line.StartsWith(" ", StringComparison.Ordinal) &&
                                            line.IndexOf("-Digest: ", StringComparison.Ordinal) < 0)
                                            throw new InvalidDataException("Unexpected manifest section.");
                                    }
                                }
                                entries.Add(path, BitConverter.ToString(hash.ComputeHash(Encoding.UTF8.GetBytes(sections[0]))));
                            }
                        } else entries.Add(path, BitConverter.ToString(hash.ComputeHash(stream)));
                    }
                }
                var summary = new StringBuilder();
                foreach (var entry in entries) summary.Append(entry.Key.Length).Append(':').Append(entry.Key).Append(entry.Value);
                return BitConverter.ToString(hash.ComputeHash(Encoding.UTF8.GetBytes(summary.ToString())));
            }
        }
        public static string ClassContentDigest(ZipArchive archive, HashSet<int> expectedCounts, int maxCount) {
            var classes = new List<ZipArchiveEntry>();
            long totalBytes = 0;
            foreach (var entry in archive.Entries) {
                if (!entry.FullName.EndsWith(".class", StringComparison.Ordinal)) continue;
                if (classes.Count == maxCount || entry.Length < 4 || entry.Length > 1024 * 1024 ||
                    (totalBytes += entry.Length) > 64 * 1024 * 1024) return null;
                classes.Add(entry);
            }
            if (!expectedCounts.Contains(classes.Count)) return null;
            return DigestClasses(classes);
        }
        public static string SelectedClassDigest(ZipArchive archive, string[] paths) {
            var classes = new List<ZipArchiveEntry>(paths.Length);
            foreach (string path in paths) {
                var entry = archive.GetEntry(path);
                if (entry == null || !entry.FullName.Equals(path, StringComparison.Ordinal) ||
                    entry.Length < 4 || entry.Length > 1024 * 1024) return null;
                classes.Add(entry);
            }
            return DigestClasses(classes);
        }
        private static string DigestClasses(List<ZipArchiveEntry> classes) {
            var hashes = new List<string>(classes.Count);
            using (var sha = SHA256.Create()) {
                foreach (var entry in classes) {
                    using (var reader = new BinaryReader(entry.Open())) {
                        byte[] bytes = reader.ReadBytes((int)entry.Length + 1);
                        if (bytes.Length != entry.Length || bytes[0] != 0xca || bytes[1] != 0xfe || bytes[2] != 0xba || bytes[3] != 0xbe) return null;
                        hashes.Add(BitConverter.ToString(sha.ComputeHash(bytes)).Replace("-", ""));
                    }
                }
                hashes.Sort(StringComparer.Ordinal);
                return BitConverter.ToString(sha.ComputeHash(Encoding.ASCII.GetBytes(String.Join("\n", hashes)))).Replace("-", "");
            }
        }
        private static int Byte(BinaryReader reader) { return reader.ReadByte(); }
        private static int Short(BinaryReader reader) { return (Byte(reader) << 8) | Byte(reader); }
        private static void Skip(BinaryReader reader, int count) {
            for (int i = 0; i < count; i++) Byte(reader);
        }

        [Flags]
        internal enum GameAction : long {
            None = 0, Tick = 1, Target = 2, Attack = 4, Use = 8, Slot = 16, Inventory = 32,
            Input = 64, Totem = 128, Reach = 256, AttributeWrite = 512, Movement = 1024, Aim = 2048,
            GamePacket = 4096, Send = 8192, TickRegister = 16384, TickHandler = 32768, CombatKey = 65536,
            PacketTypeCheck = 131072, Cancel = 262144, Crystal = 524288, Anchor = 1048576, Glowstone = 2097152,
            Offhand = 4194304, StackItem = 8388608, OffhandSwap = 16777216, PacketWrite = 33554432,
            QueueAdd = 67108864, QueueTake = 134217728, TargetedAttack = 268435456, CallbackReturn = 536870912,
            RotationPacket = 1L << 30, VelocityPacket = 1L << 31, KeyRelease = 1L << 32,
            BlockUse = 1L << 33, Below = 1L << 34, BlockState = 1L << 35, QuickMove = 1L << 36,
            Container = 1L << 37, SlotRead = 1L << 38, Armor = 1L << 39,
            DepthOff = 1L << 40, EntityList = 1L << 41, WorldOutline = 1L << 42,
            CooldownReset = 1L << 43, LocalPlayer = 1L << 44, EntityId = 1L << 45, DepthOn = 1L << 46, DepthOutline = 1L << 47, ReadHitbox = 1L << 48, ExpandHitbox = 1L << 49, TracedEntityAttack = 1L << 50,
            CrystalEntity = 1L << 51, Elytra = 1L << 52, ChestSlot = 1L << 53, TotemOffhandButton = 1L << 54,
            OffhandButton = 1L << 55, FishingRod = 1L << 56, FishingBite = 1L << 57, ItemUseCall = 1L << 58,
            FishingReaction = 1L << 59, CameraTarget = 1L << 60, DetachedCamera = 1L << 61, FishingRodCheck = 1L << 62
        }

        internal sealed class MethodActions {
            public string Key, Name, Path, Owner, Archive, Fingerprint;
            public GameAction Actions;
            public bool DecryptedClass, ForgeEntry;
            public bool ClearsMiningDelay, ClearsOwnMiningDelay, ReadsMiningState, GroundDuringFall;
            public bool ReturnsUnscaledItemSpeed, SetsUnscaledItemSpeed;
            public bool ReturnsFalse, SetsFalse, ForcesMiningProgress, ForcesOwnMiningProgress, SendsMiningCompletion, SendsGroundDuringFall;
            public bool ScansBlockRegion;
            public bool ReadsWorldEntities, ReadsInterpolatedPosition, ReadsEntityWidth, ReadsEntityHeight, HudRenderMethod;
            public int HudOutlineCalls;
            public List<string> Calls;
            public List<int> TickCallbacks;
            public List<string> QueueFields;
            public List<BlockCacheAccess> BlockCacheWrites, BlockCacheDraws;
            public List<string> Hooks, MixinTargets;
            public List<string> ModuleLabels;
            public List<string> CleartextReviewLabels;
            public List<KeyValuePair<string, byte[]>> EncodedLabels;
            public int? LabelDecoderKey;
            public string PayloadResource, PayloadReader, PayloadKeyField;
            public Dictionary<string, byte[]> LiteralByteFields;
            public bool ConstructsOpaqueString, ReadsEncodedString;
            public List<string> InitializedArrayFields;
            public List<KeyValuePair<string, string>> ArrayStringCalls;
            public List<string> LiteralStringCalls;

            internal MethodActions InArchive(string archive) {
                var copy = (MethodActions)MemberwiseClone();
                copy.Archive = archive;
                return copy;
            }
        }

        internal sealed class BlockCacheAccess {
            public string Field, Element, Draw;
            public int OutlineCalls;
        }

        public sealed class CombatGraph {
            private readonly Dictionary<string, MethodActions> methods = new Dictionary<string, MethodActions>(StringComparer.Ordinal);
            private readonly HashSet<string> callbacks = new HashSet<string>(StringComparer.Ordinal);
            private readonly HashSet<string> owners = new HashSet<string>(StringComparer.Ordinal);
            private readonly HashSet<string> duplicates = new HashSet<string>(StringComparer.Ordinal);
            private int classes, visits;
            private long classBytes;
            private bool limited, ambiguous;

            internal bool Reserve(long size) {
                if (++classes > 8000 || (classBytes += size) > 64 * 1024 * 1024) { limited = true; return false; }
                return true;
            }

            internal bool TryReserve(int count, long bytes) {
                if (classes + count > 8000 || classBytes + bytes > 64 * 1024 * 1024) return false;
                classes += count;
                classBytes += bytes;
                return true;
            }

            internal void Merge(Dictionary<string, MethodActions> parsedMethods, HashSet<string> targets, List<string> parsedOwners, string archive) {
                foreach (string owner in parsedOwners) if (!owners.Add(owner)) duplicates.Add(owner);
                callbacks.UnionWith(targets);
                foreach (var method in parsedMethods.Values) {
                    if (methods.Count >= 40000) { limited = true; break; }
                    methods[method.Key] = method.InArchive(archive);
                }
            }

            private void Trace(MethodActions root, MethodActions current, GameAction prior, bool crossed, int depth,
                List<MethodActions> chain, HashSet<string> hits) {
                if (++visits > 100000 || hits.Count >= 60) { limited = true; return; }
                if (duplicates.Contains(current.Owner)) { ambiguous = true; return; }
                GameAction flags = prior | current.Actions;
                if (crossed) {
                    string kind = null;
                    if (Has(current.Actions, GameAction.TotemOffhandButton) ||
                        (Has(current.Actions, GameAction.OffhandButton) &&
                         Has(flags, GameAction.Totem | GameAction.StackItem | GameAction.Offhand)))
                        kind = "totem checks connected to an explicit offhand swap";
                    else if (Has(current.Actions, GameAction.OffhandSwap)) kind = "totem inventory action with an offhand check";
                    else if (Has(current.Actions, GameAction.TracedEntityAttack))
                        kind = "entity from a hit result flows into an attack";
                    else if (Has(current.Actions, GameAction.Target | GameAction.RotationPacket | GameAction.Send) &&
                        (current.Actions & (GameAction.Attack | GameAction.BlockUse)) != 0)
                        kind = "target-linked rotation packet send with connected combat or placement";
                    else if (Has(flags, GameAction.Target | GameAction.Anchor | GameAction.Glowstone | GameAction.Slot | GameAction.Use) &&
                        Has(current.Actions, GameAction.Use)) kind = "targeted anchor and glowstone interaction";
                    else if (Has(flags, GameAction.Target) && (current.Actions & (GameAction.Attack | GameAction.Use)) != 0)
                        kind = Has(flags, GameAction.Crystal) ? "targeted crystal combat action" :
                            Has(flags, GameAction.Slot) ? "targeted slot swap and combat action" : "targeted combat action";
                    if (kind != null) {
                        var path = new StringBuilder();
                        foreach (var step in chain) path.Append(step.Archive).Append(" > ").Append(step.Name).Append(" -> ");
                        path.Append(current.Archive).Append(" > ").Append(current.Name);
                        hits.Add(kind + "|" + path.ToString());
                    }
                }
                if (depth == 3 || current.Calls == null) return;
                chain.Add(current);
                foreach (string call in current.Calls) {
                    MethodActions next;
                    if (methods.TryGetValue(call, out next) && !chain.Contains(next))
                        Trace(root, next, flags, crossed || root.Archive != next.Archive, depth + 1, chain, hits);
                    if (visits > 100000 || hits.Count >= 60) break;
                }
                chain.RemoveAt(chain.Count - 1);
            }

            public string[] FindBundleCombat() {
                var hits = new HashSet<string>(StringComparer.Ordinal);
                foreach (var method in methods.Values) {
                    if (callbacks.Contains(method.Key) || Has(method.Actions, GameAction.TickHandler))
                        Trace(method, method, GameAction.None, false, 0, new List<MethodActions>(), hits);
                    if (visits > 100000 || hits.Count >= 60) { limited = true; break; }
                }
                var result = new List<string>(hits);
                if (limited) result.Add("LIMIT");
                if (ambiguous) result.Add("AMBIGUOUS");
                return result.ToArray();
            }
        }

        private sealed class ClassSymbols {
            public bool FingerprintMethods;
            public string[] Text;
            public byte[] Tag;
            public int[] A, B;
            public bool TraceHitEntity, TraceClassDefinition, LoaderSuperclass, TraceEmbeddedPayload;
            public string Name(int index) { return Text[A[index]]; }
            public string MethodKey(int index) {
                return Name(A[index]) + "." + Text[A[B[index]]] + Text[B[B[index]]];
            }
        }

        private static int Int32BE(BinaryReader reader) { return (Short(reader) << 16) | Short(reader); }
        private static int Int32BE(byte[] code, int i) {
            return (code[i] << 24) | (code[i + 1] << 16) | (code[i + 2] << 8) | code[i + 3];
        }
        private static int EndOfAttribute(BinaryReader reader, int length) {
            long end = reader.BaseStream.Position + length;
            if (length < 0 || end > reader.BaseStream.Length) throw new InvalidDataException("Truncated class attribute.");
            return (int)end;
        }

        private static int OpcodeEnd(byte[] code, int i) {
            int op = code[i];
            if (op == 170 || op == 171) {
                int data = (i + 4) & ~3;
                long count = op == 170 ? (long)Int32BE(code, data + 8) - Int32BE(code, data + 4) + 1 : Int32BE(code, data + 4);
                long end = data + (op == 170 ? 12 : 8) + count * (op == 170 ? 4 : 8);
                if (count < 0 || end > code.Length) throw new InvalidDataException("Invalid switch table.");
                return (int)end;
            }
            if (op == 196) {
                int nested = code[i + 1];
                if (nested == 132) return i + 6;
                if ((nested >= 21 && nested <= 25) || (nested >= 54 && nested <= 58) || nested == 169) return i + 4;
                throw new InvalidDataException("Invalid wide instruction.");
            }
            if (op == 185 || op == 186 || op == 200 || op == 201) return i + 5;
            if (op == 197) return i + 4;
            if (op == 17 || op == 19 || op == 20 || op == 132 || (op >= 153 && op <= 168) ||
                (op >= 178 && op <= 184) || op == 187 || op == 189 || op == 192 || op == 193 || op == 198 || op == 199) return i + 3;
            if (op == 16 || op == 18 || (op >= 21 && op <= 25) || (op >= 54 && op <= 58) || op == 169 || op == 188) return i + 2;
            if (op > 201) throw new InvalidDataException("Reserved bytecode instruction.");
            return i + 1;
        }

        private static bool IsGameplayPacket(string type) {
            return type != null && (type.StartsWith("net/minecraft/network/packet/c2s/play/", StringComparison.Ordinal) ||
                type.StartsWith("net/minecraft/network/packet/s2c/play/", StringComparison.Ordinal) ||
                type.StartsWith("net/minecraft/network/protocol/game/Serverbound", StringComparison.Ordinal) ||
                type.StartsWith("net/minecraft/network/protocol/game/Clientbound", StringComparison.Ordinal) ||
                type == "net/minecraft/class_2824" || type == "net/minecraft/class_2813" || type == "net/minecraft/class_2886" ||
                type == "net/minecraft/class_2868" || type == "net/minecraft/class_2828");
        }

        private static bool IsQueue(string type) {
            return type == "java/util/Queue" || type == "java/util/Deque" || type == "java/util/ArrayDeque" ||
                type == "java/util/LinkedList" || type == "java/util/concurrent/ConcurrentLinkedQueue" ||
                type == "java/util/concurrent/ConcurrentLinkedDeque";
        }

        private static bool IsVelocityPacket(string type) {
            return type == "net/minecraft/class_2743" || type == "net/minecraft/network/packet/s2c/play/EntityVelocityUpdateS2CPacket" ||
                type == "net/minecraft/network/protocol/game/ClientboundSetEntityMotionPacket" ||
                type == "net/minecraft/network/play/server/S12PacketEntityVelocity";
        }

        private static bool IsContainer(string type) {
            return type == "net/minecraft/class_1707" || type == "net/minecraft/screen/GenericContainerScreenHandler" ||
                type == "net/minecraft/world/inventory/ChestMenu" || type == "net/minecraft/inventory/ContainerChest";
        }

        private static GameAction LegacyAction(string owner, string name) {
            switch (owner) {
                case "net/minecraft/client/Minecraft":
                    if (name == "clickMouse" || name == "func_147116_af") return GameAction.Attack;
                    if (name == "rightClickMouse" || name == "func_147121_ag") return GameAction.Use;
                    if (name == "objectMouseOver" || name == "field_71476_x") return GameAction.Target;
                    break;
                case "net/minecraft/client/multiplayer/PlayerControllerMP":
                    if (name == "attackEntity" || name == "func_78764_a") return GameAction.Attack;
                    if (name == "windowClick" || name == "func_78753_a") return GameAction.Inventory;
                    if (name == "onPlayerRightClick" || name == "func_178890_a") return GameAction.Use | GameAction.BlockUse;
                    break;
                case "net/minecraft/client/network/NetHandlerPlayClient":
                    if (name == "addToSendQueue" || name == "func_147297_a") return GameAction.Send;
                    break;
                case "net/minecraft/network/NetworkManager":
                    if (name == "sendPacket" || name == "func_179290_a") return GameAction.Send;
                    break;
                case "net/minecraft/network/play/client/C03PacketPlayer$C05PacketPlayerLook":
                case "net/minecraft/network/play/client/C03PacketPlayer$C06PacketPlayerPosLook":
                    if (name == "<init>") return GameAction.RotationPacket;
                    break;
            }
            return GameAction.None;
        }

        private static GameAction IdentifyAction(string owner, string name, int opcode, int previousOpcode, int previousConstant) {
            if (owner == "org/spongepowered/asm/mixin/injection/callback/CallbackInfo" ||
                owner == "org/spongepowered/asm/mixin/injection/callback/CallbackInfoReturnable") {
                if (name == "cancel") return GameAction.Cancel;
                if (name == "setReturnValue") return GameAction.CallbackReturn;
            }
            if (owner == "net/fabricmc/fabric/api/event/Event" && name == "register") return GameAction.TickRegister;
            if (owner == "net/fabricmc/fabric/api/client/event/lifecycle/v1/ClientTickEvents" &&
                (name == "START_CLIENT_TICK" || name == "END_CLIENT_TICK")) return GameAction.Tick;
            if (opcode >= 182 && IsQueue(owner)) {
                if (name == "add" || name == "offer" || name == "addLast" || name == "offerLast") return GameAction.QueueAdd;
                if (name == "poll" || name == "remove" || name == "pollFirst" || name == "removeFirst") return GameAction.QueueTake;
            }
            if (opcode >= 182 && ((owner == "com/mojang/blaze3d/systems/RenderSystem" && name == "disableDepthTest") ||
                (owner == "org/lwjgl/opengl/GL11" && name == "glDisable" && previousConstant == 2929))) return GameAction.DepthOff;
            if (opcode >= 182 && ((owner == "com/mojang/blaze3d/systems/RenderSystem" && name == "enableDepthTest") ||
                (owner == "org/lwjgl/opengl/GL11" && name == "glEnable" && previousConstant == 2929))) return GameAction.DepthOn;
            if (!owner.StartsWith("net/minecraft/", StringComparison.Ordinal)) return GameAction.None;
            GameAction legacy = LegacyAction(owner, name);
            if (legacy != GameAction.None) return legacy;
            if (name == "<init>" && (owner.EndsWith("/PlayerMoveC2SPacket$LookAndOnGround", StringComparison.Ordinal) ||
                owner.EndsWith("/PlayerMoveC2SPacket$Full", StringComparison.Ordinal) ||
                owner.EndsWith("/ServerboundMovePlayerPacket$Rot", StringComparison.Ordinal) ||
                owner.EndsWith("/ServerboundMovePlayerPacket$PosRot", StringComparison.Ordinal) ||
                owner == "net/minecraft/class_2828$class_2831" || owner == "net/minecraft/class_2828$class_2830")) return GameAction.RotationPacket;
            if (IsVelocityPacket(owner)) {
                if (opcode == 181) return GameAction.PacketWrite | GameAction.VelocityPacket;
                if (opcode >= 182 && (name == "getEntityId" || name == "getId" || name == "method_11818")) return GameAction.VelocityPacket | GameAction.EntityId;
            }
            if (opcode == 178 && (owner == "net/minecraft/class_1713" || owner.EndsWith("/SlotActionType", StringComparison.Ordinal) ||
                owner.EndsWith("/ClickType", StringComparison.Ordinal)) && (name == "QUICK_MOVE" || name == "field_7794")) return GameAction.QuickMove;
            if (opcode == 178 && (owner == "net/minecraft/class_1304" || owner.EndsWith("/EquipmentSlot", StringComparison.Ordinal)) &&
                (name == "HEAD" || name == "CHEST" || name == "field_6174" || name == "LEGS" || name == "FEET"))
                return name == "CHEST" || name == "field_6174" ? GameAction.Armor | GameAction.ChestSlot : GameAction.Armor;
            if (opcode >= 182 && (owner == "net/minecraft/class_238" || owner.EndsWith("/Box", StringComparison.Ordinal) ||
                owner.EndsWith("/AABB", StringComparison.Ordinal)) &&
                (name == "expand" || name == "inflate" || name == "method_1014")) return GameAction.ExpandHitbox;
            if (opcode >= 182 && (name == "getBoundingBox" || name == "method_5829") &&
                (owner == "net/minecraft/class_1297" || owner.EndsWith("/Entity", StringComparison.Ordinal) ||
                 owner.EndsWith("/PlayerEntity", StringComparison.Ordinal))) return GameAction.ReadHitbox;
            if (opcode >= 182 && (owner == "net/minecraft/class_2338" || owner.EndsWith("/BlockPos", StringComparison.Ordinal)) &&
                (name == "down" || name == "below" || name == "method_10074")) return GameAction.Below;
            if (opcode >= 182 && (name == "getBlockState" || name == "method_8320") &&
                (owner.StartsWith("net/minecraft/world/", StringComparison.Ordinal) || owner == "net/minecraft/class_638" ||
                    owner == "net/minecraft/class_1922" || owner == "net/minecraft/class_1937" || owner.EndsWith("/ClientWorld", StringComparison.Ordinal))) return GameAction.BlockState;
            if (opcode >= 182 && (owner == "net/minecraft/class_1703" || IsContainer(owner) ||
                owner.EndsWith("/ScreenHandler", StringComparison.Ordinal) || owner.EndsWith("/AbstractContainerMenu", StringComparison.Ordinal)) &&
                (name == "getSlot" || name == "method_7611")) return GameAction.SlotRead;
            if (opcode >= 182 && (owner == "net/minecraft/class_638" || owner == "net/minecraft/class_1937" || owner == "net/minecraft/class_1924" ||
                owner.EndsWith("/ClientWorld", StringComparison.Ordinal) || owner.EndsWith("/ClientLevel", StringComparison.Ordinal) ||
                owner.EndsWith("/World", StringComparison.Ordinal) || owner.EndsWith("/Level", StringComparison.Ordinal)) &&
                (name == "getPlayers" || name == "method_18456" || name == "players" || name == "getOtherEntities" || name == "getEntities")) return GameAction.EntityList;
            if (opcode >= 182 && (owner == "net/minecraft/class_761" || owner == "net/minecraft/class_9974" ||
                owner.EndsWith("/WorldRenderer", StringComparison.Ordinal) ||
                owner.EndsWith("/LevelRenderer", StringComparison.Ordinal) || owner.EndsWith("/ShapeRenderer", StringComparison.Ordinal) ||
                owner.EndsWith("/VertexRendering", StringComparison.Ordinal)) &&
                (name == "drawBox" || name == "method_22981" || name == "method_62296" || name == "renderLineBox" || name == "drawOutline")) return GameAction.WorldOutline;
            if (opcode == 181 && IsGameplayPacket(owner)) return GameAction.PacketWrite;
            if ((owner == "net/minecraft/class_1304" || owner.EndsWith("/EquipmentSlot", StringComparison.Ordinal)) &&
                opcode == 178 && (name == "OFFHAND" || name == "field_6171")) return GameAction.Offhand;
            if (opcode >= 182 && (name == "getOffHandStack" || name == "getOffhandItem" || name == "method_6079"))
                return GameAction.Offhand;
            if ((owner == "net/minecraft/class_1799" || owner.EndsWith("/ItemStack", StringComparison.Ordinal)) &&
                opcode >= 182 && (name == "getItem" || name == "isOf" || name == "is" || name == "method_7909" ||
                                  name == "method_31574")) return GameAction.StackItem;
            bool write = opcode == 179 || opcode == 181;
            if ((owner == "net/minecraft/class_1802" || owner == "net/minecraft/item/Items" || owner == "net/minecraft/world/item/Items") &&
                (name == "field_8288" || name == "TOTEM_OF_UNDYING")) return GameAction.Totem;
            if (owner == "net/minecraft/class_1802" || owner == "net/minecraft/item/Items" || owner == "net/minecraft/world/item/Items") {
                if (opcode == 178 && (name == "FISHING_ROD" || name == "field_8378")) return GameAction.FishingRod;
                if (name == "END_CRYSTAL" || name == "field_8301") return GameAction.Crystal;
                if (name == "ELYTRA" || name == "field_8833") return GameAction.Elytra;
                if (name == "RESPAWN_ANCHOR" || name == "field_23141") return GameAction.Anchor;
                if (name == "GLOWSTONE" || name == "field_8801") return GameAction.Glowstone;
            }
            if ((owner == "net/minecraft/block/Blocks" || owner == "net/minecraft/world/level/block/Blocks" || owner == "net/minecraft/class_2246") &&
                (name == "RESPAWN_ANCHOR" || name == "field_23152")) return GameAction.Anchor;
            if ((owner == "net/minecraft/class_5134" || owner.EndsWith("/EntityAttributes", StringComparison.Ordinal) ||
                 owner == "net/minecraft/world/entity/ai/attributes/Attributes") &&
                (name == "field_47759" || name == "ENTITY_INTERACTION_RANGE" || name == "PLAYER_ENTITY_INTERACTION_RANGE")) return GameAction.Reach;
            if (owner == "net/minecraft/class_310" || owner == "net/minecraft/client/MinecraftClient" || owner == "net/minecraft/client/Minecraft") {
                if (opcode == 182 && (name == "setCameraEntity" || name == "method_1504" || name == "m_91118_")) return GameAction.CameraTarget;
                if (opcode == 180 && (name == "player" || name == "field_1724")) return GameAction.LocalPlayer;
                if (opcode == 181 && previousOpcode == 3 && (name == "itemUseCooldown" || name == "field_1752" || name == "rightClickDelay")) return GameAction.CooldownReset;
                if (name == "field_1765" || name == "field_1692" || name == "crosshairTarget" || name == "targetedEntity" ||
                    name == "hitResult" || name == "crosshairPickEntity") return GameAction.Target;
                if (name == "method_1536" || name == "doAttack" || name == "startAttack") return GameAction.Attack;
                if (name == "method_1583" || name == "doItemUse" || name == "startUseItem") return GameAction.Use | GameAction.ItemUseCall;
            }
            if (owner == "net/minecraft/class_636" || owner.EndsWith("/ClientPlayerInteractionManager", StringComparison.Ordinal) ||
                owner.EndsWith("/MultiPlayerGameMode", StringComparison.Ordinal)) {
                if (name == "method_2918" || name == "method_75407" || name == "attackEntity" || name == "attackWithPiercingWeapon" || name == "attack") return GameAction.Attack;
                if (name == "method_2896" || name == "interactBlock" || name == "useItemOn") return GameAction.Use | GameAction.BlockUse;
                if (name == "method_2919" || name == "interactItem" || name == "useItem") return GameAction.Use | GameAction.ItemUseCall;
                if (name == "method_2906" || name == "clickSlot" || name == "handleInventoryMouseClick") return GameAction.Inventory;
            }
            if (owner == "net/minecraft/class_1661" || owner.EndsWith("/PlayerInventory", StringComparison.Ordinal) ||
                owner == "net/minecraft/world/entity/player/Inventory") {
                if (name == "method_61496" || name == "setSelectedSlot" || name == "setSelectedItemSlot" ||
                    (write && (name == "field_7545" || name == "selectedSlot" || name == "selected"))) return GameAction.Slot;
            }
            if ((owner == "net/minecraft/class_304" || owner.EndsWith("/KeyBinding", StringComparison.Ordinal) ||
                 owner.EndsWith("/KeyMapping", StringComparison.Ordinal)) &&
                (name == "method_23481" || name == "setPressed" || name == "setDown" || name == "onKeyPressed"))
                return previousOpcode == 3 && name != "onKeyPressed" ? GameAction.Input | GameAction.KeyRelease : GameAction.Input;
            if ((owner == "net/minecraft/class_315" || owner.EndsWith("/GameOptions", StringComparison.Ordinal) ||
                 owner == "net/minecraft/client/Options") &&
                (name == "field_1886" || name == "field_1904" || name == "attackKey" || name == "useKey" || name == "keyAttack" || name == "keyUse")) return GameAction.CombatKey;
            if ((owner == "net/minecraft/class_1324" || owner.EndsWith("/EntityAttributeInstance", StringComparison.Ordinal) ||
                 owner.EndsWith("/AttributeInstance", StringComparison.Ordinal)) && (name == "method_6192" || name == "setBaseValue")) return GameAction.AttributeWrite;
            if (owner == "net/minecraft/class_1297" || owner == "net/minecraft/class_746" || owner == "net/minecraft/class_1657" ||
                owner.EndsWith("/Entity", StringComparison.Ordinal) || owner.EndsWith("/LocalPlayer", StringComparison.Ordinal) ||
                owner.EndsWith("/ClientPlayerEntity", StringComparison.Ordinal) || owner.EndsWith("/PlayerEntity", StringComparison.Ordinal)) {
                if (name == "getId" || name == "method_5628") return GameAction.EntityId;
                if (name == "method_36456" || name == "method_36457" || name == "setYaw" || name == "setPitch" || name == "setYRot" || name == "setXRot") return GameAction.Aim;
                if (name == "method_18799" || name == "method_18800" || name == "setVelocity" || name == "setDeltaMovement") return GameAction.Movement;
            }
            if ((owner == "net/minecraft/class_2535" || owner == "net/minecraft/class_634" || owner == "net/minecraft/class_8673" ||
                 owner.EndsWith("/Connection", StringComparison.Ordinal) || owner.EndsWith("/ClientConnection", StringComparison.Ordinal) ||
                 owner.EndsWith("/ClientPacketListener", StringComparison.Ordinal) || owner.EndsWith("/ClientPlayNetworkHandler", StringComparison.Ordinal)) &&
                (name == "method_10743" || name == "method_52787" || name == "send" || name == "sendPacket")) return GameAction.Send;
            if ((name == "<init>" || name == "attack" || name == "createAttackPacket" || name == "method_34206") &&
                (owner == "net/minecraft/class_2824" || owner == "net/minecraft/class_2813" || owner == "net/minecraft/class_2886" ||
                 owner == "net/minecraft/class_2868" || owner.EndsWith("/ServerboundInteractPacket", StringComparison.Ordinal) ||
                 owner.EndsWith("/ServerboundContainerClickPacket", StringComparison.Ordinal) || owner.EndsWith("/ServerboundUseItemPacket", StringComparison.Ordinal) ||
                 owner.EndsWith("/ServerboundSetCarriedItemPacket", StringComparison.Ordinal) || owner.EndsWith("/PlayerInteractEntityC2SPacket", StringComparison.Ordinal) ||
                 owner.EndsWith("/ClickSlotC2SPacket", StringComparison.Ordinal) || owner.EndsWith("/PlayerInteractItemC2SPacket", StringComparison.Ordinal) ||
                 owner.EndsWith("/UpdateSelectedSlotC2SPacket", StringComparison.Ordinal))) return GameAction.GamePacket;
            return GameAction.None;
        }

        private static HashSet<int> GetControlFlowBoundaries(byte[] code, BinaryReader reader) {
            var joins = new HashSet<int>();
            for (int i = 0; i < code.Length;) {
                int op = code[i], next = OpcodeEnd(code, i);
                if (next > code.Length) throw new InvalidDataException("Truncated bytecode instruction.");
                if ((op >= 153 && op <= 168) || op == 198 || op == 199) joins.Add(i + (short)((code[i + 1] << 8) | code[i + 2]));
                if (op == 200 || op == 201) joins.Add(i + Int32BE(code, i + 1));
                if (op == 170 || op == 171) {
                    int data = (i + 4) & ~3;
                    joins.Add(i + Int32BE(code, data));
                    for (int j = data + 12; j < next; j += (op == 170 ? 4 : 8)) joins.Add(i + Int32BE(code, j));
                }
                i = next;
            }
            int handlers = Short(reader);
            for (int h = 0; h < handlers; h++) {
                Skip(reader, 4);
                joins.Add(Short(reader));
                Skip(reader, 2);
            }
            return joins;
        }

        private static bool IsHitEntityExtractor(string owner, string name) {
            return (name == "getEntity" || name == "method_17782") &&
                (owner == "net/minecraft/class_3966" || owner.EndsWith("/EntityHitResult", StringComparison.Ordinal));
        }

        private static int ReferenceSlot(byte[] code, int offset, int indexed, int compact) {
            if (offset < 0) return -1;
            int op = code[offset];
            if (op == indexed) return code[offset + 1];
            return op >= compact && op < compact + 4 ? op - compact : -1;
        }

        private static bool IsClientCameraActor(string owner) {
            return owner == "net/minecraft/class_745" || owner == "net/minecraft/client/network/OtherClientPlayerEntity" ||
                owner == "net/minecraft/client/player/RemotePlayer";
        }

        private static bool IsMiningController(string owner) {
            return owner == "net/minecraft/class_636" || owner == "net/minecraft/client/network/ClientPlayerInteractionManager" ||
                owner == "net/minecraft/client/multiplayer/MultiPlayerGameMode";
        }

        private static bool IsClientPlayer(string owner) {
            return owner == "net/minecraft/class_746" || owner == "net/minecraft/client/network/ClientPlayerEntity" ||
                owner == "net/minecraft/client/player/LocalPlayer";
        }

        private static bool IsMiningProgress(string name) {
            return name == "currentBreakingProgress" || name == "field_3715" || name == "destroyProgress" || name == "f_105193_";
        }

        private static bool HasMixinHook(MethodActions method, Func<string, bool> targetType, string injection, params string[] selectors) {
            if (method.MixinTargets == null) return false;
            bool matchesType = false;
            foreach (string target in method.MixinTargets) {
                string owner = target.StartsWith("L", StringComparison.Ordinal) && target.EndsWith(";", StringComparison.Ordinal)
                    ? target.Substring(1, target.Length - 2) : target.Replace('.', '/');
                if (targetType(owner)) { matchesType = true; break; }
            }
            if (!matchesType) return false;
            string prefix = "@" + injection + " target ";
            foreach (string hook in method.Hooks) {
                if (!hook.StartsWith(prefix, StringComparison.Ordinal)) continue;
                int at = hook.IndexOf(" at ", prefix.Length, StringComparison.Ordinal);
                string targets = at < 0 ? hook.Substring(prefix.Length) : hook.Substring(prefix.Length, at - prefix.Length);
                foreach (string target in targets.Split(',')) {
                    if (Array.IndexOf(selectors, target.Trim()) >= 0) return true;
                }
            }
            return false;
        }

        private static bool DefinesDecryptedClass(byte[] code, ClassSymbols symbols, string owner, HashSet<int> joins) {
            int slot = -1, transform = -1;
            int p1 = -1, p2 = -1, p3 = -1, p4 = -1;
            for (int i = 0; i < code.Length; i = OpcodeEnd(code, i)) {
                int op = code[i];
                if (joins.Contains(i) || (op >= 153 && op <= 177) || op == 191 || op >= 196) {
                    slot = -1;
                    transform = -1;
                }
                // Any local store can replace the tracked slot. A tracked array must be stored immediately after decryption.
                if (op >= 54 && op <= 78) {
                    int stored = op <= 58 ? code[i + 1] : (op - 59) % 4;
                    if (stored == slot) slot = -1;
                    if (transform == p1 && transform >= 0) slot = ReferenceSlot(code, i, 58, 75);
                }
                if (op >= 182 && op <= 184) {
                    int index = (code[i + 1] << 8) | code[i + 2];
                    string targetOwner = symbols.Name(symbols.A[index]);
                    int sig = symbols.B[index];
                    string name = symbols.Text[symbols.A[sig]], type = symbols.Text[symbols.B[sig]];
                    if (targetOwner == "javax/crypto/Cipher" && name == "doFinal" && type == "([B)[B") transform = i;
                    if (slot >= 0 && p4 >= 0 && p4 > transform && name == "defineClass" &&
                        (targetOwner == "java/lang/ClassLoader" || (symbols.LoaderSuperclass && targetOwner == owner)) &&
                        (type == "(Ljava/lang/String;[BII)Ljava/lang/Class;" || type == "([BII)Ljava/lang/Class;") &&
                        ReferenceSlot(code, p4, 25, 42) == slot && code[p3] == 3 &&
                        ReferenceSlot(code, p2, 25, 42) == slot && code[p1] == 190) return true;
                }
                p4 = p3; p3 = p2; p2 = p1; p1 = i;
            }
            return false;
        }

        private static readonly string[][] ModuleLabelsByFamily = {
            new[] { "killaura", "triggerbot", "aimassist", "velocitycontrol", "autoclicker", "autocrystal", "clickcrystals" },
            new[] { "cheststealer", "inventorycleaner", "autoarmor", "autototem", "autorefill" },
            new[] { "nofall", "noslow", "scaffold", "speedhack", "stepassist", "reach" },
            new[] { "entityesp", "playeresp", "storageesp", "blockesp", "xray", "tracers" }
        };

        private static string NormalizeLabelText(string label) {
            if (String.IsNullOrEmpty(label) || label.Length > 64) return null;
            var normalized = new StringBuilder(label.Length);
            foreach (char original in label) {
                char c = original >= '\uff01' && original <= '\uff5e' ? (char)(original - 0xfee0) : original;
                if (c == ' ' || c == '\u3000' || c == '-' || c == '_') continue;
                if (!(c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z')) return null;
                normalized.Append(Char.ToLowerInvariant(c));
            }
            return normalized.ToString();
        }

        private static string NormalizeModuleLabel(string label) {
            string key = NormalizeLabelText(label);
            return IsModuleLabel(key) ? key : null;
        }

        private static bool IsModuleLabel(string key) {
            if (key == null) return false;
            foreach (string[] family in ModuleLabelsByFamily) if (Array.IndexOf(family, key) >= 0) return true;
            return false;
        }

        private static bool IsCleartextReviewLabel(string key) {
            return key == "killaura" || key == "triggerbot" || key == "aimassist" || key == "autototem" ||
                key == "autocrystal" || key == "clickcrystals" || key == "maceaura" || key == "reach";
        }

        private static bool TryIntLiteral(byte[] code, ref int offset, out int value) {
            value = 0;
            if (offset >= code.Length) return false;
            int op = code[offset];
            if (op >= 2 && op <= 8) { value = op - 3; offset++; return true; }
            if (op == 16 && offset + 1 < code.Length) { value = (sbyte)code[offset + 1]; offset += 2; return true; }
            if (op == 17 && offset + 2 < code.Length) {
                value = (short)((code[offset + 1] << 8) | code[offset + 2]);
                offset += 3;
                return true;
            }
            return false;
        }

        private static bool MatchBytes(byte[] code, int at, params byte[] expected) {
            if (at + expected.Length > code.Length) return false;
            for (int i = 0; i < expected.Length; i++) if (code[at + i] != expected[i]) return false;
            return true;
        }

private static int? ReadXorLabelDecoder(byte[] code, ClassSymbols symbols, string descriptor) {
    bool isIntArray = descriptor == "([I)Ljava/lang/String;";
    bool isByteArray = descriptor == "([B)Ljava/lang/String;";
    if (!isIntArray && !isByteArray) return null;

    if (isIntArray &&
        MatchBytes(code, 0, 42, 190, 188, 8, 76, 3, 61, 28, 42, 190, 162) &&
        MatchBytes(code, 13, 43, 28, 42, 28, 46)) {
        int offset = 18, key;
        if (TryIntLiteral(code, ref offset, out key) && key >= 0 && key <= 255 &&
            MatchBytes(code, offset, 130, 145, 84, 132, 2, 1, 167) &&
            code.Length == offset + 21) {
            int finish = offset + 9;
            if (((code[11] << 8) | code[12]) == finish - 10 &&
                (short)((code[offset + 7] << 8) | code[offset + 8]) == 7 - (offset + 6) &&
                code[finish] == 187 && MatchBytes(code, finish + 3, 89, 43, 178) &&
                code[finish + 8] == 183 && code[finish + 11] == 176 &&
                symbols.Name((code[finish + 1] << 8) | code[finish + 2]) == "java/lang/String" &&
                symbols.MethodKey((code[finish + 6] << 8) | code[finish + 7]) == "java/nio/charset/StandardCharsets.UTF_8Ljava/nio/charset/Charset;" &&
                symbols.MethodKey((code[finish + 9] << 8) | code[finish + 10]) == "java/lang/String.<init>([BLjava/nio/charset/Charset;)V")
                return key;
        }
    }

    if (code.Length < 20 || code.Length > 96) return null;

    int foundKey = -1;
    int xorCount = 0;
    for (int i = 0; i < code.Length - 2; i++) {
        if (code[i] == 0x82) {
            xorCount++;
            for (int back = 1; back <= 4 && i - back >= 0; back++) {
                int op = code[i - back];
                if (op >= 2 && op <= 8) {
                    foundKey = op - 3;
                    break;
                }
                if (op == 16 && i - back + 1 < code.Length) {
                    foundKey = (sbyte)code[i - back + 1];
                    break;
                }
            }
        }
    }

    if (xorCount >= 1 && foundKey >= 0 && foundKey <= 255) {
        bool buildsString = false;
        for (int i = 0; i < code.Length - 3; i++) {
            if (code[i] == 187) {
                int idx = (code[i + 1] << 8) | code[i + 2];
                if (symbols.Name(idx) == "java/lang/String") {
                    buildsString = true;
                    break;
                }
            }
        }
        if (buildsString) return foundKey;
    }

    return null;
}

private static void ReadEncodedLabel(byte[] code, int start, int size, ClassSymbols symbols, MethodActions method) {
    if (size < 4 || size > 64 || (method.EncodedLabels != null && method.EncodedLabels.Count >= 12)) return;

    var bytes = new byte[size];
    int at = start;
    bool matched = true;

    for (int i = 0; i < size; i++) {
        if (at >= code.Length || code[at++] != 89) { matched = false; break; }
        int index, value;
        if (!TryIntLiteral(code, ref at, out index) || index != i ||
            !TryIntLiteral(code, ref at, out value) || value < -128 || value > 255 ||
            at >= code.Length || code[at++] != 79) {
            matched = false;
            break;
        }
        bytes[i] = (byte)value;
    }

    if (!matched) {
        at = start;
        matched = true;
        for (int i = 0; i < size; i++) {
            if (at >= code.Length || code[at++] != 89) { matched = false; break; }
            int index, value;
            if (!TryIntLiteral(code, ref at, out index) || index != i ||
                !TryIntLiteral(code, ref at, out value) || value < -128 || value > 255 ||
                at >= code.Length || code[at++] != 84) {
                matched = false;
                break;
            }
            bytes[i] = (byte)value;
        }
    }

    if (!matched) return;

    for (int skip = 0; skip < 4 && at < code.Length; skip++) {
        int op = code[at];
        if (op == 184) break;
        if (op == 25 || op == 58) { at += 2; continue; }
        if (op >= 42 && op <= 45) { at += 1; continue; }
        if (op >= 75 && op <= 78) { at += 1; continue; }
        break;
    }

    if (at + 3 > code.Length || code[at] != 184) return;

    int target = (code[at + 1] << 8) | code[at + 2];
    string key = symbols.MethodKey(target);

    if (!key.EndsWith("([I)Ljava/lang/String;", StringComparison.Ordinal) &&
        !key.EndsWith("([B)Ljava/lang/String;", StringComparison.Ordinal)) return;

    if (method.EncodedLabels == null) method.EncodedLabels = new List<KeyValuePair<string, byte[]>>();
    method.EncodedLabels.Add(new KeyValuePair<string, byte[]>(key, bytes));
}

        private static int PoolIndex(byte[] code, int offset) {
            return (code[offset + 1] << 8) | code[offset + 2];
        }

        private static void ReadPayloadMethod(byte[] code, ClassSymbols symbols, string owner, string name, MethodActions method) {
            if (code.Length > 8192) return;
            bool readsBytes = false, definesClass = false, readsRecords = false;
            string localReader = null, keyField = null, resource = null;
            int previous = -1;
            for (int at = 0; at < code.Length; at = OpcodeEnd(code, at)) {
                int op = code[at];
                if (OpcodeEnd(code, at) > code.Length) return;
                if (name == "<clinit>" && op == 188 && code[at + 1] == 8 && previous >= 0) {
                    int start = previous, size;
                    if (TryIntLiteral(code, ref start, out size) && start == at && size >= 1 && size <= 128) {
                        int next = at + 2;
                        var key = new byte[size];
                        int i = 0;
                        while (i < size && next < code.Length && code[next++] == 89) {
                            int index, value;
                            if (!TryIntLiteral(code, ref next, out index) || index != i ||
                                !TryIntLiteral(code, ref next, out value) || value < -128 || value > 255 ||
                                next >= code.Length || code[next++] != 84) break;
                            key[i++] = (byte)value;
                        }
                        if (i == size && next + 2 < code.Length && code[next] == 179) {
                            string field = symbols.MethodKey(PoolIndex(code, next));
                            if (field.StartsWith(owner + ".", StringComparison.Ordinal) && field.EndsWith("[B", StringComparison.Ordinal)) {
                                if (method.LiteralByteFields == null) method.LiteralByteFields = new Dictionary<string, byte[]>(StringComparer.Ordinal);
                                method.LiteralByteFields[field] = key;
                            }
                        }
                    }
                }
                if (op >= 182 && op <= 184) {
                    string call = symbols.MethodKey(PoolIndex(code, at));
                    if (op == 184 && call.StartsWith(owner + ".", StringComparison.Ordinal) &&
                        call.EndsWith("()[B", StringComparison.Ordinal) && keyField == null)
                        localReader = localReader == null || localReader == call ? call : "";
                    if (call == "java/lang/Class.getResourceAsStream(Ljava/lang/String;)Ljava/io/InputStream;" && previous >= 0) {
                        int index = code[previous] == 18 ? code[previous + 1] :
                            (code[previous] == 19 ? PoolIndex(code, previous) : 0);
                        if (symbols.Tag[index] == 8) {
                            string value = symbols.Text[symbols.A[index]];
                            if (value != null && value.StartsWith("/", StringComparison.Ordinal) &&
                                Regex.IsMatch(value, @"^/[A-Za-z0-9_./-]{1,255}$") &&
                                !value.Split('/').Skip(1).Any(part => part.Length == 0 || part == "." || part == ".."))
                                resource = resource == null || resource == value ? value : "";
                        }
                    }
                    readsBytes |= call == "java/io/InputStream.readAllBytes()[B";
                    readsRecords |= call == "java/io/DataInputStream.readFully([B)V";
                    definesClass |= call == "java/lang/invoke/MethodHandles$Lookup.defineClass([B)Ljava/lang/Class;";
                }
                if (op == 178 && previous >= 0 && code[previous] == 51) {
                    int load = at + 3;
                    if (load >= code.Length || !(code[load] == 21 || code[load] >= 26 && code[load] <= 29)) continue;
                    int second = OpcodeEnd(code, load);
                    if (!MatchBytes(code, second, 178) || second + 7 >= code.Length ||
                        PoolIndex(code, at) != PoolIndex(code, second) ||
                        !MatchBytes(code, second + 3, 190, 112, 51, 130, 145, 84)) continue;
                    string field = symbols.MethodKey(PoolIndex(code, at));
                    if (field.StartsWith(owner + ".", StringComparison.Ordinal) && field.EndsWith("[B", StringComparison.Ordinal))
                        keyField = keyField == null || keyField == field ? field : "";
                }
                previous = at;
            }
            if (readsBytes && !String.IsNullOrEmpty(resource)) method.PayloadResource = resource.Substring(1);
            if (definesClass && readsRecords && !String.IsNullOrEmpty(localReader) && !String.IsNullOrEmpty(keyField)) {
                method.PayloadReader = localReader;
                method.PayloadKeyField = keyField;
            }
        }

        private static string NewInterfaceReceiver(byte[] code, int start, ClassSymbols symbols, BinaryReader reader,
            ref HashSet<int> joins, out int callOffset) {
            // Resolve a freshly constructed receiver, optionally stored and immediately reloaded.
            callOffset = -1;
            int constructor = start + 4;
            if (constructor + 3 >= code.Length || code[start + 3] != 89 || code[constructor] != 183) return null;
            int call = constructor + 3;
            int slot = ReferenceSlot(code, call, 58, 75);
            if (slot >= 0) {
                int reload = OpcodeEnd(code, call);
                if (reload >= code.Length || ReferenceSlot(code, reload, 25, 42) != slot) return null;
                call = OpcodeEnd(code, reload);
            }
            if (call + 5 > code.Length || code[call] != 185 || code[call + 3] != 1 || code[call + 4] != 0) return null;
            string owner = symbols.Name((code[start + 1] << 8) | code[start + 2]);
            int reference = (code[constructor + 1] << 8) | code[constructor + 2];
            if (symbols.MethodKey(reference) != owner + ".<init>()V") return null;
            int member = (code[call + 1] << 8) | code[call + 2];
            if (symbols.Tag[member] != 11) return null;
            int signature = symbols.B[member];
            string descriptor = symbols.Text[symbols.B[signature]];
            if (descriptor == null || !descriptor.StartsWith("()", StringComparison.Ordinal)) return null;
            if (joins == null) joins = GetControlFlowBoundaries(code, reader);
            for (int offset = start + 3; offset <= call; offset = OpcodeEnd(code, offset))
                if (joins.Contains(offset)) return null;
            callOffset = call;
            return owner + "." + symbols.Text[symbols.A[signature]] + descriptor;
        }

        private static bool IsArrayStringHelper(string descriptor) {
            return descriptor == "([B)Ljava/lang/String;" || descriptor == "([C)Ljava/lang/String;";
        }

        private const string StringInputHelper = "(Ljava/lang/String;)Ljava/lang/String;";

        private static bool IsImmediateIntInstruction(int opcode) {
            return (opcode >= 2 && opcode <= 8) || opcode == 16 || opcode == 17;
        }

        // Identify an inline initializer's shape without reading values stored in the array.
        private static int FindArrayFieldStore(byte[] code, int offset, int storeOpcode) {
            int stores = 0;
            while (stores < 64 && offset + 1 < code.Length && code[offset] == 89) {
                offset++;
                if (!IsImmediateIntInstruction(code[offset])) return -1;
                offset = OpcodeEnd(code, offset);
                if (offset >= code.Length || !IsImmediateIntInstruction(code[offset])) return -1;
                offset = OpcodeEnd(code, offset);
                if (offset >= code.Length || code[offset++] != storeOpcode) return -1;
                stores++;
            }
            return stores >= 2 && offset + 2 < code.Length && code[offset] == 179 ? offset : -1;
        }

        private static MethodActions ReadMethodCode(BinaryReader reader, ClassSymbols symbols, string owner, string name, string descriptor, string path) {
            Skip(reader, 4); // max_stack and max_locals
            int length = Int32BE(reader);
            if (length <= 0 || length > 65535 || length > reader.BaseStream.Length - reader.BaseStream.Position) throw new InvalidDataException("Invalid code length.");
            byte[] code = reader.ReadBytes(length);
            var method = new MethodActions { Key = owner + "." + name + descriptor, Name = owner + "." + name, Path = path, Owner = owner };
            method.HudRenderMethod = descriptor == "(Lnet/minecraft/class_332;Lnet/minecraft/class_9779;)V" ||
                descriptor == "(Lnet/minecraft/client/gui/DrawContext;Lnet/minecraft/client/render/RenderTickCounter;)V" ||
                descriptor == "(Lnet/minecraft/client/gui/GuiGraphics;Lnet/minecraft/client/DeltaTracker;)V";
            if (symbols.TraceEmbeddedPayload) ReadPayloadMethod(code, symbols, owner, name, method);
                        if (descriptor == "([I)Ljava/lang/String;" || descriptor == "([B)Ljava/lang/String;")
                method.LabelDecoderKey = ReadXorLabelDecoder(code, symbols, descriptor);
            int previousOpcode = -1, previousConstant = -1, previousOffset = -1, offhandSwapCallOffset = -1;
            bool fingerprint = symbols.FingerprintMethods && length >= 20 && length <= 8192;
            Dictionary<int, GameAction> fingerprintActions = null;
            GameAction firstAction = GameAction.None;
            bool distinctActions = false;
            bool depthDisabled = false, entityValue = false;
            var joins = symbols.TraceHitEntity || symbols.TraceClassDefinition ? GetControlFlowBoundaries(code, reader) : null;
            if (symbols.TraceClassDefinition) method.DecryptedClass = DefinesDecryptedClass(code, symbols, owner, joins);
            var entityLocals = symbols.TraceHitEntity ? new HashSet<int>() : null;
            int knownReceiverCall = -1;
            string knownReceiverTarget = null;
            bool inspectStringShape = length <= 512 && (IsArrayStringHelper(descriptor) || descriptor == StringInputHelper);
            bool arrayOperation = false, transformsInLoop = false, constructsString = false;
            bool loadedStringLiteral = false;
            bool previousBiteRead = false, previousCameraValue = false, previousFishingRod = false;
            int biteGuardEnd = -1, cameraLocal = -1;
            int fallRead = -1, fallBranchEnd = -1;
            int miningRead = -1, miningBranchEnd = -1, stopMiningAction = -1, beforePreviousOpcode = -1;
            int blockRead = -1, blockFilter = -1;
            int blockTypeRead = -1, filterEnd = -1, cacheLocal = -1, cacheAdd = -1, cacheReady = -1;
            string cachedElement = null, loadedCache = null, iteratedCache = null, unboundIterator = null;
            int cacheIterator = -1, cacheLoopStart = -1, cacheLoopEnd = -1, cacheNext = -1, drawElementLocal = -1;
            bool cacheLoopBack = false;
            int drawCoordinateReads = 0;
            List<BlockCacheAccess> loopDraws = null;
            bool previousBoxedOne = false, previousBoxedFalse = false, previousMiningPacket = false, previousGroundPacket = false;
            string cameraAllocation = null;
            HashSet<int> cameraJoins = null;
            int arrayReadOffset = -1, arrayWriteOffset = -1;
            int arrayFieldStore = -1;
            string loadedArrayField = null;
            for (int i = 0; i < code.Length;) {
                int next = OpcodeEnd(code, i);
                if (next > code.Length) throw new InvalidDataException("Truncated bytecode instruction.");
                int op = code[i];
                string nextLoadedCache = null, nextUnboundIterator = null;
                if (i == cacheLoopEnd) {
                    if (cacheLoopBack && loopDraws != null) {
                        if (method.BlockCacheDraws == null) method.BlockCacheDraws = new List<BlockCacheAccess>();
                        foreach (var draw in loopDraws) {
                            if (method.BlockCacheDraws.Count >= 16) break;
                            method.BlockCacheDraws.Add(draw);
                        }
                    }
                    cacheLoopStart = -1;
                    loopDraws = null;
                }
                if (op == 153 && previousOffset == blockFilter && blockRead >= 0) {
                    int target = i + (short)((code[i + 1] << 8) | code[i + 2]);
                    if (target > next && target < code.Length) {
                        cacheLocal = ReferenceSlot(code, next, 25, 42);
                        filterEnd = target;
                        cacheAdd = -1;
                        cacheReady = -1;
                    }
                }
                int storedReference = ReferenceSlot(code, i, 58, 75);
                if (storedReference >= 0) {
                    if (storedReference == cacheLocal) { cacheLocal = -1; cacheReady = -1; }
                    if (unboundIterator != null) {
                        iteratedCache = unboundIterator;
                        cacheIterator = storedReference;
                        cacheLoopStart = -1;
                        cacheLoopEnd = -1;
                        cacheLoopBack = false;
                        loopDraws = null;
                    } else if (storedReference == cacheIterator) cacheIterator = -1;
                }
                bool nextBoxedOne = false;
                bool nextBoxedFalse = false, nextMiningPacket = false, nextGroundPacket = false;
                if (op == 174 && previousOpcode == 12) method.ReturnsUnscaledItemSpeed = true;
                if (op == 172 && previousOpcode == 3 && descriptor.EndsWith(")Z", StringComparison.Ordinal)) method.ReturnsFalse = true;
                if (blockFilter > blockRead && blockRead >= 0 &&
                    ((op >= 153 && op <= 167) || op == 198 || op == 199)) {
                    int back = i + (short)((code[i + 1] << 8) | code[i + 2]);
                    if (back <= blockRead) {
                        method.ScansBlockRegion = true;
                        if (cacheAdd > blockFilter && cacheAdd < filterEnd) cacheReady = i;
                    }
                }
                if (cacheLoopStart >= 0 && loopDraws != null && ((op >= 153 && op <= 167) || op == 198 || op == 199) &&
                    i + (short)((code[i + 1] << 8) | code[i + 2]) == cacheLoopStart) cacheLoopBack = true;
                if (op == 156 && previousOpcode == 150 && miningRead >= 0 && miningRead + 4 == previousOffset &&
                    code[miningRead + 3] == 12) {
                    int target = i + (short)((code[i + 1] << 8) | code[i + 2]);
                    if (target > next && target < code.Length) miningBranchEnd = target;
                }
                if ((op == 155 || op == 158) && (previousOpcode == 149 || previousOpcode == 151) && fallRead >= 0 && i - fallRead <= 24) {
                    int literal = fallRead + 3;
                    if (((code[literal] >= 9 && code[literal] <= 15) || (code[literal] >= 18 && code[literal] <= 20)) &&
                        OpcodeEnd(code, literal) == previousOffset) {
                        int target = i + (short)((code[i + 1] << 8) | code[i + 2]);
                        if (target > next && target < code.Length) fallBranchEnd = target;
                    }
                }
                bool nextBiteRead = false, nextCameraValue = false, nextFishingRod = false;
                if (previousBiteRead && op == 153) {
                    int target = i + (short)((code[i + 1] << 8) | code[i + 2]);
                    if (target > next && target < code.Length) biteGuardEnd = target;
                }
                if (cameraJoins != null) {
                    if (cameraJoins.Contains(i)) { previousCameraValue = false; cameraLocal = -1; cameraAllocation = null; }
                    int store = ReferenceSlot(code, i, 58, 75);
                    if (store >= 0 && previousCameraValue) cameraLocal = store;
                    else if ((op >= 54 && op <= 58 && code[i + 1] == cameraLocal) ||
                             (op >= 59 && op <= 78 && (op - 59) % 4 == cameraLocal)) cameraLocal = -1;
                    if (cameraLocal >= 0 && ReferenceSlot(code, i, 25, 42) == cameraLocal) nextCameraValue = true;
                    if ((op >= 153 && op <= 177) || op == 191 || op >= 196) { cameraLocal = -1; cameraAllocation = null; }
                }
                if (inspectStringShape) {
                    if (op == 51 || op == 52) {
                        arrayReadOffset = i;
                        arrayOperation = false;
                    }
                    if (arrayReadOffset >= 0 && op >= 96 && op <= 131) arrayOperation = true;
                    if (arrayOperation && (op == 84 || op == 85)) arrayWriteOffset = i;
                    if (op >= 153 && op <= 167 && next == i + 3 && arrayReadOffset >= 0 && arrayWriteOffset > arrayReadOffset) {
                        int branch = unchecked((short)((code[i + 1] << 8) | code[i + 2]));
                        if (branch < 0 && i + branch <= arrayReadOffset) transformsInLoop = true;
                    }
                }
                if (name == "<clinit>" && op == 188 && (code[i + 1] == 8 || code[i + 1] == 5) &&
                    IsImmediateIntInstruction(previousOpcode)) {
                    arrayFieldStore = FindArrayFieldStore(code, next, code[i + 1] == 8 ? 84 : 85);
                }
                string nextArrayField = null;
                bool nextStringLiteral = false;
                if (op == 187) {
                    knownReceiverTarget = NewInterfaceReceiver(code, i, symbols, reader, ref joins, out knownReceiverCall);
                    string allocated = symbols.Name((code[i + 1] << 8) | code[i + 2]);
                    if (IsClientCameraActor(allocated) && next < code.Length && code[next] == 89) {
                        if (joins == null) joins = GetControlFlowBoundaries(code, reader);
                        cameraJoins = joins;
                        cameraAllocation = allocated;
                    }
                }
                if (op == 18 || op == 19) {
                    int index = op == 18 ? code[i + 1] : (code[i + 1] << 8) | code[i + 2];
                    if (symbols.Tag[index] == 8) {
                        nextStringLiteral = true;
                        string label = symbols.Text[symbols.A[index]];
                        string key = NormalizeLabelText(label);
                        if (IsModuleLabel(key) && (method.ModuleLabels == null || method.ModuleLabels.Count < 12)) {
                            if (method.ModuleLabels == null) method.ModuleLabels = new List<string>();
                            if (!method.ModuleLabels.Contains(label)) method.ModuleLabels.Add(label);
                        }
                        if (IsCleartextReviewLabel(key) && (method.CleartextReviewLabels == null || method.CleartextReviewLabels.Count < 8)) {
                            if (method.CleartextReviewLabels == null) method.CleartextReviewLabels = new List<string>();
                            if (!method.CleartextReviewLabels.Contains(label)) method.CleartextReviewLabels.Add(label);
                        }
                    }
                } else if (op == 188 && (code[i + 1] == 10 || code[i + 1] == 8) && previousOffset >= 0) {
                    int offset = previousOffset, size;
                    if (TryIntLiteral(code, ref offset, out size) && offset == i) ReadEncodedLabel(code, next, size, symbols, method);
                }
                bool nextEntityValue = false;
                if (entityLocals != null) {
                    if (joins.Contains(i)) { entityValue = false; entityLocals.Clear(); }
                    int loadSlot = op == 25 ? code[i + 1] : (op >= 42 && op <= 45 ? op - 42 : -1);
                    int storeSlot = op >= 54 && op <= 58 ? code[i + 1] : (op >= 59 && op <= 78 ? (op - 59) % 4 : -1);
                    if (loadSlot >= 0) nextEntityValue = entityLocals.Contains(loadSlot);
                    if (storeSlot >= 0) {
                        if (entityValue && (op == 58 || op >= 75)) entityLocals.Add(storeSlot);
                        else entityLocals.Remove(storeSlot);
                    }
                    if (op == 192) nextEntityValue = entityValue;
                    if ((op >= 153 && op <= 177) || op == 191 || op >= 196) entityLocals.Clear();
                }
                if (op >= 178 && op <= 185) {
                    int index = (code[i + 1] << 8) | code[i + 2];
                    string targetOwner = symbols.Name(symbols.A[index]);
                    int signature = symbols.B[index];
                    string target = symbols.Text[symbols.A[signature]];
                    string type = symbols.Text[symbols.B[signature]];
                    if (targetOwner == null || target == null || type == null) throw new InvalidDataException("Invalid bytecode reference.");
                    if (inspectStringShape && op == 183 && targetOwner == "java/lang/String" && target == "<init>" &&
                        (type.StartsWith("([C", StringComparison.Ordinal) || type.StartsWith("([B", StringComparison.Ordinal))) constructsString = true;
                    if (inspectStringShape && descriptor == StringInputHelper &&
                        targetOwner == "java/util/Base64$Decoder" && target == "decode" && type == "(Ljava/lang/String;)[B")
                        method.ReadsEncodedString = true;
                    if (targetOwner == owner) {
                        if ((op == 178 || i == arrayFieldStore) && (type == "[B" || type == "[C")) {
                            if (op == 178) nextArrayField = target;
                            else {
                                if (method.InitializedArrayFields == null) method.InitializedArrayFields = new List<string>();
                                if (method.InitializedArrayFields.Count < 16) method.InitializedArrayFields.Add(target);
                            }
                        }
                        if (op == 184 && loadedArrayField != null && IsArrayStringHelper(type)) {
                            if (method.ArrayStringCalls == null) method.ArrayStringCalls = new List<KeyValuePair<string, string>>();
                            if (method.ArrayStringCalls.Count < 16)
                                method.ArrayStringCalls.Add(new KeyValuePair<string, string>(owner + "." + target + type, loadedArrayField));
                        }
                        if (op == 184 && loadedStringLiteral && type == StringInputHelper) {
                            if (method.LiteralStringCalls == null) method.LiteralStringCalls = new List<string>();
                            if (method.LiteralStringCalls.Count < 16) method.LiteralStringCalls.Add(owner + "." + target + type);
                        }
                    }
                    GameAction action = IdentifyAction(targetOwner, target, op, previousOpcode, previousConstant);
                    if (op >= 182 && Has(action, GameAction.BlockState)) blockRead = i;
                    if (op >= 182 && (targetOwner == "net/minecraft/class_2680" || targetOwner == "net/minecraft/block/BlockState" ||
                        targetOwner == "net/minecraft/class_4970$class_4971" || targetOwner == "net/minecraft/block/AbstractBlock$AbstractBlockState" ||
                        targetOwner == "net/minecraft/world/level/block/state/BlockState" ||
                        targetOwner == "net/minecraft/world/level/block/state/BlockBehaviour$BlockStateBase")) {
                        bool blockArgument = (target == "isOf" || target == "method_27852" || target == "is") &&
                            (type == "(Lnet/minecraft/block/Block;)Z" || type == "(Lnet/minecraft/class_2248;)Z" ||
                             type == "(Lnet/minecraft/world/level/block/Block;)Z");
                        bool registryArgument = (target == "isOf" || target == "method_53257") &&
                            (type == "(Lnet/minecraft/registry/entry/RegistryEntry;)Z" || type == "(Lnet/minecraft/class_6880;)Z");
                        bool tagArgument = (target == "isIn" || target == "method_26164" || target == "is") &&
                            (type == "(Lnet/minecraft/registry/tag/TagKey;)Z" || type == "(Lnet/minecraft/class_6862;)Z" ||
                             type == "(Lnet/minecraft/tags/TagKey;)Z");
                        if (blockArgument || registryArgument || tagArgument) blockFilter = i;
                        if ((target == "getBlock" || target == "method_26204") && previousOffset == blockRead) blockTypeRead = i;
                    }
                    if (op >= 182 && blockTypeRead >= 0 && previousOffset == blockTypeRead && target == "contains" && type == "(Ljava/lang/Object;)Z" &&
                        (targetOwner == "java/util/Set" || targetOwner == "java/util/HashSet" || targetOwner == "java/util/Collection"))
                        blockFilter = i;
                    bool list = targetOwner == "java/util/List" || targetOwner == "java/util/ArrayList" || targetOwner == "java/util/Collection";
                    if (list && target == "add" && type == "(Ljava/lang/Object;)Z" && cacheLocal >= 0 && i < filterEnd &&
                        previousOpcode == 183 && previousOffset > blockFilter) {
                        int constructor = (code[previousOffset + 1] << 8) | code[previousOffset + 2];
                        string element = symbols.Name(symbols.A[constructor]);
                        int receiver = OpcodeEnd(code, OpcodeEnd(code, blockFilter));
                        int allocation = OpcodeEnd(code, receiver);
                        if (allocation < previousOffset && code[allocation] == 187 &&
                            symbols.Name((code[allocation + 1] << 8) | code[allocation + 2]) == element &&
                            element != null && !element.StartsWith("java/", StringComparison.Ordinal)) {
                            cacheAdd = i;
                            cachedElement = element;
                        }
                    }
                    if (type == "Ljava/util/List;" || type == "Ljava/util/ArrayList;" || type == "Ljava/util/Collection;") {
                        if (op == 178 || op == 180) nextLoadedCache = targetOwner + "." + target + ":" + type;
                        if ((op == 179 || op == 181) && cacheReady >= 0 && cacheLocal >= 0 &&
                            ReferenceSlot(code, previousOffset, 25, 42) == cacheLocal) {
                            if (method.BlockCacheWrites == null) method.BlockCacheWrites = new List<BlockCacheAccess>();
                            if (method.BlockCacheWrites.Count < 8)
                                method.BlockCacheWrites.Add(new BlockCacheAccess { Field = targetOwner + "." + target + ":" + type, Element = cachedElement });
                        }
                    }
                    if (method.HudRenderMethod && list && target == "iterator" && type == "()Ljava/util/Iterator;" && loadedCache != null)
                        nextUnboundIterator = loadedCache;
                    if (cacheIterator >= 0 && targetOwner == "java/util/Iterator" &&
                        ReferenceSlot(code, previousOffset, 25, 42) == cacheIterator) {
                        if (target == "hasNext" && next + 2 < code.Length && code[next] == 153) {
                            int exit = next + (short)((code[next + 1] << 8) | code[next + 2]);
                            if (exit > next + 3 && exit < code.Length) {
                                cacheLoopStart = previousOffset;
                                cacheLoopEnd = exit;
                            }
                        }
                        if (target == "next" && cacheLoopStart >= 0) cacheNext = i;
                    }
                    if (loopDraws != null && op == 180 && targetOwner == loopDraws[0].Element &&
                        drawElementLocal >= 0 && ReferenceSlot(code, previousOffset, 25, 42) == drawElementLocal &&
                        (type == "I" || type == "D" || type == "F")) drawCoordinateReads++;
                    if (type == "F" && IsMiningProgress(target)) {
                        if (op == 180 && IsMiningController(targetOwner)) miningRead = i;
                        if (op == 181 && previousOpcode == 12 && name != "<init>") {
                            method.ForcesMiningProgress |= IsMiningController(targetOwner);
                            method.ForcesOwnMiningProgress |= targetOwner == owner;
                        }
                    }
                    if (op == 178 && (target == "STOP_DESTROY_BLOCK" || target == "field_12973") &&
                        (targetOwner == "net/minecraft/class_2846$class_2847" || targetOwner == "net/minecraft/network/packet/c2s/play/PlayerActionC2SPacket$Action" ||
                         targetOwner == "net/minecraft/network/protocol/game/ServerboundPlayerActionPacket$Action")) stopMiningAction = i;
                    if (op == 183 && target == "<init>" && stopMiningAction >= 0 && i - stopMiningAction <= 24 && i < miningBranchEnd &&
                        (targetOwner == "net/minecraft/class_2846" || targetOwner == "net/minecraft/network/packet/c2s/play/PlayerActionC2SPacket" ||
                         targetOwner == "net/minecraft/network/protocol/game/ServerboundPlayerActionPacket")) nextMiningPacket = true;
                    if (op == 183 && target == "<init>" && i < fallBranchEnd &&
                        ((type == "(Z)V" && previousOpcode == 4) ||
                         (type == "(ZZ)V" && beforePreviousOpcode == 4 && (previousOpcode == 3 || previousOpcode == 4))) &&
                        (targetOwner == "net/minecraft/class_2828$class_5911" ||
                         targetOwner == "net/minecraft/network/packet/c2s/play/PlayerMoveC2SPacket$OnGroundOnly" ||
                         targetOwner == "net/minecraft/network/protocol/game/ServerboundMovePlayerPacket$StatusOnly")) nextGroundPacket = true;
                    if (Has(action, GameAction.Send)) {
                        method.SendsMiningCompletion |= previousMiningPacket && i < miningBranchEnd;
                        method.SendsGroundDuringFall |= previousGroundPacket && i < fallBranchEnd;
                    }
                    if (op >= 182) {
                        if ((targetOwner == "net/minecraft/class_638" || targetOwner == "net/minecraft/client/world/ClientWorld" ||
                             targetOwner == "net/minecraft/client/multiplayer/ClientLevel") &&
                            (target == "getEntities" || target == "method_18112" || target == "entitiesForRendering") &&
                            type == "()Ljava/lang/Iterable;") method.ReadsWorldEntities = true;
                        if (targetOwner == "net/minecraft/class_1297" || targetOwner == "net/minecraft/entity/Entity" ||
                            targetOwner == "net/minecraft/world/entity/Entity") {
                            if (target == "getLerpedPos" || target == "method_30950" || target == "getPosition")
                                method.ReadsInterpolatedPosition |= type == "(F)Lnet/minecraft/class_243;" ||
                                    type == "(F)Lnet/minecraft/util/math/Vec3d;" || type == "(F)Lnet/minecraft/world/phys/Vec3;";
                            if (type == "()F") {
                                method.ReadsEntityWidth |= target == "getWidth" || target == "method_17681" || target == "getBbWidth";
                                method.ReadsEntityHeight |= target == "getHeight" || target == "method_17682" || target == "getBbHeight";
                            }
                        }
                        if (targetOwner == "net/minecraft/class_332" || targetOwner == "net/minecraft/client/gui/DrawContext" ||
                            targetOwner == "net/minecraft/client/gui/GuiGraphics") {
                            if (type == "(IIIII)V" && (target == "drawBorder" || target == "renderOutline")) method.HudOutlineCalls += 3;
                            if (type == "(IIIII)V" && (target == "fill" || target == "method_25294")) method.HudOutlineCalls++;
                            if (loopDraws != null && drawCoordinateReads >= 2 && type == "(IIIII)V") {
                                if (target == "drawBorder" || target == "renderOutline") loopDraws[0].OutlineCalls += 3;
                                if (target == "fill" || target == "method_25294") loopDraws[0].OutlineCalls++;
                            }
                        }
                    }
                    if (op == 181 && previousOpcode == 3 && type == "I" && name != "<init>" &&
                        (target == "blockBreakingCooldown" || target == "field_3716" || target == "destroyDelay" || target == "f_105195_")) {
                        if (IsMiningController(targetOwner)) method.ClearsMiningDelay = true;
                        if (targetOwner == owner) method.ClearsOwnMiningDelay = true;
                    }
                    if (op == 180 && type == "Z" && IsMiningController(targetOwner) &&
                        (target == "breakingBlock" || target == "field_3717" || target == "isDestroying" || target == "f_105196_"))
                        method.ReadsMiningState = true;
                    if (op == 180 && (type == "F" || type == "D") &&
                        (target == "fallDistance" || target == "field_6017" || target == "f_19789_") &&
                        (targetOwner == "net/minecraft/entity/Entity" || targetOwner == "net/minecraft/class_1297" ||
                         targetOwner == "net/minecraft/client/network/ClientPlayerEntity" || targetOwner == "net/minecraft/class_746" ||
                         targetOwner == "net/minecraft/world/entity/Entity" || targetOwner == "net/minecraft/client/player/LocalPlayer"))
                        fallRead = i;
                    if (op == 181 && previousOpcode == 4 && type == "Z" && name != "<init>" && i < fallBranchEnd &&
                        (target == "onGround" || target == "field_29179" || target == "f_134123_") &&
                        (targetOwner == "net/minecraft/network/packet/c2s/play/PlayerMoveC2SPacket" ||
                         targetOwner == "net/minecraft/class_2828" || targetOwner == "net/minecraft/network/protocol/game/ServerboundMovePlayerPacket"))
                        method.GroundDuringFall = true;
                    nextBoxedOne = op == 184 && previousOpcode == 12 && targetOwner == "java/lang/Float" &&
                        target == "valueOf" && type == "(F)Ljava/lang/Float;";
                    nextBoxedFalse = (op == 184 && previousOpcode == 3 && targetOwner == "java/lang/Boolean" &&
                        target == "valueOf" && type == "(Z)Ljava/lang/Boolean;") ||
                        (op == 178 && targetOwner == "java/lang/Boolean" && target == "FALSE");
                    if (op == 182 && previousBoxedOne && action == GameAction.CallbackReturn &&
                        targetOwner == "org/spongepowered/asm/mixin/injection/callback/CallbackInfoReturnable" &&
                        type == "(Ljava/lang/Object;)V") method.SetsUnscaledItemSpeed = true;
                    if (op == 182 && previousBoxedFalse && action == GameAction.CallbackReturn &&
                        targetOwner == "org/spongepowered/asm/mixin/injection/callback/CallbackInfoReturnable" &&
                        type == "(Ljava/lang/Object;)V") method.SetsFalse = true;
                    nextFishingRod = Has(action, GameAction.FishingRod);
                    if (previousFishingRod && (target == "isOf" || target == "is" || target == "method_31574") &&
                        Has(action, GameAction.StackItem)) method.Actions |= GameAction.FishingRodCheck;
                    if (op == 180 && type == "Z" &&
                        (targetOwner == "net/minecraft/class_1536" || targetOwner == "net/minecraft/entity/projectile/FishingBobberEntity" ||
                         targetOwner == "net/minecraft/world/entity/projectile/FishingHook") &&
                        (target == "caughtFish" || target == "field_23232" || target == "biting" || target == "f_37099_")) {
                        action |= GameAction.FishingBite;
                        nextBiteRead = true;
                    }
                    if (op >= 182 && i < biteGuardEnd && Has(action, GameAction.ItemUseCall) &&
                        Has(method.Actions, GameAction.FishingRodCheck | GameAction.FishingBite))
                        method.Actions |= GameAction.FishingReaction;
                    if (op == 183 && target == "<init>" && targetOwner == cameraAllocation) {
                        nextCameraValue = true;
                        cameraAllocation = null;
                    }
                    if (previousCameraValue && action == GameAction.CameraTarget &&
                        (type == "(Lnet/minecraft/entity/Entity;)V" || type == "(Lnet/minecraft/class_1297;)V" ||
                         type == "(Lnet/minecraft/world/entity/Entity;)V"))
                        method.Actions |= GameAction.DetachedCamera;
                    if (op == 178 && previousOpcode == 16 && code[previousOffset + 1] == 40 &&
                        ((targetOwner == "net/minecraft/class_1713" && target == "field_7791") ||
                         ((targetOwner == "net/minecraft/screen/slot/SlotActionType" || targetOwner == "net/minecraft/world/inventory/ClickType") && target == "SWAP")) &&
                        next < code.Length && (code[next] == 25 || (code[next] >= 42 && code[next] <= 45)))
                        offhandSwapCallOffset = OpcodeEnd(code, next);
                    if (i == offhandSwapCallOffset && action == GameAction.Inventory &&
                        (type.StartsWith("(IIILnet/minecraft/class_1713;Lnet/minecraft/class_1657;", StringComparison.Ordinal) ||
                         type.StartsWith("(IIILnet/minecraft/screen/slot/SlotActionType;Lnet/minecraft/entity/player/PlayerEntity;", StringComparison.Ordinal) ||
                         type.StartsWith("(IIILnet/minecraft/world/inventory/ClickType;Lnet/minecraft/world/entity/player/Player;", StringComparison.Ordinal))) {
                        method.Actions |= GameAction.OffhandButton;
                        if (Has(method.Actions, GameAction.Totem | GameAction.StackItem))
                            method.Actions |= GameAction.TotemOffhandButton;
                    }
                    if (action == GameAction.Inventory &&
                        Has(method.Actions, GameAction.Totem | GameAction.Offhand | GameAction.StackItem))
                        method.Actions |= GameAction.OffhandSwap;
                    if (action == GameAction.Attack && Has(method.Actions, GameAction.Target)) method.Actions |= GameAction.TargetedAttack;
                    if (action == GameAction.Attack && entityValue &&
                        (type.EndsWith("Lnet/minecraft/entity/Entity;)V", StringComparison.Ordinal) ||
                         type.EndsWith("Lnet/minecraft/world/entity/Entity;)V", StringComparison.Ordinal) ||
                         type.EndsWith("Lnet/minecraft/class_1297;)V", StringComparison.Ordinal)))
                        method.Actions |= GameAction.TracedEntityAttack;
                    nextEntityValue = op >= 182 && entityLocals != null && IsHitEntityExtractor(targetOwner, target);
                    if (action == GameAction.DepthOff) depthDisabled = true;
                    if (action == GameAction.DepthOn) depthDisabled = false;
                    if (action == GameAction.WorldOutline && depthDisabled) action |= GameAction.DepthOutline;
                    if (Has(action, GameAction.PacketWrite) && name == "<init>") action = GameAction.None;
                    method.Actions |= action;
                    // New review signals do not change the existing method fingerprint catalog.
                    action &= (GameAction)((1L << 56) - 1);
                    if (fingerprint && action != GameAction.None) {
                        if (fingerprintActions == null) {
                            fingerprintActions = new Dictionary<int, GameAction>();
                            firstAction = action;
                        }
                        distinctActions |= firstAction != action;
                        fingerprintActions.Add(i, action);
                    }
                    if ((op == 178 || op == 180) && type.Length > 2 && type[0] == 'L' && type[type.Length - 1] == ';' &&
                        IsQueue(type.Substring(1, type.Length - 2))) {
                        if (method.QueueFields == null) method.QueueFields = new List<string>();
                        string field = targetOwner + "." + target;
                        if (method.QueueFields.Count < 8 && !method.QueueFields.Contains(field)) method.QueueFields.Add(field);
                    }
                    if (op >= 182 && (i == knownReceiverCall ||
                        (!targetOwner.StartsWith("java/", StringComparison.Ordinal) && !targetOwner.StartsWith("net/minecraft/", StringComparison.Ordinal)))) {
                        if (method.Calls == null) method.Calls = new List<string>();
                        if (method.Calls.Count < 48) {
                            string key = i == knownReceiverCall ? knownReceiverTarget : targetOwner + "." + target + type;
                            method.Calls.Add(key);
                            if (loopDraws != null && drawCoordinateReads >= 2 && loopDraws.Count < 8)
                                loopDraws.Add(new BlockCacheAccess { Field = iteratedCache, Element = loopDraws[0].Element, Draw = key });
                        }
                    }
                } else if (op == 186) {
                    int index = (code[i + 1] << 8) | code[i + 2];
                    string type = symbols.Text[symbols.B[symbols.B[index]]];
                    if (type != null && (type.EndsWith("Lnet/fabricmc/fabric/api/client/event/lifecycle/v1/ClientTickEvents$StartTick;", StringComparison.Ordinal) ||
                        type.EndsWith("Lnet/fabricmc/fabric/api/client/event/lifecycle/v1/ClientTickEvents$EndTick;", StringComparison.Ordinal))) {
                        if (method.TickCallbacks == null) method.TickCallbacks = new List<int>();
                        method.TickCallbacks.Add(symbols.A[index]);
                    }
                } else if (op == 192 || op == 193) {
                    string type = symbols.Name((code[i + 1] << 8) | code[i + 2]);
                    if (op == 192 && cacheLoopStart >= 0 && cacheNext >= 0 && previousOffset == cacheNext) {
                        loopDraws = new List<BlockCacheAccess> { new BlockCacheAccess { Field = iteratedCache, Element = type } };
                        drawElementLocal = next < code.Length ? ReferenceSlot(code, next, 58, 75) : -1;
                        drawCoordinateReads = 0;
                    }
                    if (type == "net/minecraft/class_1511" || type == "net/minecraft/entity/decoration/EndCrystalEntity" ||
                        type == "net/minecraft/world/entity/boss/enderdragon/EndCrystal") method.Actions |= GameAction.CrystalEntity;
                    if (IsGameplayPacket(type)) method.Actions |= GameAction.PacketTypeCheck;
                    if (IsVelocityPacket(type)) method.Actions |= GameAction.VelocityPacket | GameAction.PacketTypeCheck;
                    if (IsContainer(type)) method.Actions |= GameAction.Container;
                }
                entityValue = nextEntityValue;
                loadedCache = nextLoadedCache;
                unboundIterator = nextUnboundIterator;
                previousBiteRead = nextBiteRead;
                previousCameraValue = nextCameraValue;
                previousFishingRod = nextFishingRod;
                previousBoxedOne = nextBoxedOne;
                previousBoxedFalse = nextBoxedFalse;
                previousMiningPacket = nextMiningPacket;
                previousGroundPacket = nextGroundPacket;
                previousOffset = i;
                beforePreviousOpcode = previousOpcode;
                previousOpcode = op;
                previousConstant = op == 17 ? (code[i + 1] << 8) | code[i + 2] : -1;
                loadedArrayField = nextArrayField;
                loadedStringLiteral = nextStringLiteral;
                i = next;
            }
            if (distinctActions &&
                (method.Actions & (GameAction.Attack | GameAction.Inventory | GameAction.PacketWrite | GameAction.Send |
                                   GameAction.Cancel | GameAction.BlockUse | GameAction.Slot | GameAction.DepthOutline)) != 0) {
                method.Fingerprint = FingerprintMethod(code, fingerprintActions);
            }
            method.ConstructsOpaqueString = transformsInLoop && constructsString &&
                (IsArrayStringHelper(descriptor) || method.ReadsEncodedString);
            return method;
        }

        private static string FingerprintMethod(byte[] code, Dictionary<int, GameAction> actions) {
            var shape = new StringBuilder();
            bool hasBranch = false;
            int instructions = 0;
            for (int i = 0; i < code.Length; i = OpcodeEnd(code, i)) {
                instructions++;
                int op = code[i];
                int normalized = op == 19 ? 18 : op;
                // Keep operation and branch structure. Ignore constant-pool and local variable indices.
                if (op >= 26 && op <= 45) normalized = 21 + (op - 26) / 4;
                if (op >= 59 && op <= 78) normalized = 54 + (op - 59) / 4;
                shape.Append(normalized).Append(',');
                if ((op >= 153 && op <= 167) || op == 198 || op == 199) {
                    int displacement = (short)((code[i + 1] << 8) | code[i + 2]);
                    hasBranch = true;
                    shape.Append(displacement < 0 ? 'B' : 'F').Append(',');
                } else if (op == 170 || op == 171) { hasBranch = true; }
                GameAction action;
                if (actions.TryGetValue(i, out action)) shape.Append('A').Append((long)action).Append(',');
            }
            if (instructions < 12 || !hasBranch) return null;
            using (var sha = SHA256.Create()) {
                return BitConverter.ToString(sha.ComputeHash(Encoding.ASCII.GetBytes(shape.ToString()))).Replace("-", "");
            }
        }

        private static void ReadAnnotationValue(BinaryReader reader, ClassSymbols symbols, int depth, List<string> values) {
            if (depth >= 12) throw new InvalidDataException("Annotation nesting limit.");
            int tag = Byte(reader);
            if (tag == 's' || tag == 'c') {
                string value = symbols.Text[Short(reader)];
                if (values != null && value != null && values.Count < 12 && value.Length <= 240)
                    values.Add(value.Replace('|', '_').Replace('\r', '_').Replace('\n', '_'));
            } else if (tag == 'e') {
                Skip(reader, 4);
            } else if (tag == '@') {
                Short(reader);
                int count = Short(reader);
                for (int i = 0; i < count; i++) {
                    Short(reader);
                    ReadAnnotationValue(reader, symbols, depth + 1, values);
                }
            } else if (tag == '[') {
                int count = Short(reader);
                for (int i = 0; i < count; i++) ReadAnnotationValue(reader, symbols, depth + 1, values);
            } else if ("BCDFIJSZ".IndexOf((char)tag) >= 0) {
                Short(reader);
            } else throw new InvalidDataException("Unsupported annotation value.");
        }

        private static List<string> ReadMixinAnnotations(BinaryReader reader, ClassSymbols symbols, bool classLevel, ref bool forgeEntry) {
            var results = new List<string>();
            int annotations = Short(reader);
            for (int i = 0; i < annotations; i++) {
                string descriptor = symbols.Text[Short(reader)];
                int fields = Short(reader);
                if (!classLevel && (descriptor == "Lnet/minecraftforge/fml/common/Mod$EventHandler;" ||
                    descriptor == "Lcpw/mods/fml/common/Mod$EventHandler;")) forgeEntry = true;
                bool isMixin = descriptor == "Lorg/spongepowered/asm/mixin/Mixin;";
                bool isInjection = descriptor != null && (descriptor.StartsWith("Lorg/spongepowered/asm/mixin/injection/", StringComparison.Ordinal) ||
                    descriptor.StartsWith("Lcom/llamalad7/mixinextras/injector/", StringComparison.Ordinal));
                var selectors = new List<string>();
                var points = new List<string>();
                for (int j = 0; j < fields; j++) {
                    string key = symbols.Text[Short(reader)];
                    List<string> values = null;
                    if (classLevel && isMixin && (key == "value" || key == "targets")) values = selectors;
                    if (!classLevel && isInjection && key == "method") values = selectors;
                    if (!classLevel && isInjection && key == "at") values = points;
                    ReadAnnotationValue(reader, symbols, 0, values);
                }
                if (selectors.Count == 0 || results.Count >= 12) continue;
                if (classLevel) results.AddRange(selectors);
                else {
                    string kind = descriptor.Substring(descriptor.LastIndexOf('/') + 1).TrimEnd(';');
                    results.Add("@" + kind + " target " + String.Join(", ", selectors) +
                        (points.Count > 0 ? " at " + String.Join(", ", points) : ""));
                }
            }
            return results;
        }

        private static void ReadClassMethods(BinaryReader reader, ClassSymbols symbols, string path,
            Dictionary<string, MethodActions> methods, HashSet<string> tickTargets, List<string> parsedOwners,
            List<string> stringFindings, List<string> stringContext) {
            Short(reader); // access flags
            string owner = symbols.Name(Short(reader));
            if (parsedOwners != null) parsedOwners.Add(owner);
            string superclass = symbols.Name(Short(reader));
            symbols.LoaderSuperclass = superclass == "java/lang/ClassLoader" || superclass == "java/security/SecureClassLoader" || superclass == "java/net/URLClassLoader";
            int interfaces = Short(reader);
            bool tickListener = false;
            for (int i = 0; i < interfaces; i++) {
                string type = symbols.Name(Short(reader));
                if (type == "net/fabricmc/fabric/api/client/event/lifecycle/v1/ClientTickEvents$StartTick" ||
                    type == "net/fabricmc/fabric/api/client/event/lifecycle/v1/ClientTickEvents$EndTick") tickListener = true;
            }
            int fields = Short(reader);
            for (int i = 0; i < fields; i++) {
                Skip(reader, 6);
                int attributes = Short(reader);
                for (int j = 0; j < attributes; j++) {
                    Short(reader);
                    reader.BaseStream.Position = EndOfAttribute(reader, Int32BE(reader));
                }
            }
            var parsed = new List<MethodActions>();
            var callbacks = new HashSet<int>();
            int count = Short(reader);
            for (int i = 0; i < count; i++) {
                Short(reader);
                string name = symbols.Text[Short(reader)], descriptor = symbols.Text[Short(reader)];
                MethodActions decoded = null;
                bool forgeEntry = false;
                var hooks = new List<string>();
                int attributes = Short(reader);
                for (int j = 0; j < attributes; j++) {
                    string attribute = symbols.Text[Short(reader)];
                    int end = EndOfAttribute(reader, Int32BE(reader));
                    if (attribute == "Code") {
                        var method = ReadMethodCode(reader, symbols, owner, name, descriptor, path);
                        decoded = method;
                        if (reader.BaseStream.Position > end) throw new InvalidDataException("Code exceeded its attribute.");
                        if ((tickListener && (name == "onStartTick" || name == "onEndTick")) ||
                            descriptor == "(Lnet/minecraftforge/event/TickEvent$ClientTickEvent;)V" ||
                            descriptor == "(Lnet/minecraftforge/fml/common/gameevent/TickEvent$ClientTickEvent;)V" ||
                            descriptor == "(Lcpw/mods/fml/common/gameevent/TickEvent$ClientTickEvent;)V" ||
                            descriptor == "(Lnet/neoforged/neoforge/client/event/ClientTickEvent$Pre;)V" ||
                            descriptor == "(Lnet/neoforged/neoforge/client/event/ClientTickEvent$Post;)V") method.Actions |= GameAction.TickHandler;
                        if (descriptor.IndexOf("Lnet/minecraft/network/packet/s2c/play/EntityVelocityUpdateS2CPacket;", StringComparison.Ordinal) >= 0 ||
                            descriptor.IndexOf("Lnet/minecraft/network/protocol/game/ClientboundSetEntityMotionPacket;", StringComparison.Ordinal) >= 0 ||
                            descriptor.IndexOf("Lnet/minecraft/class_2743;", StringComparison.Ordinal) >= 0) method.Actions |= GameAction.VelocityPacket | GameAction.PacketTypeCheck;
                        if (descriptor.IndexOf("Lnet/minecraft/screen/GenericContainerScreenHandler;", StringComparison.Ordinal) >= 0 ||
                            descriptor.IndexOf("Lnet/minecraft/world/inventory/ChestMenu;", StringComparison.Ordinal) >= 0 ||
                            descriptor.IndexOf("Lnet/minecraft/class_1707;", StringComparison.Ordinal) >= 0) method.Actions |= GameAction.Container;
                        if (method.TickCallbacks != null && Has(method.Actions, GameAction.Tick | GameAction.TickRegister)) callbacks.UnionWith(method.TickCallbacks);
                        parsed.Add(method);
                    } else if (attribute == "RuntimeVisibleAnnotations" || attribute == "RuntimeInvisibleAnnotations") {
                        hooks.AddRange(ReadMixinAnnotations(reader, symbols, false, ref forgeEntry));
                        if (reader.BaseStream.Position > end) throw new InvalidDataException("Annotation exceeded its attribute.");
                    }
                    reader.BaseStream.Position = end;
                }
                if (decoded != null) {
                    decoded.ForgeEntry = forgeEntry;
                    if (hooks.Count > 0) decoded.Hooks = hooks;
                }
            }
            var mixinTargets = new List<string>();
            bool unusedForgeEntry = false;
            int classAttributes = Short(reader);
            for (int i = 0; i < classAttributes; i++) {
                string attribute = symbols.Text[Short(reader)];
                int end = EndOfAttribute(reader, Int32BE(reader));
                if (attribute == "RuntimeVisibleAnnotations" || attribute == "RuntimeInvisibleAnnotations") {
                    mixinTargets.AddRange(ReadMixinAnnotations(reader, symbols, true, ref unusedForgeEntry));
                    if (reader.BaseStream.Position > end) throw new InvalidDataException("Class annotation exceeded its attribute.");
                } else if (attribute == "BootstrapMethods" && callbacks.Count > 0) {
                    int bootstrapCount = Short(reader);
                    for (int j = 0; j < bootstrapCount; j++) {
                        int bootstrap = symbols.A[Short(reader)];
                        int args = Short(reader);
                        bool lambda = callbacks.Contains(j) && symbols.MethodKey(bootstrap).StartsWith("java/lang/invoke/LambdaMetafactory.", StringComparison.Ordinal);
                        for (int k = 0; k < args; k++) {
                            int argument = Short(reader);
                            if (lambda && k == 1 && symbols.Tag[argument] == 15) tickTargets.Add(symbols.MethodKey(symbols.A[argument]));
                        }
                    }
                    if (reader.BaseStream.Position > end) throw new InvalidDataException("Invalid bootstrap table.");
                }
                reader.BaseStream.Position = end;
            }
            foreach (var method in parsed) {
                if (method.Hooks != null && mixinTargets.Count > 0) method.MixinTargets = mixinTargets;
                if (!methods.ContainsKey(method.Key)) methods.Add(method.Key, method);
            }
            if (stringFindings == null || (stringFindings.Count >= 24 && stringContext.Count >= 24)) return;
            HashSet<string> arrayFields = null;
            foreach (var method in parsed) {
                if (method.InitializedArrayFields == null) continue;
                if (arrayFields == null) arrayFields = new HashSet<string>(StringComparer.Ordinal);
                arrayFields.UnionWith(method.InitializedArrayFields);
            }
            bool sawHelper = false;
            foreach (var helper in parsed) {
                if (!helper.ConstructsOpaqueString) continue;
                if (helper.ReadsEncodedString) {
                    foreach (var caller in parsed) {
                        if (caller.LiteralStringCalls == null || !caller.LiteralStringCalls.Contains(helper.Key)) continue;
                        if (stringFindings.Count < 24)
                            stringFindings.Add("STRINGCONSTRUCTION|" + path + "|" + helper.Key + " called from " + caller.Name +
                                ", uses Java Base64 decoding on a string constant before the array transformation");
                        break;
                    }
                    continue;
                }
                if (arrayFields == null) continue;
                sawHelper = true;
                var linkedFields = new HashSet<string>(StringComparer.Ordinal);
                string callerName = null;
                foreach (var caller in parsed) {
                    if (caller.ArrayStringCalls == null) continue;
                    foreach (var call in caller.ArrayStringCalls) {
                        if (call.Key == helper.Key && arrayFields.Contains(call.Value)) {
                            linkedFields.Add(call.Value);
                            if (callerName == null) callerName = caller.Name;
                        }
                    }
                }
                if (linkedFields.Count > 0) {
                    if (stringFindings.Count < 24)
                        stringFindings.Add("STRINGCONSTRUCTION|" + path + "|" + helper.Key + " called from " + callerName +
                            ", linked array fields: " + linkedFields.Count);
                } else if (stringContext.Count < 24) {
                    stringContext.Add("STRINGARRAYINFO|" + path + "|" + helper.Key +
                        " | array fields initialized in this class: " + arrayFields.Count + " | input link unresolved");
                }
            }
            if (!sawHelper && arrayFields != null && arrayFields.Count >= 2 && stringContext.Count < 24)
                stringContext.Add("STRINGARRAYINFO|" + path + "|array fields initialized in this class: " +
                    arrayFields.Count + " | no matching string helper");
        }

        private static bool Has(GameAction actions, GameAction required) { return (actions & required) == required; }

        private static GameAction BehaviorActions(string behavior) {
            switch (behavior) {
                case "TICKATTACK": return GameAction.Target | GameAction.Attack;
                case "TARGETEDATTACK": return GameAction.TargetedAttack;
                case "ENTITYVALUEATTACK": return GameAction.TracedEntityAttack;
                case "CRYSTALCOMBAT": return GameAction.Crystal | GameAction.Target | GameAction.Use | GameAction.Attack;
                case "ANCHORCOMBAT": return GameAction.Anchor | GameAction.Glowstone | GameAction.Target | GameAction.Slot | GameAction.Use;
                case "TICKTOTEM": return GameAction.Totem | GameAction.Inventory;
                case "OFFHANDSWAP": return GameAction.OffhandSwap;
                case "TOTEMOFFHANDBUTTON": return GameAction.TotemOffhandButton;
                case "TOTEMOFFHANDLINK": return GameAction.OffhandButton | GameAction.Offhand | GameAction.Totem | GameAction.StackItem;
                case "TICKSWAP": return GameAction.Slot | GameAction.Attack | GameAction.Use | GameAction.Input | GameAction.Target;
                case "TICKINPUT": return GameAction.CombatKey | GameAction.Input | GameAction.Target;
                case "AIMATTACK": return GameAction.Aim | GameAction.Target | GameAction.Attack;
                case "REACHWRITE": return GameAction.Reach | GameAction.AttributeWrite;
                case "MOVECOMBAT": return GameAction.Movement | GameAction.Target | GameAction.Attack;
                case "TICKPACKET": return GameAction.GamePacket | GameAction.Send;
                case "PACKETFILTER": return GameAction.PacketTypeCheck | GameAction.Cancel;
                case "PACKETRETURN": return GameAction.PacketTypeCheck | GameAction.CallbackReturn;
                case "FISHINGREACTION": return GameAction.FishingReaction;
                default: return GameAction.None;
            }
        }

        private static void AddSpecificActions(MethodActions method, GameAction connected, List<string> signals, bool tick, bool packetFilter) {
            GameAction direct = method.Actions;
            if (tick && Has(direct, GameAction.Target | GameAction.RotationPacket | GameAction.Send) &&
                (connected & (GameAction.Attack | GameAction.BlockUse)) != 0) signals.Add("SILENTROTATION");
            if (Has(direct, GameAction.VelocityPacket) &&
                (packetFilter || Has(direct, GameAction.PacketWrite) ||
                 Has(direct, GameAction.LocalPlayer | GameAction.EntityId | GameAction.Movement))) signals.Add("VELOCITY");
            if (tick && Has(direct, GameAction.CombatKey | GameAction.KeyRelease) &&
                (direct & (GameAction.Attack | GameAction.Use)) != 0) signals.Add("INPUTREPLACE");
            if (tick && Has(direct, GameAction.BlockState | GameAction.Below | GameAction.BlockUse) &&
                (connected & (GameAction.Slot | GameAction.Aim)) != 0) signals.Add("SCAFFOLD");
            if (tick && Has(direct, GameAction.Container | GameAction.SlotRead | GameAction.QuickMove | GameAction.Inventory))
                signals.Add("CONTAINERTRANSFER");
            if (tick && Has(direct, GameAction.Armor | GameAction.StackItem | GameAction.Inventory))
                signals.Add("ARMOREEQUIP");
            if (Has(direct, GameAction.DepthOutline | GameAction.EntityList)) signals.Add("ENTITYOVERLAY");
            if (tick && Has(direct, GameAction.CooldownReset | GameAction.Use)) signals.Add("FASTUSE");
            if (tick && Has(connected, GameAction.FishingReaction)) signals.Add("FISHINGREACTION");
            if (Has(direct, GameAction.DetachedCamera)) signals.Add("DETACHEDCAMERA");
            bool miningHook = (method.ClearsMiningDelay || method.ClearsOwnMiningDelay || method.ForcesMiningProgress ||
                method.ForcesOwnMiningProgress || method.SendsMiningCompletion) && HasMixinHook(method, IsMiningController, "Inject",
                    "updateBlockBreakingProgress", "method_2902", "continueDestroyBlock",
                    "updateBlockBreakingProgress(Lnet/minecraft/util/math/BlockPos;Lnet/minecraft/util/math/Direction;)Z",
                    "method_2902(Lnet/minecraft/class_2338;Lnet/minecraft/class_2350;)Z",
                    "continueDestroyBlock(Lnet/minecraft/core/BlockPos;Lnet/minecraft/core/Direction;)Z");
            if ((tick && method.ClearsMiningDelay && method.ReadsMiningState) ||
                (miningHook && (method.ClearsMiningDelay || method.ClearsOwnMiningDelay)))
                signals.Add("MININGDELAY");
            if ((tick && method.ReadsMiningState && method.ForcesMiningProgress) ||
                (miningHook && (method.ForcesMiningProgress || method.ForcesOwnMiningProgress))) signals.Add("MININGPROGRESS");
            if ((tick || miningHook) && method.SendsMiningCompletion) signals.Add("MININGPACKET");
            if (method.GroundDuringFall) signals.Add("FALLGROUNDFLAG");
            if (method.SendsGroundDuringFall) signals.Add("FALLGROUNDPACKET");
            string slowHook = method.SetsUnscaledItemSpeed ? "Inject" : method.ReturnsUnscaledItemSpeed ? "ModifyReturnValue" : null;
            if (slowHook != null && HasMixinHook(method, IsClientPlayer, slowHook,
                "getActiveItemSpeedMultiplier", "method_75410", "itemUseSpeedMultiplier",
                "getActiveItemSpeedMultiplier()F", "method_75410()F", "itemUseSpeedMultiplier()F"))
                signals.Add("ITEMSLOWDOWN");
            string sprintHook = method.SetsFalse ? "Inject" : method.ReturnsFalse ? "ModifyReturnValue" : null;
            if (sprintHook != null && HasMixinHook(method, IsClientPlayer, sprintHook,
                "isBlockedFromSprinting", "method_75409", "isSlowDueToUsingItem",
                "isBlockedFromSprinting()Z", "method_75409()Z", "isSlowDueToUsingItem()Z"))
                signals.Add("ITEMSPRINT");
            if (Has(direct, GameAction.ReadHitbox | GameAction.ExpandHitbox) &&
                (Has(direct, GameAction.CallbackReturn) || (tick && Has(direct, GameAction.TargetedAttack)))) signals.Add("HITBOXCHANGE");
        }

        private static bool HasRelevantMixin(MethodActions method) {
            return method.MixinTargets != null &&
                (method.Actions & (GameAction.Cancel | GameAction.CallbackReturn | GameAction.PacketWrite | GameAction.Send)) != 0;
        }

        private static bool IsEntityHudCandidate(MethodActions method) {
            return method.HudRenderMethod && (method.ReadsWorldEntities || Has(method.Actions, GameAction.EntityList)) &&
                method.ReadsInterpolatedPosition && method.ReadsEntityWidth && method.ReadsEntityHeight;
        }

        private static bool IsBlockOutlineCandidate(MethodActions method) {
            return method.ScansBlockRegion && (method.HudRenderMethod || Has(method.Actions, GameAction.DepthOutline));
        }

        private static void ReportMethodBehaviors(Dictionary<string, MethodActions> methods, HashSet<string> tickTargets, List<string> hits) {
            var queueDrains = new Dictionary<string, MethodActions>(StringComparer.Ordinal);
            var blockCacheWriters = new Dictionary<string, MethodActions>(StringComparer.Ordinal);
            foreach (var method in methods.Values) {
                if (method.BlockCacheWrites != null) {
                    foreach (var write in method.BlockCacheWrites)
                        blockCacheWriters[write.Field + "|" + write.Element] = method;
                }
                if (method.QueueFields == null || !Has(method.Actions, GameAction.QueueTake | GameAction.Send)) continue;
                foreach (string field in method.QueueFields) queueDrains[field] = method;
            }
            var actions = new Dictionary<string, GameAction>(StringComparer.Ordinal);
            GameAction observed = GameAction.None;
            bool hasRelevantMixin = false;
            foreach (var method in methods.Values) {
                actions[method.Key] = method.Actions;
                if (HasRelevantMixin(method) || method.GroundDuringFall || method.SendsGroundDuringFall ||
                    IsEntityHudCandidate(method) || IsBlockOutlineCandidate(method) ||
                    (method.MixinTargets != null && (method.ClearsMiningDelay || method.ClearsOwnMiningDelay ||
                        method.ForcesMiningProgress || method.ForcesOwnMiningProgress || method.SendsMiningCompletion ||
                        method.ReturnsUnscaledItemSpeed || method.ReturnsFalse)))
                    hasRelevantMixin = true;
                observed |= method.Actions;
            }
            if (tickTargets.Count == 0 && !hasRelevantMixin && !Has(observed, GameAction.TickHandler) &&
                !Has(observed, GameAction.Reach | GameAction.AttributeWrite) &&
                !(Has(observed, GameAction.PacketTypeCheck) && (observed & (GameAction.Cancel | GameAction.CallbackReturn)) != 0) &&
                !Has(observed, GameAction.PacketWrite) && !Has(observed, GameAction.DepthOutline | GameAction.EntityList) &&
                !Has(observed, GameAction.DetachedCamera) && blockCacheWriters.Count == 0 &&
                !Has(observed, GameAction.VelocityPacket | GameAction.Movement) &&
                !Has(observed, GameAction.ReadHitbox | GameAction.ExpandHitbox | GameAction.CallbackReturn)) return;
            // General leads keep their existing reach. Carry direct combat evidence through one extra helper.
            GameAction directEvidence = GameAction.TotemOffhandButton | GameAction.TracedEntityAttack;
            for (int depth = 0; depth < 4; depth++) {
                bool changed = false;
                var next = new Dictionary<string, GameAction>(methods.Count, StringComparer.Ordinal);
                foreach (var method in methods.Values) {
                    GameAction combined = actions[method.Key];
                    GameAction called;
                    if (method.Calls != null) {
                        foreach (var call in method.Calls) if (actions.TryGetValue(call, out called)) {
                            combined |= depth == 3 ? called & directEvidence :
                                called & ~(GameAction.Tick | GameAction.TickRegister | GameAction.TickHandler);
                        }
                    }
                    changed |= combined != actions[method.Key];
                    next.Add(method.Key, combined);
                }
                actions = next;
                if (!changed) break;
            }
            var reported = new HashSet<string>(StringComparer.Ordinal);
            foreach (var method in methods.Values) {
                GameAction flags = actions[method.Key];
                bool tick = tickTargets.Contains(method.Key) || Has(method.Actions, GameAction.TickHandler);
                bool packetCallback = Has(method.Actions, GameAction.PacketTypeCheck) &&
                    method.Key.IndexOf("Lorg/spongepowered/asm/mixin/injection/callback/CallbackInfo", StringComparison.Ordinal) >= 0;
                bool packetFilter = packetCallback && Has(method.Actions, GameAction.Cancel);
                bool packetReturn = packetCallback && Has(method.Actions, GameAction.CallbackReturn);
                bool packetWrite = Has(method.Actions, GameAction.PacketWrite);
                var signals = new List<string>();
                AddSpecificActions(method, flags, signals, tick, packetFilter);
                MethodActions hudOutlineHelper = null;
                string cacheEvidence = null;
                if (blockCacheWriters.Count != 0 && method.BlockCacheDraws != null) {
                    foreach (var draw in method.BlockCacheDraws) {
                        MethodActions writer, helperMethod;
                        if (!blockCacheWriters.TryGetValue(draw.Field + "|" + draw.Element, out writer) || writer == method) continue;
                        bool direct = draw.OutlineCalls >= 3;
                        if (!direct && (draw.Draw == null || !methods.TryGetValue(draw.Draw, out helperMethod) || helperMethod.HudOutlineCalls < 3)) continue;
                        cacheEvidence = " reads " + draw.Field + " written by " + writer.Name;
                        signals.Add("CACHEDBLOCKOUTLINE");
                        break;
                    }
                }
                bool entityHud = IsEntityHudCandidate(method), blockOutline = IsBlockOutlineCandidate(method);
                if (entityHud || blockOutline) {
                    bool drawsOutline = method.HudOutlineCalls >= 3 || (blockOutline && Has(method.Actions, GameAction.DepthOutline));
                    if (!drawsOutline && method.Calls != null) {
                        foreach (string call in method.Calls) {
                            MethodActions draw;
                            if (!methods.TryGetValue(call, out draw) || draw.HudOutlineCalls < 3) continue;
                            hudOutlineHelper = draw;
                            drawsOutline = true;
                            break;
                        }
                    }
                    if (drawsOutline && entityHud) signals.Add("ENTITYHUD");
                    if (drawsOutline && blockOutline) signals.Add("BLOCKOUTLINE");
                }
                if (HasRelevantMixin(method)) signals.Add("MIXINHOOK");
                if (!tick && !packetFilter && !packetReturn && !packetWrite && signals.Count == 0 &&
                    !Has(flags, GameAction.Reach | GameAction.AttributeWrite | GameAction.Target | GameAction.Attack)) continue;
                string evidence = method.Path + "|" + method.Name;
                if (tick && Has(flags, GameAction.TracedEntityAttack)) signals.Add("ENTITYVALUEATTACK");
                else if (tick && Has(flags, GameAction.TargetedAttack)) signals.Add("TARGETEDATTACK");
                else if (tick && Has(flags, GameAction.Attack | GameAction.Target)) signals.Add("TICKATTACK");
                bool crystalPlace = Has(method.Actions, GameAction.Crystal | GameAction.StackItem | GameAction.Target | GameAction.BlockUse);
                bool crystalBreak = Has(method.Actions, GameAction.CrystalEntity | GameAction.TracedEntityAttack);
                if (tick && crystalPlace) signals.Add("CRYSTALPLACE");
                if (tick && crystalBreak) signals.Add("CRYSTALBREAK");
                if (tick && !crystalPlace && !crystalBreak && Has(flags, GameAction.Crystal | GameAction.Target | GameAction.Use | GameAction.Attack)) signals.Add("CRYSTALCOMBAT");
                if (tick && Has(method.Actions, GameAction.Elytra | GameAction.ChestSlot | GameAction.StackItem | GameAction.Inventory)) signals.Add("ELYTRAINVENTORY");
                if (tick && Has(flags, GameAction.Anchor | GameAction.Glowstone | GameAction.Target | GameAction.Slot | GameAction.Use)) signals.Add("ANCHORCOMBAT");
                if (tick && Has(flags, GameAction.TotemOffhandButton)) signals.Add("TOTEMOFFHANDBUTTON");
                else if (tick && Has(flags, GameAction.OffhandButton | GameAction.Offhand | GameAction.Totem | GameAction.StackItem))
                    signals.Add("TOTEMOFFHANDLINK");
                else if (tick && Has(flags, GameAction.OffhandSwap)) signals.Add("OFFHANDSWAP");
                else if (tick && Has(flags, GameAction.Totem | GameAction.Inventory)) signals.Add("TICKTOTEM");
                if (tick && Has(flags, GameAction.Slot) && ((flags & (GameAction.Attack | GameAction.Use)) != 0) && ((flags & (GameAction.Target | GameAction.Input)) != 0)) signals.Add("TICKSWAP");
                if (tick && Has(flags, GameAction.CombatKey | GameAction.Input | GameAction.Target)) signals.Add("TICKINPUT");
                if (tick && Has(flags, GameAction.Aim | GameAction.Target | GameAction.Attack)) signals.Add("AIMATTACK");
                if (Has(flags, GameAction.Reach | GameAction.AttributeWrite) && (tick || Has(flags, GameAction.Target | GameAction.Attack))) signals.Add("REACHWRITE");
                if (tick && Has(flags, GameAction.Movement | GameAction.Target | GameAction.Attack)) signals.Add("MOVECOMBAT");
                if (tick && Has(flags, GameAction.GamePacket | GameAction.Send) && (flags & (GameAction.Input | GameAction.Slot | GameAction.Target)) != 0) signals.Add("TICKPACKET");
                if (packetFilter) {
                    signals.Add("PACKETFILTER");
                    if (method.QueueFields != null && Has(method.Actions, GameAction.QueueAdd)) {
                        foreach (string field in method.QueueFields) {
                            MethodActions drain;
                            if (queueDrains.TryGetValue(field, out drain) && drain != method) {
                                hits.Add("PACKETREPLAY|" + evidence + " -> " + drain.Path + " [" + drain.Name + "] via " + field);
                                break;
                            }
                        }
                    }
                }
                if (packetReturn) signals.Add("PACKETRETURN");
                if (packetWrite) signals.Add("PACKETWRITE");
                foreach (var kind in signals) {
                    if (reported.Count == 120) { hits.Add("METHODLIMIT"); return; }
                    if (!reported.Add(kind + "|" + evidence)) continue;
                    string helper = (kind == "ENTITYHUD" || kind == "BLOCKOUTLINE") && hudOutlineHelper != null ? " via " + hudOutlineHelper.Name : "";
                    if (kind == "CACHEDBLOCKOUTLINE") helper = cacheEvidence;
                    GameAction called;
                    GameAction relevant = BehaviorActions(kind);
                    if (method.Calls != null) {
                        foreach (var call in method.Calls) {
                            if (actions.TryGetValue(call, out called) && (called & ~method.Actions & relevant) != 0) {
                                helper = " via " + methods[call].Name;
                                break;
                            }
                        }
                    }
                    if (method.MixinTargets != null) {
                        helper += " [" + String.Join("; ", method.Hooks) + " in " + String.Join(", ", method.MixinTargets) + "]";
                    }
                    hits.Add(kind + "|" + evidence + helper);
                }
            }
        }

        public sealed class ReleaseDigests {
            public string Sha256 { get; private set; }
            public string Sha512 { get; private set; }
            public string Sha1 { get; private set; }

            public static ReleaseDigests Read(Stream stream, bool includeSha1) {
                long position = stream.Position;
                long remaining = stream.Length;
                try {
                    stream.Position = 0;
                    using (var sha256 = SHA256.Create())
                    using (var sha512 = SHA512.Create())
                    using (var sha1 = includeSha1 ? SHA1.Create() : null) {
                        var buffer = new byte[65536];
                        while (remaining > 0) {
                            int count = stream.Read(buffer, 0, (int)Math.Min(remaining, buffer.Length));
                            if (count == 0) throw new IOException("Archive changed while hashing.");
                            sha256.TransformBlock(buffer, 0, count, null, 0);
                            sha512.TransformBlock(buffer, 0, count, null, 0);
                            if (sha1 != null) sha1.TransformBlock(buffer, 0, count, null, 0);
                            remaining -= count;
                        }
                        if (stream.ReadByte() != -1) throw new IOException("Archive changed while hashing.");
                        sha256.TransformFinalBlock(buffer, 0, 0);
                        sha512.TransformFinalBlock(buffer, 0, 0);
                        if (sha1 != null) sha1.TransformFinalBlock(buffer, 0, 0);
                        return new ReleaseDigests {
                            Sha256 = BitConverter.ToString(sha256.Hash).Replace("-", ""),
                            Sha512 = BitConverter.ToString(sha512.Hash).Replace("-", "").ToLowerInvariant(),
                            Sha1 = sha1 == null ? null : BitConverter.ToString(sha1.Hash).Replace("-", "").ToLowerInvariant()
                        };
                    }
                } finally { stream.Position = position; }
            }
        }

        public sealed class PreparedArchive : IDisposable {
            public FileStream Stream { get; private set; }
            public ZipArchive Archive { get; private set; }
            public CombatAnalysis Analysis { get; private set; }
            public string Hash { get; private set; }
            public ReleaseDigests Digests { get; private set; }

            public static Task<PreparedArchive> Start(string path, bool repeatedLength, bool prepareAnalysis, bool releaseLookup, bool includeSha1) {
                return Task.Run(() => {
                    var work = new PreparedArchive();
                    try {
                        work.Stream = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read);
                        if (work.Stream.Length <= 512L * 1024 * 1024) {
                            work.Archive = new ZipArchive(work.Stream, ZipArchiveMode.Read, true);
                            if (work.Archive.Entries.Count <= 50000) {
                                if (repeatedLength) {
                                    work.Stream.Position = 0;
                                    if (releaseLookup) {
                                        work.Digests = ReleaseDigests.Read(work.Stream, includeSha1);
                                        work.Hash = work.Digests.Sha256;
                                    } else using (var hash = SHA256.Create()) {
                                        work.Hash = BitConverter.ToString(hash.ComputeHash(work.Stream)).Replace("-", "");
                                    }
                                }
                                if (prepareAnalysis) {
                                    work.Stream.Position = 0;
                                    work.Analysis = AnalyzeCombatCode(work.Archive);
                                }
                                work.Stream.Position = 0;
                                return work;
                            }
                        }
                    } catch (Exception) {
                        // The normal scan retries failures and reports the original coverage reason.
                    }
                    work.Dispose();
                    return null;
                });
            }

            public void Dispose() {
                try { if (Archive != null) Archive.Dispose(); }
                finally { if (Stream != null) Stream.Dispose(); }
            }
        }

        public sealed class CombatAnalysis {
            internal Dictionary<string, MethodActions> Methods;
            internal HashSet<string> TickTargets;
            internal List<string> Owners;
            internal int Classes;
            internal long ClassBytes;

            public string[] Hits { get; internal set; }
            public int MethodCount { get { return Methods.Count; } }
            public long DecodedBytes { get { return ClassBytes; } }

            private static HashSet<string> EntrypointMethods(string[] entrypoints) {
                var callbacks = new HashSet<string>(StringComparer.Ordinal);
                foreach (string entry in entrypoints) {
                    if (String.IsNullOrEmpty(entry)) continue;
                    string[] parts = entry.Replace('.', '/').Split(new string[] { "::" }, StringSplitOptions.None);
                    if (parts.Length == 2) callbacks.Add(parts[0] + "." + parts[1]);
                    else if (parts.Length == 1) {
                        foreach (string name in new string[] { "<init>", "onInitialize", "onInitializeClient", "onPreLaunch" })
                            callbacks.Add(parts[0] + "." + name);
                    }
                }
                return callbacks;
            }

            public string[] FindCleartextLabels() {
                var byClass = new Dictionary<string, Dictionary<string, string>>(StringComparer.Ordinal);
                var lifecycleClasses = new HashSet<string>(StringComparer.Ordinal);
                foreach (var method in Methods.Values) {
                    if (method.Name.EndsWith(".onEnable", StringComparison.Ordinal) ||
                        method.Name.EndsWith(".onTick", StringComparison.Ordinal) ||
                        method.Name.EndsWith(".onClientTick", StringComparison.Ordinal)) lifecycleClasses.Add(method.Path);
                    if (method.CleartextReviewLabels == null) continue;
                    foreach (string label in method.CleartextReviewLabels) {
                        string key = NormalizeLabelText(label);
                        Dictionary<string, string> labels;
                        if (!byClass.TryGetValue(method.Path, out labels))
                            byClass.Add(method.Path, labels = new Dictionary<string, string>(StringComparer.Ordinal));
                        if (!labels.ContainsKey(key)) labels.Add(key, label + " [" + method.Name + "]");
                    }
                }
                var rows = new List<string>();
                foreach (var item in byClass) {
                    if (item.Value.Count < 2 && (item.Value.ContainsKey("reach") || !lifecycleClasses.Contains(item.Key))) continue;
                    rows.Add(item.Key + "|" + String.Join(", ", item.Value.Values));
                    if (rows.Count >= 12) break;
                }
                return rows.ToArray();
            }

            public string[] FindIncompleteGameplayRoutes(string[] entrypoints) {
                var rows = new List<string>();
                var entries = EntrypointMethods(entrypoints);
                var entryOwners = new HashSet<string>(StringComparer.Ordinal);
                foreach (var method in Methods.Values) if (entries.Contains(method.Name)) entryOwners.Add(method.Owner);
                var opaqueClasses = new HashSet<string>(StringComparer.Ordinal);
                foreach (string hit in Hits) {
                    if (hit.StartsWith("STRINGCONSTRUCTION|", StringComparison.Ordinal)) opaqueClasses.Add(hit.Split('|')[1]);
                }
                int inspected = 0;
                foreach (var root in Methods.Values) {
                    if (root.Calls == null) continue;
                    string rootName = root.Name.Substring(root.Owner.Length + 1);
                    bool registeredTick = Has(root.Actions, GameAction.TickHandler) || TickTargets.Contains(root.Key);
                    bool declared = entryOwners.Contains(root.Owner);
                    bool tickLike = registeredTick || (declared &&
                        (rootName == "onClientTick" || rootName == "onTick" || rootName == "tick" || rootName == "clientTick"));
                    bool reachLike = declared && opaqueClasses.Contains(root.Path) &&
                        (tickLike || rootName == "apply" || rootName == "applyReach" || rootName == "updateReach" || entries.Contains(root.Name));
                    if (!tickLike && !reachLike) continue;
                    if (++inspected > 64 || rows.Count >= 12) break;
                    var pending = new Queue<KeyValuePair<MethodActions, string>>();
                    var visited = new HashSet<string>(StringComparer.Ordinal) { root.Key };
                    foreach (string key in root.Calls) {
                        MethodActions callee;
                        if (Methods.TryGetValue(key, out callee) && visited.Add(key))
                            pending.Enqueue(new KeyValuePair<MethodActions, string>(callee, root.Name));
                    }
                    string target = null, attack = null, offhand = null, swap = null, reach = null;
                    int visits = 0;
                    while (pending.Count > 0 && visits++ < 64) {
                        var step = pending.Dequeue();
                        var callee = step.Key;
                        string name = callee.Name.Substring(callee.Owner.Length + 1);
                        string descriptor = callee.Key.Substring(callee.Name.Length);
                        string route = step.Value + " -> " + callee.Name;
                        if (tickLike) {
                            if (target == null && descriptor.StartsWith("()L", StringComparison.Ordinal) &&
                                (name == "findCrosshairTarget" || name == "getCrosshairTarget" || name == "currentTarget" || name == "findAttackTarget")) target = route;
                            if (attack == null && descriptor.StartsWith("(L", StringComparison.Ordinal) &&
                                (callee.Actions & (GameAction.Attack | GameAction.BlockUse | GameAction.Use)) == 0 &&
                                (name == "tryAttack" || name == "performUseOrAttack" || name == "attackTarget")) attack = route;
                            if (offhand == null && descriptor == "()Z" &&
                                (name == "isTotemInOffhand" || name == "hasOffhandTotem")) offhand = route;
                            if (swap == null && descriptor == "()V" && !Has(callee.Actions, GameAction.Inventory) &&
                                (name == "swapTotemToOffhand" || name == "equipTotemInOffhand")) swap = route;
                        }
                        if (reachLike && reach == null && !Has(callee.Actions, GameAction.AttributeWrite) &&
                            (descriptor == "(D)V" || descriptor == "(F)V" || descriptor == "(I)V") &&
                            (name == "setReach" || name == "setAttackReach" || name == "setEntityInteractionRange")) reach = route;
                        if (step.Value != root.Name || callee.Calls == null) continue;
                        foreach (string key in callee.Calls) {
                            MethodActions next;
                            if (Methods.TryGetValue(key, out next) && visited.Add(key))
                                pending.Enqueue(new KeyValuePair<MethodActions, string>(next, route));
                        }
                    }
                    string basis = registeredTick ? "recognized tick signature or registration" : "declared entrypoint class, callback registration unverified";
                    if (target != null && attack != null)
                        rows.Add(root.Path + "|Targeting and attack-like flow (review)|" + target + ", " + attack + " (" + basis + ")");
                    if (offhand != null && swap != null)
                        rows.Add(root.Path + "|Totem offhand flow (review)|" + offhand + ", " + swap + " (" + basis + ")");
                    if (reach != null)
                        rows.Add(root.Path + "|Reach setter flow (review)|" + reach + " (" + basis + ", separate string-construction evidence)");
                }
                return rows.ToArray();
            }

            public string[] FindEntrypointModuleLabels(string[] entrypoints) {
                var groups = new Dictionary<string, string>[ModuleLabelsByFamily.Length];
                for (int i = 0; i < groups.Length; i++) groups[i] = new Dictionary<string, string>(StringComparer.Ordinal);
                var entries = EntrypointMethods(entrypoints);
                var pending = new Queue<KeyValuePair<MethodActions, int>>();
                foreach (var method in Methods.Values) {
                    if (method.ForgeEntry || entries.Contains(method.Name)) pending.Enqueue(new KeyValuePair<MethodActions, int>(method, 0));
                }
                var seen = new HashSet<string>(StringComparer.Ordinal);
                while (pending.Count > 0 && seen.Count < 512) {
                    var entry = pending.Dequeue();
                    var method = entry.Key;
                    if (!seen.Add(method.Key)) continue;
                    if (method.ModuleLabels != null) {
                        foreach (string label in method.ModuleLabels) AddLabelEvidence(groups, label, method, "string constant");
                    }
                    if (method.ModuleLabels != null) {
                        foreach (string label in method.ModuleLabels) AddLabelEvidence(groups, label, method, "string constant");
                    }
                    if (method.EncodedLabels != null) {
                        foreach (var candidate in method.EncodedLabels) {
                            MethodActions decoder;
                            if (!Methods.TryGetValue(candidate.Key, out decoder) || !decoder.LabelDecoderKey.HasValue) continue;

                            byte[] decoded = new byte[candidate.Value.Length];
                            int key = decoder.LabelDecoderKey.Value;

                            for (int i = 0; i < decoded.Length; i++)
                                decoded[i] = (byte)(candidate.Value[i] ^ key);

                            string text = Encoding.UTF8.GetString(decoded);
                            AddLabelEvidence(groups, text, method, "constant XOR");

                            if (!IsModuleLabel(NormalizeModuleLabel(text)) && candidate.Value.Length >= 4) {
                                for (int i = 0; i < decoded.Length; i++)
                                    decoded[i] = (byte)(candidate.Value[i] ^ ((i % 2 == 0) ? key : (key + 1) & 0xFF));
                                text = Encoding.UTF8.GetString(decoded);
                                AddLabelEvidence(groups, text, method, "rolling XOR");
                            }
                        }
                    }
                    if (entry.Value >= 4 || method.Calls == null) continue;
                    foreach (string call in method.Calls) {
                        MethodActions next;
                        if (Methods.TryGetValue(call, out next)) pending.Enqueue(new KeyValuePair<MethodActions, int>(next, entry.Value + 1));
                    }
                }
                var results = new List<string>();
                foreach (var group in groups) {
                    if (group.Count >= 1) results.Add(String.Join("; ", group.Values));
                }
                return results.ToArray();
            }

            private static void AddLabelEvidence(Dictionary<string, string>[] groups, string label, MethodActions method, string kind) {
                string key = NormalizeModuleLabel(label);
                if (key == null) return;
                for (int i = 0; i < groups.Length; i++) {
                    if (Array.IndexOf(ModuleLabelsByFamily[i], key) >= 0 && !groups[i].ContainsKey(key))
                        groups[i].Add(key, label + " [" + method.Name + ", " + kind + "]");
                }
            }

            public sealed class EmbeddedPayload {
                public string Resource;
                public string Route;
                public string Digest;
                public int ClassCount;
                public string Failure;
                public string[] Hits;
            }

            public EmbeddedPayload[] InspectEmbeddedPayloads(ZipArchive archive, string[] entrypoints) {
                if (!Methods.Values.Any(method => method.PayloadReader != null)) return new EmbeddedPayload[0];
                var entries = EntrypointMethods(entrypoints);
                var pending = new Queue<Tuple<MethodActions, string, int>>();
                foreach (var method in Methods.Values)
                    if (method.ForgeEntry || entries.Contains(method.Name))
                        pending.Enqueue(Tuple.Create(method, method.Name, 0));
                var seen = new HashSet<string>(StringComparer.Ordinal);
                var resources = new HashSet<string>(StringComparer.Ordinal);
                var results = new List<EmbeddedPayload>();
                while (pending.Count > 0 && seen.Count < 512 && results.Count < 2) {
                    var next = pending.Dequeue();
                    var method = next.Item1;
                    if (!seen.Add(method.Key)) continue;
                    MethodActions reader, initializer;
                    byte[] key;
                    if (method.PayloadReader != null && Methods.TryGetValue(method.PayloadReader, out reader) &&
                        reader.PayloadResource != null && Methods.TryGetValue(method.Owner + ".<clinit>()V", out initializer) &&
                        initializer.LiteralByteFields != null && initializer.LiteralByteFields.TryGetValue(method.PayloadKeyField, out key) &&
                        resources.Add(reader.PayloadResource))
                        results.Add(InspectPayloadResource(archive, reader.PayloadResource, key, next.Item2));
                    if (next.Item3 >= 4 || method.Calls == null) continue;
                    foreach (string call in method.Calls) {
                        MethodActions child;
                        if (Methods.TryGetValue(call, out child))
                            pending.Enqueue(Tuple.Create(child, next.Item2 + " -> " + child.Name, next.Item3 + 1));
                    }
                }
                return results.ToArray();
            }

            private static EmbeddedPayload InspectPayloadResource(ZipArchive archive, string resource, byte[] key, string route) {
                var result = new EmbeddedPayload { Resource = resource, Route = route, Hits = new string[0] };
                try {
                    var entries = archive.Entries.Where(candidate => candidate.FullName == resource).Take(2).ToArray();
                    if (entries.Length != 1) throw new InvalidDataException("Resource missing or ambiguous.");
                    var entry = entries[0];
                    if (entry.Length < 4 || entry.Length > 8 * 1024 * 1024) throw new InvalidDataException("Resource size limit.");
                    byte[] bytes;
                    using (var input = new BinaryReader(entry.Open())) bytes = input.ReadBytes((int)entry.Length + 1);
                    if (bytes.Length != entry.Length) throw new InvalidDataException("Resource length mismatch.");
                    for (int i = 0; i < bytes.Length; i++) bytes[i] ^= key[i % key.Length];
                    using (var data = new BinaryReader(new MemoryStream(bytes, false)))
                    using (var pack = new MemoryStream())
                    using (var sha = SHA256.Create()) {
                        int count = Int32BE(data);
                        if (count < 1 || count > 256) throw new InvalidDataException("Class count limit.");
                        var hashes = new SortedDictionary<string, string>(StringComparer.Ordinal);
                        var paths = new HashSet<string>(StringComparer.Ordinal);
                        using (var embedded = new ZipArchive(pack, ZipArchiveMode.Create, true)) {
                            for (int i = 0; i < count; i++) {
                                if (data.ReadByte() > 1) throw new InvalidDataException("Invalid class stage.");
                                int nameLength = Int32BE(data);
                                if (nameLength < 1 || nameLength > 255) throw new InvalidDataException("Invalid class name length.");
                                string name = Encoding.UTF8.GetString(data.ReadBytes(nameLength));
                                if (!Regex.IsMatch(name, @"^[A-Za-z0-9_$]+(?:[./][A-Za-z0-9_$]+)*$"))
                                    throw new InvalidDataException("Invalid embedded class name.");
                                string path = name.Replace('.', '/') + ".class";
                                if (!paths.Add(path)) throw new InvalidDataException("Duplicate embedded class.");
                                int size = Int32BE(data);
                                if (size < 8 || size > 512 * 1024) throw new InvalidDataException("Embedded class size limit.");
                                var cls = data.ReadBytes(size);
                                if (cls.Length != size || Int32BE(cls, 0) != unchecked((int)0xCAFEBABE))
                                    throw new InvalidDataException("Invalid embedded class.");
                                hashes.Add(name, BitConverter.ToString(sha.ComputeHash(cls)).Replace("-", ""));
                                using (var target = embedded.CreateEntry(path, CompressionLevel.NoCompression).Open())
                                    target.Write(cls, 0, cls.Length);
                            }
                            if (data.BaseStream.Position != data.BaseStream.Length) throw new InvalidDataException("Trailing resource bytes.");
                        }
                        string rows = String.Concat(hashes.Select(pair => pair.Key + "\t" + pair.Value + "\n"));
                        result.Digest = BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(rows))).Replace("-", "");
                        result.ClassCount = count;
                        pack.Position = 0;
                        using (var embedded = new ZipArchive(pack, ZipArchiveMode.Read, true))
                            result.Hits = AnalyzeCombatCode(embedded).Hits;
                    }
                } catch (IOException) { result.Failure = "Resource could not be read completely."; }
                catch (InvalidDataException ex) { result.Failure = ex.Message; }
                return result;
            }

            public string[] FindLoaderBehavior(string[] entrypoints) {
                var hits = new List<string>();
                if (!System.Linq.Enumerable.Any(Methods.Values, method => method.DecryptedClass)) return hits.ToArray();
                var callbacks = EntrypointMethods(entrypoints);
                var visited = new Dictionary<string, int>(StringComparer.Ordinal);
                int visits = 0;
                foreach (var method in Methods.Values) {
                    if (!method.ForgeEntry && !callbacks.Contains(method.Name)) continue;
                    TraceLoader(method, method.Name, 0, visited, hits, ref visits);
                    if (hits.Count >= 12 || visits >= 512) break;
                }
                return hits.ToArray();
            }

            private void TraceLoader(MethodActions method, string route, int depth, Dictionary<string, int> visited, List<string> hits, ref int visits) {
                int prior;
                if (visits >= 512 || hits.Count >= 12 || (visited.TryGetValue(method.Key, out prior) && prior <= depth)) return;
                visited[method.Key] = depth;
                visits++;
                if (method.DecryptedClass) hits.Add(method.Path + "|" + route);
                if (depth == 4 || method.Calls == null) return;
                foreach (string call in method.Calls) {
                    MethodActions target;
                    if (Methods.TryGetValue(call, out target)) TraceLoader(target, route + " -> " + target.Name, depth + 1, visited, hits, ref visits);
                }
            }

            public void AddToGraph(ZipArchive archive, CombatGraph graph, string archiveName) {
                if (graph.TryReserve(Classes, ClassBytes)) {
                    graph.Merge(Methods, TickTargets, Owners, archiveName);
                } else {
                    // The remaining graph budget changes the parsed prefix and therefore method and owner resolution.
                    InspectCombatCode(archive, graph, archiveName, false);
                }
            }
        }

        public static CombatAnalysis AnalyzeCombatCode(ZipArchive archive) { return InspectCombatCode(archive, null, null, false); }

        public sealed class MultiReleaseView {
            public int Java;
            public string[] Hits;
        }

        public static List<MultiReleaseView> AnalyzeMultiReleaseCode(ZipArchive archive, int preferredJava) {
            var views = new List<MultiReleaseView>();
            var manifest = archive.GetEntry("META-INF/MANIFEST.MF");
            if (manifest == null || manifest.Length > 65536) return views;
            const string prefix = "META-INF/versions/";
            var versions = new SortedDictionary<int, Dictionary<string, ZipArchiveEntry>>();
            bool duplicate = false;
            int entries = 0;
            foreach (var entry in archive.Entries) {
                string path = entry.FullName;
                if (!path.StartsWith(prefix, StringComparison.Ordinal) || !path.EndsWith(".class", StringComparison.Ordinal)) continue;
                int slash = path.IndexOf('/', prefix.Length);
                int version;
                if (slash < 0 || !Int32.TryParse(path.Substring(prefix.Length, slash - prefix.Length), out version) ||
                    version < 9 || prefix + version + "/" != path.Substring(0, slash + 1)) continue;
                if (++entries > 8000) break;
                string logical = path.Substring(slash + 1);
                if (logical.StartsWith("META-INF/", StringComparison.Ordinal)) continue;
                Dictionary<string, ZipArchiveEntry> layer;
                if (!versions.TryGetValue(version, out layer))
                    versions.Add(version, layer = new Dictionary<string, ZipArchiveEntry>(StringComparer.Ordinal));
                if (layer.ContainsKey(logical)) duplicate = true;
                else layer.Add(logical, entry);
            }
            if (versions.Count == 0) return views;
            using (var reader = new BinaryReader(manifest.Open())) {
                var bytes = reader.ReadBytes(65537);
                if (bytes.Length != manifest.Length) return views;
                string main = Encoding.UTF8.GetString(bytes).Replace("\r\n", "\n").Replace('\r', '\n').Split(new[] { "\n\n" }, 2, StringSplitOptions.None)[0];
                main = main.Replace("\n ", "");
                int enabled = 0, headers = 0;
                foreach (string line in main.Split('\n')) {
                    if (!line.StartsWith("Multi-Release:", StringComparison.OrdinalIgnoreCase)) continue;
                    headers++;
                    if (line.Equals("Multi-Release: true", StringComparison.OrdinalIgnoreCase)) enabled++;
                }
                if (headers != 1 || enabled != 1) return views;
            }
            var effective = new Dictionary<string, ZipArchiveEntry>(StringComparer.Ordinal);
            foreach (var entry in archive.Entries) {
                string path = entry.FullName;
                if (path.StartsWith(prefix, StringComparison.Ordinal) || !path.EndsWith(".class", StringComparison.Ordinal)) continue;
                if (effective.ContainsKey(path)) duplicate = true;
                else if (effective.Count < 8000) effective.Add(path, entry);
                else { entries = 8001; break; }
            }
            if (duplicate || entries > 8000) {
                views.Add(new MultiReleaseView { Java = -1, Hits = new string[0] });
                return views;
            }
            var targets = new SortedSet<int>();
            int preferredLayer = 0;
            foreach (int version in versions.Keys) if (version <= preferredJava) preferredLayer = version;
            if (preferredLayer != 0) targets.Add(preferredLayer);
            foreach (int version in versions.Keys) {
                if (targets.Count >= 4) break;
                targets.Add(version);
            }
            views.Add(new MultiReleaseView { Java = 8, Hits = InspectCombatCode(archive, null, null, false, effective.Values).Hits });
            foreach (var layer in versions) {
                foreach (var entry in layer.Value) effective[entry.Key] = entry.Value;
                if (targets.Contains(layer.Key))
                    views.Add(new MultiReleaseView { Java = layer.Key, Hits = InspectCombatCode(archive, null, null, false, effective.Values).Hits });
            }
            if (versions.Count > targets.Count) views.Add(new MultiReleaseView { Java = -1, Hits = new string[0] });
            return views;
        }

        public static string[] CollectBehaviorFingerprints(ZipArchive archive) { return InspectCombatCode(archive, null, null, true).Hits; }

        private static readonly string[][] BehaviorReferenceRules = new string[][] {
            // Vector Addon 0.4.0: PacketHoleFill.onPreTick and SurroundPlus.onPreTick.
            new string[] { "Vector Addon 0.4.0", "FE01EE24B376092D22C488395E985A13FA063594111D93AC3124355033851D2B", "7D7780C0C7E2FF7653C643FC1C12D81A47C9C37D04274FA647A0AEC81AE3F998" },
            // ThunderHack 1.7: Aura.attack and AutoTotem.swapTo.
            new string[] { "ThunderHack 1.7 for 1.21", "4928FB6DCD92E100A0DBE7DA9E92B6635BEE33F22CD1D92B28347739508BD0F5", "8AFB92C0873DF45AAECBB6FBF8596BD863702D7B1A57416855ED5FE217469ED5" }
        };

        public static string[] BehaviorReferenceRows() {
            var rows = new string[BehaviorReferenceRules.Length];
            for (int i = 0; i < rows.Length; i++) rows[i] = String.Join("|", BehaviorReferenceRules[i]);
            return rows;
        }

        private static CombatAnalysis InspectCombatCode(ZipArchive archive, CombatGraph graph, string archiveName, bool collectFingerprints, IEnumerable<ZipArchiveEntry> entries = null) {
            var hits = new List<string>();
            var stringFindings = graph == null && !collectFingerprints ? new List<string>() : null;
            var stringContext = stringFindings != null ? new List<string>() : null;
            var methods = new Dictionary<string, MethodActions>(StringComparer.Ordinal);
            var tickTargets = new HashSet<string>(StringComparer.Ordinal);
            var parsedOwners = new List<string>();
            bool methodLimit = false;
            long bytes = 0;
            int classes = 0;
            foreach (var entry in entries ?? archive.Entries) {
                string path = entry.FullName;
                if (!path.EndsWith(".class", StringComparison.Ordinal)) continue;
                if (graph != null && !graph.Reserve(entry.Length)) break;
                classes++;
                bytes += entry.Length;
                if (classes > 8000 || bytes > 64 * 1024 * 1024) {
                    hits.Add("LIMIT");
                    break;
                }
                if (entry.Length > 512 * 1024) { hits.Add("SKIP|" + path); continue; }
                try {
                    byte[] content;
                    using (var input = new BinaryReader(entry.Open())) content = input.ReadBytes((int)entry.Length + 1);
                    if (content.Length != entry.Length) throw new InvalidDataException("Class length mismatch.");
                    using (var reader = new BinaryReader(new MemoryStream(content, false))) {
                        if (Short(reader) != 0xCAFE || Short(reader) != 0xBABE) continue;
                        Skip(reader, 4);
                        int count = Short(reader);
                        var text = new string[count];
                        var tag = new byte[count];
                        var a = new int[count];
                        var b = new int[count];
                        for (int i = 1; i < count; i++) {
                            tag[i] = reader.ReadByte();
                            switch (tag[i]) {
                                case 1:
                                    int len = Short(reader);
                                    int offset = (int)reader.BaseStream.Position;
                                    if (len > content.Length - offset) throw new EndOfStreamException();
                                    text[i] = Encoding.UTF8.GetString(content, offset, len);
                                    reader.BaseStream.Position = offset + len;
                                    break;
                                case 7: case 8: case 16: case 19: case 20: a[i] = Short(reader); break;
                                case 9: case 10: case 11: case 12: case 17: case 18:
                                    a[i] = Short(reader); b[i] = Short(reader); break;
                                case 3: case 4: Skip(reader, 4); break;
                                case 5: case 6: Skip(reader, 8); i++; break;
                                case 15: Byte(reader); a[i] = Short(reader); break;
                                default: throw new InvalidDataException("Invalid constant pool tag.");
                            }
                        }
                        bool totem = false, click = false, packet = false, send = false;
                        bool target = false, use = false, block = false, slot = false;
                        bool cancel = false, connection = false, selector = false, inject = false, redirect = false, modify = false, mappedTarget = false;
                        bool mace = false, spear = false, tick = false, selectSlot = false;
                        bool forceKey = false, combatAction = false, rangeAttribute = false, changeAttribute = false;
                        foreach (string symbol in text) {
                            if (symbol == null) continue;
                            if (symbol == "net/fabricmc/fabric/api/client/event/lifecycle/v1/ClientTickEvents") tick = true;
                            if (symbol == "Lorg/spongepowered/asm/mixin/injection/Inject;") inject = true;
                            if (symbol == "Lorg/spongepowered/asm/mixin/injection/Redirect;" ||
                                symbol == "Lcom/llamalad7/mixinextras/injector/wrapoperation/WrapOperation;") redirect = true;
                            if (symbol == "Lorg/spongepowered/asm/mixin/injection/ModifyArg;" ||
                                symbol == "Lorg/spongepowered/asm/mixin/injection/ModifyArgs;") modify = true;
                            if (symbol == "Lnet/minecraft/class_2535;" || symbol == "Lnet/minecraft/network/ClientConnection;" ||
                                symbol == "Lnet/minecraft/network/Connection;" || symbol == "Lnet/minecraft/class_634;" ||
                                symbol == "Lnet/minecraft/client/network/ClientPlayNetworkHandler;") connection = true;
                            if (symbol == "send" || symbol == "sendPacket" || symbol == "method_10743" || symbol == "method_52787" ||
                                symbol.StartsWith("send(Lnet/minecraft/", StringComparison.Ordinal) ||
                                symbol.StartsWith("sendPacket(Lnet/minecraft/", StringComparison.Ordinal) ||
                                symbol.StartsWith("method_10743(Lnet/minecraft/", StringComparison.Ordinal)) selector = true;
                            if ((symbol.StartsWith("Lnet/minecraft/class_2535;", StringComparison.Ordinal) ||
                                 symbol.StartsWith("Lnet/minecraft/network/ClientConnection;", StringComparison.Ordinal) ||
                                 symbol.StartsWith("Lnet/minecraft/network/Connection;", StringComparison.Ordinal)) &&
                                (symbol.Contains(";send(") || symbol.Contains(";method_10743("))) mappedTarget = true;
                        }
                        for (int i = 1; i < count; i++) {
                            if (tag[i] == 8) {
                                string literal = text[a[i]];
                                if (literal == "mace" || literal == "minecraft:mace") mace = true;
                                if (literal == "spear" || literal == "minecraft:spear") spear = true;
                            }
                            if (tag[i] != 9 && tag[i] != 10 && tag[i] != 11) continue;
                            string owner = text[a[a[i]]] ?? "";
                            string member = text[a[b[i]]] ?? "";
                            if (tag[i] == 9) {
                                if (owner == "net/minecraft/class_1802" || owner == "net/minecraft/item/Items" || owner == "net/minecraft/world/item/Items") {
                                    if (member == "field_8288" || member == "TOTEM_OF_UNDYING") totem = true;
                                    if (member == "field_49814" || member == "MACE") mace = true;
                                    if (member.EndsWith("_SPEAR", StringComparison.Ordinal) ||
                                        member == "field_63384" || member == "field_63385" || member == "field_63386" ||
                                        member == "field_63387" || member == "field_63388" || member == "field_63389" || member == "field_63390") spear = true;
                                }
                                if ((owner == "net/minecraft/class_5134" || owner == "net/minecraft/entity/attribute/EntityAttributes" ||
                                     owner == "net/minecraft/world/entity/ai/attributes/Attributes") &&
                                    (member == "field_47759" || member == "ENTITY_INTERACTION_RANGE" || member == "PLAYER_ENTITY_INTERACTION_RANGE")) rangeAttribute = true;
                                continue;
                            }
                            if ((owner == "net/minecraft/class_1661" || owner == "net/minecraft/entity/player/PlayerInventory" ||
                                 owner == "net/minecraft/world/entity/player/Inventory") &&
                                (member == "method_61496" || member == "setSelectedSlot" || member == "setSelectedItemSlot")) selectSlot = true;
                            if ((owner == "net/minecraft/class_304" || owner == "net/minecraft/client/option/KeyBinding" ||
                                 owner == "net/minecraft/client/KeyMapping") &&
                                (member == "method_23481" || member == "setPressed" || member == "setDown")) forceKey = true;
                            if ((owner == "net/minecraft/class_1324" || owner == "net/minecraft/entity/attribute/EntityAttributeInstance" ||
                                 owner == "net/minecraft/world/entity/ai/attributes/AttributeInstance") &&
                                (member == "method_6192" || member == "setBaseValue")) changeAttribute = true;
                            if ((owner == "net/minecraft/class_636" || owner == "net/minecraft/client/network/ClientPlayerInteractionManager" ||
                                 owner == "net/minecraft/client/multiplayer/MultiPlayerGameMode") &&
                                (member == "method_2918" || member == "method_75407" || member == "method_2919" ||
                                 member == "attack" || member == "attackEntity" || member == "attackWithPiercingWeapon" ||
                                 member == "interactItem" || member == "useItem")) combatAction = true;
                            if (member == "cancel" && (owner == "org/spongepowered/asm/mixin/injection/callback/CallbackInfo" ||
                                owner == "org/spongepowered/asm/mixin/injection/callback/CallbackInfoReturnable")) cancel = true;
                            if ((owner == "net/minecraft/class_636" ||
                                owner == "net/minecraft/client/network/ClientPlayerInteractionManager" ||
                                owner == "net/minecraft/client/multiplayer/MultiPlayerGameMode") &&
                                (member == "method_2906" || member == "clickSlot" || member == "handleInventoryMouseClick")) click = true;
                            if (member == "<init>" && owner.StartsWith("net/minecraft/", StringComparison.Ordinal) && (owner == "net/minecraft/class_2813" ||
                                owner.EndsWith("/ClickSlotC2SPacket", StringComparison.Ordinal) ||
                                owner.EndsWith("/ServerboundContainerClickPacket", StringComparison.Ordinal))) packet = true;
                            if (owner.StartsWith("net/minecraft/", StringComparison.Ordinal)) {
                                if ((owner == "net/minecraft/class_2824" || owner.EndsWith("/PlayerInteractEntityC2SPacket", StringComparison.Ordinal) ||
                                    owner.EndsWith("/ServerboundInteractPacket", StringComparison.Ordinal)) &&
                                    (member == "attack" || member == "createAttackPacket" || member == "method_34206")) target = true;
                                if (member == "<init>") {
                                    if (owner == "net/minecraft/class_2886" || owner.EndsWith("/PlayerInteractItemC2SPacket", StringComparison.Ordinal) ||
                                        owner.EndsWith("/ServerboundUseItemPacket", StringComparison.Ordinal)) use = true;
                                    if (owner == "net/minecraft/class_2885" || owner == "net/minecraft/class_2846" ||
                                        owner.EndsWith("/PlayerInteractBlockC2SPacket", StringComparison.Ordinal) ||
                                        owner.EndsWith("/ServerboundUseItemOnPacket", StringComparison.Ordinal) ||
                                        owner.EndsWith("/PlayerActionC2SPacket", StringComparison.Ordinal) ||
                                        owner.EndsWith("/ServerboundPlayerActionPacket", StringComparison.Ordinal)) block = true;
                                    if (owner == "net/minecraft/class_2868" || owner.EndsWith("/UpdateSelectedSlotC2SPacket", StringComparison.Ordinal) ||
                                        owner.EndsWith("/ServerboundSetCarriedItemPacket", StringComparison.Ordinal)) slot = true;
                                }
                            }
                            if ((owner == "net/minecraft/class_2535" || owner == "net/minecraft/class_634" ||
                                owner == "net/minecraft/class_8673" ||
                                owner.StartsWith("net/minecraft/client/network/", StringComparison.Ordinal) ||
                                owner == "net/minecraft/network/Connection") &&
                                (member == "method_10743" || member == "method_52787" || member == "send" || member == "sendPacket")) send = true;
                        }
                        if (totem && (click || packet)) hits.Add("TOTEM|" + path);
                        else if (click) hits.Add("INVENTORY|" + path);
                        if (packet && send) hits.Add("PACKET|" + path);
                        if (target && send) hits.Add("ATTACK|" + path);
                        if (use && send) hits.Add("ITEMUSE|" + path);
                        if (block && send) hits.Add("BLOCKACTION|" + path);
                        if (slot && send) hits.Add("SLOTSELECT|" + path);
                        bool switches = selectSlot || click || (slot && send);
                        bool acts = forceKey || combatAction || ((target || use) && send);
                        bool changesReach = rangeAttribute && changeAttribute;
                        if ((mace || spear) && ((tick && switches && acts) || (switches && acts && changesReach))) {
                            if (mace) hits.Add("MACE|" + path);
                            if (spear) hits.Add("SPEAR|" + path);
                        }
                        if ((mappedTarget || (connection && selector)) && inject && cancel) hits.Add("PACKETCANCEL|" + path);
                        if ((mappedTarget || (connection && selector)) && redirect) hits.Add("PACKETREDIRECT|" + path);
                        if ((mappedTarget || (connection && selector)) && modify) hits.Add("PACKETARG|" + path);
                        if (methods.Count < 40000) {
                            var symbols = new ClassSymbols { Text = text, Tag = tag, A = a, B = b, FingerprintMethods = graph == null && (collectFingerprints || BehaviorReferenceRules.Length != 0) };
                            symbols.TraceHitEntity = Array.Exists(text, value => value != null &&
                                (value == "net/minecraft/class_3966" || value.EndsWith("/EntityHitResult", StringComparison.Ordinal)));
                            symbols.TraceClassDefinition = Array.IndexOf(text, "javax/crypto/Cipher") >= 0 && Array.IndexOf(text, "defineClass") >= 0;
                            symbols.TraceEmbeddedPayload = Array.IndexOf(text, "java/lang/invoke/MethodHandles$Lookup") >= 0 &&
                                Array.IndexOf(text, "defineClass") >= 0 && Array.IndexOf(text, "getResourceAsStream") >= 0;
                            ReadClassMethods(reader, symbols, path, methods, tickTargets, parsedOwners, stringFindings, stringContext);
                        }
                        else methodLimit = true;
                    }
                } catch (IOException) { hits.Add("SKIP|" + path); }
                catch (InvalidDataException) { hits.Add("SKIP|" + path); }
                catch (IndexOutOfRangeException) { hits.Add("SKIP|" + path); }
            }
            if (stringFindings != null) {
                hits.AddRange(stringFindings);
                hits.AddRange(stringContext);
            }
            if (methodLimit) hits.Add("METHODLIMIT");
            if (graph != null) graph.Merge(methods, tickTargets, parsedOwners, archiveName);
            else if (collectFingerprints) {
                foreach (var method in methods.Values) {
                    if (method.Fingerprint != null) hits.Add(method.Fingerprint + "|" + method.Path + "|" + method.Name);
                }
            } else {
                ReportMethodBehaviors(methods, tickTargets, hits);
                foreach (var reference in BehaviorReferenceRules) {
                    MethodActions first = null, second = null;
                    foreach (var method in methods.Values) {
                        if (first == null && method.Fingerprint == reference[1]) first = method;
                        if (second == null && method.Fingerprint == reference[2]) second = method;
                        if (first != null && second != null) break;
                    }
                    if (first == null || second == null || first.Key == second.Key) continue;
                    hits.Add("REBUILT|" + first.Path + "|" + reference[0] + " | " + first.Name + " + " + second.Name);
                }
            }
            return new CombatAnalysis {
                Hits = hits.ToArray(), Methods = methods, TickTargets = tickTargets, Owners = parsedOwners,
                Classes = classes, ClassBytes = bytes
            };
        }
        public sealed class ClassPathSelectors {
            private readonly string[] selectors;
            private readonly List<int> exact = new List<int>();
            private readonly Dictionary<char, List<int>> packages = new Dictionary<char, List<int>>();
            private readonly int packageCount;

            public ClassPathSelectors(string[] selectors) {
                this.selectors = selectors;
                for (int i = 0; i < selectors.Length; i++) {
                    string selector = selectors[i];
                    if (String.IsNullOrEmpty(selector)) continue;
                    if (selector.EndsWith(".class", StringComparison.Ordinal)) exact.Add(i);
                    if (!selector.EndsWith("/", StringComparison.Ordinal)) continue;
                    List<int> indices;
                    if (!packages.TryGetValue(selector[0], out indices)) packages.Add(selector[0], indices = new List<int>());
                    indices.Add(i);
                    packageCount++;
                }
            }

            public bool[] Find(ZipArchive archive) {
                var found = new bool[selectors.Length];
                foreach (int index in exact) found[index] = archive.GetEntry(selectors[index]) != null;
                int remaining = packageCount;
                foreach (var entry in archive.Entries) {
                    if (remaining == 0) break;
                    string name = entry.FullName;
                    List<int> indices;
                    if (name.Length == 0 || !packages.TryGetValue(name[0], out indices) ||
                        !name.EndsWith(".class", StringComparison.Ordinal)) continue;
                    foreach (int index in indices) {
                        if (found[index] || !name.StartsWith(selectors[index], StringComparison.Ordinal)) continue;
                        found[index] = true;
                        remaining--;
                    }
                }
                return found;
            }
        }

        public sealed class LaunchLogReader {
            private static readonly Regex ResourceSeparator = new Regex(@",\s*");

            private static readonly Regex ModId = new Regex(@"^[a-z0-9_-]{1,100}$", RegexOptions.Compiled);

            public static IEnumerable<string> ReadResourceIds(string list) {
                foreach (string id in ResourceSeparator.Split(list)) {
                    if (ModId.IsMatch(id)) yield return id;
                }
            }

            public sealed class AccountLine {
                public int Number { get; private set; }
                public string Text { get; private set; }
                internal AccountLine(int number, string text) { Number = number; Text = text; }
            }

            private readonly StreamReader reader;
            private readonly BanLogReader bans;
            public int LineNumber { get; private set; }
            public List<AccountLine> AccountLines { get; private set; }

            public LaunchLogReader(StreamReader reader, bool shareAccounts, BanLogReader bans) {
                this.reader = reader;
                this.bans = bans;
                if (shareAccounts) AccountLines = new List<AccountLine>();
            }

            private string ReadLine() {
                if (LineNumber >= 2000) return null;
                string line = reader.ReadLine();
                if (line == null) return null;
                LineNumber++;
                if (bans != null) bans.Observe(line, LineNumber);
                if (AccountLines != null) {
                    // Forge launch arguments can contain credentials. Leave those logs to the account reader.
                    if (line.Contains("/MODLAUNCHER]: Launching target ")) AccountLines = null;
                    else if (line.Contains("]: Setting user: ")) {
                        if (line.Length > 512 || AccountLines.Count >= 64) AccountLines = null;
                        else AccountLines.Add(new AccountLine(LineNumber, line));
                    }
                }
                return line;
            }

            public string ReadModLine(bool listing, bool listingsEnabled, bool origins, bool agentWarnings) {
                string line;
                while ((line = ReadLine()) != null) {
                    if ((listingsEnabled && (listing || line.Contains("Reloading ResourceManager: ") || line.Contains(" mods:"))) ||
                        (origins && line.Contains("Found valid mod file ")) ||
                        (agentWarnings && line.Length <= 4096 && line.Contains("agent has been loaded dynamically"))) return line;
                }
                return null;
            }

        }

        public sealed class BanLogReader {
            private static readonly Regex Header = new Regex(@"^\[(?<stamp>(?:(?:\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?\d{2}:\d{2}:\d{2})(?:[.,]\d{1,6})?\] \[(?<logger>[^\]\r\n]{1,120})\](?::| \[[^\]\r\n]{1,120}\]:)\s*(?<body>.*)$", RegexOptions.Compiled);
            private static readonly Regex Connection = new Regex(@"^(?:Connecting to|Joining server)\s+(?<host>\[[0-9a-f:.]+\]|[a-z0-9_.:-]{1,255})(?:,\s*(?<port>\d{1,5}))?\s*$", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex Disconnect = new Regex(@"^(?:(?:Client disconnected with reason|Disconnected from (?:the )?server|Connection (?:lost|closed)|Disconnect reason|(?:could not|couldn't|failed to|can't|cannot) connect to (?:the )?server|Kicked from (?:the )?server)(?:\s*:\s*|$)|(?:disconnect|login disconnect)(?: packet)? (?:received|reason)(?:\s*:\s*|$))", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex SystemChat = new Regex(@"^\[System\] \[CHAT\] (?:\[\d{2}:\d{2}:\d{2}\] )?(?<notice>.+)$", RegexOptions.Compiled);
            private static readonly Regex SystemBanNotice = new Regex(@"^You (?:have been|are) (?:permanently |temporarily )?(?:banned|blacklisted) (?:for|from)\b", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex Ban = new Regex(@"(?:\b(?:multiplayer\.disconnect\.(?:banned_ip|banned|ip_banned)(?:\.[a-z_]+)?|disconnect\.banned)\b|\b(?:you(?:'ve| have| are| were|'re)? (?:been )?(?:(?:temporarily|permanently) )?(?:banned|blacklisted)|your (?:account|ip(?: address)?) (?:has been|is|was) (?:(?:temporarily|permanently) )?(?:banned|blacklisted)|(?:ip|account) ban(?:ned)?|banned (?:from|by|for|until)|ban(?:ned)? reason\s*:|(?:permanent|temporary) ban)\b|^\s*(?:banned|blacklisted)\s*[.!:]?\s*$|\b(?:gesperrt|gebannt|expulsado permanentemente|banni|baneado|забанен|заблокирован)\b|封禁|バンされ)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex Secret = new Regex(@"(?i)(?:--?(?:access[-_]?token|password|session[-_]?id|token)\b|\b(?:access[-_ ]?token|password|authorization|bearer|session[-_ ]?id|ban[-_ ]?id)\s*[:=])\s*[^,;|\r\n]+|https?://[^\s]+", RegexOptions.Compiled);
            private static readonly Regex FormatCode = new Regex(@"§[0-9a-fk-orx]", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex Followup = new Regex(@"^\s*(?:(?:reason|duration|expires?|time remaining|ban id)\s*:|your ban will be removed on\b)", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex NotBanned = new Regex(@"\b(?:not|no longer|never) (?:been )?(?:banned|blacklisted)\b", RegexOptions.IgnoreCase | RegexOptions.Compiled);
            private static readonly Regex AccountName = new Regex(@"^Setting user: (?<ign>[A-Za-z0-9_]{1,16})[ \t]*$", RegexOptions.Compiled);
            private static readonly Regex LaunchStart = new Regex(@"^(?:Loading Minecraft [^ ]+ with (?:Fabric|Quilt) Loader\b|ModLauncher running:|Launching target '(?:forgeclient|neoforgeclient|fmlclient)' with arguments \[)", RegexOptions.Compiled);
            public sealed class AccountEvidence {
                public string Ign { get; private set; }
                public int Line { get; private set; }
                internal AccountEvidence(string ign, int line) { Ign = ign; Line = line; }
            }
            public sealed class Record {
                public int Line { get; internal set; }
                public string Host { get; internal set; }
                public string Time { get; internal set; }
                public string Text { get; internal set; }
                public string Message { get; internal set; }
                public bool ChatNotice { get; internal set; }
                public AccountEvidence Account { get; internal set; }
            }
            public readonly List<Record> Records = new List<Record>();
            public long Used { get; private set; }
            public bool Limited { get; private set; }
            public bool RecordsLimited { get; private set; }
            private readonly long limit;
            private string host, pendingHost, pendingTime;
            private int pendingUntil, connectedLine;
            private Record continuation;
            private AccountEvidence sessionAccount, pendingAccount;
            private int lastContinuation;

            private readonly Func<string,string> decodeComponent;
            public BanLogReader(long limit, Func<string,string> decodeComponent) {
                this.limit = limit;
                this.decodeComponent = decodeComponent;
            }

            private static bool IsComponent(string value) {
                return value.Length > 0 && (value[0] == '{' || value[0] == '[' || value[0] == '"');
            }

            private static string Clean(string text) {
                text = Secret.Replace(FormatCode.Replace(text, ""), "[redacted]");
                var safe = new StringBuilder();
                foreach (char c in text) {
                    if (safe.Length >= 480) break;
                    if (!Char.IsControl(c) && Char.GetUnicodeCategory(c) != System.Globalization.UnicodeCategory.Format) safe.Append(c);
                }
                return safe.ToString().Trim();
            }

            public void Observe(string line, int number) {
                if (Limited) return;
                Used += 2L * (line.Length + 1);
                if (Used >= limit) { Limited = true; return; }
                Parse(line, number);
            }

            private void Parse(string line, int number) {
                if (line.Length > 4096) return;
                if (!line.StartsWith("[", StringComparison.Ordinal) || (number <= pendingUntil && line.StartsWith("[{", StringComparison.Ordinal))) {
                    if (number <= pendingUntil) ReadFollowup(FormatCode.Replace(line, ""), number);
                    return;
                }
                if (number > pendingUntil && line.IndexOf("[System] [CHAT]", StringComparison.Ordinal) < 0 &&
                    line.IndexOf("connect", StringComparison.OrdinalIgnoreCase) < 0 &&
                    line.IndexOf("server", StringComparison.OrdinalIgnoreCase) < 0 &&
                    line.IndexOf("Setting user", StringComparison.Ordinal) < 0 &&
                    line.IndexOf("Loading Minecraft ", StringComparison.Ordinal) < 0 &&
                    line.IndexOf("ModLauncher running:", StringComparison.Ordinal) < 0 &&
                    line.IndexOf("Launching target ", StringComparison.Ordinal) < 0) return;
                Match header = Header.Match(line);
                if (!header.Success) return;
                string logger = header.Groups["logger"].Value;
                string body = FormatCode.Replace(header.Groups["body"].Value, "");
                Match systemChat = SystemChat.Match(body);
                if (systemChat.Success) {
                    string notice = systemChat.Groups["notice"].Value;
                    if (host != null && number - connectedLine <= 30 && SystemBanNotice.IsMatch(notice) &&
                        notice.IndexOf("appeal", StringComparison.OrdinalIgnoreCase) >= 0) {
                        Add(number, host, header.Groups["stamp"].Value, notice, line, true, sessionAccount);
                        continuation = null;
                    }
                    return;
                }
                if (logger.StartsWith("Server thread/", StringComparison.OrdinalIgnoreCase) ||
                    body.StartsWith("[CHAT]", StringComparison.OrdinalIgnoreCase) ||
                    body.StartsWith("[System]", StringComparison.OrdinalIgnoreCase)) return;
                Match connecting = Connection.Match(body);
                if (connecting.Success) {
                    host = connecting.Groups["host"].Value;
                    if (connecting.Groups["port"].Success) host += ":" + connecting.Groups["port"].Value;
                    connectedLine = number;
                    pendingUntil = 0;
                    continuation = null;
                    return;
                }
                if (body.StartsWith("Connecting to ", StringComparison.OrdinalIgnoreCase) ||
                    body.StartsWith("Joining server ", StringComparison.OrdinalIgnoreCase)) {
                    host = null;
                    pendingUntil = 0;
                    continuation = null;
                    return;
                }
                if ((logger == "main/INFO" || logger == "Render thread/INFO" || logger == "Client thread/INFO") &&
                    (body.StartsWith("Setting user:", StringComparison.Ordinal) || LaunchStart.IsMatch(body))) {
                    Match identity = AccountName.Match(body);
                    sessionAccount = identity.Success ? new AccountEvidence(identity.Groups["ign"].Value, number) : null;
                    host = null;
                    pendingUntil = 0;
                    continuation = null;
                    return;
                }
                if (body.StartsWith("Starting integrated minecraft server", StringComparison.OrdinalIgnoreCase)) {
                    host = null;
                    pendingUntil = 0;
                    continuation = null;
                    return;
                }
                Match disconnect = Disconnect.Match(body);
                if (!disconnect.Success) {
                    if (number <= pendingUntil && Followup.IsMatch(body)) ReadFollowup(body, number);
                    return;
                }
                pendingHost = host;
                pendingAccount = sessionAccount;
                host = null;
                pendingUntil = number + 10;
                pendingTime = header.Groups["stamp"].Value;
                continuation = null;
                string reason = body.Substring(disconnect.Length).Trim();
                bool structured = IsComponent(reason);
                if (structured) reason = FormatCode.Replace(decodeComponent(reason) ?? "", "");
                if (Ban.IsMatch(reason) && !NotBanned.IsMatch(reason))
                    Add(number, pendingHost, pendingTime, reason, structured ? reason : line, false, pendingAccount);
                else if (reason.Length != 0 || structured) pendingUntil = 0;
            }

            private void ReadFollowup(string line, int number) {
                if (number > pendingUntil) return;
                if (IsComponent(line.TrimStart())) line = FormatCode.Replace(decodeComponent(line.TrimStart()) ?? "", "");
                if (continuation != null && number == lastContinuation + 1) {
                    if (line.Trim().Length == 0) lastContinuation = number;
                    else if (Followup.IsMatch(line)) {
                        continuation.Text = Clean(continuation.Text + " | " + line.Trim());
                        lastContinuation = number;
                    }
                } else if (continuation == null && Ban.IsMatch(line) && !NotBanned.IsMatch(line)) {
                    Add(number, pendingHost, pendingTime, line, line, false, pendingAccount);
                }
            }

            private void Add(int line, string endpoint, string time, string reason, string message, bool chatNotice, AccountEvidence account) {
                if (Records.Count == 128) {
                    RecordsLimited = true;
                    Records.RemoveAt(0);
                }
                continuation = new Record { Line = line, Host = endpoint, Time = time, Text = Clean(reason), Message = Clean(message), ChatNotice = chatNotice, Account = account };
                lastContinuation = line;
                Records.Add(continuation);
            }

            public void ReadRemaining(StreamReader reader, int line) {
                if (Limited) return;
                var buffer = new char[8192];
                var text = new StringBuilder();
                bool longLine = false;
                while (!Limited) {
                    int request = (int)Math.Min(buffer.Length, Math.Max(1L, (limit - Used) / 2));
                    int count = reader.Read(buffer, 0, request);
                    if (count == 0) break;
                    Used += 2L * count;
                    int offset = 0;
                    while (offset < count) {
                        int newline = Array.IndexOf(buffer, '\n', offset, count - offset);
                        int length = (newline < 0 ? count : newline) - offset;
                        if (!longLine && text.Length + length <= 4096) text.Append(buffer, offset, length);
                        else longLine = true;
                        if (newline < 0) break;
                        line++;
                        if (!longLine && (line <= pendingUntil || MightBeEvent(text))) Parse(text.ToString().TrimEnd('\r'), line);
                        text.Clear();
                        longLine = false;
                        offset = newline + 1;
                    }
                    if (Used >= limit - 1) Limited = reader.Peek() >= 0;
                    if (Used >= limit - 1) break;
                }
                if (!Limited && !longLine && text.Length != 0) Parse(text.ToString().TrimEnd('\r'), line + 1);
            }

            private static bool MightBeEvent(StringBuilder line) {
                if (line.Length < 15 || line[0] != '[') return false;
                for (int i = 10; i + 2 < line.Length && i < 280; i++) {
                    if (line[i] != ']' || line[i + 1] != ':') continue;
                    int body = i + 2;
                    while (body < line.Length && (line[body] == ' ' || line[body] == '\t')) body++;
                    if (body == line.Length) return false;
                    switch (Char.ToLowerInvariant(line[body])) {
                        case 'c': case 'd': case 'f': case 'j': case 'k': case 'l': case 'm': case 's': case '[': return true;
                        default: return false;
                    }
                }
                return false;
            }
        }

        public static int FindModuleFamilies(ZipArchive archive) {
            int found = 0;
            foreach (var entry in archive.Entries) {
                string path = entry.FullName;
                if (!path.EndsWith(".class", StringComparison.Ordinal)) continue;
                string name = path.Substring(path.LastIndexOf('/') + 1).ToLowerInvariant();
                if (name.StartsWith("module", StringComparison.Ordinal)) name = name.Substring(6);
                if (name == "killaura.class" || name == "triggerbot.class" || name == "aimassist.class" || name == "velocitycontrol.class") found |= 1;
                if (name == "cheststealer.class" || name == "inventorycleaner.class" || name == "autoarmor.class" || name == "autototem.class") found |= 2;
                if (name == "nofall.class" || name == "noslow.class" || name == "scaffold.class") found |= 4;
                if (name == "entityesp.class" || name == "playeresp.class" || name == "storageesp.class") found |= 8;
                if (found == 15) break;
            }
            return found;
        }
    }
}
'@
        if ($PSVersionTable.PSEdition -eq 'Desktop') {
            Add-Type -ReferencedAssemblies ([IO.Compression.ZipArchive].Assembly.Location) -TypeDefinition $archiveIndicatorSource
        } else {
            Add-Type -TypeDefinition $archiveIndicatorSource
        }
    }
    $catalog = @(
        @{ Name = 'Meteor Client'; Id = 'meteor-client'; Entry = 'meteordevelopment.meteorclient.MeteorClient'; Package = 'meteordevelopment/meteorclient/' }
        @{ Name = 'Wurst'; Id = 'wurst'; Entry = 'net.wurstclient.WurstInitializer'; Package = 'net/wurstclient/' }
        @{ Name = 'LiquidBounce'; Id = 'liquidbounce'; Entry = 'net.ccbluex.liquidbounce.LiquidBounceKt::initInRunningGame'; Package = 'net/ccbluex/liquidbounce/' }
        @{ Name = 'BleachHack'; Id = 'bleachhack'; Entry = 'org.bleachhack.BleachHack'; Package = 'org/bleachhack/' }
        @{ Name = 'ThunderHack Recode'; Id = 'thunderhack'; Entry = 'thunder.hack.ThunderHack'; Package = 'thunder/hack/' }
        @{ Name = 'Lambda'; Id = 'lambda'; Entry = 'com.lambda.Lambda'; Package = 'com/lambda/' }
        @{ Name = 'Ares'; Id = 'ares'; Package = 'dev/tigr/ares/' }
        @{ Name = 'Wurst+3'; Id = 'wurstplusthree'; Package = 'me/travis/wurstplusthree/' }
        @{ Name = 'SalHack'; Id = 'salhack'; Package = 'me/ionar/salhack/' }
        @{ Name = 'Phobot'; Id = 'phobot'; Package = 'me/earth/phobot/' }
        @{ Name = 'FDPClient'; Id = 'fdpclient'; Class = 'net/ccbluex/liquidbounce/FDPClient.class' }
        @{ Name = 'SpearCore'; Id = 'spearcore'; Entry = 'thetruetrident.spearcore.SpearcoreClient'; Package = 'thetruetrident/spearcore/' }
        @{ Name = 'MaceCore'; Id = 'mace-utils'; Entry = 'thetruetrident.macecore.MacecoreClient'; Package = 'thetruetrident/macecore/' }
        @{ Name = 'ClickCrystals'; Id = 'clickcrystals'; Entry = 'io.github.itzispyder.clickcrystals.client.ClickCrystalsClient'; Package = 'io/github/itzispyder/clickcrystals/' }
        @{ Name = 'RavenBS Fabric'; Id = 'ravenbs-fabric'; Entry = 'xyz.ravenbs.client.RavenBSFabricClient'; Package = 'xyz/ravenbs/' }
        @{ Name = 'Trident CrystalCore'; Id = 'crystalcore'; Entry = 'thetruetrident.crystalcore.coreMainClient'; Package = 'thetruetrident/crystalcore/' }
        @{ Name = 'Trident CartCore'; Id = 'cartcore'; Entry = 'thetruetrident.cartcore.CartcoreClient'; Package = 'thetruetrident/cartcore/' }
        @{ Name = 'Trident BridgeCore'; Id = 'bridgecore'; Entry = 'thetruetrident.bridgecore.BridgecoreClient'; Package = 'thetruetrident/bridgecore/' }
        @{ Name = 'Trident TotemCore'; Id = ''; Entry = 'thetruetrident.totemcore.coreMainClient'; Package = 'thetruetrident/totemcore/' }
        @{ Name = 'Aoba Client'; Id = 'aoba'; Entry = 'net.aoba.Aoba'; Package = 'net/aoba/' }
        @{ Name = 'Jex Client'; Id = 'jex'; Entry = 'me.dustin.jex.load.JexLoad'; Package = 'me/dustin/jex/' }
        @{ Name = 'Trouser Streak'; Id = 'streak-addon'; Entry = 'pwn.noobs.trouserstreak.Trouser'; Package = 'pwn/noobs/trouserstreak/' }
        @{ Name = 'Meteor Rejects'; Id = 'meteor-rejects'; Entry = 'anticope.rejects.MeteorRejectsAddon'; Package = 'anticope/rejects/' }
        @{ Name = 'BlackOut (Meteor add-on)'; Id = ''; Entry = 'kassuk.addon.blackout.BlackOut'; Package = 'kassuk/addon/blackout/' }
        @{ Name = '3arthh4ck'; Id = 'earthhack'; Package = 'me/earth/earthhack/' }
        @{ Name = 'ForgeHax'; Id = 'forgehax'; Package = 'dev/fiki/forgehax/' }
        @{ Name = 'KAMI Blue'; Id = 'kamiblue'; Entry = 'org.kamiblue.client.KamiMod'; Package = 'org/kamiblue/client/'; Class = 'org/kamiblue/client/KamiMod.class' }
        @{ Name = 'GameSense'; Id = 'gamesense'; Package = 'com/gamesense/client/' }
        @{ Name = 'Seppuku'; Id = 'seppukumod'; Package = 'me/rigamortis/seppuku/' }
        @{ Name = 'Raven XD'; Id = 'ravenxd' }
        @{ Name = 'TrollHack'; Id = 'trollhack'; Entry = 'dev.luna5ama.TrollHackInit'; Package = 'dev/luna5ama/trollhack/' }
        @{ Name = 'CrossSine'; Id = 'crosssine'; Class = 'net/ccbluex/liquidbounce/CrossSine.class' }
        @{ Name = 'Wurst+2'; Id = 'wurstplus'; Package = 'me/travis/wurstplus/' }
        @{ Name = 'OyVey'; Id = 'oyvey'; Entry = 'me.alpha432.oyvey.OyVey'; Class = 'me/alpha432/oyvey/OyVey.class' }
        @{ Name = 'Phobos'; Id = ''; Class = 'me/earth/phobos/Phobos.class' }
        @{ Name = 'Inertia Client'; Id = 'inertia'; Package = 'inertia/' }
        @{ Name = 'Konas Client'; Id = ''; Class = 'me/darki/konas/KonasMod.class' }
        @{ Name = 'Shoreline Client'; Id = 'shoreline'; Entry = 'net.shoreline.client.ShorelineMod'; Class = 'net/shoreline/client/ShorelineMod.class' }
        @{ Name = 'Impact'; Id = ''; Package = 'net/impactclient/' }
        @{ Name = 'Impact Java installer'; Id = ''; Class = 'io/github/ImpactDevelopment/installer/Installer.class' }
        @{ Name = 'Combatant Client'; Id = 'combatant'; Entry = 'combatant.client.Combatant'; Class = 'combatant/client/Combatant.class' }
        @{ Name = 'MeteorBounce'; Id = ''; Entry = 'net.ccbluex.liquidbounce.frankenstein.FrankensteinEntrypoint'; Class = 'net/ccbluex/liquidbounce/frankenstein/FrankensteinEntrypoint.class' }
        @{ Name = 'Vector Addon'; Id = 'vector-addon'; Entry = 'cally72jhb.addon.VectorAddon'; Class = 'cally72jhb/addon/VectorAddon.class' }
        @{ Name = 'MatHax'; Id = 'mathax'; Entry = 'mathax.client.MatHax'; Package = 'mathax/client/' }
        @{ Name = 'MatHax Legacy'; Id = 'mathaxlegacy'; Entry = 'mathax.legacy.client.MatHaxLegacy'; Package = 'mathax/legacy/client/' }
    )
    $classSelectors = [string[]]@(
        $catalog | ForEach-Object { if ($_.Class) { $_.Class } else { [string]$_.Package } }
        'dev/lvstrng/argon/'
        'com/github/kwhat/jnativehook/'
        'org/jnativehook/'
        'imgui/'
    )
    if ($InspectNativeFile) {
        $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InspectNativeFile)
        $native = Get-NativeStringReview $path 16MB -RequireHash:([bool]($NativeStringsJson -or $NativeFlossTool -or $previousFinding)) -RecheckHash:([bool]$previousFinding)
        $report = @(
            $title
            'Native file review'
            '------------------'
            "Path: $path"
            Format-FindingRecheck $previousFinding $path $native.Hash
            "Status: $($native.Status)"
            Format-NativeStringReview $path $native
            if ($NativeStringsJson) { Get-ImportedNativeStrings $NativeStringsJson $native.Hash }
            if ($NativeFlossTool) { Invoke-NativeFloss $path $native.Hash }
            if ($native.Limited) { 'Native string inspection reached a format or result limit.' }
            if ($native.Status -eq 'Inspected' -and -not ($native.Hits.Count -or $native.InputImports.Count)) { 'No matching indicators in the inspected PE sections.' }
            'Static file inspection. Minecraft execution and injection were not inspected.'
        )
        Save-ScanReport "$productName - Native file inspection" $report @("Native file $($native.Status)")
        return
    }

    $classPathIndex = [RainCheck.ArchiveIndicators+ClassPathSelectors]::new($classSelectors)
    $crossSineIndex = [Array]::IndexOf($classSelectors, 'net/ccbluex/liquidbounce/CrossSine.class')
    $meteorBounceIndex = [Array]::IndexOf($classSelectors, 'net/ccbluex/liquidbounce/frankenstein/FrankensteinEntrypoint.class')
    $argonIndex = [Array]::IndexOf($classSelectors, 'dev/lvstrng/argon/')
    $inputLibraryIndices = @('com/github/kwhat/jnativehook/','org/jnativehook/','imgui/' | ForEach-Object {
        [Array]::IndexOf($classSelectors, $_)
    })
    $compiledReferences = @{
        '6de1cd1b47595288812e91853bda0008aaa9bf11b62dda8708247779b4f74790' = @{ Name = 'ThunderHack 1.6 for 1.20.6'; Classes = 1006 }
        '61fb5a0ad970104a00f7d0910f7d608d11880b682e272688f0fdde16fc3df89b' = @{ Name = 'BleachHack 1.2.5 for 1.17.1'; Classes = 400 }
        '642802c3d2d0e7c6d1cd3a6996e72a1e25006261db85bfb29ea1b736953b920c' = @{ Name = 'BleachHack 1.2.5 for 1.18.1'; Classes = 399 }
        'CE76C5230C2F600DD6375D117AABD39ABD13F677DD1F2F335D8B9B36B3D11EB9' = @{ Name = 'Inertia 3.1.3 for 1.12.2'; Classes = 1892 }
        '9675F09753F0A047C794234100E52A3458FDECFBA4DA5BA0143D85916E8F8553' = @{ Name = 'Inertia 3.1.3 for 1.14.4'; Classes = 1187 }
        'A62BAEFBDF57B9395440FD7468C727C4B3BD91EE7946F0CB699794B4F3092E7B' = @{ Name = 'Inertia 3.1.3 for 1.16.5'; Classes = 1416 }
        'F3E75B855AB9AF6E592BE0AE945BB2B954C84F13F94ECA909B4643FB1C1D543F' = @{ Name = 'Konas (archived build)'; Classes = 3438 }
        'A32CF56072EF9A75C97F508832A087C03D64E5CA93374C431F06FE5058629ED4' = @{ Name = 'Rise 5.100r1 (archived build)'; Classes = 3271 }
        'CBE324641F78A55FD293E903F8AD7E60B5075189181BD9A0067ECBAA77A6DC48' = @{ Name = 'Aristois free v546'; Classes = 161 }
        '8541637EE9D8F0464D0B648360C7934B9362FC47ECDC74C4BAAAE685474CFC6D' = @{ Name = 'Dqrkis official build (2026-12-06)'; Classes = 2139 }
        '1fc627cbc176f84544b9c5770181770b2d73a792ffa4779f74ea9a31b217c2b1' = @{ Name = 'Raven XD 3.2'; Classes = 945 }
        '59b6fcb7b7efd580d1c8ba33e1ba9e91017a0a89469c865c395249e5e3e2cae8' = @{ Name = 'Raven XD 3.1'; Classes = 879 }
        '4a88be05d3ab3d4d9860c9b77d2742f7e5f6a60d1f515cef3c9c23951c88b24f' = @{ Name = 'TrollHack 1.3.1'; Classes = 64 }
        '5fb03154d606be00d695dfce0469c5ddb59edb092fa206ce05d8ba6d2747c75d' = @{ Name = 'CrossSine B47'; Classes = 7938 }
    }
    $compiledClassCounts = [Collections.Generic.HashSet[int]]::new([int[]]@($compiledReferences.Values.Classes))
    $maxFingerprintClasses = ($compiledClassCounts | Measure-Object -Maximum).Maximum
    $selectedClassReferences = @(
        @{
            Paths = [string[]]@('dev/rawrl/flow/Flow.class', 'dev/rawrl/flow/module/combat/KillAura.class', 'dev/rawrl/flow/module/combat/AutoClicker.class')
            Matches = @{
                'CED73772C5EE9F9CCE0B3BDBE140072171F62720F5318E43006630A72A6C9123' = 'Flow 1.1 (archived build)'
            }
        }
        @{
            Paths = [string[]]@('cally72jhb/addon/VectorAddon.class', 'cally72jhb/addon/modules/combat/PacketHoleFill.class', 'cally72jhb/addon/modules/combat/SurroundPlus.class')
            Matches = @{
                '17b9cf84a614ede607ed647458ec9d59b38b8ebd6f2bffc983e8016f115703de' = 'Vector Addon 0.4.0'
                '93e0482a3dbd28011b1c39bb32e82e9a93bc505c4e66c72d12d47c3995bdcc35' = 'Vector Addon 0.3.9'
            }
        }
        @{
            Paths = [string[]]@('keystrokesmod/client/main/Raven.class', 'keystrokesmod/client/clickgui/raven/ClickGui.class', 'keystrokesmod/client/module/modules/combat/aura/KillAura.class')
            Matches = @{
                '8b5966225a6de5202ce9119caa440ba21dd066be7eadbb542da8172f08517fe8' = 'Raven B++ 1.0.2'
                'ef77a4fb3fa21532e562906fe39667deea8306f004ad579e3653640d7301d16c' = 'Raven B++ 1.0.0'
            }
        }
        @{
            Paths = [string[]]@('net/wurstclient/WurstClient.class', 'net/wurstclient/hacks/KillauraHack.class', 'net/wurstclient/hacks/AutoTotemHack.class')
            Matches = @{
                '8758d2ff262e34b31899022f012e46157d167ca0a1e914fcb62f937ab79abfaf' = 'Wurst 7.57 for 26.3'
                '7d9acec70ad66f36834154ead7dad615680621e842d62d573f6fae066a0299e5' = 'Wurst 7.57 for 1.21.11'
            }
        }
        @{
            Paths = [string[]]@('meteordevelopment/meteorclient/MeteorClient.class', 'meteordevelopment/meteorclient/systems/modules/combat/KillAura.class', 'meteordevelopment/meteorclient/systems/modules/combat/AutoTotem.class')
            Matches = @{
                'a3caaca396fbe0ec094ce202f5dc05ab52d79c07ffa1fbaf83cf4489ec6cb07e' = 'Meteor Client 26.3-46'
            }
        }
        @{
            Paths = [string[]]@('org/bleachhack/module/mods/Killaura.class', 'org/bleachhack/module/mods/AutoTotem.class', 'org/bleachhack/module/mods/CrystalAura.class')
            Matches = @{
                '7d792e271add1f1812a6030b7214f0cca0061351b8f491b6b2276ce606c1d39c' = 'BleachHack 1.2.6 for 1.19.4'
                'e0d577676105d3466e67302d0677507e4f42cc0fd06f73552c99620b89e2e71d' = 'BleachHack 1.2.6 for 1.18.2'
            }
        }
        @{
            Paths = [string[]]@('thunder/hack/ThunderHack.class', 'thunder/hack/modules/combat/Aura.class', 'thunder/hack/modules/combat/AutoTotem.class')
            Matches = @{
                '67a047e957a2aa1f4e4dc8006d8672d5d3c1f52eb25933390b9678057325ab1b' = 'ThunderHack 1.6 for 1.20.6'
            }
        }
        @{
            Paths = [string[]]@('thunder/hack/gui/clickui/ClickGUI.class', 'thunder/hack/features/modules/combat/Aura.class', 'thunder/hack/features/modules/combat/TNTAura.class')
            Matches = @{
                '967cb04defbad8703281062ab516bec504ae4bdec68c0f7bd82eac46d51a01c9' = 'ThunderHack 1.7 for 1.21'
            }
        }
        @{
            Paths = [string[]]@('net/impactclient/0.class', 'net/impactclient/4.class', 'net/impactclient/8.class')
            Matches = @{
                '461dcc49fe0d82fb56d2fa8e7717528c4981f7037e502c3269959248803cd9ea' = 'Impact 4.9.1 for 1.16.5'
                '6a2a64b2e451f4a42edf12b64b35c01a0daa25b57297c3243713a9edc3e922a6' = 'Impact 4.9.1 for 1.15.2'
                '6130246f0da2e89586f88145470b32216e18ac0a912f40f56730b944a167921d' = 'Impact 4.9.1 for 1.14.4'
            }
        }
        @{
            Paths = [string[]]@('io/github/ImpactDevelopment/installer/Installer.class', 'io/github/ImpactDevelopment/installer/setting/InstallationConfig.class', 'io/github/ImpactDevelopment/installer/utils/GPG.class')
            Matches = @{
                'c0f629d0b2ec034ac28ea3bfc8e75e469aeb362ee5d43079bf7cb948db0537a3' = 'Impact Java installer 0.9.5'
            }
        }
    )
    function Get-MatchingClassSet($Archive) {
        foreach ($reference in $selectedClassReferences) {
            $digest = [RainCheck.ArchiveIndicators]::SelectedClassDigest($Archive, $reference.Paths)
            if ($digest -and $reference.Matches.ContainsKey($digest)) {
                [pscustomobject]@{ Name = $reference.Matches[$digest]; Digest = $digest; Paths = $reference.Paths }
            }
        }
    }
    $standaloneHashCount = @($signatures.Values | Where-Object Kind -eq 'Standalone').Count
    $signatureSizes = [Collections.Generic.HashSet[long]]::new([long[]]@($signatures.Values | Where-Object Bytes | ForEach-Object Bytes))
    $hasUnsizedJarHash = @($signatures.Values | Where-Object { $_.Kind -eq 'Jar' -and -not $_.Bytes }).Count -gt 0
    $hasUnsizedStandalone = @($signatures.Values | Where-Object { $_.Kind -eq 'Standalone' -and -not $_.Bytes }).Count -gt 0
    if ($driveClientLimit) { $issues.Add('Known-client drive discovery reached the 4,096-file limit.') }
    $files = @{}
    $discoveredNativePaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $discoveredExePaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $found = [Collections.Generic.List[string]]::new()
    $identifiers = [Collections.Generic.List[string]]::new()
    $review = [Collections.Generic.List[string]]::new()
    $codeReview = [Collections.Generic.List[string]]::new()
    $stringConstructionNotes = [Collections.Generic.List[string]]::new()
    $decompileTargets = [Collections.Generic.List[object]]::new()
    $loaded = [Collections.Generic.List[string]]::new()
    $verifiedLibraries = [Collections.Generic.List[string]]::new()
    $verifiedVanilla = [Collections.Generic.List[string]]::new()
    $verifiedPublisherFiles = [Collections.Generic.List[string]]::new()
    # SHA-256 of published archives whose Modrinth SHA-512 was independently checked.
    $publisherReleases = @{
        '0FAEEF984050724DAC008E6A84A00C71E83F41419C9F151D1325E2804A99E91D' = @{ Bytes = 2252467; Name = 'Analog 1.2.2+1.21'; Version = 'GjJv8AUc' }
        'AB17D5C7D8D8C93CC713437ED426F0FF0D6F802A48FFF0C579A9BD3AAA833EFD' = @{ Bytes = 600921; Name = 'Architectury API 13.0.11 Fabric'; Version = 'Pzc2FP5K' }
        '7208BFAD1123D8B2DA0A843E9054731A731C94ECFF5711F30AFACE1E887031BE' = @{ Bytes = 1811687; Name = 'Carpet TIS Addition 1.79.1'; Version = 'm7J0NBUy' }
        'A971659253C173DAEF06FEA77E25261551F7124AA6D907CFF9099382E9C16077' = @{ Bytes = 2385171; Name = 'Fabric API 0.115.0+1.21.1'; Version = '9YVrKY0Z' }
        'B791DE6F6DCE9C58D4EA2AF6C713BBCC6DC64D0A5995A8BAD6F225EE58CF17D2' = @{ Bytes = 2426356; Name = 'Fabric API 0.116.11+1.21.1'; Version = 'IpaMcBLh' }
        '79AC44B40780ACBD884B34C50BE1E39AF682847E5F5CB3B1FDDEEAA768DCE800' = @{ Bytes = 2452735; Name = 'Fabric API 0.116.17+1.21.1'; Version = 'Mys3P7lK' }
        '86C453A86139662E775697D03B0CA7867F547374868C0CB3E3DC06F98DBFEEF5' = @{ Bytes = 2412693; Name = 'Fabric API 0.141.3+1.21.11'; Version = 'i5tSkVBH' }
        'E2610DBDE8B377C36015FF484E058E635CAE0EC5FEA5707F206CA5B562CBE16A' = @{ Bytes = 2408600; Name = 'Fabric API 0.146.0+26.1.2'; Version = 'Jj2SOUMp' }
        'EC104717B9004702706ADF3E3EDEDDF15288C2E4C3191045D9B38D8D3BB69297' = @{ Bytes = 211524256; Name = 'Flashback 0.39.5 for 1.21.11'; Version = 'AGkqd25Y' }
        '044969FC3A6055386DC7F572C105496ADB1FE16E541655C11E13DB37BF0E15A2' = @{ Bytes = 210810969; Name = 'Flashback 0.39.8 for 1.21'; Version = 'd1dppNas' }
        '93789892F45D03BEC95894AB644F9F909868E84F1A0755A61BDF22AE378629F5' = @{ Bytes = 1282450; Name = 'LibJF 3.17.5'; Version = 'WRFFw4eh' }
        '81B66009D4E0868E9E3E2E1593E0942BA0C651DDD8300586AE1FFBD227B6BA24' = @{ Bytes = 1642590; Name = 'Litematica 0.19.61 for 1.21'; Version = 'o7i8oi1Z' }
        '40DB5838E88F9EADE5F5117D0D103F3023DBAE56811332BFA522F4A55C4DFE87' = @{ Bytes = 1958708; Name = 'Litematica 0.26.13 for 1.21.11'; Version = 'q9KTHqNV' }
        'FED24701279ED7D55EA9E1BCE9D4528E3F679EF9883C1AB7FB7A8C6A3FCD2915' = @{ Bytes = 1411200; Name = 'MaLiLib 0.21.10 for 1.21'; Version = 'C99LEy6r' }
        '020948BC4922FF0724457AA8910E864FFE8064FEBBC0B72BB0A6D12F852D618E' = @{ Bytes = 2149012; Name = 'MaLiLib 0.27.18 for 1.21.11'; Version = 'F023wiL7' }
    }
    $publisherSizes = [Collections.Generic.HashSet[long]]::new([long[]]@($publisherReleases.Values | ForEach-Object Bytes))
    $fabricReferences = @{}
    $macroEvidence = [Collections.Generic.List[object]]::new()
    function Add-MacroEvidence($File, [string]$Details) {
        $macroEvidence.Add([pscustomobject]@{ Path=$File.FullName; Modified=$File.LastWriteTimeUtc; Details=$Details })
    }
    $macroFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    # Both builds have identical non-signing entries. Lunar repackages the upstream Fabric module.
    $libraryHashes = @{
        '60686' = '4BE43E50E5926130DDEA9D14F5F93ED657FF549FA553E48CB82FD65E271ED60D'
        '68977' = '923E91DA67C9B844135AEEEBF38518C436B73E489B6B84DC9892E2BEC588CC7F'
    }
    $inventory = [Collections.Generic.List[object]]::new()
    $archiveNames = [Collections.Generic.List[string]]::new()
    $nestedInspected = 0
    $codeLabels = @{
        STRINGCONSTRUCTION = 'Possible opaque string construction (low confidence)'
        REBUILT = 'Rebuilt client behavior match (two methods, review evidence)'
        CRYSTALCOMBAT = 'Bytecode behavior: crystal targeting with automatic use and attack from a client tick'
        CRYSTALPLACE = 'Bytecode behavior: end crystal item check and targeted block interaction from a client tick'
        CRYSTALBREAK = 'Bytecode behavior: end crystal entity check and attack on a traced target from a client tick'
        ELYTRAINVENTORY = 'Bytecode behavior: elytra and chest-slot checks with an inventory action from a client tick'
        TOTEMOFFHANDBUTTON = 'Bytecode behavior: totem item check and explicit offhand swap from a client tick'
        TOTEMOFFHANDLINK = 'Bytecode behavior: totem checks in code connected to an explicit offhand swap from a client tick'
        ANCHORCOMBAT = 'Bytecode behavior: targeted anchor and glowstone interaction with slot changes from a client tick'
        TICKATTACK = 'Target access and attack references connected to a client tick'
        TARGETEDATTACK = 'Bytecode behavior: target access before an attack in a method reachable from a client tick'
        ENTITYVALUEATTACK = 'Bytecode behavior: entity from a hit result flows into an attack from a client tick'
        MIXINHOOK = 'Declared Mixin hook with gameplay code'
        TICKTOTEM = 'Totem and inventory references connected to a client tick'
        OFFHANDSWAP = 'Bytecode behavior: offhand and totem checks before an inventory action from a client tick'
        TICKSWAP = 'Bytecode behavior: slot switching with combat or use input from a client tick'
        TICKINPUT = 'Bytecode behavior: attack or use key changes with targeting from a client tick'
        AIMATTACK = 'Bytecode behavior: aim changes with target access and attacks from a client tick'
        REACHWRITE = 'Bytecode behavior: reach attribute and attribute write in connected game code'
        MOVECOMBAT = 'Bytecode behavior: movement changes with targeting and attacks from a client tick'
        TICKPACKET = 'Bytecode behavior: gameplay packet creation and send from a client tick'
        PACKETFILTER = 'Bytecode behavior: gameplay packet type check and callback cancellation in one method'
        PACKETRETURN = 'Bytecode behavior: gameplay packet type check and changed callback return in one method'
        PACKETREPLAY = 'Bytecode behavior: gameplay packet cancellation with a shared queue and a separate send method'
        PACKETWRITE = 'Bytecode behavior: write to a gameplay packet field outside its constructor'
        SILENTROTATION = 'Bytecode behavior: target-linked rotation packet send with connected combat or placement'
        VELOCITY = 'Bytecode behavior: handling that can change or suppress an entity velocity update'
        INPUTREPLACE = 'Bytecode behavior: combat key release and direct attack or use from a tick'
        SCAFFOLD = 'Bytecode behavior: below-position and block-state checks with placement and aim or slot control'
        CONTAINERTRANSFER = 'Bytecode behavior: container slot read and quick transfer from a tick'
        ARMOREEQUIP = 'Bytecode behavior: armor and item checks with an inventory action from a tick'
        ENTITYOVERLAY = 'Bytecode behavior: entity overlay drawn with depth testing disabled'
        ENTITYHUD = 'Bytecode behavior: HUD code reads world entity positions and dimensions and draws outlines'
        BLOCKOUTLINE = 'Bytecode behavior: render code scans and filters world blocks and draws outlines'
        CACHEDBLOCKOUTLINE = 'Bytecode behavior: HUD draws outlines from a cache populated by a filtered block scan'
        FASTUSE = 'Bytecode behavior: item-use cooldown cleared alongside automatic use'
        FISHINGREACTION = 'Bytecode behavior: client tick reaches a fishing rod check and item use when the bobber signals a bite'
        DETACHEDCAMERA = 'Bytecode behavior: code sets the camera to a new client player entity'
        MININGDELAY = 'Bytecode behavior: code clears the block-breaking cooldown during mining'
        MININGPROGRESS = 'Bytecode behavior: mining code sets block-breaking progress to complete'
        MININGPACKET = 'Bytecode behavior: mining code sends a completion packet before local progress reaches completion'
        FALLGROUNDFLAG = 'Bytecode behavior: code sets the movement packet ground flag after a fall-distance check'
        FALLGROUNDPACKET = 'Bytecode behavior: code sends a ground-only movement packet marked grounded after a fall-distance check'
        ITEMSLOWDOWN = 'Bytecode behavior: code replaces the item-use speed multiplier with 1.0'
        ITEMSPRINT = 'Bytecode behavior: code overrides the item-use sprint restriction'
        HITBOXCHANGE = 'Bytecode behavior: entity hitbox expansion with a callback replacement or targeted attack'
        MACE = 'Mace references with combat control and automated slot or input signals in the same class'
        SPEAR = 'Spear references with combat control and automated slot or input signals in the same class'
        TOTEM = 'Totem reference and inventory action in the same class'
        INVENTORY = 'Inventory interaction API reference'
        PACKET = 'Inventory packet and send API in the same class'
        ATTACK = 'Attack packet and send API in the same class'
        ITEMUSE = 'Item-use packet and send API in the same class'
        BLOCKACTION = 'Block interaction or player-action packet and send API in the same class'
        SLOTSELECT = 'Hotbar-selection packet and send API in the same class'
        PACKETCANCEL = 'Packet cancellation hook indicator'
        PACKETREDIRECT = 'Packet redirect hook indicator'
        PACKETARG = 'Packet argument modification hook indicator'
    }
    $loaderRecords = @{}
    $latestLogRecords = @{}
    $latestLogListings = @{}
    $latestLogLimits = @{}
    $modOriginRecords = @{}
    $modOriginsByPath = @{}
    $latestModOrigins = @{}
    $latestOriginPathsById = @{}
    $modMetadataPaths = @('fabric.mod.json','quilt.mod.json','mcmod.info','META-INF/mods.toml','META-INF/neoforge.mods.toml','META-INF/jarjar/metadata.json')
    $configuredFolderChecks = [Collections.Generic.List[string]]::new()
    $followedModLinks = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $incompleteDeclaredBundles = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $archiveFingerprints = @{}
    $downloadProvenance = @{}
    $curseForgeIds = @{}
    $archiveCodeContexts = @{}
    $changedSourceFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $mojangManifest = @{ Attempted = $false; Versions = @{}; Clients = @{} }
    $standaloneRuleset = @()
    if (-not $StandaloneRules) { $StandaloneRules = Get-CheckerConfigPath 'standalone.csv' 'Rains Cheat Finder' }
    try {
        if (Test-Path -LiteralPath $StandaloneRules -PathType Leaf) {
            if ((Get-Item -LiteralPath $StandaloneRules).Length -gt 1MB) { throw 'Standalone rules exceed 1 MiB.' }
            $standaloneRuleset = @(Import-Csv -LiteralPath $StandaloneRules | Where-Object {
                $_.Name -match '^[\p{L}\p{N} ._()-]{1,100}$' -and $_.Publisher -match '^[\p{L}\p{N} ._()-]{3,100}$' -and
                $_.Product -match '^[\p{L}\p{N} ._()-]{3,100}$' -and
                (-not $_.Marker -or $_.Marker -match '^[\x20-\x7E]{12,120}$')
            } | Select-Object -First 128)
        }
    } catch { $issues.Add('Standalone metadata rules could not be read.') }
    $packReferences = @{
        '5a7bf90fef1f1c10935cc80db6331db9daae40bb35a2d5b47749a5c56d6cf201' = @{ Name='Pure Xray 3 for 26.3'; Bytes=1621153; Source='CurseForge file 10025165' }
        'd6c325f080da68131508896558d5ea909b4ac4550bb963eabf411200c7f83e43' = @{ Name='Spectator Xray 1.2.1'; Bytes=43044; Source='Modrinth version uLQMkfCi' }
    }
    $packReferenceSizes = @($packReferences.Values.Bytes)
    $embeddedReferences = @{
        '74CF97C465C6D49AE4F99FC730C474106C1CDA3ECF3B58373B7A36E7B20C2352' = 'Disguised Clumps sample'
    }
    $catalogRows = [string[]]@(
        @('Filename',$standaloneNames,$knownArchiveNames,$archiveLeadNames) -join '|'
        foreach ($digest in $compiledReferences.Keys) { @('Compiled classes',$compiledReferences[$digest].Classes,$digest,$compiledReferences[$digest].Name) -join '|' }
        foreach ($digest in $embeddedReferences.Keys) { "Embedded classes|$digest|$($embeddedReferences[$digest])" }
        foreach ($reference in [RainCheck.ArchiveIndicators]::BehaviorReferenceRows()) { "Rebuilt behavior v1|$reference" }
        foreach ($reference in $selectedClassReferences) {
            foreach ($digest in $reference.Matches.Keys) { @('Selected classes',$digest,$reference.Matches[$digest],($reference.Paths -join ',')) -join '|' }
        }
        foreach ($rule in $catalog) { @('Mod',$rule.Id,$rule.Name,$rule.Entry,$rule.Package,$rule.Class) -join '|' }
        foreach ($digest in $signatures.Keys) {
            @('Hash',$digest.ToUpperInvariant(),$signatures[$digest].Kind,$signatures[$digest].Name,$signatures[$digest].Bytes,$signatures[$digest].Source) -join '|'
            if ($signatures[$digest].AmcacheSha1) { "Inventory SHA-1|$($digest.ToUpperInvariant())|$($signatures[$digest].AmcacheSha1)" }
        }
        foreach ($digest in $packReferences.Keys) { @('Resource pack',$digest,$packReferences[$digest].Name,$packReferences[$digest].Bytes,$packReferences[$digest].Source) -join '|' }
        foreach ($digest in $publisherReleases.Keys) { @('Publisher',$digest,$publisherReleases[$digest].Bytes,$publisherReleases[$digest].Name,$publisherReleases[$digest].Version) -join '|' }
        foreach ($rule in $standaloneRuleset) { @('Standalone',$rule.Name,$rule.Publisher,$rule.Product,$rule.Marker) -join '|' }
    )
    [Array]::Sort($catalogRows,[StringComparer]::Ordinal)
    $catalogHasher = [Security.Cryptography.SHA256]::Create()
    try {
        $catalogFingerprint = [BitConverter]::ToString($catalogHasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($catalogRows -join "`n"))).Replace('-', '')
    } finally { $catalogHasher.Dispose() }
    $roots = @($logDirectories | Where-Object { (Split-Path -Leaf $_) -ne 'blclient' } | ForEach-Object { Split-Path -Parent $_ } | Sort-Object -Unique)
    $modDirectoriesRead = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $instancesWithModsRead = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    function Open-GameAsset([string]$Directory,[string]$Relative,$Zip,[int]$Limit) {
        if ($Zip) {
            $entry = $Zip.GetEntry($Relative)
            if (-not $entry -or $entry.FullName -cne $Relative) { return }
            if ($entry.Length -gt $Limit) { throw 'Asset exceeds the inspection limit.' }
            $stream = $entry.Open()
        } else {
            $path = $Directory
            foreach ($component in ($Relative -split '/')) {
                if (-not $component -or $component -in '.','..' -or $component.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) { return }
                $path = Join-Path $path $component
                $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
                if (-not $item -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return }
            }
            if ($item.PSIsContainer) { return }
            if ($item.Length -gt $Limit) { throw 'Asset exceeds the inspection limit.' }
            $stream = [IO.File]::Open($path,'Open','Read','ReadWrite, Delete')
        }
        $stream
    }

    function Read-GameAssetText([string]$Directory,[string]$Relative,$Zip,[int]$Limit = 65536) {
        $stream = Open-GameAsset $Directory $Relative $Zip $Limit
        if (-not $stream) { return }
        $reader = [IO.StreamReader]::new($stream)
        try {
            $buffer = [char[]]::new($Limit + 1)
            $count = $reader.ReadBlock($buffer,0,$buffer.Length)
            if ($count -gt $Limit) { throw 'Asset exceeds the inspection limit.' }
            [string]::new($buffer,0,$count)
        } finally { $reader.Dispose() }
    }

    function Get-PackTextureVisibility([string]$Directory,[string]$Relative,$Zip) {
        $source = Open-GameAsset $Directory $Relative $Zip 262144
        if (-not $source) { return 'Absent' }
        $reader = [IO.BinaryReader]::new($source)
        try { $header = $reader.ReadBytes(262145) }
        finally { $reader.Dispose() }
        if ($header.Length -gt 262144) { return 'Unsupported' }
        $copy = [IO.MemoryStream]::new($header,$false)
        $bitmap = $null
        try {
            if ($header.Length -lt 33 -or [BitConverter]::ToString($header,0,16) -ne '89-50-4E-47-0D-0A-1A-0A-00-00-00-0D-49-48-44-52') { return 'Unsupported' }
            # Limit dimensions before calling the Windows PNG decoder.
            if ($header[16] -or $header[17] -or $header[20] -or $header[21]) { return 'Unsupported' }
            $width = 256 * [int]$header[18] + $header[19]
            $height = 256 * [int]$header[22] + $header[23]
            if ($width -lt 1 -or $height -lt 1 -or ($width * $height) -gt 65536) { return 'Unsupported' }
            $bitmap = [Drawing.Bitmap]::new($copy)
            if ($bitmap.Width -ne $width -or $bitmap.Height -ne $height) { return 'Unsupported' }
            for ($y = 0; $y -lt $height; $y++) {
                for ($x = 0; $x -lt $width; $x++) {
                    if ($bitmap.GetPixel($x,$y).A) { return 'Visible' }
                }
            }
            'Transparent'
        } finally {
            if ($bitmap) { $bitmap.Dispose() }
            $copy.Dispose()
        }
    }

    function Test-SparsePackGeometry($Elements) {
        if ($Elements -isnot [array] -or $Elements.Count -gt 64) { return $false }
        if (-not $Elements.Count) { return $true }
        # Sum projected face areas. Overlapping faces count twice, making the result conservative.
        $axes = @{ north=@(0,1); south=@(0,1); east=@(1,2); west=@(1,2); up=@(0,2); down=@(0,2) }
        $areas = @{}
        foreach ($element in $Elements) {
            if ($element.rotation -or @($element.from).Count -ne 3 -or @($element.to).Count -ne 3 -or -not $element.faces) { return $false }
            $extent = @(for ($axis = 0; $axis -lt 3; $axis++) {
                $from = [double]$element.from[$axis]
                $to = [double]$element.to[$axis]
                if ([double]::IsNaN($from) -or [double]::IsNaN($to) -or $from -lt 0 -or $to -gt 16 -or $to -lt $from) { return $false }
                $to - $from
            })
            foreach ($face in $element.faces.PSObject.Properties) {
                if (-not $axes.ContainsKey($face.Name)) { return $false }
                $indices = $axes[$face.Name]
                $areas[$face.Name] += $extent[$indices[0]] * $extent[$indices[1]]
                if ($areas[$face.Name] -gt 64) { return $false }
            }
        }
        $areas.Count -gt 0
    }

    function Find-HiddenPackModel([string]$Model,[string]$Directory,$Zip,[int]$Depth = 0) {
        if ($Depth -ge 6 -or $Model -cnotmatch '^(?:(?<ns>[a-z0-9_.-]+):)?(?<rel>[a-z0-9_-]+(?:/[a-z0-9_.-]+)*)$') { return }
        $namespace = if ($Matches.ns) { $Matches.ns } else { 'minecraft' }
        $relative = $Matches.rel
        $path = "assets/$namespace/models/$relative.json"
        $raw = Read-GameAssetText $Directory $path $Zip
        if (-not $raw) { return }
        $data = $raw | ConvertFrom-Json
        if ($data.PSObject.Properties['elements']) {
            if (Test-SparsePackGeometry $data.elements) { $path }
        } elseif ($data.parent -is [string]) {
            Find-HiddenPackModel $data.parent $Directory $Zip ($Depth + 1)
        }
    }

    function Get-CachedPackModel([string]$Model,[string]$Directory,$Zip,$ModelCache) {
        if (-not $ModelCache.ContainsKey($Model)) { $ModelCache[$Model] = Find-HiddenPackModel $Model $Directory $Zip }
        if ($ModelCache[$Model]) { $ModelCache[$Model] }
    }

    function Get-HiddenPackBlock([string]$Block,[string]$Directory,$Zip,$ModelCache) {
        $state = Read-GameAssetText $Directory "assets/minecraft/blockstates/$Block.json" $Zip
        if (-not $state) { return Get-CachedPackModel "minecraft:block/$Block" $Directory $Zip $ModelCache }
        # PowerShell 5.1 cannot represent an empty JSON property name, which vanilla blockstates use.
        $definition = ($state -replace '(?<=[{,])\s*""\s*:', '"__default_variant__":') | ConvertFrom-Json
        if (-not $definition.variants -or $definition.multipart) { return }
        $models = @(foreach ($variant in $definition.variants.PSObject.Properties) {
            foreach ($item in @($variant.Value)) { $item.model }
        })
        if (-not $models.Count -or $models.Count -gt 24) { return }
        $paths = @(foreach ($model in $models) {
            $result = Get-CachedPackModel $model $Directory $Zip $ModelCache
            if (-not $result) { return }
            $result
        })
        if ($paths.Count) { $paths | Sort-Object -Unique }
    }

    $scriptEvents = 'tick|update|playerTick|attack|packet|clickBlock|move|movementInput|key'
    $scriptMask = [regex]::new('/\*[\s\S]*?\*/|//[^\r\n]*|"(?:\\[\s\S]|[^"\\])*"|''(?:\\[\s\S]|[^''\\])*''|\x60(?:\\[\s\S]|[^\x60\\])*\x60',
        [Text.RegularExpressions.RegexOptions]::None,[TimeSpan]::FromSeconds(1))
    $scriptHandler = [regex]::new(('\.\s*on\s*\(\s*["''](?<event>{0})["'']\s*,\s*(?:function(?:\s+[A-Za-z_$][\w$]*)?\s*\([^)]{{0,160}}\)|(?:\([^)]{{0,160}}\)|[A-Za-z_$][\w$]*)\s*=>)\s*\{{' -f $scriptEvents),
        [Text.RegularExpressions.RegexOptions]::None,[TimeSpan]::FromSeconds(1))
    $scriptRules = [ordered]@{
        'direct attack' = '\b(?:attackEntity|doAttack|startAttack)\s*\('
        'direct placement or item use' = '\b(?:interactBlock|useItemOn|doItemUse|startUseItem)\s*\('
        'inventory interaction' = '\b(?:clickSlot|handleInventoryMouseClick)\s*\('
        'game input change' = '\b(?:attackKey|useKey|keyAttack|keyUse)\s*\.\s*(?:setPressed|setDown)\s*\('
        'rotation targeting' = '\b(?:RotationManager\s*\.\s*setRotationTarget)\s*\('
        'packet send or suppression' = '\b(?:sendPacket|sendPacketSilently|cancelEvent|cancel)\s*\('
    }
    function Find-JavaScriptActions([string]$Source) {
        $masked = $scriptMask.Replace($Source,[Text.RegularExpressions.MatchEvaluator]{
            param($token)
            $value = $token.Value
            if ($value -cmatch ('^["''](?:{0})["'']$' -f $scriptEvents)) { return $value }
            [regex]::Replace($value,'[^\r\n]',' ')
        })
        if ($masked -notmatch '\b(?:registerScript|registerModule)\s*\(') { return }
        $reported = 0
        foreach ($handler in $scriptHandler.Matches($masked)) {
            if ($reported -ge 12) { break }
            $start = $handler.Index + $handler.Length
            $end = $start
            $depth = 1
            $limit = [Math]::Min($masked.Length,$start + 32768)
            while ($depth -and $end -lt $limit) {
                if ($masked[$end] -eq '{') { $depth++ }
                elseif ($masked[$end] -eq '}') { $depth-- }
                $end++
            }
            if ($depth) { continue }
            $body = $masked.Substring($start,$end - $start - 1)
            $event = $handler.Groups['event'].Value
            foreach ($rule in $scriptRules.GetEnumerator()) {
                $signal = [regex]::Match($body,$rule.Value)
                if (-not $signal.Success) { continue }
                if ($rule.Key -eq 'packet send or suppression' -and $event -ne 'packet' -and $signal.Value -match '^cancel') { continue }
                $line = 1 + [regex]::Matches($masked.Substring(0,$start + $signal.Index),'\n').Count
                [pscustomobject]@{ Event=$event; Line=$line; Action=$rule.Key }
                if (++$reported -ge 12) { break }
            }
        }
    }

    $javaAssetEvidence = [Collections.Generic.List[string]]::new()
    $latestPackReloads = [Collections.Generic.List[object]]::new()
    $javaAssetFindingCount = 0
    $terrainBlocks = @('stone','deepslate','dirt','grass_block','cobblestone','netherrack','gravel','sand','granite','diorite','andesite','tuff','blackstone','basalt')
    $oreBlocks = @('diamond_ore','deepslate_diamond_ore','iron_ore','deepslate_iron_ore','ancient_debris')
    $textureChecksAvailable = $true
    try { Add-Type -AssemblyName System.Drawing -ErrorAction Stop }
    catch {
        $textureChecksAvailable = $false
        $issues.Add('Resource pack texture inspection unavailable because System.Drawing could not load.')
    }
    foreach ($root in $roots) {
        $scriptHits = @{}
        $scriptNamesSeen = @{}
        foreach ($relative in 'LiquidBounce/scripts','config/LiquidBounce/scripts') {
            $parent = Join-Path $root ($relative -split '/')[0]
            $directory = Join-Path $root $relative
            $parentItem = Get-Item -LiteralPath $parent -Force -ErrorAction SilentlyContinue
            $folder = Get-Item -LiteralPath $directory -Force -ErrorAction SilentlyContinue
            if (-not $folder -or -not $folder.PSIsContainer -or $folder.Attributes -band [IO.FileAttributes]::ReparsePoint -or
                $parentItem.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            try {
                $scripts = @(Get-ChildItem -LiteralPath $directory -File -Force -ErrorAction Stop |
                    Where-Object { $_.Extension -in '.js','.mjs' } | Select-Object -First 129)
                if ($scripts.Count -gt 128) { $issues.Add("Java script folder reached the 128-file inspection limit: $directory") }
                foreach ($script in ($scripts | Select-Object -First 128)) {
                    if ($script.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    $scriptNamesSeen[$script.Name] = 1 + [int]$scriptNamesSeen[$script.Name]
                    try {
                        $source = Read-GameAssetText $folder.FullName $script.Name $null 262144
                        $actions = @(Find-JavaScriptActions $source)
                        if ($actions.Count) {
                            $scriptHits[$script.FullName] = $script.Name
                            $javaAssetFindingCount++
                            $javaAssetEvidence.Add("Java client script | $($script.FullName) | modified $(Format-LocalTimestamp $script.LastWriteTimeUtc)")
                            foreach ($action in $actions) { $javaAssetEvidence.Add("  Line $($action.Line) | $($action.Event) handler | $($action.Action)") }
                        }
                    } catch { $issues.Add("Java client script could not be checked within scan limits: $($script.FullName)") }
                }
            } catch { $issues.Add("Java client script folder unreadable: $directory") }
        }
        $packFolder = Get-Item -LiteralPath (Join-Path $root 'resourcepacks') -Force -ErrorAction SilentlyContinue
        $packHits = @{}
        $packHitAssets = @{}
        $localPacks = [Collections.Generic.Dictionary[string,IO.FileSystemInfo]]::new([StringComparer]::Ordinal)
        if ($packFolder -and $packFolder.PSIsContainer -and -not ($packFolder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            try {
                $options = Read-GameAssetText $root 'options.txt' $null 1048576
                $selected = [regex]::Match([string]$options,'(?m)^resourcePacks:(?<values>\[[^\r\n]*\])')
                $selectedPacks = if ($selected.Success) { $selected.Groups['values'].Value | ConvertFrom-Json }
            } catch { $selected = $null; $selectedPacks = $null; $issues.Add("Resource pack selection could not be read: $root") }
            try {
                $packs = @(Get-ChildItem -LiteralPath $packFolder.FullName -Force -ErrorAction Stop |
                    Where-Object { $_.PSIsContainer -or $_.Extension -in '.zip','.jar' } | Select-Object -First 129)
                if ($packs.Count -gt 128) { $issues.Add("Resource pack folder reached the 128-pack inspection limit: $root") }
                foreach ($pack in ($packs | Select-Object -First 128)) {
                    if ($pack.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    $zip = $null; $stream = $null
                    try {
                        if (-not $pack.PSIsContainer) {
                            if ($pack.Length -gt 256MB) { throw 'Resource pack exceeds file size limit.' }
                            $stream = [IO.File]::OpenRead($pack.FullName)
                            $zip = [IO.Compression.ZipArchive]::new($stream,'Read',$true)
                            if ($zip.Entries.Count -gt 50000) { throw 'Resource pack exceeds entry limit.' }
                        }
                        if (-not (Read-GameAssetText $pack.FullName 'pack.mcmeta' $zip)) { continue }
                        $localPacks["file/$($pack.Name)"] = $pack
                        $knownPack = $null
                        $packDigest = $null
                        if ($stream -and $pack.Length -in $packReferenceSizes) {
                            $stream.Position = 0
                            $packDigest = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash
                            $knownPack = $packReferences[$packDigest]
                        }
                        $modelCache = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
                        $terrain = @(foreach ($block in $terrainBlocks) {
                            $models = @(Get-HiddenPackBlock $block $pack.FullName $zip $modelCache)
                            if ($models.Count) { "$block -> $($models -join ', ')" }
                        })
                        $hiddenOres = @(foreach ($ore in $oreBlocks) {
                            if (Get-HiddenPackBlock $ore $pack.FullName $zip $modelCache) { $ore }
                        })
                        $geometryMatch = $terrain.Count -ge 4 -and $hiddenOres.Count -le 1
                        $transparentTerrain = @()
                        if ($textureChecksAvailable -and -not $knownPack -and -not $geometryMatch -and -not $hiddenOres.Count) {
                            $transparentTerrain = @(foreach ($block in $terrainBlocks | Where-Object { $_ -ne 'grass_block' }) {
                                $texture = "assets/minecraft/textures/block/$block.png"
                                if ((Get-PackTextureVisibility $pack.FullName $texture $zip) -eq 'Transparent') { $texture }
                            })
                            if ($transparentTerrain.Count -ge 4) {
                                foreach ($ore in $oreBlocks) {
                                    $state = Get-PackTextureVisibility $pack.FullName "assets/minecraft/textures/block/$ore.png" $zip
                                    if ($state -notin 'Absent','Visible') { $transparentTerrain = @(); break }
                                }
                            }
                        }
                        $textureMatch = $transparentTerrain.Count -ge 4
                        if (-not ($knownPack -or $geometryMatch -or $textureMatch)) { continue }
                        $packHits[$pack.FullName] = "file/$($pack.Name)"
                        $packHitAssets[$pack.FullName] = @(
                            foreach ($evidence in $terrain) { ($evidence -split ' -> ',2)[1] -split ', ' }
                            $transparentTerrain
                        ) | Sort-Object -Unique | Select-Object -First 8
                        $javaAssetFindingCount++
                        $label = if ($knownPack) { "Known X-ray resource pack ($($knownPack.Name))" } else { 'Possible X-ray resource pack' }
                        $javaAssetEvidence.Add("$label | $($pack.FullName) | modified $(Format-LocalTimestamp $pack.LastWriteTimeUtc)")
                        if ($knownPack) { $javaAssetEvidence.Add("  Exact SHA-256 | $packDigest | $($knownPack.Source)") }
                        $activation = 'Resource pack selection unavailable'
                        if ($selected -and $selected.Success) {
                            $activation = if ($packHits[$pack.FullName] -cin @($selectedPacks) -or $pack.Name -cin @($selectedPacks)) {
                                'Listed in options.txt'
                            } else { 'No matching selection in options.txt' }
                        }
                        $javaAssetEvidence.Add("  Selection | $activation")
                        if ($geometryMatch) {
                            $javaAssetEvidence.Add("  Empty or sparse geometry matched on $($terrain.Count) common terrain blocks and $($hiddenOres.Count) sampled ore blocks.")
                            foreach ($evidence in ($terrain | Select-Object -First 8)) { $javaAssetEvidence.Add("  $evidence") }
                        }
                        if ($textureMatch) {
                            $javaAssetEvidence.Add("  Fully transparent textures for $($transparentTerrain.Count) solid terrain blocks. Sampled ore textures were present with visible pixels or left at the default.")
                            foreach ($texture in ($transparentTerrain | Select-Object -First 8)) { $javaAssetEvidence.Add("  $texture") }
                        }
                    } catch {
                        $issues.Add("Resource pack could not be checked within scan limits: $($pack.FullName)")
                    } finally {
                        if ($zip) { $zip.Dispose() }
                        if ($stream) { $stream.Dispose() }
                    }
                }
            } catch { $issues.Add("Resource pack folder unreadable: $root") }
        }
        $shaderFolder = Get-Item -LiteralPath (Join-Path $root 'shaderpacks') -Force -ErrorAction SilentlyContinue
        if ($shaderFolder -and $shaderFolder.PSIsContainer -and -not ($shaderFolder.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            try {
                $shaders = @(Get-ChildItem -LiteralPath $shaderFolder.FullName -Force -ErrorAction Stop |
                    Where-Object { $_.PSIsContainer -or $_.Extension -ieq '.zip' } | Select-Object -First 65)
                if ($shaders.Count -gt 64) { $issues.Add("Shader pack folder reached the 64-pack inspection limit: $root") }
                foreach ($pack in ($shaders | Select-Object -First 64)) {
                    if ($pack.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    $zip = $null; $stream = $null
                    try {
                        if (-not $pack.PSIsContainer) {
                            if ($pack.Length -gt 256MB) { throw 'Shader pack exceeds the file size limit.' }
                            $stream = [IO.File]::OpenRead($pack.FullName)
                            $zip = [IO.Compression.ZipArchive]::new($stream,'Read',$true)
                            if ($zip.Entries.Count -gt 50000) { throw 'Shader pack exceeds the entry limit.' }
                        }
                        $mapping = Read-GameAssetText $pack.FullName 'shaders/block.properties' $zip
                        if (-not $mapping) { continue }
                        $vertexPath = 'shaders/gbuffers_terrain.vsh'
                        $fragmentPath = 'shaders/gbuffers_terrain.fsh'
                        $vertex = Read-GameAssetText $pack.FullName $vertexPath $zip 131072
                        $fragment = Read-GameAssetText $pack.FullName $fragmentPath $zip 131072
                        if (-not $vertex -or -not $fragment) { continue }
                        $commentPattern = '(?s)/\*.*?\*/|(?m://[^\r\n]*)'
                        $vertex = $vertex -creplace $commentPattern,' '
                        $fragment = $fragment -creplace $commentPattern,' '
                        $blockAssignments = @([regex]::Matches($vertex,'\b(?<symbol>[A-Za-z_]\w{0,63})\s*=\s*int\s*\(\s*mc_Entity\.x\s*\)\s*;') | Select-Object -First 13)
                        if (-not $blockAssignments.Count) { continue }
                        if ($blockAssignments.Count -gt 12) { $issues.Add("Shader block assignment limit reached: $($pack.FullName)") }
                        $marked = $false
                        $groupsChecked = 0
                        foreach ($group in [regex]::Matches($mapping,'(?m)^[ \t]*block\.(?<id>[0-9]{1,5})[ \t]*=[ \t]*(?<names>[^\r\n#]+)')) {
                            if (++$groupsChecked -gt 128) { $issues.Add("Shader block group limit reached: $($pack.FullName)"); break }
                            $blocks = @(($group.Groups['names'].Value.Trim() -split '\s+') -creplace '^minecraft:','')
                            $terrainNames = @($blocks | Where-Object { $_ -cin $terrainBlocks } | Sort-Object -Unique)
                            if ($terrainNames.Count -lt 4 -or @($blocks | Where-Object { $_ -cin $oreBlocks }).Count) { continue }
                            $id = $group.Groups['id'].Value
                            foreach ($assigned in ($blockAssignments | Select-Object -First 12)) {
                                $symbol = [regex]::Escape($assigned.Groups['symbol'].Value)
                                if ($fragment -cmatch "\bflat\s+in\s+int\s+$symbol\s*;" -and
                                    $fragment -cmatch "\bif\s*\(\s*$symbol\s*==\s*$id\s*\)\s*(?:\{\s*)?discard\s*;") {
                                    $javaAssetFindingCount++
                                    $javaAssetEvidence.Add("Possible X-ray shader pack | $($pack.FullName) | modified $(Format-LocalTimestamp $pack.LastWriteTimeUtc)")
                                    $javaAssetEvidence.Add("  $fragmentPath discards block group $id, which shaders/block.properties maps to $($terrainNames -join ', ').")
                                    $marked = $true
                                    break
                                }
                            }
                            if ($marked) { break }
                        }
                    } catch { $issues.Add("Shader pack could not be checked within scan limits: $($pack.FullName)") }
                    finally {
                        if ($zip) { $zip.Dispose() }
                        if ($stream) { $stream.Dispose() }
                    }
                }
            } catch { $issues.Add("Shader pack folder unreadable: $root") }
        }

        if ($scriptHits.Count -or $packHits.Count) {
            try {
                $log = Read-GameAssetText $root 'logs/latest.log' $null 4194304
                if (-not $log) { continue }
                $latestPacks = @()
                $packReloadAt = $null
                $packDateSource = $null
                $scriptLoads = @{}
                $lineNumber = 0
                foreach ($line in ($log -split '\r?\n')) {
                    $lineNumber++
                    $clock = [regex]::Match($line,'^\[(\d{2}:\d{2}:\d{2})\]')
                    $logClock = if ($clock.Success) { " | log time $($clock.Groups[1].Value)" } else { '' }
                    if ($line -match '^\[(?:(?<date>\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?(?<time>\d{2}:\d{2}:\d{2})(?:\.\d+)?\] \[(?:main|Render thread|Client thread)/INFO\]: Reloading ResourceManager: (?<packs>.+)$') {
                        $latestPacks = @($Matches.packs -split ',\s*')
                        $packLine = $lineNumber
                        $date = [datetime]::MinValue
                        $packDateSource = 'log timestamp'
                        if (-not [datetime]::TryParseExact([string]$Matches.date,$dateFormats,$dateCulture,'None',[ref]$date)) {
                            $date = [IO.File]::GetLastWriteTime((Join-Path $root 'logs/latest.log')).Date
                            $packDateSource = 'estimated from file date'
                        }
                        $packReloadAt = $date.Add([timespan]::ParseExact($Matches.time,'hh\:mm\:ss',$dateCulture))
                    }
                    if ($line -match '\b(?:Loaded script|Successfully loaded script)\s*:?\s*["'']?(?<name>[^"''\r\n|\\/]+\.(?:js|mjs))["'']?\s*$') {
                        $scriptLoads[$Matches.name.Trim()] = [pscustomobject]@{ Line=$lineNumber; Clock=$logClock }
                    }
                }
                foreach ($path in $packHits.Keys) {
                    if ($packHits[$path] -cin $latestPacks) {
                        $source = "$(Join-Path $root 'logs/latest.log'):$packLine"
                        $javaAssetEvidence.Add("Pack listed in latest resource reload | $path | $(Format-LocalTimestamp $packReloadAt) ($packDateSource) | $source")
                        $latestPackReloads.Add([pscustomobject]@{Path=$path; Root=$root; At=$packReloadAt; Source=$source})
                        $assets = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                        foreach ($asset in $packHitAssets[$path]) { [void]$assets.Add($asset) }
                        if (-not $assets.Count -or $latestPacks[0] -cne 'vanilla' -or $latestPacks.Count -gt 24) { continue }
                        $priority = [Array]::IndexOf($latestPacks,$packHits[$path])
                        for ($index = $latestPacks.Count - 1; $index -gt $priority -and $assets.Count; $index--) {
                            $packId = $latestPacks[$index]
                            if (-not $localPacks.ContainsKey($packId)) { continue }
                            $cover = $localPacks[$packId]
                            $coverStream = $null
                            $coverZip = $null
                            try {
                                if (-not $cover.PSIsContainer) {
                                    if ($cover.Length -gt 256MB) { continue }
                                    $coverStream = [IO.File]::OpenRead($cover.FullName)
                                    $coverZip = [IO.Compression.ZipArchive]::new($coverStream,'Read',$true)
                                    if ($coverZip.Entries.Count -gt 50000) { continue }
                                }
                                foreach ($asset in @($assets | Sort-Object)) {
                                    $probe = Open-GameAsset $cover.FullName $asset $coverZip 2097152
                                    if (-not $probe) { continue }
                                    $probe.Dispose()
                                    [void]$assets.Remove($asset)
                                    $javaAssetEvidence.Add("  Higher-priority pack contains the same asset on disk | $asset | $($cover.FullName)")
                                }
                            } catch { $issues.Add("Higher-priority resource pack could not be compared: $($cover.FullName)") }
                            finally {
                                if ($coverZip) { $coverZip.Dispose() }
                                if ($coverStream) { $coverStream.Dispose() }
                            }
                        }
                    }
                }
                foreach ($path in $scriptHits.Keys) {
                    $name = $scriptHits[$path]
                    if ($scriptLoads.ContainsKey($name) -and $scriptNamesSeen[$name] -eq 1) {
                        $record = $scriptLoads[$name]
                        $javaAssetEvidence.Add("Script load line in latest log | $path | latest.log line $($record.Line)$($record.Clock)")
                    }
                }
            } catch { $issues.Add("Java asset load records could not be checked within scan limits: $root") }
        }
    }

    $weaponConfigEvidence = @(foreach ($root in $roots) {
        foreach ($relative in 'config\macecore.json','config\spearcore\spear_config.toml','spearcore\spear_config.toml') {
            $path = Join-Path $root $relative
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
            try {
                $file = Get-Item -LiteralPath $path
                if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint -or $file.Length -gt 64KB) { continue }
                $text = [IO.File]::ReadAllText($path)
                if ($relative -eq 'config\macecore.json') {
                    $modName = 'MaceCore'
                    $config = $text | ConvertFrom-Json
                    $keys = @('axeSwapping','pearlCatching','spearSwapping','shieldSlamming','autoAxeShift','aimAssist' | Where-Object { $config.$_ -is [bool] })
                } else {
                    $modName = 'SpearCore'
                    $keys = @('dashing','omnidirectionalDashing','rangeExtensions' | Where-Object {
                        $text -cmatch ('(?m)^\s*' + $_ + '\s*=\s*(?:true|false)\b')
                    })
                }
                if ($keys.Count -ge 2) { "${modName} | $path | Modified $(Format-LocalTimestamp $file.LastWriteTimeUtc) | Recognized setting names: $($keys -join ', ')" }
            } catch { $issues.Add("Weapon mod configuration could not be read: $path") }
        }
    })
    function Get-VanillaArchiveStatus($Stream, [string]$Version) {
        if ($Offline -or $Version -notmatch '^[0-9A-Za-z._+-]{1,80}$') { return 'Reference unavailable' }
        if (-not $mojangManifest.Attempted) {
            $mojangManifest.Attempted = $true
            try {
                $manifest = (Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -Uri 'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json').Content | ConvertFrom-Json
                foreach ($release in $manifest.versions) { $mojangManifest.Versions[$release.id] = $release }
            } catch { $issues.Add('Official Minecraft version manifest could not be read.') }
        }
        $release = $mojangManifest.Versions[$Version]
        if (-not $release -or $release.id -cne $Version) { return 'Reference unavailable' }
        if (-not $mojangManifest.Clients.ContainsKey($Version)) {
            if ($mojangManifest.Clients.Count -ge 48) { return 'Reference unavailable' }
            $mojangManifest.Clients[$Version] = $null
            if ($release.sha1 -notmatch '^[a-f0-9]{40}$' -or $release.url -notmatch '^https://piston-meta\.mojang\.com/v1/packages/[a-f0-9]{40}/[A-Za-z0-9._+-]+\.json$') {
                return 'Reference unavailable'
            }
            try {
                $metadata = Invoke-WebRequest -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -Uri $release.url
                $metadataHash = (Get-FileHash -InputStream $metadata.RawContentStream -Algorithm SHA1).Hash
                if ($metadataHash -ne $release.sha1) { return 'Reference unavailable' }
                $client = ($metadata.Content | ConvertFrom-Json).downloads.client
                if ($client.sha1 -match '^[a-f0-9]{40}$' -and $client.size -gt 0) { $mojangManifest.Clients[$Version] = $client }
            } catch { return 'Reference unavailable' }
        }
        $client = $mojangManifest.Clients[$Version]
        if (-not $client) { return 'Reference unavailable' }
        if ($Stream.Length -ne $client.size) { return 'Official hash mismatch' }
        try {
            $Stream.Position = 0
            if ((Get-FileHash -InputStream $Stream -Algorithm SHA1).Hash -eq $client.sha1) { return 'Verified official client' }
            'Official hash mismatch'
        } finally { $Stream.Position = 0 }
    }
    function Test-FabricReference($Archive, $Content) {
        if ($Offline) { return $false }
        if ($Content.ContainsKey('FabricVerified')) { return $Content.FabricVerified }
        $Content.FabricVerified = $false
        $metadata = $Archive.GetEntry('fabric.mod.json')
        if (-not $metadata -or $metadata.Length -gt 64KB) { return $false }
        $reader = [IO.StreamReader]::new($metadata.Open())
        try { $profile = $reader.ReadToEnd() | ConvertFrom-Json } catch { return $false } finally { $reader.Dispose() }
        $artifact = [string]$profile.id
        $version = [string]$profile.version
        if ($artifact -cnotmatch '^fabric-[a-z0-9-]{3,64}$' -or $version -cnotmatch '^[0-9][A-Za-z0-9.+-]{3,63}$') { return $false }
        $key = "$artifact/$version"
        if (-not $fabricReferences.ContainsKey($key)) {
            if ($fabricReferences.Count -ge 20) { return $false }
            $fabricReferences[$key] = $null
            $download = Join-Path $tempDirectory ("RainsFabric-" + [guid]::NewGuid().ToString('N') + '.jar')
            try {
                $ProgressPreference = 'SilentlyContinue'
                $url = "https://maven.fabricmc.net/net/fabricmc/fabric-api/$key/$artifact-$version.jar"
                Invoke-WebRequest -UseBasicParsing -MaximumRedirection 0 -TimeoutSec 5 -Uri $url -OutFile $download
                $reference = [IO.File]::OpenRead($download)
                try {
                    $official = [IO.Compression.ZipArchive]::new($reference, 'Read', $true)
                    try { $fabricReferences[$key] = [RainCheck.ArchiveIndicators]::FabricContentDigest($official) }
                    finally { $official.Dispose() }
                } finally { $reference.Dispose() }
            } catch { $issues.Add("Fabric reference could not be verified: $artifact $version") }
            finally { if ([IO.File]::Exists($download)) { [IO.File]::Delete($download) } }
        }
        if (-not $fabricReferences[$key]) { return $false }
        try {
            $Content.FabricVerified = [RainCheck.ArchiveIndicators]::FabricContentDigest($Archive) -ceq $fabricReferences[$key]
            return $Content.FabricVerified
        }
        catch { return $false }
    }
    function Add-ScanFiles([string]$Path, [string[]]$Extensions, [bool]$Recurse, [bool]$Inspect, [bool]$NameOnly = $false, [string]$ModRoot, [switch]$ProbeLooseJars, [switch]$InspectArchives) {
        $pending = [Collections.Generic.Stack[string]]::new()
        $visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $configured = $ModRoot -and (Join-Path $ModRoot 'logs') -in $configuredLogDirectories -and (Test-Path -LiteralPath $ModRoot -PathType Container)
        $pending.Push($Path)
        while ($pending.Count) {
            $directory = $pending.Pop()
            $reportedPath = $directory
            try {
                $item = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
                if (-not $item.PSIsContainer) { continue }
                $linked = [bool]($item.Attributes -band [IO.FileAttributes]::ReparsePoint)
                if ($linked -and (-not $ModRoot -or -not $windowsHost)) {
                    $issues.Add("Linked folder skipped: $directory")
                    continue
                }
                if ($windowsHost -and $ModRoot -and ($linked -or $directory -eq $Path)) {
                    if ($linked -and @($item.Target | Where-Object { $_ -match '^\\\\(?!\?\\[A-Za-z]:\\)' }).Count) {
                        $configuredFolderChecks.Add("Linked target outside local drives: $reportedPath")
                        continue
                    }
                    $target = [RainCheck.ArchiveIndicators]::LocalDirectoryTarget($directory)
                    if (-not $target -or -not ($systemDrives | Where-Object { $_.Name -eq [IO.Path]::GetPathRoot($target) -and $_.IsReady -and $_.DriveType -in 'Fixed','Removable' })) {
                        $configuredFolderChecks.Add("Unavailable local target: $reportedPath")
                        continue
                    }
                    $directory = $target
                    if ($linked) { [void]$followedModLinks.Add($reportedPath) }
                }
                if (-not $visited.Add($directory.TrimEnd('\'))) {
                    if ($linked) { $configuredFolderChecks.Add("Already checked: $reportedPath -> $directory") }
                    continue
                }
                $children = @(Get-ChildItem -LiteralPath $directory -Force)
                if ($ModRoot) {
                    [void]$modDirectoriesRead.Add($directory)
                    [void]$instancesWithModsRead.Add($ModRoot)
                }
                foreach ($child in $children) {
                    if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                        if ($windowsHost -and $ModRoot -and $child.PSIsContainer -and $Recurse -and $child.LinkType -in 'Junction','SymbolicLink') {
                            $pending.Push($child.FullName)
                        } elseif ((($child.PSIsContainer -and $Recurse) -or $child.Extension -in $Extensions) -and -not $followedModLinks.Contains($child.FullName)) {
                            $issues.Add("Linked item skipped: $($child.FullName)")
                        }
                        continue
                    }
                    if ($child.PSIsContainer) {
                        if ($Recurse -and $child.Name -notin 'assets', 'libraries', 'saves', 'natives', 'runtime') { $pending.Push($child.FullName) }
                    } else {
                        if ($child.Extension -ieq '.dll' -and ($ModRoot -or '.dll' -in $Extensions)) {
                            [void]$discoveredNativePaths.Add($child.FullName)
                        }
                        if ($child.Extension -ieq '.exe' -and ($ModRoot -or '.exe' -in $Extensions)) {
                            [void]$discoveredExePaths.Add($child.FullName)
                        }
                        $disguised = $false
                        if ($child.Extension -notin $Extensions) {
                            if (-not $ModRoot -or $child.Length -lt 4) { continue }
                            try {
                                $probe = [IO.File]::Open($child.FullName, 'Open', 'Read', 'ReadWrite, Delete')
                                try {
                                    $firstByte = $probe.ReadByte()
                                    $secondByte = $probe.ReadByte()
                                    $disguised = $firstByte -eq 80 -and $secondByte -eq 75 -and $probe.ReadByte() -eq 3 -and $probe.ReadByte() -eq 4
                                    if ($firstByte -eq 77 -and $secondByte -eq 90 -and $child.Extension -notin '.exe','.dll') {
                                        [void]$discoveredExePaths.Add($child.FullName)
                                    }
                                }
                                finally { $probe.Dispose() }
                            } catch { $issues.Add("File header could not be read: $($child.FullName)") }
                            if (-not $disguised) { continue }
                            if ($child.Name -like '*.disabled') { $disguised = $false }
                        }
                        $inspectKnownArchive = $child.Name -match $knownArchiveNames
                        $archiveFile = $child.Extension -iin '.jar','.zip','.disabled' -or $disguised -or $child.Name -match '\.(?:jar|zip)\.disabled$'
                        $probeClasses = $ProbeLooseJars -and $archiveFile
                        $inspectArchive = $InspectArchives -and $archiveFile
                        if ($NameOnly -and -not $inspectKnownArchive -and -not $probeClasses -and -not $inspectArchive -and -not $signatureSizes.Contains($child.Length) -and $child.BaseName -notmatch $standaloneNames) { continue }
                        if ($files.ContainsKey($child.FullName)) {
                            $files[$child.FullName].Inspect = $files[$child.FullName].Inspect -or $Inspect -or $inspectKnownArchive -or $inspectArchive
                            if ($probeClasses) { $files[$child.FullName].ProbeClasses = $true }
                            if ($ModRoot) { $files[$child.FullName].ModRoot = $ModRoot }
                        } else {
                            $files[$child.FullName] = [pscustomobject]@{ File = $child; Inspect = ($Inspect -or $inspectKnownArchive -or $inspectArchive); ModRoot = $ModRoot; UnexpectedExtension = $disguised; ProbeClasses = $probeClasses }
                        }
                        if ($disguised) { $files[$child.FullName].UnexpectedExtension = $true }
                    }
                }
                if (($configured -and $reportedPath -eq $Path) -or $linked) {
                    $configuredFolderChecks.Add("Checked: $reportedPath$(if ($reportedPath -ne $directory) { " -> $directory" })")
                }
            } catch [System.Management.Automation.ItemNotFoundException] {
                if ($configured -and $reportedPath -eq $Path) { $configuredFolderChecks.Add("Not present: $reportedPath") }
                if ($directory -ne $Path) { $issues.Add("Folder disappeared during scan: $directory") }
            } catch {
                if ($ModRoot) { $configuredFolderChecks.Add("Could not read: $reportedPath") }
                $issues.Add("Folder could not be read: $directory")
            }
        }
    }
    function Get-ModMetadataEntries($Archive, [string]$Path, [bool]$HasDuplicates) {
        if (-not $HasDuplicates) {
            foreach ($metadataPath in $modMetadataPaths) {
                $entry = $Archive.GetEntry($metadataPath)
                if ($entry) { $entry }
            }
            return
        }
        $counts = @{}
        foreach ($entry in $Archive.Entries) {
            if ($entry.FullName -cnotin $modMetadataPaths) { continue }
            $counts[$entry.FullName]++
            if ($counts[$entry.FullName] -le 8) { $entry }
            elseif ($counts[$entry.FullName] -eq 9) { $issues.Add("Duplicate metadata inspection limit reached: $Path") }
        }
    }
    $archiveContentCache = @{}
    $archiveContentReuse = @{ Hits = 0 }
    function Get-DeclaredMixinMappings($Archive, [string]$Class, [string]$Method) {
        if ($Method -notmatch '@\w+ target ' -or $Class -notmatch '^[A-Za-z0-9_$/]+\.class$') { return }
        $owner = $Class.Substring(0,$Class.Length - 6)
        $manifestText = Read-GameAssetText '' 'fabric.mod.json' $Archive 65536
        if (-not $manifestText) { return }
        $manifest = ConvertFrom-Json -InputObject $manifestText
        $resolved = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($declared in ($manifest.mixins | Select-Object -First 8)) {
            if ($declared.environment -eq 'server') { continue }
            $configPath = if ($declared -is [string]) { $declared } else { $declared.config }
            if ($configPath -notmatch '^[A-Za-z0-9_./-]{1,160}\.json$' -or $configPath -match '(^|/)\.{1,2}(/|$)') { continue }
            $configText = Read-GameAssetText '' $configPath $Archive 65536
            if (-not $configText) { continue }
            $config = ConvertFrom-Json -InputObject $configText
            $members = @($config.mixins) + @($config.client)
            $declaresOwner = $false
            foreach ($member in $members) {
                if ($member -isnot [string]) { continue }
                $declaredName = if ($config.package) { "$($config.package).$member" } else { $member }
                if ($declaredName.Replace('.','/') -ceq $owner) { $declaresOwner = $true; break }
            }
            if (-not $declaresOwner -or $config.refmap -notmatch '^[A-Za-z0-9_./-]{1,160}\.json$' -or
                $config.refmap -match '(^|/)\.{1,2}(/|$)') { continue }
            $refmapText = Read-GameAssetText '' $config.refmap $Archive 131072
            if (-not $refmapText) { continue }
            $refmap = ConvertFrom-Json -InputObject $refmapText
            $targets = $refmap.mappings.PSObject.Properties[$owner]
            if (-not $targets) { continue }
            foreach ($target in $targets.Value.PSObject.Properties) {
                if ($target.Value -isnot [string] -or
                    $target.Value -notmatch '^Lnet/minecraft/[A-Za-z0-9_$/]+;[A-Za-z0-9_$<>]+\([^\r\n|]{0,180}\)[A-Za-z0-9_/$;\[]+$') { continue }
                $selector = [regex]::Escape($target.Name)
                if ($Method -cmatch "(?: target |, )$selector(?= at |, |\])" -and
                    $resolved.Add($target.Value)) {
                    "Declared Mixin mapping: $($target.Name) -> $($target.Value) ($($config.refmap))"
                    if ($resolved.Count -ge 3) { return }
                }
            }
        }
    }
    function Get-ArchiveContent($Archive, [string]$Hash, [bool]$ExactMatch) {
        if ($Hash -and $archiveContentCache.ContainsKey($Hash)) {
            $archiveContentReuse.Hits++
            return $archiveContentCache[$Hash]
        }
        $digest = if (-not $ExactMatch) { [RainCheck.ArchiveIndicators]::ClassContentDigest($Archive,$compiledClassCounts,$maxFingerprintClasses) }
        $content = @{
            Duplicate = [RainCheck.ArchiveIndicators]::FindDuplicateCodeEntry($Archive, $modMetadataPaths)
            Digest = $digest
            ClassSet = @(if (-not $ExactMatch -and (-not $digest -or -not $compiledReferences.ContainsKey($digest))) { Get-MatchingClassSet $Archive })
            ClassMatches = $classPathIndex.Find($Archive)
        }
        if ($Hash -and $archiveContentCache.Count -lt 1024) { $archiveContentCache[$Hash] = $content }
        return $content
    }
    $multiReleaseByPath = @{}
    function Add-MultiReleaseEvidence($Archive, [string]$Path, [string]$Location, [string]$Root, [string[]]$OriginalHits) {
        $java = 0
        if ($Root) {
            $jvms = @($liveInstances.Values | Where-Object { -not $_.Invalid -and $_.Root -eq $Root })
            if ($jvms.Count -eq 1 -and $jvms[0].Runtime -match '^(?:1\.)?(\d+)(?:[.+_-]|$)') { $java = [int]$Matches[1] }
        }
        $views = [RainCheck.ArchiveIndicators]::AnalyzeMultiReleaseCode($Archive, $java)
        if (-not $views.Count) { return }
        $usable = @($views | Where-Object { $_.Java -gt 0 })
        $viewNames = @($usable | ForEach-Object { if ($_.Java -eq 8) { 'base' } else { "Java $($_.Java)+" } })
        $scope = if ($Location) { "Bundled $Location | " } else { '' }
        $context = if ($viewNames.Count) { "Views inspected: $($viewNames -join ', ')." } else { 'Effective class views unavailable.' }
        if ($java) { $context += " Linked instance reports Java $java. Loader selection and execution remain unverified." }
        else { $context += ' No Java version attributed to this archive.' }
        if (-not $multiReleaseByPath.ContainsKey($Path)) { $multiReleaseByPath[$Path] = [Collections.Generic.List[string]]::new() }
        $multiReleaseByPath[$Path].Add("Multi-release JAR | $scope$context")
        foreach ($view in $views) {
            if ($view.Java -lt 0 -or $view.Hits -match '^(?:LIMIT|SKIP|METHODLIMIT)(?:\||$)') {
                $issues.Add("Multi-release class inspection incomplete: $Path" + $(if ($Location) { " > $Location" }))
            }
            $label = if ($view.Java -eq 8) { 'base class view' } else { "Java $($view.Java)+ class view" }
            foreach ($hit in $view.Hits) {
                $kind,$class,$method = $hit.Split('|',3)
                if (-not $codeLabels.ContainsKey($kind) -or
                    ($hit -cin $OriginalHits -and $class -cnotlike 'META-INF/versions/*')) { continue }
                $origin = if ($Location) { "Bundled $Location > " } else { '' }
                $detail = "$class [$method]" -replace '[\p{C}|]', '_'
                $codeReview.Add("$($codeLabels[$kind]) | $origin$label > $detail | $Path")
            }
        }
    }
    function Inspect-NestedArchives($Archive, [string]$OuterPath, [string]$Prefix, [int]$Depth, $Budget, $DeclaredArchives,
        [int]$ReservedCount = 0, [long]$ReservedBytes = 0, [bool]$DeclaredChain = $true) {
        $pendingDeclared = [Collections.Generic.Dictionary[string,long]]::new([StringComparer]::Ordinal)
        $pendingBytes = [long]0
        foreach ($declaredPath in $DeclaredArchives) {
            $declaredEntry = $Archive.GetEntry($declaredPath)
            if (-not $declaredEntry) {
                [void]$incompleteDeclaredBundles.Add($OuterPath)
                $safeName = $declaredPath -replace '[\x00-\x1f|]', '_'
                $issues.Add("Loader-declared archive missing: $OuterPath > $Prefix$safeName")
            } elseif ($Depth -le 2 -and $declaredEntry.Length -le 16MB) {
                $pendingDeclared[$declaredPath] = $declaredEntry.Length
                $pendingBytes += $declaredEntry.Length
            }
        }
        foreach ($entry in [RainCheck.ArchiveIndicators]::PrioritizedBundles($Archive, $DeclaredArchives)) {
            $location = $Prefix + ($entry.FullName -replace '[\x00-\x1f|]', '_')
            $isDeclared = $DeclaredArchives.Contains($entry.FullName)
            if ($pendingDeclared.ContainsKey($entry.FullName)) {
                $pendingBytes -= $pendingDeclared[$entry.FullName]
                [void]$pendingDeclared.Remove($entry.FullName)
            }
            $entryLimit = if ($isDeclared -and $DeclaredChain) { 24 } else { 16 }
            if ($Depth -gt 2 -or ($Budget.Count + $ReservedCount) -ge $entryLimit -or $entry.Length -gt 16MB -or
                ($Budget.Bytes + $entry.Length + $ReservedBytes) -gt 64MB) {
                $issues.Add("Bundled archive skipped by inspection limits: $OuterPath > $location")
                if ($isDeclared) {
                    [void]$incompleteDeclaredBundles.Add($OuterPath)
                    $issues.Add("Loader-declared archive reached inspection limits: $OuterPath > $location")
                }
                continue
            }
            $Budget.Count++
            $Budget.Bytes += $entry.Length
            $memory = $null
            $nested = $null
            try {
                $memory = [RainCheck.ArchiveIndicators]::ReadBundledArchive($entry, $bundleReadBuffer)
                $nestedHash = [BitConverter]::ToString($sha256.ComputeHash($memory)).Replace('-', '')
                $memory.Position = 0
                $nested = [IO.Compression.ZipArchive]::new($memory, 'Read', $true)
                if ($nested.Entries.Count -gt 8000) { throw 'Nested entry limit.' }
                $Budget.Inspected++
                $content = Get-ArchiveContent $nested $nestedHash ($signatures.ContainsKey($nestedHash))
                $duplicate = $content.Duplicate
                if ($duplicate) {
                    $safeName = $duplicate -replace '[\x00-\x1f|]', '_'
                    $review.Add("Duplicate archive entries | Bundled $location > $safeName | $OuterPath")
                }
                $nestedDeclared = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                foreach ($meta in (Get-ModMetadataEntries $nested "$OuterPath > $location" ([bool]$duplicate))) {
                    $metadataPath = $meta.FullName
                    if ($meta.Length -gt 65536) { $issues.Add("Bundled mod metadata exceeds the read limit: $OuterPath > $location"); continue }
                    $reader = [IO.StreamReader]::new($meta.Open())
                    try {
                        $buffer = New-Object char[] 65537
                        $count = $reader.ReadBlock($buffer, 0, $buffer.Length)
                        if ($count -eq $buffer.Length) { throw 'Nested metadata exceeded the read limit.' }
                        $metadata = [string]::new($buffer, 0, $count)
                        $modIds = @(
                            if ($metadataPath -eq 'fabric.mod.json') {
                                $manifest = $metadata | ConvertFrom-Json
                                foreach ($child in $manifest.jars) {
                                    if ($child.file -is [string] -and $child.file) { [void]$nestedDeclared.Add($child.file) }
                                }
                                $manifest.id
                            }
                            elseif ($metadataPath -eq 'quilt.mod.json') {
                                $quilt = ($metadata | ConvertFrom-Json).quilt_loader
                                foreach ($child in $quilt.jars) { if ($child -is [string] -and $child) { [void]$nestedDeclared.Add($child) } }
                                $quilt.id
                            }
                            elseif ($metadataPath -eq 'META-INF/jarjar/metadata.json') {
                                foreach ($child in ($metadata | ConvertFrom-Json).jars) {
                                    if ($child.path -is [string] -and $child.path) { [void]$nestedDeclared.Add($child.path) }
                                }
                            }
                            elseif ($metadataPath -eq 'mcmod.info') {
                                $legacy = $metadata | ConvertFrom-Json
                                if ($legacy.modList) { $legacy = $legacy.modList }
                                foreach ($mod in $legacy) { $mod.modid }
                            } else {
                                foreach ($block in [regex]::Matches($metadata, '(?ms)^\s*\[\[mods\]\][^\r\n]*\r?\n(?<body>.*?)(?=^[ \t]*\[|\z)')) {
                                    $token = [regex]::Match($block.Groups['body'].Value, '(?m)^[ \t]*modId[ \t]*=[ \t]*["'']([a-z0-9_-]+)["'']')
                                    if ($token.Success) { $token.Groups[1].Value }
                                }
                            }
                        )
                        foreach ($rule in $catalog) {
                            if ($rule.Id -cin $modIds) { $review.Add("Bundled mod ID match | $($rule.Name) in $location | $OuterPath") }
                        }
                    } catch { $issues.Add("Bundled mod metadata unreadable: $OuterPath > $location") }
                    finally { $reader.Dispose() }
                }
                if ($signatures.ContainsKey($nestedHash)) {
                    $review.Add("Bundled exact hash match | $($signatures[$nestedHash].Name) in $location ($nestedHash) | $OuterPath")
                } else {
                    $digest = $content.Digest
                    if ($digest -and $compiledReferences.ContainsKey($digest)) {
                        $review.Add("Bundled class fingerprint match | $($compiledReferences[$digest].Name) in $location ($digest) | $OuterPath")
                    } else {
                        foreach ($match in $content.ClassSet) {
                            $review.Add("Bundled selected class match | $($match.Name) in $location | Classes SHA-256 $($match.Digest) | $($match.Paths -join ', ') | $OuterPath")
                        }
                    }
                }
                $publisherRelease = $publisherReleases[$nestedHash]
                if ($publisherRelease -and $publisherRelease.Bytes -eq $memory.Length) {
                    $verifiedPublisherFiles.Add("$($publisherRelease.Name) | https://modrinth.com/version/$($publisherRelease.Version) | $OuterPath > $location")
                }
                $nestedAnalysis = Get-CombatAnalysis $nested $nestedHash
                $nestedHits = $nestedAnalysis.Hits
                $hasNestedCodeHits = [bool]($nestedHits -match '^(?!SKIP|LIMIT|METHODLIMIT|STRINGARRAYINFO)')
                $inspectGraphMember = $Budget.Graph -and $DeclaredChain -and $isDeclared
                $verifiedFabric = ($hasNestedCodeHits -or $inspectGraphMember) -and (Test-FabricReference $nested $content)
                if ($hasNestedCodeHits -and $verifiedFabric) {
                    $verifiedLibraries.Add("Fabric API (verified upstream content) | $OuterPath > $location")
                } else {
                    if ($inspectGraphMember -and -not $verifiedFabric) {
                        $nestedAnalysis.AddToGraph($nested,$Budget.Graph,$location)
                    }
                    foreach ($hit in $nestedHits) {
                        $kind, $class, $method = $hit.Split('|', 3)
                        if ($kind -eq 'STRINGARRAYINFO') { continue }
                        $routine = if ($method) { " [$($method -replace '[\x00-\x1f|]', '_')]" } else { '' }
                        if ($codeLabels.ContainsKey($kind)) { $codeReview.Add("$($codeLabels[$kind]) | Bundled $location > $($class -replace '[\x00-\x1f|]', '_')$routine | $OuterPath") }
                        else { $issues.Add("Bundled bytecode inspection incomplete: $OuterPath > $location") }
                    }
                    Add-MultiReleaseEvidence $nested $OuterPath $location '' $nestedHits
                    $classMatches = $content.ClassMatches
                    for ($i = 0; $i -lt $catalog.Count; $i++) {
                        if (-not $classMatches[$i]) { continue }
                        $rule = $catalog[$i]
                        if ($rule.Id -eq 'liquidbounce' -and ($classMatches[$crossSineIndex] -or $classMatches[$meteorBounceIndex])) { continue }
                        if ($rule.Class) { $review.Add("Bundled client class indicator | $($rule.Name) in $location ($($rule.Class)) | $OuterPath") }
                        else { $review.Add("Bundled client package indicator | $($rule.Name) in $location | $OuterPath") }
                    }
                }
                Inspect-NestedArchives $nested $OuterPath "$location > " ($Depth + 1) $Budget $nestedDeclared `
                    ($ReservedCount + $pendingDeclared.Count) ($ReservedBytes + $pendingBytes) ($DeclaredChain -and $isDeclared)
            } catch {
                if ($isDeclared) {
                    [void]$incompleteDeclaredBundles.Add($OuterPath)
                    $issues.Add("Loader-declared archive could not be inspected: $OuterPath > $location")
                } else { $issues.Add("Bundled archive could not be inspected: $OuterPath > $location") }
            }
            finally {
                if ($nested) { $nested.Dispose() }
                if ($memory) { $memory.Dispose() }
            }
        }
    }
    foreach ($root in $roots) {
        Add-ScanFiles $root @('.jar', '.zip') $false $true
        Add-ScanFiles (Join-Path $root 'mods') @('.jar', '.zip', '.disabled') $true $true $false $root
        Add-ScanFiles (Join-Path $root 'versions') @('.jar', '.zip', '.disabled') $true $true
        Add-ScanFiles (Join-Path $root 'libraries/EMC') @('.jar', '.zip') $true $false -ProbeLooseJars
        Add-ScanFiles $root @('.exe', '.dll', '.msi', '.jar', '.zip', '.bin', '.disabled') $true $false (-not ($hasUnsizedStandalone -or $standaloneRuleset.Count)) -InspectArchives
    }
    foreach ($folder in @($DownloadsDirectory, [Environment]::GetFolderPath('DesktopDirectory')) | Where-Object { $_ -and -not $InspectJar } | Sort-Object -Unique) {
        Add-ScanFiles $folder @('.exe', '.dll', '.msi', '.jar', '.zip', '.bin', '.disabled') $true $false (-not ($hasUnsizedStandalone -or $standaloneRuleset.Count)) -ProbeLooseJars -InspectArchives
    }
    foreach ($path in $driveClientPaths) {
        if ($files.ContainsKey($path)) { continue }
        try {
            $file = Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if (-not $file.PSIsContainer -and -not ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                $archiveFile = $file.Name -match '\.(?:jar|zip)(?:\.disabled)?$'
                $files[$path] = [pscustomobject]@{ File = $file; Inspect = ($archiveFile -or $file.Name -match $knownArchiveNames); ModRoot = ''; UnexpectedExtension = $false; ProbeClasses = $archiveFile }
            }
        } catch { $issues.Add("Known-client candidate could not be read: $path") }
    }
    if ($InspectJar) {
        $files.Clear()
        $files[$jarToInspect.FullName] = [pscustomobject]@{ File=$jarToInspect; Inspect=$true; ModRoot=''; UnexpectedExtension=$false }
    }
    $manifestArchiveSources = @{}
    function Get-ManifestArchiveDependencies([IO.FileInfo]$File) {
        $stream = $null
        $archive = $null
        $reader = $null
        try {
            if ($File.Length -gt 512MB) { return }
            $stream = [IO.File]::OpenRead($File.FullName)
            $archive = [IO.Compression.ZipArchive]::new($stream, 'Read', $true)
            $entry = $archive.GetEntry('META-INF/MANIFEST.MF')
            if (-not $entry -or $entry.Length -gt 64KB) { return }
            $reader = [IO.StreamReader]::new($entry.Open())
            $characters = [char[]]::new(65537)
            $read = $reader.ReadBlock($characters,0,$characters.Length)
            if ($read -eq $characters.Length) { return }
            $manifest = [string]::new($characters,0,$read) -replace '\r\n?',"`n"
            $main = (($manifest -split "`n`n",2)[0]) -replace "`n ",''
            $headers = [regex]::Matches($main,'(?im)^Class-Path: (?<value>[^\r\n]+)$')
            if ($headers.Count -ne 1) { return }
            foreach ($value in ($headers[0].Groups['value'].Value -split ' +' | Select-Object -First 32)) {
                $relative = [uri]::UnescapeDataString($value)
                if ($relative -notmatch '^[^/\\:?#|<>"*\p{C}]+(?:/[^/\\:?#|<>"*\p{C}]+)*\.(?:jar|zip)$' -or
                    $relative -match '[. ]/') { continue }
                $parent = $File.Directory.FullName
                $segments = $relative.Split('/')
                foreach ($segment in ($segments | Select-Object -SkipLast 1)) {
                    $parent = Join-Path $parent $segment
                    $directory = Get-Item -LiteralPath $parent -ErrorAction SilentlyContinue
                    if (-not $directory -or -not $directory.PSIsContainer -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                        $parent = $null
                        break
                    }
                }
                if ($parent) { Join-Path $parent $segments[-1] }
            }
        } catch {} finally {
            if ($reader) { $reader.Dispose() }
            if ($archive) { $archive.Dispose() }
            if ($stream) { $stream.Dispose() }
        }
    }
    if (-not $InspectJar -and $javaArchivePaths.Count) {
        $manifestQueue = [Collections.Generic.Queue[object]]::new()
        foreach ($reference in ($javaArchivePaths.Values | Where-Object {
            $_.Role -in 'Classpath','Launch archive' -and $_.File.Extension -in '.jar','.zip'
        } | Sort-Object { $_.File.FullName })) { $manifestQueue.Enqueue($reference) }
        $checkedManifests = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        while ($manifestQueue.Count -and $checkedManifests.Count -lt 128 -and $manifestArchiveSources.Count -lt 128) {
            $reference = $manifestQueue.Dequeue()
            if (-not $checkedManifests.Add($reference.File.FullName)) { continue }
            foreach ($path in (Get-ManifestArchiveDependencies $reference.File)) {
                if ($manifestArchiveSources.Count -ge 128) { break }
                if ($manifestArchiveSources.ContainsKey($path) -or $path -eq $reference.File.FullName) { continue }
                $manifestArchiveSources[$path] = $reference.File.FullName
                if ($javaArchivePaths.ContainsKey($path)) { continue }
                $file = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
                if (-not $file -or $file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    [void]$javaPathNotes.Add("Manifest Class-Path archive unavailable: $path | declared by $($reference.File.FullName)")
                    continue
                }
                $dependency = [pscustomobject]@{ File=$file; Role='Manifest Class-Path'; Instance=$reference.Instance; AlreadyDiscovered=$false }
                $javaArchivePaths[$path] = $dependency
                $manifestQueue.Enqueue($dependency)
            }
        }
        if ($manifestQueue.Count -or $manifestArchiveSources.Count -ge 128) {
            [void]$javaPathNotes.Add('Manifest Class-Path inspection reached its limit.')
        }
    }
    foreach ($path in $javaArchivePaths.Keys) {
        if ($InspectJar) { break }
        $reference = $javaArchivePaths[$path]
        $inspect = $reference.File.Extension -in '.jar','.zip'
        if ($files.ContainsKey($path)) {
            $reference.AlreadyDiscovered = [bool]$files[$path].Inspect
            $files[$path].Inspect = $files[$path].Inspect -or $inspect
            if ($inspect -and -not $files[$path].ModRoot -and $reference.Instance -in $roots) { $files[$path].ModRoot = $reference.Instance }
        }
        else {
            $modRoot = if ($inspect -and $reference.Instance -in $roots) { $reference.Instance }
            $files[$path] = [pscustomobject]@{ File = $reference.File; Inspect = $inspect; ModRoot = $modRoot; UnexpectedExtension = $false }
        }
    }
    if (-not $InspectJar) {
    Show-ScanStatus 65 'Looking for macro scripts and profiles' -Stage
    $logitechStatus = 'Settings database absent'
    $icueChecked = 0
    $icueSkipped = 0
    $icueProfiles = @(foreach ($parent in @($env:APPDATA,$env:LOCALAPPDATA) | Where-Object { $_ }) {
        foreach ($version in 'CUE','CUE4','CUE5') { Join-Path $parent "Corsair/$version/profiles" }
    })
    if ($env:LOCALAPPDATA) {
        $logitechDirectory = Get-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'LGHUB') -Force -ErrorAction SilentlyContinue
        if ($logitechDirectory -and $logitechDirectory.PSIsContainer -and -not ($logitechDirectory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $logitechDatabase = Get-Item -LiteralPath (Join-Path $logitechDirectory.FullName 'settings.db') -Force -ErrorAction SilentlyContinue
            if ($logitechDatabase) {
                $logitechStatus = 'Settings database skipped because of size or file type'
                if (-not $logitechDatabase.PSIsContainer -and -not ($logitechDatabase.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $logitechDatabase.Length -le 32MB) {
                    try {
                        Initialize-CheckerSqlite
                        $documents = [RainCheck.SettingsDatabase]::LogitechSettings($logitechDatabase.FullName)
                        if (-not $documents.Count -or -not $documents[0]) { throw 'Settings payload is empty or exceeds the read limit.' }
                        $settings = ConvertFrom-Json -InputObject $documents[0] -ErrorAction Stop
                        if (-not $settings.cards -or $settings.cards.cards -isnot [array]) { throw 'Unsupported card format.' }
                        $cards = $settings.cards.cards
                        $assignments = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                        foreach ($profile in @($settings.profiles.profiles)) {
                            foreach ($assignment in @($profile.assignments)) {
                                if ($assignment.cardId -and $assignment.slotId) { [void]$assignments.Add([string]$assignment.cardId) }
                            }
                        }
                        $logitechStatus = 'Read macro cards'
                        if ($cards.Count -gt 4096) { $logitechStatus = 'Read first 4,096 macro cards' }
                        $matched = 0
                        for ($index = 0; $index -lt [Math]::Min($cards.Count,4096); $index++) {
                            $card = $cards[$index]
                            if ($card.attribute -cne 'MACRO_PLAYBACK' -or $card.macro.type -cne 'SEQUENCE') { continue }
                            $sequence = $card.macro.sequence
                            $steps = $sequence.simpleSequence.components
                            if ($steps -isnot [array] -or $steps.Count -lt 2 -or $steps.Count -gt 4096) { continue }
                            $keys = @($steps | Where-Object { $_.keyboard.isDown -is [bool] -and $_.keyboard.isDown }).Count
                            $buttons = @($steps | Where-Object { $_.mouse.button.isDown -is [bool] -and $_.mouse.button.isDown }).Count
                            $timed = $sequence.useDefaultDelay -eq $true -and $sequence.defaultDelay -is [ValueType] -and $sequence.defaultDelay -gt 0
                            if (-not $timed) {
                                $timed = [bool]($steps | Where-Object { $_.delay.durationMs -is [ValueType] -and $_.delay.durationMs -gt 0 } | Select-Object -First 1)
                            }
                            if (($keys + $buttons) -lt 2 -or -not $timed) { continue }
                            $assignmentStatus = if ($card.id -and $assignments.Contains([string]$card.id)) { 'assigned in a saved profile' } else { 'no saved profile assignment found' }
                            Add-MacroEvidence $logitechDatabase "Logitech G HUB macro card $($index + 1) | $keys key presses, $buttons mouse button presses, timed sequence | $assignmentStatus"
                            if (++$matched -eq 40) { $logitechStatus = 'Report limited to 40 matching cards'; break }
                        }
                    } catch { $logitechStatus = 'Settings could not be read in the supported format' }
                }
            }
        } elseif ($logitechDirectory) { $logitechStatus = 'Linked or invalid settings directory skipped' }
    }
    $macroFolders = @(
        $DownloadsDirectory
        [Environment]::GetFolderPath('DesktopDirectory')
        if ([Environment]::GetFolderPath('MyDocuments')) { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'AutoHotkey' }
        if ($env:APPDATA) { Join-Path $env:APPDATA 'MacroCreator'; Join-Path $env:APPDATA 'MacroGamer' }
        foreach ($root in $roots) { $root; Join-Path $root 'macros'; Join-Path $root 'config' }
    ) | Where-Object { $_ } | Sort-Object -Unique
    $macroCandidates = @(
        $driveMacroPaths
        foreach ($folder in $macroFolders) {
            try {
                if (Test-Path -LiteralPath $folder -PathType Container) {
                    Get-ChildItem -LiteralPath $folder -File -Force | Where-Object Extension -in '.ahk','.ahk2','.au3','.lua','.xml','.pmc','.mgi','.mg' | Select-Object -ExpandProperty FullName
                }
            } catch { $issues.Add("Macro scripts could not be listed: $folder") }
        }
    )
    $icuePaths = @(
        foreach ($folder in (@($macroFolders) + @($icueProfiles) | Sort-Object -Unique)) {
            try {
                $directory = Get-Item -LiteralPath $folder -Force -ErrorAction SilentlyContinue
                if (-not $directory -or -not $directory.PSIsContainer -or ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                if ($windowsHost -and [RainCheck.ArchiveIndicators]::LocalDirectoryTarget($directory.FullName) -ine $directory.FullName) { continue }
                Get-ChildItem -LiteralPath $directory.FullName -Filter '*.cueprofile' -File -Force |
                    Select-Object -First 41 -ExpandProperty FullName
            } catch { $icueSkipped++ }
        }
    ) | Sort-Object -Unique
    foreach ($profilePath in ($icuePaths | Select-Object -First 40)) {
        try {
            $icueFile = Get-Item -LiteralPath $profilePath -Force -ErrorAction Stop
            if ($icueFile.PSIsContainer -or $icueFile.Length -gt 2MB -or ($icueFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) { $icueSkipped++; continue }
            $icueMacroRows = @(Get-IcueProfileEvidence $icueFile)
            $icueChecked++
            foreach ($icueMacro in $icueMacroRows) { Add-MacroEvidence $icueFile $icueMacro }
        } catch { $icueSkipped++ }
    }
    $icueSkipped += [Math]::Max(0, @($icuePaths).Count - 40)
    # Mask strings and inline comments without changing positions used to recognize command arguments.
    $ahkIgnoredText = [regex]::new('"(?:\x60.|""|[^"\x60])*"|''(?:\x60.|''''|[^''\x60])*''|(?<!\S);.*$')
    $ahkInputPattern = [regex]::new('(?i)(?<![\w.$])(?<cmd>ControlClick|ControlSendText|ControlSend|MouseClick|Click|SendInput|SendEvent|SendPlay|SendText|Send)\b')
    $macroCandidates = @($macroCandidates | Sort-Object -Unique)
    $macroIndex = 0
    foreach ($scriptPath in $macroCandidates) {
        $macroIndex++
        Show-ScanStatus 65 "Checking macros | $macroIndex/$($macroCandidates.Count) files"
        try {
            $script = Get-Item -LiteralPath $scriptPath
            if ($script.Attributes -band [IO.FileAttributes]::ReparsePoint -or -not $macroFiles.Add($script.FullName)) { continue }
            if ($script.Length -gt 256KB) { $issues.Add("Macro script skipped above 256 KiB: $($script.FullName)"); continue }
            if ($script.Extension -in '.mgi','.mg') {
                if ((Split-Path -Leaf $script.DirectoryName) -eq 'MacroGamer') {
                    Add-MacroEvidence $script 'MacroGamer profile candidate (extension and location only; actions and binding unverified).'
                }
                continue
            }
            if ($script.Extension -eq '.pmc') {
                $details = @(Get-PuloverMacroDetails (Get-Content -LiteralPath $script.FullName -Raw) | Select-Object -First 3)
                if ($details.Count) { Add-MacroEvidence $script ($details -join ' / ') }
                continue
            }
            if ($script.Extension -ieq '.xml') {
                $settings = [Xml.XmlReaderSettings]::new()
                $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
                $settings.XmlResolver = $null
                $settings.MaxCharactersInDocument = 262144
                try {
                    $xml = [Xml.XmlReader]::Create($script.FullName, $settings)
                    try {
                        $document = [Xml.XmlDocument]::new()
                        $document.XmlResolver = $null
                        $document.Load($xml)
                        $razerEvents = $document.SelectNodes('/Macro[Name]/MacroEvents/MacroEvent')
                        $razerInputs = @($razerEvents | Where-Object { $_.SelectSingleNode('KeyEvent[Makecode and State] | MouseEvent[MouseButton or Button]') })
                        $razerDelay = $razerEvents | Where-Object { $_.SelectSingleNode('Delay[number(.) > 0]') } | Select-Object -First 1
                        if ($razerInputs.Count -ge 4 -and $razerDelay) {
                            $sequence = @($razerEvents | ForEach-Object {
                                if ($_.SelectSingleNode('KeyEvent[Makecode and State]')) { 'Key' }
                                elseif ($_.SelectSingleNode('MouseEvent[MouseButton or Button]')) { 'Mouse button' }
                                elseif ($_.SelectSingleNode('Delay[number(.) > 0]')) { 'Delay' }
                            } | Select-Object -First 10) -join ' -> '
                            Add-MacroEvidence $script "Razer Synapse saved sequence ($($razerInputs.Count) inputs): $sequence"
                        }
                        foreach ($profile in $document.SelectNodes("//*[local-name()='profile' and namespace-uri()='http://www.logitech.com/Cassandra/2010.1/Profile']")) {
                            foreach ($macro in $profile.SelectNodes(".//*[local-name()='macro']")) {
                                $steps = $macro.SelectNodes(".//*[local-name()='event' or local-name()='step' or local-name()='key' or local-name()='mousebutton']")
                                $delays = $macro.SelectNodes(".//*[local-name()='delay' or local-name()='pause' or @delay]")
                                if ($steps.Count -ge 2 -and $delays.Count) {
                                    Add-MacroEvidence $script 'Exported Logitech profile contains a macro with multiple recorded steps and timing.'
                                    break
                                }
                            }
                        }
                    } finally { $xml.Dispose() }
                } catch [Xml.XmlException] {}
                continue
            }
            $lines = [IO.File]::ReadAllLines($script.FullName)
            if ($script.Extension -ieq '.au3') {
                $details = Get-AutoItMacroEvidence $lines
                if ($details) { Add-MacroEvidence $script $details }
                continue
            }
            if ($script.Extension -ieq '.lua') {
                $eventLine = 0; $actionLine = 0; $scheduleLine = 0
                for ($line = 0; $line -lt $lines.Length; $line++) {
                    if ($lines[$line] -match '^\s*--') { continue }
                    if ($lines[$line] -match '^\s*function\s+OnEvent\s*\(' -and -not $eventLine) { $eventLine = $line + 1 }
                    if ($lines[$line] -match '\b(?:PressAndReleaseMouseButton|PressMouseButton|PressAndReleaseKey|PressKey)\s*\(' -and -not $actionLine) { $actionLine = $line + 1 }
                    if ($lines[$line] -match '^\s*(?:repeat\b|while\b|for\b)|\bSleep\s*\(' -and -not $scheduleLine) { $scheduleLine = $line + 1 }
                }
                if ($eventLine -and $actionLine -and $scheduleLine) {
                    Add-MacroEvidence $script "Logitech-style event, synthetic input, and timing or loop at lines $eventLine, $actionLine, and $scheduleLine"
                }
                continue
            }
            $repeat = 0; $click = 0; $keyboard = 0; $minecraftContext = 0; $hotkey = 0
            $actionLines = [Collections.Generic.List[int]]::new()
            $sequence = 0
            $inComment = $false
            for ($line = 0; $line -lt $lines.Length; $line++) {
                $statement = $lines[$line].Trim()
                if ($inComment) { if ($statement -match '\*/') { $inComment = $false }; continue }
                if ($statement.StartsWith('/*')) { $inComment = $statement -notmatch '\*/'; continue }
                if ($statement -match '^(?:;|/\*|\*)') { continue }
                if ($statement -match '^[~*$<>!^+#A-Za-z0-9 &_-]{1,80}::' -and -not $hotkey) { $hotkey = $line + 1 }
                $code = $ahkIgnoredText.Replace($statement, { param($span) ' ' * $span.Length })
                $actionCode = $code -replace '^[~*$<>!^+#A-Za-z0-9 &_-]{1,80}::\s*',''
                if ($actionCode -match '(?i)^\s*(?:SetTimer\s*[,(\s]|Loop\b|While\b)' -and -not $repeat) { $repeat = $line + 1 }
                $clickCommand = $false
                $sendCommand = $false
                foreach ($inputCall in $ahkInputPattern.Matches($code)) {
                    $before = $code.Substring(0,$inputCall.Index).TrimEnd()
                    if ($before.EndsWith('.')) { continue }
                    $after = $statement.Substring($inputCall.Index + $inputCall.Length)
                    $command = $inputCall.Groups['cmd'].Value
                    $isClick = $command -in 'Click','MouseClick','ControlClick'
                    # An invocation is followed by a call, a legacy comma, or a command-style argument.
                    $atStatementStart = $before -match '^(?:(?:[~*$<>!^+#A-Za-z0-9 &_-]{1,80}::\s*)?(?:(?:try|else)\s*)?)$'
                    $commandArgument = $atStatementStart -and $after -match '^\s+[\w"'']'
                    if ($after -notmatch '^\s*[(,]|^\s+["'']' -and -not $commandArgument -and
                        -not ($isClick -and $atStatementStart -and $after -match '^\s*(?:;.*)?$')) { continue }
                    if (-not $before -and $after -match '^\s*\([^()]*\)\s*\{') { continue }
                    if ($isClick) { $clickCommand = $true }
                    else {
                        $sendCommand = $true
                        if ($after -match '(?i)\{[LRM]Button\b') { $clickCommand = $true }
                    }
                }
                if ($clickCommand -and -not $click) { $click = $line + 1 }
                if ($sendCommand -and -not $keyboard) { $keyboard = $line + 1 }
                if ($clickCommand -or $sendCommand) { $actionLines.Add($line + 1) }
                if ($sendCommand -and ([regex]::Matches($statement, '\{[^{}]+\}').Count -ge 2 -or $statement -match '\{[^{}]+\s(?:[2-9]|[1-9][0-9]+)\}')) {
                    if (-not $sequence) { $sequence = $line + 1 }
                }
                if ($statement -match '(?i)^(?:#HotIf|#IfWinActive|#If)\b.*\b(?:Minecraft|Lunar Client|Prism Launcher)\b' -and -not $minecraftContext) { $minecraftContext = $line + 1 }
            }
            if ($repeat -and ($click -or $keyboard)) {
                $description = if ($click) { "Repeated-click indicators at lines $repeat and $click" } else { "Repeated-keyboard-input indicators at lines $repeat and $keyboard" }
                if ($minecraftContext) { $description += " | Minecraft window condition at line $minecraftContext" }
                Add-MacroEvidence $script $description
            } elseif ($hotkey -and ($actionLines.Count -ge 2 -or $sequence)) {
                $inputLines = if ($sequence) { [string]$sequence } else { $actionLines[0..1] -join ', ' }
                $description = "Hotkey definition at line $hotkey | Multiple synthetic input indicators at lines $inputLines"
                if ($minecraftContext) { $description += " | Minecraft window condition at line $minecraftContext" }
                Add-MacroEvidence $script $description
            } elseif ($minecraftContext -and ($click -or $keyboard)) {
                Add-MacroEvidence $script "Input command at line $([Math]::Max($click,$keyboard)) | Minecraft window condition at line $minecraftContext"
            }
        } catch { $issues.Add("Macro script could not be checked: $scriptPath") }
    }

    }

    function Test-PortableExecutable([IO.Stream]$Stream) {
        $reader = [IO.BinaryReader]::new($Stream,[Text.Encoding]::ASCII,$true)
        try {
            if ($Stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5A4D) { return $false }
            $Stream.Position = 60
            $offset = $reader.ReadInt32()
            if ($offset -lt 64 -or $offset -gt $Stream.Length - 26) { return $false }
            $Stream.Position = $offset
            if ($reader.ReadUInt32() -ne 0x4550 -or -not $reader.ReadUInt16()) { return $false }
            $sections = $reader.ReadUInt16()
            $Stream.Position += 12
            $optionalSize = $reader.ReadUInt16()
            $flags = $reader.ReadUInt16()
            $magic = $reader.ReadUInt16()
            if ($magic -notin 0x10B,0x20B) { return $false }
            $minimum = if ($magic -eq 0x10B) { 96 } else { 112 }
            ($flags -band 2) -ne 0 -and $sections -in 1..96 -and $optionalSize -ge $minimum -and
                ([long]$offset + 24 + $optionalSize + 40 * $sections) -le $Stream.Length
        } finally {
            $reader.Dispose()
            $Stream.Position = 0
        }
    }

    $logArchivePaths = @{}
    $missingLogArchives = @{}
    $logArchiveLimit = @{ Reached = $false }
    function Add-LogArchive([string]$Path, [string]$Root, [string]$Source, $At, [string]$Kind) {
        if ($files.ContainsKey($Path) -and $files[$Path].Inspect) {
            if ($Root -and -not $files[$Path].ModRoot) { $files[$Path].ModRoot = $Root }
            return $Path
        }
        if ($missingLogArchives.ContainsKey($Path)) {
            $previous = $missingLogArchives[$Path]
            if ($At -and (-not $previous.At -or $At -gt $previous.At)) {
                $missingLogArchives[$Path] = [pscustomobject]@{ Path=$Path; Source=$Source; At=$At; Kind=$Kind }
            }
            return
        }
        if ($logArchivePaths.ContainsKey($Path)) { return $logArchivePaths[$Path] }
        if ($logArchivePaths.Count + $missingLogArchives.Count -ge 512) {
            $logArchiveLimit.Reached = $true
            return
        }
        $archivePath = $Path
        if ($windowsHost) {
            $archivePath = [RainCheck.ArchiveIndicators]::LocalDirectoryTarget($Path)
            if ($archivePath) { $archivePath = Get-LocalJavaPath $archivePath }
        } elseif ($IsMacOS -and $Path -cmatch '^/(var|tmp)/') {
            $alias = '/' + $Matches[1]
            $expectedTarget = '/private' + $alias
            $target = [IO.Directory]::ResolveLinkTarget($alias, $true)
            if ($target -and $target.FullName -ceq $expectedTarget) {
                $archivePath = $expectedTarget + $Path.Substring($alias.Length)
            }
        }
        $file = if ($archivePath) { Get-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue }
        if (-not $file -or $file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $missingLogArchives[$Path] = [pscustomobject]@{ Path=$Path; Source=$Source; At=$At; Kind=$Kind }
            return
        }
        if (-not $windowsHost) {
            for ($parent = $file.Directory; $parent; $parent = $parent.Parent) {
                if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    $missingLogArchives[$Path] = [pscustomobject]@{ Path=$Path; Source=$Source; At=$At; Kind=$Kind }
                    return
                }
            }
        }
        if (-not $files.ContainsKey($archivePath)) {
            $files[$archivePath] = [pscustomobject]@{ File=$file; Inspect=$true; ModRoot=$Root; UnexpectedExtension=$false }
        } else {
            $files[$archivePath].Inspect = $true
            if ($Root -and -not $files[$archivePath].ModRoot) { $files[$archivePath].ModRoot = $Root }
        }
        $logArchivePaths[$Path] = $archivePath
        $archivePath
    }
    Start-ScanPhase 'Read mod launch logs'
    if (-not $InspectJar) { Show-ScanStatus 65 'Reading Minecraft launch logs' -Stage }
    $jvmArchiveLoads = @{}
    $jvmLiveLoads = @{}
    $jvmMatchLoads = @{}
    $jvmLogStatus = $null
    $jvmInputs = @(if (-not $InspectJar) {if ($JvmClassLog) { $JvmClassLog }; $declaredJvmLogs.Keys | Sort-Object })
    $jvmInputs = @($jvmInputs | Select-Object -Unique)
    $legacyClassLine = [regex]::new('^\[Loaded (?<class>[\w.$/]+) from (?<source>(?:jar:)?file:/[^\r\n]+)\]$')
    if (-not $InspectJar) { $jvmInputs += @(foreach ($root in $roots) {
        foreach ($relative in 'launcher_log.txt','logs/latest.log','logs/fml-client-latest.log','logs/debug.log') {
            $candidateLog = Join-Path $root $relative
            if ($candidateLog -in $jvmInputs) { continue }
            try {
                $item = Get-Item -LiteralPath $candidateLog -ErrorAction SilentlyContinue
                if (-not $item -or $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                $probe = [IO.StreamReader]::new([IO.File]::Open($candidateLog,'Open','Read','ReadWrite, Delete'))
                try {
                    for ($i = 0; $i -lt 256 -and $null -ne ($line = $probe.ReadLine()); $i++) {
                        if ($line.Length -le 4096 -and $line -cmatch '^\[Loaded [\w.$/]+ from .+\]$') { $candidateLog; break }
                    }
                } finally { $probe.Dispose() }
            } catch {}
        }
    }) }
    if ($jvmInputs.Count) {
        $classLine = [regex]::new('^(?<decorators>(?:\[[^\]\r\n]{1,80}\]){1,10})\s+(?<class>[\w.$/]+)\s+source:\s+(?<source>(?:jar:)?file:/.*)$')
        $readFiles = 0; $unavailable = 0; $readLines = 0; $limited = $false
        $jvmSourcePaths = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        foreach ($inputPath in ($jvmInputs | Select-Object -First 8)) {
            try {
                $inputLog = Get-Item -LiteralPath $inputPath -ErrorAction Stop
                if ($inputLog.PSIsContainer -or ($inputLog.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $inputLog.Length -gt 64MB) {
                    throw 'JVM class log exceeds inspection limits.'
                }
                $bindings = $declaredJvmLogs[$inputLog.FullName]
                $instance = if ($bindings.Count -eq 1) { $liveInstances[($bindings.Keys | Select-Object -First 1)].Root }
                $inputStream = [IO.File]::Open($inputLog.FullName,'Open','Read','ReadWrite, Delete')
                $reader = [IO.StreamReader]::new($inputStream)
                try {
                    $number = 0
                    while ($number -lt 300000 -and $null -ne ($line = $reader.ReadLine())) {
                        $number++
                        if ($line.Length -gt 4096) { continue }
                        $legacy = $line.StartsWith('[Loaded ', [StringComparison]::Ordinal)
                        $entry = if ($legacy) { $legacyClassLine.Match($line) } else { $classLine.Match($line) }
                        if (-not $entry.Success -or (-not $legacy -and -not $entry.Groups['decorators'].Value.Contains('[class,load]'))) { continue }
                        $archiveSource = $entry.Groups['source'].Value
                        if ($jvmSourcePaths.ContainsKey($archiveSource)) {
                            $path = $jvmSourcePaths[$archiveSource]
                        } else {
                            $path = Get-ArchiveEvidencePath $archiveSource
                            if ($jvmSourcePaths.Count -lt 4096) { $jvmSourcePaths[$archiveSource] = $path }
                        }
                        if (-not $path) { continue }
                        $at = $null
                        $processId = 0
                        $numericTags = 0
                        foreach ($tag in [regex]::Matches($entry.Groups['decorators'].Value,'\[([^\]]+)\]')) {
                            $value = $tag.Groups[1].Value
                            $stamp = [datetimeoffset]::MinValue
                            if ($value -match '^\d{4}-\d{2}-\d{2}T.*(?:Z|[+-]\d{2}:?\d{2})$' -and [datetimeoffset]::TryParse($value,$dateCulture,'None',[ref]$stamp)) { $at=$stamp.LocalDateTime }
                            elseif ($value -match '^\d{1,10}$') { $numericTags++; [void][int]::TryParse($value,[ref]$processId) }
                        }
                        $declared = $false
                        if ($legacy) { $processId = 0 }
                        elseif ($bindings) {
                            if ($numericTags -eq 1 -and $bindings.ContainsKey($processId)) { $declared = $true }
                            elseif (-not $numericTags -and $bindings.Count -eq 1) {
                                $processId = [int]($bindings.Keys | Select-Object -First 1)
                                $declared = $true
                            } else { $processId = 0 }
                        } elseif ($numericTags -ne 1) { $processId = 0 }
                        $row = [pscustomobject]@{
                            At=$at; Pid=$processId; Class=$entry.Groups['class'].Value
                            Source="$($inputLog.FullName):$number"; DeclaredByPid=$declared; Legacy=$legacy
                        }
                        $path = Add-LogArchive $path $instance $row.Source $at 'JVM class load'
                        if (-not $path) { continue }
                        if (-not $jvmArchiveLoads.ContainsKey($path) -or ($at -and (-not $jvmArchiveLoads[$path].At -or $at -gt $jvmArchiveLoads[$path].At))) { $jvmArchiveLoads[$path] = $row }
                        if ($at -and $processId -and $liveInstances.ContainsKey($processId)) {
                            $game = $liveInstances[$processId]
                            if ($game.Invalid -or -not $game.Start -or $at -lt $game.Start -or $at -gt $game.Observed.AddSeconds(1)) { continue }
                            $key = "$processId|$path"
                            if (-not $jvmLiveLoads[$key] -or $at -gt $jvmLiveLoads[$key].At) { $jvmLiveLoads[$key] = $row }
                            if ($at -ge $sessionEvidenceStart) {
                                $second = ([datetimeoffset]$at).ToUnixTimeSeconds()
                                $matchKey = "$key|$second"
                                if (-not $jvmMatchLoads.ContainsKey($matchKey)) {
                                    if ($jvmMatchLoads.Count -lt 4096) {
                                        $jvmMatchLoads[$matchKey] = [pscustomobject]@{ Path=$path; Load=$row }
                                    } else { $matchJvmLimited = $true }
                                } elseif ($at -lt $jvmMatchLoads[$matchKey].Load.At) {
                                    $jvmMatchLoads[$matchKey].Load = $row
                                }
                            }
                        }
                    }
                    $readFiles++
                    $readLines += $number
                    if ($number -eq 300000 -and $reader.Peek() -ge 0) { $limited = $true }
                } finally { $reader.Dispose() }
            } catch { $unavailable++ }
        }
        $jvmLogStatus = "Read $readLines lines across $readFiles logs."
        if ($limited -or $jvmInputs.Count -gt 8) { $jvmLogStatus += ' Log inspection limit reached.' }
        if ($unavailable) { $jvmLogStatus += " Unavailable or outside limits: $unavailable logs." }
    }
    $launchLogFolders = 0
    $banRecords = @{}
    $banComponentReader = [Func[string,string]]{ param([string]$json) Read-BanTextComponent $json }
    # The reader accounts for UTF-16 code units, so this covers about 8 GiB of typical game log text.
    $banRemaining = 16GB
    $banFiles = 0
    $banFullFiles = 0
    $banLimitedFiles = 0
    $banSkippedFiles = 0
    $banUnreadable = 0
    $banRecordLimit = $false
    $dynamicAgentEvidence = [Collections.Generic.List[string]]::new()
    $modOriginPattern = [regex]::new('^\[[^\]\r\n]{1,50}\] \[[^\]\r\n]{1,120}\] \[[\w.$]*(?:ModFileInfo|ModFileParser|ModDiscoverer)/LOADING\]: Found valid mod file (?<file>.+?\.(?:jar|zip))"? with \{(?<ids>[a-z0-9_, \-]+)\} mods\b', 'IgnoreCase')
    $originPathCache = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($folder in $logDirectories) {
        if ($InspectJar) { break }
        $launchLogFolders++
        $logProgress = 65 + [int][Math]::Floor(10 * ($launchLogFolders - 1) / $logDirectories.Count)
        Show-ScanStatus $logProgress "Matching launch logs | $launchLogFolders/$($logDirectories.Count) folders"
        if (-not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
        $root = Split-Path -Parent $folder
        try {
            $logs = @(Get-ChildItem -LiteralPath $folder -File | Where-Object {
                $_.Name -in 'latest.log','debug.log' -or $_.Name -match '^\d{4}-\d{2}-\d{2}-\d+\.log\.gz$'
            } | Sort-Object -Property @{Expression={$_.Name -in 'latest.log','debug.log'};Descending=$true},@{Expression={$_.Name};Descending=$true})
        } catch {
            $banUnreadable++
            $issues.Add("Launch log directory could not be read: $folder")
            continue
        }
        foreach ($log in $logs) {
            $inputFile = $null
            $stream = $null
            $reader = $null
            $banReader = $null
            try {
                if ($banRemaining -gt 0) {
                    $banReader = [RainCheck.ArchiveIndicators+BanLogReader]::new([Math]::Min(2GB,$banRemaining),$banComponentReader)
                } else { $banSkippedFiles++ }
                $inputFile = [IO.File]::Open($log.FullName, 'Open', 'Read', 'ReadWrite, Delete')
                $stream = $inputFile
                if ($log.Extension -eq '.gz') { $stream = [IO.Compression.GZipStream]::new($inputFile, [IO.Compression.CompressionMode]::Decompress, $true) }
                $reader = [IO.StreamReader]::new($stream)
                $lineNumber = 0
                $listing = $false
                $lunar = $false
                $seenAt = [datetime]::MinValue
                $dateSource = ''
                $isLatestLog = $log.Name -ieq 'latest.log'
                $originLog = $log.Name -in 'latest.log','debug.log' -or $log.Name -match '^\d{4}-\d{2}-\d{2}.*\.log\.gz$'
                $completeResourceListing = $false
                $readListings = $log.Name -ne 'debug.log'
                $shareAccounts = $Combined -and $readListings -and $sharedAccountLogs.Count -lt 16000 -and $sharedAccountLogLines -lt 32768
                $launchReader = [RainCheck.ArchiveIndicators+LaunchLogReader]::new($reader, $shareAccounts, $banReader)
                while ($null -ne ($line = $launchReader.ReadModLine($listing, ($readListings -and -not $completeResourceListing), $originLog, ($dynamicAgentEvidence.Count -lt 30)))) {
                    $lineNumber = $launchReader.LineNumber
                    if ($line.Length -le 4096 -and $dynamicAgentEvidence.Count -lt 30 -and $line.Contains('agent has been loaded dynamically')) {
                        $warning = [regex]::Match($line,'^(?:\[(?<time>\d{2}:\d{2}:\d{2})\] \[[^\]\r\n]{1,100}\]: )?WARNING: A (?<kind>Java|JVM TI) agent has been loaded dynamically \((?<path>[^|\x00-\x1f]{1,2048})\)\s*$')
                        if ($warning.Success) {
                            $value = $warning.Groups['path'].Value
                            $agentPath = Get-ArchiveEvidencePath $value
                            if (-not $agentPath) { $agentPath = Get-LocalJavaPath $value }
                            $location = if ($agentPath) { $agentPath } else { 'Agent path unavailable' }
                            $time = if ($warning.Groups['time'].Success) { "log time $($warning.Groups['time'].Value)" } else { 'time unavailable' }
                            $dynamicAgentEvidence.Add("$($warning.Groups['kind'].Value) dynamic-agent warning | $location | $time | $($log.FullName):$lineNumber")
                        }
                    }

                    if ($originLog -and $line.Contains('Found valid mod file ')) {
                        $origin = $modOriginPattern.Match($line)
                        if ($origin.Success) {
                            $originSource = $origin.Groups['file'].Value
                            $originPath = $null
                            if (-not ($windowsHost -and $originPathCache.TryGetValue($originSource, [ref]$originPath))) {
                                $originPath = Get-ArchiveEvidencePath $originSource
                                if ($windowsHost -and $originPathCache.Count -lt 8192) { $originPathCache[$originSource] = $originPath }
                            }
                            if ($originPath) {
                                $clock = [regex]::Match($line,'^\[(?:(?<date>\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?(?<time>\d{2}:\d{2}:\d{2})(?:[.,]\d+)?\]')
                                $at = $null
                                $dateOrigin = 'date estimated from the log file'
                                if ($clock.Success) {
                                    $day = $log.LastWriteTime.Date
                                    $recordedDay = [datetime]::MinValue
                                    if ([datetime]::TryParseExact($clock.Groups['date'].Value,$dateFormats,$dateCulture,'None',[ref]$recordedDay)) {
                                        $day = $recordedDay
                                        $dateOrigin = 'log timestamp'
                                    } elseif ($log.Extension -eq '.gz' -and
                                        [datetime]::TryParseExact($log.Name.Substring(0,10),'yyyy-MM-dd',$dateCulture,'None',[ref]$recordedDay)) {
                                        $day = $recordedDay
                                        $dateOrigin = 'archive date'
                                    }
                                    $timeOfDay = [timespan]::Zero
                                    if ([timespan]::TryParseExact($clock.Groups['time'].Value,'hh\:mm\:ss',$dateCulture,[ref]$timeOfDay)) { $at = $day.Add($timeOfDay) }
                                }
                                $originPath = Add-LogArchive $originPath $root "$($log.FullName):$lineNumber" $at 'Loader discovery'
                                if (-not $originPath) { continue }
                                foreach ($id in ($origin.Groups['ids'].Value -split ',\s*')) {
                                    if ($id -cnotmatch '^[a-z0-9_-]{1,100}$') { continue }
                                    $key = "$root|$id|$originPath"
                                    $record = [pscustomobject]@{ Source="$($log.FullName):$lineNumber"; At=$at; DateSource=$dateOrigin; Path=$originPath; Id=$id }
                                    $previous = $modOriginRecords[$key]
                                    if (-not $previous -or ($at -and (-not $previous.At -or $at -gt $previous.At))) {
                                        $modOriginRecords[$key] = $record
                                    }
                                    $pathKey = "$root|$originPath"
                                    $priorPathRecord = $modOriginsByPath[$pathKey]
                                    if (-not $priorPathRecord -or ($at -and (-not $priorPathRecord.At -or $at -gt $priorPathRecord.At))) {
                                        $modOriginsByPath[$pathKey] = $record
                                    }
                                    if ($isLatestLog -and $at -and (-not $latestModOrigins[$key] -or $at -gt $latestModOrigins[$key].At)) {
                                        $latestModOrigins[$key] = $record
                                        $idKey = "$root|$id"
                                        if (-not $latestOriginPathsById.ContainsKey($idKey)) { $latestOriginPathsById[$idKey] = @{} }
                                        $latestOriginPathsById[$idKey][$originPath] = $record
                                    }
                                }
                            }
                        }
                    }
                    if ($log.Name -eq 'debug.log' -or $completeResourceListing) { continue }
                    if ($line.Contains('Reloading ResourceManager: ') -and $line -match '^\[(?:(?<date>\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?(?<time>\d{2}:\d{2}:\d{2})(?:\.\d+)?\] \[(?:main|Render thread|Client thread)/INFO\]: Reloading ResourceManager: (?<ids>.+)$') {
                        $ids = $Matches['ids']
                        $time = $Matches['time']
                        $date = [datetime]::MinValue
                        $dateSource = 'log timestamp'
                        if (-not [datetime]::TryParseExact([string]$Matches['date'], $dateFormats, $dateCulture, 'None', [ref]$date)) {
                            if ($log.Extension -eq '.gz' -and [datetime]::TryParseExact($log.Name.Substring(0,10), 'yyyy-MM-dd', $dateCulture, 'None', [ref]$date)) {
                                $dateSource = 'archive date'
                            } else {
                                $date = $log.LastWriteTime.Date
                                $dateSource = 'estimated from file date'
                            }
                        }
                        $resourceTime = $date.Add([timespan]::ParseExact($time, 'hh\:mm\:ss', $dateCulture))
                        if ($isLatestLog) { $latestLogListings[$root] = $log.FullName }
                        $source = "$($log.FullName):$lineNumber"
                        foreach ($modId in [RainCheck.ArchiveIndicators+LaunchLogReader]::ReadResourceIds($ids)) {
                            $key = "$root|$modId"
                            $latestNeeded = $isLatestLog -and -not $latestLogRecords.ContainsKey($key)
                            $existing = $loaderRecords[$key]
                            $historyNeeded = -not ($existing -and ($existing.SeenAt -ge $resourceTime -or ($existing.Kind -eq 'Loader' -and $existing.File -eq $log.FullName)))
                            if (-not ($latestNeeded -or $historyNeeded)) { continue }
                            $record = [pscustomobject]@{ Id = $modId; SeenAt = $resourceTime; DateSource = $dateSource; Source = $source; File = $log.FullName; Kind = 'Resource manager' }
                            if ($latestNeeded) { $latestLogRecords[$key] = $record }
                            if ($historyNeeded) { $loaderRecords[$key] = $record }
                        }
                        $completeResourceListing = $true
                        continue
                    }
                    if ($line.Contains(' mods:') -and $line -match '^\[(?:(?<date>\d{4}-\d{2}-\d{2}|\d{2}[A-Za-z]{3}\d{4}) )?(?<time>\d{2}:\d{2}:\d{2})(?:\.\d+)?\] (?:\[main/INFO\]: Loading \d+ mods:|\[[^]]+/INFO\]: \[STDOUT\]: \[\d{2}:\d{2}:\d{2}\] \[Ichor\+Fabric/[^]]+/INFO\] Loading \d+ external mods:)\s*$') {
                        $lunar = $line.Contains('Ichor+Fabric/')
                        $date = [datetime]::MinValue
                        $time = $Matches['time']
                        $dateSource = 'log timestamp'
                        if (-not [datetime]::TryParseExact([string]$Matches['date'], $dateFormats, $dateCulture, 'None', [ref]$date)) {
                            if ($log.Extension -eq '.gz' -and [datetime]::TryParseExact($log.Name.Substring(0,10), 'yyyy-MM-dd', $dateCulture, 'None', [ref]$date)) {
                                $dateSource = 'archive date'
                            } else {
                                $date = $log.LastWriteTime.Date
                                $dateSource = 'estimated from file date'
                            }
                        }
                        $seenAt = $date.Add([timespan]::ParseExact($time, 'hh\:mm\:ss', $dateCulture))
                        $listing = $true
                        continue
                    }
                    if (-not $listing) { continue }
                    $entry = if ($lunar) {
                        [regex]::Match($line, '^\[\d{2}:\d{2}:\d{2}\] \[[^]]+/INFO\]: \[STDOUT\]: \[\d{2}:\d{2}:\d{2}\] \[Ichor\+Fabric/[^]]+/INFO\]\s+[-|\\]+\s+([a-z0-9_-]+)\s+\S+')
                    } else { [regex]::Match($line, '^\s*[-|\\]+\s+([a-z0-9_-]+)\s+\S+') }
                    if (-not $entry.Success) { $listing = $false; continue }
                    if ($isLatestLog) { $latestLogListings[$root] = $log.FullName }
                    $modId = $entry.Groups[1].Value
                    $key = "$root|$modId"
                    $record = [pscustomobject]@{ Id = $modId; SeenAt = $seenAt; DateSource = $dateSource; Source = "$($log.FullName):$lineNumber"; File = $log.FullName; Kind = 'Loader' }
                    if ($isLatestLog) { $latestLogRecords[$key] = $record }
                    if (-not $loaderRecords.ContainsKey($key) -or $seenAt -gt $loaderRecords[$key].SeenAt) {
                        $loaderRecords[$key] = $record
                    }
                }
                if ($isLatestLog -and -not $completeResourceListing -and $launchReader.LineNumber -ge 2000 -and $reader.Peek() -ge 0) {
                    $latestLogLimits[$root] = $log.FullName
                    $issues.Add("Latest launch log reached the 2,000-line inspection limit: $($log.FullName)")
                }
                $accountLines = $launchReader.AccountLines
                if ($null -ne $accountLines -and $sharedAccountLogLines + $accountLines.Count -le 32768) {
                    $snapshot = [IO.FileInfo]::new($log.FullName)
                    if ($snapshot.Exists -and $snapshot.Length -eq $log.Length -and
                        $snapshot.LastWriteTimeUtc -eq $log.LastWriteTimeUtc -and $snapshot.CreationTimeUtc -eq $log.CreationTimeUtc) {
                        $sharedAccountLogs[$log.FullName] = @{ File = $log; Lines = $accountLines }
                        $sharedAccountLogLines += $accountLines.Count
                    }
                }
                if ($banReader) {
                    $banReader.ReadRemaining($reader,$launchReader.LineNumber)
                    if (-not $banReader.Limited) { $banFullFiles++ }
                }
            } catch {
                $issues.Add("Launch log could not be read: $($log.FullName)")
                if ($banReader) { $banUnreadable++ }
            }
            finally {
                if ($banReader) {
                    $banFiles++
                    $banRemaining -= $banReader.Used
                    if ($banReader.Limited) { $banLimitedFiles++ }
                    if ($banReader.RecordsLimited) { $banRecordLimit = $true }
                    foreach ($entry in $banReader.Records) {
                        $at = [datetime]::MinValue
                        $dateSource = 'log timestamp'
                        if (-not [datetime]::TryParseExact($entry.Time,[string[]]@('yyyy-MM-dd HH:mm:ss','ddMMMyyyy HH:mm:ss'),$dateCulture,'None',[ref]$at)) {
                            $day = $log.LastWriteTime.Date
                            $dateSource = 'estimated from file date'
                            if ($log.Name -match '^\d{4}-\d{2}-\d{2}' -and
                                [datetime]::TryParseExact($Matches[0],'yyyy-MM-dd',$dateCulture,'None',[ref]$at)) {
                                $day = $at
                                $dateSource = 'archive date'
                            }
                            $banClock = [timespan]::Zero
                            if ([timespan]::TryParseExact($entry.Time,'hh\:mm\:ss',$dateCulture,[ref]$banClock)) { $at = $day.Add($banClock) }
                            else { $at = [datetime]::MinValue }
                        }
                        $sourceReference = "$($log.FullName):$($entry.Line)"
                        # Cross-instance matches require a dated source, known server, and matching archive position.
                        $copyKey = if ($entry.Host -and $at -ne [datetime]::MinValue -and $dateSource -ne 'estimated from file date') {
                            "$($entry.Host.ToLowerInvariant())|$($at.Ticks)|$($log.Name.ToLowerInvariant())|$($entry.Line)|$($entry.ChatNotice)|$($entry.Text)"
                        }
                        $key = "$root|$($entry.Host)|$($at.Ticks)|$($entry.Text)"
                        if ($banRecords.ContainsKey($key)) {
                            $matchingBan = $banRecords[$key]
                            if ($matchingBan.Debug -and $log.Name -ne 'debug.log') {
                                $matchingBan.Debug = $false
                                $matchingBan.Source = $sourceReference
                                $matchingBan.CopyKey = $copyKey
                                $matchingBan.Message = $entry.Message
                                $matchingBan.ChatNotice = $entry.ChatNotice
                            }
                        } else {
                            if ($banRecords.Count -ge 2048) { $banRecordLimit = $true; break }
                            $stamp = if ($at -eq [datetime]::MinValue) { 'Time unavailable' } else { "$(Format-LocalTimestamp $at) ($dateSource)" }
                            $matchingBan = [pscustomobject]@{
                                Server = Get-BanServerLabel $entry.Host
                                Reason = $entry.Text
                                Message = $entry.Message
                                Time = $stamp
                                At = $at
                                Source = $sourceReference
                                CopyKey = $copyKey
                                OtherSources = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                                ChatNotice = $entry.ChatNotice
                                Debug = $log.Name -eq 'debug.log'
                                AccountSources = @{}
                            }
                            $banRecords[$key] = $matchingBan
                        }
                        if ($entry.Account -and -not $matchingBan.AccountSources.ContainsKey($entry.Account.Ign)) {
                            $matchingBan.AccountSources[$entry.Account.Ign] = "$($log.FullName):$($entry.Account.Line)"
                        }
                    }
                }
                if ($reader) { $reader.Dispose() }
                if ($stream -and $stream -ne $inputFile) { $stream.Dispose() }
                if ($inputFile) { $inputFile.Dispose() }
            }
        }
    }
    $htmlBanRows = @(Merge-BanLogCopies $banRecords.Values | Sort-Object @{Expression='At';Descending=$true},Source)
    $banRows = @($htmlBanRows | Select-Object -First 20)
    $banCoverage = if ($htmlBanRows.Count) { "$($htmlBanRows.Count) ban messages across $banFiles logs checked." }
        else { "No ban messages found in the $banFiles logs checked." }
    if ($banLimitedFiles -or $banSkippedFiles -or $banUnreadable -or $banRecordLimit) {
        $banCoverage += " Incomplete coverage ($banLimitedFiles logs limited, $banSkippedFiles skipped, $banUnreadable read failures)."
        if ($banRecordLimit) { $banCoverage += ' Finding limit reached.' }
    }
    $htmlBanCoverage = "$($htmlBanRows.Count) retained ban messages. Logs: $banFullFiles fully read | $banLimitedFiles partially read | $banSkippedFiles skipped | $banUnreadable read failures."
    if ($banLimitedFiles -or $banSkippedFiles -or $banUnreadable -or $banRecordLimit) { $htmlBanCoverage += ' Incomplete coverage.' }
    if ($banRecordLimit) { $htmlBanCoverage += ' Ban record limit reached.' }
    if (-not ($banFullFiles -or $banLimitedFiles)) { $htmlBanCoverage = "No ban log was readable within scan limits. $htmlBanCoverage" }
    $banReport = @(
        'Bans'
        '----'
        if ($htmlBanRows.Count -gt $banRows.Count) { "$banCoverage Showing the latest $($banRows.Count)." } else { $banCoverage }
        foreach ($ban in $banRows) {
            "$($ban.Server) | $($ban.Time)"
            "  $(Format-BanAccount $ban)"
            "  Reason: $($ban.Reason)"
            $kind = if ($ban.ChatNotice) { 'System chat notice' } else { 'Disconnect record' }
            "  Source: $($ban.Source) | $kind"
            foreach ($source in ($ban.OtherSources | Sort-Object)) { "  Copy: $source" }
        }
        if ($banRows.Count) { 'Messages describe past log records. Current ban status is unknown.' }
        ''
    )
    if ($logArchiveLimit.Reached) { $issues.Add('Log-referenced archive inspection reached the 512-path limit.') }
    Start-ScanPhase 'Inspect mods and tools'
    $releaseSnapshots = @{}
    $onlineReleaseLookup = -not ($Offline -or ($NoModrinth -and $NoMegabase))
    $combatCache = @{}
    $combatCacheStats = @{ Bytes = [long]0; Methods = 0; Hits = 0 }
    function Get-CombatAnalysis($Archive, [string]$Hash, $PreparedAnalysis) {
        if ($Hash -and $combatCache.ContainsKey($Hash)) {
            $combatCacheStats.Hits++
            return $combatCache[$Hash]
        }
        $analysis = if ($PreparedAnalysis) { $PreparedAnalysis } else { [RainCheck.ArchiveIndicators]::AnalyzeCombatCode($Archive) }
        if ($Hash -and $combatCache.Count -lt 64 -and
            $combatCacheStats.Bytes + $analysis.DecodedBytes -le 64MB -and
            $combatCacheStats.Methods + $analysis.MethodCount -le 40000) {
            $combatCache[$Hash] = $analysis
            $combatCacheStats.Bytes += $analysis.DecodedBytes
            $combatCacheStats.Methods += $analysis.MethodCount
        }
        return $analysis
    }

    $archiveLengths = @{}
    foreach ($candidate in $files.Values) {
        if ($candidate.Inspect) { $archiveLengths[$candidate.File.Length]++ }
    }
    Show-ScanStatus 76 "Checking mods and tools | $($files.Count) files" -Stage
    $diagnosticHash = $null
    $diagnosticOpened = $false
    $diagnosticInputIssue = ''
    $sortedCandidates = @($files.Values | Sort-Object { $_.File.FullName })
    $archiveJobs = @{}
    $queuedRepeatedLengths = [Collections.Generic.HashSet[long]]::new()
    $queueIndex = 0
    $bundleReadBuffer = [byte[]]::new(8192)
    $modMetadataBuffer = [char[]]::new(131073)
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        for ($position = 0; $position -lt $sortedCandidates.Count; $position++) {
            $candidate = $sortedCandidates[$position]
            $index = $position + 1
            if ($ArchiveWorkers -gt 1) {
                while ($archiveJobs.Count -lt $ArchiveWorkers -and $queueIndex -lt $sortedCandidates.Count) {
                    $queued = $sortedCandidates[$queueIndex++]
                    $queuedFile = $queued.File
                    if (-not $queued.Inspect -or $queuedFile.Length -gt 512MB -or
                        $libraryHashes[[string]$queuedFile.Length] -or
                        $publisherSizes.Contains($queuedFile.Length) -or $queuedFile.Directory.Parent.Name -eq 'versions') { continue }
                    $repeatedLength = $archiveLengths[$queuedFile.Length] -gt 1
                    # The first candidate of a repeated size still needs bytecode analysis. Later
                    # candidates can use the main scan's exact-hash cache or its normal fallback.
                    $prepareAnalysis = -not $repeatedLength -or $queuedRepeatedLengths.Add($queuedFile.Length)
                    $lookupCandidate = $onlineReleaseLookup -and $queuedFile.Name -match '\.jar(?:\.disabled)?$'
                    $archiveJobs[$queuedFile.FullName] = [RainCheck.ArchiveIndicators+PreparedArchive]::Start(
                        $queuedFile.FullName, $repeatedLength, $prepareAnalysis, $lookupCandidate, (-not $NoMegabase))
                }
            }
            Show-ScanStatus (76 + [int][Math]::Floor(16 * $index / $files.Count)) "Checking mods and tools | $index/$($files.Count) files"
            $file = $candidate.File
            $path = $file.FullName
            $isTraced = $tracePath -and $path -eq $tracePath
            if ($isTraced) { $traceStage = 'Discovered; archive inspection did not apply to this candidate.' }
            $inventoryItem = $null
            if ($candidate.ModRoot) {
                $inventoryItem = [pscustomobject]@{ File = $path; Root = $candidate.ModRoot; Ids = @(); Activity = $null }
                $inventory.Add($inventoryItem)
            }
            $filenameLead = $file.Extension -in '.exe','.dll','.msi','.jar','.zip' -and $file.BaseName -match $standaloneNames
            if ($file.Extension -in '.exe','.dll' -and $file.BaseName -match '^prestige' -and $file.BaseName -match $standaloneNames) {
                try {
                    $signer = Get-AuthenticodeSignature -LiteralPath $path
                    if ($signer.Status -eq 'Valid' -and $signer.SignerCertificate.Thumbprint -eq '32318E2970BE53AA2A5B86609A680A6C6AD6A39D') {
                        $review.Add("Standalone publisher and product match | Prestige verified signer certificate | $path")
                    }
                } catch { $issues.Add("Prestige signer could not be checked: $path") }
            }
            if ($standaloneRuleset.Count -and $file.Extension -in '.exe','.dll') {
                try {
                    $versionInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($path)
                    foreach ($rule in $standaloneRuleset) {
                        if ($versionInfo.CompanyName -ine $rule.Publisher -or $versionInfo.ProductName -ine $rule.Product) { continue }
                        $signer = Get-AuthenticodeSignature -LiteralPath $path
                        if ($signer.Status -eq 'Valid' -and $signer.SignerCertificate -and
                            $signer.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -ieq $rule.Publisher) {
                            $review.Add("Standalone publisher and product match | $($rule.Name) verified signer and product | $path")
                        } elseif ($rule.Marker) {
                            $binary = [IO.File]::OpenRead($path)
                            $reader = [IO.BinaryReader]::new($binary)
                            try {
                                $sample = $reader.ReadBytes(8MB)
                                if ([Text.Encoding]::ASCII.GetString($sample).Contains($rule.Marker) -or
                                    [Text.Encoding]::Unicode.GetString($sample).Contains($rule.Marker)) {
                                    $review.Add("Standalone product and embedded marker match | $($rule.Name) metadata and marker | $path")
                                }
                            } finally { $reader.Dispose() }
                        }
                    }
                } catch { $issues.Add("Standalone file metadata unavailable: $path") }
            }
            $hashCandidate = $InspectJar -or $signatureSizes.Contains($file.Length) -or $hasUnsizedStandalone -or ($candidate.Inspect -and $hasUnsizedJarHash)
            if (-not $candidate.Inspect -and -not $candidate.ProbeClasses -and -not $hashCandidate -and -not $filenameLead) { continue }
            $stream = $null
            $archive = $null
            $exactMatch = $null
            $id = $null
            $combatHash = $null
            $prepared = $null
            $releaseDigests = $null
            $readReleaseDigests = $onlineReleaseLookup -and $file.Name -match '\.jar(?:\.disabled)?$'
            try {
                if ($archiveJobs.ContainsKey($path)) {
                    $job = $archiveJobs[$path]
                    $archiveJobs.Remove($path)
                    $prepared = $job.GetAwaiter().GetResult()
                }
                $stream = if ($prepared) { $prepared.Stream } else { [IO.File]::Open($path, 'Open', 'Read', 'Read') }
                if ($readReleaseDigests) { $releaseDigests = $prepared.Digests }
                if ($filenameLead -and ($file.Extension -notin '.exe','.dll' -or (Test-PortableExecutable $stream))) {
                    $review.Add("Possible standalone client | Filename match only | $path")
                }
                $knownLibrary = $false
                $libraryHash = if ($candidate.Inspect) { $libraryHashes[[string]$stream.Length] }
                $checkPublisher = $candidate.Inspect -and $publisherSizes.Contains($stream.Length)
                if ($libraryHash -or $checkPublisher -or $hashCandidate) {
                    if ($readReleaseDigests -and -not $releaseDigests) {
                        $releaseDigests = [RainCheck.ArchiveIndicators+ReleaseDigests]::Read($stream, (-not $NoMegabase))
                    }
                    $id = if ($releaseDigests) { $releaseDigests.Sha256 } elseif ($prepared.Hash) { $prepared.Hash } else { [BitConverter]::ToString($sha256.ComputeHash($stream)).Replace('-', '') }
                    if ($InspectJar) { $diagnosticHash = $id }
                    $knownLibrary = $libraryHash -and $id -ceq $libraryHash
                    $exactMatch = $signatures[$id]
                    if ($exactMatch) {
                        $archiveFingerprints[$path] = $id
                        $reference = if ($exactMatch.Source) { " | Reference: $($exactMatch.Source)" } else { '' }
                        $found.Add("$($exactMatch.Name) | SHA-256 $id$reference | $path")
                        if (-not $candidate.Inspect) { continue }
                    }
                    $publisherRelease = if ($checkPublisher) { $publisherReleases[$id] }
                    if ($publisherRelease -and $publisherRelease.Bytes -eq $stream.Length) {
                        if ($candidate.UnexpectedExtension) { $archiveNames.Add($path) }
                        $verifiedPublisherFiles.Add("$($publisherRelease.Name) | https://modrinth.com/version/$($publisherRelease.Version) | $path")
                    }
                    $stream.Position = 0
                }
                if (-not $candidate.Inspect -and -not $candidate.ProbeClasses) { continue }
                if ($stream.Length -gt 512MB) {
                    $issues.Add("Archive inspection skipped above 512 MiB: $path")
                    continue
                }
                $archive = if ($prepared) { $prepared.Archive } else { [IO.Compression.ZipArchive]::new($stream, 'Read', $true) }
                if ($archive.Entries.Count -gt 50000) {
                    $issues.Add("Archive inspection skipped above 50,000 entries: $path")
                    continue
                }
                if ($InspectJar) { $diagnosticOpened = $true }
                if ($isTraced) {
                    $traceStage = if ($candidate.Inspect) { 'Archive opened and passed to metadata and behavior checks.' }
                        else { 'Archive opened for compiled-class comparisons only.' }
                }
                $archiveEvidenceStart = $review.Count + $identifiers.Count + $codeReview.Count
                $combatHash = $id
                if (-not $combatHash -and $candidate.Inspect -and $archiveLengths[$stream.Length] -gt 1) {
                    $stream.Position = 0
                    try {
                        if ($readReleaseDigests -and -not $releaseDigests) {
                            $releaseDigests = [RainCheck.ArchiveIndicators+ReleaseDigests]::Read($stream, (-not $NoMegabase))
                        }
                        $combatHash = if ($releaseDigests) { $releaseDigests.Sha256 } elseif ($prepared.Hash) { $prepared.Hash } else { [BitConverter]::ToString($sha256.ComputeHash($stream)).Replace('-', '') }
                    }
                    catch [IO.IOException] { $combatHash = $null }
                    finally { $stream.Position = 0 }
                }
                $content = Get-ArchiveContent $archive $combatHash ([bool]$exactMatch)
                if (-not $exactMatch) {
                    $digest = $content.Digest
                    if ($digest -and $compiledReferences.ContainsKey($digest)) {
                        $review.Add("Known compiled classes | $($compiledReferences[$digest].Name) | Classes SHA-256 $digest | $path")
                    } else {
                        foreach ($match in $content.ClassSet) {
                            $review.Add("Selected compiled classes | $($match.Name) | Classes SHA-256 $($match.Digest) | $($match.Paths -join ', ') | $path")
                        }
                    }
                }
                if (-not $candidate.Inspect) { continue }
                if (-not $exactMatch -and $file.Name -match $archiveLeadNames -and ($archive.GetEntry('fabric.mod.json') -or
                    $archive.GetEntry('quilt.mod.json') -or $archive.GetEntry('mcmod.info') -or
                    $archive.GetEntry('META-INF/mods.toml') -or $archive.GetEntry('META-INF/neoforge.mods.toml') -or
                    $archive.GetEntry('META-INF/MANIFEST.MF'))) {
                    $review.Add("Possible client archive | Filename match only | $path")
                }
                if ($candidate.UnexpectedExtension) { $archiveNames.Add($path) }
                $duplicate = $content.Duplicate
                if ($duplicate) {
                    $safeName = $duplicate -replace '[\x00-\x1f|]', '_'
                    $review.Add("Duplicate archive entries | $safeName | $path")
                }
                $versionEntry = $archive.GetEntry('version.json')
                $vanillaLayout = $file.Directory.Parent -and $file.Directory.Parent.Name -eq 'versions' -and
                    $file.BaseName -eq $file.Directory.Name -and $versionEntry -and
                    $archive.GetEntry('net/minecraft/client/main/Main.class')
                if ($vanillaLayout) {
                    $vanillaStatus = Get-VanillaArchiveStatus $stream $file.BaseName
                    if ($vanillaStatus -eq 'Reference unavailable' -and -not $Offline -and $versionEntry.Length -le 16KB) {
                        $reader = [IO.StreamReader]::new($versionEntry.Open())
                        try {
                            $buffer = New-Object char[] 16385
                            $count = $reader.ReadBlock($buffer,0,$buffer.Length)
                            $embeddedVersion = if ($count -lt $buffer.Length) { ([string]::new($buffer,0,$count) | ConvertFrom-Json).id }
                            if ($embeddedVersion -is [string] -and $embeddedVersion -cne $file.BaseName -and
                                (Get-VanillaArchiveStatus $stream $embeddedVersion) -eq 'Verified official client') {
                                $vanillaStatus = 'Verified official client'
                            }
                        } catch {} finally { $reader.Dispose() }
                    }
                    if ($vanillaStatus -eq 'Verified official client') {
                        $verifiedVanilla.Add($path)
                        continue
                    }
                    if ($vanillaStatus -eq 'Official hash mismatch') {
                        $review.Add("Minecraft version archive integrity | $vanillaStatus | $path")
                    } else { $issues.Add("Version reference unavailable: $path") }
                }
                $bytecodeHits = @()
                if (-not $knownLibrary) {
                    $combatAnalysis = Get-CombatAnalysis $archive $combatHash $prepared.Analysis
                    $bytecodeHits = $combatAnalysis.Hits
                    if ($bytecodeHits -match '^(?!SKIP|LIMIT|METHODLIMIT|STRINGARRAYINFO)' -and
                        (Test-FabricReference $archive $content)) { $knownLibrary = $true }
                }
                if ($knownLibrary) {
                    $verifiedLibraries.Add("Fabric API (verified upstream content) | $path")
                } else {
                    if ($bytecodeHits.Count) {
                        try {
                            $buildManifest = Read-GameAssetText '' 'META-INF/MANIFEST.MF' $archive 32768
                            if ($buildManifest) {
                                $context = @(
                                    if ($buildManifest -cmatch '(?m)^Fabric-Minecraft-Version: (?<version>[0-9A-Za-z._+-]{1,80})\r?$') {
                                        "declared game version $($Matches.version)"
                                    }
                                    if ($buildManifest -cmatch '(?m)^Fabric-Mapping-Namespace: (?<namespace>intermediary|official|named)\r?$') {
                                        "declared mapping namespace $($Matches.namespace)"
                                    }
                                )
                                if ($context.Count) { $archiveCodeContexts[$path] = $context -join ' | ' }
                            }
                        } catch { $issues.Add("Build metadata could not be read within scan limits: $path") }
                    }
                    $mixinMappingChecks = @{}
                    foreach ($hit in $bytecodeHits) {
                        $kind, $class, $method = $hit.Split('|', 3)
                        if ($kind -eq 'LIMIT') { $issues.Add("Bytecode inspection limit reached: $path"); continue }
                        if ($kind -eq 'METHODLIMIT') { $issues.Add("Method behavior inspection limit reached: $path"); continue }
                        if ($kind -eq 'SKIP') { $issues.Add("Class data could not be inspected: $path"); continue }
                        if ($kind -eq 'STRINGARRAYINFO') {
                            if ($InspectJar) {
                                $note = "$class | $method" -replace '[\p{C}]', ' '
                                $stringConstructionNotes.Add("String construction context (informational) | $note")
                            }
                            continue
                        }
                        if ($kind -eq 'REBUILT' -and $exactMatch) { continue }
                        $label = $codeLabels[$kind]
                        if ($class -notmatch '^[A-Za-z0-9_$/]+\.class$') { $class = '(unusual class name)' }
                        if ($method -match '@\w+ target ') {
                            try {
                                $mappingKey = "$class|${method}"
                                if ($mixinMappingChecks.Count -lt 16 -and -not $mixinMappingChecks.ContainsKey($mappingKey)) {
                                    $mixinMappingChecks[$mappingKey] = @(Get-DeclaredMixinMappings $archive $class $method)
                                }
                                $mapped = $mixinMappingChecks[$mappingKey]
                                if ($mapped.Count) { $method += " ($($mapped -join '; '))" }
                            } catch { $issues.Add("Declared Mixin mapping could not be read: $path") }
                        }
                        $routine = if ($method) { " [$($method -replace '[\x00-\x1f|]', '_')]" } else { '' }
                        $classEvidence = "$label | $class$routine"
                        $codeReview.Add("$classEvidence | $path")
                        if ($class -ne '(unusual class name)' -and -not $duplicate -and $kind -notin 'REBUILT','STRINGCONSTRUCTION') {
                            $priority = if ($method -or $kind -in 'TOTEM','MACE','SPEAR','PACKET','ATTACK','PACKETCANCEL','PACKETREDIRECT','PACKETARG') { 0 } else { 1 }
                            $decompileTargets.Add([pscustomobject]@{ File = $path; Class = $class; Priority = $priority; Evidence = $classEvidence })
                        }
                    }
                }
                if (-not $knownLibrary) { Add-MultiReleaseEvidence $archive $path '' $candidate.ModRoot $bytecodeHits }
                $modIds = @()
                $entrypoints = @()
                $meteorEntrypoints = @()
                $descriptions = @()
                $declaredArchives = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                foreach ($entry in (Get-ModMetadataEntries $archive $path ([bool]$duplicate))) {
                    $metadataPath = $entry.FullName
                    if ($entry.Length -gt 128KB) {
                        $issues.Add("Oversized mod metadata skipped ($metadataPath): $path")
                        continue
                    }
                    $reader = [IO.StreamReader]::new($entry.Open())
                    try {
                        $count = $reader.ReadBlock($modMetadataBuffer, 0, $modMetadataBuffer.Length)
                        if ($count -eq $modMetadataBuffer.Length) { throw 'Metadata exceeded the read limit.' }
                        $metadata = [string]::new($modMetadataBuffer, 0, $count)
                        if ($metadataPath -eq 'fabric.mod.json') {
                            $manifest = $metadata | ConvertFrom-Json
                            $modIds += [string]$manifest.id
                            $descriptions += [string]$manifest.description
                            foreach ($child in $manifest.jars) {
                                if ($child.file -is [string] -and $child.file) { [void]$declaredArchives.Add($child.file) }
                            }
                            foreach ($group in $manifest.entrypoints.PSObject.Properties) {
                                foreach ($point in $group.Value) {
                                    $entrypoint = if ($point -is [string]) { $point } else { [string]$point.value }
                                    $entrypoints += $entrypoint
                                    if ($group.Name -ceq 'meteor' -and $entrypoint -cmatch '^[A-Za-z_$][\w$]*(?:\.[A-Za-z_$][\w$]*)+$' -and
                                        $archive.GetEntry($entrypoint.Replace('.','/') + '.class')) { $meteorEntrypoints += $entrypoint }
                                }
                            }
                        } elseif ($metadataPath -eq 'quilt.mod.json') {
                            $quilt = ($metadata | ConvertFrom-Json).quilt_loader
                            $modIds += [string]$quilt.id
                            $descriptions += [string]$quilt.metadata.description
                            foreach ($child in $quilt.jars) { if ($child -is [string] -and $child) { [void]$declaredArchives.Add($child) } }
                        } elseif ($metadataPath -eq 'META-INF/jarjar/metadata.json') {
                            foreach ($child in ($metadata | ConvertFrom-Json).jars) {
                                if ($child.path -is [string] -and $child.path) { [void]$declaredArchives.Add($child.path) }
                            }
                        } elseif ($metadataPath -eq 'mcmod.info') {
                            $legacy = $metadata | ConvertFrom-Json
                            if ($legacy.modList) { $legacy = $legacy.modList }
                            foreach ($mod in $legacy) { $modIds += [string]$mod.modid }
                        } else {
                            foreach ($block in [regex]::Matches($metadata, '(?ms)^\s*\[\[mods\]\][^\r\n]*\r?\n(?<body>.*?)(?=^[ \t]*\[|\z)')) {
                                $token = [regex]::Match($block.Groups['body'].Value, '(?m)^[ \t]*modId[ \t]*=[ \t]*["'']([a-z0-9_-]+)["'']')
                                if ($token.Success) { $modIds += $token.Groups[1].Value }
                            }
                        }
                    } catch { $issues.Add("Mod metadata could not be read ($metadataPath): $path") }
                    finally { $reader.Dispose() }
                }
                $budget = @{ Count = 0; Bytes = [long]0; Inspected = 0; Graph = $null }
                if ($declaredArchives.Count -and -not $knownLibrary) {
                    $budget.Graph = [RainCheck.ArchiveIndicators+CombatGraph]::new()
                    $combatAnalysis.AddToGraph($archive,$budget.Graph,'Outer archive')
                }
                Inspect-NestedArchives $archive $path '' 1 $budget $declaredArchives
                if ($budget.Graph) {
                    foreach ($hit in ($budget.Graph.FindBundleCombat() | Sort-Object)) {
                        if ($hit -eq 'LIMIT') { $issues.Add("Bundled combat graph reached inspection limits: $path"); continue }
                        if ($hit -eq 'AMBIGUOUS') { $issues.Add("Bundled combat calls unresolved because of duplicate classes: $path"); continue }
                        $kind,$route = $hit -split '\|',2
                        $safeRoute = $route -replace '[\p{C}|]', '_'
                        $codeReview.Add("Bytecode behavior: $kind across declared bundles | $safeRoute | $path")
                    }
                }
                $nestedInspected += $budget.Inspected
                if (-not $knownLibrary -and -not $duplicate) {
                    $declaredId = $modIds | Where-Object { $_ -cmatch '^[a-z0-9_-]{1,100}$' } | Select-Object -First 1
                    foreach ($hit in $combatAnalysis.FindIncompleteGameplayRoutes([string[]]$entrypoints)) {
                        $class,$label,$route = $hit.Split('|',3)
                        $evidence = "$class [$route]" -replace '[\p{C}|]', '_'
                        if ($declaredId) { $evidence += " (declared mod ID $declaredId)" }
                        $review.Add("$label | $evidence | $path")
                    }
                    foreach ($hit in $combatAnalysis.FindCleartextLabels()) {
                        $class,$literals = $hit.Split('|',2)
                        $evidence = "$class [$literals]" -replace '[\p{C}|]', '_'
                        $review.Add("Cleartext combat module labels (review) | $evidence | $path")
                    }
                    foreach ($moduleEvidence in $combatAnalysis.FindEntrypointModuleLabels([string[]]$entrypoints)) {
                        $safeLabels = $moduleEvidence -replace '[\x00-\x1f|]', '_'
                        $review.Add("Related module labels | $safeLabels | $path")
                    }
                    foreach ($hit in $combatAnalysis.FindLoaderBehavior([string[]]$entrypoints)) {
                        $class,$route = $hit -split '\|',2
                        $safeEvidence = "$class [$route]" -replace '[\p{C}|]', '_'
                        $codeReview.Add("Bytecode behavior: mod entrypoint reaches decrypted class definition | $safeEvidence | $path")
                    }
                    foreach ($payload in $combatAnalysis.InspectEmbeddedPayloads($archive,[string[]]$entrypoints)) {
                        $resource = $payload.Resource
                        $route = $payload.Route -replace '[\p{C}|]', '_'
                        $codeReview.Add("Bytecode behavior: mod entrypoint loads classes from an embedded resource | $resource [$route] | $path")
                        if ($payload.Failure) {
                            $issues.Add("Embedded class inspection incomplete: $path > $resource ($($payload.Failure))")
                            continue
                        }
                        if ($payload.Digest -and $embeddedReferences.ContainsKey($payload.Digest)) {
                            $reference = $embeddedReferences[$payload.Digest]
                            $review.Add("Known embedded classes | $reference | Classes SHA-256 $($payload.Digest) | $($payload.ClassCount) classes in $resource | $path")
                        }
                        foreach ($hit in $payload.Hits) {
                            $kind,$class,$method = $hit.Split('|',3)
                            if ($kind -in 'LIMIT','SKIP','METHODLIMIT') {
                                $issues.Add("Embedded class inspection incomplete: $path > $resource ($kind)")
                                continue
                            }
                            $label = $codeLabels[$kind]
                            if ($label -notlike 'Bytecode behavior:*') { continue }
                            $location = "$class [$method]" -replace '[\p{C}|]', '_'
                            $codeReview.Add("$label | Embedded $resource > $location | $path")
                        }
                    }
                }
                $described = $descriptions -join ' '
                if ($inventoryItem) { $inventoryItem.Ids = @($modIds | Where-Object { $_ -cmatch '^[a-z0-9_-]{1,100}$' } | Sort-Object -Unique) }
                if ($described -match '\b(?:automatically\s+(?:re[- ]?)?(?:equips?|moves?|places?)|auto[- ]equips?)\b.{0,100}\btotems?\b.{0,80}\boff[- ]?hand\b') {
                    $review.Add("Automatic totem equip | Declared mod behavior | $path")
                } elseif ('totemequip' -cin $modIds) {
                    $review.Add("Automatic totem equip | Mod ID totemequip | $path")
                }
                if ($described -match '\bremoves?\s+(?:the\s+)?(?:hidden\s+)?shield(?:\s+blocking)?\s+delay\b') {
                    $review.Add("Shield timing change | Declared mod behavior | $path")
                }
                $classMatches = $content.ClassMatches
                if ($classMatches[$argonIndex] -and 'immediatelyfast' -cin $modIds) {
                    $review.Add("Argon namespace and ImmediatelyFast mod ID | Compiled entries under dev/lvstrng/argon/ | $path")
                }
                if ($meteorEntrypoints.Count -and 'meteor-client' -cnotin $modIds -and -not $duplicate) {
                    $addonEntries = ($meteorEntrypoints | Sort-Object -Unique | Select-Object -First 4) -join ', '
                    $review.Add("Meteor addon entrypoint | Local entrypoint classes $addonEntries | $path")
                }
                $combatEvidence = $bytecodeHits -match '^(?:ENTITYVALUEATTACK|TARGETEDATTACK|AIMATTACK|CRYSTALCOMBAT|INPUTREPLACE|TOTEMOFFHANDBUTTON|TOTEMOFFHANDLINK)\|'
                if ($combatEvidence) {
                    $performanceIds = @($modIds | Where-Object { $_ -cin 'immediatelyfast','sodium','iris','lithium','ferritecore','modernfix','entityculling' } | Sort-Object -Unique)
                    if ($performanceIds.Count) {
                        $review.Add("Performance mod ID with combat automation evidence | Declared IDs $($performanceIds -join ', ') | $path")
                    }
                    $libraries = @(foreach ($index in $inputLibraryIndices) { if ($classMatches[$index]) { $classSelectors[$index] } })
                    if ($libraries.Count) {
                        $review.Add("Input or overlay library alongside combat code | $($libraries -join ', ') | $path")
                    }
                }
                $identified = $false
                for ($ruleIndex = 0; $ruleIndex -lt $catalog.Count; $ruleIndex++) {
                    $rule = $catalog[$ruleIndex]
                    $signals = @()
                    if ($rule.Id -eq 'liquidbounce' -and $classMatches[$meteorBounceIndex]) { continue }
                    if ($rule.Id -cin $modIds) { $signals += "mod ID $($rule.Id)" }
                    if ($rule.Entry -and $rule.Entry -cin $entrypoints) { $signals += "entrypoint $($rule.Entry)" }
                    if ($classMatches[$ruleIndex]) {
                        if ($rule.Class) { $signals += "class path $($rule.Class)" }
                        elseif ($rule.Id -ne 'liquidbounce' -or (-not $classMatches[$crossSineIndex] -and 'crosssine' -cnotin $modIds)) {
                            $signals += "class package $($rule.Package)"
                        }
                    }
                    if ($rule.Id -cin $modIds) { $identified = $true; $identifiers.Add("$($rule.Name) | $($signals -join ', ') | $path") }
                    elseif ($signals.Count) { $identified = $true; $review.Add("$($rule.Name) | $($signals -join ', ') | $path") }
                }
                if (-not $identified) {
                    $families = [RainCheck.ArchiveIndicators]::FindModuleFamilies($archive)
                    $labels = @(
                        if ($families -band 1) { 'combat' }
                        if ($families -band 2) { 'inventory' }
                        if ($families -band 4) { 'movement' }
                        if ($families -band 8) { 'rendering' }
                    )
                    if ($labels.Count -ge 2) { $review.Add("Module class names | $($labels -join ', ') | $path") }
                }
                if (($review.Count + $identifiers.Count + $codeReview.Count) -gt $archiveEvidenceStart) {
                    $stream.Position = 0
                    $archiveFingerprints[$path] = if ($combatHash) { $combatHash } elseif ($id) { $id } else {
                        (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash
                    }
                }
            } catch {
                $cause = $_.Exception.GetBaseException()
                if ($isTraced) { $traceStage = "Archive inspection failed ($($cause.GetType().Name))." }
                if ($cause.HResult -in -2147024671,-2147024670) {
                    $issues.Add("Windows security blocked access to a file: $path")
                } else { $issues.Add("File could not be inspected: $path") }
            }
            finally {
                if ($releaseDigests -and -not $archiveFingerprints.ContainsKey($path)) {
                    $releaseSnapshots[$path] = @{ Hashes=$releaseDigests; Length=$file.Length; Written=$file.LastWriteTimeUtc; Created=$file.CreationTimeUtc }
                }
                if ($prepared) { $prepared.Dispose() }
                else {
                    if ($archive) { $archive.Dispose() }
                    if ($stream) { $stream.Dispose() }
                }
            }
        }
    } finally {
        $sha256.Dispose()
        foreach ($job in $archiveJobs.Values) {
            $unused = $job.GetAwaiter().GetResult()
            if ($unused) { $unused.Dispose() }
        }
    }
    $combatCache.Clear()
    $archiveContentCache.Clear()
    $combatAnalysis = $null
    Start-ScanPhase 'Archive follow-up and source review'
    $referencePackEvidence = [Collections.Generic.List[string]]::new()
    if ($ReferencePack -and -not $InspectJar) {
        $packStream = $null
        $packArchive = $null
        $packHash = $null
        try {
            $referenceFile = Get-Item -LiteralPath $ReferencePack
            if ($referenceFile.PSIsContainer -or $referenceFile.Extension -ine '.mrpack' -or
                $referenceFile.Length -gt 512MB -or ($referenceFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Unsupported reference file.'
            }
            $packStream = [IO.File]::OpenRead($referenceFile.FullName)
            $packArchive = [IO.Compression.ZipArchive]::new($packStream,'Read',$true)
            if ($packArchive.Entries.Count -gt 50000 -or @($packArchive.Entries | Where-Object FullName -ceq 'modrinth.index.json').Count -ne 1) {
                throw 'The reference pack index was missing or ambiguous.'
            }
            $indexText = Read-GameAssetText '' 'modrinth.index.json' $packArchive 1048576
            if (-not $indexText) { throw 'The reference pack index could not be read within limits.' }
            $packIndex = ConvertFrom-Json -InputObject $indexText
            if ($packIndex.game -cne 'minecraft' -or $packIndex.formatVersion -ne 1 -or $packIndex.files.Count -gt 4096) {
                throw 'The reference pack index format or entry count was unsupported.'
            }
            $packRoot = (Get-Item -LiteralPath $MinecraftDirectory).FullName
            $separator = [IO.Path]::DirectorySeparatorChar
            $prefix = (Join-Path $packRoot 'mods').TrimEnd($separator) + $separator
            $comparison = if ($windowsHost) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
            $comparer = if ($windowsHost) { [StringComparer]::OrdinalIgnoreCase } else { [StringComparer]::Ordinal }
            $entries = [Collections.Generic.Dictionary[string,object]]::new($comparer)
            foreach ($record in $packIndex.files) {
                if ($record.path -isnot [string] -or $record.path -cnotmatch '^mods/[^/\\:?#|<>"*\p{C}]+\.jar$' -or
                    $record.hashes.sha512 -notmatch '^[a-f0-9]{128}$' -or $record.env.client -eq 'unsupported') { continue }
                $local = [IO.Path]::Combine($prefix,$record.path.Substring(5))
                if ($entries.ContainsKey($local)) { throw 'The reference pack lists a mod path more than once.' }
                $entries[$local] = $record
            }
            if (-not $entries.Count) { throw 'The reference has no supported mod entries.' }
            $matched = 0; $changed = 0; $extra = 0; $unread = 0
            $packHash = [Security.Cryptography.SHA512]::Create()
            foreach ($candidate in $sortedCandidates) {
                $file = $candidate.File
                if (-not $candidate.Inspect -or $file.Extension -ine '.jar' -or
                    -not $file.FullName.StartsWith($prefix,$comparison) -or
                    $file.FullName.Substring($prefix.Length).Contains($separator)) { continue }
                if (-not $entries.ContainsKey($file.FullName)) {
                    $extra++
                    if ($referencePackEvidence.Count -lt 24) { $referencePackEvidence.Add("Outside reference index | $($file.FullName)") }
                    continue
                }
                if ($file.Length -gt 512MB) { $unread++; continue }
                try {
                    $inputStream = [IO.File]::OpenRead($file.FullName)
                    try { $actualHash = [BitConverter]::ToString($packHash.ComputeHash($inputStream)).Replace('-','') }
                    finally { $inputStream.Dispose() }
                } catch { $unread++; continue }
                if ($actualHash -ieq $entries[$file.FullName].hashes.sha512) { $matched++; continue }
                $changed++
                if ($referencePackEvidence.Count -lt 24) { $referencePackEvidence.Add("SHA-512 differs from reference | $($file.FullName)") }
            }
            $referencePackEvidence.Insert(0,"Instance: $packRoot | $matched match | $changed differ | $extra outside index | $unread unread")
            $referencePackEvidence.Insert(0,"Reference: $($referenceFile.FullName)")
            if ($changed + $extra -gt 24) { $referencePackEvidence.Add('Showing the first 24 differences.') }
            $referencePackEvidence.Add('Reference comparison describes file differences. Local updates can change installed files.')
        } catch {
            $referencePackEvidence.Clear()
            $referencePackEvidence.Add('Reference pack could not be compared within the supported file and index limits.')
        } finally {
            if ($packHash) { $packHash.Dispose() }
            if ($packArchive) { $packArchive.Dispose() }
            if ($packStream) { $packStream.Dispose() }
        }
    }
    if ($InspectJar) {
        if ($moduleWorker) { $moduleWorker.Dispose() }
        $megabaseEvidence = @{}
        $release = Get-ModrinthReleaseEvidence @(@{ Path = $jarToInspect.FullName; Sha256 = $diagnosticHash }) $megabaseEvidence
        $detail = @(
            "$productName | JAR inspection"
            $buildDescription
            "Path: $($jarToInspect.FullName)"
            Format-FindingRecheck $previousFinding $jarToInspect.FullName $diagnosticHash
            if ($diagnosticHash) { "File SHA-256: $diagnosticHash" }
            else { 'File SHA-256 unavailable.' }
            "Modrinth: $($release[$jarToInspect.FullName])"
            "Megabase: $($megabaseEvidence[$jarToInspect.FullName])"
            if ($diagnosticOpened) { 'Archive checked for catalog matches, metadata, class behavior, and supported bundles.' }
            elseif ($verifiedPublisherFiles.Count) { 'Exact publisher reference matched.' }
            else { 'Archive inspection incomplete. See read issues.' }
            ''
            $found.ToArray()
            $identifiers.ToArray()
            $review.ToArray()
            $codeReview.ToArray()
            $stringConstructionNotes.ToArray()
            $multiReleaseByPath[$jarToInspect.FullName]
            $verifiedLibraries.ToArray()
            $verifiedPublisherFiles.ToArray()
            if ($diagnosticOpened -and -not ($found.Count + $identifiers.Count + $review.Count + $codeReview.Count + $verifiedLibraries.Count + $stringConstructionNotes.Count)) {
                'No matching indicators in the checks that completed.'
            }
            if ($issues.Count) { 'Read issues'; $issues | Sort-Object -Unique }
        )
        Save-ScanReport $title $detail @("JAR        $($jarToInspect.Name)") -HtmlEvidence @{
            InspectionName = $jarToInspect.Name
        }
        return
    }

    function Open-VerifiedSourceArchive([string]$Path, [string]$ExpectedHash) {
        $original = $null
        try {
            $original = [IO.File]::OpenRead($Path)
            if (-not $ExpectedHash -or (Get-FileHash -InputStream $original -Algorithm SHA256).Hash -ne $ExpectedHash) {
                [void]$changedSourceFiles.Add($Path)
                $issues.Add("File SHA-256 changed or was unavailable at source review: $Path")
                return
            }
            $original.Position = 0
            $verified = $original
            $original = $null
            return $verified
        } catch {
            [void]$changedSourceFiles.Add($Path)
            $issues.Add("File could not be reopened for source verification: $Path")
        } finally {
            if ($original) { $original.Dispose() }
        }
    }
    function Get-GuardedSourceEvidence([string]$Source) {
        $code = [regex]::Replace($Source, '(?s)"(?:\\.|[^"\\])*"|''(?:\\.|[^''\\])*''|/\*.*?\*/|//[^\r\n]*', ' ')
        foreach ($match in [regex]::Matches($code, '(?m)^[ \t]*if[ \t]*\((?<guard>[^\r\n]{1,512})\)[ \t]*\{[ \t]*\r?$')) {
            $guard = $match.Groups['guard'].Value
            $start = $match.Index + $match.Length
            $depth = 1
            $end = $start
            $limit = [Math]::Min($start + 4096, $code.Length)
            while ($end -lt $limit -and $depth) {
                if ($code[$end] -eq '{') { $depth++ }
                elseif ($code[$end] -eq '}') { $depth-- }
                $end++
            }
            if ($depth) { continue }
            $body = $code.Substring($start, $end - $start)
            $inventory = $body -match '\b(?:clickSlot|handleInventoryMouseClick|method_2906)\s*\('
            if ($inventory -and ($guard + $body) -match '\b(?:TOTEM_OF_UNDYING|field_8288)\b') {
                if ($guard -match '\b(?:getOffHandStack|getOffhandItem|method_6079)\s*\(') { 'Offhand check guards an inventory action in a class that references totems.' }
                if ($guard -match '\b(?:getHealth|method_6032)\s*\(') { 'Health check guards an inventory action in a class that references totems.' }
            }
            $packet = [regex]::Match($guard, '\binstanceof\s+(?:[\w.$]+\.)?(?<type>[A-Za-z_$][\w$]*(?:Packet|C2SPacket)|class_[0-9]+)\b')
            if ($packet.Success) {
                $type = $packet.Groups['type'].Value
                if ($body -match '\.cancel\s*\(') { "A $type type check guards a cancellation call." }
                if ($body -match '\.setReturnValue\s*\(') { "A $type type check guards a replacement return value." }
                if ($body -match '\breturn\s+new\s+(?:(?:[\w.$]+\.)?[\w$]*Packet|class_[0-9]+)\s*\(') { "A $type type check guards creation of a replacement packet." }
            }
        }
    }
    $genericEvidencePattern = '^(?:Declared Mixin hook with gameplay code|Totem and inventory references connected to a client tick|Totem reference and inventory action in the same class|Target access and attack references connected to a client tick|Inventory interaction API reference|(?:Inventory|Attack|Item-use|Hotbar-selection) packet and send API in the same class|Block interaction or player-action packet and send API in the same class|Packet (?:cancellation hook|redirect hook|argument modification hook) indicator|Possible (?:standalone client|client archive)|Module class names|Duplicate archive entries) \| '
    $sourceReviews = [Collections.Generic.List[string]]::new()
    $behaviorByFile = @{}
    if ($decompileTargets.Count -and -not $NoDecompile -and $Offline) {
        $issues.Add('Source reconstruction skipped in offline mode.')
    } elseif ($decompileTargets.Count -and -not $NoDecompile) {
        Show-ScanStatus 93 'Decompiling selected classes' -Stage
        $java = Get-Command $(if ($windowsHost) { 'java.exe' } else { 'java' }) -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $java) { $issues.Add('Source review unavailable. Java 17 or later is required.') }
        else {
            $scratch = Join-Path $tempDirectory ("RainCheckSource-" + [guid]::NewGuid().ToString('N'))
            $tool = Join-Path $scratch 'vineflower.jar'
            $inputZip = Join-Path $scratch 'classes.jar'
            $outputZip = Join-Path $scratch 'source.zip'
            try {
                [void][IO.Directory]::CreateDirectory($scratch)
                $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri 'https://github.com/Vineflower/vineflower/releases/download/1.12.0/vineflower-1.12.0.jar' -OutFile $tool
                $hasher = [Security.Cryptography.SHA256]::Create()
                $toolBytes = [IO.File]::OpenRead($tool)
                try { $toolHash = [BitConverter]::ToString($hasher.ComputeHash($toolBytes)).Replace('-', '') }
                finally { $toolBytes.Dispose(); $hasher.Dispose() }
                if ($toolHash -ine '1dfcfe974395734fa467ce620661c7623d05ba83670de0529b1fbd63ff548b9d') { throw 'Vineflower digest mismatch.' }

                $targets = @($decompileTargets | Sort-Object Priority, File, Class | Group-Object File, Class | ForEach-Object {
                    [pscustomobject]@{
                        File = $_.Group[0].File
                        Class = $_.Group[0].Class
                        Priority = $_.Group[0].Priority
                        HasSpecificEvidence = @($_.Group.Evidence -notmatch $genericEvidencePattern).Count -gt 0
                    }
                } | Sort-Object Priority, File, Class | Select-Object -First 24)
                $targetStream = [IO.File]::Create($inputZip)
                $classZip = [IO.Compression.ZipArchive]::new($targetStream, 'Create')
                $classNames = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
                $sourceTargets = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
                try {
                    foreach ($group in ($targets | Group-Object File)) {
                        $path = $group.Group[0].File
                        $original = Open-VerifiedSourceArchive $path $archiveFingerprints[$path]
                        if (-not $original) { continue }
                        try {
                            $z = [IO.Compression.ZipArchive]::new($original, 'Read', $true)
                            try {
                                foreach ($target in $group.Group) {
                                    $entry = $z.GetEntry($target.Class)
                                    if (-not $entry -or $entry.Length -gt 512KB -or -not $classNames.Add($target.Class)) { continue }
                                    $from = $entry.Open()
                                    $to = $classZip.CreateEntry($target.Class).Open()
                                    try {
                                        $buffer = New-Object byte[] 8192
                                        $total = 0
                                        while (($read = $from.Read($buffer, 0, $buffer.Length)) -gt 0) {
                                            $total += $read
                                            if ($total -gt 512KB) { throw 'Class exceeded inspection limit.' }
                                            $to.Write($buffer, 0, $read)
                                        }
                                    } finally { $to.Dispose(); $from.Dispose() }
                                    $sourceTargets[$target.Class -creplace '\.class$', '.java'] = $target
                                }
                            } finally { $z.Dispose() }
                        } finally { $original.Dispose() }
                    }
                } finally { $classZip.Dispose() }
                if (-not $sourceTargets.Count) { throw 'No classes were available from verified archives.' }
                $start = [Diagnostics.ProcessStartInfo]::new()
                $start.FileName = $java.Source
                $start.Arguments = '-Xmx384m -jar "{0}" --file --log-level=ERROR "{1}" "{2}"' -f $tool, $inputZip, $outputZip
                $start.WorkingDirectory = $scratch
                $start.UseShellExecute = $false
                $start.CreateNoWindow = $true
                foreach ($variable in 'JAVA_TOOL_OPTIONS', '_JAVA_OPTIONS', 'JDK_JAVA_OPTIONS', 'CLASSPATH') { $start.EnvironmentVariables.Remove($variable) }
                $process = [Diagnostics.Process]::Start($start)
                try {
                    if (-not (Wait-ScanProcess $process 45000 93 "Decompiling $($sourceTargets.Count) classes")) { $process.Kill(); $process.WaitForExit(); throw 'Decompiler timed out.' }
                    if ($process.ExitCode -ne 0 -or -not [IO.File]::Exists($outputZip)) { throw 'Decompiler could not create source output.' }
                } finally { $process.Dispose() }
                $sourceFile = [IO.File]::OpenRead($outputZip)
                try {
                    $sources = [IO.Compression.ZipArchive]::new($sourceFile, 'Read', $true)
                    try {
                        $javaFiles = @($sources.Entries | Where-Object FullName -like '*.java').Count
                        foreach ($entry in $sources.Entries) {
                            if ($entry.Length -gt 256KB -or -not $sourceTargets.ContainsKey($entry.FullName)) { continue }
                            $target = $sourceTargets[$entry.FullName]
                            $reader = [IO.StreamReader]::new($entry.Open())
                            try {
                                $buffer = New-Object char[] 262145
                                $count = $reader.ReadBlock($buffer,0,$buffer.Length)
                                if ($count -eq $buffer.Length) { continue }
                                $notes = @(Get-GuardedSourceEvidence ([string]::new($buffer,0,$count)))
                                if ($notes.Count -or $target.HasSpecificEvidence) {
                                    $sourceReviews.Add("$($target.Class) | $($target.File)")
                                }
                                foreach ($note in $notes) {
                                    if (-not $behaviorByFile.ContainsKey($target.File)) { $behaviorByFile[$target.File] = [Collections.Generic.HashSet[string]]::new() }
                                    [void]$behaviorByFile[$target.File].Add("$($target.Class) | $note")
                                }
                            } finally { $reader.Dispose() }
                        }
                    }
                    finally { $sources.Dispose() }
                } finally { $sourceFile.Dispose() }
                if (-not $javaFiles) { throw 'Decompiler returned no Java files.' }
                if ($sourceReviews.Count) {
                    $sourceReviews.Insert(0, "Reconstructed classes tied to review evidence: $($sourceReviews.Count)")
                }
                if ($KeepReviewZip) {
                    [void][IO.Directory]::CreateDirectory($DownloadsDirectory)
                    $reviewName = "$productName Source Review"
                    $destination = Join-Path $DownloadsDirectory ("$reviewName " + [guid]::NewGuid().ToString('N').Substring(0,8) + '.zip')
                    [IO.File]::Copy($outputZip, $destination)
                    $sourceReviews.Insert(0, "Decompiled source archive: $destination")
                }
            } catch {
                $sourceReviews.Clear()
                $behaviorByFile.Clear()
                $issues.Add('Java source review could not complete. Bytecode evidence is still in the report.')
            } finally {
                foreach ($temporary in $tool, $inputZip, $outputZip) {
                    if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
                }
                if ([IO.Directory]::Exists($scratch) -and -not @(Get-ChildItem -LiteralPath $scratch -Force).Count) {
                    [IO.Directory]::Delete($scratch)
                }
            }
        }
    }

    $inventoryByFile = @{}
    $modIdCounts = @{}
    $enabledModIdCounts = @{}
    $firstByModId = @{}
    foreach ($mod in $inventory) {
        $inventoryByFile[$mod.File] = $mod
        foreach ($id in $mod.Ids) {
            $key = "$($mod.Root)|$id"
            $modIdCounts[$key]++
            if ($modIdCounts[$key] -eq 1) { $firstByModId[$key] = $mod.File }
            if ($mod.File -notlike '*.disabled') { $enabledModIdCounts[$key]++ }
        }
    }
    $modConfigEvidence = [Collections.Generic.List[string]]::new()
    $modConfigLimit = $false
    $configFeatures = @('autoTotem','aimAssist','triggerBot','killAura','autoClicker','crystalAura','autoCrystal','anchorMacro','autoAnchor','autoEquip','shieldSlamming','axeSwapping','spearSwapping','fastPlace','velocity')
    foreach ($root in $roots) {
        foreach ($rule in $catalog) {
            if ($modConfigEvidence.Count -ge 40) { $modConfigLimit = $true; break }
            foreach ($pattern in 'config/{0}.json','config/{0}/config.json','config/{0}/settings.json') {
                if ($modConfigEvidence.Count -ge 40) { $modConfigLimit = $true; break }
                $relative = $pattern -f $rule.Id
                if (-not [IO.File]::Exists((Join-Path $root $relative))) { continue }
                try {
                    $raw = Read-GameAssetText $root $relative $null 65536
                    if (-not $raw) { continue }
                    $config = $raw | ConvertFrom-Json
                    $matching = @(foreach ($key in $configFeatures) {
                        $value = $config.$key
                        if ($value -isnot [bool] -and $config.modules) { $value = $config.modules.$key }
                        if ($value -isnot [bool] -and $null -ne $value) { $value = $value.enabled }
                        if ($value -is [bool]) { "$key=$($value.ToString().ToLowerInvariant())" }
                    })
                    if (-not $matching.Count) { continue }
                    $file = Get-Item -LiteralPath (Join-Path $root $relative)
                    $key = "$root|$($rule.Id)"
                    $count = $modIdCounts[$key]
                    $context = if ($count -eq 1) { "Matching mod ID in $([IO.Path]::GetFileName($firstByModId[$key]))" }
                        elseif ($count -gt 1) { "$count archives declare this mod ID" }
                        else { 'Config only' }
                    $modConfigEvidence.Add("$($rule.Name) | $($file.FullName) | Modified $(Format-LocalTimestamp $file.LastWriteTimeUtc) | $context | $($matching -join ', ')")
                } catch { $issues.Add("Client configuration could not be read: $(Join-Path $root $relative)") }
            }
        }
    }

    Start-ScanPhase 'Match live game and launch evidence'
    $launchesByModId = [Collections.Generic.Dictionary[string,Collections.Generic.List[object]]]::new([StringComparer]::Ordinal)
    foreach ($record in $loaderRecords.Values) {
        if (-not $launchesByModId.ContainsKey($record.Id)) { $launchesByModId[$record.Id] = [Collections.Generic.List[object]]::new() }
        $launchesByModId[$record.Id].Add($record)
    }
    foreach ($rule in $catalog) {
        foreach ($record in ($launchesByModId[$rule.Id] | Sort-Object SeenAt -Descending)) {
            $loaded.Add("$($rule.Name) | $(Format-LocalTimestamp $record.SeenAt) ($($record.DateSource)) | $($record.Kind) | $($record.Source)")
        }
    }
    function Get-FlagExplanation([string]$Reason) {
        switch -Regex ($Reason) {
            '^Targeting and attack-like flow \(review\)$' { 'The local call paths reach targeting- and attack-like methods. A gameplay attack call remains unverified.'; break }
            '^Totem offhand flow \(review\)$' { 'The local call paths reach an offhand totem check and a swap-named method. An inventory action remains unverified.'; break }
            '^Reach setter flow \(review\)$' { 'The entrypoint class calls a reach-named numeric setter and also has string-construction evidence. A Minecraft attribute write remains unverified.'; break }
            '^Cleartext combat module labels \(review\)$' { 'Compiled code uses explicit module labels together or alongside a module-style callback. The labels leave the gameplay action unverified.'; break }
            '^Possible opaque string construction \(low confidence\)$' { 'A helper transforms array elements in a loop and constructs a string. Local call evidence links its input to an initialized array or encoded string constant. The evidence leaves the cheat type undetermined.'; break }
            '^Rebuilt client behavior match' { 'Two distinct methods match static behavior from the same reference. Review the methods and runtime evidence before attributing use.'; break }
            '^Declared Mixin hook with gameplay code$' { 'The annotation identifies a target and injection point. The handler uses a cancellation, return, or packet API. Review the method for the resulting behavior.'; break }
            '^Bytecode behavior: gameplay packet cancellation with a shared queue' { 'One method checks and cancels a gameplay packet and adds to a queue. A second method reads the same queue field and calls a send API. This is static evidence of a possible replay path.'; break }
            '^Bytecode behavior: offhand and totem' { 'One reachable method checks offhand and item state and references a totem before calling an inventory action. Bytecode order alone cannot establish which item moved.'; break }
            '^Bytecode behavior: totem item check and explicit offhand swap' { 'A tick method checks the totem item and calls the inventory click API with the offhand swap button. The source slot and branch conditions still need review.'; break }
            '^Bytecode behavior: totem checks connected to an explicit offhand swap across declared bundles' { 'A tick callback reaches an explicit offhand swap through a declared bundle. The route also checks the offhand and totem item, or the swap method itself checks the totem item.'; break }
            '^Bytecode behavior: totem checks in code connected' { 'A tick method calls the offhand swap button and reaches helper code that checks totems and the offhand. The source item still needs review.'; break }
            '^Bytecode behavior: mod entrypoint reaches decrypted class definition' { 'A recognized mod entrypoint reaches a method that feeds a decrypted byte array to Java class definition. The report shows a static loader capability for review.'; break }
            '^Bytecode behavior: mod entrypoint loads classes from an embedded resource' { 'A mod entrypoint reaches code that reads a resource and defines classes. The report lists verified behavior from recovered classes separately.'; break }
            ' \(embedded class fingerprint\)$' { 'The recovered class names and bytes match the inspected sample. The outer JAR or its resources can differ.'; break }
            '^Bytecode behavior:' { 'The class and method evidence comes from decoded instructions and nearby helper calls. Runtime conditions and actual use still need review.'; break }
            '^(?:Mace|Spear) combat automation indicators$' { 'The same class references this weapon, slot changes, and an attack or input API alongside a tick hook or a reach-attribute change. This is static evidence for review.'; break }
            '^Minecraft version archive integrity' { 'The version layout alone does not establish that the file is an official Minecraft client.'; break }
            '^Duplicate archive entries$' { 'The archive repeats a class or mod manifest path. The loader can resolve duplicate entries differently. Review the archive before relying on its identity.'; break }
            '^AutoTotem' { 'The mod declares auto-equip or references both totems and inventory actions.'; break }
            '^Shield timing' { 'The mod declares that it removes or changes shield blocking delay.'; break }
            '^Attack packet' { 'The same class references an attack packet and a send API. This can also occur in event libraries.'; break }
            '^Block or player-action' { 'The same class references a block interaction or player-action packet and a send API.'; break }
            '^Item-use' { 'The same class references an item-use packet and a send API.'; break }
            '^Hotbar-selection' { 'The same class references a held-slot packet and a send API.'; break }
            '^Packet cancellation hook' { 'A class references a packet-send target, a Mixin injection, and a cancellation call. Review the hook before treating it as a gameplay change.'; break }
            '^Packet redirect hook' { 'A class references a packet-send target and a redirect or wrap hook. Review which call it substitutes.'; break }
            '^Packet argument modification' { 'A class references a packet-send target and an argument-modification hook. Review which value the hook changes.'; break }
            '^Bundled ' { 'This evidence came from an archive inside the listed file.'; break }
            '^Inventory packet' { 'The same class references an inventory-click packet and a send API.'; break }
            '^Inventory interaction' { 'The class references the inventory click API, which ordinary inventory mods can also use.'; break }
            '^Possible client filename' { 'The filename resembles a cataloged client. The name alone does not identify the file.'; break }
            '^Argon namespace and ImmediatelyFast mod ID$' { 'The archive combines the ImmediatelyFast ID with compiled entries in the Argon namespace. Review the compiled files and release evidence to establish identity.'; break }
            '^Meteor addon entrypoint$' { 'The Fabric manifest declares a Meteor addon entrypoint and the archive contains the named class. Review its behavior and server policy.'; break }
            '^Performance mod ID with combat automation evidence$' { 'The archive claims an optimization mod ID and also matches a combat automation code rule. Check the code and release evidence to assess the claimed identity.'; break }
            '^Input or overlay library alongside combat code$' { 'The same archive contains a desktop input or overlay library and independent combat bytecode evidence. Library presence alone has no runtime implication.'; break }
            ' \(selected class match\)$' { 'Several specific compiled classes match a reference release. Other contents can differ. Use launch evidence to assess whether the file was loaded.'; break }
            ' \(class fingerprint\)$' { 'The compiled Java class bytes match a known build. The archive metadata and other resources can differ.'; break }
            '^Related module labels$' { 'Distinct feature labels from one category are reachable from a mod entrypoint. Strings alone leave gameplay behavior unverified.'; break }
            '^Module names' { 'Class names resemble modules from multiple categories. The names do not establish what the code does.'; break }
            '^Raven B4 \(public sample\)' { 'The bytes match a public sample labeled RavenB4.jar. Its publisher and use remain unverified.'; break }
            '\(exact hash\)$' { 'The file bytes match a SHA-256 in the catalog.'; break }
            '\(mod ID\)$' { 'The archive declares a cataloged mod ID. A manifest can copy that ID.'; break }
            default { 'A class path, package, or entrypoint matches a catalog rule and needs review.' }
        }
    }
    $suspects = @{}
    $evidenceByFile = @{}
    function Get-LatestModLogStatus($Mod) {
        if ($Mod -and $Mod.File -like '*.disabled') { return 'Disabled on disk. See launch evidence for any earlier records.' }
        if (-not $Mod -or -not $Mod.Ids.Count) { return 'Unknown. No mod ID linked to this file.' }
        $matchesInLog = @($Mod.Ids | ForEach-Object { $latestLogRecords["$($Mod.Root)|$_"] } | Where-Object { $_ } | Sort-Object Id)
        if ($matchesInLog.Count) {
            $sources = $matchesInLog | ForEach-Object {
                $count = $modIdCounts["$($Mod.Root)|$($_.Id)"]
                $ambiguity = if ($count -gt 1) { " ($count local archives declare this ID)" } else { '' }
                "$($_.Kind) listed $($_.Id) at $($_.Source)$ambiguity"
            }
            return ($sources -join ' / ')
        }
        if ($latestLogLimits.ContainsKey($Mod.Root)) { return "Unknown. Reached the inspection limit in $($latestLogLimits[$Mod.Root])." }
        if ($latestLogListings.ContainsKey($Mod.Root)) { return "Not listed in $($latestLogListings[$Mod.Root])." }
        'Unknown. No readable mod listing in this instance''s latest.log.'
    }
    $orderedGamePids = @($liveInstances.Keys | Sort-Object)
    function Get-LinkedJvmClassLoad([string]$Path, $Mod, $GamePid, $Load = $jvmLiveLoads["$GamePid|$Path"]) {
        $game = $liveInstances[$GamePid]
        if (-not $game -or $game.Invalid -or -not $load -or $load.Pid -ne $GamePid -or -not $load.At -or -not $game.Start) { return }
        $sameRoot = $Mod -and $Mod.Root -and $game.Root -and $Mod.Root.TrimEnd('\') -eq $game.Root.TrimEnd('\')
        $sameReference = $liveReferences.ContainsKey($Path) -and $liveReferences[$Path].ContainsKey($GamePid)
        if (($load.DeclaredByPid -or $sameRoot -or $sameReference) -and $load.At -ge $game.Start -and $load.At -le (Get-Date)) { $load }
    }
    function Get-CurrentInstanceEvidence([string]$Path, $Mod, [switch]$ModEvidenceOnly, [hashtable]$UnresolvedIds) {
        if ($Path -like '*.disabled') { return }
        foreach ($gamePid in $orderedGamePids) {
            $game = $liveInstances[$gamePid]
            if ($game.Invalid) { continue }
            if (-not $ModEvidenceOnly -and $liveModules.ContainsKey($Path) -and $liveModules[$Path].ContainsKey($gamePid)) {
                "Loaded DLL in PID $gamePid | Observed $(Format-LocalTimestamp $liveModules[$Path][$gamePid])"
            }
            if (-not $ModEvidenceOnly -and $liveReferences.ContainsKey($Path) -and $liveReferences[$Path].ContainsKey($gamePid)) {
                "JVM argument references this file ($($liveReferences[$Path][$gamePid])) | PID $gamePid | Observed $(Format-LocalTimestamp $game.Observed)"
            }
            $loadedClass = Get-LinkedJvmClassLoad $Path $Mod $gamePid
            if ($loadedClass) {
                "JVM loaded class $($loadedClass.Class) from this archive | PID $gamePid | $(Format-LocalTimestamp $loadedClass.At)"
                if ($loadedClass.Source) { "JVM class-load log: $($loadedClass.Source -replace '[\p{C}]',' ')" }
                Get-ModifiedAfterRecord $Path $loadedClass.At
            }
        }
        if ($Mod -and $Mod.Root) {
            foreach ($id in $Mod.Ids) {
                $key = "$($Mod.Root)|$id"
                $exactPids = @()
                $origin = $latestModOrigins["$key|$Path"]
                if ($origin) {
                    $originPids = @(foreach ($candidatePid in $liveInstances.Keys) {
                        $candidate = $liveInstances[$candidatePid]
                        if (-not $candidate.Invalid -and $candidate.Root -and $candidate.Start -and
                            $candidate.Root.TrimEnd('\') -eq $Mod.Root.TrimEnd('\') -and $origin.At -ge $candidate.Start.AddSeconds(-1) -and
                            $origin.At -le $candidate.Observed.AddSeconds(1)) { $candidatePid }
                    })
                    if ($originPids.Count -eq 1) {
                        $exactPids = $originPids
                        "Loader discovered this archive for mod ID $id | PID $($originPids[0]) | $(Format-LocalTimestamp $origin.At) ($($origin.DateSource))"
                    }
                }
                $record = $latestLogRecords[$key]
                if (-not $record) { continue }
                $candidates = @(foreach ($gamePid in $orderedGamePids) {
                    $game = $liveInstances[$gamePid]
                    if (-not $game.Invalid -and $game.Root -and $game.Start -and $game.Root.TrimEnd('\') -eq $Mod.Root.TrimEnd('\') -and
                        $record.SeenAt -ge $game.Start.AddSeconds(-1) -and $record.SeenAt -le $game.Observed.AddSeconds(1)) { $gamePid }
                })
                if (-not $candidates.Count) { continue }
                if ($candidates.Count -eq 1) {
                    if ($candidates[0] -in $exactPids) { continue }
                    $session = $liveInstances[$candidates[0]]
                    $named = @($latestOriginPathsById[$key].Values | Where-Object {
                        $_.At -ge $session.Start.AddSeconds(-1) -and $_.At -le $session.Observed.AddSeconds(1)
                    })
                    if ($named.Count -eq 1 -and $named[0].Path -ne $Path) { continue }
                }
                if ($ModEvidenceOnly -and ($candidates.Count -ne 1 -or $enabledModIdCounts[$key] -ne 1)) {
                    if ($null -ne $UnresolvedIds) {
                        $location = if ($candidates.Count -eq 1) { "PID $($candidates[0])" } else { "possible PIDs $($candidates -join ', ')" }
                        $UnresolvedIds[$key] = "Mod ID $id seen | File unresolved | $location | $($enabledModIdCounts[$key]) enabled matches | $($record.Kind) | $(Format-LocalTimestamp $record.SeenAt)"
                    }
                    continue
                }
                $pidText = if ($candidates.Count -eq 1) { "PID $($candidates[0])" } else { "Shared game directory, possible PIDs $($candidates -join ', ')" }
                $shared = if ($enabledModIdCounts[$key] -eq 1 -and $modIdCounts[$key] -gt 1) {
                    ' | Only enabled match on disk (log names the mod ID only)'
                } elseif ($enabledModIdCounts[$key] -gt 1) { " | ID shared by $($enabledModIdCounts[$key]) enabled archives" } else { '' }
                "$($record.Kind) listed mod ID $id | $pidText | $(Format-LocalTimestamp $record.SeenAt) ($($record.DateSource))$shared"
            }
        }
    }
    function Get-CurrentInstanceStatus([string]$Path, $Mod) {
        if ($Path -like '*.disabled') { return 'Disabled on disk.' }
        $active = @(Get-CurrentInstanceEvidence $Path $Mod)
        if ($active) { return ($active -join ' / ') }
        if (-not ($windowsHost -or $IsLinux)) { return 'Live process inspection is unavailable on this platform.' }
        if (-not @($liveInstances.Values | Where-Object { -not $_.Invalid }).Count) { return 'No live Minecraft process identified at scan time.' }
        if (-not @($liveInstances.Values | Where-Object { -not $_.Invalid -and $_.Root }).Count) { return 'Minecraft is running. Its instance directory could not be verified.' }
        'No matching evidence for a live Minecraft instance.'
    }
    function Get-ModifiedAfterRecord([string]$Path, $At) {
        if (-not $At -or -not $files.ContainsKey($Path)) { return }
        $modified = $files[$Path].File.LastWriteTimeUtc
        if ($modified -gt $At.ToUniversalTime()) {
            "File modified after this record | $(Format-LocalTimestamp $modified) | Previously loaded bytes unverified"
        }
    }
    function Get-ModInventoryActivity($Mod, [string]$UnavailableStatus) {
        $unresolved = @{}
        $currentEvidence = @()
        if ($Mod.File -like '*.disabled') {
            $current = 'Disabled on disk'
        } elseif ($UnavailableStatus) {
            $current = $UnavailableStatus
        } else {
            $currentEvidence = @(Get-CurrentInstanceEvidence $Mod.File $Mod -ModEvidenceOnly -UnresolvedIds $unresolved)
            $current = if ($currentEvidence -like 'JVM loaded class *') { 'Loaded (JVM class log)' }
                elseif ($currentEvidence -like '*listed mod ID *') { 'Mod ID listed' }
                elseif ($currentEvidence -like 'Loader discovered this archive *') { 'Archive discovered by loader' }
                elseif ($unresolved.Count) { 'Mod ID seen, file unresolved' }
                else { 'No matching evidence' }
            $currentEvidence += @($unresolved.Values | Sort-Object)
        }
        $origin = $modOriginsByPath["$($Mod.Root)|$($Mod.File)"]
        $classLoad = $jvmArchiveLoads[$Mod.File]
        $lastRecord = @(
            if ($classLoad) { [pscustomobject]@{ At=$classLoad.At; DateSource='JVM log timestamp'; Basis='JVM class-load log named this archive'; Source=$classLoad.Source } }
            if ($origin) { [pscustomobject]@{ At=$origin.At; DateSource=$origin.DateSource; Basis="Loader discovery named this archive ($($origin.Id))"; Source=$origin.Source } }
            foreach ($id in $Mod.Ids) {
                $listing = $loaderRecords["$($Mod.Root)|$id"]
                if ($listing) {
                    [pscustomobject]@{ At=$listing.SeenAt; DateSource=$listing.DateSource; Basis="$($listing.Kind) listed mod ID $id (archive path unverified)"; Source=$listing.Source }
                }
            }
        ) | Sort-Object At -Descending | Select-Object -First 1
        [pscustomobject]@{
            Current = $current
            CurrentEvidence = if ($currentEvidence.Count) { $currentEvidence -join "`n" } else { $current }
            LastSeen = if ($lastRecord.At) { "$(Format-LocalTimestamp $lastRecord.At) ($($lastRecord.DateSource))" }
                elseif ($lastRecord) { 'Record found, timestamp unavailable' } else { 'No matching record' }
            LastSource = if ($lastRecord) { "$($lastRecord.Basis): $($lastRecord.Source)" }
        }
    }
    $liveInventoryStatus = if (-not ($windowsHost -or $IsLinux)) { 'Live inspection unavailable' }
        elseif (-not @($liveInstances.Values | Where-Object { -not $_.Invalid }).Count) { 'No live Minecraft process identified' }
    foreach ($mod in $inventory) {
        $mod.Activity = Get-ModInventoryActivity $mod $liveInventoryStatus
    }
    function Get-ArchiveOriginSummary([string]$Path,$Mod) {
        if ($manifestArchiveSources[$Path]) {
            "Manifest Class-Path reference | Declared by $($manifestArchiveSources[$Path]) | Load unverified by this reference"
        }
        if ($Mod) {
            $origins = @(foreach ($id in $Mod.Ids) {
                $origin = $modOriginRecords["$($Mod.Root)|$id|$Path"]
                if ($origin) { $origin }
            })
            if (-not $origins.Count -and $modOriginsByPath["$($Mod.Root)|$Path"]) {
                $origins = @($modOriginsByPath["$($Mod.Root)|$Path"])
            }
            foreach ($origin in $origins) {
                $time = if ($origin.At) { " | $(Format-LocalTimestamp $origin.At) ($($origin.DateSource))" } else { '' }
                "Loader discovery named this archive for $($origin.Id) at $($origin.Source)$time"
                Get-ModifiedAfterRecord $Path $origin.At
            }
        }
        $loadedClass = $jvmArchiveLoads[$Path]
        if ($loadedClass) {
            $time = if ($loadedClass.At) { Format-LocalTimestamp $loadedClass.At } else { 'Timestamp unavailable' }
            $logLabel = if ($loadedClass.Legacy) { 'Java 8 class-load log' } else { 'JVM class-load log' }
            "$logLabel names this archive for $($loadedClass.Class) | $time | $($loadedClass.Source)"
            Get-ModifiedAfterRecord $Path $loadedClass.At
        }
    }
    function Get-FileTimes([string]$Path) {
        try {
            $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
            "Created $(Format-LocalTimestamp $item.CreationTimeUtc) | Modified $(Format-LocalTimestamp $item.LastWriteTimeUtc)"
        } catch { 'Unavailable' }
    }
    foreach ($line in (@($found.ToArray()) + @($identifiers.ToArray()) + @($review.ToArray()) + @($codeReview.ToArray()))) {
        $parts = $line -split ' \| '
        $file = $parts[-1]
        $reason = switch -Regex ($parts[0]) {
            '^(?:Bytecode behavior:|Declared Mixin hook with gameplay code$)' { $parts[0]; break }
            '^Mace references with combat control' { 'Mace combat automation indicators'; break }
            '^Spear references with combat control' { 'Spear combat automation indicators'; break }
            '^Minecraft version archive integrity$' { "$($parts[0]) ($($parts[1]))"; break }
            '^Duplicate archive entries$' { 'Duplicate archive entries'; break }
            '^Automatic totem equip$' { 'AutoTotem indicator'; break }
            '^Totem reference' { 'Totem reference and inventory API in the same class'; break }
            '^(?:Totem and inventory|Target access and attack) references connected to a client tick$' { $parts[0]; break }
            '^Shield timing' { 'Shield timing change'; break }
            '^Inventory interaction' { 'Inventory interaction'; break }
            '^Inventory packet' { 'Inventory packet calls'; break }
            '^Attack packet' { 'Attack packet calls'; break }
            '^Item-use packet' { 'Item-use packet calls'; break }
            '^Block interaction' { 'Block or player-action packet calls'; break }
            '^Hotbar-selection' { 'Hotbar-selection packet calls'; break }
            '^Packet (?:cancellation hook|redirect hook|argument modification hook) indicator$' { $parts[0]; break }
            '^Bundled ' { "$($parts[0]) ($($parts[1]))"; break }
            '^Possible (?:standalone client|client archive)$' { 'Possible client filename'; break }
            '^Known compiled classes$' { "$($parts[1]) (class fingerprint)"; break }
            '^Known embedded classes$' { "$($parts[1]) (embedded class fingerprint)"; break }
            '^Selected compiled classes$' { "$($parts[1]) (selected class match)"; break }
            '^Standalone publisher and product match$' { $parts[1]; break }
            '^Standalone product and embedded marker match$' { $parts[1]; break }
            '^Related module labels$' { $parts[0]; break }
            '^(?:Targeting and attack-like flow|Totem offhand flow|Reach setter flow|Cleartext combat module labels) \(review\)$' { $parts[0]; break }
            '^Possible opaque string construction \(low confidence\)$' { $parts[0]; break }
            '^(?:Argon namespace and ImmediatelyFast mod ID|Meteor addon entrypoint|Performance mod ID with combat automation evidence|Input or overlay library alongside combat code)$' { $parts[0]; break }
            '^Module class names$' { "Module names ($($parts[1]))"; break }
            default {
                if ($parts[1] -like 'SHA-256 *') { "$($parts[0]) (exact hash)" }
                elseif ($parts[1] -like 'mod ID *') { "$($parts[0]) (mod ID)" }
                else { "$($parts[0]) (code indicator)" }
            }
        }
        if (-not $suspects.ContainsKey($file)) { $suspects[$file] = [System.Collections.Generic.HashSet[string]]::new() }
        [void]$suspects[$file].Add($reason)
        if (-not $evidenceByFile.ContainsKey($file)) { $evidenceByFile[$file] = [System.Collections.Generic.HashSet[string]]::new() }
        [void]$evidenceByFile[$file].Add(($parts[0..($parts.Count - 2)] -join ' | '))
    }
    $genericReasonPattern = '^(?:Declared Mixin hook with gameplay code|Totem and inventory references connected to a client tick|Totem reference and inventory API in the same class|Target access and attack references connected to a client tick|Inventory interaction|Inventory packet calls|Attack packet calls|Item-use packet calls|Block or player-action packet calls|Hotbar-selection packet calls|Packet (?:cancellation hook|redirect hook|argument modification hook) indicator|Possible client filename|Module names \(.+\)|Duplicate archive entries)$'
    if ($jvmLogStatus) {
        $linkedCount = 0
        foreach ($path in @($jvmArchiveLoads.Keys)) {
            if ($suspects.ContainsKey($path)) { $linkedCount++ }
            else { $jvmArchiveLoads.Remove($path) }
        }
        $jvmLogStatus = $jvmLogStatus -replace '^(Read \d+ lines across \d+ logs)\.', ('$1 and linked ' + $linkedCount + ' flagged archives.')
    }
    foreach ($origin in $modOriginRecords.Values) {
        if ($origin.At -and $suspects.ContainsKey($origin.Path)) { Add-Timeline $origin.At 'Loader discovered archive' "$($origin.Id) | $($origin.Path)" $origin.Source }
    }
    foreach ($path in $jvmArchiveLoads.Keys) {
        $row = $jvmArchiveLoads[$path]
        if ($row.Pid -and (Get-LinkedJvmClassLoad $path $inventoryByFile[$path] $row.Pid $row)) { continue }
        if ($row.At) { Add-Timeline $row.At 'JVM class loaded' "$($row.Class) | $path" $row.Source }
    }
    foreach ($entry in $jvmMatchLoads.Values) {
        $path = $entry.Path
        $row = $entry.Load
        if (-not $suspects.ContainsKey($path) -or -not (Get-LinkedJvmClassLoad $path $inventoryByFile[$path] $row.Pid $row)) { continue }
        Add-Timeline $row.At 'JVM class loaded from flagged path' "Minecraft PID $($row.Pid) | Class $($row.Class) | $path | JAR bytes at load time unverified" $row.Source 'ModLoad' -GamePid $row.Pid
    }
    foreach ($path in $suspects.Keys) {
        $mod = $inventoryByFile[$path]
        if (-not $mod) { continue }
        foreach ($id in $mod.Ids) {
            $record = $loaderRecords["$($mod.Root)|$id"]
            if ($record) { Add-Timeline $record.SeenAt 'Mod ID listed' "$id | $($mod.Root)" $record.Source }
        }
    }
    $jfrEvidence = [Collections.Generic.List[string]]::new()
    $jfrStatus = 'No existing recording supplied or declared'
    $jfrPaths = @(@($JfrRecording) + @($declaredJfrRecordings.Keys) | Where-Object { $_ } | Sort-Object -Unique)
    function Read-JfrAgentEvents([string]$Tool,[string]$Path) {
        $config = [Diagnostics.ProcessStartInfo]::new()
        $config.FileName = $Tool
        $config.Arguments = 'print --json --events jdk.JavaAgent,jdk.NativeAgent,jdk.JVMInformation "' + $Path + '"'
        $config.WorkingDirectory = [IO.Path]::GetDirectoryName($Tool)
        $config.UseShellExecute = $false
        $config.CreateNoWindow = $true
        $config.RedirectStandardOutput = $true
        $config.RedirectStandardError = $true
        foreach ($variable in 'JAVA_TOOL_OPTIONS','_JAVA_OPTIONS','JDK_JAVA_OPTIONS','CLASSPATH') { $config.EnvironmentVariables.Remove($variable) }
        $process = [Diagnostics.Process]::Start($config)
        try {
            $process.BeginErrorReadLine()
            $text = [Text.StringBuilder]::new()
            $buffer = [char[]]::new(8192)
            $timer = [Diagnostics.Stopwatch]::StartNew()
            while ($true) {
                $read = $process.StandardOutput.ReadAsync($buffer,0,$buffer.Length)
                if (-not $read.Wait([Math]::Max(1,12000-[int]$timer.ElapsedMilliseconds))) { throw 'JFR reader timed out.' }
                if (-not $read.Result) { break }
                if ($text.Length + $read.Result -gt 2MB) { throw 'JFR output limit reached.' }
                [void]$text.Append($buffer,0,$read.Result)
                if ($timer.ElapsedMilliseconds -ge 12000) { throw 'JFR reader timed out.' }
            }
            if (-not $process.WaitForExit(1000) -or $process.ExitCode -ne 0) { throw 'JFR reader failed.' }
            (ConvertFrom-Json -InputObject $text.ToString() -ErrorAction Stop).recording.events
        } finally {
            try { if (-not $process.HasExited) { $process.Kill() } } catch {}
            $process.Dispose()
        }
    }
    if ($jfrPaths.Count) {
        $jfrTool = $null
        $toolCandidates = @(if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\jfr.exe' }
            Get-Command jfr.exe -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object Source)
        foreach ($candidate in ($toolCandidates | Select-Object -Unique)) {
            $local = Get-LocalJavaPath $candidate
            if (-not $local) { continue }
            try {
                $programRoots = @($env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))
                $trustedRoot = $programRoots | Where-Object { $_ -and $local.StartsWith($_.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase) }
                if (-not $trustedRoot -or [IO.Path]::GetFileName($local) -ine 'jfr.exe') { continue }
                if ([RainCheck.ArchiveIndicators]::LocalDirectoryTarget($local) -ne $local) { continue }
                $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($local)
                if ($version.OriginalFilename -ine 'jfr.exe' -or $version.ProductName -notmatch '(?i)\b(?:Java|OpenJDK|JDK)\b') { continue }
                $signature = Get-AuthenticodeSignature -LiteralPath $local -ErrorAction Stop
                if ($signature.Status -eq 'Valid') { $jfrTool = $local; break }
            } catch {}
        }
        $jfrStatus = 'Verified local JDK Flight Recorder tool unavailable'
        if ($jfrTool) {
            $readCount = 0; $skippedCount = 0
            foreach ($candidate in ($jfrPaths | Select-Object -First 4)) {
                try {
                    $item = Get-Item -LiteralPath $candidate -ErrorAction Stop
                    $path = Get-LocalJavaPath $item.FullName
                    if (-not $path -or $item.PSIsContainer -or $item.Extension -ine '.jfr' -or $item.Length -gt 64MB -or
                        $item.Attributes -band [IO.FileAttributes]::ReparsePoint -or
                        [RainCheck.ArchiveIndicators]::LocalDirectoryTarget($path) -ne $path) { throw 'Unsupported JFR path or size.' }
                    $events = @(Read-JfrAgentEvents $jfrTool $path)
                    $readCount++
                    $metadata = @($events | Where-Object type -eq 'jdk.JVMInformation' | ForEach-Object { "$($_.values.pid)|$($_.values.jvmStartTime)" } | Sort-Object -Unique)
                    $boundPid = 0
                    if ($metadata.Count -eq 1) {
                        $parts = $metadata[0] -split '\|',2
                        $recordingPid = 0
                        $recordingStart = [DateTimeOffset]::MinValue
                        if ([int]::TryParse($parts[0],[ref]$recordingPid) -and
                            [DateTimeOffset]::TryParse($parts[1],[ref]$recordingStart)) {
                            $instance = $liveInstances[$recordingPid]
                            if ($instance -and -not $instance.Invalid -and $instance.Start -and
                                [Math]::Abs(($instance.Start.ToUniversalTime() - $recordingStart.UtcDateTime).TotalSeconds) -le 1) {
                                $boundPid = $recordingPid
                            }
                        }
                    }
                    $seenAgents = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                    foreach ($event in ($events | Where-Object { $_.type -in 'jdk.JavaAgent','jdk.NativeAgent' })) {
                        $values = $event.values
                        $value = if ($values.path) { [string]$values.path } else { [string]$values.name }
                        $agent = $value -replace '.*[\\/]','' -replace '[^\w. +()-]',''
                        if (-not $agent) { $agent = 'unnamed agent' }
                        if ($agent.Length -gt 128) { $agent = $agent.Substring(0,128) }
                        $at = [DateTimeOffset]::MinValue
                        $hasTime = [DateTimeOffset]::TryParse([string]$values.initializationTime,[ref]$at)
                        $time = if ($hasTime) { Format-LocalTimestamp $at.LocalDateTime } else { 'initialization time unavailable' }
                        $session = if ($boundPid) { "Minecraft PID $boundPid" } else { 'Minecraft session unknown' }
                        if ($boundPid -and $hasTime -and ($at.LocalDateTime -lt $instance.Start.AddSeconds(-1) -or $at.LocalDateTime -gt $instance.Observed.AddSeconds(1))) {
                            $session = 'Minecraft session unknown'
                        }
                        $mode = if ($values.dynamic -is [bool]) { if ($values.dynamic) { 'dynamic' } else { 'startup' } } else { 'load mode unknown' }
                        $row = "$($event.type) | $agent | $mode | $time | $session"
                        if ($seenAgents.Add($row)) { $jfrEvidence.Add("$row | $path") }
                        if ($jfrEvidence.Count -ge 40) { break }
                    }
                    if ($jfrEvidence.Count -ge 40) { break }
                } catch { $skippedCount++ }
            }
            $jfrStatus = "Read $readCount recording(s), $skippedCount unavailable or outside limits"
            if ($jfrPaths.Count -gt 4 -or $jfrEvidence.Count -ge 40) { $jfrStatus += ' | report limit reached' }
        }
    }
    $findingPaths = @($suspects.Keys | Where-Object { $behaviorByFile.ContainsKey($_) -or @($suspects[$_] -notmatch $genericReasonPattern).Count })
    $findingPathSet = [Collections.Generic.HashSet[string]]::new([string[]]$findingPaths,[StringComparer]::OrdinalIgnoreCase)
    $reviewPaths = @($suspects.Keys | Where-Object { -not $findingPathSet.Contains($_) })
    $reviewGroups = @($reviewPaths | Group-Object { if ($archiveFingerprints.ContainsKey($_)) { $archiveFingerprints[$_] } else { $_ } } |
        Sort-Object { [IO.Path]::GetFileName((($_.Group | Sort-Object)[0])) },Name)
    $runningTools = @{}
    $liveToolIntervals = [Collections.Generic.List[object]]::new()
    $toolNames = @($suspects.Keys | Where-Object { [IO.Path]::GetExtension($_) -eq '.exe' } | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) } | Sort-Object -Unique)
    $macroProcesses = @(foreach ($process in (Get-Process -ErrorAction SilentlyContinue)) {
        $macro = $process.ProcessName -match '^(?:AutoHotkey(?:U32|U64|A32|32|64)?|AutoIt3(?:_x64)?|TinyTask|OPAutoClicker|GS Auto Clicker|AutoClicker)$'
        if (-not $macro -and $process.ProcessName -notin $toolNames) { continue }
        $observedAt = Get-Date
        $observed = Format-LocalTimestamp $observedAt
        $path = $null
        $start = 'unavailable'
        $startedAt = $null
        try { $startedAt = $process.StartTime; if ($startedAt) { $start = Format-LocalTimestamp $startedAt } } catch {}
        try { $path = $process.Path } catch {}
        $description = "$($process.ProcessName) | PID $($process.Id) | Started $start | Observed $observed"
        if ($path -and $suspects.ContainsKey($path)) { $runningTools[$path] = @($runningTools[$path] | Where-Object { $_ }) + $description }
        if ($path -and $startedAt -and $startedAt -le $observedAt -and ($macro -or $suspects.ContainsKey($path))) {
            $liveToolIntervals.Add([pscustomobject]@{ Path=$path; Pid=$process.Id; Start=$startedAt; End=$observedAt; EndKind='observed'; Identity='live executable path'; Source='Live process' })
        }
        if ($macro) { $description }
    })
    $nativeExecutableSources = @{}
    Start-ScanPhase 'Windows history and platform evidence'
    if ($windowsHost) { Show-ScanStatus 96 'Checking Windows history' -Stage }
    $history = [Collections.Generic.List[object]]::new()
    $bamHistory = [Collections.Generic.List[object]]::new()
    $deletionHistory = [Collections.Generic.List[object]]::new()
    $binRemovals = [Collections.Generic.List[object]]::new()
    $binStates = [Collections.Generic.List[string]]::new()
    $inventoryEvidence = @{}
    $removableHistory = [Collections.Generic.List[object]]::new()
    $since = (Get-Date).AddHours(-$HistoryHours)
    $macroPaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in $macroEvidence) {
        if ($entry.Path -match '\.(?:ahk2?|au3)$') { [void]$macroPaths.Add($entry.Path) }
    }
    $macroLaunches = @{}
    $interpreterPattern = '(?:^|\\)(?:AutoHotkey(?:U32|U64|A32|32|64|UX)?|AutoIt3(?:_x64)?)\.exe$'
    function Add-MacroLaunch([string]$Image, [string]$Command, [string]$WorkingDirectory, [datetime]$At, [string]$Source, [string]$ProcessId) {
        if (-not $macroPaths.Count -or $Image -notmatch $interpreterPattern -or -not $Command -or $At -gt (Get-Date).AddMinutes(5)) { return }
        $autoIt = [IO.Path]::GetFileNameWithoutExtension($Image) -match '^AutoIt3'
        $argv = [RainCheck.JavaArguments]::FromCommandLine($Command)
        for ($index=1; $index -lt $argv.Count; $index++) {
            $arg = $argv[$index]
            if ($arg -match '^/(?:validate|iLib|launch|run)(?:$|[ =])') { return }
            if ($arg -match '^/(?:force|f|restart|r|ErrorStdOut(?:=.*)?|Debug(?:=.*)?|CP\d+|script)$') { continue }
            if ($arg -ieq '/include') { $index++; continue }
            if ($autoIt -and $arg -notmatch '\.au3$') { return }
            if (-not $autoIt -and $arg -notmatch '\.ahk2?$') { return }
            $path = $arg.Replace('/','\')
            if ($path -notmatch '^[A-Z]:\\' -and $path -notmatch '^[:\\]|:' -and $WorkingDirectory -match '^[A-Z]:\\') {
                $path = [IO.Path]::Combine($WorkingDirectory, $path)
            }
            $path = Get-LocalJavaPath $path
            if ($path -and $macroPaths.Contains($path) -and (-not $macroLaunches[$path] -or $macroLaunches[$path].At -lt $At)) {
                $macroLaunches[$path] = [pscustomobject]@{ At=$At; Source=$Source }
            }
            if ($path -and $macroPaths.Contains($path)) {
                $pidLabel = if ($ProcessId) { "PID $ProcessId | " } else { '' }
                Add-Timeline $At 'Interpreter started with flagged script' "${pidLabel}Script: $path | Interpreter: $Image | Script activation unverified" $Source 'Execution'
            }
            return
        }
    }
    $macroLiveStatus = 'Unavailable'
    if ($windowsHost -and $macroPaths.Count) {
        try {
            foreach ($running in (Get-CimInstance -ClassName Win32_Process -Filter "Name LIKE 'AutoHotkey%.exe' OR Name = 'AutoIt3.exe' OR Name = 'AutoIt3_x64.exe'" -ErrorAction Stop)) {
                $interpreter = if ($running.ExecutablePath -match '\\AutoIt3(?:_x64)?\.exe$') { 'AutoIt' } else { 'AutoHotkey' }
                if ($running.CreationDate) { Add-MacroLaunch $running.ExecutablePath $running.CommandLine '' $running.CreationDate "Live $interpreter process" $running.ProcessId }
            }
            $macroLiveStatus = 'Checked'
        } catch {}
    }
    $instancePrefixes = @($roots | ForEach-Object { $_.TrimEnd('\') + '\' })
    function Test-TrackedPath([string]$Path, [switch]$IncludeGameFiles) {
        if ($Path -notmatch '(?i)^[A-Z]:\\[^\r\n|]+$') { return $false }
        if ($suspects.ContainsKey($Path) -or $inventoryEvidence.ContainsKey($Path)) { return $true }
        $name = [IO.Path]::GetFileNameWithoutExtension($Path)
        if ($name -match $standaloneNames -or $name -match '^(?:AutoHotkey(?:U32|U64|A32|32|64)?|AutoIt3(?:_x64)?|TinyTask|OPAutoClicker|GS Auto Clicker|AutoClicker)$') { return $true }
        $extension = [IO.Path]::GetExtension($Path)
        if (-not $IncludeGameFiles -or $extension -notin '.jar','.zip','.exe','.dll','.ahk','.ahk2') { return $false }
        if ($extension -in '.jar','.ahk','.ahk2') { return $true }
        foreach ($root in $instancePrefixes) {
            if ($Path.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) { return $true }
        }
        return $false
    }
    function Add-History([datetime]$At,[string]$Path,[string]$Action,[string]$Source,[string]$PreviousPath,[switch]$Deletion) {
        if ($At -ge $since -and $At -le (Get-Date).AddMinutes(5)) {
            $record = [pscustomobject]@{ At=$At; Path=$Path; Action=$Action; Source=$Source; PreviousPath=$PreviousPath }
            if ($Source -eq 'Windows BAM') { $bamHistory.Add($record) }
            if ($Deletion) { $deletionHistory.Add($record) }
            $history.Add($record)
            Add-Timeline $At $Action $Path $Source
        }
    }
    function ConvertTo-VolumeSerial([string]$Value) {
        if ($Value -match '^(?:0x)?([a-f0-9]{4})-?([a-f0-9]{4})$') {
            return ($Matches[1] + $Matches[2]).ToUpperInvariant()
        }
    }
    function Resolve-RemovableFinding([string]$Path, [string]$Serial) {
        if (-not $Serial -or -not $removableRoots.ContainsKey($Serial) -or
            $Path -notmatch '^[A-Z]:\\(?<relative>[^:\p{C}|]+)$' -or $Matches.relative -match '(?:^|\\)\.{1,2}(?:\\|$)') { return }
        $relative = $Matches.relative
        if ($removableRoots[$Serial].Count -ne 1) { return }
        $current = Join-Path $removableRoots[$Serial][0] $relative
        if ($suspects.ContainsKey($current)) { $current }
    }
    $recycledFindings = @{}
    $scanPrivileges = if ($windowsHost) { 'Windows privileges: Unavailable' } else { 'Windows privileges: Not applicable' }
    if ($windowsHost) {
    $amcacheStatus = 'No inventory CSV supplied'
    if (-not $AmcacheCsv) { $AmcacheCsv = Get-CheckerConfigPath 'amcache.csv' 'Rains Cheat Finder' }
    $inventoryReferences = @{}
    foreach ($reference in $signatures.Values) {
        if (-not $reference.AmcacheSha1) { continue }
        $key = "$($reference.AmcacheSha1)|$($reference.Bytes)"
        if ($inventoryReferences.ContainsKey($key)) { $inventoryReferences[$key] = $null }
        else { $inventoryReferences[$key] = $reference }
    }
    function Add-AmcacheInventory($Row, [string]$Source) {
        $path = if ($Row.FullPath) { $Row.FullPath } else { $Row.LowerCaseLongPath }
        $sha1 = if ($Row.SHA1) { $Row.SHA1 } elseif ($Row.Hash) { $Row.Hash } else { $Row.FileId -replace '^0000(?=[a-f0-9]{40}$)' }
        $size = [long]0
        if ($path -notmatch '^[A-Z]:\\[^:\p{C}|]{1,1500}\.exe$' -or $sha1 -notmatch '^[a-f0-9]{40}$' -or
            -not [long]::TryParse($Row.Size,[ref]$size) -or $size -lt 1 -or $size -gt 31MB) { return }
        $previous = $inventoryEvidence[$path]
        if ($previous -and $previous.Sha1 -ne $sha1) {
            $previous.Conflict = $true
            return
        }
        $reference = $inventoryReferences["$sha1|$size"]
        if (-not $reference) { return }
        $stamp = [datetimeoffset]::MinValue
        $rawStamp = if ($Row.KeyLastWriteTimestamp) { $Row.KeyLastWriteTimestamp } else { $Row.LastModified }
        $inventoryTime = if ([datetimeoffset]::TryParse($rawStamp,$dateCulture,'AssumeUniversal',[ref]$stamp)) { $stamp.LocalDateTime }
        if (-not $previous -or (-not $previous.Conflict -and $inventoryTime -and $inventoryTime -gt $previous.At)) {
            $inventoryEvidence[$path] = [pscustomobject]@{ Name=$reference.Name; Path=$path; Sha1=$sha1.ToUpperInvariant()
                At=$inventoryTime; Conflict=$false; Source=$Source }
        }
    }
    function Read-AmcacheHive([string]$SourcePath) {
        $scratch = Join-Path $tempDirectory ('RainCheck-Amcache-' + [guid]::NewGuid() + '.hve')
        $hive = $null
        $filesKey = $null
        try {
            $source = [IO.File]::Open($SourcePath,'Open','Read','ReadWrite, Delete')
            try {
                if ($source.Length -gt 64MB) { return 'Hive exceeds the 64 MiB read limit' }
                $copy = [IO.File]::Open($scratch,'CreateNew','Write','None')
                try {
                    $buffer = [byte[]]::new(65536)
                    while (($length = $source.Read($buffer,0,$buffer.Length)) -gt 0) {
                        if ($copy.Length + $length -gt 64MB) { return 'Hive exceeds the 64 MiB read limit' }
                        $copy.Write($buffer,0,$length)
                    }
                } finally { $copy.Dispose() }
            } finally { $source.Dispose() }
            $handle = [RainCheck.ArchiveIndicators]::OpenAppHive($scratch)
            try {
                $hive = [Microsoft.Win32.RegistryKey]::FromHandle($handle)
                $filesKey = $hive.OpenSubKey('Root\InventoryApplicationFile')
                if (-not $filesKey) { return 'No supported file inventory in the hive snapshot' }
                $names = $filesKey.GetSubKeyNames()
                foreach ($name in ($names | Select-Object -First 50000)) {
                    $key = $filesKey.OpenSubKey($name)
                    if (-not $key) { continue }
                    try {
                        $fileId = [string]$key.GetValue('FileId')
                        $size = $key.GetValue('Size')
                        if ($fileId -notmatch '^0000(?<sha1>[a-f0-9]{40})$') { continue }
                        $sha1 = $Matches.sha1
                        $path = [string]$key.GetValue('LowerCaseLongPath')
                        if (-not $inventoryReferences.ContainsKey("$sha1|$size") -and -not $inventoryEvidence.ContainsKey($path)) { continue }
                        $lastWrite = [RainCheck.ArchiveIndicators]::RegistryLastWrite($key.Handle)
                        Add-AmcacheInventory @{ FullPath=$path; SHA1=$sha1; Size=$size; LastModified=$(if ($lastWrite) { $lastWrite.ToString('o') }) } 'Amcache hive snapshot'
                    } finally { $key.Dispose() }
                }
                $status = "Read hive snapshot | $($inventoryEvidence.Count) catalog paths"
                if ($names.Count -gt 50000) { $status += ' | Row limit reached' }
                $status
            } finally {
                if ($filesKey) { $filesKey.Dispose() }
                if ($hive) { $hive.Dispose() }
                $handle.Dispose()
            }
        } catch {
            $cause = $_.Exception.GetBaseException()
            if ($cause -is [UnauthorizedAccessException] -or ($cause -is [ComponentModel.Win32Exception] -and $cause.NativeErrorCode -eq 5)) {
                'Hive access denied | A file inventory CSV can be supplied'
            } else { 'Hive snapshot unavailable or unreadable' }
        } finally {
            foreach ($suffix in '','.LOG','.LOG1','.LOG2') {
                try { [IO.File]::Delete($scratch + $suffix) } catch {}
            }
        }
    }
    try {
        if (Test-Path -LiteralPath $AmcacheCsv -PathType Leaf) {
            $csv = Get-Item -LiteralPath $AmcacheCsv -ErrorAction Stop
            if ($csv.Length -gt 16MB -or ($csv.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsupported Amcache export.' }
            $rowCount = 0
            foreach ($row in (Import-Csv -LiteralPath $csv.FullName)) {
                if (++$rowCount -gt 50000) { break }
                Add-AmcacheInventory $row 'Imported Amcache inventory'
            }
            $amcacheStatus = "Imported $([Math]::Min($rowCount,50000)) rows | $($inventoryEvidence.Count) catalog paths"
            if ($rowCount -gt 50000) { $amcacheStatus += ' | Row limit reached' }
        } elseif ($PSBoundParameters.ContainsKey('AmcacheCsv')) {
            $amcacheStatus = 'Requested inventory export unavailable'
        } elseif ($inventoryReferences.Count) {
            $amcacheStatus = Read-AmcacheHive (Join-Path $env:WINDIR 'appcompat\Programs\Amcache.hve')
        } else {
            $amcacheStatus = 'No standalone SHA-1 catalog references configured'
        }
    } catch { $amcacheStatus = 'Inventory export could not be read' }
    $removableRoots = @{}
    $findingUsbDevices = @{}
    $removableStatus = 'Checked mounted removable volume IDs'
    try {
        foreach ($volume in (Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=2' -ErrorAction Stop)) {
            $serial = ConvertTo-VolumeSerial $volume.VolumeSerialNumber
            if (-not $serial -or $volume.DeviceID -notmatch '^[A-Z]:$') { continue }
            if (-not $removableRoots.ContainsKey($serial)) { $removableRoots[$serial] = [Collections.Generic.List[string]]::new() }
            $removableRoots[$serial].Add("$($volume.DeviceID)\")
        }
    } catch { $removableStatus = 'Mounted removable volume IDs unavailable' }
    try {
        foreach ($disk in (Get-CimInstance -ClassName Win32_DiskDrive -Filter "InterfaceType='USB' OR PNPDeviceID LIKE 'USBSTOR%'" -ErrorAction Stop | Select-Object -First 16)) {
            $diskRoots = [Collections.Generic.List[string]]::new()
            foreach ($partition in (Get-CimAssociatedInstance -InputObject $disk -Association Win32_DiskDriveToDiskPartition -ErrorAction Stop)) {
                foreach ($volume in (Get-CimAssociatedInstance -InputObject $partition -Association Win32_LogicalDiskToPartition -ErrorAction Stop)) {
                    $serial = ConvertTo-VolumeSerial $volume.VolumeSerialNumber
                    if (-not $serial -or $volume.DeviceID -notmatch '^[A-Z]:$') { continue }
                    if (-not $removableRoots.ContainsKey($serial)) { $removableRoots[$serial] = [Collections.Generic.List[string]]::new() }
                    $root = "$($volume.DeviceID)\"
                    $diskRoots.Add($root)
                    if ($root -notin $removableRoots[$serial]) { $removableRoots[$serial].Add($root) }
                }
            }
            if ($disk.PNPDeviceID -and $diskRoots.Count) {
                $names = @(foreach ($path in $suspects.Keys) {
                    if ([IO.Path]::GetPathRoot($path) -in $diskRoots) { [IO.Path]::GetFileName($path) -replace '[\p{C}|]',' ' }
                })
                if ($names.Count) { $findingUsbDevices[$disk.PNPDeviceID] = ($names | Sort-Object -Unique | Select-Object -First 3) -join ', ' }
            }
        }
    } catch { $removableStatus += ' | USB disk associations unavailable' }
    $usnStatus = [Collections.Generic.List[string]]::new()
    $journalRanges = [Collections.Generic.List[string]]::new()
    $prefetchJournalParentRead = $false
    Start-ScanPhase 'NTFS journal'
    if ($FullScan) {
        try {
            if (-not ('RainCheck.NtfsHistory' -as [type])) {
                Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32.SafeHandles;

namespace RainCheck {
    public static class NtfsHistory {
        private const uint QueryJournal = 0x000900f4, ReadJournal = 0x000900bb;
        private const uint DataOverwrite = 0x1, DataTruncation = 0x4, FileCreate = 0x100;
        private const uint FileDelete = 0x200, RenameOld = 0x1000, RenameNew = 0x2000;
        private const uint SecurityChange = 0x800;
        private const uint Names = FileDelete | RenameOld | RenameNew;
        private const uint Content = DataOverwrite | DataTruncation | FileCreate;
        private const long Window = 32L * 1024 * 1024;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr security,
            uint disposition, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool DeviceIoControl(SafeFileHandle handle, uint code, byte[] input, int inputSize,
            [Out] byte[] output, int outputSize, out int transferred, IntPtr overlapped);

        [StructLayout(LayoutKind.Sequential)]
        private struct FileInformation {
            public uint Attributes;
            public System.Runtime.InteropServices.ComTypes.FILETIME Created, Accessed, Written;
            public uint Volume, SizeHigh, SizeLow, Links, IdHigh, IdLow;
        }
        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool GetFileInformationByHandle(SafeFileHandle handle, out FileInformation information);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool GetVolumeNameForVolumeMountPoint(string root, StringBuilder name, int length);

        public static string GetFileIdentity(string path) {
            using (var handle = CreateFile(path, 0x80, 7, IntPtr.Zero, 3, 0x00200000, IntPtr.Zero)) {
                FileInformation info;
                if (handle.IsInvalid || !GetFileInformationByHandle(handle, out info) ||
                    (info.Attributes & (0x400 | 16)) != 0 || info.Links < 2 || (info.IdHigh | info.IdLow) == 0) return null;
                var name = new StringBuilder(80);
                if (!GetVolumeNameForVolumeMountPoint(Path.GetPathRoot(path), name, name.Capacity)) return null;
                return name.ToString() + ":" + info.Volume.ToString("X8") + ":" + info.IdHigh.ToString("X8") + info.IdLow.ToString("X8");
            }
        }

        public static DateTime? GetJournalFileCreation(string drive) {
            using (var handle = CreateFile(@"\\?\" + drive + @"$Extend\$UsnJrnl", 0x80, 7, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero)) {
                FileInformation info;
                if (handle.IsInvalid || !GetFileInformationByHandle(handle, out info)) return null;
                long ticks = ((long)info.Created.dwHighDateTime << 32) | (uint)info.Created.dwLowDateTime;
                return ticks > 0 ? (DateTime?)DateTime.FromFileTimeUtc(ticks) : null;
            }
        }

        private static Dictionary<ulong, string> ReadParentPaths(string drive, string[] directories) {
            var paths = new Dictionary<ulong, string>();
            foreach (string path in directories) {
                if (!path.StartsWith(drive, StringComparison.OrdinalIgnoreCase) || paths.Count >= 2048) continue;
                using (var handle = CreateFile(path, 0x80, 7, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero)) {
                    FileInformation info;
                    if (handle.IsInvalid || !GetFileInformationByHandle(handle, out info) ||
                        (info.Attributes & 0x400) != 0 || (info.Attributes & 16) == 0) continue;
                    paths[((ulong)info.IdHigh << 32) | info.IdLow] = path;
                }
            }
            return paths;
        }

        public sealed class Entry {
            public bool Directory { get; set; }
            public ulong FileId { get; set; }
            public ulong ParentId { get; set; }
            public bool HasFileId { get; set; }
            public string Path { get; set; }
            public string PreviousPath { get; set; }
            public string PreviousName { get; set; }
            public DateTime Time { get; set; }
            public string Name { get; set; }
            public string Action { get; set; }
            public uint Reason { get; set; }
            public long Usn { get; set; }
            public bool HistoricalPath { get; set; }
        }

        public sealed class Sample {
            public ulong Id { get; set; }
            public long First { get; set; }
            public long End { get; set; }
            public long SampleStart { get; set; }
            public long SampleEnd { get; set; }
            public Entry[] Records { get; set; }
            public string VolumeId { get; set; }
            public bool PrefetchParentRead { get; set; }
            public bool DirectoryHistoryLimited { get; set; }
            public bool HistoricalFileLimit { get; set; }
            public bool HistoricalLimit { get { return DirectoryHistoryLimited || HistoricalFileLimit || SampleEnd < End; } }
            public int HistoricalPaths { get; set; }
        }

        // Directory state is keyed by the full file reference, including its NTFS sequence.
        public static void ReconstructHistoricalPaths(Entry[] files, Entry[] directories, Dictionary<ulong, string> anchors) {
            var byId = new Dictionary<ulong, List<Entry>>();
            var anchorIds = new Dictionary<string, ulong>(StringComparer.OrdinalIgnoreCase);
            foreach (var anchor in anchors) anchorIds[anchor.Value] = anchor.Key;
            foreach (Entry directory in directories) {
                if (!directory.Directory || !directory.HasFileId || directory.FileId == 0) continue;
                List<Entry> timeline;
                if (!byId.TryGetValue(directory.FileId, out timeline)) byId.Add(directory.FileId, timeline = new List<Entry>());
                timeline.Add(directory);
            }
            foreach (List<Entry> timeline in byId.Values) timeline.Sort((left, right) => left.Usn.CompareTo(right.Usn));
            foreach (Entry file in files) {
                if (file.Directory || !file.HasFileId || file.ParentId == 0) continue;
                bool historical;
                string parent = ResolveHistoricalParent(file.ParentId, file.Usn, byId, anchors, anchorIds, 0, out historical);
                if (historical) {
                    file.Path = parent == null ? null : Path.Combine(parent, file.Name);
                    file.HistoricalPath = file.Path != null;
                }
            }
        }

        private static string ResolveHistoricalParent(ulong id, long usn, Dictionary<ulong, List<Entry>> byId,
            Dictionary<ulong, string> anchors, Dictionary<string, ulong> anchorIds, int depth, out bool historical) {
            historical = false;
            if (depth >= 16 || id == 0) return null;
            List<Entry> entries;
            if (!byId.TryGetValue(id, out entries)) {
                string anchor;
                if (!anchors.TryGetValue(id, out anchor)) return null;
                for (string ancestor = Path.GetDirectoryName(anchor); ancestor != null; ancestor = Path.GetDirectoryName(ancestor)) {
                    ulong ancestorId;
                    if (!anchorIds.TryGetValue(ancestor, out ancestorId) || !byId.ContainsKey(ancestorId)) continue;
                    bool moved;
                    string oldAncestor = ResolveHistoricalParent(ancestorId, usn, byId, anchors, anchorIds, depth + 1, out moved);
                    historical = true;
                    return oldAncestor == null ? null : Path.Combine(oldAncestor, anchor.Substring(ancestor.Length).TrimStart('\\'));
                }
                return anchor;
            }
            historical = true;
            int lo = 0, hi = entries.Count;
            while (lo < hi) {
                int mid = lo + (hi - lo) / 2;
                if (entries[mid].Usn < usn) lo = mid + 1; else hi = mid;
            }
            Entry state;
            if (lo > 0) {
                state = entries[lo - 1];
                if ((state.Reason & (FileDelete | RenameOld)) != 0 || (state.Reason & (FileCreate | RenameNew)) == 0) return null;
            } else {
                state = entries[0];
                if ((state.Reason & (FileDelete | RenameOld)) == 0 || (state.Reason & (FileCreate | RenameNew)) != 0) return null;
            }
            if (state.ParentId == id) return null;
            bool parentHistorical;
            string parent = ResolveHistoricalParent(state.ParentId, usn, byId, anchors, anchorIds, depth + 1, out parentHistorical);
            return parent == null ? null : Path.Combine(parent, state.Name);
        }

        public static Sample Read(string drive, DateTime since, string[] names, string standalonePattern, string archivePattern, string[] directories, string[] trackedPaths, string prefetchFolder) {
            if (drive == null || !Regex.IsMatch(drive, @"\A[A-Za-z]:\\\z"))
                throw new ArgumentException("Expected a local drive letter.");
            var known = new HashSet<string>(names, StringComparer.OrdinalIgnoreCase);
            var tracked = new HashSet<string>(trackedPaths, StringComparer.OrdinalIgnoreCase);
            var options = RegexOptions.IgnoreCase | RegexOptions.CultureInvariant;
            var standalone = new Regex(standalonePattern, options);
            var archive = new Regex(archivePattern, options);
            var found = new Queue<Entry>();
            var trackedChanges = new Queue<Entry>();
            var previousNames = new Dictionary<ulong, Entry>();
            var directoryHistory = new List<Entry>();
            var historicalFiles = new Queue<Entry>();
            var trackedNames = new HashSet<string>(known, StringComparer.OrdinalIgnoreCase);
            foreach (string path in trackedPaths) trackedNames.Add(Path.GetFileName(path));
            var sample = new Sample();
            using (var volume = CreateFile(@"\\.\" + drive.TrimEnd('\\'), 0x80000000, 7, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
                if (volume.IsInvalid) throw new Win32Exception(Marshal.GetLastWin32Error());
                var journal = new byte[80];
                int count;
                if (!DeviceIoControl(volume, QueryJournal, null, 0, journal, journal.Length, out count, IntPtr.Zero))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                if (count < 24) throw new InvalidDataException("Truncated journal metadata.");
                var parents = ReadParentPaths(drive, directories);
                var scopedDirectories = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { drive };
                foreach (string directory in directories) {
                    if (!directory.StartsWith(drive, StringComparison.OrdinalIgnoreCase)) continue;
                    for (string ancestor = directory; ancestor != null && scopedDirectories.Count < 2048; ancestor = Path.GetDirectoryName(ancestor))
                        scopedDirectories.Add(ancestor);
                }
                ulong? prefetchId = null;
                foreach (var directory in parents) {
                    if (String.Equals(directory.Value + "\\", prefetchFolder, StringComparison.OrdinalIgnoreCase)) {
                        prefetchId = directory.Key;
                        sample.PrefetchParentRead = true;
                        break;
                    }
                }
                long end = BitConverter.ToInt64(journal, 16);
                // Start at the first retained record or a journal page boundary within the capture window.
                long current = Math.Max(BitConverter.ToInt64(journal, 8), (end - Window) & ~4095L);
                sample.Id = BitConverter.ToUInt64(journal, 0);
                sample.First = BitConverter.ToInt64(journal, 8);
                sample.End = end;
                sample.SampleStart = current;
                var volumeName = new StringBuilder(80);
                if (GetVolumeNameForVolumeMountPoint(drive, volumeName, volumeName.Capacity)) {
                    Match name = Regex.Match(volumeName.ToString(), @"\{([0-9a-fA-F-]{36})\}");
                    if (name.Success) sample.VolumeId = name.Groups[1].Value;
                }
                var request = new byte[48];
                Buffer.BlockCopy(BitConverter.GetBytes(Names | Content | (prefetchId.HasValue ? SecurityChange : 0)), 0, request, 8, 4);
                Buffer.BlockCopy(journal, 0, request, 32, 8);
                request[40] = 2;
                request[42] = 3;
                var data = new byte[1024 * 1024];
                for (int batch = 0; current < end && batch < 64; batch++) {
                    Buffer.BlockCopy(BitConverter.GetBytes(current), 0, request, 0, 8);
                    if (!DeviceIoControl(volume, ReadJournal, request, request.Length, data, data.Length, out count, IntPtr.Zero))
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                    if (count < 8) throw new InvalidDataException("Truncated journal response.");
                    for (int offset = 8; offset < count;) {
                        if (count - offset < 8) throw new InvalidDataException("Truncated journal record.");
                        int length = BitConverter.ToInt32(data, offset);
                        if (length < 8 || length > count - offset) throw new InvalidDataException("Invalid journal record size.");
                        Entry entry = ParseRecord(data, offset, length, since, true);
                        if (entry != null) {
                            if (entry.Directory && entry.HasFileId && (entry.Reason & (Names | FileCreate)) != 0) {
                                if (directoryHistory.Count < 8192) directoryHistory.Add(entry);
                                else sample.DirectoryHistoryLimited = true;
                            }
                            string directory;
                            if (entry.HasFileId && parents.TryGetValue(entry.ParentId, out directory))
                                entry.Path = Path.Combine(directory, entry.Name);
                            bool isTracked = entry.Path != null && tracked.Contains(entry.Path);
                            bool isPrefetch = entry.Path != null && prefetchFolder != null &&
                                entry.Path.StartsWith(prefetchFolder, StringComparison.OrdinalIgnoreCase) &&
                                entry.Name.EndsWith(".pf", StringComparison.OrdinalIgnoreCase);
                            bool prefetchDirectoryChange = entry.HasFileId && entry.Directory &&
                                prefetchId == entry.FileId && (entry.Reason & SecurityChange) != 0;
                            if (!entry.Directory && entry.HasFileId && (entry.Reason & Names) != 0 &&
                                (isTracked || (entry.Reason & RenameNew) != 0 || trackedNames.Contains(entry.Name) ||
                                 archive.IsMatch(entry.Name) || Regex.IsMatch(entry.Name, @"\.(?:jar|zip)(?:\.disabled)?$", options) ||
                                 (Regex.IsMatch(entry.Name, @"\.(?:exe|dll|msi)$", options) && standalone.IsMatch(Path.GetFileNameWithoutExtension(entry.Name))))) {
                                if (historicalFiles.Count == 8192) { historicalFiles.Dequeue(); sample.HistoricalFileLimit = true; }
                                historicalFiles.Enqueue(entry);
                            }
                            if (prefetchDirectoryChange) entry.Path = prefetchFolder.TrimEnd('\\');
                            if ((isTracked && (entry.Reason & Content) != 0) ||
                                (isPrefetch && (entry.Reason & (Names | SecurityChange)) != 0) || prefetchDirectoryChange) {
                                if (trackedChanges.Count == 100) trackedChanges.Dequeue();
                                trackedChanges.Enqueue(entry);
                            }
                            if (entry.Directory || (entry.Reason & Names) == 0) { offset += length; continue; }
                            bool matched = isTracked || known.Contains(entry.Name) || archive.IsMatch(entry.Name) ||
                                (entry.Path != null && Regex.IsMatch(entry.Name, @"\.(?:jar|zip)(?:\.disabled)?$", options)) ||
                                (Regex.IsMatch(entry.Name, @"\.(?:exe|dll|msi)$", options) &&
                                 standalone.IsMatch(Path.GetFileNameWithoutExtension(entry.Name)));
                            Entry prior;
                            if (entry.HasFileId && entry.Action == "New name recorded" &&
                                previousNames.TryGetValue(entry.FileId, out prior)) {
                                previousNames.Remove(entry.FileId);
                                if (entry.Time >= prior.Time && entry.Time - prior.Time <= TimeSpan.FromSeconds(10)) {
                                    entry.PreviousName = prior.Name;
                                    entry.PreviousPath = prior.Path;
                                    matched = true;
                                }
                            }
                            if (matched) {
                                if (entry.HasFileId && entry.Action == "Previous name recorded" && previousNames.Count < 4096)
                                    previousNames[entry.FileId] = entry;
                                if (found.Count == 100) found.Dequeue();
                                found.Enqueue(entry);
                            }
                        }
                        offset += length;
                    }
                    long next = BitConverter.ToInt64(data, 0);
                    if (next <= current) break;
                    current = next;
                }
                sample.SampleEnd = Math.Min(current, end);
                if (!sample.DirectoryHistoryLimited && current >= end && directoryHistory.Count != 0) {
                    var candidates = historicalFiles.ToArray();
                    var anchors = ReadParentPaths(drive, new List<string>(scopedDirectories).ToArray());
                    ReconstructHistoricalPaths(candidates, directoryHistory.ToArray(), anchors);
                    var added = new Queue<Entry>();
                    var earlier = new Dictionary<ulong, Entry>();
                    var existing = new HashSet<Entry>(found);
                    existing.UnionWith(trackedChanges);
                    foreach (Entry entry in candidates) {
                        bool relevantHistory = entry.HistoricalPath &&
                            (tracked.Contains(entry.Path) || trackedNames.Contains(entry.Name) || archive.IsMatch(entry.Name) ||
                             (Regex.IsMatch(entry.Name, @"\.(?:jar|zip)(?:\.disabled)?$", options) &&
                              entry.Path.IndexOf(@"\mods\", StringComparison.OrdinalIgnoreCase) >= 0) ||
                             (Regex.IsMatch(entry.Name, @"\.(?:exe|dll|msi)$", options) && standalone.IsMatch(Path.GetFileNameWithoutExtension(entry.Name))));
                        if (entry.Action == "Previous name recorded" && (relevantHistory || existing.Contains(entry))) earlier[entry.FileId] = entry;
                        Entry old;
                        if (entry.Action == "New name recorded" && earlier.TryGetValue(entry.FileId, out old)) {
                            earlier.Remove(entry.FileId);
                            if (entry.Time >= old.Time && entry.Time - old.Time <= TimeSpan.FromSeconds(10)) {
                                entry.PreviousPath = old.Path;
                                entry.PreviousName = old.Name;
                                if (old.HistoricalPath) relevantHistory = true;
                            }
                        }
                        if (!relevantHistory || existing.Contains(entry)) continue;
                        if (added.Count == 100) added.Dequeue();
                        added.Enqueue(entry);
                    }
                    foreach (Entry entry in added) found.Enqueue(entry);
                }
            }
            var records = new List<Entry>(found);
            foreach (Entry entry in trackedChanges) if (!records.Contains(entry)) records.Add(entry);
            foreach (Entry entry in records) if (entry.HistoricalPath) sample.HistoricalPaths++;
            sample.Records = records.ToArray();
            return sample;
        }

        private static Entry Parse(byte[] data, int offset, int length, DateTime since) {
            return ParseRecord(data, offset, length, since, false);
        }

        private static Entry ParseRecord(byte[] data, int offset, int length, DateTime since, bool includeDirectoryHistory) {
            int version = BitConverter.ToUInt16(data, offset + 4);
            int shift = version == 2 ? 0 : version == 3 ? 16 : -1;
            if (shift < 0 || length < 60 + shift) return null;
            uint reason = BitConverter.ToUInt32(data, offset + 40 + shift);
            uint attributes = BitConverter.ToUInt32(data, offset + 52 + shift);
            int nameLength = BitConverter.ToUInt16(data, offset + 56 + shift);
            int nameOffset = BitConverter.ToUInt16(data, offset + 58 + shift);
            long stamp = BitConverter.ToInt64(data, offset + 32 + shift);
            bool directory = (attributes & 16) != 0;
            if (stamp <= 0 || (directory && (reason & SecurityChange) == 0 && (!includeDirectoryHistory || (reason & (Names | FileCreate)) == 0)) ||
                (reason & (Names | Content | SecurityChange)) == 0 ||
                nameLength == 0 || (nameLength & 1) != 0 || nameOffset < 60 + shift || nameOffset + nameLength > length) return null;
            DateTime time;
            try { time = DateTime.FromFileTimeUtc(stamp); }
            catch (ArgumentOutOfRangeException) { return null; }
            if (time < since) return null;
            string name = Encoding.Unicode.GetString(data, offset + nameOffset, nameLength);
            if (name == "." || name == ".." || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0) return null;
            string action = (reason & FileDelete) != 0 ? "Deleted name" :
                (reason & RenameOld) != 0 ? "Previous name recorded" :
                (reason & RenameNew) != 0 ? "New name recorded" :
                (reason & FileCreate) != 0 ? "File created" :
                (reason & DataTruncation) != 0 ? "File truncated" :
                (reason & SecurityChange) != 0 ? "Security descriptor changed" : "File overwritten";
            bool idSupported = version == 2 ||
                (BitConverter.ToUInt64(data, offset + 16) == 0 && BitConverter.ToUInt64(data, offset + 32) == 0);
            return new Entry {
                Time = time, Usn = BitConverter.ToInt64(data, offset + 24 + shift), Name = name, Action = action,
                HasFileId = idSupported, Reason = reason, Directory = directory,
                FileId = BitConverter.ToUInt64(data, offset + 8),
                ParentId = BitConverter.ToUInt64(data, offset + (version == 2 ? 16 : 24))
            };
        }
    }
}
'@
            }
            $prefetchDirectory = Join-Path $env:WINDIR 'Prefetch'
            $prefetchPrefix = $prefetchDirectory.TrimEnd('\') + '\'
            $trackedUsnPaths = [string[]]@((@($suspects.Keys) + @($macroPaths)) | Where-Object { $_ -match '^[A-Z]:\\' })
            $journalDirectories = [string[]]@(@($prefetchDirectory) + @($modDirectoriesRead) +
                @($trackedUsnPaths | ForEach-Object { [IO.Path]::GetDirectoryName($_) }) | Sort-Object -Unique)
            $knownUsnNames = [string[]]@($suspects.Keys | ForEach-Object { [IO.Path]::GetFileName($_) } | Sort-Object -Unique)
            $boot = try { (Get-CimInstance Win32_OperatingSystem -OperationTimeoutSec 3 -ErrorAction Stop).LastBootUpTime } catch { $null }
            foreach ($drive in $systemDrives) {
                if (-not $drive.IsReady -or $drive.DriveType -notin 'Fixed','Removable') { continue }
                try {
                    if ($drive.DriveFormat -ne 'NTFS') { continue }
                    $sample = [RainCheck.NtfsHistory]::Read($drive.Name,$since.ToUniversalTime(),$knownUsnNames,$standaloneNames,$knownArchiveNames,$journalDirectories,$trackedUsnPaths,$prefetchPrefix)
                    $records = $sample.Records
                    if ($sample.PrefetchParentRead) { $prefetchJournalParentRead = $true }
                    $usnStatus.Add("$($drive.Name) sampled ($($records.Count) matches)")
                    $volumeLabel = if ($sample.VolumeId) { $sample.VolumeId } else { 'unavailable' }
                    $journalRanges.Add(('USN journal range | {0} | ID {1:X16} | Volume {2} | Retained {3} to {4} | Sampled {5} to {6}' -f
                        $drive.Name,$sample.Id,$volumeLabel,$sample.First,$sample.End,$sample.SampleStart,$sample.SampleEnd))
                    $journalLimits = @(
                        if ($sample.SampleStart -gt $sample.First) { 'Older retained records outside the sample window' }
                        if ($sample.SampleEnd -lt $sample.End) { 'Read stopped before the sampled range reached the journal end' }
                        if ($sample.DirectoryHistoryLimited) { 'Directory record budget reached' }
                        if ($sample.HistoricalFileLimit) { 'Older file candidates dropped at the reconstruction budget' }
                    )
                    $reconstructionStatus = if ($sample.DirectoryHistoryLimited -or $sample.SampleEnd -lt $sample.End) {
                        'Skipped because the sampled directory history is incomplete'
                    } else { "$($sample.HistoricalPaths) paths" }
                    $historicalLimit = if ($journalLimits.Count) { ' | ' + ($journalLimits -join ' | ') }
                    $journalRanges.Add("USN historical parent reconstruction | $($drive.Name) | $reconstructionStatus$historicalLimit")
                    $created = try { [RainCheck.NtfsHistory]::GetJournalFileCreation($drive.Name) } catch { $null }
                    if ($created -and $boot -and $created -gt $boot.ToUniversalTime()) {
                        $journalRanges.Add("USN journal file metadata | $($drive.Name) | Created $(Format-LocalTimestamp $created) | Windows boot $(Format-LocalTimestamp $boot) | Creation timestamp follows boot")
                    }
                    foreach ($entry in $records) {
                        $resolution = if ($entry.HistoricalPath) { 'historical path reconstructed from retained directory records' }
                            elseif ($entry.Path) { 'parent matched a directory present at scan time' } else { 'filename lead' }
                        $action = "$($entry.Action) in NTFS journal ($resolution)"
                        if ($entry.PreviousName) { $action += " | Earlier name: $($entry.PreviousName)" }
                        $filename = if ($entry.Path) { $entry.Path } else { "$($entry.Name) [volume $($drive.Name)]" }
                        Add-History $entry.Time.ToLocalTime() $filename $action 'NTFS USN Journal' $entry.PreviousPath -Deletion:($entry.Action -eq 'Deleted name')
                    }
                } catch {
                    $cause = $_.Exception.GetBaseException()
                    $status = if ($cause -is [ComponentModel.Win32Exception]) {
                        switch ($cause.NativeErrorCode) {
                            5 { 'access denied' }
                            1178 { 'journal being deleted' }
                            1179 { 'journal inactive' }
                            1181 { 'records rolled over during read' }
                            default { "unavailable (Windows error $($cause.NativeErrorCode))" }
                        }
                    } else { 'unavailable' }
                    $usnStatus.Add("$($drive.Name) $status")
                }
            }
        } catch { $usnStatus.Add('Reader unavailable') }
    }


    $prefetchJarLeads = [Collections.Generic.List[string]]::new()
    $prefetchJavaStats = @{ Rows = 0 }
    $prefetchModFolders = [string[]]@($roots | ForEach-Object { (Join-Path $_ 'mods').TrimEnd('\') + '\' })
    $readPrefetchFiles = {
        param([string]$Directory, [string[]]$ExeNames, [string]$NamePattern)
        $names = [Collections.Generic.HashSet[string]]::new($ExeNames,[StringComparer]::OrdinalIgnoreCase)
        $javaCandidates = [Collections.Generic.List[IO.FileInfo]]::new()
        $candidates = @(foreach ($path in [IO.Directory]::EnumerateFiles($Directory,'*.pf')) {
            if ([IO.Path]::GetFileName($path) -notmatch '^(?<exe>.+\.exe)-[a-f0-9]{8}\.pf$') { continue }
            $name = $Matches.exe
            $java = $name -in 'java.exe','javaw.exe'
            $tracked = $names.Contains($name) -or [IO.Path]::GetFileNameWithoutExtension($name) -match $NamePattern
            if (-not ($java -or $tracked)) { continue }
            $file = [IO.FileInfo]::new($path)
            if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($tracked) { $file }
            elseif ($java) { $javaCandidates.Add($file) }
        })
        $selected = @($candidates | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 256) +
            @($javaCandidates | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 32)
        $total = 0L
        $javaTotal = 0L
        $records = @(foreach ($file in $selected) {
            try {
                $stream = [IO.File]::Open($file.FullName,'Open','Read','ReadWrite, Delete')
                try {
                    $length = $stream.Length
                    $extraJava = $file -in $javaCandidates
                    if ($length -lt 1 -or $length -gt 4MB -or
                        ($extraJava -and $javaTotal + $length -gt 8MB) -or
                        (-not $extraJava -and $total + $length -gt 32MB)) { continue }
                    $reader = [IO.BinaryReader]::new($stream)
                    $bytes = $reader.ReadBytes([int]$length)
                    if ($bytes.Length -ne $length) { continue }
                    if ($extraJava) { $javaTotal += $length } else { $total += $length }
                    [pscustomobject]@{ Name=$file.Name; Bytes=$bytes }
                } finally { $stream.Dispose() }
            } catch {}
        })
        [pscustomobject]@{ Candidates=($candidates.Count + $javaCandidates.Count); Records=$records }
    }

    function Add-JavaPrefetchReferences($Row) {
        if ($Row.ExecutableName -notin 'java.exe','javaw.exe' -or
            ($Row.ParsingError -and $Row.ParsingError -ne 'False') -or
            -not $Row.PSObject.Properties['FilesLoaded']) { return }
        $prefetchJavaStats.Rows++
        $filesLoaded = [string]$Row.FilesLoaded
        if (-not $filesLoaded -or $filesLoaded.Length -gt 2MB) { return }
        $source = [IO.Path]::GetFileName([string]$Row.SourceFilename)
        if ($source -notmatch '^JAVA(?:W)?\.EXE-[0-9A-F]{8}\.pf$') { return }
        $at = [datetimeoffset]::MinValue
        $lastRun = if ([datetimeoffset]::TryParse([string]$Row.LastRun,$dateCulture,'AssumeUniversal',[ref]$at)) {
            " | Latest retained Java run: $(Format-LocalTimestamp $at.LocalDateTime)"
        } else { '' }
        $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($reference in ($filesLoaded -split ', (?=(?:[A-Z]:\\|\\(?:Device\\|Volume\{)))')) {
            if ($prefetchJarLeads.Count -ge 32) { break }
            if ($reference -notmatch '^(?:[A-Z]:\\|\\Device\\HarddiskVolume\d+\\|\\Volume\{[a-f0-9-]{8,64}\}\\)[^|\p{C}<>:"?*]{1,1500}$') { continue }
            $file = $reference.Substring($reference.LastIndexOf('\') + 1)
            if ($file -notmatch '\.jar$' -or -not $paths.Add($reference)) { continue }
            $isDoomsday = $file -match '^doomsday(?:[ ._-]*(?:client|launcher|loader))?(?:[ ._-]*v?\d[0-9a-z._-]*)?\.jar$'
            $localPath = if ($reference -match '^[A-Z]:\\') { Get-LocalJavaPath $reference }
            $status = ''
            $label = if ($isDoomsday) { 'Doomsday filename' }
                elseif ($knownArchiveNames -and $file -match $knownArchiveNames) { 'Catalog filename' }
                elseif ($localPath) {
                    foreach ($folder in $prefetchModFolders) {
                        if ($localPath.StartsWith($folder,[StringComparison]::OrdinalIgnoreCase)) {
                            if ($suspects -and $suspects.ContainsKey($localPath)) { 'Flagged instance JAR' }
                            elseif (-not [IO.File]::Exists($localPath)) { 'Instance JAR unavailable' }
                            break
                        }
                    }
                }
            if (-not $label) { continue }
            if ($localPath -and $files -and $files.ContainsKey($localPath)) { $status = ' | Path included in the file scan' }
            $prefetchJarLeads.Add("$label | $reference | $source$lastRun$status")
        }
    }

    function Add-RemovablePrefetchReference($Row) {
        if ($Row.PathValidated -ne 'True' -or $Row.Volume1Name -or $Row.Volume1Serial -or
            ($Row.ParsingError -and $Row.ParsingError -ne 'False')) { return }
        $volumeName = [string]$Row.Volume0Name
        $path = [string]$Row.FullPath
        if ($volumeName -notmatch '^\\(?:DEVICE\\HARDDISKVOLUME\d+|VOLUME\{[a-f0-9-]{8,64}\})\\?$' -or
            $path -notmatch '^[A-Z]:\\(?<relative>[^:\p{C}|]{1,1500}\.exe)$' -or
            [IO.Path]::GetFileName($path) -ine $Row.ExecutableName -or
            -not $Row.FilesLoaded -or $Row.FilesLoaded.Length -gt 2MB) { return }
        $volumeFile = $volumeName.TrimEnd('\') + '\' + $Matches.relative
        $filesLoaded = $Row.FilesLoaded -split ', (?=(?:[A-Z]:\\|\\(?:Device\\|Volume\{)))'
        if ($volumeFile -notin $filesLoaded) { return }
        $serial = ConvertTo-VolumeSerial $Row.Volume0Serial
        $current = Resolve-RemovableFinding $path $serial
        $lastRun = [datetimeoffset]::MinValue
        if ($current -and $current -ne $path -and $removableHistory.Count -lt 60 -and
            [datetimeoffset]::TryParse($Row.LastRun,$dateCulture,'AssumeUniversal',[ref]$lastRun) -and
            $lastRun.LocalDateTime -ge $since -and $lastRun.LocalDateTime -le (Get-Date).AddMinutes(5)) {
            $removableHistory.Add([pscustomobject]@{ At=$lastRun.LocalDateTime; Path=$path; Current=$current; Serial=$serial
                Action='Retained executable launch'; Source='Windows Prefetch' })
        }
    }

    function Read-PrefetchCsv([string]$Exe, [string]$InputPath, [string]$Scratch, [string]$Tag) {
        $fileName = "$Tag.csv"
        $arguments = '-d "{0}" -q --csv "{1}" --csvf {2} --co false --dt "yyyy-MM-ddTHH:mm:ss.fffffffK"' -f $InputPath,$Scratch,$fileName
        $process = Start-Process -FilePath $Exe -ArgumentList $arguments -WindowStyle Hidden -PassThru
        try {
            if (-not (Wait-ScanProcess $process 25000 96 'Reading Windows Prefetch')) {
                $process.Kill()
                $process.WaitForExit(2000) | Out-Null
                return @{ Status = 'PECmd timed out'; Rows = @() }
            }
            $status = if ($process.ExitCode) { 'PECmd reported incomplete results' } else { '' }
        } finally { $process.Dispose() }
        $csv = Join-Path $Scratch $fileName
        if (-not (Test-Path -LiteralPath $csv -PathType Leaf)) {
            if (-not $status) { $status = 'No matching Prefetch files could be decoded' }
            return @{ Status = $status; Rows = @() }
        }
        return @{ Status = $status; Rows = @(Import-Csv -LiteralPath $csv) }
    }

    function Read-PrefetchLaunches {
        $directory = Join-Path $env:WINDIR 'Prefetch'
        $scratch = $null
        $stage = 'listing Prefetch files'
        try {
            $names = [string[]]@($suspects.Keys | Where-Object { $_ -like '*.exe' } | ForEach-Object { [IO.Path]::GetFileName($_) } | Sort-Object -Unique)
            if ($Offline) { return 'Unavailable in offline mode (Prefetch parser download skipped)' }
            $snapshot = & $readPrefetchFiles $directory $names $standaloneNames
            $filterNote = if ($snapshot.FilterLimited) { ' Candidate executable names were capped.' } else { '' }
            if (-not $snapshot.Candidates) { return "No matching Prefetch files found.$filterNote" }
            if (-not $snapshot.Records.Count) { return "Matching Prefetch files could not be read within the scan limits.$filterNote" }
            $stage = 'preparing temporary files'
            $scratch = [IO.Directory]::CreateDirectory((Join-Path $env:TEMP ('RainCheck-Prefetch-' + [guid]::NewGuid().ToString('N')))).FullName
            $inputDir = [IO.Directory]::CreateDirectory((Join-Path $scratch 'input')).FullName
            $zipPath = Join-Path $scratch 'parser.zip'
            $exe = Join-Path $scratch 'PECmd.exe'
            $stage = 'downloading PECmd'
            Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -Uri 'https://download.ericzimmermanstools.com/PECmd.zip' -OutFile $zipPath
            $stage = 'verifying and extracting PECmd'
            if ((Get-Item -LiteralPath $zipPath).Length -gt 16MB) { return 'Unavailable (PECmd download exceeded the size limit)' }
            $hash = [Security.Cryptography.SHA256]::Create()
            $zipStream = [IO.File]::OpenRead($zipPath)
            try {
                $digest = [BitConverter]::ToString($hash.ComputeHash($zipStream)).Replace('-','')
                if ($digest -cne '605D95D30F6A1D1487F415E60A55803AF4F29B40C6639267730A9C0320BE38B0') { return 'Unavailable (PECmd release checksum mismatch)' }
                $zipStream.Position = 0
                $package = [IO.Compression.ZipArchive]::new($zipStream,'Read',$true)
                try {
                    $entry = $package.GetEntry('PECmd.exe')
                    $from = $entry.Open()
                    $to = [IO.File]::Create($exe)
                    try { $from.CopyTo($to) } finally { $to.Dispose(); $from.Dispose() }
                } finally { $package.Dispose() }
            } finally { $zipStream.Dispose(); $hash.Dispose() }
            $copied = 0
            $javaCopied = 0
            $javaDir = [IO.Directory]::CreateDirectory((Join-Path $scratch 'java')).FullName
            $stage = 'copying Prefetch files'
            foreach ($file in $snapshot.Records) {
                try {
                    $javaOnly = $file.Name -match '^(?<exe>JAVA(?:W)?\.EXE)-[0-9A-F]{8}\.pf$' -and $Matches.exe -notin $names
                    if ($javaOnly) {
                        [IO.File]::WriteAllBytes((Join-Path $javaDir $file.Name),$file.Bytes)
                        $javaCopied++
                    } else {
                        [IO.File]::WriteAllBytes((Join-Path $inputDir $file.Name),$file.Bytes)
                        $copied++
                    }
                } catch {}
            }
            if (-not ($copied + $javaCopied)) { return 'Matching Prefetch files could not be copied within the scan limits' }
            $stage = 'running PECmd'
            $results = [Collections.Generic.List[object]]::new()
            $parserNotes = [Collections.Generic.List[string]]::new()
            foreach ($group in @(@{ Count=$copied; Path=$inputDir; Tag='prefetch' }, @{ Count=$javaCopied; Path=$javaDir; Tag='java' })) {
                if (-not $group.Count) { continue }
                try {
                    $parsed = Read-PrefetchCsv $exe $group.Path $scratch $group.Tag
                    foreach ($item in $parsed.Rows) { $results.Add($item) }
                    if ($parsed.Status) { $parserNotes.Add("$($group.Tag): $($parsed.Status)") }
                } catch { $parserNotes.Add("$($group.Tag): PECmd output could not be read") }
            }
            if (-not $results.Count -and $parserNotes.Count) { return "Unavailable ($($parserNotes -join ' | '))" }
            $copied += $javaCopied
            $skipped = $snapshot.Candidates - $copied
            $errors = 0
            foreach ($row in $results) {
                if ($row.ParsingError -and $row.ParsingError -ne 'False') { $errors++ }
                Add-JavaPrefetchReferences $row
                Add-RemovablePrefetchReference $row
                if ($row.ExecutableName -notmatch '^[^\\/:\p{C}|]+\.exe$' -or
                    ($row.ExecutableName -notin $names -and [IO.Path]::GetFileNameWithoutExtension($row.ExecutableName) -notmatch $standaloneNames)) { continue }
                $full = Get-LocalJavaPath ([string]$row.FullPath)
                if ($full -and [IO.Path]::GetFileName($full) -ine $row.ExecutableName) { $full = $null }
                $name = if ($full) { $full } else { $row.ExecutableName }
                $qualifier = if ($full) { 'Prefetch recorded executable launch' } else { 'Prefetch launch (filename lead)' }
                foreach ($rawTime in (@($row.LastRun) + @(0..6 | ForEach-Object { $row."PreviousRun$_" }))) {
                    $time = [datetimeoffset]::MinValue
                    if ([datetimeoffset]::TryParse($rawTime,$dateCulture,'AssumeUniversal',[ref]$time)) {
                        Add-History $time.LocalDateTime $name $qualifier 'Windows Prefetch'
                    }
                }
            }
            $parserNote = if ($parserNotes.Count) { " $($parserNotes -join ' | ')." } else { '' }
            "Parsed $($results.Count) matching files. Skipped or unreadable: $($skipped + [Math]::Max(0,$copied - $results.Count)). Parser warnings: $errors.$filterNote$parserNote"
        } catch {
            $cause = $_.Exception.GetBaseException()
            if ($stage -eq 'listing Prefetch files' -and $cause -is [UnauthorizedAccessException]) {
                'Access denied by Windows. Run the checker from an administrator Command Prompt to retry.'
            } elseif ($stage -eq 'listing Prefetch files' -and $cause -is [IO.DirectoryNotFoundException]) {
                'Unavailable (Windows Prefetch folder was not found)'
            } else { "Unavailable (failed while $stage)" }
        }
        finally {
            $tempRoot = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\'
            if ($scratch -and $scratch.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -and
                [IO.Path]::GetFileName($scratch) -match '^RainCheck-Prefetch-[a-f0-9-]{36}$') {
                Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    Start-ScanPhase 'Prefetch collection and parsing'
    Show-ScanStatus 96 'Reading Windows Prefetch' -Stage:$interactive
    $prefetchStatus = Read-PrefetchLaunches
    $pca = Join-Path $env:WINDIR 'appcompat\pca\PcaAppLaunchDic.txt'
    $pcaStatus = 'Launch dictionary unavailable'
    try {
        $rows = @(Get-Content -LiteralPath $pca -Tail 12001 -ErrorAction Stop)
        $pcaMatches = 0
        foreach ($line in ($rows | Select-Object -Last 12000)) {
            $path,$stamp = $line -split '\|',2
            if (-not $stamp -or $path -notlike '*.exe' -or -not (Test-TrackedPath $path)) { continue }
            $time = [datetimeoffset]::MinValue
            if ([datetimeoffset]::TryParse($stamp,$dateCulture,[Globalization.DateTimeStyles]::AssumeUniversal,[ref]$time) -and
                $time.LocalDateTime -ge $since -and $time.LocalDateTime -le (Get-Date).AddMinutes(5)) {
                Add-History $time.LocalDateTime $path 'Recorded program launch' 'Windows PCA'
                $pcaMatches++
            }
        }
        $pcaStatus = "Read launch dictionary | $pcaMatches matching records in the lookback"
        if ($rows.Count -gt 12000) { $pcaStatus += ' | Read limit reached' }
    } catch { $issues.Add('Windows PCA launch history unavailable or inaccessible.') }
    $prefetchPolicy = 'Explicit policy unavailable'
    try {
        $policy = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name EnablePrefetcher -ErrorAction Stop
        $mode = switch ($policy.EnablePrefetcher) {
            0 { 'disabled' }
            1 { 'applications' }
            2 { 'boot' }
            3 { 'applications and boot' }
            default { 'unrecognized value' }
        }
        $prefetchPolicy = "EnablePrefetcher=$($policy.EnablePrefetcher) ($mode)"
    } catch {}
    $userAssistEvidence = [Collections.Generic.List[string]]::new()
    $userAssistStatus = 'Executable shell activity unavailable'
    $userAssistKey = $null
    try {
        $userAssistKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist\{CEBFF5CD-ACE2-4F4F-9178-9926F41749EA}\Count')
        if ($userAssistKey) {
            $entryNames = $userAssistKey.GetValueNames()
            $userAssistStatus = 'Checked current-user executable shell activity'
            if ($entryNames.Count -gt 12000) { $userAssistStatus += ' | Read limit reached' }
            foreach ($encoded in ($entryNames | Select-Object -First 12000)) {
                if ($encoded -notmatch '^[A-Z]:\\[^:\p{C}|]{1,1500}\.rkr$') { continue }
                $path = -join @(foreach ($character in $encoded.ToCharArray()) {
                    $code = [int]$character
                    if ($code -ge 65 -and $code -le 90) { [char](65 + ($code - 65 + 13) % 26) }
                    elseif ($code -ge 97 -and $code -le 122) { [char](97 + ($code - 97 + 13) % 26) }
                    else { $character }
                })
                if (-not (Test-TrackedPath $path)) { continue }
                $value = $userAssistKey.GetValue($encoded)
                if ($value -isnot [byte[]] -or $value.Length -ne 72) { continue }
                $ticks = [BitConverter]::ToInt64($value,60)
                if ($ticks -le 0 -or $ticks -gt [datetime]::MaxValue.ToFileTimeUtc()) { continue }
                $at = [datetime]::FromFileTimeUtc($ticks).ToLocalTime()
                if ($at -lt $since -or $at -gt (Get-Date).AddMinutes(5)) { continue }
                $userAssistEvidence.Add("UserAssist shell activity | $(Format-LocalTimestamp $at) | $path")
                if ($userAssistEvidence.Count -ge 20) { $userAssistStatus += ' | Display limit reached'; break }
            }
        }
    } catch { $userAssistStatus = 'Executable shell activity could not be fully read' }
    finally { if ($userAssistKey) { $userAssistKey.Dispose() } }

    $readBamRegistry = {
        param([string]$UserSid)
        $result = @{ Read = $false; Denied = $false; Records = @() }
        $result.Records = @(foreach ($branch in 'State\UserSettings','UserSettings') {
            $key = $null
            try {
                $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey(
                    "SYSTEM\CurrentControlSet\Services\bam\$branch\$UserSid",
                    [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadSubTree,
                    [Security.AccessControl.RegistryRights]::QueryValues)
                if (-not $key) { continue }
                $result.Read = $true
                foreach ($value in $key.GetValueNames()) {
                    if ($value -notmatch '^\\Device\\[^\\]+\\.+\.exe$') { continue }
                    $bytes = $key.GetValue($value)
                    if ($bytes -is [byte[]] -and $bytes.Length -ge 8) {
                        @{ DevicePath = $value; FileTime = [BitConverter]::ToInt64($bytes, 0) }
                    }
                }
            } catch {
                if ($_.Exception.GetBaseException() -isnot [Security.SecurityException] -and
                    $_.Exception.GetBaseException() -isnot [UnauthorizedAccessException]) { throw }
                $result.Denied = $true
            } finally {
                if ($key) { $key.Dispose() }
            }
        })
        $result
    }
    Start-ScanPhase 'BAM and Recycle Bin'
    Show-ScanStatus 96 'Reading Windows BAM and Recycle Bin history' -Stage:$interactive
    $userSid = $null
    $bamStatus = 'Unavailable'
    try {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        try {
            $userSid = $identity.User.Value
            $isElevated = [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            $scanPrivileges = if ($isElevated) { 'Windows privileges: Administrator' } else { 'Windows privileges: Standard session' }
        } finally { $identity.Dispose() }
        $bam = & $readBamRegistry $userSid
        $driveMap = @{}
        foreach ($drive in $systemDrives | Where-Object DriveType -eq 'Fixed') {
            $letter = $drive.Name.TrimEnd('\')
            $device = [RainCheck.ArchiveIndicators]::DevicePath($letter)
            if ($device) { $driveMap[$device] = $letter }
        }
        if ($bam.Read) {
            $bamStatus = 'Read successfully'
            foreach ($entry in $bam.Records) {
                if ($entry.DevicePath -notmatch '^(\\Device\\[^\\]+)(\\.+)$' -or -not $driveMap.ContainsKey($Matches[1])) { continue }
                $path = $driveMap[$Matches[1]] + $Matches[2]
                if (Test-TrackedPath $path) {
                    try { Add-History ([datetime]::FromFileTime($entry.FileTime)) $path 'Last recorded executable activity' 'Windows BAM' }
                    catch [ArgumentOutOfRangeException] {}
                }
            }
        } elseif ($bamStatus -eq 'Unavailable') {
            $bamStatus = if ($bam.Denied) { 'Access denied' } else { 'No BAM key for this user' }
        }
    } catch { $bamStatus = 'Registry read failed' }

    function Read-RecycleMetadata([string]$Path) {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
        try {
            $reader = [IO.BinaryReader]::new($stream)
            $bytes = $reader.ReadBytes(65537)
            if ($bytes.Length -lt 26 -or $bytes.Length -gt 65536) { throw 'Invalid Recycle Bin metadata size.' }
            $version = [BitConverter]::ToInt64($bytes, 0)
            $offset = 24
            $length = $bytes.Length - $offset
            if ($version -eq 2 -and $bytes.Length -ge 30) {
                $offset = 28
                $chars = [BitConverter]::ToInt32($bytes, 24)
                if ($chars -lt 1 -or $chars -gt [int](($bytes.Length - $offset) / 2)) { throw 'Invalid Recycle Bin path length.' }
                $length = $chars * 2
            } elseif ($version -ne 1) { throw 'Unknown Recycle Bin metadata format.' }
            if ($length % 2 -ne 0 -or $length -gt ($bytes.Length - $offset)) { throw 'Invalid Recycle Bin path bytes.' }
            $original = ([Text.UnicodeEncoding]::new($false,$false,$true).GetString($bytes, $offset, $length) -split '\x00',2)[0]
            [pscustomobject]@{
                Path=$original; Bytes=[BitConverter]::ToInt64($bytes, 8)
                At=[datetime]::FromFileTimeUtc([BitConverter]::ToInt64($bytes, 16)).ToLocalTime()
            }
        } finally { $stream.Dispose() }
    }
    if ($userSid) {
        foreach ($drive in ($systemDrives | Where-Object { $_.IsReady -and $_.DriveType -in 'Fixed','Removable' })) {
            $binPath = Join-Path (Join-Path $drive.Name '$Recycle.Bin') $userSid
            $observed = Format-LocalTimestamp (Get-Date)
            try {
                $folder = Get-Item -LiteralPath $binPath -Force -ErrorAction Stop
                $parent = Get-Item -LiteralPath $folder.Parent.FullName -Force -ErrorAction Stop
                if (-not $folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                    ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe Recycle Bin path.' }
                $items = @(Get-ChildItem -LiteralPath $binPath -Force -ErrorAction Stop | Where-Object { $_.Name -match '^\$[IR][^\\]+$' } | Select-Object -First 4097)
                $binState = if (-not $items.Count) { 'No item entries visible' } elseif ($items.Count -gt 4096) { 'More than 4,096 entries. Inspection capped.' } else { "$($items.Count) item entries visible (metadata and payload entries)" }
                $binStates.Add("$($drive.Name) | $binState | Observed $observed | Folder modified $(Format-LocalTimestamp $folder.LastWriteTimeUtc)")
                $unreadable = 0
                foreach ($item in ($items | Select-Object -First 4096)) {
                    if ($item.Name -notlike '$I*' -or $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                    try {
                        $metadata = Read-RecycleMetadata $item.FullName
                        $payloadPath = Join-Path $binPath ('$R' + $item.Name.Substring(2))
                        if ($suspects.ContainsKey($payloadPath)) {
                            $payload = Get-Item -LiteralPath $payloadPath -Force -ErrorAction SilentlyContinue
                            $matchedMetadata = Get-RecycleFindingMetadata $metadata $payload
                            if ($matchedMetadata) { $recycledFindings[$payloadPath] = $matchedMetadata }
                        }
                        if (Test-TrackedPath $metadata.Path -IncludeGameFiles) {
                            $action = if ($recycledFindings.ContainsKey($payloadPath)) { 'Moved to Recycle Bin (matched payload)' }
                                else { 'Moved to Recycle Bin (path metadata only)' }
                            Add-History $metadata.At $metadata.Path $action 'Recycle Bin $I metadata' -Deletion
                        }
                    } catch { $unreadable++ }
                }
                if ($unreadable) { $binStates.Add("$($drive.Name) | $unreadable metadata record(s) unreadable | Observed $observed") }
            } catch {
                $state = if ($_.CategoryInfo.Category -eq 'ObjectNotFound') { 'User bin folder missing' } else { 'User bin folder unavailable' }
                $binStates.Add("$($drive.Name) | $state | Observed $observed")
            }
        }
    } else { $binStates.Add('Current Windows user SID unavailable.') }

    Start-ScanPhase 'Windows process and file events'
    Show-ScanStatus 96 'Matching Windows process and file events' -Stage:$interactive
    $sysmonStatus = 'Checked'
    $sysmonAccessStatus = 'No identified game starts with process GUIDs'
    $gameGuids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $toolGuids = @{}
    $gameStarts = @{}
    $recordedToolStarts = @{}
    $nativeProcessStarts = @{}
    $recordedEnds = @{}
    $recordedGameLoads = @{}
    $nativeGameLoads = @{}
    $nativeThreadRows = [Collections.Generic.List[object]]::new()
    $userBinEntryPattern = if ($userSid) { '^(?<drive>[A-Z]:\\)\$Recycle\.Bin\\' + [regex]::Escape($userSid) + '\\\$[IR][^\\\r\n|]+$' }
    try {
        $events = @(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Sysmon/Operational';Id=1,2,5,7,11,23,25,26;StartTime=$since} -MaxEvents 3000 -ErrorAction Stop)
        if ($events.Count -eq 3000) { $sysmonStatus = 'Read limit reached'; $issues.Add('Sysmon history reached the 3,000-event read limit.') }
        $parsed = foreach ($ev in $events) {
            $data = @{}
            foreach ($field in ([xml]$ev.ToXml()).Event.EventData.Data) { $data[[string]$field.Name] = [string]$field.'#text' }
            if ($ev.Id -eq 1 -and $data['ProcessGuid']) {
                $image = [string]$data['Image']
                $guid = $data['ProcessGuid']
                $recordedGame = $false
                if ($image -match '\\javaw?\.exe$' -and $data['CommandLine']) {
                    $recordedArgs = @([RainCheck.JavaArguments]::FromCommandLine($data['CommandLine']) | Select-Object -Skip 1)
                    $target = [Array]::IndexOf($recordedArgs,'--launchTarget')
                    $recordedGame = [bool]($recordedArgs -cmatch $clientEntryPattern) -or
                        ($target -ge 0 -and $recordedArgs[$target + 1] -in 'forgeclient','neoforgeclient','fmlclient') -or
                        [bool]($recordedArgs -cmatch '^--launchTarget=(?:forgeclient|neoforgeclient|fmlclient)$')
                    if (-not $recordedGame -and $recordedArgs -cmatch '^--username(?:=|$)' -and
                        $recordedArgs -cmatch '^--version(?:=|$)' -and $recordedArgs -cmatch '^--(?:assetIndex|assetsDir)(?:=|$)') {
                        $recordedGame = [bool](Get-LaunchGameDirectory $recordedArgs)
                    }
                }
                if ($recordedGame) {
                    [void]$gameGuids.Add($guid)
                    $gameStarts[$guid] = [pscustomobject]@{ Time=$ev.TimeCreated; Image=$image; Pid=$data['ProcessId'] }
                }
                $digest = [regex]::Match([string]$data['Hashes'], '(?i)(?:^|,)SHA256=([a-f0-9]{64})(?:,|$)')
                $processGuid = [guid]::Empty
                $processId = 0
                if ($digest.Success -and $image -match '^[A-Z]:\\[^|\p{C}]+\.exe$' -and $ev.TimeCreated -and
                    [guid]::TryParse($guid,[ref]$processGuid) -and $processGuid -ne [guid]::Empty -and
                    [int]::TryParse($data['ProcessId'],[ref]$processId) -and $processId -gt 0) {
                    if (-not $nativeProcessStarts.ContainsKey($image)) { $nativeProcessStarts[$image] = [Collections.Generic.List[object]]::new() }
                    $nativeProcessStarts[$image].Add([pscustomobject]@{
                        Guid=$guid; Pid=$processId; At=$ev.TimeCreated; Hash=$digest.Groups[1].Value; RecordId=$ev.RecordId
                    })
                }
                $tool = if ($digest.Success) { $signatures[$digest.Groups[1].Value] }
                if ($tool.Kind -eq 'Standalone') { $toolGuids[$guid] = $tool.Name }
                if ($image -match '^[A-Z]:\\[^|\r\n]+\.exe$' -and ($tool.Kind -eq 'Standalone' -or (Test-TrackedPath $image))) {
                    $identity = if ($tool.Kind -eq 'Standalone') { "recorded SHA-256 match for $($tool.Name)" } else { 'path or filename lead' }
                    $recordedToolStarts[$guid] = [pscustomobject]@{
                        Path=$image; Pid=$data['ProcessId']; Start=$ev.TimeCreated; Identity=$identity; RecordId=$ev.RecordId
                        CatalogHash=if ($tool.Kind -eq 'Standalone') { $digest.Groups[1].Value }
                    }
                }
            } elseif ($ev.Id -eq 5 -and $data['ProcessGuid'] -and $ev.TimeCreated) {
                $recordedEnds[$data['ProcessGuid']] = [pscustomobject]@{ Time=$ev.TimeCreated; Image=$data['Image'] }
            }
            if ($ev.Id -eq 1 -and $ev.TimeCreated) { Add-MacroLaunch $data['Image'] $data['CommandLine'] $data['CurrentDirectory'] $ev.TimeCreated "Sysmon event 1, record $($ev.RecordId)" $data['ProcessId'] }
            $data.Remove('CommandLine')
            $data.Remove('ParentCommandLine')
            [pscustomobject]@{ Id=$ev.Id; Time=$ev.TimeCreated; Data=$data; RecordId=$ev.RecordId }
        }
        foreach ($event in $parsed) {
            $data = $event.Data
            $target = [string]$data['TargetFilename']
            if ($event.Id -in 11,23,26 -and $target -match '^[A-Z]:\\\$Recycle\.Bin(?:\\|$)') {
                if ($userBinEntryPattern -and $event.Id -in 23,26 -and $target -match $userBinEntryPattern) {
                    $binRemovals.Add([pscustomobject]@{ At=$event.Time; Drive=$Matches.drive; Id=$event.Id; Target=$target })
                }
                continue
            }
            $eventHash = [regex]::Match([string]$data['Hashes'], '(?i)(?:^|,)SHA256=([a-f0-9]{64})(?:,|$)')
            $catalogMatch = if ($eventHash.Success) { $signatures[$eventHash.Groups[1].Value] }
            $hashNote = if ($catalogMatch) { " | Exact historical hash: $($catalogMatch.Name)" } else { '' }
            if ($event.Id -eq 25 -and $data['ProcessGuid']) {
                $start = $gameStarts[$data['ProcessGuid']]
                if ($start -and $start.Time -and $event.Time -ge $start.Time -and $data['Image'] -eq $start.Image -and $start.Image -match '^[A-Z]:\\[^|\r\n]+$') {
                    $kind = ([string]$data['Type'] -replace '[\x00-\x1f|]', ' ').Trim()
                    if ($kind.Length -gt 100) { $kind = $kind.Substring(0,100) }
                    $detail = if ($kind) { " ($kind)" } else { '' }
                    Add-History $event.Time $start.Image "Process image change recorded for Minecraft Java$detail (review evidence)" 'Sysmon events 1 and 25'
                }
            } elseif ($event.Id -eq 2 -and (Test-TrackedPath $target)) {
                Add-History $event.Time $target 'File creation timestamp change recorded; review evidence' 'Sysmon event 2'
            } elseif ($event.Id -eq 1 -and ((Test-TrackedPath $data['Image']) -or $catalogMatch.Kind -eq 'Standalone')) {
                Add-History $event.Time $data['Image'] "Recorded process start$hashNote" 'Sysmon event 1'
            } elseif ($event.Id -eq 7 -and $data['ProcessGuid'] -and $gameGuids.Contains($data['ProcessGuid'])) {
                $imagePath = [string]$data['ImageLoaded']
                $gameGuid = $data['ProcessGuid']
                $start = $gameStarts[$gameGuid]
                $exit = $recordedEnds[$gameGuid]
                if (-not $event.Time -or -not $start.Time -or $event.Time -lt $start.Time -or
                    $event.Time -gt (Get-Date) -or ($exit.Time -and $event.Time -gt $exit.Time) -or
                    ($data['Image'] -and $data['Image'] -ne $start.Image)) { continue }
                if ($imagePath -match '^[A-Z]:\\[^|\p{C}]+\.dll$') {
                    $key = "$gameGuid|$imagePath"
                    if (-not $nativeGameLoads[$key]) { $nativeGameLoads[$key] = [Collections.Generic.List[object]]::new() }
                    $nativeGameLoads[$key].Add([pscustomobject]@{
                        Path=$imagePath; At=$event.Time; Pid=$start.Pid; Guid=$gameGuid; RecordId=$event.RecordId
                        Hash=if ($eventHash.Success) { $eventHash.Groups[1].Value }
                    })
                }
                if ((Test-TrackedPath $imagePath) -or $catalogMatch.Kind -eq 'Standalone') {
                    Add-History $event.Time $imagePath "DLL recorded in an identified Minecraft Java process$hashNote" 'Sysmon events 1 and 7'
                    if (-not $recordedGameLoads[$imagePath] -or $event.Time -gt $recordedGameLoads[$imagePath].At) {
                        $identity = if ($catalogMatch.Kind -eq 'Standalone') { 'recorded SHA-256 match' } else { 'recorded DLL path' }
                        $recordedGameLoads[$imagePath] = [pscustomobject]@{ At=$event.Time; Pid=$start.Pid; Source="Sysmon events 1 and 7 ($identity)" }
                    }
                }
            } elseif (($event.Id -eq 11 -and (Test-TrackedPath $data['TargetFilename'])) -or
                ($event.Id -in 23,26 -and ((Test-TrackedPath $target -IncludeGameFiles) -or ($catalogMatch -and $target -match '^[A-Z]:\\[^\r\n|]+$')))) {
                $action = if ($event.Id -eq 11) { 'File creation or overwrite recorded' } else { 'File deletion recorded' }
                Add-History $event.Time $target "$action$hashNote" "Sysmon event $($event.Id)" -Deletion:($event.Id -in 23,26)
            }
        }
    } catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingLogsFound*') {
            $sysmonStatus = 'Event log missing'
            $sysmonAccessStatus = 'Unavailable (Sysmon event channel missing)'
        } elseif ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { $sysmonStatus = 'No matching Windows events' }
        else {
            $sysmonStatus = 'Could not be read'
            $sysmonAccessStatus = 'Unavailable (could not read Sysmon event channel)'
            $issues.Add('Sysmon history could not be read.')
        }
    }

    } else {
        $bamStatus = 'Windows only'
        $sysmonStatus = 'Windows only'
        $prefetchStatus = 'Windows only'
        $gameStarts = @{}
        $recordedEnds = @{}
        $recordedToolStarts = @{}
        $nativeProcessStarts = @{}
        $recordedGameLoads = @{}
        $nativeGameLoads = @{}
        $nativeThreadRows = [Collections.Generic.List[object]]::new()
        $sysmonAccessStatus = 'Windows only'
    }
    function Get-RecordedProcessEnd($Start,$Exit,[string]$Path) {
        if ($Start -and $Exit -and $Exit.Time -ge $Start -and $Exit.Time -le (Get-Date) -and $Exit.Image -eq $Path) { $Exit.Time }
    }
    $gameIntervals = @(
        foreach ($key in ($gameStarts.Keys | Sort-Object)) {
            $start = $gameStarts[$key]
            if (-not $start.Time -or $start.Time -gt (Get-Date)) { continue }
            $ended = Get-RecordedProcessEnd $start.Time $recordedEnds[$key] $start.Image
            [pscustomobject]@{ Pid=$start.Pid; Start=$start.Time; End=$ended; EndKind='exit'; Source='Sysmon ProcessGuid' }
        }
        foreach ($gamePid in ($liveInstances.Keys | Sort-Object)) {
            $game = $liveInstances[$gamePid]
            if (-not $game.Invalid -and $game.Start -and $game.Observed -ge $game.Start) {
                [pscustomobject]@{ Pid=$gamePid; Start=$game.Start; End=$game.Observed; EndKind='observed'; Source='Live Minecraft process' }
            }
        }
    )
    $toolIntervals = @(
        foreach ($key in ($recordedToolStarts.Keys | Sort-Object)) {
            $tool = $recordedToolStarts[$key]
            if (-not $tool.Start -or $tool.Start -gt (Get-Date)) { continue }
            $ended = Get-RecordedProcessEnd $tool.Start $recordedEnds[$key] $tool.Path
            if ($tool.CatalogHash -and $tool.Pid -match '^[1-9]\d*$') {
                $source = "Sysmon event 1, record $($tool.RecordId) | SHA-256 $($tool.CatalogHash)"
                Add-Timeline $tool.Start 'Executable start matched by SHA-256' "PID $($tool.Pid) | $($tool.Path)" $source 'Execution' $ended
            }
            [pscustomobject]@{ Path=$tool.Path; Pid=$tool.Pid; Start=$tool.Start; End=$ended; EndKind='exit'; Identity=$tool.Identity; Source='Sysmon ProcessGuid' }
        }
        $liveToolIntervals.ToArray()
    )
    $sessionRows = [Collections.Generic.List[object]]::new()
    $sessionPairKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $recentGames = @($gameIntervals | Sort-Object Start -Descending | Select-Object -First 32)
    $recentTools = @($toolIntervals | Sort-Object Start -Descending | Select-Object -First 160)
    foreach ($tool in $recentTools) {
        foreach ($game in $recentGames) {
            if (($tool.End -and $tool.End -le $game.Start) -or ($game.End -and $game.End -le $tool.Start)) { continue }
            $begin = if ($tool.Start -gt $game.Start) { $tool.Start } else { $game.Start }
            $end = if ($tool.End -and $game.End) { if ($tool.End -lt $game.End) { $tool.End } else { $game.End } }
            if ($end -and $end -le $begin) { continue }
            $lastEvidence = if ($end) { $end } else { $begin }
            if ($lastEvidence -lt $testWindow) { continue }
            $dedup = "$($tool.Path)|$($tool.Pid)|$($tool.Start.Ticks)|$($game.Pid)|$($game.Start.Ticks)|$end"
            if (-not $sessionPairKeys.Add($dedup)) { continue }
            $sessionRows.Add([pscustomobject]@{ Tool=$tool; Game=$game; From=$begin; To=$end })
        }
    }
    $sessionPairsOmitted = [Math]::Max(0,$sessionRows.Count - 60)
    $sessionRows = @($sessionRows | Sort-Object @{Expression={ [bool]$_.To };Descending=$true}, @{Expression={$_.From};Descending=$true} | Select-Object -First 60)
    function Format-SessionEnd($Process) {
        if ($Process.End) { "$($Process.EndKind) $(Format-LocalTimestamp $Process.End)" }
        else { 'exit unknown' }
    }

    if ($gameGuids.Count) {
        try {
            $accessEvents = @(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Sysmon/Operational';Id=8,10;StartTime=$since} -MaxEvents 500 -ErrorAction Stop)
            $sysmonAccessStatus = if ($accessEvents.Count -eq 500) { 'Checked up to the 500-event limit' } else { 'Checked available process events' }
            foreach ($event in $accessEvents) {
                if ($event.Id -notin 8,10 -or -not $event.TimeCreated) { continue }
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                $targetGuid = $fields['TargetProcessGuid']
                $sourceGuid = $fields['SourceProcessGuid']
                $sourcePath = [string]$fields['SourceImage']
                if (-not $targetGuid -or -not $gameGuids.Contains($targetGuid) -or $sourcePath -notmatch '^[A-Z]:\\[^|\r\n]+\.exe$') { continue }
                $start = $gameStarts[$targetGuid]
                $exit = $recordedEnds[$targetGuid]
                if ($start.Time -and $event.TimeCreated -ge $start.Time -and $event.TimeCreated -le (Get-Date) -and
                    (-not $exit.Time -or $event.TimeCreated -le $exit.Time) -and
                    (-not $fields['TargetImage'] -or $fields['TargetImage'] -eq $start.Image)) {
                    if ($sourceGuid -ne $targetGuid -and $sourcePath -ne $start.Image) {
                        $previousSource = $nativeExecutableSources[$sourcePath]
                        if (-not $previousSource -or $event.TimeCreated -gt $previousSource.At) {
                            $nativeExecutableSources[$sourcePath] = [pscustomobject]@{
                                Path=$sourcePath; At=$event.TimeCreated; Id=$event.Id; RecordId=$event.RecordId; Pid=$start.Pid
                            }
                        }
                    }
                    if ($event.Id -eq 8) {
                        $module = [string]$fields['StartModule']
                        $modulePath = if ($module -match '^[A-Z]:\\[^|\p{C}]+\.dll$') { $module }
                        $address = if ($fields['StartAddress'] -match '^(?:0x)?[0-9a-fA-F]{1,16}$') { $fields['StartAddress'] }
                        $priorLoads = @($nativeGameLoads["$targetGuid|$modulePath"] | Where-Object { $_ -and $_.At -le $event.TimeCreated })
                        $observedLoad = $null
                        if ($priorLoads.Count -eq 1) { $observedLoad = $priorLoads[0] }
                        $nativeThreadRows.Add([pscustomobject]@{
                            At=$event.TimeCreated; SourcePath=$sourcePath; SourceGuid=$sourceGuid; Game=$start; TargetGuid=$targetGuid
                            Module=$modulePath; Address=$address; RecordId=$event.RecordId; Load=$observedLoad
                        })
                    }
                }
                $tool = if ($sourceGuid) { $toolGuids[$sourceGuid] }
                $identity = if ($tool) { "source matched $tool by recorded SHA-256" } elseif ([IO.Path]::GetFileNameWithoutExtension($sourcePath) -match $standaloneNames) { 'source filename lead' } else { continue }
                $action = if ($event.Id -eq 8) { 'Remote thread recorded' } else { 'Process access recorded' }
                Add-History $event.TimeCreated $sourcePath "$action in Minecraft Java ($identity; review evidence)" "Sysmon events 1 and $($event.Id)"
            }
        } catch {
            $sysmonAccessStatus = if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'No retained process access or remote-thread events' } else { 'Process access history unavailable' }
        }
    }

    $macroSecurityStatus = 'Unavailable'
    if ($windowsHost -and $macroPaths.Count) {
        try {
            $securityEvents = @(Get-WinEvent -FilterHashtable @{LogName='Security';Id=4688;StartTime=$since} -MaxEvents 2000 -ErrorAction Stop)
            $macroSecurityStatus = if ($securityEvents.Count -eq 2000) { '2,000-event limit reached' } else { 'Checked' }
            $withArguments = 0
            foreach ($event in $securityEvents) {
                if ($event.Id -ne 4688 -or -not $event.TimeCreated) { continue }
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                if ($fields['CommandLine']) {
                    $withArguments++
                    Add-MacroLaunch $fields['NewProcessName'] $fields['CommandLine'] '' $event.TimeCreated "Windows Security event 4688, record $($event.RecordId)" $fields['NewProcessId']
                }
            }
            if (-not $withArguments -and $securityEvents.Count) { $macroSecurityStatus += ', command lines unavailable' }
        } catch {
            if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { $macroSecurityStatus = 'No process creation events' }
        }
    }

    if ($windowsHost) {
    if (-not $FileHistoryCsv) { $FileHistoryCsv = Get-CheckerConfigPath 'file-history.csv' 'Rains Cheat Finder' }
    try {
        if (Test-Path -LiteralPath $FileHistoryCsv -PathType Leaf) {
            $csv = Get-Item -LiteralPath $FileHistoryCsv
            if ($csv.Length -gt 4MB) { throw 'File history import is over the limit.' }
            foreach ($row in (Import-Csv -LiteralPath $csv.FullName)) {
                $time = [datetimeoffset]::MinValue
                if ($row.Action -notin 'Renamed','Deleted','Created' -or
                    $row.Timestamp -notmatch '^\d{4}-\d{2}-\d{2}T.*(?:Z|[+-]\d{2}:\d{2})$' -or
                    -not [datetimeoffset]::TryParse($row.Timestamp,$dateCulture,'None',[ref]$time) -or
                    $row.Path -notmatch '^[A-Za-z]:\\[^:\p{C}|]+$') { continue }
                $previous = if ($row.Action -eq 'Renamed' -and $row.PreviousPath -match '^[A-Za-z]:\\[^:\p{C}|]+$') { $row.PreviousPath }
                if ($row.Action -eq 'Renamed' -and -not $previous) { continue }
                $serial = ConvertTo-VolumeSerial $row.VolumeSerial
                $current = Resolve-RemovableFinding $row.Path $serial
                if (-not $current -and -not (Test-TrackedPath $row.Path -IncludeGameFiles) -and
                    -not ($previous -and (Test-TrackedPath $previous -IncludeGameFiles))) { continue }
                $action = if ($previous) { "File renamed from $previous to $($row.Path)" } else { "File $($row.Action.ToLowerInvariant())" }
                Add-History $time.LocalDateTime $row.Path $action 'Imported file history' $previous -Deletion:($row.Action -eq 'Deleted')
                if ($current -and $time.LocalDateTime -ge $since -and $time.LocalDateTime -le (Get-Date).AddMinutes(5) -and
                    $removableHistory.Count -lt 60) {
                    $removableHistory.Add([pscustomobject]@{ At=$time.LocalDateTime; Path=$row.Path; Current=$current; Serial=$serial
                        Action=$row.Action; Source='Imported file history' })
                }
            }
        } else { $issues.Add('Rename history unavailable. No normalized file-history CSV supplied.') }
    } catch { $issues.Add('The optional file-history CSV could not be read.') }

    $streamEvidence = [Collections.Generic.List[string]]::new()
    $streamTargets = @($suspects.Keys | Sort-Object)
    if ($streamTargets.Count -gt 100) { $issues.Add('Alternate stream checks were capped at 100 flagged files.') }
    $extraStreams = @($files.Values | Where-Object {
        $_.File -and -not $suspects.ContainsKey($_.File.FullName) -and
        ($_.ModRoot -or $_.UnexpectedExtension -or $_.File.Name -match $knownArchiveNames)
    } | Sort-Object @{Expression={$_.File.LastWriteTimeUtc};Descending=$true} | Select-Object -First 101)
    if ($extraStreams.Count -gt 100) { $issues.Add('Alternate stream checks were capped at 100 additional Minecraft candidates.') }
    $streamTargets = @($streamTargets | Select-Object -First 100) + @($extraStreams | Select-Object -First 100 | ForEach-Object {$_.File.FullName})
    $streamBudget = 32MB
    $streamReadLimited = $false
    $streamHasher = [Security.Cryptography.SHA256]::Create()
    try {
        foreach ($path in $streamTargets) {
            if ($path -notmatch '^[A-Za-z]:\\' -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
            try {
                foreach ($streamInfo in (Get-Item -LiteralPath $path -Stream '*')) {
                    if ($streamInfo.Stream -eq 'Zone.Identifier') {
                        if ($streamInfo.Length -gt 0 -and $streamInfo.Length -le 4096) {
                            $zone = Get-Content -LiteralPath $path -Stream 'Zone.Identifier' -TotalCount 24
                            $origin = Format-DownloadProvenance $zone
                            if ($origin) { $downloadProvenance[$path] = $origin }
                            $curseId = Get-CurseForgeDownloadId $zone
                            if ($curseId) { $curseForgeIds[$path] = $curseId }
                        }
                        continue
                    }
                    if ($streamInfo.Stream -eq ':$DATA' -or $streamInfo.Stream -notmatch '^[A-Za-z0-9_. -]{1,128}$') { continue }
                    $label = 'Additional NTFS stream (review only)'
                    if ($streamInfo.Length -gt 0 -and ($streamInfo.Length -gt 4MB -or $streamInfo.Length -gt $streamBudget)) {
                        $streamReadLimited = $true
                    }
                    if ($streamInfo.Length -gt 0 -and $streamInfo.Length -le 4MB -and $streamInfo.Length -le $streamBudget) {
                        $streamBudget -= $streamInfo.Length
                        $readStream = @{LiteralPath=$path;Stream=$streamInfo.Stream;TotalCount=4194305;ReadCount=0}
                        if ($PSVersionTable.PSEdition -eq 'Desktop') { $readStream.Encoding = 'Byte' }
                        else { $readStream.AsByteStream = $true }
                        $bytes = [byte[]](Get-Content @readStream)
                        if ($bytes.Length -le 4MB) {
                            if ($bytes.Length -ge 4 -and [BitConverter]::ToUInt32($bytes,0) -in 0x04034B50,0x06054B50) {
                                $label = 'ZIP header in NTFS stream (review only)'
                            } elseif ($bytes.Length -ge 64 -and [BitConverter]::ToUInt16($bytes,0) -eq 0x5A4D) {
                                $peOffset = [BitConverter]::ToInt32($bytes,60)
                                if ($peOffset -ge 64 -and $peOffset -le $bytes.Length-4 -and [BitConverter]::ToUInt32($bytes,$peOffset) -eq 0x4550) {
                                    $label = 'Windows PE header in NTFS stream (review only)'
                                }
                            }
                            $digest = [BitConverter]::ToString($streamHasher.ComputeHash($bytes)).Replace('-', '')
                            if ($signatures.ContainsKey($digest)) { $label = "Exact catalog hash in stream ($($signatures[$digest].Name))" }
                        }
                    }
                    if ($suspects.ContainsKey($path) -or $label -ne 'Additional NTFS stream (review only)') {
                        if ($streamEvidence.Count -lt 40) { $streamEvidence.Add("$path | $($streamInfo.Stream) | $($streamInfo.Length) bytes | $label | Observed $(Format-LocalTimestamp (Get-Date))") }
                    }
                }
            } catch { $issues.Add("NTFS streams could not be read: $path") }
        }
    } finally { $streamHasher.Dispose() }
    if ($streamReadLimited) { $issues.Add('One or more alternate streams exceeded the read limits.') }
    if ($streamEvidence.Count -eq 40) { $issues.Add('Alternate stream results reached the 40-row report limit.') }
    }
    $postLaunchChanges = @{}
    $hardLinksByPath = @{}
    $prefetchFileChanges = @()
    $macroJournalChanges = @()
    if ($windowsHost) {
        $journalChanges = @($history | Where-Object Source -eq 'NTFS USN Journal')
        $prefetchFolder = (Join-Path $env:WINDIR 'Prefetch').TrimEnd('\') + '\'
        $prefetchFileChanges = @($journalChanges | Where-Object {
            ($_.Path -eq $prefetchFolder.TrimEnd('\') -and $_.Action -like 'Security descriptor changed*') -or
            (($_.Path.StartsWith($prefetchFolder,[StringComparison]::OrdinalIgnoreCase) -or
                ($_.PreviousPath -and $_.PreviousPath.StartsWith($prefetchFolder,[StringComparison]::OrdinalIgnoreCase))) -and
             ($_.Path -like '*.pf' -or $_.PreviousPath -like '*.pf'))
        } | Sort-Object At -Descending | Select-Object -First 20)
        if ($macroPaths.Count) {
            $macroJournalChanges = @($journalChanges | Where-Object {
                $macroPaths.Contains($_.Path) -or ($_.PreviousPath -and $macroPaths.Contains($_.PreviousPath))
            } | Sort-Object At -Descending | Select-Object -First 20)
        }
        $changesByPath = @{}
        foreach ($change in ($history | Where-Object {
            $_.Source -in 'NTFS USN Journal','Imported file history' -and
            $_.Action -match '(?i)renam|(?:previous|new) name recorded|delet|creat|replac|overwrit|truncat|data (?:extend|writ)'
        })) {
            foreach ($path in @($change.Path,$change.PreviousPath) | Where-Object { $_ -and $suspects.ContainsKey($_) } | Select-Object -Unique) {
                if (-not $changesByPath.ContainsKey($path)) { $changesByPath[$path] = [Collections.Generic.List[object]]::new() }
                $changesByPath[$path].Add($change)
            }
        }
        $launchesByPath = $history | Where-Object {
            $changesByPath.ContainsKey($_.Path) -and
            ($_.Action -like 'Recorded process start*' -or $_.Action -in 'Prefetch recorded executable launch','Recorded program launch','Last recorded executable activity')
        } | Group-Object Path -AsHashTable -AsString
        if (-not $launchesByPath) { $launchesByPath = @{} }
        foreach ($path in $changesByPath.Keys) {
            $launchRows = @($launchesByPath[$path])
            if ($jvmArchiveLoads[$path].At) {
                $launchRows += [pscustomobject]@{ At=$jvmArchiveLoads[$path].At; Path=$path; Source='JVM class-load log' }
            }
            $modAtPath = $inventoryByFile[$path]
            if ($modAtPath) {
                foreach ($modId in $modAtPath.Ids) {
                    $record = $loaderRecords["$($modAtPath.Root)|$modId"]
                    if ($record.SeenAt) { $launchRows += [pscustomobject]@{
                        At=$record.SeenAt; Path=$path; Source="Loader listed ID $modId in $($record.Source) ($($record.DateSource); file bytes unverified)"
                    } }
                }
            }
            $match = Get-PostLaunchFileChange $path $launchRows @($changesByPath[$path].ToArray())
            if ($match) { $postLaunchChanges[$path] = $match }
        }
        if ($FullScan -and ('RainCheck.NtfsHistory' -as [type])) {
            $byIdentity = @{}
            if ($findingPaths.Count -gt 100) { $issues.Add('Shared file identity checks were capped at 100 flagged paths.') }
            foreach ($path in ($findingPaths | Sort-Object | Select-Object -First 100)) {
                if ($path -notmatch '^[A-Z]:\\') { continue }
                try { $identity = [RainCheck.NtfsHistory]::GetFileIdentity($path) } catch { continue }
                if (-not $identity) { continue }
                if (-not $byIdentity.ContainsKey($identity)) { $byIdentity[$identity] = [Collections.Generic.List[string]]::new() }
                $byIdentity[$identity].Add($path)
            }
            foreach ($paths in $byIdentity.Values) {
                if ($paths.Count -lt 2) { continue }
                foreach ($path in $paths) { $hardLinksByPath[$path] = @($paths | Where-Object { $_ -ne $path }) }
            }
        }
    }
    function Read-SrumEvidence {
        $srumRows = @{}
        $srumStatus = 'Fallback skipped because launch history is available'
        $recentLaunchCount = @($history | Where-Object { $_.Source -in 'Windows BAM','Windows PCA','Windows Prefetch' -or $_.Action -like 'Recorded process start*' } | Select-Object -First 3).Count
        if ($SrumCsv -or $recentLaunchCount -lt 3) {
            $srumScratch = $null
            $srumProcess = $null
            try {
                $srumSource = if ($SrumCsv) { 'Imported SRUM CSV' } else { 'Windows powercfg energy export' }
                $srumPath = $SrumCsv
                if (-not $srumPath -and $Offline) { $srumStatus = 'Automatic export skipped in offline mode' }
                elseif (-not $srumPath -and -not $isElevated) { $srumStatus = 'Automatic export requires an Administrator session or a supplied SRUM CSV' }
                elseif (-not $srumPath) {
                    $srumScratch = Join-Path $tempDirectory ('RainCheck-SRUM-' + [guid]::NewGuid().ToString('N') + '.csv')
                    $systemDir = if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { 'Sysnative' } else { 'System32' }
                    $config = [Diagnostics.ProcessStartInfo]::new()
                    $config.FileName = Join-Path $env:WINDIR "$systemDir\powercfg.exe"
                    $config.Arguments = '/srumutil /output "' + $srumScratch + '" /csv'
                    $config.UseShellExecute = $false
                    $config.CreateNoWindow = $true
                    $config.RedirectStandardOutput = $true
                    $config.RedirectStandardError = $true
                    $srumStatus = 'Windows powercfg could not start the energy export'
                    $srumProcess = [Diagnostics.Process]::Start($config)
                    $srumProcess.BeginOutputReadLine()
                    $srumProcess.BeginErrorReadLine()
                    $srumStatus = 'Windows powercfg energy export timed out after 15 seconds'
                    if (-not $srumProcess.WaitForExit(15000)) { throw 'Export timed out' }
                    $srumStatus = "Windows powercfg energy export failed (exit $($srumProcess.ExitCode))"
                    if ($srumProcess.ExitCode -ne 0) { throw 'Export failed' }
                    $srumPath = $srumScratch
                }
                if ($srumPath) {
                    $srumStatus = "$srumSource could not be read within scan limits"
                    $file = Get-Item -LiteralPath $srumPath -Force -ErrorAction Stop
                    if ($file.PSIsContainer -or $file.Length -gt 32MB -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsupported CSV' }
                    $gameExecutables = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
                    foreach ($game in $liveInstances.Values) {
                        if (-not $game.Invalid -and $game.Executable) { [void]$gameExecutables.Add($game.Executable) }
                    }
                    $srumDevices = @{}
                    foreach ($drive in $systemDrives | Where-Object { $_.IsReady -and $_.DriveType -in 'Fixed','Removable' }) {
                        $letter = $drive.Name.TrimEnd('\')
                        $device = [RainCheck.ArchiveIndicators]::DevicePath($letter)
                        if ($device -and -not $srumDevices.ContainsKey($device)) { $srumDevices[$device] = $letter }
                    }
                    $rowsRead = 0
                    $knownSchema = $false
                    $scanEnd = (Get-Date).AddMinutes(5)
                    Import-Csv -LiteralPath $file.FullName -ErrorAction Stop | Select-Object -First 50001 | ForEach-Object {
                        $rowsRead++
                        if ($rowsRead -gt 50000) { return }
                        $path = if ($_.ExeInfo) { [string]$_.ExeInfo } else { [string]$_.AppId }
                        $rawTime = if ($_.EventTimestamp) { [string]$_.EventTimestamp } else { [string]$_.Timestamp }
                        if (-not $knownSchema) {
                            $columns = $_.PSObject.Properties.Name
                            $knownSchema = ('ExeInfo' -in $columns -or 'AppId' -in $columns) -and ('EventTimestamp' -in $columns -or 'Timestamp' -in $columns)
                        }
                        if ($path -match '^(\\Device\\[^\\]+)(\\[^|\p{C}]+)$' -and $srumDevices.ContainsKey($Matches[1])) {
                            $path = $srumDevices[$Matches[1]] + $Matches[2]
                        }
                        if ($path -notmatch '^[A-Z]:\\[^|\p{C}<>:"?*]{1,1500}\.exe$' -or
                            -not ($gameExecutables.Contains($path) -or (Test-TrackedPath $path))) { return }
                        $stamp = [datetimeoffset]::MinValue
                        $filetime = 0L
                        if ($rawTime -match '^\d{16,19}$' -and [long]::TryParse($rawTime, [ref]$filetime)) {
                            try { $stamp = [datetimeoffset]([datetime]::FromFileTimeUtc($filetime)) } catch [ArgumentOutOfRangeException] { return }
                        } elseif (-not [datetimeoffset]::TryParse($rawTime, $dateCulture, 'AssumeUniversal', [ref]$stamp)) { return }
                        $at = $stamp.LocalDateTime
                        if ($at -lt $since -or $at -gt $scanEnd) { return }
                        $row = $srumRows[$path]
                        if ($row) {
                            if ($at -lt $row.First) { $row.First = $at }
                            if ($at -gt $row.Last) { $row.Last = $at }
                            $row.Count++
                        } elseif ($srumRows.Count -lt 256) {
                            $srumRows[$path] = [pscustomobject]@{ Path=$path; First=$at; Last=$at; Count=1 }
                        }
                    }
                    $srumStatus = if (-not $rowsRead) { "$srumSource returned no data rows" }
                        elseif (-not $knownSchema) { "$srumSource returned an unsupported column layout" }
                        else { "$srumSource | $($srumRows.Count) relevant executable paths in the lookback" }
                    if ($rowsRead -gt 50000 -or $srumRows.Count -ge 256) { $srumStatus += ' | Read or path limit reached' }
                }
            } catch {
                # The report retains the stage that failed. Raw powercfg output can contain local paths.
            } finally {
                if ($srumProcess) {
                    try { if (-not $srumProcess.HasExited) { $srumProcess.Kill(); [void]$srumProcess.WaitForExit(1000) } }
                    catch {} finally { $srumProcess.Dispose() }
                }
                if ($srumScratch) { Remove-Item -LiteralPath $srumScratch -Force -ErrorAction SilentlyContinue }
            }
        }
        [pscustomobject]@{ Status=$srumStatus; Rows=$srumRows }
    }
    $srum = if ($windowsHost) { Read-SrumEvidence }
    if ($history.Count -gt 150) { $issues.Add('The report shows only the 150 most recent matching history records.') }
    $history = @($history | Sort-Object At -Descending | Select-Object -First 150)
    Start-ScanPhase 'Assemble mod findings'
    $historyByPath = @{}
    foreach ($record in $history) {
        $paths = @($record.Path)
        if ($record.PreviousPath -and $record.PreviousPath -ne $record.Path) { $paths += $record.PreviousPath }
        foreach ($path in $paths) {
            if (-not $path) { continue }
            if (-not $historyByPath.ContainsKey($path)) { $historyByPath[$path] = [Collections.Generic.List[object]]::new() }
            $records = $historyByPath[$path]
            if ($records.Count -lt 8) { $records.Add($record) }
        }
    }
    $scanIssues = @($issues | Sort-Object -Unique)
    $recentShortcutEvidence = [Collections.Generic.List[string]]::new()
    if ($windowsHost) {
        try {
            $recent = Get-Item -LiteralPath ([Environment]::GetFolderPath('Recent')) -ErrorAction Stop
            if ($recent.PSIsContainer -and -not ($recent.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                foreach ($shortcut in (Get-ChildItem -LiteralPath $recent.FullName -Filter '*.lnk' -File -ErrorAction Stop |
                    Where-Object { $_.LastWriteTime -ge $since -and $_.Length -le 128KB -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                    Sort-Object LastWriteTime -Descending | Select-Object -First 256)) {
                    $reader = $null
                    try {
                        $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($shortcut.FullName))
                        $target = Read-LocalShortcutTarget $reader.ReadBytes(131073)
                        if (Test-RelevantShortcutTarget $target $suspects $roots "$knownArchiveNames|$standaloneNames") {
                            $recentShortcutEvidence.Add("Shell shortcut target | $target | Shortcut modified $(Format-LocalTimestamp $shortcut.LastWriteTime) | $($shortcut.FullName)")
                            if ($recentShortcutEvidence.Count -ge 16) { break }
                        }
                    } catch {} finally { if ($reader) { $reader.Dispose() } }
                }
            }
            foreach ($folderName in 'CustomDestinations','AutomaticDestinations') {
                if ($recentShortcutEvidence.Count -ge 24) { break }
                $folder = Get-Item -LiteralPath (Join-Path $recent.FullName $folderName) -ErrorAction SilentlyContinue
                if (-not $folder -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                foreach ($list in (Get-ChildItem -LiteralPath $folder.FullName -File -Filter ('*.' + $folderName + '-ms') -ErrorAction SilentlyContinue |
                    Where-Object { $_.Length -le 512KB -and $_.LastWriteTime -ge $since -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                    Sort-Object LastWriteTime -Descending | Select-Object -First 12)) {
                    try {
                        $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($list.FullName))
                        try { $bytes = $reader.ReadBytes(524289) } finally { $reader.Dispose() }
                        foreach ($target in (Read-JumpListShortcutTargets $bytes | Select-Object -Unique)) {
                            if (Test-RelevantShortcutTarget $target $suspects $roots "$knownArchiveNames|$standaloneNames") {
                                $recentShortcutEvidence.Add("Jump List embedded shortcut | $target | Container modified $(Format-LocalTimestamp $list.LastWriteTime) | $($list.FullName)")
                                if ($recentShortcutEvidence.Count -ge 24) { break }
                            }
                        }
                    } catch {}
                    if ($recentShortcutEvidence.Count -ge 24) { break }
                }
            }
        } catch {}
    }
    $archiveLimits = @($scanIssues | Where-Object { $_ -like 'Bundled archive skipped by inspection limits:*' })
    $otherIssues = @($scanIssues | Where-Object { $_ -notlike 'Bundled archive skipped by inspection limits:*' })
    $folderChecks = @($configuredFolderChecks | Sort-Object -Unique)
    $bundleIssuesByFile = @{}
    foreach ($issue in $scanIssues) {
        if ($issue -match '^(?<reason>(?:Loader-declared|Bundled) (?:archive [^:]+|bytecode inspection incomplete)|Duplicate metadata inspection limit reached|Archive inspection skipped above [^:]+|Bytecode inspection limit reached|Method behavior inspection limit reached|Class data could not be inspected|Embedded class inspection incomplete|File could not be inspected): (?<file>[^>]+?)(?: > (?<entry>.+))?$') {
            $path = $Matches.file
            if ($Matches.reason -eq 'File could not be inspected' -and -not ($files[$path].Inspect -or $files[$path].ProbeClasses)) { continue }
            if (-not $bundleIssuesByFile.ContainsKey($path)) { $bundleIssuesByFile[$path] = [Collections.Generic.List[string]]::new() }
            $precedence = if ($Matches.entry) { "$($Matches.reason): $($Matches.entry)" } else { $Matches.reason }
            $bundleIssuesByFile[$path].Add($precedence)
        }
    }
    if ($moduleWorker) {
        try {
            foreach ($record in $moduleWorker.EndInvoke($moduleJob)) { $moduleChecks[$record.Path] = $record }
        } catch {
            # Any unfinished items are checked in the main session.
        } finally { $moduleWorker.Dispose() }
    }
    $remainingModules = [string[]]@($modulePathsToVerify | Where-Object { -not $moduleChecks.ContainsKey($_) })
    if ($remainingModules.Count) {
        foreach ($record in (& $verifyModules $remainingModules)) { $moduleChecks[$record.Path] = $record }
    }
    for ($sectionIndex = $moduleSections.Count - 1; $sectionIndex -ge 0; $sectionIndex--) {
        $section = $moduleSections[$sectionIndex]
        $records = @(foreach ($path in $section.Paths) { $moduleChecks[$path] })
        $liveEvidence.InsertRange($section.After, (Format-ModuleEvidence $records))
    }

    $moduleResults = @($liveEvidence | Where-Object { $_ -match '^  Loaded DLLs(?: unavailable|:)' })
    $liveStatus = if (-not $windowsHost) { 'Windows only' } elseif (-not $moduleResults.Count) { 'No live inspection completed' }
        elseif ($moduleResults -match 'unavailable') { 'Some or all module reads unavailable' }
        else { 'Loaded DLLs checked' }
    $watchNativePaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $watchExePaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $inputTrace = $null
    $liveWatch = if ($LiveWatchSeconds) {
        Start-ScanPhase 'Windows live watch'
        if ($liveWatchWorker) {
            try {
                $liveWatchWorker.Finish.Set()
                while (-not $liveWatchWorker.Invocation.IsCompleted) {
                    Show-ScanStatus 96 'Finishing the Minecraft live watch' -Stage:$interactive
                    Start-Sleep -Milliseconds 250
                }
                $result = $liveWatchWorker.Worker.EndInvoke($liveWatchWorker.Invocation) | Select-Object -Last 1
                if (-not $result.Watch) { throw 'The live watch returned no result.' }
                $watchNativePaths = $result.Native
                $watchExePaths = $result.Executables
                $inputTrace = $result.InputTrace
                foreach ($row in $inputTrace.Rows) {
                    if ($row.Receipt) {
                        Add-Timeline $row.Receipt 'Verified delivery in controlled test' "Minecraft PID $($row.Pid) | $($row.MinecraftPath) | Sender PID $($row.SenderPid) | $($row.SenderPath)" 'Minecraft receipt and pipe trigger' 'Input' -GamePid $row.Pid
                    } elseif ($row.First) {
                        Add-Timeline $row.First 'Synthetic input while Minecraft had focus' "Minecraft PID $($row.Pid) | $($row.MinecraftPath) | Sender and delivery unverified" 'Windows live input watch' -GamePid $row.Pid
                    }
                }
                foreach ($row in @($result.Watch.Events) + @($result.Watch.Coverage)) {
                    if ($row.Kind -notin 'Change','Stopped') { continue }
                    $subject = if ($row.Detail) { "PID $($row.Pid) | $($row.Detail)" } else { "PID $($row.Pid)" }
                    Add-Timeline $row.At $row.Action $subject 'Windows live watch' -GamePid $row.Pid
                }
                $result.Watch
            } catch { [pscustomobject]@{ Error=$_.Exception.Message } }
        } else { [pscustomobject]@{ Error=$liveWatchStartError } }
    }
    Start-ScanPhase 'Native file evidence'
    $nativeFindings = [ordered]@{}
    $nativeDeep = [ordered]@{}
    $threadModules = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($thread in $nativeThreadRows) {
        if ($thread.Module) { [void]$threadModules.Add($thread.Module) }
    }
    $nativeCounts = @{ Checked=0; Skipped=0; Failed=0; Partial=0; Bytes=[long]0 }
    $nativeCandidates = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $nativeOrder = @(
        $nativeThreadRows | ForEach-Object { $_.Module }
        $watchNativePaths
        $moduleChecks.Values | Where-Object Signature -ne 'Valid' | Sort-Object Path | ForEach-Object Path
        $nativeGameLoads.Values | ForEach-Object { $_ } | Sort-Object At -Descending | ForEach-Object Path
        $modulePathsToVerify
        $discoveredNativePaths | Sort-Object
        $files.Keys | Where-Object { $_ -match '\.dll$' } | Sort-Object
    )
    foreach ($path in $nativeOrder) {
        if (-not $path -or -not $nativeCandidates.Add($path)) { continue }
        if ($nativeCandidates.Count -gt 96 -or $nativeCounts.Bytes -ge 128MB) { $nativeCounts.Skipped++; continue }
        if ($windowsHost -and $path -notmatch '^[A-Z]:\\') { $nativeCounts.Skipped++; continue }
        $deepCandidate = $NativeFlossTool -and $nativeDeep.Count -lt 2 -and
            ($threadModules.Contains($path) -or ($moduleChecks.ContainsKey($path) -and $moduleChecks[$path].Signature -ne 'Valid'))
        $result = Get-NativeStringReview $path ([Math]::Min(16MB,128MB-$nativeCounts.Bytes)) -RequireHash:$deepCandidate
        $nativeCounts.Bytes += $result.Bytes
        if ($result.Status -eq 'Inspected') {
            $nativeCounts.Checked++
            if ($result.Limited) { $nativeCounts.Partial++ }
            if ($result.Hits.Count -or $result.InputImports.Count) { $nativeFindings[$path] = $result }
            if ($NativeFlossTool -and $result.Hash -and $nativeDeep.Count -lt 2 -and ($deepCandidate -or $result.Hits.Count)) {
                $nativeDeep[$path] = @(Invoke-NativeFloss $path $result.Hash)
            }
        } elseif ($result.Status -like '*limit*' -or $result.Status -like 'Linked*') { $nativeCounts.Skipped++ }
        else { $nativeCounts.Failed++ }
    }
    $exeCounts = @{ Checked=0; Skipped=0; Limited=0; Failed=0; Partial=0; Sampled=0; Bytes=[long]0 }
    $exePathLimit = 512
    $exeImageLimit = 128
    $exeByteLimit = 256MB
    $exeCandidates = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $exeFindings = [ordered]@{}
    $exeOrder = @(
        $nativeExecutableSources.Values | Sort-Object At -Descending | ForEach-Object Path
        $watchExePaths | Sort-Object
        $liveToolIntervals | ForEach-Object Path
        $discoveredExePaths | Sort-Object
    )
    $localNativeDrives = @($systemDrives | Where-Object { $_.IsReady -and $_.DriveType -in 'Fixed','Removable' } | ForEach-Object Name)
    foreach ($path in $exeOrder) {
        if (-not $path -or $nativeCandidates.Contains($path) -or -not $exeCandidates.Add($path)) { continue }
        if ($exeCandidates.Count -gt $exePathLimit -or $exeCounts.Checked -ge $exeImageLimit -or $exeByteLimit-$exeCounts.Bytes -lt 64KB) {
            $exeCounts.Skipped++
            $exeCounts.Limited++
            continue
        }
        if ($windowsHost -and ($path -notmatch '^[A-Z]:\\[^|\p{C}]+$' -or [IO.Path]::GetPathRoot($path) -notin $localNativeDrives -or
            [RainCheck.ArchiveIndicators]::LocalDirectoryTarget([IO.Path]::GetDirectoryName($path)) -ine [IO.Path]::GetDirectoryName($path))) {
            $exeCounts.Skipped++
            continue
        }
        $result = Get-NativeStringReview $path ([Math]::Min(16MB,$exeByteLimit-$exeCounts.Bytes-68)) -SampleSections
        $exeCounts.Bytes += $result.Bytes
        if ($result.Status -eq 'Inspected') {
            $exeCounts.Checked++
            if ($result.Limited) { $exeCounts.Partial++ }
            if ($result.Sampled) { $exeCounts.Sampled++ }
            if ($result.Hits.Count -or $result.InputImports.Count) { $exeFindings[$path] = $result }
        } elseif ($result.Status -like '*limit*') { $exeCounts.Skipped++; $exeCounts.Limited++ }
        elseif ($result.Status -like 'Linked*') { $exeCounts.Skipped++ }
        else { $exeCounts.Failed++ }
    }
    $nativeExecutions = @{}
    $ipcStarts = @{}
    $ipcEventsByGuid = @{}
    $observedNativeProcesses = @{}
    $nativeEvidenceAt = Get-Date
    if ($windowsHost -and ($nativeFindings.Count -or $exeFindings.Count)) {
        foreach ($process in (Get-Process -ErrorAction SilentlyContinue)) {
            try {
                $path = $process.Path
                if (-not $path -or (-not $nativeFindings.Contains($path) -and -not $exeFindings.Contains($path))) { continue }
                $started = $process.StartTime
                $observed = Get-Date
                if (-not $started -or $started -gt $observed -or $process.HasExited) { continue }
                $observedNativeProcesses[$path] = @($observedNativeProcesses[$path] | Where-Object { $_ }) +
                    [pscustomobject]@{ Pid=$process.Id; At=$observed; Start=$started }
            } catch {}
        }
    }
    foreach ($findings in @($nativeFindings,$exeFindings)) {
        foreach ($path in $findings.Keys) {
            $result = $findings[$path]
            if ($path -notmatch '\.exe$' -or -not $result.Hash -or -not $nativeProcessStarts.ContainsKey($path)) { continue }
            $starts = @(foreach ($start in $nativeProcessStarts[$path]) {
                if ($start.Hash -ne $result.Hash -or $start.At -gt $nativeEvidenceAt) { continue }
                $end = Get-RecordedProcessEnd $start.At $recordedEnds[$start.Guid] $path
                $source = "Sysmon event 1, record $($start.RecordId) | SHA-256 $($result.Hash)"
                Add-Timeline $start.At 'Executable start matched by SHA-256' "PID $($start.Pid) | $path" $source 'Execution' $end
                if ($start.At -lt $testWindow -and $end -and $end -lt $testWindow) { continue }
                [pscustomobject]@{ Guid=$start.Guid; Pid=$start.Pid; At=$start.At; End=$end; RecordId=$start.RecordId }
            })
            if (-not $starts.Count) { continue }
            $nativeExecutions[$path] = @($starts | Sort-Object At -Descending | Select-Object -First 5)
            if ($result.NamedPipeImports.Count) {
                foreach ($start in $nativeExecutions[$path]) { $ipcStarts[$start.Guid] = @{ Path=$path; Start=$start } }
            }
        }
    }
    $ipcEventStatus = 'No hash-matched launch for a named-pipe finding'
    if ($ipcStarts.Count) {
        try {
            $pipeEvents = @(Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Sysmon/Operational';Id=17,18;StartTime=$testWindow} -MaxEvents 500 -ErrorAction Stop)
            $ipcEventStatus = if ($pipeEvents.Count -eq 500) { '500-event read limit reached' } else { 'Checked available events' }
            foreach ($event in $pipeEvents) {
                if ($event.Id -notin 17,18 -or -not $event.TimeCreated -or $event.TimeCreated -lt $testWindow -or $event.TimeCreated -gt $nativeEvidenceAt) { continue }
                $fields = @{}
                foreach ($field in ([xml]$event.ToXml()).Event.EventData.Data) { $fields[[string]$field.Name] = [string]$field.'#text' }
                if (-not $fields['ProcessGuid']) { continue }
                $identity = $ipcStarts[$fields['ProcessGuid']]
                if (-not $identity -or $fields['Image'] -ne $identity.Path -or $fields['ProcessId'] -ne $identity.Start.Pid -or
                    $event.TimeCreated -lt $identity.Start.At -or ($identity.Start.End -and $event.TimeCreated -ge $identity.Start.End)) { continue }
                if (-not $ipcEventsByGuid.ContainsKey($identity.Start.Guid)) { $ipcEventsByGuid[$identity.Start.Guid] = [Collections.Generic.List[object]]::new() }
                $ipcEventsByGuid[$identity.Start.Guid].Add([pscustomobject]@{ At=$event.TimeCreated; Id=$event.Id; RecordId=$event.RecordId })
            }
        } catch {
            $ipcEventStatus = if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 'No retained named-pipe events in the test window' }
                else { 'Named-pipe event history unavailable or incomplete' }
        }
    }
    function Format-NativeExecutionEvidence([string]$Path, $Result) {
        foreach ($process in $observedNativeProcesses[$Path]) {
            "  Running process observed | PID $($process.Pid) | Started $(Format-LocalTimestamp $process.Start) | Seen $(Format-LocalTimestamp $process.At) | Executable path only | Executable path: $Path"
        }
        foreach ($start in $nativeExecutions[$Path]) {
            $pipeEvents = @($ipcEventsByGuid[$start.Guid] | Where-Object { $_ })
            $during = $null
            $prior = $null
            $recent = $start.At -ge $testWindow -or ($start.End -and $start.End -ge $testWindow) -or $pipeEvents.Count
            foreach ($game in $recentGames) {
                if ($game.End -and $game.End -ge $testWindow) {
                    $from = if ($game.Start -gt $testWindow) { $game.Start } else { $testWindow }
                    $startedDuring = $start.At -ge $from -and $start.At -lt $game.End
                    $boundedOverlap = $start.End -and $start.End -gt $from -and $start.At -lt $game.End
                    $pipeDuring = $pipeEvents | Where-Object { $_.At -ge $from -and $_.At -lt $game.End } | Select-Object -First 1
                    if ($startedDuring -or $boundedOverlap -or $pipeDuring) { $during = $game; break }
                }
                if (-not $prior -and $game.Start -ge $testWindow -and $start.At -lt $game.Start -and $start.At -ge $game.Start.AddMinutes(-5)) {
                    $prior = $game
                }
            }
            if (-not ($during -or $prior -or $recent)) { continue }
            "  Execution verified by matching SHA-256 and path | Sysmon event 1, record $($start.RecordId) | PID $($start.Pid) | $(Format-LocalTimestamp $start.At) | Executable path: $Path"
            if ($during) { "  Timing: Execution within the observed lifetime of Minecraft PID $($during.Pid) | Minecraft started $(Format-LocalTimestamp $during.Start) | $($during.Source)" }
            elseif ($prior) { "  Timing: Launch within five minutes before Minecraft PID $($prior.Pid) started at $(Format-LocalTimestamp $prior.Start) | Overlap unverified" }
            else { '  Timing: Minecraft session overlap unverified' }
            foreach ($pipe in ($pipeEvents | Sort-Object At -Descending | Select-Object -First 3)) {
                $action = if ($pipe.Id -eq 17) { 'created' } else { 'connected' }
                "  Named pipe $action by the same process | Sysmon event $($pipe.Id), record $($pipe.RecordId) | $(Format-LocalTimestamp $pipe.At)"
            }
        }
        if ($Result.NamedPipeImports.Count) {
            $coverage = if ($nativeExecutions.ContainsKey($Path)) { $ipcEventStatus } else { 'No hash-matched launch for this executable' }
            "  Pipe event coverage: $coverage"
            '  Input delivery to Minecraft: Unverified. Process starts and pipe events do not identify the recipient of synthetic input.'
        }
    }
    $liveNativeRows = @(foreach ($path in $nativeFindings.Keys) {
        if (-not $liveModules.ContainsKey($path)) { continue }
        foreach ($gamePid in $liveModules[$path].Keys) {
            $game = $liveInstances[$gamePid]
            if (-not $game -or $game.Invalid) { continue }
            [pscustomobject]@{ Path=$path; At=$liveModules[$path][$gamePid]; Pid=$gamePid }
        }
    })
    $runtimeReviewLoads = @($nativeGameLoads.Values | ForEach-Object { $_ } |
        Where-Object { $nativeFindings.Contains($_.Path) -or ($_.Hash -and $signatures[$_.Hash].Kind -eq 'Standalone') } |
        Sort-Object At -Descending)
    foreach ($load in $runtimeReviewLoads) {
        $digest = if ($load.Hash) { " | Recorded SHA-256 $($load.Hash)" } else { ' | Path only' }
        if ($load.Pid -match '^[1-9]\d*$') {
            Add-Timeline $load.At 'DLL load recorded in Minecraft' "Minecraft PID $($load.Pid) | $($load.Path)" "Sysmon event 7, record $($load.RecordId)$digest" 'NativeLoad' -GamePid $load.Pid
        }
    }
    $nativeRanges = Read-NativeModuleHistory $NativeModuleHistory
    $nativeRuntimeReview = @(
        "Historical module range coverage: $($nativeRanges.Status)"
        "Remote-thread source coverage: $sysmonAccessStatus"
        "Live module coverage: $liveStatus"
        'This section covers loaded modules and retained events. See Windows live watch for any memory-map observations.'
        foreach ($row in ($liveNativeRows | Sort-Object At -Descending | Select-Object -First 30)) {
            "DLL observed in Minecraft | PID $($row.Pid) | $(Format-LocalTimestamp $row.At) | $($row.Path)"
            '  Source: live loaded-module list. The scan hash describes the file inspected on disk.'
        }
        foreach ($row in ($runtimeReviewLoads | Select-Object -First 30)) {
            "Image load recorded | Minecraft PID $($row.Pid) | $(Format-LocalTimestamp $row.At) | $($row.Path)"
            "  Sysmon event 7 | Record $($row.RecordId) | Process GUID $($row.Guid)"
            if ($row.Hash) {
                "  Historical SHA-256: $($row.Hash)"
                if ($nativeFindings.Contains($row.Path) -and $nativeFindings[$row.Path].Hash -ne $row.Hash) { '  Current file SHA-256 differs from the recorded load.' }
            } else { '  Historical file hash unavailable.' }
        }
        foreach ($row in ($nativeThreadRows | Sort-Object At -Descending | Select-Object -First 30)) {
            "Remote thread recorded | Minecraft PID $($row.Game.Pid) | $(Format-LocalTimestamp $row.At) | Source: $($row.SourcePath)"
            "  Sysmon event 8 | Record $($row.RecordId) | Target GUID $($row.TargetGuid)"
            if ($row.SourceGuid -match '^\{?[0-9a-fA-F-]{36}\}?$') { "  Source GUID: $($row.SourceGuid)" }
            if ($row.Address) { "  Runtime start address: $($row.Address)" }
            if ($row.Module) { "  Sysmon inferred start module: $($row.Module)" }
            $ranges = @(Resolve-NativeThreadAddress $row $nativeRanges.Intervals)
            if ($ranges.Count -eq 1) {
                $range = $ranges[0]
                $offset = (ConvertTo-NativeAddress $row.Address) - $range.Base
                ('  Address in supplied module interval: {0} + 0x{1:X} | CSV row {2}' -f $range.Path,$offset,$range.Row)
                if ($row.Module -and $row.Module -ine $range.Path) { '  The supplied interval disagrees with the Sysmon inferred module.' }
            } elseif ($ranges.Count -gt 1) { '  Address matches several supplied module intervals. Attribution is ambiguous.' }
            elseif ($row.Address -and $nativeRanges.Intervals.Count) { '  No supplied module interval covers this process and start address at the recorded time.' }
            if ($row.Load) {
                "  Same module path independently listed by Sysmon event 7 | Record $($row.Load.RecordId) | $(Format-LocalTimestamp $row.Load.At)"
            } else { '  Start module lacks a unique corroborating load record in this process.' }
        }
        if ($runtimeReviewLoads.Count -gt 30 -or $nativeThreadRows.Count -gt 30 -or $liveNativeRows.Count -gt 30) { 'Native runtime list reached its display limit.' }
        if (-not ($runtimeReviewLoads.Count -or $nativeThreadRows.Count -or $liveNativeRows.Count)) { 'No matching native runtime records retained in the inspected sources.' }
    )
    $serviceHistory = if ($windowsHost) { @(Get-ServiceHistory $since $testWindow) }
    function Format-History($Record) {
        $window = if ($Record.At -ge $testWindow) { ' [test window]' } else { '' }
        "$(Format-LocalTimestamp $Record.At)$window | $($Record.Action) | $($Record.Source)"
    }
    function Format-FindingPathHistory([string]$Path) {
        $change = $postLaunchChanges[$Path]
        if ($change) {
            "File changed after recorded activity | $(Format-LocalTimestamp $change.Launch.At) ($($change.Launch.Source)) -> $(Format-LocalTimestamp $change.Change.At) ($($change.Change.Action))"
            'The scan hash describes the current file. The earlier record may refer to different bytes.'
        }
        foreach ($linked in $hardLinksByPath[$Path]) { "Same NTFS file as flagged path: $linked" }
    }
    $findingGroups = @($findingPaths | Group-Object {
        if ($archiveFingerprints.ContainsKey($_)) { 'sha256:' + $archiveFingerprints[$_] } else { 'path:' + $_ }
    } | Sort-Object { [IO.Path]::GetFileName((($_.Group | Sort-Object)[0])) }, Name)
    $findingBlocks = @(for ($index = 0; $index -lt $findingGroups.Count; $index++) {
        $paths = @($findingGroups[$index].Group | Sort-Object)
        [pscustomobject]@{ Id=('F{0:D3}' -f ($index + 1)); Paths=$paths }
    })
    $reviewedJars = @(foreach ($block in $findingBlocks) {
        $path = $block.Paths[0]
        if ($inventoryByFile[$path] -or $path -match '\.jar(?:\.disabled)?$') {
            @{ Path = $path; Sha256 = $archiveFingerprints[$path] }
        }
    })
    $megabaseEvidence = @{}
    $verificationPaths = @($reviewedJars | ForEach-Object Path) + @($files.Keys | Where-Object { $_ -match '\.jar(?:\.disabled)?$' })
    Start-ScanPhase 'Check JAR release databases'
    $modrinthEvidence = Get-ModrinthReleaseEvidence @(foreach ($path in ($verificationPaths | Sort-Object -Unique)) {
        @{Path=$path; Sha256=$archiveFingerprints[$path]; Snapshot=$releaseSnapshots[$path]}
    }) $megabaseEvidence
    $curseForgeReferenceIds = @{}
    if ($CurseForgeReferences -and -not $Offline) {
        try {
            $referenceFile = Get-Item -LiteralPath $CurseForgeReferences
            if ($referenceFile.PSIsContainer -or $referenceFile.Length -gt 128KB) { throw 'Unsupported reference file' }
            foreach ($row in (Import-Csv -LiteralPath $referenceFile.FullName)) {
                if ($row.SHA256 -match '^[a-f0-9]{64}$' -and $row.FileId -match '^[1-9]\d{0,8}$') {
                    $curseForgeReferenceIds[$row.SHA256] = $row.FileId
                }
            }
        } catch { $issues.Add('CurseForge reference CSV could not be read.') }
    }
    $curseForgeEvidence = Get-CurseForgeReleaseEvidence @(foreach ($item in $reviewedJars) {
        $id = if ($item.Sha256 -and $curseForgeReferenceIds[$item.Sha256]) { $curseForgeReferenceIds[$item.Sha256] } else { $curseForgeIds[$item.Path] }
        if ($id) { @{Path=$item.Path; Sha256=$item.Sha256; Id=$id} }
    }) $env:RAIN_CHECK_CURSEFORGE_API_KEY
    function Format-Overlap($Row) {
        if ($Row.To) { "Overlapped Minecraft | $(Format-LocalTimestamp $Row.From) to $(Format-LocalTimestamp $Row.To)" }
        else { 'Session overlap unknown (missing process endpoint)' }
    }
    function Get-FindingHeadline([string[]]$Reasons, [string[]]$Evidence) {
        foreach ($pattern in '\(exact hash\)$','\((class fingerprint|selected class match|embedded class fingerprint)\)$','^Shield timing change$',
            '^Bytecode behavior: totem item check and explicit offhand swap','^Bytecode behavior: totem checks (?:in code connected|connected to an explicit offhand swap)','^Bytecode behavior: offhand and totem','^AutoTotem indicator$','^Bytecode behavior:','\(mod ID\)$',
            '^(?:Targeting and attack-like flow|Totem offhand flow|Reach setter flow|Cleartext combat module labels) \(review\)$') {
            $match = $Reasons | Where-Object { $_ -match $pattern } | Select-Object -First 1
            if ($match) {
                if ($match -match '^(?:AutoTotem indicator|Bytecode behavior: (?:totem item check|totem checks (?:in code connected|connected to an explicit offhand swap)|offhand and totem))') {
                    $classification = Get-TotemFindingType $match $Evidence
                    return $classification[0]
                }
                return ($match -replace '^Bytecode behavior: ','')
            }
        }
        $Reasons | Select-Object -First 1
    }
    function Get-TotemFindingType([string]$Reason, [string[]]$Evidence) {
        switch -Regex ($Reason) {
            '^Bytecode behavior: totem item check' { 'Auto Totem (offhand swap)', 'Tick code checks the totem item and calls an inventory swap with the offhand button. Static inspection leaves the source slot and activation conditions for review.'; break }
            '^Bytecode behavior: totem checks connected to an explicit offhand swap' { 'Auto Totem (bundled offhand swap)', 'A tick callback reaches an offhand swap through a declared bundle. Review the displayed path and activation conditions.'; break }
            '^Bytecode behavior: totem checks in code connected' { 'Auto Totem (connected swap code)', 'Tick code calls an offhand swap and reaches helper code that checks totems and the offhand. The trace leaves the source item for review.'; break }
            '^Bytecode behavior: offhand and totem' { 'Auto Totem (code indicator)', 'A client tick reaches code that checks the offhand and the totem item before an inventory action.'; break }
            '^AutoTotem indicator$' {
                if ($Evidence -contains 'Automatic totem equip | Declared mod behavior') {
                    'Auto Totem (declared)', 'The mod metadata declares automatic totem equipping.'
                } else {
                    'Auto Totem (identifier lead)', 'The archive declares the totemequip mod ID. A manifest can reuse that ID.'
                }
                break
            }
        }
    }
    function Format-SuspectedCheat([string[]]$Reasons, [string[]]$Evidence) {
        $classified = [ordered]@{}
        $orderedReasons = @($Reasons | Sort-Object @{Expression={
            if ($_ -match '^Bytecode behavior: totem item check') { -2 }
            elseif ($_ -match '^Bytecode behavior: totem checks in code connected') { -1 }
            elseif ($_ -match '^Bytecode behavior:') { 0 }
            elseif ($_ -match '\(mod ID\)$') { 2 }
            else { 1 }
        }},@{Expression={$_}})
        foreach ($reason in $orderedReasons) {
            $result = switch -Regex ($reason -replace '^Bytecode behavior: ') {
                '^(?:totem item check|totem checks (?:in code connected|connected to an explicit offhand swap)|offhand and totem checks|AutoTotem indicator$)' {
                    if (-not ($classified.Keys -like 'Auto Totem*')) { Get-TotemFindingType $reason $Evidence }
                    break
                }
                '^entity from a hit result flows into an attack' { 'Triggerbot-style auto-attack', 'An entity extracted from a hit result is passed to the attack call on a client tick.'; break }
                '^target access before an attack' { 'Targeted auto-attack', 'A method reached from a client tick reads a target and then calls an attack.'; break }
                '^attack or use key changes with targeting' { 'Targeted combat input', 'Tick code reads targeting data and changes the attack or use key state.'; break }
                '^aim changes with target access' { 'Aim assist', 'A client tick connects aim changes, target access, and an attack call.'; break }
                '^target-linked rotation packet send' { 'Target-linked rotation packets', 'Code sends a rotation packet on a path connected to a target and an attack or placement action.'; break }
                '^end crystal item check and targeted block interaction' { 'Possible automatic crystal placement', 'One tick-linked method checks for the crystal item and calls a block interaction with targeting code. Review the arguments to confirm placement.'; break }
                '^end crystal entity check and attack on a traced target' { 'Possible automatic crystal breaking', 'One tick-linked method checks for a crystal entity and passes a traced target to an attack. Review the branch to confirm which target can be attacked.'; break }
                '^elytra and chest-slot checks' { 'Possible elytra or chest armor swap', 'One tick-linked method checks the elytra and chest slot and calls an inventory action. Review the slot arguments to identify what moves.'; break }
                '^crystal targeting with automatic use and attack' { 'Crystal combat automation', 'A client tick connects crystal targeting to use and attack calls.'; break }
                '^targeted anchor and glowstone interaction' { 'Anchor combat automation', 'A client tick connects anchor and glowstone interactions to slot changes.'; break }
                '^Mace combat automation' { 'Mace combat automation', 'The same class references the mace, slot switching, and combat input alongside a tick hook or reach change.'; break }
                '^Spear combat automation' { 'Spear combat automation', 'The same class references the spear, slot switching, and combat input alongside a tick hook or reach change.'; break }
                '^slot switching with combat or use input' { 'Combat hotbar automation', 'Tick code combines slot switching with an attack or use action.'; break }
                '^reach attribute and attribute write' { 'Reach modification', 'Connected gameplay code references the reach attribute and calls an attribute write.'; break }
                '^entity hitbox expansion' { 'Hitbox expansion', 'Code expands an entity bounding box and connects it to a replacement callback or targeted attack.'; break }
                '^Shield timing change$' { 'No Shield Delay', 'The mod metadata declares a change to shield blocking delay.'; break }
                '^handling that can change or suppress an entity velocity update' { 'Velocity manipulation', 'Code checks a velocity update and can change or suppress it.'; break }
                '^gameplay packet cancellation with a shared queue' { 'Packet buffering or replay (Blink-style)', 'One method cancels gameplay packets and queues them. Another drains the same queue and sends packets.'; break }
                '^gameplay packet type check and callback cancellation' { 'Packet interception and conditional blocking', 'The same method checks a gameplay packet type and can cancel the callback.'; break }
                '^Disguised Clumps sample \(exact hash\)$' { 'Packet interception and conditional blocking', 'The exact file matches the inspected sample with an outgoing packet hook that can block a send.'; break }
                '^gameplay packet type check and changed callback return' { 'Packet callback modification', 'The same method checks a gameplay packet type and changes a callback return value.'; break }
                '^write to a gameplay packet field' { 'Packet field modification', 'Code writes a gameplay packet field outside the packet constructor.'; break }
                '^combat key release and direct attack or use' { 'Combat input replacement', 'Tick code releases a combat key and calls attack or use directly.'; break }
                '^movement changes with targeting' { 'Combat movement automation', 'A client tick connects movement changes to target access and attack calls.'; break }
                '^below-position and block-state checks' { 'Scaffold-style placement', 'Tick code checks the block below and combines placement with aim or slot control.'; break }
                '^container slot read and quick transfer' { 'Container transfer automation', 'A client tick reads a container slot and reaches a quick-transfer call.'; break }
                '^armor and item checks with an inventory action' { 'Auto Armor', 'Tick code checks armor and item state before reaching an inventory action.'; break }
                '^item-use cooldown cleared' { 'Fast use', 'Code clears the item-use cooldown on a path connected to automatic use.'; break }
                '^client tick reaches a fishing rod check' { 'Possible fishing automation', 'The code checks for a fishing rod and calls the item-use method within a branch that checks for a bite.'; break }
                '^code sets the camera to a new client player entity' { 'Possible detached camera', 'The mod creates a client player entity and makes it the camera target. Replay mods can use the same technique.'; break }
                '^code clears the block-breaking cooldown' { 'Possible FastBreak', 'Mining code sets the client cooldown to zero. Server-side breaking speed needs separate evidence.'; break }
                '^code sets the movement packet ground flag' { 'Possible NoFall', 'The method compares fall distance and sets the ground flag on a client-to-server movement packet inside that branch.'; break }
                '^code replaces the item-use speed multiplier' { 'Possible NoSlow', 'A mixin targets the local player item-use multiplier and supplies 1.0, which leaves movement speed unchanged while using an item.'; break }
                '^entity overlay drawn with depth testing disabled' { 'ESP-style entity overlay', 'The render path draws entity outlines with depth testing disabled.'; break }
                '^HUD code reads world entity positions' { 'Possible HUD-based ESP', 'The HUD reads entity positions and sizes and draws screen outlines. Review which entities it shows and whether walls hide them.'; break }
                '^render code scans and filters world blocks' { 'Possible block ESP', 'The renderer reads and filters block states in a loop and draws outlines. Review whether it shows blocks hidden by terrain.'; break }
                '^HUD draws outlines from a cache populated' { 'Possible cached block ESP', 'The block scan stores filtered results in a collection. The HUD reads the same field and draws outlines from those records.'; break }
                '^mining code sets block-breaking progress' { 'Possible FastBreak (progress)', 'The method writes the completed value to the client breaking-progress field.'; break }
                '^mining code sends a completion packet' { 'Possible FastBreak (packet)', 'The method calls the packet send API with a mining completion action while local breaking progress is below completion.'; break }
                '^code sends a ground-only movement packet' { 'Possible NoFall (ground-only packet)', 'The method passes a ground-only packet marked grounded to the send API inside the fall-distance branch.'; break }
                '^code overrides the item-use sprint restriction' { 'Possible NoSlow (sprint restriction)', 'A mixin replaces the item-use sprint restriction with false.'; break }
                '^mod entrypoint reaches decrypted class definition' { 'Decrypted class loader (review)', 'The mod entrypoint reaches code that passes decrypted bytes to Java class definition. The payload behavior is unverified.'; break }
                '^mod entrypoint loads classes from an embedded resource' { 'Embedded Java class loader (review)', 'A mod entrypoint reaches code that reads a resource and defines classes. Behavior findings below identify specific actions when available.'; break }
                '^ClickCrystals \(mod ID\)$' { 'Crystal automation (identifier lead)', 'The archive declares the ClickCrystals mod ID. A manifest can reuse that ID.'; break }
            }
            if (-not $result -or $classified.Contains($result[0])) { continue }
            $evidenceName = if ($reason -eq 'AutoTotem indicator') { 'Automatic totem equip' }
                elseif ($reason -match '^(Mace|Spear) combat automation') { "$($Matches[1]) references with combat control" }
                else { $reason }
            $code = $Evidence | Where-Object { $_ -like "$evidenceName* | *" -and $_ -match '\.class(?:\s|$)' } | Select-Object -First 1
            $classified[$result[0]] = @{ Why=$result[1]; Code=($code -replace '^.+? \| ', '') }
        }
        if (-not $classified.Count) {
            $identity = $Reasons | Where-Object { $_ -match '\((?:exact hash|class fingerprint|selected class match|mod ID|code indicator)\)$' } | Select-Object -First 1
            'Suspected cheat: Type undetermined'
            if ($identity) { "Why: $identity. $(Get-FlagExplanation $identity)" }
            else {
                $lead = $Reasons | Where-Object { $_ -match '^(?:Targeting and attack-like flow|Totem offhand flow|Reach setter flow|Cleartext combat module labels) \(review\)$' } | Select-Object -First 1
                if ($lead) { "Why: $(Get-FlagExplanation $lead)" }
                else { 'Why: The available indicators leave the cheat type unresolved. See the flagged evidence.' }
            }
            return
        }
        "Suspected cheat: $($classified.Keys -join ', ')"
        foreach ($type in $classified.Keys) {
            "Why ($type): $($classified[$type].Why)"
            if ($classified[$type].Code) { "  Code: $($classified[$type].Code)" }
        }
    }

    Start-ScanPhase 'Assemble findings'
    $traceReport = @(if ($tracePath) {
        'Archive trace'
        '-------------'
        "Path: $tracePath"
        if (-not $files.ContainsKey($tracePath)) { 'Discovery: Path was not selected as a candidate in this scan.' }
        else {
            if ($traceStage) { $traceStage }
            else { 'Discovered; archive inspection did not run for this candidate.' }
            $traceNotes = @($scanIssues | Where-Object { $_.Contains($tracePath) })
            $traceNotes
            if ($tracePath -in $findingPaths) {
                'Result: Listed in Findings. See the current-instance and latest-log evidence on the finding.'
            } elseif ($tracePath -in $reviewPaths) {
                'Result: Matched generic review signals only.'
            } elseif ($traceStage -like 'Archive opened*') {
                'Result: No finding from the checks that completed.'
            }
        }
        ''
    })
    $suspectedCheatByPath = @{}
    foreach ($path in $findingPaths) {
        if ($path -match '\.(?:jar|zip)(?:\.disabled)?$' -or $inventoryByFile.ContainsKey($path) -or $files[$path].UnexpectedExtension) {
            $suspectedCheatByPath[$path] = @(Format-SuspectedCheat @($suspects[$path]) @($evidenceByFile[$path] | Sort-Object))
        }
    }
    $findingEvidenceLabels = @{}
    $findingHeadlines = @{}
    $htmlFindings = [Collections.Generic.List[object]]::new()
    $htmlFindingsById = @{}
    $observedFlaggedArchives = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $unresolvedIds = @{}
    $currentModLinksByPath = @{}
    $ticketExcerpt = @(
        'Ticket excerpt'
        '--------------'
        foreach ($block in $findingBlocks) {
            $file = $block.Paths[0]
            $recycled = $recycledFindings[$file]
            $displayPath = if ($recycled) { $recycled.Path } else { $file }
            $name = [IO.Path]::GetFileName($displayPath) -replace '[\x00-\x1f|]', ' '
            $loadedCandidates = @(foreach ($path in $block.Paths) {
                if ($path -like '*.disabled') { continue }
                $modInfo = $inventoryByFile[$path]
                if ($modInfo -or $path -match '\.(?:jar|zip)$') {
                    $currentModLinksByPath[$path] = @(Get-CurrentInstanceEvidence $path $modInfo -ModEvidenceOnly -UnresolvedIds $unresolvedIds)
                }
                if ($recordedGameLoads[$path]) { $recordedGameLoads[$path] }
                foreach ($gamePid in $liveInstances.Keys) {
                    $game = $liveInstances[$gamePid]
                    if ($game.Invalid) { continue }
                    if ($liveModules.ContainsKey($path) -and $liveModules[$path].ContainsKey($gamePid)) {
                        [pscustomobject]@{ At=$liveModules[$path][$gamePid]; Pid=$gamePid; Source='live DLL list'; Live=$true }
                    }
                    $class = Get-LinkedJvmClassLoad $path $modInfo $gamePid
                    if ($class) {
                        [void]$observedFlaggedArchives.Add($path)
                        [pscustomobject]@{ At=$class.At; Pid=$gamePid; Source='JVM class-load log'; Live=$true }
                    }
                }
            })
            $liveLoad = $loadedCandidates | Where-Object { $_.Live } | Sort-Object At -Descending | Select-Object -First 1
            $pastLoad = $loadedCandidates | Where-Object { -not $_.Live } | Sort-Object At -Descending | Select-Object -First 1
            $overlap = $sessionRows | Where-Object { $_.To -and $_.Tool.Path -in $block.Paths } | Sort-Object To -Descending | Select-Object -First 1
            $ran = $history | Where-Object { $_.Path -in $block.Paths -and $_.Action -like 'Recorded process start*' } | Sort-Object At -Descending | Select-Object -First 1
            $pcaLaunch = $history | Where-Object { $_.Path -in $block.Paths -and $_.Source -eq 'Windows PCA' } | Sort-Object At -Descending | Select-Object -First 1
            $label = if ($liveLoad) { "Loaded in Minecraft | PID $($liveLoad.Pid) | $(Format-LocalTimestamp $liveLoad.At) | $($liveLoad.Source)" }
                elseif ($pastLoad) { "Historical Minecraft DLL load | PID $($pastLoad.Pid) | $(Format-LocalTimestamp $pastLoad.At) | $($pastLoad.Source)" }
                elseif ($overlap) { "$(Format-Overlap $overlap) | $($overlap.Tool.Identity) | $($overlap.Tool.Source) + $($overlap.Game.Source)" }
                elseif ($ran) {
                    $basis = if ($ran.Action -like '*Exact historical hash*') { 'recorded SHA-256 match' } else { 'recorded executable path' }
                    "Ran on this PC | $(Format-LocalTimestamp $ran.At) | $($ran.Source) ($basis)"
                }
                elseif ($pcaLaunch) { "PCA recorded launch at this path | $(Format-LocalTimestamp $pcaLaunch.At) | Windows PCA (path only)" }
                elseif (@($block.Paths | Where-Object { $suspects[$_] -match '\((?:exact hash|class fingerprint|selected class match|embedded class fingerprint)\)$' }).Count) { 'Found on disk | catalog file or class comparison' }
                else { 'Needs review' }
            $reasons = @($block.Paths | ForEach-Object { $suspects[$_] } | Sort-Object -Unique)
            $metadataEvidence = if ('AutoTotem indicator' -in $reasons) {
                foreach ($path in $block.Paths) { $evidenceByFile[$path] | Where-Object { $_ -like 'Automatic totem equip | *' } }
            }
            $headline = Get-FindingHeadline $reasons $metadataEvidence
            if ($label -eq 'Needs review' -and $headline -like 'Auto Totem*') { $label = 'Found on disk' }
            if ($recycled -and $label -like 'Found on disk*') { $label = $label -replace '^Found on disk','In Recycle Bin' }
            $exactMatch = [bool]@($reasons -match '\(exact hash\)$').Count
            $basis = if ($exactMatch) { 'Full file SHA-256 matches a catalog entry.' }
                elseif ($reasons -match '\((?:class fingerprint|selected class match|embedded class fingerprint)\)$') { 'Compiled class evidence matches a catalog entry. The rest of the archive can differ.' }
                elseif ($reasons -match '^(?:Bytecode behavior:|Rebuilt client behavior match|Declared Mixin hook with gameplay code$)') { 'Static code supports the flagged behavior. Activation remains unverified.' }
                elseif ($reasons -match '\(mod ID\)$') { 'Mod metadata declares a cataloged ID. The ID can be reused by a different file.' }
                else { 'Local indicators require review. See why the file was flagged.' }
            $links = @(foreach ($path in $block.Paths) { $currentModLinksByPath[$path] })
            $context = if ($liveLoad) { "Current Minecraft load recorded by $($liveLoad.Source)." }
                elseif ($pastLoad) { "Past Minecraft DLL load recorded by $($pastLoad.Source)." }
                elseif ($overlap) { 'Process times overlapped Minecraft. Feature activity remains unverified.' }
                elseif ($ran -or $pcaLaunch) { 'Windows recorded launch activity. A connection to Minecraft remains unverified.' }
                elseif ($links -like 'Loader discovered this archive*') { 'The current loader named this archive. Class execution remains unverified.' }
                elseif ($links -like '* listed mod ID *') { 'The current log lists a mod ID. The exact archive load remains unverified.' }
                elseif ($file -like '*.disabled' -and -not @($block.Paths -notlike '*.disabled').Count) { 'The file is disabled on disk. Earlier activity may still appear in launch records.' }
                else { 'No load or execution evidence was linked in this scan.' }
            $evidenceSummary = @(
                "Evidence basis: $basis"
                "Runtime context: $context"
                if ($block.Paths.Count -gt 1 -and ($loadedCandidates.Count -or $overlap -or $ran -or $pcaLaunch -or $links.Count)) {
                    'Grouped copies: Check each path below to see which copy the runtime evidence refers to.'
                }
                'Match use: Unverified by this file finding.'
            )
            $findingHeadlines[$block.Id] = $headline
            $findingEvidenceLabels[$block.Id] = if ($headline) { "$label | $headline" } else { $label }
            $ticketModuleEvidence = if ($reasons -contains 'Related module labels') {
                Get-TicketModuleLabelEvidence @($block.Paths | ForEach-Object { $evidenceByFile[$_] })
            }
            $disabled = if ($file -like '*.disabled') { ' (disabled on disk)' } else { '' }
            $htmlFinding = [pscustomobject]@{
                Id = $block.Id
                Paths = $block.Paths
                Name = $name
                Headline = $headline
                ExactMatch = $exactMatch
                Disabled = [bool]$disabled
                Current = if ($liveLoad) { "Loaded in current instance ($($liveLoad.Source))" } else { '' }
                EvidenceSummary = $evidenceSummary
                TicketModuleEvidence = $ticketModuleEvidence
                LoadedArchives = [Collections.Generic.List[object]]::new()
                Details = @()
            }
            $htmlFindings.Add($htmlFinding)
            $htmlFindingsById[$block.Id] = $htmlFinding
            if ($findingEvidenceLabels.Count -le 12) {
                "$($block.Id) | $name$disabled | $($findingEvidenceLabels[$block.Id])"
                if ($ticketModuleEvidence) { "  $ticketModuleEvidence" }
                "  $($evidenceSummary[0]) $($evidenceSummary[1])"
                if ($bundleIssuesByFile[$file]) { "  Inspection limit: $($bundleIssuesByFile[$file][0])" }
            }
        }
        if ($findingBlocks.Count -gt 12) { "Additional findings in details: $($findingBlocks.Count - 12)" }
        if (-not $findingBlocks.Count) { 'No file findings in the inspected sources.' }
        if ($sessionRows.Count) {
            'Process evidence in the test window:'
            foreach ($row in ($sessionRows | Select-Object -First 5)) {
                $name = [IO.Path]::GetFileName($row.Tool.Path) -replace '[\x00-\x1f|]', ' '
                "$name | $(Format-Overlap $row) | $($row.Tool.Identity) | $($row.Tool.Source) + $($row.Game.Source)"
            }
        }
        if (-not $windowsHost) { 'Coverage | Local Minecraft files and retained logs' }
        else { "Coverage | Live modules: $liveStatus | Sysmon: $sysmonStatus | Flight Recorder: $jfrStatus" }
    )
    $currentModSummary = @(
        'Suspicious mods in current instance'
        '-----------------------------------'
        $folderOnly = [Collections.Generic.List[string]]::new()
        $currentMods = @(foreach ($block in $findingBlocks) {
            foreach ($path in $block.Paths) {
                if ($path -like '*.disabled' -or (-not $inventoryByFile.ContainsKey($path) -and $path -notmatch '\.(?:jar|zip)$')) { continue }
                $links = $currentModLinksByPath[$path]
                if ($links.Count) {
                    $htmlFinding = $htmlFindingsById[$block.Id]
                    if ($links -like 'JVM loaded class*') {
                        $htmlFinding.Current = 'Loaded in current instance (class-load record)'
                        $htmlFinding.LoadedArchives.Add([pscustomobject]@{
                            Path = $path
                            Records = @($links -match '^JVM (?:loaded class |class-load log: )')
                        })
                    }
                    elseif (-not $htmlFinding.Current) {
                        $htmlFinding.Current = if ($links -like 'Loader discovered this archive*') { 'Archive named by loader this session' }
                            elseif ($links -like 'Loader listed*') { 'Mod ID listed by loader this session' }
                            elseif ($links -like 'Resource manager listed*') { 'Mod ID listed by resource manager this session' }
                            else { 'Current session evidence available' }
                    }
                    $currentName = [IO.Path]::GetFileName($path) -replace '[\x00-\x1f|]', ' '
                    "$($block.Id) | $currentName | $($findingHeadlines[$block.Id])"
                    if ($links -like 'JVM loaded class*') { "  Loaded archive path: $($path -replace '[\p{C}]',' ')" }
                    foreach ($line in $suspectedCheatByPath[$path]) { "  $line" }
                    foreach ($link in $links) { "  $link" }
                } else {
                    $mod = $inventoryByFile[$path]
                    if (-not $mod -or -not $mod.Root) { continue }
                    $separator = [IO.Path]::DirectorySeparatorChar
                    $comparison = if ($windowsHost) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
                    $modsPath = [IO.Path]::Combine($mod.Root, 'mods').TrimEnd($separator) + $separator
                    if (-not $path.StartsWith($modsPath, $comparison)) { continue }
                    $folderPids = @($liveInstances.Keys | Where-Object {
                        $game = $liveInstances[$_]
                        -not $game.Invalid -and $game.Root -and $game.Root.TrimEnd($separator).Equals($mod.Root.TrimEnd($separator), $comparison)
                    } | Sort-Object)
                    if ($folderPids.Count) {
                        $currentName = [IO.Path]::GetFileName($path) -replace '[\x00-\x1f|]', ' '
                        $folderOnly.Add("$($block.Id) | $currentName | $($findingHeadlines[$block.Id]) | PID $($folderPids -join ', ')")
                        foreach ($line in $suspectedCheatByPath[$path]) { $folderOnly.Add("  $line") }
                    }
                }
            }
        })
        if ($currentMods.Count -or $unresolvedIds.Count) {
            $currentMods
            $unresolvedIds.Values | Sort-Object -Unique
        }
        elseif (-not ($windowsHost -or $IsLinux)) { 'Live process inspection is unavailable on this platform.' }
        elseif (-not @($liveInstances.Values | Where-Object { -not $_.Invalid }).Count) {
            'No live Minecraft Java process identified.'
        } else {
            'No flagged archive tied to the running game by the available loader or JVM records.'
        }
        if ($folderOnly.Count) {
            ''
            'In the running instance mod folder (load unverified)'
            $folderOnly
        }
        ''
    )
    $bamFileChecks = @{}
    if ($windowsHost -and $bamHistory.Count) {
        $bamBudget = 64MB
        $bamPaths = @(foreach ($path in ($bamHistory | Sort-Object At -Descending | ForEach-Object Path | Select-Object -Unique -First 20)) {
            try {
                $file = Get-Item -LiteralPath $path -Force -ErrorAction Stop
                if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                    $file.Length -gt 24MB -or $file.Length -gt $bamBudget) { continue }
                $bamBudget -= $file.Length
                $path
            } catch {}
        })
        foreach ($check in (& $verifyModules ([string[]]$bamPaths))) { $bamFileChecks[$check.Path] = $check }
    }
    $modReport = @(
        if ($Combined) {
            'Mods and tools'
            '=============='
        } else {
            $title
            '=================='
            "Scan date: $scanDate"
            $buildDescription
        }
        "Catalog SHA-256: $catalogFingerprint"
        if ($verificationPaths.Count) {
            foreach ($provider in 'Modrinth','Megabase') {
                $states = @(if ($provider -eq 'Modrinth') { $modrinthEvidence.Values } else { $megabaseEvidence.Values })
                $matched = @($states -match '^(?:Exact release match|SHA-1 database match)').Count
                $missed = @($states -match '^No (?:published release|database match)').Count
                $skipped = @($states -match '^Skipped').Count
                $unavailable = @($states).Count - $matched - $missed - $skipped
                "${provider} coverage: $matched matched | $missed no match | $unavailable unavailable | $skipped skipped"
            }
        }
        foreach ($instancePid in ($liveInstances.Keys | Sort-Object)) {
            $game = $liveInstances[$instancePid]
            $version = if ($game.Version) { $game.Version } else { 'unknown' }
            $javaVersion = if ($game.Runtime) { $game.Runtime } else { 'unknown' }
            $start = if ($game.Start) { Format-LocalTimestamp $game.Start } else { 'unknown' }
            "Java session | PID $instancePid | $($game.Launcher) | game $version | Java $javaVersion | started $start"
            if ($game.Root) { "  Instance: $($game.Root)" }
        }
        "Coverage: Live modules - $liveStatus | BAM - $bamStatus | Sysmon - $sysmonStatus | Bundled archives skipped - $($archiveLimits.Count)"
        if ($incompleteDeclaredBundles.Count) { "Loader-declared bundles incomplete in $($incompleteDeclaredBundles.Count) archives." }
        if ($bundleIssuesByFile.Count) {
            "Archive inspection incomplete for $($bundleIssuesByFile.Count) files. See Coverage."
        }
        ''
        if ($javaAssetFindingCount) { "Java script or resource pack findings: $javaAssetFindingCount. See Java scripts and resource packs." }
        "Findings that need review ($($findingBlocks.Count))"
        '-----------------------------'
        if (-not $findingPaths.Count) { 'No catalog matches or specific behavior indicators in inspected files.' }
        foreach ($block in $findingBlocks) {
            $file = $block.Paths[0]
            "$($block.Id) | $($htmlFindingsById[$block.Id].Name)"
            $findingLines = @(
            foreach ($line in $suspectedCheatByPath[$file]) { "  $line" }
            "  Result: $($findingEvidenceLabels[$block.Id])"
            foreach ($line in $htmlFindingsById[$block.Id].EvidenceSummary) { "  $line" }
            $mod = $inventoryByFile[$file]
            "  Current instance: $(Get-CurrentInstanceStatus $file $mod)"
            foreach ($copy in ($block.Paths | Select-Object -Skip 1)) {
                "  Identical copy: $copy"
                foreach ($note in (Format-FindingPathHistory $copy)) { "    $note" }
                if ($recycledFindings[$copy]) {
                    $recycledCopy = $recycledFindings[$copy]
                    "    Recycle Bin: Original path $($recycledCopy.Path) | Moved $(Format-LocalTimestamp $recycledCopy.At) | Recycle Bin `$I metadata"
                }
                foreach ($running in $runningTools[$copy]) { "    Running executable: $running" }
                foreach ($view in $multiReleaseByPath[$copy]) { "    $view" }
                "    Latest log: $(Get-LatestModLogStatus $inventoryByFile[$copy])"
                "    Current instance: $(Get-CurrentInstanceStatus $copy $inventoryByFile[$copy])"
                foreach ($reason in ($suspects[$copy] | Where-Object { -not $suspects[$file].Contains($_) } | Sort-Object)) { "    Additional finding: $reason" }
                foreach ($origin in (Get-ArchiveOriginSummary $copy $inventoryByFile[$copy])) { "    $origin" }
                if ($downloadProvenance[$copy]) { "    $($downloadProvenance[$copy])" }
                foreach ($record in $historyByPath[$copy]) {
                    "    History: $(Format-History $record)"
                }
            }
            "  Path: $file"
            foreach ($note in (Format-FindingPathHistory $file)) { "  $note" }
            if ($recycledFindings[$file]) {
                $recycled = $recycledFindings[$file]
                "  Recycle Bin: Original path $($recycled.Path) | Moved $(Format-LocalTimestamp $recycled.At) | Recycle Bin `$I metadata"
            }
            "  File timestamps: $(Get-FileTimes $file)"
            foreach ($running in $runningTools[$file]) { "  Running executable: $running" }
            if ($javaArchivePaths.ContainsKey($file)) { "  Live Java reference: $($javaArchivePaths[$file].Role)" }
            if ($archiveFingerprints.ContainsKey($file)) { "  Scan SHA-256: $($archiveFingerprints[$file])" }
            if ($modrinthEvidence.ContainsKey($file)) { "  Modrinth: $($modrinthEvidence[$file])" }
            if ($megabaseEvidence.ContainsKey($file)) { "  Megabase: $($megabaseEvidence[$file])" }
            if ($curseForgeEvidence.ContainsKey($file)) { "  CurseForge: $($curseForgeEvidence[$file])" }
            if ($archiveCodeContexts.ContainsKey($file)) { "  Archive build: $($archiveCodeContexts[$file])" }
            foreach ($view in $multiReleaseByPath[$file]) { "  $view" }
            if ($changedSourceFiles.Contains($file)) { '  Source review: Withheld because the scanned file could no longer be verified.' }
            $latest = if ($mod) {
                $mod.Ids | ForEach-Object { $loaderRecords["$($mod.Root)|$_"] } | Where-Object { $_ } |
                    Sort-Object SeenAt -Descending | Select-Object -First 1
            }
            if ($latest) {
                $launchLabel = if ($file -like '*.disabled') { 'Last listing for this mod ID' } else { 'Last launch seen' }
                "  ${launchLabel}: $(Format-LocalTimestamp $latest.SeenAt) ($($latest.DateSource))"
                "  $($latest.Kind) listed ID $($latest.Id): $($latest.Source)"
            } else { '  Last launch seen: No matching record.' }
            "  Latest log: $(Get-LatestModLogStatus $mod)"
            if ($file -like '*.exe' -and $sysmonStatus -ne 'Checked') { "  Process history coverage: $sysmonStatus" }
            foreach ($origin in (Get-ArchiveOriginSummary $file $mod)) { "  $origin" }
            if ($downloadProvenance[$file]) { "  $($downloadProvenance[$file])" }
            foreach ($record in $historyByPath[$file]) {
                "  History: $(Format-History $record)"
            }
            $reasons = @($suspects[$file] | Sort-Object)
            $allEvidence = @($evidenceByFile[$file] | Sort-Object)
            $visibleEvidence = $allEvidence
            if (-not $ShowGenericReviewDetails) {
                $strongReasons = @($reasons -notmatch $genericReasonPattern)
                if ($strongReasons.Count) { $reasons = $strongReasons }
                $visibleEvidence = @($allEvidence -notmatch $genericEvidencePattern)
                if (-not $visibleEvidence.Count) { $visibleEvidence = @($allEvidence | Select-Object -First 1) }
            }
            if ('AutoTotem indicator' -in $reasons) { $reasons = @($reasons | Where-Object { $_ -ne 'Inventory interaction' }) }
            '  Flagged for:'
            foreach ($reason in $reasons) {
                "    - $reason"
                "      $(Get-FlagExplanation $reason)"
                if ($reason -eq 'AutoTotem indicator') {
                    foreach ($hit in ($evidenceByFile[$file] | Where-Object { $_ -like 'Totem reference and inventory action*' } | Sort-Object)) {
                        "      Class: $($hit -replace '^.+? \| ', '')"
                    }
                    if ($evidenceByFile[$file] -contains 'Automatic totem equip | Declared mod behavior') { '      Mod metadata also declares automatic equipping.' }
                }
            }
            if (-not $DetailedReport) {
                foreach ($evidence in ($visibleEvidence | Where-Object { $_ -match ' \| Bundled ' })) {
                    "  Bundled source: $($evidence -replace '^.+? \| Bundled ', '')"
                }
            }
            if ($DetailedReport) {
                '  Evidence:'
                foreach ($evidence in $visibleEvidence) { "    - $evidence" }
                $bundleIssues = $bundleIssuesByFile[$file]
                if ($bundleIssues) {
                    foreach ($issue in ($bundleIssues | Select-Object -First 5)) { "    - $issue" }
                    if ($bundleIssues.Count -gt 5) { "    - $($bundleIssues.Count - 5) additional archive inspection notes. Use -ShowCoverageDetails for all entries." }
                }
            }
            if ($behaviorByFile.ContainsKey($file)) {
                '  Behavior seen in reconstructed source:'
                foreach ($note in ($behaviorByFile[$file] | Sort-Object)) { "    - $note" }
            }
            )
            $htmlFindingsById[$block.Id].Details = $findingLines
            $findingLines
            ''
        }
        if ($reviewGroups.Count -and -not $ShowGenericReviewDetails) {
            "Generic review signals ($($reviewGroups.Count) groups, $($reviewPaths.Count) paths)"
            '----------------------'
            'These signals can occur in ordinary mods. Counts are by file path.'
            $signalCounts = @{}
            foreach ($path in $reviewPaths) {
                foreach ($signal in $suspects[$path]) {
                    $name = $signal -replace '^Module names \(.+\)$','Module names'
                    if ($name -eq 'Declared Mixin hook with gameplay code') { $name = 'Declared Mixin hooks' }
                    $signalCounts[$name] = 1 + [int]$signalCounts[$name]
                }
            }
            foreach ($signal in ($signalCounts.GetEnumerator() | Sort-Object -Property @{ Expression='Value'; Descending=$true },Key)) {
                "  $($signal.Value) | $($signal.Key)"
            }
            $fileLeads = @($reviewPaths | Where-Object { 'Possible client filename' -in $suspects[$_] } |
                Sort-Object -Property @{Expression={ if ($runningTools.ContainsKey($_)) { 0 } else { 1 } }}, @{Expression={ [IO.Path]::GetFileName($_) }}, @{Expression={ $_ }})
            foreach ($path in ($fileLeads | Select-Object -First 6)) {
                $running = if ($runningTools.ContainsKey($path)) { ' | Running at scan time' } else { '' }
                "  Filename lead: $path$running"
            }
            if ($fileLeads.Count -gt 6) { "  $($fileLeads.Count - 6) more filename leads." }
            'Use -ShowGenericReviewDetails in PowerShell to include per-file evidence for these signals.'
            ''
        } elseif ($reviewGroups.Count) {
            "Generic review signals ($($reviewGroups.Count) groups, $($reviewPaths.Count) paths)"
            '----------------------'
            'These signals can occur in ordinary mods. They indicate code or file patterns to review.'
            foreach ($group in $reviewGroups) {
                $paths = @($group.Group | Sort-Object)
                $firstPath = $paths[0]
                "  $([IO.Path]::GetFileName($firstPath)) | $($paths.Count) path(s)"
                $reasons = @($paths | ForEach-Object { $suspects[$_] } | Sort-Object -Unique)
                "    Signals: $($reasons -join ', ')"
                if ($archiveFingerprints.ContainsKey($firstPath)) { "    Scan SHA-256: $($archiveFingerprints[$firstPath])" }
                if ($DetailedReport) {
                    foreach ($evidence in ($paths | ForEach-Object { $evidenceByFile[$_] } | Sort-Object -Unique)) { "    Evidence: $evidence" }
                }
                foreach ($path in $paths) {
                    "    Path: $path"
                    "      File timestamps: $(Get-FileTimes $path)"
                    foreach ($running in $runningTools[$path]) { "      Running executable: $running" }
                    if ($javaArchivePaths.ContainsKey($path)) { "      Live Java reference: $($javaArchivePaths[$path].Role)" }
                    if ($changedSourceFiles.Contains($path)) { '      Source review: Withheld because the scanned file could no longer be verified.' }
                    if ($incompleteDeclaredBundles.Contains($path)) { '      Loader-declared bundle coverage incomplete.' }
                    $mod = $inventoryByFile[$path]
                    "      Current instance: $(Get-CurrentInstanceStatus $path $mod)"
                    if ($mod -and $mod.Ids.Count) {
                        $latest = $mod.Ids | ForEach-Object { $loaderRecords["$($mod.Root)|$_"] } | Where-Object { $_ } |
                            Sort-Object SeenAt -Descending | Select-Object -First 1
                        if ($latest) {
                            $launchLabel = if ($path -like '*.disabled') { 'Last listing for this mod ID' } else { 'Last launch seen' }
                            "      ${launchLabel}: $(Format-LocalTimestamp $latest.SeenAt) ($($latest.DateSource)) | $($latest.Source)"
                        }
                        "      Latest log: $(Get-LatestModLogStatus $mod)"
                    }
                    foreach ($origin in (Get-ArchiveOriginSummary $path $mod)) { "      $origin" }
                    foreach ($record in $historyByPath[$path]) {
                        "      History: $(Format-History $record)"
                    }
                }
            }
            ''
        }
        if ($loaded.Count) {
            'Launch evidence'
            '---------------'
            $loaded.ToArray()
            ''
        }
        if ($modConfigEvidence.Count) {
            'Saved mod configuration'
            '-----------------------'
            $modConfigEvidence.ToArray()
            if ($modConfigLimit) { 'Saved configuration report reached its 40-file limit.' }
            'Saved settings leave current runtime use unverified.'
            ''
        }
        if ($weaponConfigEvidence.Count) {
            'Weapon mod configuration evidence'
            '---------------------------------'
            $weaponConfigEvidence | Sort-Object -Unique
            'Configuration files can remain after a mod is removed.'
            ''
        }
        if ($archiveNames.Count) {
            'Archives with unexpected extensions'
            '-----------------------------------'
            foreach ($path in $archiveNames) { "ZIP archive with an unexpected extension | $path | $(Get-FileTimes $path)" }
            ''
        }
        if ($referencePackEvidence.Count) {
            'Reference modpack comparison'
            '----------------------------'
            $referencePackEvidence.ToArray()
            ''
        }
        $crashes = @(Get-MinecraftCrashEvidence $roots $since)
        if ($crashes.Count) {
            'Minecraft crash reports'
            '-----------------------'
            $crashes
            ''
        }
        'Native file review'
        '------------------'
        "PE files inspected: $($nativeCounts.Checked) | Skipped: $($nativeCounts.Skipped) | Unreadable or unsupported: $($nativeCounts.Failed) | Partial: $($nativeCounts.Partial)"
        "Native file bytes read: $($nativeCounts.Bytes)"
        foreach ($path in $nativeFindings.Keys) {
            Format-NativeStringReview $path $nativeFindings[$path]
            Format-NativeExecutionEvidence $path $nativeFindings[$path]
        }
        "External executable candidates | PE files inspected: $($exeCounts.Checked) | Skipped: $($exeCounts.Skipped) | Unreadable or unsupported: $($exeCounts.Failed) | Partial: $($exeCounts.Partial) | Section samples: $($exeCounts.Sampled) | Bytes read: $($exeCounts.Bytes)"
        if ($exeCounts.Limited) { "Executable candidates skipped by limits: $($exeCounts.Limited) | Path cap $exePathLimit | PE cap $exeImageLimit | Byte cap $exeByteLimit" }
        foreach ($path in $exeFindings.Keys) {
            Format-NativeStringReview $path $exeFindings[$path]
            Format-NativeExecutionEvidence $path $exeFindings[$path]
            $source = $nativeExecutableSources[$path]
            if ($source) {
                "  Runtime lead: Same path in Sysmon event $($source.Id) | Record $($source.RecordId) | Minecraft PID $($source.Pid) | $(Format-LocalTimestamp $source.At)"
            }
            if ($watchExePaths.Contains($path)) { '  Runtime lead: An application window for this path was observed during live watch.' }
            if ($source -or $watchExePaths.Contains($path)) {
                '  Runtime leads match the executable path. The file review describes the bytes read from disk.'
            }
        }
        if (-not ($nativeFindings.Count -or $exeFindings.Count)) { 'No matching indicators in the inspected PE files.' }
        if ($NativeFlossTool) {
            "Deep string recovery: $($nativeDeep.Count) files (limit 2)"
            foreach ($path in $nativeDeep.Keys) {
                "  $path"
                foreach ($line in $nativeDeep[$path]) { "    $line" }
            }
        }
        ''
        if ($windowsHost) {
            'Minecraft native runtime evidence'
            '---------------------------------'
            $nativeRuntimeReview
            ''
        }
        'Process overlap in the test window'
        '----------------------------------'
        foreach ($row in $sessionRows) {
            "$(Format-Overlap $row) | $($row.Tool.Path) | $($row.Tool.Identity)"
            "  Tool PID $($row.Tool.Pid) | started $(Format-LocalTimestamp $row.Tool.Start) | $(Format-SessionEnd $row.Tool) | $($row.Tool.Source)"
            "  Minecraft PID $($row.Game.Pid) | started $(Format-LocalTimestamp $row.Game.Start) | $(Format-SessionEnd $row.Game) | $($row.Game.Source)"
        }
        if (-not $sessionRows.Count) { 'No candidate process pairs in the available sources.' }
        if ($sessionPairsOmitted -or $gameIntervals.Count -gt 32 -or $toolIntervals.Count -gt 160) { 'Process overlap inspection reached a report limit.' }
        ''
        if ($windowsHost) {
        'Windows history'
        if ($elevationStatus) { "Windows elevation: $elevationStatus" }
        '---------------'
        $scanPrivileges
        "Lookback: $HistoryHours hours | Test window: last $TestWindowMinutes minutes"
        if ($recentShortcutEvidence.Count) {
            $recentShortcutEvidence.ToArray()
            'Shortcut timestamps describe the saved link. Target launch is unverified.'
        }
        "Windows BAM: $bamStatus"
        foreach ($line in ($serviceHistory -match '^(?:bam|SysMain) \| ')) { "  $line" }
        "Windows Prefetch: $prefetchStatus"
        "Prefetch policy: $prefetchPolicy"
        if ($prefetchFileChanges.Count) {
            foreach ($record in $prefetchFileChanges) { "Prefetch file history | $(Format-History $record) | $($record.Path)" }
            if ($prefetchFileChanges.Action -like 'Security descriptor changed*') {
                'A security change is Windows file history. The journal does not identify the actor or show the old and new permissions.'
            }
        } elseif ($prefetchJournalParentRead) {
            'Prefetch file history: No matching changes in the sampled journal.'
        } else {
            'Prefetch file history: The journal or the Prefetch directory could not be resolved in this scan.'
        }
        "Windows PCA: $pcaStatus"
        "SRUM: $($srum.Status)"
        if ($srum.Rows.Count) {
            'SRUM timestamps describe recorded application activity. Execution time and the file bytes at that path remain unverified.'
            foreach ($row in ($srum.Rows.Values | Sort-Object Last -Descending | Select-Object -First 20)) {
                "SRUM activity | $($row.Path) | First $(Format-LocalTimestamp $row.First) | Last $(Format-LocalTimestamp $row.Last) | $($row.Count) records"
            }
            if ($srum.Rows.Count -gt 20) { "Additional SRUM paths: $($srum.Rows.Count - 20)" }
        }
        "UserAssist: $userAssistStatus"
        $userAssistEvidence.ToArray()
        "Amcache: $amcacheStatus"
        foreach ($entry in ($inventoryEvidence.Values | Sort-Object @{Expression='At';Descending=$true},Path | Select-Object -First 20)) {
            $stamp = if ($entry.At) { Format-LocalTimestamp $entry.At } else { 'Timestamp unavailable' }
            $identity = if ($entry.Conflict) { 'Conflicting catalog identities at this path' } else { "$($entry.Name) | SHA-1 $($entry.Sha1)" }
            "Amcache inventory match | $($entry.Path) | $identity | Inventory record time $stamp | $($entry.Source)"
            $record = $history | Where-Object { $_.Source -eq 'Windows PCA' -and $_.Path -eq $entry.Path } | Select-Object -First 1
            if ($record) { "  Windows PCA launch at the same path | $(Format-LocalTimestamp $record.At) | File identity at launch unverified" }
        }
        if ($inventoryEvidence.Count -gt 20) { "Additional Amcache catalog paths: $($inventoryEvidence.Count - 20)" }
        "Removable history: $removableStatus"
        Get-StorageRemovalHistory $testWindow $findingUsbDevices
        foreach ($entry in ($removableHistory | Sort-Object At -Descending | Select-Object -First 15)) {
            "Removable volume path match | $($entry.Action) | $(Format-LocalTimestamp $entry.At) | $($entry.Path) -> $($entry.Current) | Volume serial $($entry.Serial) | $($entry.Source)"
        }
        if ($removableHistory.Count -gt 15) { "Additional removable history records retained: $($removableHistory.Count - 15)" }
        if ($prefetchJavaStats.Rows) {
            "Java Prefetch file references | $($prefetchJavaStats.Rows) Java records with file lists"
            if ($prefetchJarLeads.Count) {
                'Paths are filename leads. The saved Java run time does not date an individual file reference.'
                $prefetchJarLeads.ToArray()
                if ($prefetchJarLeads.Count -ge 32) { 'Java Prefetch reference display reached the 32-row limit.' }
            } else { 'No matching catalog filenames or unavailable or flagged instance JAR paths in those records.' }
        }
        if ($FullScan) {
            if ($usnStatus.Count) { "NTFS USN Journal: $($usnStatus -join ' | ')" }
            else { 'NTFS USN Journal: No eligible local volumes' }
            $journalRanges.ToArray()
        }

        if ($sysmonStatus -eq 'Event log missing') {
            'Sysmon history unavailable. Windows has no Microsoft-Windows-Sysmon/Operational event channel.'
        }
        "Sysmon process access and remote threads: $sysmonAccessStatus"
        Get-BamDeletionEvidence $since $userSid $driveMap
        'BAM shows the last retained timestamp per matching executable path. A deletion audit is registry activity and gives no launch time.'
        foreach ($record in ($bamHistory | Sort-Object At -Descending | Select-Object -First 150)) {
            "$(Format-History $record) | $($record.Path)"
            $current = $bamFileChecks[$record.Path]
            if ($current.Hash) {
                $publisher = if ($current.Signer) { " | Signer: $($current.Signer)" } else { '' }
                "  Current file SHA-256: $($current.Hash) | Signature: $($current.Signature)$publisher"
            } elseif ($current) { '  Current file identity unavailable.' }
        }
        if ($bamFileChecks.Count) { 'Current hashes and signatures describe the files read during this scan.' }
        if (-not $bamHistory.Count -and $bamStatus -eq 'Read successfully') { 'No matching BAM timestamps in the lookback window.' }
        if ($bamHistory.Count -gt 150) { "Showing 150 of $($bamHistory.Count) matching BAM records." }
        $otherHistory = @($history | Where-Object { $_.Source -ne 'Windows BAM' -and $_ -notin $deletionHistory -and -not $suspects.ContainsKey($_.Path) -and -not ($_.PreviousPath -and $suspects.ContainsKey($_.PreviousPath)) })
        foreach ($record in $otherHistory) {
            $presence = if (Test-Path -LiteralPath $record.Path -PathType Leaf) { '' } else { ' | File currently missing or inaccessible' }
            "$(Format-History $record) | $($record.Path)$presence"
        }
        if (-not $history.Count) {
            if ($sysmonStatus -in 'Event log missing','Could not be read' -and
                $bamStatus -ne 'Read successfully' -and $prefetchStatus -notlike 'Parsed*') {
                'Execution history unavailable from Sysmon, BAM, and Prefetch.'
            } else { 'No relevant events found in the available sources.' }
        }
        ''
        $serviceHistory
        ''
        Get-SystemIncidentHistory $since
        ''
        'Scheduled tasks'
        '---------------'
        Get-FindingTaskHistory $since ([string[]](@($findingPaths) + @($macroPaths)))
        ''
        'Deleted files and Recycle Bin'
        '-----------------------------'
        foreach ($record in ($deletionHistory | Sort-Object At -Descending | Select-Object -First 150)) {
            "$(Format-History $record) | $($record.Path)"
        }
        if (-not $deletionHistory.Count) { 'No matching file deletions or moves to the Recycle Bin in the available records.' }
        if ($deletionHistory.Count -gt 150) { "Showing 150 of $($deletionHistory.Count) matching deletion records." }
        'Current Recycle Bin state (this Windows user):'
        $binStates.ToArray()
        if ($binRemovals.Count) {
            $removalGroups = @($binRemovals | Sort-Object At -Descending | Group-Object { "$($_.Drive)|$(Format-LocalTimestamp $_.At)" })
            foreach ($group in ($removalGroups | Select-Object -First 30)) {
                $sample = $group.Group[0]
                $entries = @($group.Group.Target | Sort-Object -Unique).Count
                $eventIds = ($group.Group.Id | Sort-Object -Unique) -join ', '
                "$(Format-LocalTimestamp $sample.At) | $($sample.Drive) | $entries Recycle Bin entries removed | Sysmon event $eventIds"
            }
            if ($removalGroups.Count -gt 30) { "Showing 30 of $($removalGroups.Count) Recycle Bin removal timestamps." }
            'Clear status: Entry removal recorded. The records cannot establish whether the entire bin was emptied.'
        } else { 'Clear status: Unknown. No Recycle Bin entry removal events were found in the available history.' }
        'The folder modified time records directory activity.'
        if ($streamEvidence.Count) {
            ''
            'Alternate file streams'
            '----------------------'
            $streamEvidence.ToArray()
        }
        ''
        } else {
            'Platform coverage'
            '-----------------'
            'Windows process and execution artifacts are unavailable on this platform.'
            ''
        }
        if ($javaAssetEvidence.Count) {
            'Java scripts and resource packs'
            '-------------------------------'
            $javaAssetEvidence.ToArray()
            foreach ($record in $latestPackReloads) {
                $pids = @(foreach ($pidKey in $liveInstances.Keys) {
                    $session = $liveInstances[$pidKey]
                    if (-not $session.Invalid -and $session.Root -eq $record.Root -and $session.Start -and
                        $record.At -ge $session.Start -and $record.At -le $session.Observed.AddSeconds(1)) { $pidKey }
                })
                if ($pids.Count -eq 1) {
                    "Current instance pack reload | PID $($pids[0]) | $($record.Path) | $(Format-LocalTimestamp $record.At) | $($record.Source)"
                }
                $modified = [IO.File]::GetLastWriteTimeUtc($record.Path)
                if ($modified -gt $record.At.ToUniversalTime()) {
                    $label = if ([IO.Directory]::Exists($record.Path)) { 'Pack folder timestamp after reload' } else { 'Pack modified after reload' }
                    "$label | $($record.Path) | $(Format-LocalTimestamp $modified) | Previously loaded bytes unverified"
                }
            }
            'A file match, options entry, or load line does not establish that a feature was used in a match.'
            ''
        }
        'Macro evidence'
        '--------------'
        "Logitech G HUB: $logitechStatus"
        "Corsair iCUE: $icueChecked readable XML profiles checked | $icueSkipped skipped or unreadable | Onboard and active-profile state unverified"
        foreach ($record in $macroJournalChanges) {
            "Macro file history | $(Format-History $record) | $($record.Path)"
        }
        if ($macroJournalChanges.Count) { 'Journal changes describe tracked script paths. Execution needs its own record.' }
        if ($windowsHost -and $FullScan) { "AutoHotkey and AutoIt scripts found during drive discovery: $($driveMacroPaths.Count)" }
        if ($macroEvidence.Count) {
            foreach ($entry in $macroEvidence) {
                "$($entry.Path) | Modified $(Format-LocalTimestamp $entry.Modified) | $($entry.Details)"
                $launch = $macroLaunches[$entry.Path]
                if ($launch) { "  Last run seen: $(Format-LocalTimestamp $launch.At) | $($launch.Source)" }
                elseif ($macroPaths.Contains($entry.Path)) { '  Last run seen: Unknown. No launch record naming this script was found.' }
                else { '  Last run seen: Unknown. Per-macro execution history is unavailable for this format.' }
            }
            if ($windowsHost -and $macroPaths.Count) {
                "Macro launch sources: Live processes - $macroLiveStatus | Sysmon - $sysmonStatus | Windows Security - $macroSecurityStatus"
                'A script launch can precede any macro input. These sources do not record individual hotkey presses.'
            }
        } else { "No matching macro patterns in $($macroFiles.Count) scripts checked." }
        if ($macroProcesses.Count) {
            'Automation programs running (context only):'
            foreach ($process in $macroProcesses) { "  $process" }
        }
        ''
        'Live process evidence'
        '---------------------'
        $liveEvidence.ToArray()
        if ($jvmLogStatus) { "JVM class-load log: $jvmLogStatus" }
        if ($logArchivePaths.Count -or $missingLogArchives.Count) {
            "Archives referenced by logs: $(@($logArchivePaths.Values | Sort-Object -Unique).Count) added to inspection | $($missingLogArchives.Count) unavailable"
            $missingShown = if ($ShowCoverageDetails) { $missingLogArchives.Count } else { 5 }
            foreach ($entry in ($missingLogArchives.Values | Sort-Object -Property @{Expression='At';Descending=$true},Path | Select-Object -First $missingShown)) {
                $stamp = if ($entry.At) { Format-LocalTimestamp $entry.At } else { 'Timestamp unavailable' }
                "  Archive unavailable | $($entry.Kind) | $($entry.Path) | $stamp | $($entry.Source)"
            }
        }
        if ($dynamicAgentEvidence.Count) { $dynamicAgentEvidence.ToArray() }
        "Flight Recorder: $jfrStatus"
        $jfrEvidence.ToArray()
        if ($javaArchivePaths.Count) {
            "Local files referenced by Java arguments: $($javaArchivePaths.Count)"
            foreach ($path in ($javaArchivePaths.Keys | Sort-Object)) {
                $reference = $javaArchivePaths[$path]
                $external = if ($reference.Instance) { -not $path.StartsWith($reference.Instance.TrimEnd('\') + '\',[StringComparison]::OrdinalIgnoreCase) }
                    else { -not $reference.AlreadyDiscovered }
                if ($reference.Role -in 'Java agent','Native agent','Module path','Launch archive' -or
                    $suspects.ContainsKey($path) -or $external) {
                    "  $($reference.Role) | $path"
                }
            }
        }
        $javaPathNotes | Sort-Object
        ''
        if ($KeepReviewZip -and -not $DetailedReport) { $sourceReviews | Where-Object { $_ -like 'Decompiled source archive:*' } }
        if ($DetailedReport) {
            if ($sourceReviews.Count) {
                'Source review'
                '-------------'
                $sourceReviews.ToArray()
                if ($decompileTargets.Count -gt 24) { 'Source review is capped at 24 selected classes.' }
                ''
            }
        }
        'Coverage'
        '--------'
        if ($bundleIssuesByFile.Count) {
            $paths = @($bundleIssuesByFile.Keys | Sort-Object @{Expression={$bundleIssuesByFile[$_].Count};Descending=$true},@{Expression={$_}})
            foreach ($path in ($paths | Select-Object -First 5)) {
                "Incomplete archive | $path | $($bundleIssuesByFile[$path].Count) inspection notes"
            }
            if ($paths.Count -gt 5) { "Other archives with inspection limits: $($paths.Count - 5). Use -ShowCoverageDetails for paths." }
        }
        if ($windowsHost -and $FullScan -and -not $Combined) {
            "Drives searched: $(($checkedDrives | Sort-Object) -join ', ')"
            $unsearched = @($systemDrives.Name | Where-Object { -not $checkedDrives.Contains($_) } | Sort-Object)
            if ($unsearched.Count) { "Drives outside full discovery: $($unsearched -join ', ')" }
            Get-DriveReadLimits
        }
        $instanceCount = @($roots | Where-Object { Test-Path -LiteralPath $_ -PathType Container }).Count
        $presentLogCount = @($logDirectories | Where-Object { Test-Path -LiteralPath $_ -PathType Container }).Count
        "Minecraft game folders present: $instanceCount | Instances with mod folders inspected: $($instancesWithModsRead.Count) | Log folders present: $presentLogCount"
        "Candidate files: $($files.Count) | Catalog: $($catalog.Count) mod IDs, $($signatures.Count) hashes"
        "Bundled archives: $nestedInspected inspected, $($archiveLimits.Count) skipped by limits"
        "Verified archives: $($verifiedVanilla.Count) official Minecraft clients, $($verifiedLibraries.Count) Fabric dependencies"
        if ($verifiedPublisherFiles.Count) { "Exact publisher release matches: $($verifiedPublisherFiles.Count)" }
        $standaloneHashStatus = if ($standaloneHashCount) { "$standaloneHashCount hashes configured" } else { 'no reference hashes' }
        "Standalone tools: $standaloneHashStatus, $($standaloneRuleset.Count) publisher rules"
        if ($otherIssues.Count) {
            'Other coverage limits:'
            foreach ($group in ($otherIssues | Group-Object { ($_ -split ': ',2)[0] } | Sort-Object -Property @{Expression='Count';Descending=$true},Name)) {
                $count = if ($group.Count -gt 1) { " ($($group.Count))" } else { '' }
                "  - $($group.Name)$count"
            }
        }
        $blockedFolders = @($folderChecks | Where-Object { $_ -match '^(?:Could not read|Unavailable local target|Linked target outside local drives):' })
        if ($blockedFolders.Count) { "Configured or linked mod folders blocked or unavailable: $($blockedFolders.Count)" }
        if ($ShowCoverageDetails) {
            ''
            'Coverage details'
            '----------------'
            $verifiedVanilla | ForEach-Object { "  - Official Minecraft client verified: $_" }
            $verifiedLibraries | ForEach-Object { "  - $_" }
            $verifiedPublisherFiles | ForEach-Object { "  - Publisher release verified: $_" }
            $folderChecks | ForEach-Object { "  - Mod folder $_" }
            $scanIssues | ForEach-Object { "  - $_" }
        } elseif ($ShowAllSkippedArchives -and $archiveLimits.Count) {
            ''
            'Skipped bundled archives'
            '------------------------'
            $archiveLimits | ForEach-Object { "  - $_" }
        }
        if (-not $DetailedReport) {
            'Use -DetailedReport for class names and file evidence.'
        }
    )
    $macroFilePaths = @($macroEvidence | ForEach-Object Path | Sort-Object -Unique)
    $foundMacroFiles = $macroFilePaths.Count
    $consoleFindings = "Review     $($findingBlocks.Count) file groups | $javaAssetFindingCount packs or scripts | $foundMacroFiles macro files"
    $liveGameCount = @($liveInstances.Values | Where-Object { -not $_.Invalid }).Count
    $observedGamePids = [Collections.Generic.HashSet[int]]::new()
    $catalogDllCount = 0
    $catalogDllNames = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($path in $liveModules.Keys) {
        $observed = $false
        foreach ($processId in $liveModules[$path].Keys) {
            if ($liveInstances.ContainsKey($processId) -and -not $liveInstances[$processId].Invalid) {
                [void]$observedGamePids.Add($processId)
                $observed = $true
            }
        }
        $module = $moduleChecks[$path]
        if ($observed -and $module.Hash -and $signatures[$module.Hash].Kind -eq 'Standalone') {
            $catalogDllCount++
            [void]$catalogDllNames.Add(([IO.Path]::GetFileName($path) -replace '[\p{C}|]', ' '))
        }
    }
    $consoleLive = if (-not ($windowsHost -or $IsLinux)) { 'Live       Unavailable on this platform' } elseif (-not $liveGameCount) { 'Live       No Minecraft Java process identified' }
        elseif (-not $observedGamePids.Count) { "Live       Minecraft found ($liveGameCount) | DLL lists unavailable" }
        else { "Live       DLL lists read for $($observedGamePids.Count)/$liveGameCount games" }
    $consoleLoads = @(
        if ($observedGamePids.Count) {
            $names = @($catalogDllNames | Sort-Object | Select-Object -First 2)
            $examples = if ($names.Count) { " ($($names -join ', '))" } else { '' }
            "Catalog DLL matches: $catalogDllCount$examples"
        }
        if ($observedFlaggedArchives.Count) { "$($observedFlaggedArchives.Count) flagged Java archives loaded" }
        if ($liveAgentOptions) { "$liveAgentOptions startup agent arguments" })
    $consoleHistory = @(
        if ($bamStatus -eq 'Read successfully') { 'BAM read' } else { 'BAM unavailable' }
        if ($prefetchStatus -match '^(?:Parsed|No matching Prefetch files found)') { 'Prefetch checked' }
        elseif ($Offline) { 'Prefetch skipped offline' }
        else { 'Prefetch limited' }
        switch ($sysmonStatus) {
            'Checked' { 'Sysmon read' }
            'No matching Windows events' { 'Sysmon no matching events' }
            'Event log missing' { 'Sysmon log missing' }
            default { 'Sysmon limited' }
        }
    )
    $consoleDetails = @(
        $consoleFindings
        $consoleLive
        if ($consoleLoads.Count) { "Observed   $($consoleLoads -join ' | ')" }
        if ($windowsHost) { "History    $($consoleHistory -join ' | ')" }
    )
    $watchReportLines = @(
        if ($liveWatch) { Format-LiveWatchReport $liveWatch; '' }
        if ($WatchSyntheticInput) {
            'Minecraft input trace'
            '---------------------'
            if ($inputTrace) { Format-InputTrace $inputTrace }
            else { 'Synthetic input observation did not finish.' }
            ''
        }
    )
    if (-not $Combined) {
        $completeReport = @($modReport[0..3]) + $currentModSummary + $watchReportLines + $ticketExcerpt + @('') + $banReport + $traceReport + @($modReport | Select-Object -Skip 4) + @(Get-TestTimeline)
        Save-ScanReport $title $completeReport $consoleDetails $liveInstances -HtmlEvidence @{
            Current = $currentModSummary; Findings = $htmlFindings
            Mods = $inventory
            Modrinth = $modrinthEvidence
            Megabase = $megabaseEvidence
            Bans = $htmlBanRows; BanCoverage = $htmlBanCoverage
            Watch = $liveWatch
            RecordedGameIntervals = @($gameIntervals | Where-Object EndKind -eq 'exit'); MacroFiles = $macroFilePaths
            CurrentStatus = $consoleLive -replace '^Live\s+', ''
            ScanPrivileges = $scanPrivileges
        }
        return
    }
    $issues = $accountIssues
    $progressSection = 'Accounts'
}
$folderIndex = 0
Start-ScanPhase 'Read account launch logs'
Show-ScanStatus 65 'Reading game logs' -Stage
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
                Show-ScanStatus (65 + [int][Math]::Floor(24 * $fraction)) "Reading account logs | folder $folderIndex/$($logDirectories.Count) | log $logIndex/$($gameLogs.Count)"
                $file = $null
                $stream = $null
                $reader = $null
                try {
                    $cached = $sharedAccountLogs[$log.FullName]
                    if ($null -ne $cached -and $cached.File.Length -eq $log.Length -and
                        $cached.File.LastWriteTimeUtc -eq $log.LastWriteTimeUtc -and $cached.File.CreationTimeUtc -eq $log.CreationTimeUtc) {
                        $reusedAccountLogs++
                    } else {
                        $cached = $null
                        $file = [IO.File]::Open($log.FullName, 'Open', 'Read', 'ReadWrite, Delete')
                        $stream = $file
                        if ($log.Extension -eq '.gz') {
                            $stream = [IO.Compression.GZipStream]::new($file, [IO.Compression.CompressionMode]::Decompress, $true)
                        }
                        $reader = [IO.StreamReader]::new($stream)
                    }
                    $cachedIndex = 0
                    $linesRead = 0
                    $forgeProfiles = @{}
                    $archiveDate = $null
                    if ($log.Name -match '^\d{4}-\d{2}-\d{2}') { $archiveDate = $Matches[0] }
                    while ($linesRead -lt 2000) {
                        if ($null -ne $cached) {
                            if ($cachedIndex -ge $cached.Lines.Count) { break }
                            $recordedLine = $cached.Lines[$cachedIndex++]
                            $line = $recordedLine.Text
                            $linesRead = $recordedLine.Number
                        } else {
                            $line = $reader.ReadLine()
                            if ($null -eq $line) { break }
                            $linesRead++
                        }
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
                            Add-Timeline $seenAt 'Minecraft launch' $ign "$($log.FullName):$linesRead"
                            if (-not $minecraft.ContainsKey($ign) -or $seenAt -gt $minecraft[$ign].SeenAt) {
                                $minecraft[$ign] = $evidence
                            }
                            if ($forge) {
                                $uuidLaunchKey = "$($forge.Id)|$ign"
                                if (-not $uuidLaunches[$uuidLaunchKey] -or $seenAt -gt $uuidLaunches[$uuidLaunchKey].SeenAt) {
                                    $uuidLaunches[$uuidLaunchKey] = $evidence
                                }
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
$readMinecraftProfile = {
    param([string]$Uri)
    try {
        $response = Invoke-RestMethod -UseBasicParsing -TimeoutSec 5 -MaximumRedirection 0 -Uri $Uri -ErrorAction Stop
        [pscustomobject]@{ Profile = $response; Missing = $false; Failed = $false }
    } catch {
        $httpResponse = $_.Exception.Response
        [pscustomobject]@{ Profile = $null; Missing = [bool]($httpResponse -and [int]$httpResponse.StatusCode -eq 404); Failed = $true }
    }
}
function Get-MinecraftProfiles([string[]]$Keys, [string]$Prefix) {
    $results = @{}
    if (-not $Keys.Count) { return $results }
    $pool = $null
    if ($Keys.Count -gt 1 -and (Get-Command Invoke-RestMethod).CommandType -eq 'Cmdlet') {
        try {
            $pool = [RunspaceFactory]::CreateRunspacePool(1,4)
            $pool.Open()
        } catch { if ($pool) { $pool.Dispose(); $pool = $null } }
    }
    try {
        if ($pool) {
            for ($first = 0; $first -lt $Keys.Count; $first += 4) {
                $pending = @(for ($k = $first; $k -lt [Math]::Min($first + 4, $Keys.Count); $k++) {
                    $worker = [PowerShell]::Create()
                    try {
                        $worker.RunspacePool = $pool
                        [void]$worker.AddScript($readMinecraftProfile.ToString()).AddArgument($Prefix + $Keys[$k])
                        @{ Key = $Keys[$k]; Worker = $worker; Job = $worker.BeginInvoke() }
                    } catch { $worker.Dispose() }
                })
                foreach ($item in $pending) {
                    try {
                        $rows = $item.Worker.EndInvoke($item.Job)
                        if ($rows.Count -eq 1) { $results[$item.Key] = $rows[0] }
                    } catch {} finally { $item.Worker.Dispose() }
                }
            }
        }
        foreach ($key in $Keys) {
            if (-not $results.ContainsKey($key)) { $results[$key] = & $readMinecraftProfile ($Prefix + $key) }
        }
    } finally { if ($pool) { $pool.Dispose() } }
    return $results
}
$candidateNames = @((@($minecraft.Keys) + @($identityRecords.Keys)) | Sort-Object -Unique)
$nameIndex = 0
$sharedAccountLogs.Clear()
Start-ScanPhase 'Check account names and UUIDs'
Show-ScanStatus 90 'Checking IGNs' -Stage
foreach ($ign in $candidateNames) {
    $records = if ($identityRecords.ContainsKey($ign)) { $identityRecords[$ign].Values }
    $knownIds[$ign] = @($records | Where-Object { $_ -and $_.Kind -notlike 'Offline *' } | ForEach-Object Id | Sort-Object -Unique)
}
$profileLookups = @{}
if (-not $Offline) {
    $eligibleNames = [string[]]@($candidateNames | Where-Object {
        $knownIds[$_].Count -le 1 -and ($minecraft.ContainsKey($_) -or $knownIds[$_].Count)
    })
    $profileLookups = Get-MinecraftProfiles $eligibleNames 'https://api.minecraftservices.com/minecraft/profile/lookup/name/'
}
foreach ($ign in $candidateNames) {
    $nameIndex++
    Show-ScanStatus (90 + [int][Math]::Floor(7 * $nameIndex / $candidateNames.Count)) "Checking IGNs | $nameIndex/$($candidateNames.Count)"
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
        $lookup = $profileLookups[$ign]
        if ($lookup.Failed) {
            if ($lookup.Missing) { $missing.Add($ign) } else { $unverified.Add($ign) }
            continue
        }
        $response = $lookup.Profile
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
    } catch { $unverified.Add($ign) }
}

$renames = @{}
$reverseLookups = @{}
Show-ScanStatus 98 'Checking UUIDs' -Stage
$eligibleUuids = [string[]]@($missing | ForEach-Object {
    if ($knownIds[$_].Count -eq 1 -and -not $namesByUuid.ContainsKey($knownIds[$_][0])) { $knownIds[$_][0] }
} | Select-Object -Unique)
$uuidLookups = Get-MinecraftProfiles $eligibleUuids 'https://sessionserver.mojang.com/session/minecraft/profile/'
foreach ($oldName in $missing) {
    if ($knownIds[$oldName].Count -eq 1) {
        $id = $knownIds[$oldName][0]
        if (-not $namesByUuid.ContainsKey($id) -and -not $reverseLookups.ContainsKey($id)) {
            $reverseLookups[$id] = $true
            try {
                $lookup = $uuidLookups[$id]
                if ($lookup.Failed) { throw 'Historical UUID lookup failed.' }
                $profile = $lookup.Profile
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
$renamePath = Get-CheckerConfigPath 'renames.json' 'Rains Alt Checker'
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

$accountReport = @(
    if ($Combined) {
        'Minecraft accounts'
        '=================='
    } else {
        $title
        '================='
        "Scan date: $scanDate"
        $buildDescription
    }
    ''
    'Current Minecraft Java IGNs'
    if ($current.Count) {
        foreach ($uuidGroup in ($current | Group-Object { $profileIds[$_] } | Sort-Object { $_.Group[0] })) {
            $uuid = $uuidGroup.Name
            $ign = if ($namesByUuid[$uuid]) { $namesByUuid[$uuid] } else { ($uuidGroup.Group | Sort-Object)[0] }
            $aliases = @($uuidGroup.Group | Where-Object { $_ -ine $ign }) +
                @($renames.Keys | Where-Object { $renames[$_].Name -ieq $ign } | Sort-Object)
            $launches = @(foreach ($name in (@($ign) + $aliases)) {
                $bound = $uuidLaunches["$uuid|$name"]
                if ($bound) { [pscustomobject]@{ Hit=$bound; Strength=0 } }
                elseif ($minecraft[$name]) { [pscustomobject]@{ Hit=$minecraft[$name]; Strength=1 } }
            })
            $latestEntry = $launches | Sort-Object Strength, @{Expression={$_.Hit.SeenAt};Descending=$true} | Select-Object -First 1
            $latest = if ($latestEntry) { $latestEntry.Hit }
            $lastSeen = if ($latest) { "Last launch seen: $(Format-LocalTimestamp $latest.SeenAt) ($($latest.DateSource))" } else { 'Launcher profile listed. No launch observed.' }
            $classification = if ($latestEntry -and $latestEntry.Strength -eq 0) { ' | UUID-backed launch' }
                elseif ($latest) { ' | Name-only launch linked to this profile' }
                else { '' }
            "$ign | UUID: $uuid | $lastSeen$classification"
            foreach ($name in ($aliases | Sort-Object -Unique)) {
                $alias = $minecraft[$name]
                $oldSeen = if ($alias) { "Last seen under this name: $(Format-LocalTimestamp $alias.SeenAt) ($($alias.DateSource))" } else { 'Launcher profile listed. No launch observed.' }
                $aliasSource = if ($renames.ContainsKey($name)) { $renames[$name].Source } else { 'UUID match' }
                "  Former IGN: $name ($aliasSource) | $oldSeen"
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
            if ($hit) { "$ign | Last launch seen: $(Format-LocalTimestamp $hit.SeenAt) ($($hit.DateSource))" }
            else { "$ign | Launcher profile listed. No launch observed." }
        }
    }
    if ($conflicts.Count) {
        ''
        'Conflicting UUID evidence (accounts left unmerged)'
        foreach ($ign in ($conflicts.Keys | Sort-Object)) {
            foreach ($entry in $conflicts[$ign]) {
                "$ign | UUID: $entry"
                $id = ([string]$entry -split ' ',2)[0]
                $launch = $uuidLaunches["$id|$ign"]
                if ($launch) { "  UUID-backed launch: $(Format-LocalTimestamp $launch.SeenAt) | $($launch.File):$($launch.Line)" }
                foreach ($record in $identityRecords[$ign].Values | Where-Object { $_.Id -eq $id -and $_.Kind -notlike 'Offline *' -and $_.Kind -ne 'Forge launch UUID' }) {
                    "  $($record.Kind) | $($record.File)"
                }
            }
            if ($minecraft[$ign] -and -not @($uuidLaunches.Keys | Where-Object { $_ -like "*|$ign" }).Count) { '  Name-only launch remains unassigned.' }
        }
    }
    $offlineNames = @($identityRecords.Keys | Where-Object { $identityRecords[$_].Values.Kind -like 'Offline *' } | Sort-Object)
    if ($offlineNames.Count) {
        ''
        'Offline profiles and launches'
        foreach ($ign in $offlineNames) {
            $hit = $offlineLaunches[$ign]
            if ($hit) { "$ign | Offline launch at $(Format-LocalTimestamp $hit.SeenAt) | $($hit.File):$($hit.Line)" }
            foreach ($record in $identityRecords[$ign].Values | Where-Object { $_.Kind -like 'Offline *' -and -not $_.Line }) {
                "$ign | $($record.Kind) | $($record.File)"
            }
        }
    }
    if ($iasStores.Count) {
        ''
        'In-Game Account Switcher storage found'
        $iasStores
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
                "  Latest launch: $(Format-LocalTimestamp $match.SeenAt) ($($match.DateSource))"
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
    if ($windowsHost) {
    'Drive coverage'
    '---------------'
    'Drives checked: ' + $(if ($checked.Count) { $checked -join ', ' } else { 'None' })
    'Drives not checked: ' + $(if ($unchecked.Count) { $unchecked -join ', ' } else { 'None' })
    Get-DriveReadLimits
    } else {
        'Scan coverage'
        '-------------'
        'Checked discovered Minecraft installations. Whole-drive discovery is available on Windows.'
    }
    if ($issues.Count) {
        ''
        'Read issues'
        $issues | Sort-Object -Unique
    }
)

$resultSummary = if ($Offline) { "$($candidateNames.Count) names found" } else { "$($current.Count) verified" }
$reviewCount = $unverified.Count + $conflicts.Count
if (-not $Offline -and $reviewCount) { $resultSummary += "  |  $reviewCount to review" }
if ($Combined) {
    $report = @($title, ('=' * $title.Length), "Scan date: $scanDate", $buildDescription, '') + $currentModSummary + $watchReportLines + $ticketExcerpt + @('') + $accountReport + @('') + $banReport + $traceReport + $modReport + @(Get-TestTimeline)
    $consoleDetails = @("Accounts   $resultSummary") + $consoleDetails
} else {
    $report = $accountReport
    $consoleDetails = @("Accounts   $resultSummary")
}
$progressSection = ''
if ($Combined) {
    Save-ScanReport $title $report $consoleDetails $liveInstances -HtmlEvidence @{
        Current = $currentModSummary; Findings = $htmlFindings; Accounts = $accountReport
        Mods = $inventory
        Modrinth = $modrinthEvidence
        Megabase = $megabaseEvidence
        Bans = $htmlBanRows; BanCoverage = $htmlBanCoverage
        Watch = $liveWatch
        RecordedGameIntervals = @($gameIntervals | Where-Object EndKind -eq 'exit'); MacroFiles = $macroFilePaths
        CurrentStatus = $consoleLive -replace '^Live\s+', ''
        AccountSummary = $resultSummary
        ScanPrivileges = $scanPrivileges
    }
} else {
    Save-ScanReport $title $report $consoleDetails -HtmlEvidence @{ Accounts = $accountReport; AccountSummary = $resultSummary }
}

} finally {
    if ($liveWatchWorker) {
        try {
            $liveWatchWorker.Finish.Set()
            if (-not $liveWatchWorker.Invocation.IsCompleted) { $liveWatchWorker.Worker.Stop() }
        } finally {
            $liveWatchWorker.Worker.Dispose()
            $liveWatchWorker.Finish.Dispose()
        }
    }
}
} finally {
    if ($restoreConsoleMode) { [void][RainCheck.ConsoleInput]::SetConsoleMode($consoleInput, $originalConsoleMode -bor 0x80) }
}
