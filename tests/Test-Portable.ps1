$ErrorActionPreference = 'Stop'
if (-not ($IsLinux -or $IsMacOS)) { throw 'Run this test on Linux or macOS.' }
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'RainCheck.ps1'
. (Join-Path $PSScriptRoot 'ReportFixture.ps1')
$scratch = [IO.Directory]::CreateTempSubdirectory('rain-check-portable-')
$gameProcess = $null
try {
    $game = Join-Path $scratch.FullName 'Moved Minecraft'
    $logs = Join-Path $game 'logs'
    $mods = Join-Path $game 'mods'
    $download = Join-Path $scratch.FullName 'Downloads'
    [void][IO.Directory]::CreateDirectory($logs)
    [void][IO.Directory]::CreateDirectory($mods)
    @(
        '[12:00:00] [main/INFO]: Loading 1 mods:'
        ' - wurst 1.0'
        '[12:00:01] [Render thread/INFO]: Setting user: PortableIGN'
        '[12:01:00] [Render thread/INFO]: Connecting to portable-fixture.example, 25565'
        '[12:01:01] [Render thread/WARN]: Disconnect reason: {"text":"You have been banned from this server.","extra":[{"text":" Reason: Fixture"}]}'
    ) | Set-Content -LiteralPath (Join-Path $logs 'latest.log')
    '{"accounts":{"id":{"minecraftProfile":{"name":"PortableIGN","id":"e81444539cb34edb8723d815c55d069a"},"accessToken":"fixture_secret"}}}' |
        Set-Content -LiteralPath (Join-Path $game 'launcher_accounts.json')
    $jar = [IO.Compression.ZipFile]::Open((Join-Path $mods 'renamed.jar'), 'Create')
    try {
        $writer = [IO.StreamWriter]::new($jar.CreateEntry('fabric.mod.json').Open())
        try { $writer.Write('{"id":"wurst","version":"1.0"}') } finally { $writer.Dispose() }
    } finally { $jar.Dispose() }

    $outside = Join-Path $scratch.FullName 'portable-class-log-only.jar'
    [IO.File]::Copy((Join-Path $mods 'renamed.jar'),$outside)
    $classLog = Join-Path $scratch.FullName 'jvm-class.log'
    $loggedArchive = $outside
    if ($IsMacOS -and $outside -cmatch '^(?:/private)?/(?:var|tmp)/') {
        $loggedArchive = $outside -creplace '^/private',''
        $outside = '/private' + $loggedArchive
    }
    $archiveUri = [UriBuilder]::new('file','',-1,$loggedArchive).Uri.AbsoluteUri
    "[Loaded PortableFixture from $archiveUri]" | Set-Content -LiteralPath $classLog
    if ($IsLinux -and (Get-Command java -CommandType Application -ErrorAction SilentlyContinue) -and
        (Get-Command javac -CommandType Application -ErrorAction SilentlyContinue)) {
        $source = Join-Path $scratch.FullName 'Main.java'
        @'
package net.minecraft.client.main;
public class Main {
    public static void main(String[] args) throws Exception {
        System.out.println("fixture ready");
        Thread.sleep(30000);
    }
}
'@ | Set-Content -LiteralPath $source
        & javac -d $scratch.FullName $source
        if ($LASTEXITCODE) { throw 'Could not compile the portable process fixture.' }
        $launch = [Diagnostics.ProcessStartInfo]::new('java')
        $launch.UseShellExecute = $false
        $launch.RedirectStandardOutput = $true
        $launch.WorkingDirectory = $scratch.FullName
        foreach ($arg in '-cp',$scratch.FullName,'net.minecraft.client.main.Main','--gameDir','Moved Minecraft','--accessToken','portable_process_secret') {
            $launch.ArgumentList.Add($arg)
        }
        $gameProcess = [Diagnostics.Process]::Start($launch)
        $ready = $gameProcess.StandardOutput.ReadLineAsync()
        if (-not $ready.Wait(5000) -or $ready.Result -ne 'fixture ready') { throw 'Portable process fixture did not start.' }
    }
    & $scanner -Combined -Offline -NoDecompile -MinecraftDirectory $game -DownloadsDirectory $download -JvmClassLog $classLog
    $path = Get-FixtureReportLog $download
    $report = Get-Content -LiteralPath $path -Raw
    foreach ($expected in 'PortableIGN', 'latest.log:3', 'e81444539cb34edb8723d815c55d069a', 'Wurst (mod ID)', 'Loader listed wurst', 'Platform coverage',
        'portable-fixture.example', 'Session account: PortableIGN', 'Reason: Fixture', 'Archives referenced by logs: 1 added to inspection', 'Java 8 class-load log names this archive for PortableFixture', $outside) {
        if (-not $report.Contains($expected)) { throw "Missing portable evidence: $expected" }
    }
    if ($report.Contains('fixture_secret') -or $report -match '(?m)^Windows history$') { throw 'Unexpected report content.' }
    if ($gameProcess -and (-not $report.Contains("Minecraft Java process | PID $($gameProcess.Id)") -or
        -not $report.Contains("Instance: $game | game directory launch argument") -or $report.Contains('portable_process_secret'))) {
        throw 'Linux live instance was missing or leaked launch arguments.'
    }
    $mode = [IO.File]::GetUnixFileMode($path)
    if ($mode -ne [IO.UnixFileMode]::UserRead) { throw "Unexpected report file mode: $mode" }
    $html = [IO.Path]::ChangeExtension($path, '.html')
    if ([IO.File]::GetUnixFileMode($html) -ne [IO.UnixFileMode]::UserRead -or
        [IO.File]::ReadAllText($html) -notmatch 'PortableIGN') { throw 'The HTML companion changed permissions or lost Minecraft account evidence.' }
    $launcher = Join-Path (Split-Path -Parent $scanner) 'run.sh'
    $launcherDownloads = Join-Path $scratch.FullName 'Launcher Downloads'
    & bash $launcher -Offline -NoDecompile -MinecraftDirectory $game -DownloadsDirectory $launcherDownloads
    if ($LASTEXITCODE) { throw 'The portable launcher failed.' }
    $launcherLog = Get-FixtureReportLog $launcherDownloads
    if (-not (Test-Path -LiteralPath ([IO.Path]::ChangeExtension($launcherLog, '.html')) -PathType Leaf)) {
        throw 'The portable launcher failed to save the HTML companion.'
    }
    'PASS: account evidence, JAR catalog, launch evidence, local report permissions, and the GitHub launcher.'
} finally {
    if ($gameProcess) {
        if (-not $gameProcess.HasExited) { $gameProcess.Kill(); $gameProcess.WaitForExit() }
        $gameProcess.Dispose()
    }
    $scratch.Delete($true)
}
