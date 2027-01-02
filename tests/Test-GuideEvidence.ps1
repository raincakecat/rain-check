$ErrorActionPreference = 'Stop'
$tokens = $null
$errors = $null
$scanner = Join-Path (Split-Path $PSScriptRoot -Parent) 'RainCheck.ps1'
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scanner,[ref]$tokens,[ref]$errors)
if ($errors) { throw ($errors | Out-String) }
$scannerText = [IO.File]::ReadAllText($scanner)
if ($scannerText -notmatch '\$Combined = \$true' -or $scannerText -notmatch '\$FullScan = \$true') {
    throw 'The default scan no longer enables the combined full scan automatically.'
}
foreach ($name in 'Get-WinEventFields','Get-SessionContextDetail','Get-PostLaunchFileChange','Read-LocalShortcutTarget',
    'Read-JumpListShortcutTargets','Test-RelevantShortcutTarget','Get-CurseForgeDownloadId',
    'Get-CurseForgeReleaseEvidence','Get-PuloverMacroDetails','Test-SessionInventoryPath',
    'Get-ClickScriptEvidence','Test-CheatSiteText','Test-CleanerToolName',
    'Get-ScreenshareRuleFlags','Get-SecureBootCoverage','Test-GameLogContainsLabel','Get-UnusualJvmLaunchFlags',
    'Test-GeneratedLiveClassName','Read-JavaEnvironmentRegistryEvidence','Read-PowerShellLoggingEvidence',
    'Test-ExternalClientName','Test-NativeInjectionCombo') {
    $definition = $ast.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
$clock = [xml]'<Event><EventData><Data Name="PreviousTime">2026-12-02T05:00:00Z</Data><Data Name="NewTime">2026-12-02T06:00:00Z</Data></EventData></Event>'
if ((Get-SessionContextDetail $clock 4616 @{} @()).Subject -notmatch '05:00:00.*06:00:00') { throw 'Clock change missing' }
$service = [xml]'<Event><EventData><Data Name="param1">Windows Event Log</Data><Data Name="param2">stopped</Data></EventData></Event>'
if ((Get-SessionContextDetail $service 7036 @{'Windows Event Log'='EventLog'} @('EventLog')).Subject -ne 'EventLog | stopped' -or
    (Get-SessionContextDetail $service 7036 @{} @('SysMain'))) { throw 'Service matching failed' }
$path = 'C:\Game\mods\removed.jar'
$launch = [pscustomobject]@{At=[datetime]'2026-12-02T05:00:00Z';Path=$path;Source='JVM'}
$change = [pscustomobject]@{At=$launch.At.AddMinutes(1);Path='C:\Game\mods\new.jar';PreviousPath=$path;Action='Renamed';Source='Journal'}
if ((Get-PostLaunchFileChange $path @($launch) @($change)).Change -ne $change) { throw 'Post-launch rename missing' }
if (-not (Test-RelevantShortcutTarget $path @{} @('C:\Game') '^known\.exe$') -or
    (Test-RelevantShortcutTarget 'C:\Private\personal.pdf' @{} @('C:\Game') '^known\.exe$')) { throw 'Shortcut scope failed' }
$latin = [Text.Encoding]::GetEncoding(28591)
$base = $latin.GetBytes("$path" + [char]0)
$length = 28 + $base.Length + 1
$link = [byte[]]::new(76 + $length)
$header = [byte[]](76,0,0,0,1,20,2,0,0,0,0,0,192,0,0,0,0,0,0,70)
[Array]::Copy($header,0,$link,0,$header.Length)
$link[20] = 2
foreach ($pair in @(@(76,$length),@(80,28),@(84,1),@(92,28),@(100,(28 + $base.Length)))) {
    [Array]::Copy([BitConverter]::GetBytes([int]$pair[1]),0,$link,[int]$pair[0],4)
}
[Array]::Copy($base,0,$link,104,$base.Length)
$wrapped = [byte[]](@(2,0,0,0,171) + $link)
if ((Read-JumpListShortcutTargets $wrapped) -ne $path) { throw 'Embedded link was not read' }
if (Read-JumpListShortcutTargets ([byte[]]$wrapped[0..95])) { throw 'Truncated embedded link accepted' }
$macro = @'
[PMC Code v5.0.1]|F3||1|Window|1|Test
1|[Text]|secret value|1|0|SendRaw|||||
2|[Pause]||1|2000|Sleep|||||
3|[Click]|left|1|0|Click|||||
'@
$details = Get-PuloverMacroDetails $macro
if ($details -notmatch 'F3.*SendRaw.*Sleep 2000 ms.*Click' -or $details -match 'secret value') { throw 'Macro sequence was incomplete or disclosed typed text' }
if ((Get-CurseForgeDownloadId @('HostUrl=https://edge.forgecdn.net/files/10025/165/fixture.jar')) -ne '10025165' -or
    (Get-CurseForgeDownloadId @('HostUrl=https://forgecdn.net.example/files/10025/165/fixture.jar'))) { throw 'Download reference validation failed' }
$file = New-TemporaryFile
try {
    Set-Content -LiteralPath $file.FullName -Value 'CurseForge fixture'
    $script:sha1 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA1).Hash
    $script:fileBytes = (Get-Item -LiteralPath $file.FullName).Length
    $items = @(@{Id='10025165';Path=$file.FullName;Sha256=(Get-FileHash -LiteralPath $file.FullName).Hash})
    function Invoke-RestMethod {
        param([switch]$UseBasicParsing,$Method,$MaximumRedirection,$TimeoutSec,$Uri,$Headers,$ContentType,$Body)
        if ($Uri -ne 'https://api.curseforge.com/v1/mods/files' -or $Headers['x-api-key'] -ne 'fixture' -or
            $Body -ne '{"fileIds":[10025165]}') { throw 'Unexpected request' }
        @{data=@(@{id=10025165;gameId=432;fileLength=$fileBytes;hashes=@(@{algo=1;value=$sha1})})}
    }
    if ((Get-CurseForgeReleaseEvidence $items 'fixture')[$file.FullName] -notmatch 'matched by SHA-1 and size') { throw 'CurseForge lookup failed' }
    $script:sha1 = 'a' * 40
    if ((Get-CurseForgeReleaseEvidence $items 'fixture')[$file.FullName] -notmatch 'differs') { throw 'Bad release hash accepted' }
    if ((Get-CurseForgeReleaseEvidence $items '')[$file.FullName] -notmatch 'key unavailable') { throw 'Missing API key was not reported' }
    $Offline = $true
    if ((Get-CurseForgeReleaseEvidence $items 'fixture').Count) { throw 'Offline CurseForge evidence returned' }
} finally { Remove-Item -LiteralPath $file.FullName }
if (-not (Test-SessionInventoryPath 'C:\Users\Public\Downloads\unknown-loader.exe')) { throw 'Downloads inventory path was rejected' }
if (Test-SessionInventoryPath 'C:\Windows\System32\cmd.exe') { throw 'Windows system path was treated as inventory' }
if ((Get-ClickScriptEvidence @('import pyautogui','pyautogui.click()','time.sleep(0.05)') '.py') -notmatch 'Timed click script') { throw 'Python click script was missed' }
if (Get-ClickScriptEvidence @('print("hello")') '.py') { throw 'Ordinary Python script was treated as a click macro' }
if (-not (Test-CheatSiteText 'https://vape.gg/download' @('vape'))) { throw 'Cheat-site URL was missed' }
if (Test-CheatSiteText 'https://minecraft.net' @('vape')) { throw 'Ordinary site matched the cheat-site filter' }
if (-not (Test-CleanerToolName 'CCleaner64.exe')) { throw 'Cleaner tool name was missed' }
$screenshareFlags = @(Get-ScreenshareRuleFlags)
foreach ($flag in $screenshareFlags) {
    if ($flag.Path -notlike 'Screenshare rule:*' -or -not $flag.Reason -or -not $flag.Evidence) {
        throw "Screenshare rule flag was incomplete: $($flag | Out-String)"
    }
}
$windowsHost = $true
$secureBoot = Get-SecureBootCoverage
if ($secureBoot -notmatch '^Secure Boot: (Enabled|Disabled\. This is a firmware setting and coverage context, not cheat evidence\.|Unavailable\. Firmware state could not be read\.)$') {
    throw "Secure Boot coverage text was unexpected: $secureBoot"
}
$logRoot = Join-Path ([IO.Path]::GetTempPath()) ('Rain Check Log Label ' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory((Join-Path $logRoot 'logs'))
try {
    'Player said KillAura in chat' | Set-Content -LiteralPath (Join-Path $logRoot 'logs\latest.log') -Encoding UTF8
    'Debug mentioned AutoTotem' | Set-Content -LiteralPath (Join-Path $logRoot 'logs\debug.log') -Encoding UTF8
    if (-not (Test-GameLogContainsLabel $logRoot 'KillAura')) { throw 'Chat label in latest.log was missed' }
    if (-not (Test-GameLogContainsLabel $logRoot 'AutoTotem')) { throw 'Chat label in debug.log was missed' }
    if (Test-GameLogContainsLabel $logRoot 'Reach') { throw 'Unrelated label matched game logs' }
} finally { Remove-Item -LiteralPath $logRoot -Recurse -Force -ErrorAction SilentlyContinue }
$jvmFlags = @(Get-UnusualJvmLaunchFlags @('-Xmx2G','-Xbootclasspath/a:C:\Temp\agent.jar','-XX:+EnableDynamicAgentLoading','-Dfabric.dli.env=client','-Djava.security.manager=allow'))
if ($jvmFlags -notcontains 'boot classpath override' -or $jvmFlags -notcontains 'dynamic agent loading enabled' -or $jvmFlags -notcontains 'custom security manager') {
    throw 'Unusual JVM launch options were missed'
}
if ($jvmFlags.Count -ne 3) { throw 'Ordinary Fabric launch properties were treated as unusual JVM options' }
if (-not (Test-GeneratedLiveClassName 'com/example/Foo$$Lambda$1.class')) { throw 'Generated lambda class was not recognized' }
if (Test-GeneratedLiveClassName 'dev/zprestige/prestige/client/Prestige.class') { throw 'Prestige class was treated as generated' }
$javaEnv = Read-JavaEnvironmentRegistryEvidence
if ($javaEnv.Status -notmatch '^Read Java environment options') { throw "Java environment evidence status was unexpected: $($javaEnv.Status)" }
$psLogging = Read-PowerShellLoggingEvidence
if ($psLogging.Status -notmatch '^Read PowerShell logging policy') { throw "PowerShell logging status was unexpected: $($psLogging.Status)" }
if (-not (Test-ExternalClientName 'vape') -or -not (Test-ExternalClientName '.vape') -or -not (Test-ExternalClientName 'SlinkyLoader.exe') -or -not (Test-ExternalClientName 'rusherhack')) {
    throw 'External client name matching missed a standalone client name'
}
if ((Test-ExternalClientName 'javaw') -or (Test-ExternalClientName 'chrome') -or (Test-ExternalClientName 'explorer')) {
    throw 'Ordinary process names were treated as external clients'
}
if (-not (Test-NativeInjectionCombo @('WriteProcessMemory','CreateRemoteThread'))) {
    throw 'Injection combo missed a write plus remote-thread pair'
}
if (Test-NativeInjectionCombo @('WriteProcessMemory') -or (Test-NativeInjectionCombo @('CreateRemoteThread','VirtualAllocEx'))) {
    throw 'A single injection API or a combo without a memory write was treated as injection'
}
'Guide evidence checks passed.'
