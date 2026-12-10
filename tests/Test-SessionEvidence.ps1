param([string]$TestReportPath)

$ErrorActionPreference = 'Stop'
$scanner = Join-Path $PSScriptRoot '..\RainCheck.ps1'
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('CheckerSessionTest-' + [guid]::NewGuid())
$game = Join-Path $workspace 'game'
$downloads = Join-Path $workspace 'reports'
$mods = Join-Path $game 'mods'
$logs = Join-Path $game 'logs'
try {
    $macros = Join-Path $game 'macros'
    $null = New-Item -ItemType Directory -Path $downloads,$mods,$logs,$macros
    [IO.File]::WriteAllLines((Join-Path $macros 'http-client.ahk'),@('Loop 3 {','  req.send()','  req . Click()','}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'printed-examples.ahk'),@('Loop 3 {','  FileAppend("SendInput({LButton})", "*")','  FileAppend("Click()", "*") ; Send "{a}{b}"','}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'real-keyboard.ahk'),@('F8:: {','  Loop 3 {','    SendInput("{F1}{F2}")','  }','}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'real-clicks.ahk'),@('F9::Send "{LButton 2}"'))
    [IO.File]::WriteAllLines((Join-Path $macros 'legacy-send.ahk'),@('F10::','Loop, 3','  Send, {F1}'))
    $first = Join-Path $mods 'session-tool.exe'
    $copy = Join-Path $mods 'session-copy.exe'
    [IO.File]::WriteAllText($first,'Harmless executable-name fixture')
    [IO.File]::Copy($first,$copy)
    [IO.File]::WriteAllText((Join-Path $downloads 'Vape Lite.exe'),'Harmless name fixture')
    [IO.File]::WriteAllBytes((Join-Path $downloads 'Vape V4.exe'),[byte[]](77,90,0,0))
    [IO.File]::Copy((Join-Path $env:WINDIR 'System32/cmd.exe'),(Join-Path $downloads 'Slinky Client.exe'))
    $sha = (Get-FileHash -LiteralPath $first -Algorithm SHA256).Hash
    $pcaOnly = Join-Path $mods 'pca-only-fixture.exe'
    [IO.File]::WriteAllText($pcaOnly,'Harmless PCA-only fixture')
    $pcaSha256 = (Get-FileHash -LiteralPath $pcaOnly -Algorithm SHA256).Hash
    $pcaSha1 = (Get-FileHash -LiteralPath $pcaOnly -Algorithm SHA1).Hash
    $pcaSize = (Get-Item -LiteralPath $pcaOnly).Length
    $removedPath = 'X:\Checker-Fixtures\renamed-removed.exe'
    $oldRemovablePath = 'X:' + $first.Substring(2)
    $catalog = Join-Path $workspace 'hashes.csv'
    [IO.File]::WriteAllLines($catalog,@('Name,SHA256,Kind,Bytes,SHA1',
        "Session test reference,$sha,Standalone,$((Get-Item -LiteralPath $first).Length),",
        "PCA fixture reference,$pcaSha256,Standalone,$pcaSize,$pcaSha1"))
    $currentUuid = 'aaaaaaaaaaaa4aaabaaaaaaaaaaaaaaa'
    $secondUuid = 'bbbbbbbbbbbb4bbbbbbbbbbbbbbbbbbb'
    $offlineUuid = 'cccccccccccc3cccbccccccccccccccc'
    $lines = @(
        "[12:00:00] [main/INFO] [cpw.mods.modlauncher.LaunchServiceHandler/MODLAUNCHER]: Launching target 'forgeclient' with arguments [--username, CurrentIgn, --uuid, $currentUuid]",
        '[12:00:01] [main/INFO]: Setting user: CurrentIgn',
        "[12:00:02] [main/INFO] [cpw.mods.modlauncher.LaunchServiceHandler/MODLAUNCHER]: Launching target 'forgeclient' with arguments [--username, FormerIgn, --uuid, $currentUuid]",
        '[12:00:03] [main/INFO]: Setting user: FormerIgn',
        "[12:00:04] [main/INFO] [cpw.mods.modlauncher.LaunchServiceHandler/MODLAUNCHER]: Launching target 'forgeclient' with arguments [--username, SharedIgn, --uuid, $currentUuid]",
        '[12:00:05] [main/INFO]: Setting user: SharedIgn',
        "[12:00:06] [main/INFO] [cpw.mods.modlauncher.LaunchServiceHandler/MODLAUNCHER]: Launching target 'forgeclient' with arguments [--username, SharedIgn, --uuid, $secondUuid]",
        '[12:00:07] [main/INFO]: Setting user: SharedIgn',
        "[12:00:08] [main/INFO] [cpw.mods.modlauncher.LaunchServiceHandler/MODLAUNCHER]: Launching target 'forgeclient' with arguments [--username, OfflineIgn, --uuid, $offlineUuid]",
        '[12:00:09] [main/INFO]: Setting user: OfflineIgn',
        '[12:00:10] [main/INFO]: Setting user: NameOnlyIgn'
        )
    $lines += @('[12:01:00] [Render thread/INFO]: Connecting to LATENCY-PRACTICE.example, 25565') +
        (@('[12:01:01] [Render thread/INFO]: Fixture activity') * 2010) + @(
            '[12:02:00] [Render thread/WARN]: Client disconnected with reason:',
            'You are banned for 90 days from this server!',
            '',
            'Reason: Combat automation <fixture>',
            'Duration: 7 days',
            'Authorization: fixture_private_secret',
            '[12:02:10] [Render thread/INFO]: Connecting to lobby.example, 25565',
            '[12:02:11] [Render thread/INFO]: [CHAT] You were banned from this server. chat-fixture-only',
            '[12:02:12] [Render thread/WARN]: Disconnected from server: Timed out.',
            '[12:02:13] [Render thread/WARN]: Could not connect to server: You have been banned for rule violations.',
            '[12:02:20] [Render thread/INFO]: Connecting to 192.168.7.18, 25565',
            '[12:02:21] [Render thread/WARN]: Disconnect reason: multiplayer.disconnect.banned_ip.reason',
            '[12:02:30] [Render thread/WARN]: Disconnected from server: You are not banned from this server.',
            '[12:02:30] [Render thread/INFO]: Setting user: BanSecondIgn',
            '[12:02:31] [Render thread/INFO]: Connecting to ranked-fixture.example, 25565',
            '[12:02:31] [Render thread/INFO]: [CHAT] Setting user: FakeChatIgn',
            '[12:02:32] [Render thread/INFO]: [System] [CHAT] [12:02:32] You have been banned for Inventory Cheats. You may appeal.',
            '[12:02:33] [Render thread/INFO]: [CHAT] You have been banned for fake-chat. You may appeal.',
            '[12:03:00] [main/INFO]: ModLauncher running: fixture startup',
            '[12:03:01] [Render thread/INFO]: Connecting to missing-account.example, 25565',
            '[12:03:02] [Render thread/WARN]: Disconnected from server: You are banned from this server.'
        )
    [IO.File]::WriteAllLines((Join-Path $logs 'latest.log'),[string[]]$lines)
    $debugLines = [string[]]($lines -replace 'Setting user: BanSecondIgn','Setting user: ConflictingIgn')
    [IO.File]::WriteAllLines((Join-Path $logs 'debug.log'),$debugLines)
    [IO.File]::SetLastWriteTimeUtc((Join-Path $logs 'debug.log'),[IO.File]::GetLastWriteTimeUtc((Join-Path $logs 'latest.log')))
    $savedLog = [IO.File]::Create((Join-Path $logs '2026-06-01-1.log.gz'))
    try {
        $compressedLog = [IO.Compression.GZipStream]::new($savedLog,[IO.Compression.CompressionMode]::Compress)
        try {
            $savedWriter = [IO.StreamWriter]::new($compressedLog)
            try {
                $savedWriter.WriteLine('[13:09:59] [Client thread/INFO]: Setting user: ArchiveBanIgn')
                $savedWriter.WriteLine('[13:10:00] [Client thread/INFO]: Connecting to mc.hypixel.net, 25565')
                $savedWriter.WriteLine("[13:10:01] [Client thread/WARN]: Couldn't connect to server")
                $savedWriter.WriteLine('You are permanently banned from this server.')
                $savedWriter.WriteLine('Reason: sample archive reason')
            } finally { $savedWriter.Dispose() }
        } finally { $compressedLog.Dispose() }
    } finally { $savedLog.Dispose() }
    $clock = Get-Date
    $pcaStamp = $clock.ToUniversalTime().AddMinutes(-6).ToString('o')
    $amcachePath = Join-Path $workspace 'amcache.csv'
    [IO.File]::WriteAllLines($amcachePath,@('FullPath,Hash,Size,KeyLastWriteTimestamp',
        "$removedPath,$pcaSha1,$pcaSize,$($clock.ToUniversalTime().AddMinutes(-15).ToString('o'))",
        "X:\Checker-Fixtures\oversized.exe,$pcaSha1,40000000,$pcaStamp"))
    $fileHistoryPath = Join-Path $workspace 'file-history.csv'
    [IO.File]::WriteAllLines($fileHistoryPath,@('Timestamp,Action,Path,PreviousPath,VolumeSerial',
        "$pcaStamp,Deleted,$oldRemovablePath,,FEED-CAFE",
        "$pcaStamp,Deleted,Y:$($first.Substring(2)),,FEED-BEEF"))
    function Get-Content {
        [CmdletBinding()]
        param($LiteralPath,$Tail,$TotalCount,$ReadCount,$Encoding,$Stream,[switch]$AsByteStream,[switch]$Raw)
        if ($LiteralPath -like '*\appcompat\pca\PcaAppLaunchDic.txt') {
            "$pcaOnly|$pcaStamp"
            "$removedPath|$pcaStamp"
            return
        }
        Microsoft.PowerShell.Management\Get-Content @PSBoundParameters
    }
    $java = 'C:\Fixtures\javaw.exe'
    $fixtures = @(
        @{Id=1; Offset=-30; Image=$java; ProcessGuid='{game-one}'; ProcessId='170'; CommandLine='javaw.exe net.minecraft.client.main.Main'},
        @{Id=5; Offset=-12; Image=$java; ProcessGuid='{game-one}'; ProcessId='170'},
        @{Id=1; Offset=-10; Image=$java; ProcessGuid='{game-two}'; ProcessId='170'; CommandLine='javaw.exe net.minecraft.client.main.Main'},
        @{Id=5; Offset=-2;  Image=$java; ProcessGuid='{game-two}'; ProcessId='170'},
        @{Id=1; Offset=-9;  Image=$java; ProcessGuid='{game-three}'; ProcessId='171'; CommandLine='javaw.exe net.minecraft.client.main.Main'},
        @{Id=5; Offset=-4;  Image=$java; ProcessGuid='{game-three}'; ProcessId='171'},
        @{Id=1; Offset=-8;  Image=$first; ProcessGuid='{tool}'; ProcessId='180'; Hashes="SHA256=$sha"},
        @{Id=5; Offset=-5;  Image=$first; ProcessGuid='{tool}'; ProcessId='180'},
        @{Id=1; Offset=-7;  Image='C:\Fixtures\AutoClicker.exe'; ProcessGuid='{unbounded}'; ProcessId='181'},
        @{Id=1; Offset=-50; Image='C:\Fixtures\TinyTask.exe'; ProcessGuid='{disjoint}'; ProcessId='182'},
        @{Id=5; Offset=-40; Image='C:\Fixtures\TinyTask.exe'; ProcessGuid='{disjoint}'; ProcessId='182'}
        )
    function Get-WinEvent {
        param($FilterHashtable,$MaxEvents,$ErrorAction)
    if ($FilterHashtable.LogName -ne 'Microsoft-Windows-Sysmon/Operational') { return }
    foreach ($fixture in $fixtures) {
            if ($fixture.Id -notin $FilterHashtable.Id) { continue }
            $fields = @(
                foreach ($key in ($fixture.Keys | Where-Object { $_ -notin 'Id','Offset' })) {
                    '<Data Name="' + $key + '">' + [Security.SecurityElement]::Escape([string]$fixture[$key]) + '</Data>'
                }
            )
            $record = [pscustomobject]@{ Id=$fixture.Id; TimeCreated=$clock.AddMinutes($fixture.Offset); Xml='<Event><EventData>' + ($fields -join '') + '</EventData></Event>' }
            $record | Add-Member ScriptMethod ToXml { $this.Xml } -PassThru
        }
        }
    function Invoke-RestMethod {
        param($Uri,$TimeoutSec,$MaximumRedirection,[switch]$UseBasicParsing)
    if ($Uri -like '*/CurrentIgn' -or $Uri -like "*/profile/$currentUuid") { return @{ name='CurrentIgn'; id=$currentUuid } }
    if ($Uri -like '*/FormerIgn') {
            $failure = [Exception]::new('Fixture not found')
            $failure | Add-Member NoteProperty Response ([pscustomobject]@{ StatusCode=404 })
            throw $failure
        }
        throw 'Unverified fixture'
        }
    function Get-CimInstance {
        param($ClassName,$Filter,$ErrorAction)
        if ($ClassName -eq 'Win32_LogicalDisk' -and $Filter -eq 'DriveType=2') {
            [pscustomobject]@{ DeviceID=$first.Substring(0,2); VolumeSerialNumber='FEEDCAFE' }
        }
    }
    & $scanner -Combined -MinecraftDirectory $game -DownloadsDirectory $downloads -NoDecompile -NoBamPrompt -NoPrefetchPrompt -CheatCatalog $catalog -AmcacheCsv $amcachePath -FileHistoryCsv $fileHistoryPath
    $report = [IO.File]::ReadAllText((Join-Path $downloads "Rain Check.log"))
    $excerpt = [regex]::Match($report,'(?s)Ticket excerpt.*?(?=\r?\nMinecraft accounts)').Value
    $overlap = [regex]::Match($report,'(?s)Process overlap in the test window.*?(?=\r?\nWindows history)').Value
    foreach ($value in 'F001','Overlapped Minecraft','Session overlap unknown') {
    if (-not $excerpt.Contains($value)) { throw "Missing ticket evidence $value. Fixture: $workspace" }
        }
    if ($excerpt -match '[A-Z]:\\|Loaded in Minecraft|fixture-secret') { throw 'Ticket excerpt leaked a full path or overstated the finding.' }
    foreach ($expected in 'PCA recorded launch at this path','Windows PCA (path only)') {
        if (-not $excerpt.Contains($expected)) { throw "Missing PCA ticket evidence: $expected" }
    }
    foreach ($expected in 'Windows PCA: Read launch dictionary | 2 matching records',
        "Amcache inventory match | $removedPath", 'Windows PCA launch at the same path',
        'File identity at launch unverified', "Removable volume path match | Deleted",
        "$oldRemovablePath -> $first | Volume serial FEEDCAFE") {
        if (-not $report.Contains($expected)) { throw "Missing history fixture evidence: $expected" }
    }
    if ($report.Contains('oversized.exe') -or $report.Contains("Y:$($first.Substring(2))")) { throw 'Uncorroborated inventory or volume evidence was reported.' }
    if ([regex]::Matches($overlap,'Overlapped Minecraft').Count -ne 2 -or $overlap -match 'TinyTask') { throw 'Session overlap was joined incorrectly.' }
    if (-not $report.Contains("Identical copy: $first") -and -not $report.Contains("Identical copy: $copy")) { throw 'Identical copies were not grouped.' }
    foreach ($value in "CurrentIgn | UUID: $currentUuid",'Former IGN: FormerIgn (UUID match)',"SharedIgn | UUID: $currentUuid","SharedIgn | UUID: $secondUuid",'UUID-backed launch','OfflineIgn | Offline launch','NameOnlyIgn | Last launch seen') {
    if (-not $report.Contains($value)) { throw "Missing account evidence $value. Fixture: $workspace" }
        }
    $bans = [regex]::Match($report,'(?ms)^Bans\r?\n----\r?\n.*?(?=^Mods and tools)').Value
    $html = Get-Content -LiteralPath (Join-Path $downloads 'Rain Check.html') -Raw
    foreach ($expected in '6 ban messages across 3 logs checked', 'latency-practice.example', 'Server unknown', 'Private server', 'multiplayer.disconnect.banned_ip.reason',
        'You are banned for 90 days', 'ranked-fixture.example', 'System chat notice',
        'Reason: Combat automation <fixture> | Duration: 7 days', 'Hypixel (mc.hypixel.net)', '2026-06-01-1.log.gz:4',
        'Session account: ArchiveBanIgn', '2026-06-01-1.log.gz:1', 'Session account: NameOnlyIgn', 'latest.log:11',
        'Account ambiguous | BanSecondIgn at', 'ConflictingIgn at') {
        if (-not $bans.Contains($expected)) { throw "Missing ban evidence: $expected. Ban block: $bans" }
    }
    if ($bans -match 'chat-fixture-only|fake-chat|FakeChatIgn|fixture_private_secret|192\.168\.7\.18|not banned|Timed out|Source: [^\r\n]+debug\.log:' -or
        $bans -notmatch 'missing-account\.example[^\r\n]*\r?\n  Account unknown' -or
        -not $html.Contains('id="bans"') -or -not $html.Contains('Combat automation &lt;fixture&gt;') -or
        -not $html.Contains('3 fully read | 0 partially read | 0 skipped | 0 read failures') -or
        -not $html.Contains('aria-label="Filter bans"') -or
        -not $html.Contains('data-accounts="ArchiveBanIgn"') -or
        -not $html.Contains('Message and source') -or
        $html.Contains('fixture_private_secret') -or
        -not $html.Contains('Session account: ArchiveBanIgn') -or -not $html.Contains('Account ambiguous | BanSecondIgn')) {
        throw 'The ban report leaked unrelated log content, duplicated a debug record, or missed HTML escaping.'
    }
    foreach ($name in 'real-keyboard.ahk','real-clicks.ahk','legacy-send.ahk') {
        if (-not $report.Contains($name)) { throw "Expected AutoHotkey evidence for $name." }
    }
    foreach ($name in 'http-client.ahk','printed-examples.ahk') {
        if ($report.Contains($name)) { throw "False AutoHotkey evidence for $name." }
    }
    if ($report -match 'Vape (?:Lite|V4)\.exe' -or $report -notmatch 'Filename lead: .*Slinky Client\.exe') {
        throw 'Expected a filename lead only for the valid PE fixture.'
    }
    $reportItem = Get-Item -LiteralPath (Join-Path $downloads "Rain Check.log")
    if (-not $reportItem.IsReadOnly) { throw 'Expected a read-only report.' }
    if ($TestReportPath) {
        $target = [IO.Path]::GetFullPath($TestReportPath)
        $fixtureLines = $report -split '\r?\n' | Where-Object {
            $_ -match '^(?:Windows PCA:|Amcache:|Amcache inventory match \| X:\\Checker-Fixtures|  Windows PCA launch at the same path|Removable history:|Removable volume path match|.* \| .*PCA recorded launch at this path)'
        }
        $fixtureLines = $fixtureLines.Replace($workspace,'C:\Checker-Fixtures').Replace($oldRemovablePath,'X:\Checker-Fixtures\game\mods\session-tool.exe')
        $sample = @("Rain Check - Windows history test", 'Synthetic fixture report. Paths, timestamps, and findings are test data.', '') + $fixtureLines
        $stream = [IO.File]::Open($target,'CreateNew','Write','None')
        try {
            $writer = [IO.StreamWriter]::new($stream,[Text.UTF8Encoding]::new($false),1024,$true)
            try { foreach ($line in $sample) { $writer.WriteLine($line) } } finally { $writer.Dispose() }
        } finally { $stream.Dispose() }
        (Get-Item -LiteralPath $target).IsReadOnly = $true
    }
    $tokens = $null
    $parseErrors = $null
    $scannerAst = [Management.Automation.Language.Parser]::ParseFile($scanner,[ref]$tokens,[ref]$parseErrors)
    foreach ($name in 'Add-JavaPrefetchReferences','Add-RemovablePrefetchReference','Resolve-RemovableFinding','ConvertTo-VolumeSerial','Format-LocalTimestamp') {
        $definition = $scannerAst.Find({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        },$true)
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    $dateCulture = [Globalization.CultureInfo]::InvariantCulture
    $prefetchJavaStats = @{ Rows=0 }
    $prefetchJarLeads = [Collections.Generic.List[string]]::new()
    $prefetchFixture = @'
ExecutableName,SourceFilename,FilesLoaded,LastRun,ParsingError
javaw.exe,JAVAW.EXE-1234ABCD.pf,"C:\Games\other.jar, C:\Games\Doomsday-1.2.jar, C:\Games\Doomsday-1.2.jar, \DEVICE\HARDDISKVOLUME4\Downloads\Doomsday Launcher.jar, C:\Doomsday\ordinary.jar, C:\Games\NotDoomsday.jar",2026-06-01T12:30:00Z,False
notjava.exe,NOTJAVA.EXE-1234ABCD.pf,C:\Doomsday.jar,2026-06-01T12:30:00Z,False
java.exe,JAVA.EXE-1234ABCD.pf,C:\Doomsday.jar,2026-06-01T12:30:00Z,True
'@
    foreach ($row in ($prefetchFixture | ConvertFrom-Csv)) { Add-JavaPrefetchReferences $row }
    if ($prefetchJavaStats.Rows -ne 1 -or $prefetchJarLeads.Count -ne 2 -or
        $prefetchJarLeads[0] -notlike '*C:\Games\Doomsday-1.2.jar*Latest retained Java run:*' -or
        $prefetchJarLeads[1] -notlike '*\Downloads\Doomsday Launcher.jar*JAVAW.EXE-1234ABCD.pf*') {
        throw "Incorrect Java Prefetch file references: $($prefetchJarLeads -join ', ')"
    }
    $since = $clock.AddHours(-1)
    $suspects = @{}
    $suspects[$first] = $true
    $removableRoots = @{ FEEDCAFE=@($first.Substring(0,3)) }
    $removableHistory = [Collections.Generic.List[object]]::new()
    $volumeRow = @{ PathValidated='True'; Volume0Name='\DEVICE\HARDDISKVOLUME9'; Volume0Serial='FEED-CAFE'
        FullPath=$oldRemovablePath; ExecutableName='session-tool.exe'; LastRun=$pcaStamp
        FilesLoaded=('\DEVICE\HARDDISKVOLUME9' + $first.Substring(2)); ParsingError='False' }
    Add-RemovablePrefetchReference $volumeRow
    $volumeRow.Volume1Name = '\DEVICE\HARDDISKVOLUME10'
    Add-RemovablePrefetchReference $volumeRow
    $volumeRow.Remove('Volume1Name')
    $volumeRow.FilesLoaded = '\DEVICE\HARDDISKVOLUME9\unrelated.exe'
    Add-RemovablePrefetchReference $volumeRow
    if ($removableHistory.Count -ne 1 -or $removableHistory[0].Current -ne $first -or $removableHistory[0].Source -ne 'Windows Prefetch') {
        throw "Expected one validated removable Prefetch record, got $($removableHistory.Count)."
    }
    'PASS: session bounds, PCA tickets, inventory attribution, removable volume matches, UUID evidence, bans, macros, and Prefetch references.'
} finally {
    $resolved = Get-Item -LiteralPath $workspace -ErrorAction SilentlyContinue
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ($resolved -and $resolved.FullName -eq $workspace -and $resolved.Parent.FullName -eq $temp -and
        $resolved.Name -match '^CheckerSessionTest-[0-9a-f-]{36}$' -and
        -not ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
    if (Test-Path -LiteralPath $workspace) { throw 'Session test workspace was not cleaned up.' }
}
