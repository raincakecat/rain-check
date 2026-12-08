# Windows PowerShell or PowerShell 7, plus a JDK with javac.
$ErrorActionPreference = 'Stop'
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'AccountReport.ps1'
$javac = (Get-Command javac.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('Raincake Java Evidence ' + [guid]::NewGuid().ToString('N'))
$game = Join-Path $workspace 'Moved Instance'
$mods = Join-Path $game 'mods'
$logs = Join-Path $game 'logs'
$downloads = Join-Path $workspace 'Downloads'
$classes = Join-Path $workspace 'classes'
try {
foreach ($directory in @($mods,$logs,$downloads,$classes)) {
    [void][IO.Directory]::CreateDirectory($directory)
}

$java = [ordered]@{
    'net/minecraft/entity/Entity.java' = 'package net.minecraft.entity; public class Entity {}'
    'net/minecraft/util/hit/EntityHitResult.java' = 'package net.minecraft.util.hit; public class EntityHitResult { public net.minecraft.entity.Entity getEntity() { return null; } }'
    'net/minecraft/client/network/ClientPlayerInteractionManager.java' = 'package net.minecraft.client.network; public class ClientPlayerInteractionManager {public void attackEntity(net.minecraft.entity.Entity player, net.minecraft.entity.Entity target) {} }'
    'net/minecraftforge/event/TickEvent.java' = 'package net.minecraftforge.event; public class TickEvent { public static class ClientTickEvent {} }'
    'net/minecraftforge/fml/common/gameevent/TickEvent.java' = 'package net.minecraftforge.fml.common.gameevent; public class TickEvent { public static class ClientTickEvent {} }'
    'net/minecraft/client/Minecraft.java' = 'package net.minecraft.client; public class Minecraft {public Object field_71476_x; public void func_147116_af() {} }'
    'net/minecraft/network/ClientConnection.java' = 'package net.minecraft.network; public class ClientConnection {public void send(Object packet) {} }'
    'org/spongepowered/asm/mixin/Mixin.java' = 'package org.spongepowered.asm.mixin; import java.lang.annotation.*; @Retention(RetentionPolicy.CLASS) public @interface Mixin { Class<?>[] value(); }'
    'org/spongepowered/asm/mixin/injection/At.java' = 'package org.spongepowered.asm.mixin.injection; public @interface At { String value(); String target() default ""; }'
    'org/spongepowered/asm/mixin/injection/Inject.java' = 'package org.spongepowered.asm.mixin.injection; import java.lang.annotation.*; @Retention(RetentionPolicy.RUNTIME) public @interface Inject { String[] method(); At at(); boolean cancellable() default false; }'
    'org/spongepowered/asm/mixin/injection/callback/CallbackInfo.java' = 'package org.spongepowered.asm.mixin.injection.callback; public class CallbackInfo { public void cancel() {} }'
    'TracedAttack.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class TracedAttack {
    Entity player;
    EntityHitResult hit;
    ClientPlayerInteractionManager controller;
    void tick(ClientTickEvent event) {
        Entity clicked = hit.getEntity();
        controller.attackEntity(player, clicked);
    }
}
'@
    'DifferentEntity.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class DifferentEntity {
    Entity player, unrelated;
    EntityHitResult hit;
    ClientPlayerInteractionManager controller;
    void tick(ClientTickEvent event) {
        Entity clicked = hit.getEntity();
        clicked = unrelated;
        controller.attackEntity(player, clicked);
    }
}
'@
    'LegacyAttack.java' = @'
import net.minecraft.client.Minecraft;
import net.minecraftforge.fml.common.gameevent.TickEvent.ClientTickEvent;
public class LegacyAttack {
    Minecraft game;
    void tick(ClientTickEvent event) {
        if (game.field_71476_x != null) game.func_147116_af();
    }
}
'@
    'SendHook.java' = @'
import net.minecraft.network.ClientConnection;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.*;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(ClientConnection.class)
public class SendHook {
    @Inject(method={"send(Ljava/lang/Object;)V","send"}, at=@At(value="HEAD"), cancellable=true)
    void quiet(Object packet, CallbackInfo callback) { callback.cancel(); }
}
'@
    'ReadOnlyHook.java' = @'
import net.minecraft.network.ClientConnection;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.*;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(ClientConnection.class)
public class ReadOnlyHook {
    @Inject(method="send", at=@At("HEAD"))
    void quiet(Object packet, CallbackInfo callback) { System.out.println(packet); }
}
'@
    'CipherFixture.java' = @'
import javax.crypto.Cipher;
public class CipherFixture extends ClassLoader {
    public void onInitializeClient() throws Exception { inspect(null, new byte[0]); }
    private Class<?> inspect(Cipher cipher, byte[] input) throws Exception {
        byte[] data = cipher.doFinal(input);
        return defineClass("Fixture", data, 0, data.length);
    }
}
'@
    'OrdinaryLoader.java' = @'
import javax.crypto.Cipher;
public class OrdinaryLoader extends ClassLoader {
    public void onInitializeClient() throws Exception { inspect(null, new byte[0]); }
    private Class<?> inspect(Cipher cipher, byte[] input) throws Exception {
        byte[] data = cipher.doFinal(input);
        System.out.println(data.length);
        return defineClass("Fixture", input, 0, input.length);
    }
}
'@
}

$sources = foreach ($entry in $java.GetEnumerator()) {
    $path = Join-Path $workspace $entry.Key
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    [IO.File]::WriteAllText($path,$entry.Value)
    $path
}
& $javac --release 17 -d $classes @sources
if ($LASTEXITCODE) { throw 'Could not compile the harmless fixture classes.' }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
function New-FixtureArchive([string]$Name,[string]$Class,[string]$Id,[switch]$DeclareEntry) {
    $path = Join-Path $mods $Name
    $archive = [IO.Compression.ZipFile]::Open($path,'Create')
    try {
        $entry = $archive.CreateEntry("$Class.class")
        $source = [IO.File]::OpenRead((Join-Path $classes "$Class.class"))
        $target = $entry.Open()
        try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
        if ($Class -eq 'TracedAttack') {
            $manifest = [IO.StreamWriter]::new($archive.CreateEntry('META-INF/MANIFEST.MF').Open())
            try {
                $manifest.WriteLine('Manifest-Version: 1.0')
                $manifest.WriteLine('Fabric-Minecraft-Version: 1.21.11')
                $manifest.WriteLine('Fabric-Mapping-Namespace: named')
                $manifest.WriteLine()
            } finally { $manifest.Dispose() }
        }
        if ($Id) {
            $metadata = [IO.StreamWriter]::new($archive.CreateEntry('fabric.mod.json').Open())
            try {
                $mod = @{ id = $Id }
                if ($DeclareEntry) { $mod.entrypoints = @{ client = @($Class) } }
                $metadata.Write((ConvertTo-Json -InputObject $mod -Depth 4 -Compress))
            } finally { $metadata.Dispose() }
        }
    } finally { $archive.Dispose() }
    $path
}
$configDirectory = Join-Path $game 'config'
[void][IO.Directory]::CreateDirectory($configDirectory)
'{"modules":{"aimAssist":{"enabled":false}},"privateToken":"hidden-config-fixture"}' |
    Set-Content -LiteralPath (Join-Path $configDirectory 'wurst.json')
'{"triggerBot":true}' | Set-Content -LiteralPath (Join-Path $configDirectory 'liquidbounce.json')
$actual = New-FixtureArchive 'renamed-first.jar' 'TracedAttack' 'wurst'
$different = New-FixtureArchive 'duplicate-id.jar' 'DifferentEntity' 'wurst'
$legacy = New-FixtureArchive 'legacy.jar' 'LegacyAttack' ''
Copy-Item -LiteralPath $legacy -Destination (Join-Path (Split-Path -Parent $legacy) 'legacy-copy.jar')
[void](New-FixtureArchive 'disabled-mod.jar.disabled' 'LegacyAttack' 'meteor-client')
[void](New-FixtureArchive 'loader-listed.jar' 'LegacyAttack' 'meteor-client')
[void](New-FixtureArchive 'unusual-mod.tmp' 'ReadOnlyHook' '')
[void](New-FixtureArchive 'send-hook.jar' 'SendHook' '')
[void](New-FixtureArchive 'ordinary-observer.jar' 'ReadOnlyHook' '')
$loader = New-FixtureArchive 'random-loader-name.jar' 'CipherFixture' 'fixture-loader' -DeclareEntry
[void](New-FixtureArchive 'ordinary-loader.jar' 'OrdinaryLoader' 'ordinary-loader' -DeclareEntry)
[void](New-FixtureArchive 'unreachable-loader.jar' 'CipherFixture' 'ordinary-library')

$fixturePid = 42117
$fixtureStarted = (Get-Date).AddMinutes(-3)
$classLog = Join-Path $logs "class-$fixturePid.log"
$when = [datetimeoffset](Get-Date).AddMinutes(-2)
$beforeStart = $when.AddMinutes(-20)
$actualUri = ([uri]$actual).AbsoluteUri
$differentUri = ([uri]$different).AbsoluteUri
$loaderUri = ([uri]$loader).AbsoluteUri
"[Loaded CipherFixture from $loaderUri]" | Set-Content -LiteralPath (Join-Path $game 'launcher_log.txt')
[IO.File]::WriteAllLines($classLog,[string[]]@(
    "[$($beforeStart.ToString('o'))][info][class,load] DifferentEntity source: $differentUri"
    "[$($when.ToString('o'))][info][class,load] TracedAttack source: $actualUri"
))
@(
    "[$($when.ToString('yyyy-MM-dd HH:mm:ss'))] [main/INFO]: Loading 2 mods:"
    ' - wurst 1.0'
    ' - meteor-client 1.0'
    "[$($when.ToString('HH:mm:ss'))] [Render thread/INFO]: Setting user: SharedLogIGN"
) | Set-Content -LiteralPath (Join-Path $logs 'latest.log') -Encoding UTF8

$archiveLog = Join-Path $logs '2025-01-01-1.log.gz'
$archiveStream = [IO.File]::Create($archiveLog)
try {
    $gzip = [IO.Compression.GZipStream]::new($archiveStream, [IO.Compression.CompressionMode]::Compress, $true)
    $writer = [IO.StreamWriter]::new($gzip)
    try {
        $writer.WriteLine('[09:15:00] [Render thread/INFO]: Reloading ResourceManager: fabric, wurst')
        $writer.WriteLine('[09:15:05] [Render thread/INFO]: Setting user: ArchivedLogIGN')
    } finally { $writer.Dispose() }
} finally { $archiveStream.Dispose() }

function Get-CimInstance {
    [CmdletBinding()]param($ClassName,$Filter)
    if ($Filter -like "*javaw.exe*") {
        [pscustomobject]@{
            ProcessId=$fixturePid; CreationDate=$fixtureStarted; ExecutablePath=$null
            CommandLine=('"C:\Java\bin\javaw.exe" "-Xlog:class+load:file={0}:time,tags" net.minecraft.client.main.Main --gameDir "{1}" --version 1.21.11' -f
                (Join-Path $logs 'class-%p.log'), $game)
        }
    }
}
function Get-Process {
    [CmdletBinding()]param($Id,$Name)
    if ($Id -eq $fixturePid) { throw 'Fixture does not open a real process.' }
}

& $scanner -Combined -MinecraftDirectory $game -DownloadsDirectory $downloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt | Out-Null
$reportPath = Join-Path $downloads "Raincake's Checker.log"
$report = Get-Content -LiteralPath $reportPath -Raw
foreach ($expected in @(
    'entity from a hit result flows into an attack', '1 | Declared Mixin hooks',
    'target access before an attack in a method reachable from a client tick | LegacyAttack.class',
    "JVM loaded class TracedAttack from this archive | PID $fixturePid",
    "Java session | PID $fixturePid | Vanilla-style entrypoint | game 1.21.11",
    'Read 3 lines across 2 logs and linked 3 flagged archives',
    'Java 8 class-load log names this archive for CipherFixture | Timestamp unavailable', 'launcher_log.txt:1',
    'mod entrypoint reaches decrypted class definition', 'CipherFixture.onInitializeClient -> CipherFixture.inspect', 'declared game version 1.21.11 | declared mapping namespace named',
    'Account logs reused | 2', 'Saved mod configuration', 'aimAssist=false', 'Config only | triggerBot=true', 'Instances with mod folders inspected: 1',
    'latest.log:4', 'Setting user: SharedLogIGN', '2025-01-01-1.log.gz:2', 'Setting user: ArchivedLogIGN'
)) {
    if (-not $report.Contains($expected)) { throw "Missing regression evidence: $expected. Report: $reportPath" }
}
if ($report -notmatch '(?m)^Archive bytecode analyses reused \| [1-9]\d*\r?$') {
    throw "The scanner did not reuse the analysis of identical archives. Report: $reportPath"
}
if ($report -match 'hidden-config-fixture|JVM loaded class (?:DifferentEntity|CipherFixture)|ordinary-loader\.jar|unreachable-loader\.jar|ordinary-observer\.jar|send-hook\.jar|entity from a hit result flows into an attack[^\r\n]*DifferentEntity') {
    throw "False attribution or ordinary hook promoted to a finding. Report: $reportPath"
}

$currentSection = [regex]::Match($report,'(?ms)^Suspicious mods in current instance\r?\n.*?(?=^Ticket excerpt)').Value
$linkedSection,$folderSection = $currentSection -split '(?m)^In the running instance mod folder \(load unverified\)\r?\n',2
if ($currentSection -notmatch 'renamed-first\.jar' -or $currentSection -notmatch 'JVM loaded class TracedAttack' -or
    $currentSection -notmatch 'loader-listed\.jar' -or $currentSection -notmatch 'listed mod ID meteor-client' -or
    $currentSection -notmatch 'Only enabled match on disk' -or
    $currentSection -match 'disabled-mod' -or $linkedSection -match 'duplicate-id|legacy(?:-copy)?\.jar' -or
    $folderSection -notmatch 'duplicate-id\.jar' -or
    [regex]::Matches([string]$folderSection,'legacy(?:-copy)?\.jar').Count -ne 2 -or
    [regex]::Matches($currentSection, 'Mod ID wurst seen \| File unresolved').Count -ne 1 -or
    $currentSection -notmatch 'renamed-first\.jar \| entity from a hit result flows into an attack') {
    throw "Incorrect current instance summary.$([Environment]::NewLine)$currentSection"
}
$archiveSection = [regex]::Match($report,'(?ms)^Archives with unexpected extensions\r?\n.*?(?=^Windows history|^Process overlap)').Value
if ($archiveSection -notmatch 'unusual-mod\.tmp' -or $archiveSection -match '\.disabled' -or
    $report -notmatch 'disabled-mod\.jar\.disabled \(disabled on disk\)') {
    throw "Disabled archive was mislabeled. Report: $reportPath"
}

$expandedDownloads = Join-Path $workspace 'Expanded Downloads'
& $scanner -Combined -MinecraftDirectory $game -DownloadsDirectory $expandedDownloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 -ShowGenericReviewDetails | Out-Null
$expandedPath = Join-Path $expandedDownloads "Raincake's Checker.log"
$expanded = Get-Content -LiteralPath $expandedPath -Raw
foreach ($expected in @(
    '@Inject target send(Ljava/lang/Object;)V, send at HEAD in Lnet/minecraft/network/ClientConnection;',
    'send-hook.jar',
    'entity from a hit result flows into an attack',
    "JVM loaded class TracedAttack from this archive | PID $fixturePid"
)) {
    if (-not $expanded.Contains($expected)) { throw "Expanded report lost evidence: $expected. Report: $expandedPath" }
}
if ($report.Length -ge $expanded.Length -or $expanded -match 'ordinary-observer\.jar|JVM loaded class DifferentEntity') {
    throw "The report modes changed finding accuracy or failed to reduce default output. Report: $expandedPath"
}
$tokens = $null
$parseErrors = $null
$scannerAst = [Management.Automation.Language.Parser]::ParseFile($scanner,[ref]$tokens,[ref]$parseErrors)
$launcherFunction = $scannerAst.Find({ param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-AdditionalLauncherLogs'
},$true)
. ([scriptblock]::Create($launcherFunction.Extent.Text))
$fixtureHome = Join-Path $workspace 'Launcher Home'
$fixtureData = Join-Path $workspace 'Launcher Data'
$multiGame = Join-Path $fixtureData 'MultiMC/instances/Pack/.minecraft'
$launcherLogs = @(
    (Join-Path $fixtureHome '.lunarclient/offline/multiver/logs'),
    (Join-Path $game 'logs/blclient'),
    (Join-Path $game 'feather/logs'),
    (Join-Path $multiGame 'logs')
)
foreach ($path in $launcherLogs[0..2]) { [void][IO.Directory]::CreateDirectory($path) }
[void][IO.Directory]::CreateDirectory((Join-Path $multiGame 'mods'))
$discovered = @(Get-AdditionalLauncherLogs $fixtureHome $fixtureData $game)
foreach ($path in $launcherLogs) {
    if ($path -notin $discovered) { throw "Missing launcher fixture: $path" }
}
$diagnostic = Join-Path $workspace 'JAR Diagnostic'
& $scanner -Combined -Offline -InspectJar $loader -DownloadsDirectory $diagnostic | Out-Null
$drilldown = Get-Content -LiteralPath (Join-Path $diagnostic "Raincake's Checker - JAR inspection.log") -Raw
if ($drilldown -notmatch 'File SHA-256: [A-F0-9]{64}' -or
    $drilldown -notmatch 'mod entrypoint reaches decrypted class definition' -or
    $drilldown -match 'duplicate-id\.jar|Minecraft accounts') { throw 'Single-file inspection did not stay scoped to the selected JAR.' }

'PASS: launcher paths, JAR diagnostics, config evidence, argument tracing, loader bytecode, Java 8 log attribution, legacy aliases, duplicate-ID attribution, compact report, Mixin evidence, and archive and log reuse'
} finally {
    $resolved = Get-Item -LiteralPath $workspace -ErrorAction SilentlyContinue
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ($resolved -and $resolved.FullName -eq $workspace -and $resolved.Parent.FullName -eq $temp -and
        $resolved.Name -match '^Raincake Java Evidence [0-9a-f]{32}$' -and
        -not ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
    if (Test-Path -LiteralPath $workspace) { throw 'Java test workspace was not cleaned up.' }
}
