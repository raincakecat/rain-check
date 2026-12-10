# Windows PowerShell or PowerShell 7, plus a JDK with javac.
$ErrorActionPreference = 'Stop'
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'RainCheck.ps1'
$javac = (Get-Command javac.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('Rain Check Java Evidence ' + [guid]::NewGuid().ToString('N'))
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
    'net/minecraft/client/network/ClientPlayerInteractionManager.java' = 'package net.minecraft.client.network; public class ClientPlayerInteractionManager {public void attackEntity(net.minecraft.entity.Entity player, net.minecraft.entity.Entity target) {} public void interactBlock(Object target) {} public void clickSlot(int slot) {} public void clickSlot(int sync, int slot, int button, net.minecraft.screen.slot.SlotActionType action, net.minecraft.entity.player.PlayerEntity player) {} }'
    'net/minecraft/entity/decoration/EndCrystalEntity.java' = 'package net.minecraft.entity.decoration; public class EndCrystalEntity extends net.minecraft.entity.Entity {}'
    'net/minecraft/entity/EquipmentSlot.java' = 'package net.minecraft.entity; public enum EquipmentSlot { CHEST }'
    'net/minecraft/entity/player/PlayerEntity.java' = 'package net.minecraft.entity.player; public class PlayerEntity extends net.minecraft.entity.Entity {}'
    'net/minecraft/screen/slot/SlotActionType.java' = 'package net.minecraft.screen.slot; public enum SlotActionType { SWAP }'
    'net/minecraft/item/Items.java' = 'package net.minecraft.item; public class Items { public static final Object END_CRYSTAL = new Object(), ELYTRA = new Object(), TOTEM_OF_UNDYING = new Object(); }'
    'net/minecraft/item/ItemStack.java' = 'package net.minecraft.item; public class ItemStack { public boolean isOf(Object item) { return false; } }'
    'net/minecraft/client/MinecraftClient.java' = 'package net.minecraft.client; public class MinecraftClient { public Object crosshairTarget; }'
    'net/minecraftforge/event/TickEvent.java' = 'package net.minecraftforge.event; public class TickEvent { public static class ClientTickEvent {} }'
    'net/minecraftforge/fml/common/gameevent/TickEvent.java' = 'package net.minecraftforge.fml.common.gameevent; public class TickEvent { public static class ClientTickEvent {} }'
    'net/minecraft/client/Minecraft.java' = 'package net.minecraft.client; public class Minecraft {public Object field_71476_x; public void func_147116_af() {} }'
    'net/minecraft/network/ClientConnection.java' = 'package net.minecraft.network; public class ClientConnection {public void send(Object packet) {} }'
    'org/spongepowered/asm/mixin/Mixin.java' = 'package org.spongepowered.asm.mixin; import java.lang.annotation.*; @Retention(RetentionPolicy.CLASS) public @interface Mixin { Class<?>[] value(); }'
    'org/spongepowered/asm/mixin/injection/At.java' = 'package org.spongepowered.asm.mixin.injection; public @interface At { String value(); String target() default ""; }'
    'org/spongepowered/asm/mixin/injection/Inject.java' = 'package org.spongepowered.asm.mixin.injection; import java.lang.annotation.*; @Retention(RetentionPolicy.RUNTIME) public @interface Inject { String[] method(); At at(); boolean cancellable() default false; }'
    'org/spongepowered/asm/mixin/injection/callback/CallbackInfo.java' = 'package org.spongepowered.asm.mixin.injection.callback; public class CallbackInfo { public void cancel() {} }'
    'RelatedFixture.java' = @'
import java.nio.charset.StandardCharsets;
public class RelatedFixture {
    public void onInitializeClient() { registry(); }
    static void registry() {
        register("\uff21\uff49\uff4d\uff21\uff53\uff53\uff49\uff53\uff54");
        register(decode(new int[]{14,40,51,61,61,63,40,24,53,46}));
    }
    static void register(String label) {}
    static String decode(int[] values) {
        byte[] bytes = new byte[values.length];
        for (int i = 0; i < values.length; ++i) bytes[i] = (byte)(values[i] ^ 90);
        return new String(bytes, StandardCharsets.UTF_8);
    }
}
'@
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
    'ItemBehaviorFixture.java' = @'
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraft.entity.*;
import net.minecraft.entity.decoration.EndCrystalEntity;
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.item.*;
import net.minecraft.screen.slot.SlotActionType;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class ItemBehaviorFixture {
    MinecraftClient game;
    ItemStack stack;
    ClientPlayerInteractionManager controller;
    EntityHitResult hit;
    PlayerEntity player;
    void place(ClientTickEvent event) {
        if (stack.isOf(Items.END_CRYSTAL)) controller.interactBlock(game.crosshairTarget);
    }
    void breakCrystal(ClientTickEvent event) {
        if (hit.getEntity() instanceof EndCrystalEntity) controller.attackEntity(player, hit.getEntity());
    }
    void armor(ClientTickEvent event) {
        if (stack.isOf(Items.ELYTRA)) controller.clickSlot(EquipmentSlot.CHEST.ordinal());
    }
    void display(ClientTickEvent event) {
        if (stack.isOf(Items.ELYTRA)) System.out.println(EquipmentSlot.CHEST);
    }
    void offhand(ClientTickEvent event) {
        PlayerEntity local = player;
        if (stack.isOf(Items.TOTEM_OF_UNDYING)) controller.clickSlot(0, 15, 40, SlotActionType.SWAP, local);
    }
    void hotbar(ClientTickEvent event) {
        PlayerEntity local = player;
        if (stack.isOf(Items.TOTEM_OF_UNDYING)) controller.clickSlot(0, 40, 1, SlotActionType.SWAP, local);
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
[void](New-FixtureArchive 'ordinary-label-demo.jar' 'RelatedFixture' 'ordinary-library')

$jvmOnly = New-FixtureArchive 'jvm-only.jar' 'RelatedFixture' 'custom-label-test' -DeclareEntry
$loaderOnly = New-FixtureArchive 'loader-only.jar' 'CipherFixture' 'loader-path-test' -DeclareEntry
$outside = Join-Path $workspace 'External Archives'
[void][IO.Directory]::CreateDirectory($outside)
Move-Item -LiteralPath $jvmOnly,$loaderOnly -Destination $outside
$jvmOnly = Join-Path $outside 'jvm-only.jar'
$loaderOnly = Join-Path $outside 'loader-only.jar'
$missing = Join-Path $outside 'old-deleted-archive.jar'
$bundlePath = Join-Path $mods 'bundle-fixture.jar'
$bundle = [IO.Compression.ZipFile]::Open($bundlePath,'Create')
try {
    $bundledJars = @(foreach ($index in 1..17) {
        $entry = "META-INF/jars/example-$index.jar"
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($bundle,$different,$entry)
        @{file=$entry}
    })
    $bundledJars += @{file='META-INF/jars/missing.jar'}
    $manifest = [IO.StreamWriter]::new($bundle.CreateEntry('fabric.mod.json').Open())
    try { $manifest.Write((@{id='bundle-fixture'; jars=$bundledJars} | ConvertTo-Json -Depth 4 -Compress)) }
    finally { $manifest.Dispose() }
} finally { $bundle.Dispose() }

$fixturePid = 42117
$fixtureStarted = (Get-Date).AddMinutes(-3)
$classLog = Join-Path $logs "class-$fixturePid.log"
$when = [datetimeoffset](Get-Date).AddMinutes(-2)
$resourcePack = Join-Path $game 'resourcepacks/Pack Fixture'
$blockStates = Join-Path $resourcePack 'assets/minecraft/blockstates'
$blockModels = Join-Path $resourcePack 'assets/minecraft/models/block'
[void][IO.Directory]::CreateDirectory($blockStates)
[void][IO.Directory]::CreateDirectory($blockModels)
[IO.File]::WriteAllText((Join-Path $resourcePack 'pack.mcmeta'),'{"pack":{"description":"Fixture","pack_format":46}}')
[IO.File]::WriteAllText((Join-Path $blockModels 'empty.json'),'{"elements":[]}')
foreach ($block in 'stone','dirt','deepslate','granite') {
    [IO.File]::WriteAllText((Join-Path $blockStates "$block.json"),'{"variants":{"":{"model":"minecraft:block/empty"}}}')
}
[IO.File]::WriteAllText((Join-Path $game 'options.txt'),'resourcePacks:["file/Pack Fixture"]')
[IO.Directory]::SetLastWriteTimeUtc($resourcePack,$when.UtcDateTime.AddSeconds(30))
$beforeStart = $when.AddMinutes(-20)
$actualUri = ([uri]$actual).AbsoluteUri
$differentUri = ([uri]$different).AbsoluteUri
$loaderUri = ([uri]$loader).AbsoluteUri
$jvmOnlyUri = ([uri]$jvmOnly).AbsoluteUri
$missingUri = ([uri]$missing).AbsoluteUri
[IO.File]::SetLastWriteTimeUtc($jvmOnly,$when.UtcDateTime.AddSeconds(30))
"[Loaded CipherFixture from $loaderUri]" | Set-Content -LiteralPath (Join-Path $game 'launcher_log.txt')
[IO.File]::WriteAllLines($classLog,[string[]]@(
    "[$($beforeStart.ToString('o'))][info][class,load] DifferentEntity source: $differentUri"
    "[$($when.ToString('o'))][info][class,load] TracedAttack source: $actualUri"
    "[$($when.ToString('o'))][info][class,load] RelatedFixture source: $jvmOnlyUri"
    "[$($when.ToString('o'))][info][class,load] UnknownFixture source: $missingUri"
))
@(
    "[$($when.ToString('yyyy-MM-dd HH:mm:ss'))] [main/INFO]: Loading 2 mods:"
    ' - wurst 1.0'
    ' - meteor-client 1.0'
    "[$($when.ToString('HH:mm:ss'))] [Render thread/INFO]: Setting user: SharedLogIGN"
    "[$($when.ToString('yyyy-MM-dd HH:mm:ss'))] [Render thread/INFO]: Reloading ResourceManager: vanilla, file/Pack Fixture"
) | Set-Content -LiteralPath (Join-Path $logs 'latest.log') -Encoding UTF8

$archiveLog = Join-Path $logs '2025-01-01-1.log.gz'
$archiveStream = [IO.File]::Create($archiveLog)
try {
    $gzip = [IO.Compression.GZipStream]::new($archiveStream, [IO.Compression.CompressionMode]::Compress, $true)
    $writer = [IO.StreamWriter]::new($gzip)
    try {
        $writer.WriteLine('[09:15:00] [Render thread/INFO]: Reloading ResourceManager: fabric, wurst')
        $writer.WriteLine('[09:15:05] [Render thread/INFO]: Setting user: ArchivedLogIGN')
        $writer.WriteLine("[09:15:06] [main/DEBUG] [net.minecraftforge.fml.loading.moddiscovery.ModFileParser/LOADING]: Found valid mod file $loaderOnly with {loader-path-test} mods")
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

& $scanner -Combined -TraceArchive $jvmOnly -MinecraftDirectory $game -DownloadsDirectory $downloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt | Out-Null
$reportPath = Join-Path $downloads "Rain Check.log"
$report = Get-Content -LiteralPath $reportPath -Raw
$htmlPath = [IO.Path]::ChangeExtension($reportPath, '.html')
$html = Get-Content -LiteralPath $htmlPath -Raw
$logHash = (Get-FileHash -LiteralPath $reportPath).Hash
if (-not (Get-Item -LiteralPath $htmlPath).IsReadOnly -or
    -not $html.Contains("Log SHA-256 $logHash") -or
    -not $html.Contains('Loaded in current instance') -or
    -not $html.Contains('JVM loaded class TracedAttack') -or
    -not $html.Contains('aria-label="Filter findings"') -or
    -not $html.Contains('Why it matched') -or
    -not $html.Contains('Copy finding') -or
    -not $html.Contains('Content-Security-Policy')) { throw 'HTML report lost evidence, integrity information, or read-only permissions.' }
foreach ($expected in @(
    'Archive trace', 'Result: Listed in Findings.',
    'entity from a hit result flows into an attack', '1 | Declared Mixin hooks',
    'target access before an attack in a method reachable from a client tick | LegacyAttack.class',
    "JVM loaded class TracedAttack from this archive | PID $fixturePid",
    "Java session | PID $fixturePid | Vanilla-style entrypoint | game 1.21.11",
    'Read 5 lines across 2 logs and linked 4 flagged archives',
    'Archives referenced by logs: 2 added to inspection | 1 unavailable',
    "Archive unavailable | JVM class load | $missing",
    "JVM loaded class RelatedFixture from this archive | PID $fixturePid",
    'File modified after this record', 'Previously loaded bytes unverified',
    'TriggerBot [RelatedFixture.registry, constant XOR]', 'RelatedFixture.registry, string constant',
    "Path: $jvmOnly", "Path: $loaderOnly", 'Loader discovery named this archive for loader-path-test',
    'Wurst in META-INF/jars/example-17.jar', 'Loader-declared archive missing: META-INF/jars/missing.jar',
    "Current instance pack reload | PID $fixturePid", 'Pack folder timestamp after reload', 'Selection | Listed in options.txt',
    'Java 8 class-load log names this archive for CipherFixture | Timestamp unavailable', 'launcher_log.txt:1',
    'mod entrypoint reaches decrypted class definition', 'CipherFixture.onInitializeClient -> CipherFixture.inspect', 'declared game version 1.21.11 | declared mapping namespace named',
    'Account logs reused | 2', 'Saved mod configuration', 'aimAssist=false', 'Config only | triggerBot=true', 'Instances with mod folders inspected: 1',
    'latest.log:4', 'Setting user: SharedLogIGN', '2025-01-01-1.log.gz:2', 'Setting user: ArchivedLogIGN'
)) {
    if (-not $report.Contains($expected)) { throw "Missing regression evidence: $expected. Report: $reportPath" }
}
if ($report -notmatch '(?m)^Archive bytecode analyses reused \| [1-9]\d*\r?$' -or
    $report -notmatch '(?m)^Archive identity checks reused \| [1-9]\d*\r?$') {
    throw "The scanner did not reuse the analysis of identical archives. Report: $reportPath"
}
if ($report -match 'hidden-config-fixture|JVM loaded class (?:DifferentEntity|CipherFixture)|ordinary-loader\.jar|unreachable-loader\.jar|ordinary-label-demo\.jar|ordinary-observer\.jar|send-hook\.jar|entity from a hit result flows into an attack[^\r\n]*DifferentEntity') {
    throw "False attribution or ordinary hook promoted to a finding. Report: $reportPath"
}

$currentSection = [regex]::Match($report,'(?ms)^Suspicious mods in current instance\r?\n.*?(?=^Ticket excerpt)').Value
$linkedSection,$folderSection = $currentSection -split '(?m)^In the running instance mod folder \(load unverified\)\r?\n',2
if ($currentSection -notmatch 'jvm-only\.jar' -or $currentSection -notmatch 'renamed-first\.jar' -or $currentSection -notmatch 'JVM loaded class TracedAttack' -or
    $currentSection -notmatch 'loader-listed\.jar' -or $currentSection -notmatch 'listed mod ID meteor-client' -or
    $currentSection -notmatch 'Only enabled match on disk' -or
    $currentSection -match 'disabled-mod' -or $linkedSection -match 'duplicate-id|legacy(?:-copy)?\.jar' -or
    $folderSection -notmatch 'duplicate-id\.jar' -or
    [regex]::Matches([string]$folderSection,'legacy(?:-copy)?\.jar').Count -ne 2 -or
    [regex]::Matches($currentSection, 'Mod ID wurst seen \| File unresolved').Count -ne 1 -or
    $currentSection -notmatch 'renamed-first\.jar \| entity from a hit result flows into an attack') {
    throw "Incorrect current instance summary.$([Environment]::NewLine)$currentSection"
}
$triggerFinding = [regex]::Match($report,'(?ms)^F\d+ \| renamed-first\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($currentSection -notmatch '(?m)^  Suspected cheat: Triggerbot-style auto-attack\r?$' -or
    $triggerFinding -notmatch '(?m)^  Why \(Triggerbot-style auto-attack\): An entity extracted from a hit result is passed to the attack call on a client tick\.' -or
    $triggerFinding -notmatch '(?m)^    Code: TracedAttack\.class' -or
    $triggerFinding -notmatch '(?m)^  Result: Loaded in Minecraft') {
    throw "Triggerbot evidence was not explained in the summary and detail. Report: $reportPath"
}
$sharedFinding = [regex]::Match($report,'(?ms)^F\d+ \| duplicate-id\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($sharedFinding -notmatch '(?m)^  Suspected cheat: Type undetermined\r?$' -or $sharedFinding -match 'Triggerbot-style auto-attack') {
    throw "A catalog ID or unrelated entity reference was presented as triggerbot behavior. Report: $reportPath"
}
$archiveSection = [regex]::Match($report,'(?ms)^Archives with unexpected extensions\r?\n.*?(?=^Windows history|^Process overlap)').Value
if ($archiveSection -notmatch 'unusual-mod\.tmp' -or $archiveSection -match '\.disabled' -or
    $report -notmatch 'disabled-mod\.jar\.disabled \(disabled on disk\)') {
    throw "Disabled archive was mislabeled. Report: $reportPath"
}

$expandedDownloads = Join-Path $workspace 'Expanded Downloads'
& $scanner -Combined -MinecraftDirectory $game -DownloadsDirectory $expandedDownloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 -ShowGenericReviewDetails | Out-Null
$expandedPath = Join-Path $expandedDownloads "Rain Check.log"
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
$movedPath = Join-Path $outside 'moved-copy.jar'
$comparedPath = Join-Path $downloads 'comparison-fixture.log'
[IO.File]::WriteAllText($comparedPath,($report -replace '(?m)^Rain Check(?=\r?$)',"Raincake's Checker").Replace("  Path: $jvmOnly","  Path: $movedPath"))
$comparison = (& $scanner -CompareReports $reportPath,$comparedPath) -join [Environment]::NewLine
if ($comparison -notmatch 'Same hash at another reported path' -or -not $comparison.Contains("$jvmOnly -> $movedPath")) {
    throw 'Report comparison did not preserve the original finding IDs and match the moved path by hash.'
}
$tokens = $null
$parseErrors = $null
$scannerAst = [Management.Automation.Language.Parser]::ParseFile($scanner,[ref]$tokens,[ref]$parseErrors)
foreach ($name in 'Format-SuspectedCheat','Get-TotemFindingType','Get-FindingHeadline','Get-FlagExplanation','Get-ReportSection','New-HtmlScanReport','Get-CheckerConfigPath') {
    $definition = $scannerAst.Find({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    },$true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
$configHome = Join-Path $workspace 'config'
$productName = 'Rain Check'
$currentConfig = Join-Path $configHome 'Rain Check/renames.json'
$priorConfig = Join-Path $configHome "Raincake's Checker/renames.json"
$olderConfig = Join-Path $configHome 'Rains Alt Checker/renames.json'
foreach ($path in $olderConfig, $priorConfig, $currentConfig) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    [IO.File]::WriteAllText($path, '{}')
    if ((Get-CheckerConfigPath 'renames.json' 'Rains Alt Checker') -ne $path) {
        throw "Rain Check did not prefer the latest available configuration."
    }
}
$markupFixture = '<img src="https://example.invalid/fixture" onerror="alert(1)">'
$encodedFixture = [Net.WebUtility]::HtmlEncode($markupFixture)
$fixtureHtml = New-HtmlScanReport 'Fixture' @($markupFixture) 'Fixture.log' $logHash @{}
if ($fixtureHtml.Contains($markupFixture) -or -not $fixtureHtml.Contains($encodedFixture)) {
    throw 'The HTML report must display untrusted evidence as text.'
}
$totemLabel = @(Format-SuspectedCheat @('AutoTotem indicator') @('Automatic totem equip | Mod ID totemequip'))
if ($totemLabel[0] -ne 'Suspected cheat: Auto Totem (identifier lead)' -or $totemLabel[1] -notmatch 'declares the totemequip mod ID') {
    throw 'A totem identifier was presented as a behavior match.'
}
$totemDescription = @('Automatic totem equip | Declared mod behavior')
$totemCode = @('AutoTotem indicator','Bytecode behavior: totem item check and explicit offhand swap from a client tick')
if ((Get-FindingHeadline @('AutoTotem indicator') $totemDescription) -ne 'Auto Totem (declared)' -or
    (Get-FindingHeadline $totemCode $totemDescription) -ne 'Auto Totem (offhand swap)' -or
    @(Format-SuspectedCheat $totemCode $totemDescription).Count -ne 2) {
    throw 'The report failed to give priority to stronger Auto Totem evidence.'
}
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
$drilldown = Get-Content -LiteralPath (Join-Path $diagnostic "Rain Check - JAR inspection.log") -Raw
if ($drilldown -notmatch 'File SHA-256: [A-F0-9]{64}' -or
    $drilldown -notmatch 'mod entrypoint reaches decrypted class definition' -or
    $drilldown -match 'duplicate-id\.jar|Minecraft accounts') { throw 'Single-file inspection did not stay scoped to the selected JAR.' }

$itemFixture = New-FixtureArchive 'item-behavior.jar' 'ItemBehaviorFixture' 'fixture-items'
$itemReport = Join-Path $workspace 'Item Diagnostic'
& $scanner -Combined -Offline -InspectJar $itemFixture -DownloadsDirectory $itemReport | Out-Null
$itemEvidence = Get-Content -LiteralPath (Join-Path $itemReport "Rain Check - JAR inspection.log") -Raw
foreach ($pattern in 'end crystal item check.*ItemBehaviorFixture\.place',
    'end crystal entity check.*ItemBehaviorFixture\.breakCrystal',
    'elytra and chest-slot checks.*ItemBehaviorFixture\.armor',
    'explicit offhand swap.*ItemBehaviorFixture\.offhand') {
    if ($itemEvidence -notmatch $pattern) { throw "Missing item evidence: $pattern" }
}
if ($itemEvidence -match 'elytra and chest-slot checks.*ItemBehaviorFixture\.display|explicit offhand swap.*ItemBehaviorFixture\.hotbar') {
    throw 'A read-only display or a hotbar swap received the wrong inventory flag.'
}

'PASS: launcher paths, JAR diagnostics, archive and log reuse, log-only JARs, module labels, bundle limits, current-session evidence, pack reloads, and report comparison'
} finally {
    $resolved = Get-Item -LiteralPath $workspace -ErrorAction SilentlyContinue
    $temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
    if ($resolved -and $resolved.FullName -eq $workspace -and $resolved.Parent.FullName -eq $temp -and
        $resolved.Name -match '^Rain Check Java Evidence [0-9a-f]{32}$' -and
        -not ($resolved.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved.FullName -Recurse -Force
    }
    if (Test-Path -LiteralPath $workspace) { throw 'Java test workspace was not cleaned up.' }
}
