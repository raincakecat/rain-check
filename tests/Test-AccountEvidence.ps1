$ErrorActionPreference = 'Stop'
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'RainCheck.ps1'
. (Join-Path $PSScriptRoot 'ReportFixture.ps1')
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('CheckerAccountTest-' + [guid]::NewGuid())
$game = Join-Path $workspace 'game'
$logs = Join-Path $game 'logs'
$downloads = Join-Path $workspace 'reports'
$mainUuid = 'aaaaaaaaaaaa4aaabaaaaaaaaaaaaaaa'
$altUuid = 'bbbbbbbbbbbb4bbbbbbbbbbbbbbbbbbb'
$cacheUuid = 'aaaaaaaaaaaa4aaabaaaaaaaaaaaaaaa'
$meteorUuid = 'cccccccccccc4ccccbcccccccccccccc'
try {
    $null = New-Item -ItemType Directory -Path $logs, $downloads, (Join-Path $game 'Impact'), (Join-Path $game 'meteor-client'), (Join-Path $game 'config')
    @(
        '[12:00:00] [main/INFO]: Setting user: MainIgn'
        '[12:00:01] [Render thread/INFO]: Connecting to account-fixture.example, 25565'
    ) + (@('[12:00:02] [Render thread/INFO]: Fixture activity') * 2005) + @(
        '[12:10:00] [Render thread/INFO]: Setting user: SwitchedIgn'
        "Date='2026-12-01 12:11:00' Thread='Render thread' -> [12:11:00] [Render thread/INFO]: Setting user: WrappedIgn"
    ) | Set-Content -LiteralPath (Join-Path $logs 'latest.log')
    @"
{"accounts":{"main":{"minecraftProfile":{"name":"MainIgn","id":"$mainUuid"},"accessToken":"launcher-fixture-secret"},"alt":{"minecraftProfile":{"name":"StoredAlt","id":"$altUuid"},"accessToken":"launcher-alt-secret"}}}
"@ | Set-Content -LiteralPath (Join-Path $game 'launcher_accounts.json')
    @"
{"authenticationDatabase":{"abc":{"username":"hidden@example.invalid","accessToken":"legacy-fixture-secret","profiles":{"$altUuid":"StoredAlt"}}}}
"@ | Set-Content -LiteralPath (Join-Path $game 'launcher_profiles.json')
    @"
[{"name":"ServerOnly","uuid":"dddddddddddd4ddddbdddddddddddddd","expiresOn":"2026-12-01 00:00:00 +0000"},{"name":"RenamedMain","uuid":"$cacheUuid","expiresOn":"2026-12-01 00:00:00 +0000"}]
"@ | Set-Content -LiteralPath (Join-Path $game 'usercache.json')
    '{"alts":[{"username":"ImpactAlt","email":"impact@example.invalid","password":"impact-fixture-secret"}]}' |
        Set-Content -LiteralPath (Join-Path $game 'Impact\alts.json')
    '{"alts":["ManagerAlt"]}' | Set-Content -LiteralPath (Join-Path $game 'config\altmanager.json')

    function Write-NbtString([IO.Stream]$Stream, [string]$Value) {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Value)
        $length = [BitConverter]::GetBytes([uint16]$bytes.Length)
        if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($length) }
        $Stream.Write($length, 0, 2)
        $Stream.Write($bytes, 0, $bytes.Length)
    }
    $raw = [IO.MemoryStream]::new()
    $raw.WriteByte(10)
    Write-NbtString $raw ''
    $raw.WriteByte(9)
    Write-NbtString $raw 'accounts'
    $raw.WriteByte(10)
    $count = [BitConverter]::GetBytes([int]1)
    if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($count) }
    $raw.Write($count, 0, 4)
    $raw.WriteByte(8); Write-NbtString $raw 'type'; Write-NbtString $raw 'Microsoft'
    $raw.WriteByte(8); Write-NbtString $raw 'name'; Write-NbtString $raw 'MeteorMain'
    $raw.WriteByte(8); Write-NbtString $raw 'token'; Write-NbtString $raw 'meteor-fixture-secret'
    $raw.WriteByte(10); Write-NbtString $raw 'cache'
    $raw.WriteByte(8); Write-NbtString $raw 'username'; Write-NbtString $raw 'MeteorMain'
    $raw.WriteByte(8); Write-NbtString $raw 'uuid'; Write-NbtString $raw $meteorUuid
    $raw.WriteByte(0)
    $raw.WriteByte(0)
    $raw.WriteByte(0)
    $gzipPath = Join-Path $game 'meteor-client\accounts.nbt'
    $outFile = [IO.File]::Create($gzipPath)
    $gzip = [IO.Compression.GZipStream]::new($outFile, [IO.Compression.CompressionMode]::Compress)
    try { $payload = $raw.ToArray(); $gzip.Write($payload, 0, $payload.Length) }
    finally { $gzip.Dispose(); $outFile.Dispose(); $raw.Dispose() }

    & $scanner -Combined -NoLiveWatch -Offline -NoDecompile -MinecraftDirectory $game -DownloadsDirectory $downloads
    $report = Get-Content -LiteralPath (Get-FixtureReportLog $downloads) -Raw
    foreach ($expected in 'MainIgn', 'StoredAlt', 'SwitchedIgn', 'WrappedIgn', 'RenamedMain', 'ImpactAlt', 'ManagerAlt', 'MeteorMain',
        'Distinct local account UUIDs:', 'Account changes recorded in a client log', 'MainIgn -> SwitchedIgn',
        'Minecraft Launcher profile listed', 'Usercache name for a local account', 'Offline Impact alt',
        'Offline AltManager profile', 'Meteor account listed') {
        if (-not $report.Contains($expected)) { throw "Missing account evidence: $expected" }
    }
    foreach ($secret in 'launcher-fixture-secret', 'launcher-alt-secret', 'legacy-fixture-secret', 'impact-fixture-secret',
        'meteor-fixture-secret', 'hidden@example.invalid', 'impact@example.invalid', 'ServerOnly',
        "Date='2026-12-01 12:11:00'") {
        if ($report.Contains($secret)) { throw "Account report leaked or over-collected: $secret" }
    }

    $crystalHome = Join-Path $workspace 'crystal-home'
    $crystalAppData = Join-Path $crystalHome 'AppData\Roaming'
    $crystalLocal = Join-Path $crystalHome 'AppData\Local'
    $crystalGame = Join-Path $crystalAppData '.minecraft'
    $crystalLogs = Join-Path $crystalAppData 'Crystal-Launcher\instances\Vanilla_1.19.2\.minecraft\logs'
    $crystalConsole = Join-Path $crystalAppData 'Crystal-Launcher\logs'
    $crystalReports = Join-Path $workspace 'crystal-reports'
    $crystalUuid = 'eeeeeeeeeeee4eeebeeeeeeeeeeeeeee'
    $otherUser = Join-Path $workspace 'OtherUser'
    $null = New-Item -ItemType Directory -Path (Join-Path $crystalGame 'logs'), $crystalLogs, $crystalConsole, $crystalReports, $crystalLocal, (Join-Path $otherUser 'AppData\Roaming\.minecraft')
    '[12:00:00] [main/INFO]: Setting user: OfficialIgn' | Set-Content -LiteralPath (Join-Path $crystalGame 'logs\latest.log')
    '{"accounts":{"other":{"minecraftProfile":{"name":"OtherUserIgn","id":"ffffffffffffffffffffffffffffffff"},"accessToken":"other-user-secret"}}}' |
        Set-Content -LiteralPath (Join-Path $otherUser 'AppData\Roaming\.minecraft\launcher_accounts.json')
    '[17:40:29] [Render thread/INFO]: Setting user: CrystalIgn' | Set-Content -LiteralPath (Join-Path $crystalLogs 'latest.log')
    @(
        "Date='2024-06-01 17:40:29' Thread='Render thread' -> [17:40:29] [Render thread/INFO]: Setting user: CrystalConsole"
        'launcher-console-secret-token'
    ) | Set-Content -LiteralPath (Join-Path $crystalConsole 'latest.log')
    @"
{"accounts":[{"minecraftProfile":{"name":"CrystalStored","id":"$crystalUuid"},"accessToken":"crystal-fixture-secret","email":"crystal@example.invalid"}]}
"@ | Set-Content -LiteralPath (Join-Path $crystalAppData 'Crystal-Launcher\accounts.json')
    $null = New-Item -ItemType Directory -Path (Join-Path $crystalAppData 'xmcl') -Force
    @"
{"users":{"OFFLINE":{"id":"OFFLINE","username":"OFFLINE","authService":"offline","profiles":{"$crystalUuid":{"id":"$crystalUuid","name":"XmclAlt"}}},"ms-user":{"id":"ms-user","username":"xmcl@example.invalid","authService":"microsoft","profiles":{"aaaaaaaaaaaa4aaabaaaaaaaaaaaaaaa":{"id":"aaaaaaaaaaaa4aaabaaaaaaaaaaaaaaa","name":"XmclMain"}}}},"clientToken":"xmcl-fixture-secret"}
"@ | Set-Content -LiteralPath (Join-Path $crystalAppData 'xmcl\user.json')

    $engine = (Get-Process -Id $PID).Path
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $engine
    $start.Arguments = "-NoProfile -ExecutionPolicy Bypass -Command `"& '$($scanner.Replace("'","''"))' -Offline -NoLiveWatch -FullScan:`$false -DownloadsDirectory '$($crystalReports.Replace("'","''"))'`""
    $start.UseShellExecute = $false
    $start.EnvironmentVariables['APPDATA'] = $crystalAppData
    $start.EnvironmentVariables['LOCALAPPDATA'] = $crystalLocal
    $start.EnvironmentVariables['USERPROFILE'] = $crystalHome
    $start.EnvironmentVariables['HOME'] = $crystalHome
    $process = [Diagnostics.Process]::Start($start)
    $process.WaitForExit()
    if ($process.ExitCode) { throw "Crystal launcher fixture scan failed with exit code $($process.ExitCode)." }
    $crystalReport = Get-Content -LiteralPath (Get-FixtureReportLog $crystalReports) -Raw
    foreach ($expected in 'CrystalIgn', 'CrystalConsole', 'CrystalStored', 'XmclAlt', 'XmclMain', 'OfficialIgn') {
        if (-not $crystalReport.Contains($expected)) { throw "Missing Crystal or XMCL account evidence: $expected" }
    }
    foreach ($secret in 'crystal-fixture-secret', 'crystal@example.invalid', 'xmcl-fixture-secret', 'xmcl@example.invalid',
        'launcher-console-secret-token', "Date='2024-06-01 17:40:29'", 'OFFLINE',
        ' | Offline Crystal Launcher profile |', 'OtherUserIgn', 'other-user-secret') {
        if ($crystalReport.Contains($secret)) { throw "Crystal fixture leaked or over-collected: $secret" }
    }
    'PASS: launcher profiles, later log switches, usercache corroboration, alt managers, Crystal Launcher logs, and secret redaction.'
} finally {
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
}
