param([string]$TestReportPath)

$ErrorActionPreference = 'Stop'
$scanner = Join-Path $PSScriptRoot '..\RainCheck.ps1'
. (Join-Path $PSScriptRoot 'ReportFixture.ps1')
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('CheckerSessionTest-' + [guid]::NewGuid())
$game = Join-Path $workspace 'game'
$downloads = Join-Path $workspace 'reports'
$mods = Join-Path $game 'mods'
$logs = Join-Path $game 'logs'
try {
    $macros = Join-Path $game 'macros'
    $null = New-Item -ItemType Directory -Path $downloads,$mods,$logs,$macros
    $profile = @'
<cereal><value0><profile><properties><value0><actions><value0><first>
<polymorphic_id>2147483661</polymorphic_id><polymorphic_name>MacroAction</polymorphic_name>
<ptr_wrapper><data><base><repeatOptions><repeatMode>NoRepeat</repeatMode></repeatOptions></base>
<events>
<value0><polymorphic_id>2147483662</polymorphic_id><polymorphic_name>KeyboardMacroActionEvent</polymorphic_name><ptr_wrapper><data><keys><value0>F9</value0></keys><sub>KeyPress</sub></data></ptr_wrapper></value0>
<value1><polymorphic_id>2147483663</polymorphic_id><polymorphic_name>DelayMacroActionEvent</polymorphic_name><ptr_wrapper><data><delay>125</delay></data></ptr_wrapper></value1>
<value2><polymorphic_id>14</polymorphic_id><ptr_wrapper><data><keys><value0>F10</value0></keys><sub>KeyPress</sub></data></ptr_wrapper></value2>
</events></data></ptr_wrapper></first><second><key>G4</key><event>Click</event></second>
</value0></actions></value0></properties></profile></value0></cereal>
'@
    [IO.File]::WriteAllText((Join-Path $macros 'assigned-sequence.cueprofile'),$profile)
    [IO.File]::WriteAllText((Join-Path $macros 'single-press.cueprofile'),$profile.Replace('<sub>KeyPress</sub></data></ptr_wrapper></value2>','<sub>KeyRelease</sub></data></ptr_wrapper></value2>'))
    [IO.File]::WriteAllLines((Join-Path $macros 'http-client.ahk'),@('Loop 3 {','  req.send()','  req . Click()','}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'printed-examples.ahk'),@('Loop 3 {','  FileAppend("SendInput({LButton})", "*")','  FileAppend("Click()", "*") ; Send "{a}{b}"','}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'real-keyboard.ahk'),@('F8:: {','  Loop 3 {','    SendInput("{F1}{F2}")','  }','}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'real-clicks.ahk'),@('F9::Send "{LButton 2}"'))
    [IO.File]::WriteAllLines((Join-Path $macros 'legacy-send.ahk'),@('F10::','Loop, 3','  Send, {F1}'))
    [IO.File]::WriteAllLines((Join-Path $macros 'timed-input.au3'),@('For $i = 1 To 4','  MouseClick("left")','  Sleep(25)','Next'))
    [IO.File]::WriteAllLines((Join-Path $macros 'comment-only.au3'),@('#cs','For $i = 1 To 4','MouseClick("left")','Sleep(25)','Next','#ce'))
    [IO.File]::WriteAllLines((Join-Path $game 'hs_err_pid101.log'),@('#','# A fatal error has been detected by the Java Runtime Environment:','# Problematic frame:','# C [fixture.dll+0x20]','Command Line: --accessToken crash-fixture-secret'))
    function New-NativeFixture([string]$Name, [string]$Plain, [string]$Encoded, [switch]$Reference, [switch]$DecodedReference, [switch]$UnwindReference, [switch]$InputImports, [switch]$SkipInput, [switch]$NamedPipe) {
        $bytes = [byte[]]::new(1280)
        function Write-NativeFixtureBytes([int]$Offset,[byte[]]$Data) { [Array]::Copy($Data,0,$bytes,$Offset,$Data.Length) }
        Write-NativeFixtureBytes 0 @([byte]0x4D,[byte]0x5A)
        Write-NativeFixtureBytes 60 ([BitConverter]::GetBytes([int]128))
        Write-NativeFixtureBytes 128 ([BitConverter]::GetBytes([int]0x4550))
        Write-NativeFixtureBytes 132 ([BitConverter]::GetBytes([uint16]0x8664))
        Write-NativeFixtureBytes 134 ([BitConverter]::GetBytes([uint16]2))
        Write-NativeFixtureBytes 148 ([BitConverter]::GetBytes([uint16]240))
        Write-NativeFixtureBytes 150 ([BitConverter]::GetBytes([uint16]0x2002))
        Write-NativeFixtureBytes 152 ([BitConverter]::GetBytes([uint16]0x20B))
        Write-NativeFixtureBytes 392 ([Text.Encoding]::ASCII.GetBytes('.text'))
        Write-NativeFixtureBytes 404 ([BitConverter]::GetBytes([int]0x1000))
        Write-NativeFixtureBytes 408 ([BitConverter]::GetBytes([int]256))
        Write-NativeFixtureBytes 412 ([BitConverter]::GetBytes([int]512))
        Write-NativeFixtureBytes 428 ([BitConverter]::GetBytes([int]0x60000020))
        Write-NativeFixtureBytes 432 ([Text.Encoding]::ASCII.GetBytes('.rdata'))
        Write-NativeFixtureBytes 444 ([BitConverter]::GetBytes([int]0x2000))
        Write-NativeFixtureBytes 448 ([BitConverter]::GetBytes([int]256))
        Write-NativeFixtureBytes 452 ([BitConverter]::GetBytes([int]768))
        Write-NativeFixtureBytes 468 ([BitConverter]::GetBytes([int]0x40000040))
        if ($InputImports) {
            Write-NativeFixtureBytes 150 ([BitConverter]::GetBytes([uint16]2))
            Write-NativeFixtureBytes 448 ([BitConverter]::GetBytes([int]512))
            Write-NativeFixtureBytes 260 ([BitConverter]::GetBytes([int]2))
            Write-NativeFixtureBytes 272 ([BitConverter]::GetBytes([int]0x2080))
            Write-NativeFixtureBytes 276 ([BitConverter]::GetBytes([int]40))
            Write-NativeFixtureBytes 896 ([BitConverter]::GetBytes([int]0x20D0))
            Write-NativeFixtureBytes 908 ([BitConverter]::GetBytes([int]0x20C0))
            Write-NativeFixtureBytes 960 ([Text.Encoding]::ASCII.GetBytes('USER32.dll'))
            Write-NativeFixtureBytes 976 ([BitConverter]::GetBytes([long]0x2100))
            if (-not $SkipInput) { Write-NativeFixtureBytes 984 ([BitConverter]::GetBytes([long]0x2120)) }
            Write-NativeFixtureBytes 1026 ([Text.Encoding]::ASCII.GetBytes('FindWindowW'))
            Write-NativeFixtureBytes 1058 ([Text.Encoding]::ASCII.GetBytes('SendInput'))
            if ($NamedPipe) {
                Write-NativeFixtureBytes 276 ([BitConverter]::GetBytes([int]60))
                Write-NativeFixtureBytes 916 ([BitConverter]::GetBytes([int]0x2150))
                Write-NativeFixtureBytes 928 ([BitConverter]::GetBytes([int]0x2136))
                Write-NativeFixtureBytes 1078 ([Text.Encoding]::ASCII.GetBytes('KERNEL32.dll'))
                Write-NativeFixtureBytes 1104 ([BitConverter]::GetBytes([long]0x2170))
                Write-NativeFixtureBytes 1138 ([Text.Encoding]::ASCII.GetBytes('CallNamedPipeW'))
            }
        }
        if ($DecodedReference) { Write-NativeFixtureBytes 168 ([BitConverter]::GetBytes([int]0x1000)) }
        if ($UnwindReference) {
            Write-NativeFixtureBytes 260 ([BitConverter]::GetBytes([int]4))
            Write-NativeFixtureBytes 288 ([BitConverter]::GetBytes([int]0x2080))
            Write-NativeFixtureBytes 292 ([BitConverter]::GetBytes([int]12))
            Write-NativeFixtureBytes 896 ([BitConverter]::GetBytes([int]0x1000))
            Write-NativeFixtureBytes 900 ([BitConverter]::GetBytes([int]0x1008))
            Write-NativeFixtureBytes 904 ([BitConverter]::GetBytes([int]0x2090))
            Write-NativeFixtureBytes 912 @([byte]1)
        }
        if ($Reference -or $DecodedReference -or $UnwindReference) {
            Write-NativeFixtureBytes 512 @([byte]0x48,[byte]0x8D,[byte]0x05)
            Write-NativeFixtureBytes 515 ([BitConverter]::GetBytes([int](0x2000-0x1007)))
        }
        if ($Plain) { Write-NativeFixtureBytes 768 ([Text.Encoding]::ASCII.GetBytes($Plain)) }
        if ($Encoded) {
            $clear = [Text.Encoding]::Unicode.GetBytes(([char]0).ToString() + $Encoded + [char]0)
            $cipher = [byte[]]@($clear | ForEach-Object { $_ -bxor 0x5A })
            Write-NativeFixtureBytes 820 $cipher
        }
        $path = Join-Path $mods $Name
        [IO.File]::WriteAllBytes($path,$bytes)
        return $path
    }
    $native = New-NativeFixture 'innocent-looking-library.dll' 'AimAssist' 'AutoClicker' -DecodedReference
    $possibleNative = New-NativeFixture 'possible-code-reference.dll' 'AimAssist' '' -Reference
    $unwindNative = New-NativeFixture 'unwind-reference.dll' 'SilentAim' '' -UnwindReference
    $nativeCopy = Join-Path $mods 'same-bytes-renamed.dll'
    [IO.File]::Copy($native,$nativeCopy)
    $cleanNative = New-NativeFixture 'ordinary-native.dll' 'injection diagnostic and AimAssistant' ''
    $inputExe = New-NativeFixture 'unknown-utility.exe' 'Minecraft' '' -InputImports
    $inputBlob = Join-Path $mods 'layout-data.cache'
    [IO.File]::Copy($inputExe,$inputBlob)
    $downloadExe = Join-Path $downloads 'portable-helper.exe'
    [IO.File]::Copy($inputExe,$downloadExe)
    $otherInput = New-NativeFixture 'ordinary-input.exe' 'Desktop Utility' '' -InputImports
    $readOnlyInput = New-NativeFixture 'window-reader.exe' 'Minecraft' '' -InputImports -SkipInput
    $pipeMacro = New-NativeFixture 'ipc-input.exe' 'Minecraft' '' -InputImports -NamedPipe
    $pipeWithoutInput = New-NativeFixture 'ipc-window-reader.exe' 'Minecraft' '' -InputImports -SkipInput -NamedPipe
    $ordinaryPipe = New-NativeFixture 'desktop-ipc.exe' 'Desktop Utility' '' -InputImports -NamedPipe
    foreach ($index in 1..40) {
        [IO.File]::Copy($otherInput,(Join-Path $downloads ('coverage-{0:D2}.exe' -f $index)))
    }
    $largeExe = Join-Path $downloads 'zz-large-portable.exe'
    $original = [IO.File]::ReadAllBytes($inputExe)
    [Array]::Copy([BitConverter]::GetBytes([int]20MB),0,$original,452,4)
    [Array]::Copy([BitConverter]::GetBytes([int]0x1000),0,$original,168,4)
    [Array]::Copy([byte[]](0x48,0x8D,0x05),0,$original,512,3)
    [Array]::Copy([BitConverter]::GetBytes([int](0x2040-0x1007)),0,$original,515,4)
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('AimAssist'),0,$original,832,9)
    $largeStream = [IO.File]::Create($largeExe)
    try {
        $largeStream.Write($original,0,768)
        $largeStream.Position = 20MB
        $largeStream.Write($original,768,512)
    } finally { $largeStream.Dispose() }
    $eventExe = Join-Path $workspace 'event-source.exe'
    [IO.File]::Copy($inputExe,$eventExe)
    $nativeHash = (Get-FileHash -LiteralPath $native).Hash
    $first = Join-Path $mods 'session-tool.exe'
    $copy = Join-Path $mods 'session-copy.exe'
    [IO.File]::WriteAllText($first,'Harmless executable-name fixture')
    [IO.File]::Copy($first,$copy)
    [IO.File]::WriteAllText((Join-Path $downloads 'Vape Lite.exe'),'Harmless name fixture')
    [IO.File]::WriteAllBytes((Join-Path $downloads 'Vape V4.exe'),[byte[]](77,90,0,0))
    [IO.File]::Copy((Join-Path $env:WINDIR 'System32/cmd.exe'),(Join-Path $downloads 'Slinky Client.exe'))
    Set-Content -LiteralPath $first -Stream Zone.Identifier -Value @(
        '[ZoneTransfer]','ZoneId=3','HostUrl=https://cdn.modrinth.com/file?token=zone-fixture-secret',
        'ReferrerUrl=https://modrinth.com/mod/example'
    )
    $streamFixture = [byte[]](@(0x50,0x4B,0x05,0x06) + [byte[]]::new(18))
    $streamWrite = @{ LiteralPath=$first; Stream='fixture-archive'; Value=$streamFixture }
    if ($PSVersionTable.PSEdition -eq 'Desktop') { $streamWrite.Encoding = 'Byte' }
    else { $streamWrite.AsByteStream = $true }
    Set-Content @streamWrite
    $benignJar = Join-Path $mods 'neutral-stream-fixture.jar'
    [IO.File]::WriteAllBytes($benignJar, $streamFixture)
    $streamWrite.LiteralPath = $benignJar
    $streamWrite.Stream = 'neutral-archive-stream'
    Set-Content @streamWrite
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
            '[12:03:02] [Render thread/WARN]: Disconnected from server: You are banned from this server.',
            '[12:04:00] [Render thread/INFO]: Setting user: JsonBanIgn',
            '[12:04:01] [Render thread/INFO]: Connecting to json-fixture.example, 25565',
            '[12:04:02] [Render thread/WARN]: Disconnect reason: {"translate":"multiplayer.disconnect.banned.reason","with":[{"text":"Combat fixture\nDuration: 2 days","clickEvent":{"action":"run_command","value":"/fixture_hidden_action"}}]}',
            '[12:04:10] [Render thread/INFO]: Connecting to json-whitelist.example, 25565',
            '[12:04:11] [Render thread/WARN]: Disconnect reason: {"text":"You are not whitelisted","hoverEvent":{"value":{"text":"You have been banned from this server."}}}',
            '[12:04:20] [Render thread/INFO]: Connecting to json-malformed.example, 25565',
            '[12:04:21] [Render thread/WARN]: Disconnect reason: {"text":"You have been banned from this server."'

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
    $now = Get-Date
    $clock = $now.AddTicks(-($now.Ticks % [TimeSpan]::TicksPerSecond))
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
    $gameTwoGuid = '{02200000-0000-4000-8000-000000000002}'
    $gameThreeGuid = '{03300000-0000-4000-8000-000000000003}'
    $ipcGuid = '{04400000-0000-4000-8000-000000000004}'
    $priorIpcGuid = '{05500000-0000-4000-8000-000000000005}'
    $differentIpcGuid = '{06600000-0000-4000-8000-000000000006}'
    $ipcHash = (Get-FileHash -LiteralPath $pipeMacro -Algorithm SHA256).Hash
    $intervalPath = Join-Path $workspace 'module-intervals.csv'
    $from = $clock.AddMinutes(-8).ToUniversalTime().ToString('o')
    $expired = $clock.AddSeconds(-450).ToUniversalTime().ToString('o')
    $until = $clock.AddMinutes(-5).ToUniversalTime().ToString('o')
    [IO.File]::WriteAllLines($intervalPath,@('ProcessGuid,Path,From,Until,BaseAddress,ImageSize',
        "$gameThreeGuid,$native,$from,$until,0x1000,0x1000",
        "$gameThreeGuid,$nativeCopy,$from,$expired,0x1000,0x1000",
        "$gameTwoGuid,$native,$from,$until,0x2000,0x1000",
        "$gameTwoGuid,$nativeCopy,$from,$until,0x2000,0x1000"))
    $fixtures = @(
        @{Id=1; Offset=-30; Image=$java; ProcessGuid='{game-one}'; ProcessId='170'; CommandLine='javaw.exe net.minecraft.client.main.Main'},
        @{Id=5; Offset=-12; Image=$java; ProcessGuid='{game-one}'; ProcessId='170'},
        @{Id=1; Offset=-10; Image=$java; ProcessGuid=$gameTwoGuid; ProcessId='170'; CommandLine='javaw.exe net.minecraft.client.main.Main'},
        @{Id=5; Offset=-2;  Image=$java; ProcessGuid=$gameTwoGuid; ProcessId='170'},
        @{Id=1; Offset=-9;  Image=$java; ProcessGuid=$gameThreeGuid; ProcessId='171'; CommandLine='javaw.exe net.minecraft.client.main.Main'},
        @{Id=5; Offset=-4;  Image=$java; ProcessGuid=$gameThreeGuid; ProcessId='171'},
        @{Id=7; Offset=-7; Image=$java; ImageLoaded=$native; ProcessGuid=$gameThreeGuid; Hashes="SHA256=$nativeHash"; RecordId=7101},
        @{Id=8; Offset=-7; TargetImage=$java; TargetProcessGuid=$gameThreeGuid; SourceImage='C:\Fixtures\review-source.exe'; SourceProcessGuid='{native-source}'; StartModule=$native; StartAddress='0x1234'; RecordId=8101},
        @{Id=8; Offset=-6; TargetImage=$java; TargetProcessGuid=$gameTwoGuid; SourceImage='C:\Fixtures\unknown-source.exe'; StartAddress='0x2345'; RecordId=8102},
        @{Id=8; Offset=-3; TargetImage=$java; TargetProcessGuid=$gameThreeGuid; SourceImage='C:\Fixtures\stale-source.exe'; StartModule=$native; RecordId=8103},
        @{Id=8; Offset=-5; TargetImage=$java; TargetProcessGuid=$gameThreeGuid; SourceImage='C:\Fixtures\exclusive-end-source.exe'; StartAddress='0x1234'; RecordId=8104},
        @{Id=7; Offset=-8; Image=$java; ImageLoaded=$nativeCopy; ProcessGuid=$gameTwoGuid; Hashes=('SHA256=' + ('A' * 64)); RecordId=7102},
        @{Id=10; Offset=-6; TargetImage=$java; TargetProcessGuid=$gameTwoGuid; SourceImage='C:\Fixtures\ordinary-observer.exe'; RecordId=10101},
        @{Id=10; Offset=-6; TargetImage=$java; TargetProcessGuid=$gameTwoGuid; SourceImage=$eventExe; SourceProcessGuid='{fixture-input-source}'; RecordId=10102},
        @{Id=1; Offset=-8; Image=$pipeMacro; ProcessGuid=$ipcGuid; ProcessId='186'; Hashes="SHA256=$ipcHash"; RecordId=19501},
        @{Id=5; Offset=-5; Image=$pipeMacro; ProcessGuid=$ipcGuid; ProcessId='186'},
        @{Id=17; Offset=-7; Image=$pipeMacro; ProcessGuid=$ipcGuid; ProcessId='186'; RecordId=19502},
        @{Id=18; Offset=-6; Image=$pipeMacro; ProcessGuid=$ipcGuid; ProcessId='186'; RecordId=19503},
        @{Id=18; Offset=-4; Image=$pipeMacro; ProcessGuid=$ipcGuid; ProcessId='186'; RecordId=19504},
        @{Id=18; Offset=-6; Image=$pipeMacro; ProcessGuid=$differentIpcGuid; ProcessId='186'; RecordId=19505},
        @{Id=1; Offset=-11; Image=$pipeMacro; ProcessGuid=$priorIpcGuid; ProcessId='185'; Hashes="SHA256=$ipcHash"; RecordId=19506},
        @{Id=5; Offset=-10.5; Image=$pipeMacro; ProcessGuid=$priorIpcGuid; ProcessId='185'},
        @{Id=1; Offset=-7; Image=$pipeMacro; ProcessGuid=$differentIpcGuid; ProcessId='186'; Hashes=('SHA256=' + ('A' * 64)); RecordId=19507},
        @{Id=1; Offset=-6; Image='C:\Fixtures\AutoHotkey64.exe'; ProcessGuid='{macro-in-match}'; ProcessId='189'; CommandLine='AutoHotkey64.exe real-keyboard.ahk'; CurrentDirectory=$macros; RecordId=19508},
        @{Id=1; Offset=-2; Image='C:\Fixtures\AutoHotkey64.exe'; ProcessGuid='{macro-session-end}'; ProcessId='190'; CommandLine='AutoHotkey64.exe real-clicks.ahk'; CurrentDirectory=$macros; RecordId=19509},
        @{Id=1; Offset=-6; Image='C:\Fixtures\AutoHotkey64.exe'; ProcessGuid='{macro-validation}'; ProcessId='191'; CommandLine='AutoHotkey64.exe /validate legacy-send.ahk'; CurrentDirectory=$macros; RecordId=19510},
        @{Id=1; Offset=-8;  Image=$first; ProcessGuid='{tool}'; ProcessId='180'; Hashes="SHA256=$sha"},
        @{Id=5; Offset=-5;  Image=$first; ProcessGuid='{tool}'; ProcessId='180'},
        @{Id=1; Offset=-7;  Image='C:\Fixtures\AutoClicker.exe'; ProcessGuid='{unbounded}'; ProcessId='181'},
        @{Id=1; Offset=-50; Image='C:\Fixtures\TinyTask.exe'; ProcessGuid='{disjoint}'; ProcessId='182'},
        @{Id=5; Offset=-40; Image='C:\Fixtures\TinyTask.exe'; ProcessGuid='{disjoint}'; ProcessId='182'}
        )
    function Get-WinEvent {
        param($FilterHashtable,$MaxEvents,$ErrorAction)
    if ($FilterHashtable.LogName -eq 'Microsoft-Windows-TaskScheduler/Operational') {
        foreach ($fixtureTaskName in '\Fixture\ScanTask','\Fixture\Unrelated') {
            $xml = '<Event><EventData><Data Name="TaskName">' + $fixtureTaskName +
                '</Data><Data Name="ActionName">' + [Security.SecurityElement]::Escape($first) + '</Data></EventData></Event>'
            $record = [pscustomobject]@{ Id=200; TimeCreated=$clock.AddMinutes(-25); Xml=$xml }
            $record | Add-Member ScriptMethod ToXml { $this.Xml } -PassThru
        }
        return
    }
    if ($FilterHashtable.LogName -eq 'System' -and 41 -in $FilterHashtable.Id) {
        [pscustomobject]@{ Id=41; TimeCreated=$clock.AddMinutes(-30); ProviderName='Microsoft-Windows-Kernel-Power' }
        [pscustomobject]@{ Id=41; TimeCreated=$clock.AddMinutes(-30); ProviderName='Fixture unrelated provider' }
        return
    }
    if ($FilterHashtable.LogName -in 'Application','Microsoft-Windows-Partition/Diagnostic') {
        $fixtureEvents = if ($FilterHashtable.LogName -eq 'Application') {
            @{ Id=1000; Data='<Data Name="AppName">javaw.exe</Data>' }
            @{ Id=1000; Data='<Data Name="AppName">other.exe</Data>' }
        } else {
            @{ Id=1006; Data='<Data Name="ParentId">USBSTOR\Fixture</Data><Data Name="Capacity">0</Data>' }
            @{ Id=1006; Data='<Data Name="ParentId">USBSTOR\Fixture</Data><Data Name="Capacity">50000</Data>' }
            @{ Id=1006; Data='<Data Name="ParentId">USBSTOR\Unrelated</Data><Data Name="Capacity">0</Data>' }
        }
        foreach ($fixture in $fixtureEvents) {
            $record = [pscustomobject]@{ Id=$fixture.Id; TimeCreated=$clock.AddMinutes(-25); Xml='<Event><EventData>' + $fixture.Data + '</EventData></Event>' }
            $record | Add-Member ScriptMethod ToXml { $this.Xml } -PassThru
        }
        return
    }
    if ($FilterHashtable.LogName -eq 'Security' -and (4698 -in $FilterHashtable.Id -or 4657 -in $FilterHashtable.Id)) {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        try { $sid = $identity.User.Value } finally { $identity.Dispose() }
        $key = '\REGISTRY\MACHINE\SYSTEM\ControlSet001\Services\bam\State\UserSettings\' + $sid
        $escaped = [Security.SecurityElement]::Escape($first)
        foreach ($fixture in @(
            @{Id=4698; RecordId=7401; Name='\Fixture\DeletedTask'; Field='TaskContent'; Command=$first}
            @{Id=4702; RecordId=7402; Name='\Fixture\ChangedTask'; Field='TaskContentNew'; Command=$first}
            @{Id=4702; RecordId=7403; Name='\Fixture\UnrelatedUpdate'; Field='TaskContentNew'; Command='C:\Fixtures\ordinary.exe'}
            @{Id=4702; RecordId=7407; Name='\Fixture\MacroTask'; Field='TaskContentNew'; Command='AutoHotkey.exe'; Argument=('"'+(Join-Path $macros 'real-keyboard.ahk')+'"')}
        )) {
            if ($fixture.Id -notin $FilterHashtable.Id) { continue }
            $command = [Security.SecurityElement]::Escape($fixture.Command)
            $argument = if ($fixture.Argument) { $fixture.Argument } else { 'ignored-task-secret' }
            $taskContent = '<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><Actions><Exec><Command>' +
                $command + '</Command><Arguments>' + [Security.SecurityElement]::Escape($argument) + '</Arguments></Exec></Actions></Task>'
            $xml = '<Event><EventData><Data Name="TaskName">' + $fixture.Name + '</Data><Data Name="' + $fixture.Field + '">' +
                [Security.SecurityElement]::Escape($taskContent) + '</Data></EventData></Event>'
            $record = [pscustomobject]@{ Id=$fixture.Id; TimeCreated=$clock.AddMinutes(-12); RecordId=$fixture.RecordId; Xml=$xml }
            $record | Add-Member ScriptMethod ToXml { $this.Xml } -PassThru
        }
        if (4657 -in $FilterHashtable.Id) {
            foreach ($row in @(
                @{Key=$key; Op='%%1906'; RecordId=7404}
                @{Key=$key+'0'; Op='%%1906'; RecordId=7405}
                @{Key=$key; Op='%%1905'; RecordId=7406}
            )) {
                $xml = '<Event><EventData><Data Name="ObjectName">' + $row.Key + '</Data><Data Name="ObjectValueName">' +
                    $escaped + '</Data><Data Name="OperationType">' + $row.Op + '</Data></EventData></Event>'
                $record = [pscustomobject]@{ Id=4657; TimeCreated=$clock.AddMinutes(-9); RecordId=$row.RecordId; Xml=$xml }
                $record | Add-Member ScriptMethod ToXml { $this.Xml } -PassThru
            }
        }
        return
    }
    if ($FilterHashtable.LogName -ne 'Microsoft-Windows-Sysmon/Operational') { return }
    foreach ($fixture in $fixtures) {
            if ($fixture.Id -notin $FilterHashtable.Id) { continue }
            $fields = @(
                foreach ($key in ($fixture.Keys | Where-Object { $_ -notin 'Id','Offset' })) {
                    '<Data Name="' + $key + '">' + [Security.SecurityElement]::Escape([string]$fixture[$key]) + '</Data>'
                }
            )
            $record = [pscustomobject]@{ Id=$fixture.Id; TimeCreated=$clock.AddMinutes($fixture.Offset); RecordId=$fixture.RecordId; Xml='<Event><EventData>' + ($fields -join '') + '</EventData></Event>' }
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
        } elseif ($ClassName -eq 'Win32_DiskDrive') {
            [pscustomobject]@{ PNPDeviceID='USBSTOR\Fixture' }
        }
    }
    function Get-CimAssociatedInstance {
        param($InputObject,$Association,$ErrorAction)
        if ($Association -eq 'Win32_DiskDriveToDiskPartition') { return [pscustomobject]@{ Name='Fixture partition' } }
        [pscustomobject]@{ DeviceID=$first.Substring(0,2); VolumeSerialNumber='FEEDCAFE' }
    }
    function Get-ScheduledTask {
        param($ErrorAction)
        [pscustomobject]@{ TaskPath='\Fixture\'; TaskName='ScanTask'; State='Ready'; Actions=@([pscustomobject]@{ Execute=$first; Arguments='' }) }
        [pscustomobject]@{ TaskPath='\Fixture\'; TaskName='Unrelated'; State='Ready'; Actions=@([pscustomobject]@{ Execute='C:\Windows\System32\cmd.exe'; Arguments='/c echo normal' }) }
    }
    $srumPath = Join-Path $workspace 'fixture-srum.csv'
    @(
        @{ AppId=$first; EventTimestamp=(Get-Date).AddMinutes(-2).ToUniversalTime().ToString('o') }
        @{ AppId=$first; EventTimestamp=(Get-Date).AddMinutes(-1).ToFileTimeUtc() }
        @{ AppId=$first; EventTimestamp=(Get-Date).AddDays(-40).ToUniversalTime().ToString('o') }
        @{ AppId='C:\Fixtures\unrelated-srum.exe'; EventTimestamp=(Get-Date).ToUniversalTime().ToString('o') }
    ) | ForEach-Object { [pscustomobject]$_ } | Export-Csv -LiteralPath $srumPath -NoTypeInformation
    & $scanner -Combined -MinecraftDirectory $game -DownloadsDirectory $downloads -NoDecompile -NoBamPrompt -NoPrefetchPrompt -CheatCatalog $catalog -AmcacheCsv $amcachePath -SrumCsv $srumPath -FileHistoryCsv $fileHistoryPath -NativeModuleHistory $intervalPath -WriteReportManifest -WriteTimelineCsv -LiveWatchSeconds 5
    $reportPath = Get-FixtureReportLog $downloads
    $htmlPath = [IO.Path]::ChangeExtension($reportPath, '.html')
    $timelinePath = [IO.Path]::ChangeExtension($reportPath, '.timeline.csv')
    $report = [IO.File]::ReadAllText($reportPath)
    if ($report -notmatch 'Corsair iCUE: 2 readable XML profiles checked' -or
        $report -notmatch 'assigned-sequence\.cueprofile.*Corsair iCUE saved macro \| 2 keyboard presses \| 1 delay events \| repeat mode NoRepeat \| saved assignment G4' -or
        $report -match 'single-press\.cueprofile.*Corsair iCUE saved macro' -or
        (Get-Content -Raw -LiteralPath $htmlPath) -notmatch 'Corsair iCUE saved macro') {
        throw 'iCUE profile coverage missed an assigned sequence or included a single press as a timed macro.'
    }
    if ($report -notmatch 'SRUM: Imported SRUM CSV \| 1 relevant executable paths' -or
        $report -notmatch ('(?m)^SRUM activity \| ' + [regex]::Escape($first) + ' \| .+ \| 2 records') -or
        $report -match 'unrelated-srum\.exe' -or (Get-Content -Raw -LiteralPath $htmlPath) -notmatch 'SRUM activity') {
        throw 'SRUM activity was missing or leaked an unrelated row.'
    }
    $incidentSections = ($report -split '(?m)^Test-window timeline\r?$', 2)[0]
    foreach ($event in 'Restart after an unclean shutdown | System event 41',
        'Java application crash | javaw.exe | Application event 1000 (game attribution unknown)',
        'USB storage removal record | Related finding on mounted device:') {
        if ([regex]::Matches($incidentSections,[regex]::Escape($event)).Count -ne 1) { throw "Missing or duplicated incident evidence: $event" }
    }
    if ($report -match 'Java application crash \| other\.exe') { throw 'The incident report included unrelated identifiers or applications.' }
    foreach ($expected in 'Session executable inventory','ShimCache:','MuiCache:','RunMRU:','ShellBags:','USBSTOR:','Defender exclusions:','PowerShell history:','Browser history:','DNS cache:','USN journal deletion:') {
        if (-not $report.Contains($expected)) { throw "Missing screenshare coverage line: $expected" }
    }
    if ($report -notmatch 'Coverage gap: Live Minecraft checks|Coverage gap: Minecraft identity|Coverage gap: Live memory|Live JVM class bytes') {
        throw 'Live Minecraft coverage was neither completed nor flagged as a coverage gap.'
    }
    if ($report -match 'No running Minecraft Java client found' -and $report -notmatch 'Coverage gap: Live Minecraft checks') {
        throw 'Skipped live Minecraft checks were not flagged as a coverage gap.'
    }
    if (-not $report.Contains("Registered task | \Fixture\ScanTask | Ready | $first") -or
        -not $report.Contains("Scheduled task action started | \Fixture\ScanTask | $first | Task Scheduler event 200") -or
        $report.Contains('\Fixture\Unrelated')) { throw 'Scheduled task evidence was missed or attributed to an unrelated task.' }
    foreach ($value in "Scheduled task created | \Fixture\DeletedTask | $first | Security event 4698 | Record 7401",
        "Scheduled task updated | \Fixture\ChangedTask | $first | Security event 4702 | Record 7402",
        "BAM registry value deleted | $first | Security event 4657 | Record 7404",
        "Scheduled task updated | \Fixture\MacroTask | $(Join-Path $macros 'real-keyboard.ahk') | Security event 4702 | Record 7407",
        'Download metadata | Zone 3 | Provider: Modrinth', 'fixture-archive | 22 bytes | ZIP header in NTFS stream (review only)',
        'neutral-stream-fixture.jar | neutral-archive-stream | 22 bytes | ZIP header in NTFS stream (review only)') {
        if (-not $report.Contains($value)) { throw "Missing SS-Utils evidence: $value" }
    }
    if ($report -match 'UnrelatedUpdate|Record 740[56]|ignored-task-secret|zone-fixture-secret|cdn\.modrinth\.com/file') {
        throw 'The report included unrelated audit records or raw private metadata.'
    }
    $timelineCsv = @(Import-Csv -LiteralPath $timelinePath)
    if ($timelineCsv.Event -notcontains 'Scheduled task created' -or $timelineCsv.Event -notcontains 'BAM registry value deleted' -or
        $timelineCsv[0].TimestampUtc -notmatch 'Z$') { throw 'The optional timeline CSV lost source events or UTC timestamps.' }
    $excerpt = [regex]::Match($report,'(?s)Ticket excerpt.*?(?=\r?\nMinecraft accounts)').Value
    $overlap = [regex]::Match($report,'(?ms)^Process overlap in the test window\r?\n.*?(?=^Windows history|^Ticket excerpt|^Minecraft accounts|^Launch evidence|^Live process evidence|^Minecraft session evidence)').Value
    foreach ($value in 'F001','Overlapped Minecraft','Session overlap unknown') {
    if (-not $excerpt.Contains($value)) { throw "Missing ticket evidence $value. Fixture: $workspace" }
        }
    if ($excerpt -match '[A-Z]:\\|Loaded in Minecraft|fixture-secret') { throw 'Ticket excerpt leaked a full path or overstated the finding.' }
    foreach ($expected in 'PCA recorded launch at this path','Windows PCA (path only)') {
        if (-not $report.Contains($expected)) { throw "Missing PCA ticket evidence: $expected" }
    }
    if ($report -notmatch 'pca-only-fixture') { throw 'The PCA fixture finding was missing from the report.' }
    if ($report -notmatch 'Path-only Windows history does not prove the bytes at that path ran' -and
        $report -notmatch 'Windows PCA \(path only\)') {
        throw 'Path-only PCA history was treated as proof that the file bytes ran.'
    }
    if ($report -notmatch 'USN, MFT, \$I30, and \$LogFile recover names and some older paths\. File bytes are not recovered') {
        throw 'Deleted-file coverage did not keep byte recovery unavailable.'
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
    if ($report -notmatch '(?m)^Windows live watch\r?\n[-]+\r?\n' -or
        $report -notmatch '(?m)^Started: .+\r?\nEnded:   .+$' -or $report -match '(?m)^Watch unavailable:') {
        throw 'Live watch must report its observation window even when no verified game is seen.'
    }
    $matchHtml = [IO.File]::ReadAllText($htmlPath)
    if ($matchHtml -notmatch 'id="match" tabindex="-1"><h2>Minecraft session</h2>' -or $matchHtml -match 'data-match-start|data-match-end') {
        throw 'The report must show Minecraft session evidence without asking for times.'
    }
    $matchLog = [regex]::Match($report,'(?ms)^Minecraft session evidence\r?\n.*?(?=^Scan timings|^Ticket excerpt|^Minecraft accounts|^Windows history|^Live process evidence|^Launch evidence|^Native file review)').Value
    $execution = [regex]::Match($matchLog,'(?ms)^Execution \(\d+\)\r?\n.*?(?=^Mod load)').Value
    if ($matchLog -notmatch 'Minecraft PID 170 \| Sysmon ProcessGuid' -or $execution -notmatch 'PID 186.*record 19501' -or
        $execution -notmatch 'PID 189.*real-keyboard\.ahk.*Script activation unverified.*record 19508' -or
        $execution -match '19506|19507|19509|19510|assigned-sequence\.cueprofile|timed-input\.au3') {
        throw "Session execution accepted an unproven or out-of-session macro, or missed a corroborated launch. $execution"
    }
    if ($matchLog -match 'DLL load recorded in Minecraft.*record 7101' -or
        $matchLog -notmatch 'DLL load recorded in Minecraft.*Minecraft PID 170.*record 7102') {
        throw 'The session must include the native load for its own JVM and omit the one from a different JVM.'
    }
    $matchTab = [regex]::Match($matchHtml,'(?s)<section id="match".*?</section>').Value
    if ($matchTab -notmatch '<h4>Execution \(' -or $matchTab -notmatch '<h4>Input delivery \(' -or
        $matchTab -notmatch 'Minecraft PID 170 \| Sysmon ProcessGuid' -or
        $matchTab -notmatch '<h3>File flags</h3>.*?(?s:.)*?timed-input\.au3') {
        throw 'The match tab lost the execution lifetime, input delivery category, or macro file flags.'
    }
    $ownProcess = Get-Process -Id $PID
    try {
        if ([Environment]::Is64BitProcess) {
            $startedAt = $ownProcess.StartTime.ToFileTimeUtc()
            $regions = [RainCheck.ArchiveIndicators]::CountPrivateExecutableRegions($PID,$startedAt)
            $reusedPid = [RainCheck.ArchiveIndicators]::CountPrivateExecutableRegions($PID,$startedAt-100000)
            if ($null -eq $regions -or $null -ne $reusedPid) { throw 'Live memory map sampling or identity verification failed.' }
        }
    } finally { $ownProcess.Dispose() }
    $scannerAst = [Management.Automation.Language.Parser]::ParseFile($scanner,[ref]$null,[ref]$null)
    $deltaDefinition = $scannerAst.Find({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Compare-LiveWatchSnapshot'
    },$true)
    . ([scriptblock]::Create($deltaDefinition.Extent.Text))
    $exeWatchDefinition = $scannerAst.Find({
        param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Add-LiveWatchExecutables'
    },$true)
    & {
        . ([scriptblock]::Create($exeWatchDefinition.Extent.Text))
        function Get-Process {
            param($ErrorAction)
            [pscustomobject]@{Id=100; SessionId=7; MainWindowHandle=1; Path='C:\Fixture\javaw.exe'}
            [pscustomobject]@{Id=101; SessionId=7; MainWindowHandle=1; Path=$eventExe}
            [pscustomobject]@{Id=102; SessionId=8; MainWindowHandle=1; Path=$otherInput}
            [pscustomobject]@{Id=103; SessionId=7; MainWindowHandle=0; Path=$readOnlyInput}
        }
        $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $seen = [Collections.Generic.HashSet[int]]::new()
        Add-LiveWatchExecutables @{100=$true} 7 $seen $paths
        Add-LiveWatchExecutables @{100=$true} 7 $seen $paths
        if ($paths.Count -ne 1 -or -not $paths.Contains($eventExe) -or $seen.Count -ne 1) {
            throw 'Live watch did not restrict executable selection to visible applications in its own session.'
        }
    }
    $watchDeltas = @(Compare-LiveWatchSnapshot @{ 'same.dll'=24; 'removed.dll'=32; 'moved.dll'=48 } @{ 'same.dll'=24; 'moved.dll'=64; 'added.dll'=80 } $true)
    if ($watchDeltas.Count -ne 3 -or $watchDeltas.Action -notcontains 'DLL mapping address changed' -or
        @($watchDeltas | Where-Object Native).Count -ne 2 -or $watchDeltas.Path -contains 'same.dll') {
        throw 'Live watch did not distinguish stable, newly mapped, changed, and removed DLLs.'
    }
    $modDeltas = @(Compare-LiveWatchSnapshot @{ 'old.jar'='7:1'; 'edit.jar'='8:1' } @{ 'old.jar.disabled'='7:2'; 'edit.jar'='9:1' } $false)
    if ($modDeltas.Count -ne 3 -or $modDeltas.Action -notcontains 'Archive metadata changed') {
        throw 'Live watch missed archive changes.'
    }
    & {
        foreach ($name in 'Invoke-LiveWatch','Add-LiveWatchObservation') {
            $definition = $scannerAst.Find({
                param($node)
                $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq $name
            },$true)
            . ([scriptblock]::Create($definition.Extent.Text))
        }
        $fixtureWatch = @{ Poll=0; Time=Get-Date }
        function Get-LiveWatchInstances {
            $fixtureWatch.Poll++
            if ($fixtureWatch.Poll -eq 2) { [pscustomobject]@{ Pid=500; Start=$fixtureWatch.Time } }
            if ($fixtureWatch.Poll -ge 3) { [pscustomobject]@{ Pid=501; Start=$fixtureWatch.Time.AddSeconds(1) } }
        }
        function Get-LiveWatchSample($GamePid,$Instance) {
            if ($GamePid -eq 500 -and $fixtureWatch.Poll -ge 3) { return @{ Stopped='Minecraft exited' } }
            $modules = @{}
            if ($fixtureWatch.Poll -ge 4) { $modules['C:\Fixture\later.dll'] = 1 }
            @{ 'Loaded DLL list'=$modules; 'Mods folder'=@{}; Memory=0 }
        }
        function Add-LiveWatchExecutables {}
        function Start-Sleep {}
        $finish = [Threading.ManualResetEventSlim]::new($false)
        $native = [Collections.Generic.HashSet[string]]::new()
        $executables = [Collections.Generic.HashSet[string]]::new()
        function Get-Date {
            if ($fixtureWatch.Poll -ge 4) { $finish.Set() }
            Microsoft.PowerShell.Utility\Get-Date
        }
        try { $watch = Invoke-LiveWatch 0 $finish $native $executables }
        finally { $finish.Dispose() }
        if ($watch.Processes.Count -ne 2 -or $watch.Processes[0].EndReason -ne 'Minecraft exited' -or
            $watch.Processes[1].Samples -ne 2 -or $watch.Changes -ne 1 -or -not $native.Contains('C:\Fixture\later.dll')) {
            throw 'Live watch did not discover a late-starting Minecraft JVM and keep watching after relaunch.'
        }
    }
    $driveSource = $scannerAst.Find({
        param($node)
        $node -is [Management.Automation.Language.StringConstantExpressionAst] -and
            $node.Value.Contains('public sealed class DriveSearch')
    },$true)
    if (-not ('RainCheck.DriveSearch' -as [type])) { Add-Type -TypeDefinition $driveSource.Value }
    $driveFixture = Join-Path $workspace ('drive-fixture-' + [char]0x6D4B)
    $driveGame = Join-Path $driveFixture '.minecraft'
    foreach ($name in 'mods','logs','unrelated') { [void][IO.Directory]::CreateDirectory((Join-Path $driveGame $name)) }
    $fixtureMacro = Join-Path $driveGame 'unrelated\sequence.AHK2'
    $fixtureArchive = Join-Path $driveGame 'mods\FixtureClient.jar.disabled'
    $fixtureNative = Join-Path $driveGame 'unrelated\FixtureTool.EXE'
    $fixtureSize = Join-Path $driveGame 'unrelated\neutral.bin'
    foreach ($file in $fixtureMacro,$fixtureArchive,$fixtureNative) { [IO.File]::WriteAllBytes($file,[byte[]]@(1,2,3)) }
    [IO.File]::WriteAllBytes($fixtureSize,[byte[]]::new(17))
    $driveSearch = [RainCheck.DriveSearch]::new()
    $driveSearch.IncludeModFolders = $true
    $driveSearch.SetClientFilters([long[]]@(17),'^fixturetool$','^fixtureclient\.jar\.disabled$')
    $null = $driveSearch.Start([string[]]@($driveFixture)).GetAwaiter().GetResult()
    if ($driveSearch.Completed -ne 1 -or $driveSearch.ReadFailures[$driveFixture] -ne 0 -or
        $driveSearch.Visited -ne 5 -or $driveSearch.Progress[$driveFixture].Folders -ne 5 -or
        $driveSearch.Progress[$driveFixture].Bytes -ne 26 -or
        $fixtureMacro -notin $driveSearch.AutoHotkey -or
        @($driveSearch.ClientFiles).Count -ne 3 -or
        $fixtureArchive -notin $driveSearch.ClientFiles -or $fixtureNative -notin $driveSearch.ClientFiles -or
        $fixtureSize -notin $driveSearch.ClientFiles -or (Join-Path $driveGame 'logs') -notin $driveSearch.Logs) {
        throw 'Windows drive discovery lost an archive, executable, macro, game log, or progress counter.'
    }
    $cappedSearch = [RainCheck.DriveSearch]::new()
    $cappedSearch.IncludeModFolders = $true
    $cappedSearch.SetClientFilters([long[]]@(17),'^fixturetool$','^fixtureclient\.jar\.disabled$')
    $cappedSearch.MacroFilesFound = 4096
    $cappedSearch.ClientFilesFound = 4096
    $null = $cappedSearch.Start([string[]]@($driveFixture)).GetAwaiter().GetResult()
    if ($cappedSearch.MacroFilesFound -ne 4097 -or $cappedSearch.ClientFilesFound -ne 4097 -or
        $cappedSearch.AutoHotkey.Count -or $cappedSearch.ClientFiles.Count -or
        $cappedSearch.Visited -ne $driveSearch.Visited -or (Join-Path $driveGame 'logs') -notin $cappedSearch.Logs) {
        throw 'Drive traversal or coverage changed when candidate caps were reached.'
    }
    $journalSource = $scannerAst.Find({
        param($node)
        $node -is [Management.Automation.Language.StringConstantExpressionAst] -and
            $node.Value.Contains('public static class NtfsHistory')
    },$true)
    if (-not ('RainCheck.NtfsHistory' -as [type])) { Add-Type -TypeDefinition $journalSource.Value }
    $parseJournalRecord = [RainCheck.NtfsHistory].GetMethod('Parse',[Reflection.BindingFlags]'NonPublic,Static')
    $entryName = [Text.Encoding]::Unicode.GetBytes('Prefetch')
    $journalRecord = [byte[]]::new(60+$entryName.Length)
    [Array]::Copy([BitConverter]::GetBytes([uint16]2),0,$journalRecord,4,2)
    [Array]::Copy([BitConverter]::GetBytes([uint64]12345),0,$journalRecord,8,8)
    [Array]::Copy([BitConverter]::GetBytes($clock.ToFileTimeUtc()),0,$journalRecord,32,8)
    [Array]::Copy([BitConverter]::GetBytes([uint32]0x800),0,$journalRecord,40,4)
    [Array]::Copy([BitConverter]::GetBytes([uint32]16),0,$journalRecord,52,4)
    [Array]::Copy([BitConverter]::GetBytes([uint16]$entryName.Length),0,$journalRecord,56,2)
    [Array]::Copy([BitConverter]::GetBytes([uint16]60),0,$journalRecord,58,2)
    [Array]::Copy($entryName,0,$journalRecord,60,$entryName.Length)
    $arguments = @($journalRecord,0,$journalRecord.Length,$clock.ToUniversalTime().AddMinutes(-1))
    $aclEvent = $parseJournalRecord.Invoke($null,$arguments)
    if ($aclEvent.Action -ne 'Security descriptor changed' -or -not $aclEvent.Directory -or $aclEvent.FileId -ne 12345) {
        throw 'Prefetch directory security-change parsing lost the event type or directory identity.'
    }
    [Array]::Copy([BitConverter]::GetBytes([uint32]0x200),0,$journalRecord,40,4)
    if ($parseJournalRecord.Invoke($null,$arguments)) { throw 'An unrelated directory deletion became a file finding.' }
    $journalType = [RainCheck.NtfsHistory+Entry]
    $anchors = [Collections.Generic.Dictionary[uint64,string]]::new()
    $anchors.Add(5,'T:\')
    $anchors.Add(10,'T:\New Instance')
    $anchors.Add(20,'T:\New Instance\mods')
    $older = $journalType::new()
    $older.HasFileId = $true; $older.ParentId = 20; $older.Usn = 90; $older.Name = 'old-mod.jar'
    $later = $journalType::new()
    $later.HasFileId = $true; $later.ParentId = 20; $later.Usn = 130; $later.Name = 'new-mod.jar'
    $deleted = $journalType::new()
    $deleted.HasFileId = $true; $deleted.ParentId = 31; $deleted.Usn = 85; $deleted.Name = 'retained.jar'
    $unsupported = $journalType::new()
    $unsupported.ParentId = 20; $unsupported.Usn = 85; $unsupported.Name = 'unknown.jar'
    $ambiguous = $journalType::new()
    $ambiguous.HasFileId = $true; $ambiguous.ParentId = 20; $ambiguous.Usn = 105; $ambiguous.Name = 'between-names.jar'
    $ambiguous.Path = 'T:\New Instance\mods\between-names.jar'
    $reused = $journalType::new()
    $reused.HasFileId = $true; $reused.ParentId = ([uint64]1 -shl 48) + 20; $reused.Usn = 85; $reused.Name = 'different-parent.jar'
    function New-JournalDirectory([uint64]$Id,[uint64]$Parent,[long]$Usn,[uint32]$Reason,[string]$Name) {
        $row = $journalType::new()
        $row.Directory = $true; $row.HasFileId = $true; $row.FileId = $Id
        $row.ParentId = $Parent; $row.Usn = $Usn; $row.Reason = $Reason; $row.Name = $Name
        $row
    }
    $directories = @(
        (New-JournalDirectory 10 5 100 0x1000 'Old Instance')
        (New-JournalDirectory 10 5 110 0x2000 'New Instance')
        (New-JournalDirectory 31 20 95 0x200 'retired')
    )
    [RainCheck.NtfsHistory]::ReconstructHistoricalPaths(@($older,$later,$deleted,$unsupported,$ambiguous,$reused),$directories,$anchors)
    if ($older.Path -ne 'T:\Old Instance\mods\old-mod.jar' -or $later.Path -ne 'T:\New Instance\mods\new-mod.jar' -or
        $deleted.Path -ne 'T:\Old Instance\mods\retired\retained.jar' -or ($unsupported.Path -or $ambiguous.Path -or $reused.Path) -or -not $older.HistoricalPath) {
        throw 'NTFS reconstruction lost a supported path or attributed an unsupported, ambiguous, or reused parent.'
    }
    $nativeBlock = [regex]::Match($report,'(?ms)^Native file review\r?\n.*?(?=^Minecraft native runtime evidence)').Value
    $runtimeBlock = [regex]::Match($report,'(?ms)^Minecraft native runtime evidence\r?\n.*?(?=^Process overlap)').Value
    foreach ($value in $native,$nativeCopy,'AimAssist | 0x300','AutoClicker | 0x336','UTF-16LE, constant XOR','Decoded x64 entry-block reference at file offset 0x200',$possibleNative,'Possible x64 code reference at file offset 0x200',$unwindNative,'SilentAim | 0x300 | .rdata | ASCII | Decoded x64 entry-block reference at file offset 0x200') {
        if (-not $nativeBlock.Contains($value)) { throw "Missing native review evidence $value. $nativeBlock" }
    }
    if (-not $nativeBlock.Contains("$largeExe | Review: Aim assist, Possible Minecraft input automation") -or
        $nativeBlock -notmatch 'AimAssist \| 0x1400040 .*x64 entry-block reference at file offset 0x200' -or
        $nativeBlock -notmatch 'Partial PE section sample. Full-file SHA-256 and signature were skipped' -or
        $nativeBlock -notmatch 'External executable candidates \| PE files inspected: [4-9][0-9] .*Section samples: [1-9]') {
        throw "Large executable sampling or raised candidate coverage failed. $nativeBlock"
    }
    foreach ($value in 'Image load recorded | Minecraft PID 171','Record 7101','Sysmon event 8 | Record 8101','Same module path independently listed by Sysmon event 7 | Record 7101',
        'Start module lacks a unique corroborating load record','Current file SHA-256 differs from the recorded load',
        "Address in supplied module interval: $native + 0x234 | CSV row 1",'Address matches several supplied module intervals','No supplied module interval covers this process and start address at the recorded time.') {
        if (-not $runtimeBlock.Contains($value)) { throw "Missing runtime evidence $value. $runtimeBlock" }
    }
    foreach ($path in $inputExe,$inputBlob,$downloadExe,$eventExe) {
        if (-not $nativeBlock.Contains("$path | Review: Possible Minecraft input automation")) {
            throw "Automatic executable review missed $path. $nativeBlock"
        }
    }
    $pipeEvidence = 'Evidence: Named-pipe imports in the same executable: CallNamedPipeW'
    if (-not $nativeBlock.Contains("$pipeMacro | Review: Possible Minecraft input automation with named-pipe IPC") -or
        -not $nativeBlock.Contains($pipeEvidence) -or $nativeBlock.Contains($pipeWithoutInput) -or $nativeBlock.Contains($ordinaryPipe)) {
        throw "Named-pipe input evidence was missed or attributed to a benign fixture. $nativeBlock"
    }
    $confirmedIpcEvidence = @(
        'Execution verified by matching SHA-256 and path | Sysmon event 1, record 19501 | PID 186'
        'Timing: Execution within the observed lifetime of Minecraft PID 171'
        'Named pipe created by the same process | Sysmon event 17, record 19502'
        'Named pipe connected by the same process | Sysmon event 18, record 19503'
        'Execution verified by matching SHA-256 and path | Sysmon event 1, record 19506 | PID 185'
        'Timing: Launch within five minutes before Minecraft PID 171'
        'Input delivery to Minecraft: Unverified.'
    )
    foreach ($line in $confirmedIpcEvidence) {
        if (-not $nativeBlock.Contains($line)) { throw "Missing IPC runtime evidence: $line" }
    }
    if ($nativeBlock -match 'record 1950[457]') { throw 'An unrelated, post-exit, or hash-mismatched event was linked to IPC runtime evidence.' }
    if ($nativeBlock -notmatch 'USER32 imports SendInput, FindWindowW' -or $nativeBlock -notmatch 'Sysmon event 10 \| Record 10102' -or
        $nativeBlock.Contains($otherInput) -or $nativeBlock.Contains($readOnlyInput) -or $runtimeBlock -match '10102') {
        throw "Executable import evidence was missed or conflated with injection. $nativeBlock"
    }
    if ($nativeBlock.Contains($cleanNative) -or $nativeBlock -match 'Remote thread|Image load' -or $runtimeBlock -match '8103|10101|AimAssist|AutoClicker') {
        throw 'Native strings, runtime evidence, or unrelated events were conflated.'
    }
    $htmlReport = Get-Content -Raw -LiteralPath $htmlPath
    $overview = [regex]::Match($htmlReport,'(?s)<section id="overview".*?</section>').Value
    if ($overview -notmatch '2 SHA-256-matched launch records' -or $overview -notmatch 'Input delivery unverified\.') {
        throw 'Overview did not distinguish verified execution from unverified input delivery.'
    }
    if (-not $overview.Contains([Net.WebUtility]::HtmlEncode($pipeMacro)) -or
        -not $nativeBlock.Contains("Executable path: $pipeMacro")) {
        throw 'The executable path was lost from the launch evidence.'
    }
    if ($htmlReport -notmatch 'Possible Minecraft input automation' -or $htmlReport -notmatch '10102' -or -not $htmlReport.Contains($pipeEvidence)) {
        throw 'The HTML report omitted external executable review evidence.'
    }
    foreach ($line in $confirmedIpcEvidence) {
        if (-not $htmlReport.Contains($line)) { throw "HTML omitted IPC runtime evidence: $line" }
    }
    $manifest = [IO.Path]::ChangeExtension($reportPath, '.manifest.json')
    $verifiedReports = @(& $scanner -VerifyReportManifest $manifest)
    if (@($verifiedReports -match '^Verified SHA-256').Count -ne 2) { throw 'The saved report pair was not verified.' }
    $editedReportFolder = Join-Path $workspace 'edited-report'
    [void][IO.Directory]::CreateDirectory($editedReportFolder)
    foreach ($file in $reportPath,$htmlPath,$manifest) {
        [IO.File]::Copy($file,(Join-Path $editedReportFolder ([IO.Path]::GetFileName($file))))
    }
    $htmlName = [IO.Path]::GetFileName($htmlPath)
    $editedHtml = Get-Item -LiteralPath (Join-Path $editedReportFolder $htmlName)
    $editedManifest = Join-Path $editedReportFolder ([IO.Path]::GetFileName($manifest))
    $editedHtml.IsReadOnly = $false
    [IO.File]::AppendAllText($editedHtml.FullName,'fixture modification')
    $rejectedModification = $false
    try { & $scanner -VerifyReportManifest $editedManifest | Out-Null }
    catch { $rejectedModification = $_.Exception.Message -eq "SHA-256 mismatch: $htmlName" }
    if (-not $rejectedModification) { throw 'The verifier did not detect a modified HTML report.' }
    $nativeHtml = Get-Content -LiteralPath $htmlPath -Raw
    $timelineHref = [uri]::EscapeDataString([IO.Path]::GetFileName($timelinePath))
    if (-not $nativeHtml.Contains(('href="{0}"' -f $timelineHref))) { throw 'The HTML live watch did not link to the saved timeline CSV.' }
    if ($nativeHtml -notmatch 'id="native"' -or $nativeHtml -notmatch 'id="runtime"' -or $nativeHtml -notmatch 'id="watch"') {
        throw 'The HTML report does not expose separate native and runtime sections.'
    }
    $renamedBlob = Join-Path $mods 'extension-changed.dat'
    [IO.File]::Copy($native,$renamedBlob)
    $priorLog = Join-Path $workspace 'previous-findings.log'
    [IO.File]::WriteAllLines($priorLog,@('Rain Check','Findings that need review (1)','--------------------',
        'F001 | Review file',"  Path: $native","  Scan SHA-256: $nativeHash"))
    $priorDigest = (Get-FileHash -LiteralPath $priorLog).Hash
    $recheckOutput = Join-Path $downloads 'recheck'
    [void][IO.Directory]::CreateDirectory($recheckOutput)
    & $scanner -RecheckReport $priorLog -FindingId F001 -RecheckPath $renamedBlob -Offline -DownloadsDirectory $recheckOutput
    $recheckResult = Get-Content -LiteralPath (Get-FixtureReportLog $recheckOutput 'Rain Check - Native file inspection') -Raw
    if ($recheckResult -notmatch 'Identical bytes at the selected alternate path' -or $recheckResult -notmatch 'AimAssist') {
        throw 'Finding recheck lost the SHA-256 comparison or skipped static inspection.'
    }
    $replacement = Join-Path $workspace 'replacement.dat'
    [IO.File]::WriteAllText($replacement,'harmless replacement bytes')
    $changedOutput = Join-Path $downloads 'recheck-changed'
    & $scanner -RecheckReport $priorLog -FindingId F001 -RecheckPath $replacement -Offline -DownloadsDirectory $changedOutput
    $changedResult = Get-Content -LiteralPath (Get-FixtureReportLog $changedOutput 'Rain Check - Native file inspection') -Raw
    if ($changedResult -notmatch 'File contents differ from the earlier report' -or $changedResult -notmatch 'Not a supported PE image') {
        throw 'Finding recheck failed to hash a replaced native file.'
    }
    $missing = & $scanner -RecheckReport $priorLog -FindingId F001 -RecheckPath (Join-Path $workspace 'missing.dll')
    if (-not ($missing -match 'missing or inaccessible') -or (Get-FileHash -LiteralPath $priorLog).Hash -ne $priorDigest) {
        throw 'Missing-path recheck failed or the earlier report changed.'
    }
    $nativeOutput = Join-Path $downloads 'native-file'
    $stringsPath = Join-Path $workspace 'floss-review.json'
    $stringsReport = @{
        metadata=@{version='4.0.0'; sha256=$nativeHash}
        strings=@{ decoded_strings=@(@{ string='CrystalAura fixture_private_secret'; decoding_routine=4096 }) }
    }
    [IO.File]::WriteAllText($stringsPath, ($stringsReport | ConvertTo-Json -Depth 6))
    & $scanner -InspectNativeFile $renamedBlob -NativeStringsJson $stringsPath -DownloadsDirectory $nativeOutput -Offline | Out-Null
    $solo = Get-Content -LiteralPath (Get-FixtureReportLog $nativeOutput 'Rain Check - Native file inspection') -Raw
    if ($solo -notmatch 'Status: Inspected' -or $solo -notmatch 'AimAssist' -or
        $solo -notmatch 'UTF-16LE, constant XOR' -or $solo -notmatch 'Imported decoded string \| CrystalAura \| Crystal automation \| Decoder image address 0x1000' -or
        $solo -match 'Remote thread recorded|fixture_private_secret') {
        throw 'Single-file inspection lost native evidence or included unrelated runtime results.'
    }
    $stringsReport.metadata.sha256 = 'A' * 64
    [IO.File]::WriteAllText($stringsPath, ($stringsReport | ConvertTo-Json -Depth 6))
    $mismatchFolder = Join-Path $downloads 'mismatch'
    & $scanner -InspectNativeFile $renamedBlob -NativeStringsJson $stringsPath -DownloadsDirectory $mismatchFolder -Offline | Out-Null
    $mismatch = Get-Content -LiteralPath (Get-FixtureReportLog $mismatchFolder 'Rain Check - Native file inspection') -Raw
    if ($mismatch -notmatch 'declared sample SHA-256 differs' -or $mismatch -match 'CrystalAura') {
        throw 'Imported decoded strings were attributed without a matching file hash.'
    }
    $compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
    $helper = Join-Path $workspace 'test-floss.exe'
    $helperSource = Join-Path $workspace 'test-floss.cs'
    [IO.File]::WriteAllText($helperSource,@'
using System;
using System.IO;
class Fixture {
    static int Main(string[] args) {
        if (args.Length != 3 || args[0] != "-q" || args[1] != "-j") return 2;
        using (var file = File.OpenRead(args[2])) {
            if (file.ReadByte() != 'M') return 3;
            var path = args[2].Replace("\\", "\\\\");
            Console.WriteLine("{\"metadata\":{\"version\":\"v3.2.0-0-g69e8ea2\",\"file_path\":\"" + path +
                "\"},\"strings\":{\"stack_strings\":[{\"string\":\"SilentAim fixture_private_secret\",\"function\":8192}]}}");
        }
        return 0;
    }
}
'@)
    & $compiler /nologo /target:exe "/out:$helper" $helperSource
    if ($LASTEXITCODE -ne 0) { throw 'Could not compile the harmless local helper fixture.' }
    $helperHash = (Get-FileHash -LiteralPath $helper).Hash
    $deepFolder = Join-Path $downloads 'deep'
    & $scanner -InspectNativeFile $renamedBlob -NativeFlossTool $helper -NativeFlossSha256 $helperHash -DownloadsDirectory $deepFolder -Offline | Out-Null
    $deepReport = Get-Content -LiteralPath (Get-FixtureReportLog $deepFolder 'Rain Check - Native file inspection') -Raw
    if ($deepReport -notmatch 'Recovered by the verified local helper' -or
        $deepReport -notmatch 'Imported stack string \| SilentAim \| Aim assist \| Function image address 0x2000' -or
        $deepReport -match 'fixture_private_secret') { throw "Unexpected local helper results. $deepReport" }
    $rejectedFolder = Join-Path $downloads 'helper-rejected'
    & $scanner -InspectNativeFile $renamedBlob -NativeFlossTool $helper -NativeFlossSha256 ('B' * 64) -DownloadsDirectory $rejectedFolder -Offline | Out-Null
    $rejected = Get-Content -LiteralPath (Get-FixtureReportLog $rejectedFolder 'Rain Check - Native file inspection') -Raw
    if ($rejected -notmatch 'FLOSS helper SHA-256 verification failed' -or $rejected -match 'SilentAim') {
        throw 'Unverified helper output was accepted.'
    }
    $bans = [regex]::Match($report,'(?ms)^Bans\r?\n----\r?\n.*?(?=^Mods and tools)').Value
    $html = Get-Content -LiteralPath $htmlPath -Raw
    foreach ($expected in '7 ban messages across 3 logs checked', 'json-fixture.example', 'Session account: JsonBanIgn', 'Combat fixture | Duration: 2 days', 'latency-practice.example', 'Server unknown', 'Private server', 'multiplayer.disconnect.banned_ip.reason',
        'You are banned for 90 days', 'ranked-fixture.example', 'System chat notice',
        'Reason: Combat automation <fixture> | Duration: 7 days', 'Hypixel (mc.hypixel.net)', '2026-06-01-1.log.gz:4',
        'Session account: ArchiveBanIgn', '2026-06-01-1.log.gz:1', 'Session account: NameOnlyIgn', 'latest.log:11',
        'Account ambiguous | BanSecondIgn at', 'ConflictingIgn at') {
        if (-not $bans.Contains($expected)) { throw "Missing ban evidence: $expected. Ban block: $bans" }
    }
    if ($bans -match 'chat-fixture-only|fake-chat|FakeChatIgn|fixture_hidden_action|json-whitelist\.example|json-malformed\.example|fixture_private_secret|192\.168\.7\.18|not banned|Timed out|Source: [^\r\n]+debug\.log:' -or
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
    if ($report -notmatch 'timed-input\.au3' -or $report -notmatch 'AutoIt timed input indicator.*MouseClick at line 2' -or $report -match 'comment-only\.au3') {
        throw 'AutoIt input and comment filtering returned unexpected results.'
    }
    if ($report -notmatch 'JVM fatal error log.*Native frame: fixture\.dll' -or $report -match 'crash-fixture-secret') {
        throw 'The JVM crash evidence lost the native frame or exposed the command line.'
    }
    foreach ($name in 'http-client.ahk','printed-examples.ahk') {
        if ($report.Contains($name)) { throw "False AutoHotkey evidence for $name." }
    }
    if ($report -match 'Vape (?:Lite|V4)\.exe' -or $report -notmatch 'Filename lead: .*Slinky Client\.exe') {
        throw 'Expected a filename lead only for the valid PE fixture.'
    }
    $reportItem = Get-Item -LiteralPath $reportPath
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
    foreach ($name in 'Add-JavaPrefetchReferences','Add-PrefetchJarFindings','Get-LocalJavaPath','Resolve-JavaPrefetchPath','Select-PrefetchJarLeads','Add-RemovablePrefetchReference','Resolve-RemovableFinding','ConvertTo-VolumeSerial','Format-LocalTimestamp','Read-LocalShortcutTarget') {
        $definition = $scannerAst.Find({ param($node)
            $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
        },$true)
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    $linkPath = Join-Path $workspace 'session-tool.lnk'
    $shell = New-Object -ComObject WScript.Shell
    try {
        $link = $shell.CreateShortcut($linkPath)
        try {
            $link.TargetPath = $first
            $link.Save()
        } finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($link) }
    } finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell) }
    $linkBytes = [IO.File]::ReadAllBytes($linkPath)
    if ((Read-LocalShortcutTarget $linkBytes) -ne $first -or (Read-LocalShortcutTarget ([byte[]]$linkBytes[0..90]))) {
        throw 'Windows shortcut parsing missed a local target or accepted a truncated link.'
    }
    $dateCulture = [Globalization.CultureInfo]::InvariantCulture
    $prefetchJavaStats = @{ Rows=0 }
    $prefetchJarLeads = [Collections.Generic.List[string]]::new()
    $prefetchJarRefs = [Collections.Generic.List[object]]::new()
    $prefetchJarCandidates = [Collections.Generic.List[object]]::new()
    $prefetchDriveMap = @{}
    $prefetchInstanceRoots = @()
    $prefetchJarLimit = 64
    function Add-LooseClasspathClasses { param($Directory,$Instance,$ProcessId,[switch]$SkipInstanceNoise) }
    $windowsHost = $true
    $localJavaDrives = @{ 'C:\' = $true }
    $presentJar = Join-Path $mods 'present-instance.jar'
    $missingJar = Join-Path $mods 'missing-instance.jar'
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $presentArchive = [IO.Compression.ZipFile]::Open($presentJar,'Create')
    try {
        $entry = $presentArchive.CreateEntry('FixturePresent.class')
        $writer = [IO.StreamWriter]::new($entry.Open())
        try { $writer.Write('fixture') } finally { $writer.Dispose() }
    } finally { $presentArchive.Dispose() }
    $prefetchModFolders = @('C:\Games\Fixture\mods\', ($mods.TrimEnd('\') + '\'))
    $knownArchiveNames = '^FixtureClient\.jar$'
    $archiveLeadNames = '^$'
    $DownloadsDirectory = $downloads
    $desktopFolder = $null
    $files = @{}
    $suspects = @{}
    $evidenceByFile = @{}
    $signatures = @{}
    $issues = [Collections.Generic.List[string]]::new()
    $catalog = @([pscustomobject]@{ Name='Fixture Present'; Id=''; Class='FixturePresent.class'; Package=''; Resource=''; Entry='' })
    $classPathIndex = [RainCheck.ArchiveIndicators+ClassPathSelectors]::new([string[]]@('FixturePresent.class'))
    $prefetchFixture = @"
ExecutableName,SourceFilename,FilesLoaded,LastRun,ParsingError
javaw.exe,JAVAW.EXE-1234ABCD.pf,"C:\Games\other.jar, C:\Games\Doomsday-1.2.jar, C:\Games\Doomsday-1.2.jar, \DEVICE\HARDDISKVOLUME4\Downloads\Doomsday Launcher.jar, C:\Doomsday\ordinary.jar, C:\Games\NotDoomsday.jar, C:\Games\FixtureClient.jar, C:\Games\Fixture\mods\missing.jar, $presentJar, $missingJar",2026-06-01T12:30:00Z,False
notjava.exe,NOTJAVA.EXE-1234ABCD.pf,C:\Doomsday.jar,2026-06-01T12:30:00Z,False
java.exe,JAVA.EXE-1234ABCD.pf,C:\Doomsday.jar,2026-06-01T12:30:00Z,True
"@
    foreach ($row in ($prefetchFixture | ConvertFrom-Csv)) { Add-JavaPrefetchReferences $row }
    if ($prefetchJavaStats.Rows -ne 1 -or $prefetchJarLeads.Count -ne 6 -or
        $prefetchJarLeads[0] -notlike '*C:\Games\Doomsday-1.2.jar*Latest retained Java run:*JAR load time unverified from the Java run*' -or
        $prefetchJarLeads[1] -notlike '*\Downloads\Doomsday Launcher.jar*Prefetch source: JAVAW.EXE-1234ABCD.pf*' -or
        $prefetchJarLeads[2] -notlike 'Catalog filename | Path: *FixtureClient.jar*' -or
        $prefetchJarLeads[3] -notlike 'Instance JAR unavailable | Path: *missing.jar*' -or
        $prefetchJarLeads[4] -notlike "Instance JAR unavailable | Path: $missingJar*" -or
        $prefetchJarLeads[5] -notlike "Instance JAR | Path: $presentJar*") {
        throw "Incorrect Java Prefetch file references: $($prefetchJarLeads -join ', ')"
    }
    Add-PrefetchJarFindings
    $missingLead = "Prefetch lead: $missingJar"
    $missingEvidence = @($evidenceByFile[$missingLead])
    if (-not $suspects.ContainsKey($presentJar) -or
        -not $suspects.ContainsKey($missingLead) -or
        $missingEvidence -notcontains "Prefetch path: $missingJar" -or
        $missingEvidence -notcontains 'Prefetch source: JAVAW.EXE-1234ABCD.pf' -or
        ($missingEvidence -join ' ') -notmatch 'Latest retained Java run:' -or
        $missingEvidence -notcontains 'JAR load time unverified from the Java run' -or
        $missingEvidence -notcontains 'Disk inspection unavailable: the referenced JAR is missing' -or
        ($missingEvidence -join ' ') -match 'JAR loaded') {
        throw "Prefetch JAR findings lost a present archive, a missing path, or the separate Java-run fields. Present: $($suspects.ContainsKey($presentJar)). Missing: $($missingEvidence -join ' | ')"
    }
    $libraryLead = [pscustomobject]@{
        ExecutableName='javaw.exe'; SourceFilename='JAVAW.EXE-1234ABCD.pf'; ParsingError='False'; LastRun='2026-06-01T12:30:00Z'
        FilesLoaded = ((1..70 | ForEach-Object { "C:\Games\Fixture\libraries\lib$_.jar" }) + 'C:\Games\Fixture\mods\Doomsday-late.jar') -join ', '
    }
    $prefetchJarCandidates.Clear(); $prefetchJarLeads.Clear(); $prefetchJarRefs.Clear(); $prefetchJavaStats.Rows = 0
    Add-JavaPrefetchReferences $libraryLead
    if ($prefetchJarLeads.Count -ne 1 -or $prefetchJarLeads[0] -notlike '*Doomsday-late.jar*') {
        throw "Instance library JARs filled the Prefetch lead list or hid a later Doomsday JAR. $($prefetchJarLeads -join ', ')"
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
    'PASS: automatic executable review, native strings, module intervals, helper verification, session bounds, PCA tickets, inventory attribution, removable volume matches, UUID evidence, bans, macros, and Prefetch references.'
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
