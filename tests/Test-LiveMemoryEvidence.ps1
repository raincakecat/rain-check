# Live JVM class recovery and unbacked executable memory reads.
$ErrorActionPreference = 'Stop'
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'RainCheck.ps1'
$ast = [System.Management.Automation.Language.Parser]::ParseFile($scanner, [ref]$null, [ref]$null)
$assign = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$archiveIndicatorSource' }, $true)
if (-not $assign) { throw 'ArchiveIndicators source was not found.' }
Add-Type -AssemblyName System.IO.Compression
if (-not ('RainCheck.ArchiveIndicators' -as [type])) {
    Add-Type -ReferencedAssemblies System.IO.Compression -TypeDefinition $assign.Right.Expression.Value
}

$javac = (Get-Command javac.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('Rain Check Live Memory ' + [guid]::NewGuid().ToString('N'))
$classes = Join-Path $workspace 'classes'
[void][IO.Directory]::CreateDirectory((Join-Path $classes 'fixture'))
[void][IO.Directory]::CreateDirectory((Join-Path $classes 'net\minecraft\client'))
try {
    $source = Join-Path $workspace 'KillAuraLive.java'
    @'
package fixture;
public class KillAuraLive {
    public void tick() {}
}
'@ | Set-Content -LiteralPath $source -Encoding ASCII
    $renamedSource = Join-Path $workspace 'RenamedPrestigeLive.java'
    @'
package net.minecraft.client;
public class RenamedPrestigeLive {
    public static final String ID = "dev.zprestige.prestige";
    public static final String PATH = "dev/zprestige/prestige/client/Prestige";
}
'@ | Set-Content -LiteralPath $renamedSource -Encoding ASCII
    & $javac -d $classes $source $renamedSource
    if ($LASTEXITCODE) { throw 'javac failed for the live class fixture.' }
    $classPath = Join-Path $classes 'fixture\KillAuraLive.class'
    $renamedClassPath = Join-Path $classes 'net\minecraft\client\RenamedPrestigeLive.class'
    $classBytes = [IO.File]::ReadAllBytes($classPath)
    $renamedClassBytes = [IO.File]::ReadAllBytes($renamedClassPath)
    $helperSource = @'
using System;
using System.Runtime.InteropServices;
using System.Threading;
public static class LiveMemoryFixture {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr VirtualAlloc(IntPtr address, UIntPtr size, uint type, uint protect);
    public static byte[] Keep;
    public static byte[] KeepRenamed;
    public static byte[] KeepLater;
    public static IntPtr Region;
    public static void Start(byte[] classBytes, byte[] marker) {
        Keep = classBytes;
        Region = VirtualAlloc(IntPtr.Zero, (UIntPtr)Math.Max(marker.Length + 64, 4096), 0x3000, 0x40);
        if (Region == IntPtr.Zero) throw new InvalidOperationException("VirtualAlloc failed");
        Marshal.Copy(marker, 0, Region, marker.Length);
    }
    public static void StartRenamed(byte[] classBytes, byte[] renamedBytes, byte[] laterBytes, byte[] marker) {
        Keep = classBytes;
        KeepRenamed = renamedBytes;
        KeepLater = laterBytes;
        Region = VirtualAlloc(IntPtr.Zero, (UIntPtr)Math.Max(marker.Length + 64, 4096), 0x3000, 0x40);
        if (Region == IntPtr.Zero) throw new InvalidOperationException("VirtualAlloc failed");
        Marshal.Copy(marker, 0, Region, marker.Length);
    }
}
'@
    Add-Type -TypeDefinition $helperSource
    $marker = [Text.Encoding]::ASCII.GetBytes('gg.vape.runtime.NativeBridge')
    [LiveMemoryFixture]::Start($classBytes, $marker)
    $process = Get-Process -Id $PID
    $startTicks = $process.StartTime.ToFileTimeUtc()
    $environmentHits = [RainCheck.ArchiveIndicators]::ReadLiveJavaEnvironment($PID, $startTicks)
    if ($null -eq $environmentHits) { throw 'Live Java environment read did not complete.' }
    $visibleWindows = [RainCheck.ArchiveIndicators]::FindVisibleWindows()
    if ($null -eq $visibleWindows) { throw 'Visible window enumeration did not complete.' }
    $captureHidden = [RainCheck.ArchiveIndicators]::FindCaptureExcludedWindows()
    if ($null -eq $captureHidden) { throw 'Capture-excluded window enumeration did not complete.' }
    $classScan = [RainCheck.ArchiveIndicators]::FindLiveJvmClasses($PID, $startTicks, 96MB, 192)
    if (-not $classScan -or $classScan.Status -ne 'Inspected') { throw 'Live JVM class scan did not complete.' }
    $recovered = @($classScan.Classes | Where-Object { $_.Name -eq 'fixture/KillAuraLive.class' })
    if (-not $recovered.Count) { throw 'Live JVM class scan missed the fixture class bytes.' }
    if ($recovered[0].Bytes.Length -ne $classBytes.Length) { throw 'Recovered class length did not match the fixture.' }
    $unbacked = [RainCheck.ArchiveIndicators]::ReadUnbackedExecutableRegions($PID, $startTicks, [string[]]@('KillAura'), [string[]]@('gg.vape.runtime.NativeBridge'), 24, 32MB)
    if (-not $unbacked -or $unbacked.Status -ne 'Inspected') { throw 'Unbacked executable memory scan did not complete.' }
    if (-not @($unbacked.Hits | Where-Object { $_.Kind -eq 'Client marker' -and $_.Detail -eq 'gg.vape.runtime.NativeBridge' }).Count) {
        throw 'Unbacked executable memory scan missed the fixture client marker.'
    }
    $names = [RainCheck.ArchiveIndicators]::FindLiveClassNames($PID, $startTicks, [string[]]@('fixture/KillAuraLive'), 64MB, 16)
    if (-not @($names | Where-Object { $_ -eq 'fixture/KillAuraLive' }).Count) {
        throw 'Live class name search missed the fixture class name.'
    }
    $childScript = Join-Path $workspace 'Hold-LiveMemoryFixture.ps1'
    $ready = Join-Path $workspace 'ready.txt'
    $hold = Join-Path $workspace 'hold.txt'
    $fullwidth = -join ([char[]]'fwclientzz' | ForEach-Object { [char]([int]$_ + 0xFEE0) })
    @"
`$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
$helperSource
'@
`$classBytes = [IO.File]::ReadAllBytes('$classPath')
`$renamedClassBytes = [IO.File]::ReadAllBytes('$renamedClassPath')
`$early = New-Object System.Collections.Generic.List[byte]
foreach (`$label in @('BdFixtureAura','BdEarlyAura01','BdEarlyAura02','BdEarlyAura03','BdEarlyAura04','BdEarlyAura05','BdEarlyAura06','BdEarlyAura07','BdEarlyAura08','BdEarlyAura09','BdEarlyAura10','BdEarlyAura11','BdEarlyAura12','BdEarlyAura13','BdEarlyAura14','BdEarlyAura15','BdEarlyAura16','BdEarlyAura17','BdEarlyAura18','BdEarlyAura19','BdEarlyAura20','BdEarlyAura21','BdEarlyAura22','BdEarlyAura23','BdEarlyAura24','BdEarlyAura25','BdEarlyAura26','BdEarlyAura27','BdEarlyAura28','BdEarlyAura29','BdEarlyAura30','BdEarlyAura31','BdEarlyAura32','BdEarlyAura33','BdEarlyAura34','BdEarlyAura35','BdEarlyAura36','BdEarlyAura37','BdEarlyAura38','BdEarlyAura39','BdEarlyAura40','BdEarlyAura41','BdEarlyAura42','BdEarlyAura43','BdEarlyAura44','BdEarlyAura45','BdEarlyAura46','BdEarlyAura47','BdEarlyAura48','BdEarlyAura49','BdEarlyAura50','BdEarlyAura51','BdEarlyAura52','BdEarlyAura53','BdEarlyAura54','BdEarlyAura55','BdEarlyAura56','BdEarlyAura57','BdEarlyAura58','BdEarlyAura59','BdEarlyAura60','BdEarlyAura61','BdEarlyAura62','BdEarlyAura63','BdEarlyAura64','BdEarlyAura65','BdEarlyAura66','BdEarlyAura67','BdEarlyAura68','BdEarlyAura69','BdEarlyAura70')) {
    `$early.AddRange([Text.Encoding]::ASCII.GetBytes((' ' + `$label + ' ')))
}
`$labels = [Text.Encoding]::Unicode.GetBytes(' BdFixtureAura BdMissAuraX $fullwidth')
`$poolPrefix = [byte[]](1,0,13)
`$poolText = [Text.Encoding]::ASCII.GetBytes('BdFixtureAura')
`$poolSuffix = [byte[]](7)
`$pool = New-Object byte[] (`$poolPrefix.Length + `$poolText.Length + `$poolSuffix.Length)
[Buffer]::BlockCopy(`$poolPrefix, 0, `$pool, 0, `$poolPrefix.Length)
[Buffer]::BlockCopy(`$poolText, 0, `$pool, `$poolPrefix.Length, `$poolText.Length)
[Buffer]::BlockCopy(`$poolSuffix, 0, `$pool, (`$poolPrefix.Length + `$poolText.Length), `$poolSuffix.Length)
`$later = [Text.Encoding]::ASCII.GetBytes(' prestigeclient dev.zprestige.prestige dev/zprestige/prestige/client/Prestige ')
`$laterBytes = New-Object byte[] (`$early.Count + `$later.Length)
[Buffer]::BlockCopy(`$early.ToArray(), 0, `$laterBytes, 0, `$early.Count)
[Buffer]::BlockCopy(`$later, 0, `$laterBytes, `$early.Count, `$later.Length)
`$payload = New-Object byte[] (`$labels.Length + `$pool.Length)
[Buffer]::BlockCopy(`$labels, 0, `$payload, 0, `$labels.Length)
[Buffer]::BlockCopy(`$pool, 0, `$payload, `$labels.Length, `$pool.Length)
[LiveMemoryFixture]::StartRenamed(`$classBytes, `$renamedClassBytes, `$laterBytes, `$payload)
Set-Content -LiteralPath '$ready' -Value `$PID
while (Test-Path -LiteralPath '$hold') { Start-Sleep -Milliseconds 100 }
"@ | Set-Content -LiteralPath $childScript -Encoding UTF8
    Set-Content -LiteralPath $hold -Value 'hold'
    $child = Start-Process -FilePath powershell.exe -ArgumentList @('-NoProfile','-File', ('"{0}"' -f $childScript)) -PassThru -WindowStyle Hidden
    $deadline = (Get-Date).AddSeconds(15)
    while (-not (Test-Path -LiteralPath $ready) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 100 }
    if (-not (Test-Path -LiteralPath $ready)) { throw 'Live memory fixture process did not start.' }
    $childPid = [int](Get-Content -LiteralPath $ready)
    $childProcess = Get-Process -Id $childPid
    $childStart = $childProcess.StartTime.ToFileTimeUtc()
    $pass = [RainCheck.ArchiveIndicators]::InspectLiveProcessMemory($childPid, $childStart, [string[]]@('fwclientzz','prestigeclient','dev.zprestige.prestige','dev/zprestige/prestige'), [string[]]@('gg.vape.runtime.NativeBridge'), [string[]]@('fixture/KillAuraLive','dev/zprestige/prestige'), [string[]]@('BdFixtureAura','BdMissAura','BdEarlyAura01','BdEarlyAura70'), [string[]]@('wevtutil'))
    if (-not $pass -or $null -eq $pass.Strings) { throw 'Live memory sweep did not complete.' }
    if ('fwclientzz' -notin @($pass.Strings)) { throw 'Live memory sweep missed the fullwidth client label.' }
    if ('prestigeclient' -notin @($pass.Strings)) { throw 'Live memory sweep missed the later Prestige client label.' }
    if ('dev.zprestige.prestige' -notin @($pass.Strings)) { throw 'Live memory sweep missed the later Prestige package label.' }
    if ('dev/zprestige/prestige' -notin @($pass.Strings)) { throw 'Live memory sweep missed the later Prestige class-path label.' }
    if ('BdFixtureAura' -notin @($pass.BoundedStrings)) { throw 'Live memory sweep missed the word-bounded module label.' }
    if ('BdMissAura' -in @($pass.BoundedStrings)) { throw 'Live memory sweep treated a longer word as the bounded label.' }
    if ('BdEarlyAura70' -notin @($pass.BoundedStrings)) { throw 'Live memory sweep missed a later word-bounded module label.' }
    if ('BdFixtureAura' -notin @($pass.PoolStrings)) { throw 'Live memory sweep missed the constant-pool module label.' }
    if (-not @($pass.PoolAddresses).Count) { throw 'Live memory sweep did not record the constant-pool hit address.' }
    $liveRecovered = @($pass.Classes.Classes | Where-Object { $_.Name -eq 'fixture/KillAuraLive.class' })
    if (-not $liveRecovered.Count) { throw 'Live memory sweep missed the fixture class bytes.' }
    $renamedRecovered = @($pass.Classes.Classes | Where-Object { $_.Name -eq 'net/minecraft/client/RenamedPrestigeLive.class' })
    if (-not $renamedRecovered.Count) { throw 'Live memory sweep missed the renamed Prestige class under a game prefix.' }
    if ($pass.Limited) { throw 'Live memory sweep still reported a read limit.' }
    'PASS: live JVM class recovery, renamed Prestige class recovery, class-name search, live Java environment read, unbacked executable marker reads, fullwidth labels, later Prestige strings, word-bounded module labels, and constant-pool labels.'
} finally {
    if ($hold -and (Test-Path -LiteralPath $hold)) { Remove-Item -LiteralPath $hold -Force -ErrorAction SilentlyContinue }
    if ($child -and -not $child.HasExited) { $child.WaitForExit(5000) | Out-Null; if (-not $child.HasExited) { Stop-Process -Id $child.Id -Force -ErrorAction SilentlyContinue } }
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
}
