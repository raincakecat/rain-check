$ErrorActionPreference = 'Stop'
if (($PSVersionTable.PSEdition -ne 'Desktop' -and -not $IsWindows) -or [Console]::IsOutputRedirected) {
    throw 'Run this fixture in a Windows terminal with console output.'
}
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
try {
    if ([Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run this fixture from a standard Windows session.'
    }
} finally { $identity.Dispose() }

$scanner = Join-Path $PSScriptRoot '..\RainCheck.ps1'
. (Join-Path $PSScriptRoot 'ReportFixture.ps1')
$root = Join-Path ([IO.Path]::GetTempPath()) ('RainCheck-ElevationTest-' + [guid]::NewGuid().ToString('N'))
$game = Join-Path $root 'instance'
$null = [IO.Directory]::CreateDirectory((Join-Path $game 'mods'))
$hash = (Get-FileHash -LiteralPath $scanner -Algorithm SHA256).Hash
$fixture = @{ Attempts=0; ValidRequest=$false }

function Get-CimInstance {
    [CmdletBinding()]
    param($ClassName,$Filter)
    if ($ClassName -eq 'Win32_Process') { return }
    CimCmdlets\Get-CimInstance @PSBoundParameters
}

function Start-Process {
    [CmdletBinding()]
    param($FilePath,$WorkingDirectory,$WindowStyle,$Verb,[switch]$PassThru,$ArgumentList)
    if ($Verb -ne 'RunAs' -or $WindowStyle -ne 'Hidden' -or -not $PassThru -or $ArgumentList[-2] -ne '-EncodedCommand') {
        throw 'Unexpected process launch in the startup fixture.'
    }
    $fixture.Attempts++
    $command = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1]))
    $match = [regex]::Match($command, "FromBase64String\('([A-Za-z0-9+/=]+)'\)")
    if (-not $match.Success) { throw 'The elevation request did not contain encoded options.' }
    $request = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($match.Groups[1].Value)) | ConvertFrom-Json
    if ($request.Hash -ne $hash -or $request.Options.MinecraftDirectory -ne $game -or
        $request.Options.DownloadsDirectory -ne $output -or -not $request.Options.Combined -or
        -not $request.Options.NoAdminPrompt -or -not $request.Options.Offline) {
        throw 'The elevation request lost scan options or the expected scanner hash.'
    }
    $fixture.ValidRequest = $true
    if ($mode -eq 'Declined') { throw [ComponentModel.Win32Exception]::new(1223) }
    if ($mode -eq 'Approved') {
        if ($request.PipeName -notmatch '^RainCheckConsole-[a-f0-9]{32}$') { throw 'Missing progress connection.' }
        $relay = @'
$client = [IO.Pipes.NamedPipeClientStream]::new('.', '__PIPE__', 'Out')
try {
    $client.Connect(5000)
    $writer = [IO.StreamWriter]::new($client)
    try { $writer.WriteLine('{"Text":"Fixture progress","Color":"Cyan","NoNewline":false}') }
    finally { $writer.Dispose() }
} finally { $client.Dispose() }
'@
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($relay.Replace('__PIPE__',$request.PipeName)))
        return Microsoft.PowerShell.Management\Start-Process -FilePath $FilePath -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile','-EncodedCommand',$encoded
    }
    $fake = [pscustomobject]@{ ExitCode = if ($mode -eq 'DifferentAccount') { 65 } else { 0 } }
    $fake | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { if ($args.Count) { $true } }
    $fake | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    $fake
}

try {
    foreach ($mode in 'Approved','Declined','DifferentAccount','Disabled') {
        $output = Join-Path $root $mode
        $options = @{
            Combined=$true; Offline=$true; MinecraftDirectory=$game; DownloadsDirectory=$output
            ExpectedScannerSha256=$hash
        }
        if ($mode -eq 'Disabled') { $options.NoAdminPrompt = $true }
        $fixture.Attempts = 0
        $fixture.ValidRequest = $false
        $scanOutput = @(& $scanner @options 6>&1)
        $expectedAttempts = if ($mode -eq 'Disabled') { 0 } else { 1 }
        if ($fixture.Attempts -ne $expectedAttempts -or ($expectedAttempts -and -not $fixture.ValidRequest)) {
            throw "Wrong elevation request for $mode (calls: $($fixture.Attempts), valid options: $($fixture.ValidRequest))."
        }
        if ($mode -eq 'Approved') {
            if (Test-Path -LiteralPath $output) { throw 'The original process scanned after the elevated process completed.' }
            if (($scanOutput -join "`n") -notmatch 'Fixture progress') { throw 'The original console did not receive progress.' }
        } else {
            $report = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $output)
            if ($report -notmatch 'Windows privileges: Standard session') { throw "Missing standard scan for $mode." }
            if ($mode -eq 'Declined' -and $report -notmatch 'Windows elevation: Administrator access declined') { throw 'The report lost the declined status.' }
            if ($mode -eq 'DifferentAccount' -and $report -notmatch 'Windows elevation: Administrator session did not match') { throw 'The report lost the alternate-account status.' }
        }
    }
    'PASS: one startup request, approved handoff, decline fallback, alternate account fallback, and prompt opt-out.'
} finally {
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    $resolved = Get-Item -LiteralPath $root -ErrorAction SilentlyContinue
    if ($resolved -and $resolved.FullName -eq $root -and $resolved.Parent.FullName -eq $temp -and
        $resolved.Name -match '^RainCheck-ElevationTest-[a-f0-9]{32}$' -and
        -not ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
}
