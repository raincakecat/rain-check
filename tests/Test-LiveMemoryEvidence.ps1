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
try {
    $source = Join-Path $workspace 'KillAuraLive.java'
    @'
package fixture;
public class KillAuraLive {
    public void tick() {}
}
'@ | Set-Content -LiteralPath $source -Encoding ASCII
    & $javac -d $classes $source
    if ($LASTEXITCODE) { throw 'javac failed for the live class fixture.' }
    $classPath = Join-Path $classes 'fixture\KillAuraLive.class'
    $classBytes = [IO.File]::ReadAllBytes($classPath)
    $helperSource = @'
using System;
using System.Runtime.InteropServices;
using System.Threading;
public static class LiveMemoryFixture {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr VirtualAlloc(IntPtr address, UIntPtr size, uint type, uint protect);
    public static byte[] Keep;
    public static IntPtr Region;
    public static void Start(byte[] classBytes, byte[] marker) {
        Keep = classBytes;
        Region = VirtualAlloc(IntPtr.Zero, (UIntPtr)4096, 0x3000, 0x40);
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
    'PASS: live JVM class recovery, class-name search, and unbacked executable marker reads.'
} finally {
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
}
