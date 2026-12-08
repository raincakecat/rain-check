$ErrorActionPreference = 'Stop'
if (-not ($IsLinux -or $IsMacOS)) { throw 'Run this test on Linux or macOS.' }
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'AccountReport.ps1'
$scratch = [IO.Directory]::CreateTempSubdirectory('raincake-portable-')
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
    ) | Set-Content -LiteralPath (Join-Path $logs 'latest.log')
    '{"accounts":{"id":{"minecraftProfile":{"name":"PortableIGN","id":"e81444539cb34edb8723d815c55d069a"},"accessToken":"fixture_secret"}}}' |
        Set-Content -LiteralPath (Join-Path $game 'launcher_accounts.json')
    $jar = [IO.Compression.ZipFile]::Open((Join-Path $mods 'renamed.jar'), 'Create')
    try {
        $writer = [IO.StreamWriter]::new($jar.CreateEntry('fabric.mod.json').Open())
        try { $writer.Write('{"id":"wurst","version":"1.0"}') } finally { $writer.Dispose() }
    } finally { $jar.Dispose() }

    & $scanner -Combined -Offline -NoDecompile -MinecraftDirectory $game -DownloadsDirectory $download
    $path = Join-Path $download "Raincake's Checker.log"
    $report = Get-Content -LiteralPath $path -Raw
    foreach ($expected in 'PortableIGN', 'latest.log:3', 'e81444539cb34edb8723d815c55d069a', 'Wurst (mod ID)', 'Loader listed wurst', 'Platform coverage') {
        if (-not $report.Contains($expected)) { throw "Missing portable evidence: $expected" }
    }
    if ($report.Contains('fixture_secret') -or $report -match '(?m)^Windows history$') { throw 'Unexpected report content.' }
    $mode = [IO.File]::GetUnixFileMode($path)
    if ($mode -ne [IO.UnixFileMode]::UserRead) { throw "Unexpected report file mode: $mode" }
    $launcher = Join-Path (Split-Path -Parent $scanner) 'run.sh'
    $launcherDownloads = Join-Path $scratch.FullName 'Launcher Downloads'
    & bash $launcher -Offline -NoDecompile -MinecraftDirectory $game -DownloadsDirectory $launcherDownloads
    if ($LASTEXITCODE -or -not (Test-Path -LiteralPath (Join-Path $launcherDownloads "Raincake's Checker.log"))) {
        throw 'The portable launcher failed to save the report.'
    }
    'PASS: account evidence, JAR catalog, launch evidence, local report permissions, and the GitHub launcher.'
} finally {
    $scratch.Delete($true)
}
