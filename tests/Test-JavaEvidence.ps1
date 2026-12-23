# Windows PowerShell or PowerShell 7, plus a JDK with javac.
$ErrorActionPreference = 'Stop'
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'RainCheck.ps1'
. (Join-Path $PSScriptRoot 'ReportFixture.ps1')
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
    'net/minecraft/client/network/ClientPlayerInteractionManager.java' = 'package net.minecraft.client.network; public class ClientPlayerInteractionManager {public void attackEntity(net.minecraft.entity.Entity player, net.minecraft.entity.Entity target) {} public void interactBlock(Object target) {} public void interactItem(Object player, Object hand) {} public void clickSlot(int slot) {} public void clickSlot(int sync, int slot, int button, net.minecraft.screen.slot.SlotActionType action, net.minecraft.entity.player.PlayerEntity player) {} }'
    'net/minecraft/entity/decoration/EndCrystalEntity.java' = 'package net.minecraft.entity.decoration; public class EndCrystalEntity extends net.minecraft.entity.Entity {}'
    'net/minecraft/entity/EquipmentSlot.java' = 'package net.minecraft.entity; public enum EquipmentSlot { CHEST }'
    'net/minecraft/entity/player/PlayerEntity.java' = 'package net.minecraft.entity.player; public class PlayerEntity extends net.minecraft.entity.Entity { public net.minecraft.item.ItemStack getOffHandStack() { return null; } }'
    'net/minecraft/screen/slot/SlotActionType.java' = 'package net.minecraft.screen.slot; public enum SlotActionType { SWAP }'
    'net/minecraft/item/Items.java' = 'package net.minecraft.item; public class Items { public static final Object END_CRYSTAL = new Object(), ELYTRA = new Object(), TOTEM_OF_UNDYING = new Object(), FISHING_ROD = new Object(); }'
    'net/minecraft/item/ItemStack.java' = 'package net.minecraft.item; public class ItemStack { public boolean isOf(Object item) { return false; } }'
    'net/minecraft/client/MinecraftClient.java' = 'package net.minecraft.client; public class MinecraftClient { public Object crosshairTarget; public void setCameraEntity(net.minecraft.entity.Entity entity) {} }'
    'net/minecraft/entity/projectile/FishingBobberEntity.java' = 'package net.minecraft.entity.projectile; public class FishingBobberEntity { public boolean caughtFish; }'
    'net/minecraft/client/network/OtherClientPlayerEntity.java' = 'package net.minecraft.client.network; public class OtherClientPlayerEntity extends net.minecraft.entity.Entity {}'
    'net/minecraft/class_1297.java' = 'package net.minecraft; public class class_1297 {}'
    'net/minecraft/class_745.java' = 'package net.minecraft; public class class_745 extends class_1297 {}'
    'net/minecraft/class_310.java' = 'package net.minecraft; public class class_310 { public void method_1504(class_1297 entity) {} }'
    'net/minecraft/class_1536.java' = 'package net.minecraft; public class class_1536 { public boolean field_23232; }'
    'net/minecraft/class_1802.java' = 'package net.minecraft; public class class_1802 { public static Object field_8378; }'
    'net/minecraft/class_1799.java' = 'package net.minecraft; public class class_1799 { public boolean method_31574(Object item) { return false; } }'
    'net/minecraft/class_636.java' = 'package net.minecraft; public class class_636 { public void method_2919(Object player, Object hand) {} }'
    'WorldAutomationFixture.java' = @'
import net.minecraft.*;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraft.entity.projectile.FishingBobberEntity;
import net.minecraft.item.*;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class WorldAutomationFixture {
    ItemStack stack;
    FishingBobberEntity bobber;
    ClientPlayerInteractionManager manager;
    class_1799 mappedStack;
    class_1536 mappedBobber;
    class_636 mappedManager;
    void tick(ClientTickEvent event) {
        inspect();
    }
    void inspect() {
        if (stack.isOf(Items.FISHING_ROD) && bobber.caughtFish) manager.interactItem(null, null);
    }
    void mapped(ClientTickEvent event) {
        if (mappedStack.method_31574(class_1802.field_8378) && mappedBobber.field_23232) mappedManager.method_2919(null, null);
    }
}
'@
    'FishingHudFixture.java' = @'
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraft.entity.projectile.FishingBobberEntity;
import net.minecraft.item.*;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class FishingHudFixture {
    ItemStack stack;
    FishingBobberEntity bobber;
    ClientPlayerInteractionManager manager;
    void display(ClientTickEvent event) {
        if (stack.isOf(Items.FISHING_ROD) && bobber.caughtFish) System.out.println("Bite");
    }
    void separateUse(ClientTickEvent event) {
        if (stack.isOf(Items.FISHING_ROD) && bobber.caughtFish) System.out.println("Bite");
        manager.interactItem(null, null);
    }
}
'@
    'CameraControlFixture.java' = @'
import net.minecraft.*;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.network.OtherClientPlayerEntity;
import net.minecraft.entity.Entity;
public class CameraControlFixture {
    void attach(MinecraftClient game) {
        Entity camera = new OtherClientPlayerEntity();
        game.setCameraEntity(camera);
    }
    void mapped(class_310 game) { game.method_1504(new class_745()); }
}
'@
    'ReplayViewFixture.java' = @'
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.network.OtherClientPlayerEntity;
import net.minecraft.entity.Entity;
public class ReplayViewFixture {
    Object preview;
    void follow(MinecraftClient game, Entity trackedActor) {
        preview = new OtherClientPlayerEntity();
        game.setCameraEntity(trackedActor);
    }
    void replace(MinecraftClient game, Entity trackedActor) {
        Entity camera = new OtherClientPlayerEntity();
        preview = camera;
        camera = trackedActor;
        game.setCameraEntity(camera);
    }
}
'@
    'net/minecraftforge/event/TickEvent.java' = 'package net.minecraftforge.event; public class TickEvent { public static class ClientTickEvent {} }'
    'net/minecraftforge/fml/common/gameevent/TickEvent.java' = 'package net.minecraftforge.fml.common.gameevent; public class TickEvent { public static class ClientTickEvent {} }'
    'net/minecraft/client/Minecraft.java' = 'package net.minecraft.client; public class Minecraft {public Object field_71476_x; public void func_147116_af() {} }'
    'net/minecraft/network/ClientConnection.java' = 'package net.minecraft.network; public class ClientConnection {public void send(Object packet) {} }'
    'org/spongepowered/asm/mixin/Mixin.java' = 'package org.spongepowered.asm.mixin; import java.lang.annotation.*; @Retention(RetentionPolicy.CLASS) public @interface Mixin { Class<?>[] value(); }'
    'org/spongepowered/asm/mixin/injection/At.java' = 'package org.spongepowered.asm.mixin.injection; public @interface At { String value(); String target() default ""; }'
    'org/spongepowered/asm/mixin/injection/Inject.java' = 'package org.spongepowered.asm.mixin.injection; import java.lang.annotation.*; @Retention(RetentionPolicy.RUNTIME) public @interface Inject { String[] method(); At at(); boolean cancellable() default false; }'
    'org/spongepowered/asm/mixin/injection/callback/CallbackInfo.java' = 'package org.spongepowered.asm.mixin.injection.callback; public class CallbackInfo { public void cancel() {} }'
    'net/minecraft/network/packet/c2s/play/PlayerMoveC2SPacket.java' = 'package net.minecraft.network.packet.c2s.play; public class PlayerMoveC2SPacket { public static class LookAndOnGround extends PlayerMoveC2SPacket {} }'
    'V1.java' = @'
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class V1 {
    void tick(ClientTickEvent event) { new V2().read(); }
}
'@
    'V2.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
public class V2 {
    static void probe(EntityHitResult hit, ClientPlayerInteractionManager manager, Entity player) {
        Entity target = hit.getEntity();
        manager.attackEntity(player, target);
    }
    void read() { probe(null, null, null); }
}
'@
    'V0.java' = @'
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class V0 {
    void tick(ClientTickEvent event) { new V9().run(); }
}
'@
    'V9.java' = 'public class V9 { void run() { new V8().run(); } }'
    'V8.java' = 'public class V8 { void run() { new V2().read(); } }'
    'V3.java' = @'
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraft.network.ClientConnection;
import net.minecraft.network.packet.c2s.play.PlayerMoveC2SPacket;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class V3 {
    MinecraftClient game;
    ClientConnection link;
    ClientPlayerInteractionManager manager;
    void tick(ClientTickEvent event) {
        if (game.crosshairTarget == null) return;
        link.send(new PlayerMoveC2SPacket.LookAndOnGround());
        manager.interactBlock(null);
    }
}
'@
    'V7.java' = @'
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class V7 {
    void tick(ClientTickEvent event) { new V3().tick(event); }
}
'@
    'V4.java' = @'
import net.minecraft.client.MinecraftClient;
import net.minecraft.network.ClientConnection;
import net.minecraft.network.packet.c2s.play.PlayerMoveC2SPacket;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class V4 {
    MinecraftClient game;
    ClientConnection link;
    void tick(ClientTickEvent event) {
        if (game.crosshairTarget == null) return;
        link.send(new PlayerMoveC2SPacket.LookAndOnGround());
    }
}
'@
    'V5.java' = @'
import net.minecraft.network.ClientConnection;
import net.minecraft.network.packet.c2s.play.PlayerMoveC2SPacket;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.*;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(ClientConnection.class)
public class V5 {
    @Inject(method="send", at=@At("HEAD"), cancellable=true)
    void read(Object packet, CallbackInfo callback) {
        if (packet instanceof PlayerMoveC2SPacket) callback.cancel();
    }
}
'@
    'V6.java' = @'
import net.minecraft.network.ClientConnection;
import net.minecraft.network.packet.c2s.play.PlayerMoveC2SPacket;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.*;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(ClientConnection.class)
public class V6 {
    @Inject(method="send", at=@At("HEAD"))
    void read(Object packet, CallbackInfo callback) {
        if (packet instanceof PlayerMoveC2SPacket) System.out.println(packet);
    }
}
'@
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
    'Q7.java' = @'
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.item.Items;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class Q7 {
    PlayerEntity observed;
    void tick(ClientTickEvent event) {
        if (observed.getOffHandStack().isOf(Items.TOTEM_OF_UNDYING)) return;
        Runnable action = new M8();
        action.run();
    }
}
'@
    'D2.java' = 'public interface D2 { void apply(); }'
    'M8.java' = @'
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.screen.slot.SlotActionType;
public class M8 implements Runnable, D2 {
    ClientPlayerInteractionManager fixture;
    PlayerEntity observed;
    public void apply() { run(); }
    public void run() {
        PlayerEntity local = observed;
        fixture.clickSlot(0, 15, 40, SlotActionType.SWAP, local);
    }
}
'@
    'U4.java' = @'
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.item.Items;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class U4 {
    PlayerEntity observed;
    D2 selectedAtRuntime;
    void tick(ClientTickEvent event) {
        if (observed.getOffHandStack().isOf(Items.TOTEM_OF_UNDYING)) return;
        selectedAtRuntime.apply();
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
                $manifest.WriteLine('Class-Path: extra/dependency%20fixture.jar extra/missing.jar https://example.invalid/ignored.jar ../outside.jar')
                $manifest.WriteLine()
            } finally { $manifest.Dispose() }
        }
        if ($Class -eq 'SendHook') {
            $mixinFixtures = @{
                'fabric.mod.json' = '{"id":"fixture-send-hook","mixins":["fixture.mixins.json"]}'
                'fixture.mixins.json' = '{"client":["SendHook"],"refmap":"fixture.refmap.json"}'
                'fixture.refmap.json' = '{"mappings":{"SendHook":{"send(Ljava/lang/Object;)V":"Lnet/minecraft/class_2535;method_10743(Ljava/lang/Object;)V"}}}'
            }
            foreach ($name in $mixinFixtures.Keys) {
                $metadata = [IO.StreamWriter]::new($archive.CreateEntry($name).Open())
                try { $metadata.Write($mixinFixtures[$name]) } finally { $metadata.Dispose() }
            }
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
$dependency = New-FixtureArchive 'dependency-fixture.jar' 'DifferentEntity' 'inertia'
$dependencyDirectory = [IO.Directory]::CreateDirectory((Join-Path $mods 'extra')).FullName
$dependencyPath = Join-Path $dependencyDirectory 'dependency fixture.jar'
Move-Item -LiteralPath $dependency -Destination $dependencyPath
$different = New-FixtureArchive 'duplicate-id.jar' 'DifferentEntity' 'wurst'
$legacy = New-FixtureArchive 'legacy.jar' 'LegacyAttack' ''
Copy-Item -LiteralPath $legacy -Destination (Join-Path (Split-Path -Parent $legacy) 'legacy-copy.jar')
foreach ($fixture in (@{ 'same-size-catalog.jar' = 'bleachhack'; 'same-size-ordinary.jar' = 'plain-demo' }).GetEnumerator()) {
    $archive = [IO.Compression.ZipFile]::Open((Join-Path $mods $fixture.Key),'Create')
    try {
        $metadata = $archive.CreateEntry('fabric.mod.json',[IO.Compression.CompressionLevel]::NoCompression)
        $writer = [IO.StreamWriter]::new($metadata.Open())
        try { $writer.Write(('{{"id":"{0}"}}' -f $fixture.Value)) } finally { $writer.Dispose() }
    } finally { $archive.Dispose() }
}
$sameSizeCatalog,$sameSizeOrdinary = Get-Item -LiteralPath (Join-Path $mods 'same-size-catalog.jar'),(Join-Path $mods 'same-size-ordinary.jar')
if ($sameSizeCatalog.Length -ne $sameSizeOrdinary.Length) { throw 'Same-size archive fixtures differ in length.' }
$referencePack = Join-Path $workspace 'fixture.mrpack'
$packArchive = [IO.Compression.ZipFile]::Open($referencePack,'Create')
try {
    $packWriter = [IO.StreamWriter]::new($packArchive.CreateEntry('modrinth.index.json').Open())
    try {
        $referenceFiles = @(
            @{ path='mods/same-size-catalog.jar'; hashes=@{ sha512=(Get-FileHash -LiteralPath $sameSizeCatalog.FullName -Algorithm SHA512).Hash } }
            @{ path='mods/same-size-ordinary.jar'; hashes=@{ sha512=('0' * 128) } }
        )
        $packWriter.Write((@{formatVersion=1;game='minecraft';files=$referenceFiles} | ConvertTo-Json -Depth 5 -Compress))
    } finally { $packWriter.Dispose() }
} finally { $packArchive.Dispose() }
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
$cameraFixture = New-FixtureArchive 'neutral-view-tools.jar' 'CameraControlFixture' 'view-tools' -DeclareEntry
[void](New-FixtureArchive 'neutral-world-tools.jar' 'WorldAutomationFixture' 'world-tools' -DeclareEntry)
[void](New-FixtureArchive 'replay-viewer-control.jar' 'ReplayViewFixture' 'replay-control')
[void](New-FixtureArchive 'fishing-hud-control.jar' 'FishingHudFixture' 'fishing-control')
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
$coverPack = Join-Path $game 'resourcepacks/Cover Fixture'
$coverModels = [IO.Directory]::CreateDirectory((Join-Path $coverPack 'assets/minecraft/models/block')).FullName
[IO.File]::WriteAllText((Join-Path $coverPack 'pack.mcmeta'),'{"pack":{"description":"Fixture override","pack_format":46}}')
[IO.File]::WriteAllText((Join-Path $coverModels 'empty.json'),'{"parent":"minecraft:block/cube_all"}')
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
    "[$($when.AddSeconds(-15).ToString('o'))][info][class,load] EarlierFixture source: $jvmOnlyUri"
    "[$($when.ToString('o'))][info][class,load] TracedAttack source: $actualUri"
    "[$($when.ToString('o'))][info][class,load] RelatedFixture source: $jvmOnlyUri"
    "[$($when.ToString('o'))][info][class,load] CameraControlFixture source: $(([uri]$cameraFixture).AbsoluteUri)"
    "[$($when.ToString('o'))][$($fixturePid+5)][info][class,load] UnrelatedProcess source: $jvmOnlyUri"
    "[$($when.ToString('o'))][info][class,load] UnknownFixture source: $missingUri"
))
@(
    "[$($when.ToString('yyyy-MM-dd HH:mm:ss'))] [main/INFO]: Loading 2 mods:"
    ' - wurst 1.0'
    ' - meteor-client 1.0'
    "[$($when.ToString('HH:mm:ss'))] [Render thread/INFO]: Setting user: SharedLogIGN"
    "[$($when.ToString('yyyy-MM-dd HH:mm:ss'))] [Render thread/INFO]: Reloading ResourceManager: vanilla, file/Pack Fixture, file/Cover Fixture"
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
    if ($banFixtureRoots -and $Filter -like "*javaw.exe*") {
        for ($index = 0; $index -lt $banFixtureRoots.Count; $index++) {
            [pscustomobject]@{
                ProcessId=$fixturePid + 1 + $index; CreationDate=$fixtureStarted; ExecutablePath=$null
                CommandLine=('"C:\Java\bin\javaw.exe" net.minecraft.client.main.Main --gameDir "{0}"' -f $banFixtureRoots[$index])
            }
        }
    } elseif (-not $disableFixtureProcess -and $Filter -like "*javaw.exe*") {
        [pscustomobject]@{
            ProcessId=$fixturePid; CreationDate=$fixtureStarted; ExecutablePath=$null
            CommandLine=('"C:\Java\bin\javaw.exe" "-Xlog:class+load:file={0}:time,tags" -cp "{2}" net.minecraft.client.main.Main --gameDir "{1}" --version 1.21.11' -f
                (Join-Path $logs 'class-%p.log'), $game, $actual)
        }
    }
}
function Get-Process {
    [CmdletBinding()]param($Id,$Name)
    if ($Id -eq $fixturePid) { throw 'Fixture does not open a real process.' }
}

& $scanner -Combined -TraceArchive $jvmOnly -MinecraftDirectory $game -DownloadsDirectory $downloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 4 -TestWindowMinutes 1 | Out-Null
$reportPath = Get-FixtureReportLog $downloads
$report = Get-Content -LiteralPath $reportPath -Raw
$matchLoads = [regex]::Match($report,'(?ms)^Mod load \(\d+\)\r?\n.*?(?=^Native module load)').Value
if ($matchLoads -notmatch "Minecraft PID $fixturePid .*Class RelatedFixture .*jvm-only\.jar.*bytes at load time unverified" -or
    $matchLoads -notmatch 'Class TracedAttack .*renamed-first\.jar' -or
    $matchLoads -notmatch 'Class EarlierFixture .*jvm-only\.jar' -or
    $matchLoads -match 'DifferentEntity|UnrelatedProcess|loader-listed\.jar|meteor-client') {
    throw "Session attribution promoted a file-only or pre-launch mod, or missed a class load for the correct JVM. $matchLoads"
}
foreach ($pattern in 'client tick reaches a fishing rod check.*WorldAutomationFixture\.tick via WorldAutomationFixture\.inspect',
    'client tick reaches a fishing rod check.*WorldAutomationFixture\.mapped',
    'code sets the camera to a new client player entity.*CameraControlFixture\.attach',
    'code sets the camera to a new client player entity.*CameraControlFixture\.mapped') {
    if ($report -notmatch $pattern) { throw "Missing behavior evidence: $pattern" }
}
if ($matchLoads -notmatch 'Class CameraControlFixture .*neutral-view-tools\.jar' -or
    $matchLoads -match 'neutral-world-tools\.jar' -or
    $report -match '(?:client tick reaches a fishing rod check|code sets the camera to a new client player entity).*?(?:FishingHudFixture|ReplayViewFixture)') {
    throw 'Fishing or camera review evidence was confused with a benign control or JVM load.'
}
if (-not $report.Contains("Path: $dependencyPath") -or
    -not $report.Contains("Manifest Class-Path reference | Declared by $actual | Load unverified by this reference") -or
    -not $report.Contains("Manifest Class-Path archive unavailable: $(Join-Path $dependencyDirectory 'missing.jar')") -or
    $report.Contains('example.invalid') -or $report -match 'Manifest Class-Path archive unavailable: [^\r\n]+outside\.jar') {
    throw 'The startup manifest dependency was missed or attributed incorrectly.'
}
$htmlPath = [IO.Path]::ChangeExtension($reportPath, '.html')
$html = Get-Content -LiteralPath $htmlPath -Raw
$sessionHtml = [regex]::Match($html,'(?s)<section id="match".*?</section>').Value
$flagsHtml = [regex]::Match($html,'(?s)<section id="findings".*?</section>').Value
if ($flagsHtml -notmatch 'Possible fishing automation' -or $flagsHtml -notmatch 'Possible detached camera' -or
    $sessionHtml -notmatch 'Class CameraControlFixture .*neutral-view-tools\.jar' -or
    $sessionHtml -match 'neutral-world-tools\.jar|Possible detached camera' -or
    $report -notmatch 'Suspected cheat: Possible fishing automation' -or $report -notmatch 'Suspected cheat: Possible detached camera') {
    throw 'The HTML and log must label both review findings and keep feature flags separate from JVM load evidence.'
}
$scriptMatch = [regex]::Match($html,'(?s)<script>(?<source>.*?)</script>')
$scriptHasher = [Security.Cryptography.SHA256]::Create()
try {
    $expectedScriptHash = [Convert]::ToBase64String($scriptHasher.ComputeHash(
        [Text.Encoding]::UTF8.GetBytes($scriptMatch.Groups['source'].Value)))
} finally { $scriptHasher.Dispose() }
if (-not $scriptMatch.Success -or -not $html.Contains("script-src 'sha256-$expectedScriptHash'") -or
    -not $html.Contains('<section id="overview"') -or -not $html.Contains('href="#output"') -or
    -not $html.Contains('<section id="output"')) {
    throw 'The HTML report lost its offline navigation or the browser would block its script.'
}
$logHash = (Get-FileHash -LiteralPath $reportPath).Hash
if (-not (Get-Item -LiteralPath $htmlPath).IsReadOnly -or
    -not $html.Contains("Log SHA-256 $logHash") -or
    -not $html.Contains('Loaded in current instance') -or
    -not $html.Contains('JVM loaded class TracedAttack') -or
    -not $html.Contains('aria-label="Filter findings"') -or
    -not $html.Contains('Why it matched') -or
    -not $html.Contains('<h3>Evidence summary</h3>') -or
    -not $html.Contains('Match use: Unverified by this file finding.') -or
    -not $html.Contains('Copy finding') -or
    -not $html.Contains('Content-Security-Policy')) { throw 'HTML report lost evidence, integrity information, or read-only permissions.' }
foreach ($expected in @(
    'Archive trace', 'Result: Listed in Findings.',
    'entity from a hit result flows into an attack', '1 | Declared Mixin hooks',
    'target access before an attack in a method reachable from a client tick | LegacyAttack.class',
    "JVM loaded class TracedAttack from this archive | PID $fixturePid",
    "Java session | PID $fixturePid | Vanilla-style entrypoint | game 1.21.11",
    'Read 8 lines across 2 logs and linked 5 flagged archives',
    'Archives referenced by logs: 2 added to inspection | 1 unavailable',
    "Archive unavailable | JVM class load | $missing",
    "JVM loaded class RelatedFixture from this archive | PID $fixturePid",
    'File modified after this record', 'Previously loaded bytes unverified',
    'TriggerBot [RelatedFixture.registry, constant XOR]', 'RelatedFixture.registry, string constant',
    "Path: $jvmOnly", "Path: $loaderOnly", 'Loader discovery named this archive for loader-path-test',
    'Wurst in META-INF/jars/example-17.jar', 'Loader-declared archive missing: META-INF/jars/missing.jar',
    "Current instance pack reload | PID $fixturePid", 'Pack folder timestamp after reload', 'Selection | Listed in options.txt',
    "Higher-priority pack contains the same asset on disk | assets/minecraft/models/block/empty.json | $coverPack",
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
    $triggerFinding -notmatch '(?m)^  Result: Loaded in Minecraft' -or
    $triggerFinding -notmatch '(?m)^  Evidence basis: Static code supports the flagged behavior\.' -or
    $triggerFinding -notmatch '(?m)^  Runtime context: Current Minecraft load recorded by JVM class-load log\.' -or
    $triggerFinding -notmatch '(?m)^  Match use: Unverified by this file finding\.') {
    throw "Triggerbot evidence was not explained in the summary and detail. Report: $reportPath"
}
$sharedFinding = [regex]::Match($report,'(?ms)^F\d+ \| duplicate-id\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($sharedFinding -notmatch '(?m)^  Suspected cheat: Type undetermined\r?$' -or $sharedFinding -match 'Triggerbot-style auto-attack') {
    throw "A catalog ID or unrelated entity reference was presented as triggerbot behavior. Report: $reportPath"
}
$loaderFinding = [regex]::Match($report,'(?ms)^F\d+ \| (?:loader-listed\.jar|disabled-mod\.jar\.disabled)\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($loaderFinding -notmatch '(?m)^  Runtime context: The current log lists a mod ID\. The exact archive load remains unverified\.' -or
    $loaderFinding -match '(?m)^  Result: Loaded in Minecraft') {
    throw "Incorrect evidence summary for the mod ID listing.`n$loaderFinding"
}
$archiveSection = [regex]::Match($report,'(?ms)^Archives with unexpected extensions\r?\n.*?(?=^Windows history|^Process overlap)').Value
if ($archiveSection -notmatch 'unusual-mod\.tmp' -or $archiveSection -match '\.disabled' -or
    $report -notmatch 'disabled-mod\.jar\.disabled \(disabled on disk\)') {
    throw "Disabled archive was mislabeled. Report: $reportPath"
}

$expandedDownloads = Join-Path $workspace 'Expanded Downloads'
& $scanner -Combined -TraceArchive $jvmOnly -MinecraftDirectory $game -DownloadsDirectory $expandedDownloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 -ShowGenericReviewDetails -ReferencePack $referencePack | Out-Null
$expandedPath = Get-FixtureReportLog $expandedDownloads
$expanded = Get-Content -LiteralPath $expandedPath -Raw
if (-not $expanded.Contains("Instance: $game | 1 match | 1 differ") -or
    -not $expanded.Contains("SHA-512 differs from reference | $($sameSizeOrdinary.FullName)")) {
    throw 'The modpack reference comparison did not preserve separate matching and changed files.'
}
$catalogHash = (Get-FileHash -LiteralPath $sameSizeCatalog.FullName).Hash
foreach ($output in $report,$expanded) {
    if (-not $output.Contains("Path: $($sameSizeCatalog.FullName)") -or
        -not $output.Contains("Scan SHA-256: $catalogHash") -or $output.Contains("  Path: $($sameSizeOrdinary.FullName)")) {
        throw 'Equal-length archives shared a finding or lost their file hash.'
    }
}
foreach ($expected in @(
    '@Inject target send(Ljava/lang/Object;)V, send at HEAD in Lnet/minecraft/network/ClientConnection;',
    'Declared Mixin mapping: send(Ljava/lang/Object;)V -> Lnet/minecraft/class_2535;method_10743(Ljava/lang/Object;)V',
    'send-hook.jar',
    'entity from a hit result flows into an attack',
    "JVM loaded class TracedAttack from this archive | PID $fixturePid"
)) {
    if (-not $expanded.Contains($expected)) { throw "Expanded report lost evidence: $expected. Report: $expandedPath" }
}
$expandedWithoutPack = $expanded -replace '(?ms)^Reference modpack comparison\r?\n.*?(?=^[^\r\n]+\r?\n-{3,}\r?$)'
if ($report.Length -ge $expandedWithoutPack.Length -or $expandedWithoutPack -match 'ordinary-observer\.jar|JVM loaded class DifferentEntity') {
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
foreach ($name in 'Format-SuspectedCheat','Get-TotemFindingType','Get-FindingHeadline','Get-FlagExplanation','Get-TicketModuleLabelEvidence','Get-ReportSection','New-HtmlScanReport','Format-InputTrace','Get-CheckerConfigPath','Get-RecycleFindingMetadata','Get-PostLaunchFileChange') {
    $definition = $scannerAst.Find({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    },$true)
    . ([scriptblock]::Create($definition.Extent.Text))
}
$moduleExcerpt = Get-TicketModuleLabelEvidence @(
    'Related module labels | AutoCrystal [Fixture.text, string constant]; KillAura [Fixture.label, constant XOR]'
    'Related module labels | AimAssist [Fixture.roll, rolling XOR]'
    'Unrelated evidence | excluded'
)
if ($moduleExcerpt -ne 'Related module labels | AimAssist [Fixture.roll, rolling XOR]; KillAura [Fixture.label, constant XOR]; AutoCrystal [Fixture.text, string constant]') {
    throw 'The ticket excerpt did not prioritize recovered module labels.'
}
$jvmFindingId = [regex]::Match($report, '(?m)^(F\d+) \| jvm-only\.jar \| ').Groups[1].Value
$builtOverview = [regex]::Match($html,'(?s)<section id="overview".*?</section>').Value
if (-not $builtOverview.Contains([Net.WebUtility]::HtmlEncode($jvmOnly)) -or
    -not $report.Contains("Loaded archive path: $jvmOnly")) {
    throw 'The loaded archive path was lost from the log or Overview.'
}
$copiedFindings = [Net.WebUtility]::HtmlDecode($html)
if (-not $jvmFindingId -or $copiedFindings -notmatch "(?m)<pre hidden data-short-copy>$jvmFindingId \| jvm-only\.jar\r?\nRelated module labels \| TriggerBot \[RelatedFixture\.registry, constant XOR\]") {
    throw 'The HTML ticket copy did not put recovered module labels first.'
}
$recordedPath = 'C:\Fixtures\sample.exe'
$recordedAt = Get-Date
$launchRecord = [pscustomobject]@{ Path=$recordedPath; At=$recordedAt }
$changedPath = [pscustomobject]@{ Path=$recordedPath; At=$recordedAt.AddSeconds(1) }
$sameName = [pscustomobject]@{ Path='E:\Other\sample.exe'; At=$recordedAt.AddSeconds(1) }
$oldChange = [pscustomobject]@{ Path=$recordedPath; At=$recordedAt.AddSeconds(-1) }
if (Get-PostLaunchFileChange $recordedPath @($launchRecord) @($sameName,$oldChange)) { throw 'File changes were falsely linked to a prior launch.' }
if ((Get-PostLaunchFileChange $recordedPath @($launchRecord) @($sameName,$changedPath)).Change -ne $changedPath) {
    throw 'The later change at the recorded launch path was lost.'
}
$recycleRecord = [pscustomobject]@{ Path='C:\Users\Sample\Downloads\original.jar'; Bytes=1234; At=Get-Date }
$recyclePayload = [pscustomobject]@{ Length=1234; PSIsContainer=$false; Attributes=[IO.FileAttributes]::Normal }
if ((Get-RecycleFindingMetadata $recycleRecord $recyclePayload).Path -ne $recycleRecord.Path) {
    throw 'The original path was not recovered from matching Recycle Bin metadata.'
}
$recyclePayload.Length = 1235
if (Get-RecycleFindingMetadata $recycleRecord $recyclePayload) { throw 'A different-size payload was attributed to Recycle Bin metadata.' }
$recyclePayload.Length = 1234
$recyclePayload.Attributes = [IO.FileAttributes]::ReparsePoint
if (Get-RecycleFindingMetadata $recycleRecord $recyclePayload) { throw 'A linked payload was attributed to Recycle Bin metadata.' }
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
$publishedFixture = Join-Path $workspace 'published-combat.jar'
$timeoutFixture = Join-Path $workspace 'ordinary.jar.disabled'
$modFixtures = @(
    @{File=$publishedFixture;Root=$workspace;Ids=@('combatfixture');Activity=@{Current='Unknown';LastSeen='Unknown'}},
    @{File=$timeoutFixture;Root=$workspace;Ids=@();Activity=@{Current='Disabled';LastSeen='Never observed'}}
)
$fixtureHtml = New-HtmlScanReport 'Fixture' @('Rain Check') 'Fixture.log' $logHash @{
    Mods=$modFixtures
    Findings=@(@{Id='F001';Name='published-combat.jar';Headline='Possible Auto Totem';Paths=@($publishedFixture);Details=@('Test bytecode evidence')})
    Modrinth=@{$publishedFixture='Exact release match (fixture)';$timeoutFixture='Lookup unavailable (request failed).'}
    Megabase=@{$publishedFixture='SHA-1 database match (fixture).';$timeoutFixture='Skipped by scan options.'}
}
if ($fixtureHtml -notmatch 'data-category="flagged"><summary>published-combat\.jar<small class="mod-verification"><span>Verified on Modrinth</span><span>Verified on Megabase</span></small><small class="mod-finding">Possible Auto Totem' -or
    $fixtureHtml -match 'ordinary\.jar\.disabled[^<]*<small class="mod-verification">' -or
    $fixtureHtml -notmatch 'Megabase: Skipped by scan options') {
    throw 'Release labels were missing, misplaced, or shown for an unverified archive.'
}
$overviewFixture = @(
    'Native file review'
    '------------------'
    '  Running process observed | PID 23 | Executable path only | Executable path: C:\Fixture & Tools\ipc.exe'
    'Minecraft input trace'
    '---------------------'
)
$inputAt = [datetimeoffset]'2026-12-22T19:44:05Z'
$overviewFixture += @(Format-InputTrace @{ Rows=@(@{
    Pid=30; Keyboard=1; Mouse=0; First=$inputAt; Last=$inputAt
    MinecraftPath='C:\Fixture\javaw.exe'; SenderPath='C:\Fixture\unverified-sender.exe'
}) })
$overviewEvidence = @{
    Findings=@(@{
        Id='F001'; Name='published-combat.jar'; Headline='Possible Auto Totem'; Paths=@($publishedFixture)
        ExactMatch=$true; Current='Mod ID listed by loader this session'; Details=@('Test bytecode evidence')
    })
}
$overviewHtml = New-HtmlScanReport 'Fixture' $overviewFixture 'Fixture.log' $logHash $overviewEvidence
$overview = [regex]::Match($overviewHtml,'(?s)<section id="overview".*?</section>').Value
foreach ($expected in 'What was verified','No SHA-256-matched executable launch','Their file identity is unverified',
    'No JVM class-load record for a flagged file','Input delivery unverified','Sender unverified',
    'C:\Fixture &amp; Tools\ipc.exe','Minecraft executable path: C:\Fixture\javaw.exe') {
    if (-not $overview.Contains($expected)) { throw "Overview did not distinguish review evidence: $expected" }
}
if ($overview.Contains('published-combat.jar') -or $overviewHtml.Contains('unverified-sender.exe') -or $overviewHtml -notmatch '<h2>Flagged files</h2>') {
    throw 'The flagged file details did not stay in their own section.'
}
$overviewEvidence.Findings[0].Current = 'Loaded in current instance (class-load record)'
$overviewEvidence.Findings[0].Paths += 'C:\Fixture\another-copy.jar'
$overviewEvidence.Findings[0].LoadedArchives = @(@{Path=$publishedFixture; Records=@('JVM class-load log: C:\Fixture\classes.log:18')})
$overviewFixture[2] = '  Execution verified by matching SHA-256 and path | Sysmon event 1, record 739 | PID 23 | Executable path: C:\Fixture & Tools\ipc.exe'
$overviewFixture += @(Format-InputTrace @{ Rows=@(@{
    Pid=30; SenderPid=23; Receipt=$inputAt; TriggeredAt=$inputAt.AddMilliseconds(-20)
    MinecraftPath='C:\Fixture\javaw.exe'; SenderPath='C:\Fixture & Tools\ipc.exe'
}) })
$overviewHtml = New-HtmlScanReport 'Fixture' $overviewFixture 'Fixture.log' $logHash $overviewEvidence
$overview = [regex]::Match($overviewHtml,'(?s)<section id="overview".*?</section>').Value
foreach ($expected in '1 SHA-256-matched launch record','one flagged file group to a class loaded','Verified delivery in a controlled test','Sender unverified',
    'JVM class-load log: C:\Fixture\classes.log:18','Sender executable path: C:\Fixture &amp; Tools\ipc.exe') {
    if (-not $overview.Contains($expected)) { throw "Overview omitted verified evidence: $expected" }
}
if ($overview.Contains('another-copy.jar')) { throw 'An unverified copy was presented as the loaded archive.' }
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
    (Join-Path $fixtureHome '.feather/logs'),
    (Join-Path $fixtureHome 'MultiMC/instances/Legacy/minecraft/logs'),
    (Join-Path $multiGame 'logs')
)
foreach ($path in $launcherLogs) { [void][IO.Directory]::CreateDirectory($path) }
[void][IO.Directory]::CreateDirectory((Join-Path $fixtureHome 'MultiMC/instances/Unused/minecraft'))
$discovered = @(Get-AdditionalLauncherLogs $fixtureHome $fixtureData $game)
$unexpected = Compare-Object ($launcherLogs | Sort-Object) ($discovered | Sort-Object)
if ($unexpected) { throw "Unexpected launcher log discovery: $($unexpected.InputObject -join ', ')" }
$diagnostic = Join-Path $workspace 'JAR Diagnostic'
& $scanner -Combined -Offline -InspectJar $loader -DownloadsDirectory $diagnostic | Out-Null
$drilldown = Get-Content -LiteralPath (Get-FixtureReportLog $diagnostic 'Rain Check - JAR inspection') -Raw
if ($drilldown -notmatch 'File SHA-256: [A-F0-9]{64}' -or
    $drilldown -notmatch 'mod entrypoint reaches decrypted class definition' -or
    $drilldown -match 'duplicate-id\.jar|Minecraft accounts') { throw 'Single-file inspection did not stay scoped to the selected JAR.' }

$recheckSource = Join-Path $workspace 'prior-jar.log'
$loaderHash = (Get-FileHash -LiteralPath $loader).Hash
[IO.File]::WriteAllLines($recheckSource,@('Rain Check','Findings that need review (1)','--------------------',
    'F001 | Fixture archive',"  Path: $loader","  Scan SHA-256: $loaderHash"))
$jarRecheckOutput = Join-Path $workspace 'JAR Recheck'
& $scanner -RecheckReport $recheckSource -FindingId F001 -DownloadsDirectory $jarRecheckOutput -Offline | Out-Null
$checkedJar = Get-Content -LiteralPath (Get-FixtureReportLog $jarRecheckOutput 'Rain Check - JAR inspection') -Raw
if ($checkedJar -notmatch 'Identical bytes at the earlier path' -or $checkedJar -notmatch 'mod entrypoint reaches decrypted class definition') {
    throw 'JAR recheck failed to compare the file and inspect its bytecode.'
}

$itemFixture = New-FixtureArchive 'item-behavior.jar' 'ItemBehaviorFixture' 'fixture-items'
$itemReport = Join-Path $workspace 'Item Diagnostic'
& $scanner -Combined -Offline -InspectJar $itemFixture -DownloadsDirectory $itemReport | Out-Null
$itemEvidence = Get-Content -LiteralPath (Get-FixtureReportLog $itemReport 'Rain Check - JAR inspection') -Raw
foreach ($pattern in 'end crystal item check.*ItemBehaviorFixture\.place',
    'end crystal entity check.*ItemBehaviorFixture\.breakCrystal',
    'elytra and chest-slot checks.*ItemBehaviorFixture\.armor',
    'explicit offhand swap.*ItemBehaviorFixture\.offhand') {
    if ($itemEvidence -notmatch $pattern) { throw "Missing item evidence: $pattern" }
}
if ($itemEvidence -match 'elytra and chest-slot checks.*ItemBehaviorFixture\.display|explicit offhand swap.*ItemBehaviorFixture\.hotbar') {
    throw 'A read-only display or a hotbar swap received the wrong inventory flag.'
}

function Test-ArchiveStructure([string]$Name, [hashtable]$Manifest, [hashtable]$Entries, [string]$Expected) {
    $path = Join-Path $workspace "$Name.jar"
    $archive = [IO.Compression.ZipFile]::Open($path,'Create')
    try {
        foreach ($entry in $Entries.Keys) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $classes $Entries[$entry]), $entry)
        }
        $writer = [IO.StreamWriter]::new($archive.CreateEntry('fabric.mod.json').Open())
        try { $writer.Write(($Manifest | ConvertTo-Json -Depth 5 -Compress)) } finally { $writer.Dispose() }
    } finally { $archive.Dispose() }
    $output = Join-Path $workspace "$Name report"
    & $scanner -Combined -Offline -InspectJar $path -DownloadsDirectory $output | Out-Null
    $evidence = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $output 'Rain Check - JAR inspection')
    if ($Expected -and $evidence -notmatch [regex]::Escape($Expected)) { throw "Expected $Expected in $Name" }
    if (-not $Expected -and $evidence -match 'Argon namespace and ImmediatelyFast mod ID|Meteor addon entrypoint|Performance mod ID with combat automation evidence|Input or overlay library alongside combat code') {
        throw "Standalone metadata or a library produced a finding in $Name"
    }
}
Test-ArchiveStructure 'argon-structure' @{id='immediatelyfast'} @{
    'dev/lvstrng/argon/Fixture.class'='DifferentEntity.class'
} 'Argon namespace and ImmediatelyFast mod ID'
Test-ArchiveStructure 'performance-mod-control' @{id='immediatelyfast'} @{
    'DifferentEntity.class'='DifferentEntity.class'
} ''
Test-ArchiveStructure 'meteor-addon' @{id='fixture-addon';entrypoints=@{meteor=@(@{value='fixture.Addon'})}} @{
    'fixture/Addon.class'='DifferentEntity.class'
} 'Meteor addon entrypoint'
Test-ArchiveStructure 'missing-addon-entrypoint' @{id='fixture';entrypoints=@{meteor=@('fixture.Absent')}} @{
    'DifferentEntity.class'='DifferentEntity.class'
} ''
Test-ArchiveStructure 'performance-id-with-combat' @{id='sodium'} @{
    'TracedAttack.class'='TracedAttack.class'
} 'Performance mod ID with combat automation evidence'
Test-ArchiveStructure 'combat-with-input-library' @{id='fixture'} @{
    'TracedAttack.class'='TracedAttack.class'
    'org/jnativehook/Fixture.class'='DifferentEntity.class'
} 'Input or overlay library alongside combat code'
Test-ArchiveStructure 'input-library-control' @{id='fixture'} @{
    'org/jnativehook/Fixture.class'='DifferentEntity.class'
    'imgui/Fixture.class'='DifferentEntity.class'
} ''

foreach ($mode in 'main','named-section') {
    $variant = Join-Path $workspace "multi-release-$mode.jar"
    $archive = [IO.Compression.ZipFile]::Open($variant,'Create')
    try {
        $manifest = [IO.StreamWriter]::new($archive.CreateEntry('META-INF/MANIFEST.MF').Open())
        try {
            if ($mode -eq 'main') { $manifest.Write("Manifest-Version: 1.0`r`nMulti-Release: true`r`n`r`n") }
            else { $manifest.Write("Manifest-Version: 1.0`r`n`r`nName: TracedAttack.class`r`nMulti-Release: true`r`n`r`n") }
        } finally { $manifest.Dispose() }
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $classes 'DifferentEntity.class'),'DifferentEntity.class')
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $classes 'TracedAttack.class'),'META-INF/versions/21/TracedAttack.class')
    } finally { $archive.Dispose() }
    $output = Join-Path $workspace "Multi-release $mode"
    & $scanner -Combined -Offline -InspectJar $variant -DownloadsDirectory $output | Out-Null
    $variantReport = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $output 'Rain Check - JAR inspection')
    if ($mode -eq 'main' -and ($variantReport -notmatch 'Java 21\+ class view > META-INF/versions/21/TracedAttack\.class' -or
        $variantReport -notmatch 'Views inspected: base, Java 21\+')) { throw 'Versioned combat evidence lost its effective class view.' }
    if ($mode -eq 'named-section' -and $variantReport -match 'class view >|Views inspected:') { throw 'A manifest named section enabled multi-release selection.' }
    if ($variantReport -notmatch 'Bytecode behavior: entity from a hit result flows into an attack') {
        throw 'The existing raw class scan lost versioned bytecode evidence.'
    }
}

function New-BehaviorFixture([string]$Name, [string[]]$OuterClasses, [string[]]$BundleClasses) {
    $path = Join-Path $workspace $Name
    $archive = [IO.Compression.ZipFile]::Open($path,'Create')
    try {
        foreach ($class in $outerClasses) {
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,(Join-Path $classes "$class.class"),"$class.class")
        }
        if ($BundleClasses) {
            $bundlePath = Join-Path $workspace ($Name + '-nested.jar')
            $bundle = [IO.Compression.ZipFile]::Open($bundlePath,'Create')
            try {
                foreach ($class in $BundleClasses) {
                    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($bundle,(Join-Path $classes "$class.class"),"$class.class")
                }
            } finally { $bundle.Dispose() }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$bundlePath,'META-INF/jars/runtime-tools.jar')
            $manifest = [IO.StreamWriter]::new($archive.CreateEntry('fabric.mod.json').Open())
            try { $manifest.Write('{"id":"fixture-declared","jars":[{"file":"META-INF/jars/runtime-tools.jar"}]}') } finally { $manifest.Dispose() }
        }
    } finally { $archive.Dispose() }
    $path
}
$behaviorChecks = @(
    @{Name='unnamed-dispatch.jar'; Outer=@('Q7','D2','M8'); Expected='totem checks in code connected.*Q7\.tick.*M8\.run'}
    @{Name='ordinary-bundle.jar'; Outer=@('Q7','D2'); Bundle=@('M8'); Expected='totem checks connected to an explicit offhand swap across declared bundles.*Q7\.tick.*runtime-tools\.jar > M8\.run'}
    @{Name='unresolved-receiver.jar'; Outer=@('U4','D2','M8'); Reject='totem checks .*explicit offhand swap|U4\.tick.*M8\.apply'}
    @{Name='utils-one.jar'; Outer=@('V1','V2'); Expected='entity from a hit result flows into an attack'}
    @{Name='four-helpers.jar'; Outer=@('V0','V9','V8','V2'); Expected='entity from a hit result flows into an attack[^\r\n]*V0\.tick'}
    @{Name='utils-two.jar'; Outer=@('V1'); Bundle=@('V2'); Expected='entity from a hit result flows into an attack across declared bundles'}
    @{Name='utils-three.jar'; Outer=@('V3'); Expected='target-linked rotation packet send with connected combat or placement'}
    @{Name='utils-bundle.jar'; Outer=@('V7'); Bundle=@('V3'); Expected='target-linked rotation packet send with connected combat or placement across declared bundles'}
    @{Name='utils-four.jar'; Outer=@('V4'); Reject='target-linked rotation packet send with connected combat or placement'}
    @{Name='utils-five.jar'; Outer=@('V5'); Expected='gameplay packet type check and callback cancellation'}
    @{Name='utils-six.jar'; Outer=@('V6'); Reject='gameplay packet type check and callback cancellation'}
)
$dispatchFixtures = @(foreach ($check in $behaviorChecks) {
    $jar = New-BehaviorFixture $check.Name $check.Outer $check.Bundle
    $out = Join-Path $workspace ($check.Name + '-review')
    & $scanner -Combined -Offline -InspectJar $jar -DownloadsDirectory $out | Out-Null
    $inspection = Get-Content -LiteralPath (Get-FixtureReportLog $out 'Rain Check - JAR inspection') -Raw
    if ($check.Expected -and $inspection -notmatch $check.Expected) {
        throw "Missing expected evidence for $($check.Name). Report: $inspection"
    }
    if ($check.Reject -and $inspection -match $check.Reject) {
        throw "Unexpected behavior evidence for $($check.Name). Report: $inspection"
    }
    $jar
})
$dispatchGame = Join-Path $workspace 'Clean dispatch instance'
$dispatchMods = Join-Path $dispatchGame 'mods'
[void][IO.Directory]::CreateDirectory($dispatchMods)
foreach ($jar in $dispatchFixtures) { [IO.File]::Copy($jar,(Join-Path $dispatchMods ([IO.Path]::GetFileName($jar)))) }
$dispatchReports = Join-Path $workspace 'Dispatch scan'
$disableFixtureProcess = $true
& $scanner -Combined -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $dispatchGame -DownloadsDirectory $dispatchReports | Out-Null
$dispatchReport = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $dispatchReports)
foreach ($check in $behaviorChecks | Where-Object Expected) {
    $name = $check.Name
    if (-not $dispatchReport.Contains("Path: $(Join-Path $dispatchMods $name)")) {
        throw "Regular combined scan missed the behavior-only archive $name."
    }
}
if ($dispatchReport.Contains("Path: $(Join-Path $dispatchMods 'unresolved-receiver.jar')")) {
    throw 'Regular scan attributed an action to an unresolved runtime receiver.'
}

$primaryBanRoot = Join-Path $workspace 'Normal instance'
$copyBanRoot = Join-Path $workspace '$Recycle.Bin/Copy'
$otherBanRoot = Join-Path $workspace 'Other account instance'
$copyPaths = @(foreach ($root in $primaryBanRoot,$copyBanRoot,$otherBanRoot) {
    $fixtureLogs = [IO.Directory]::CreateDirectory((Join-Path $root 'logs')).FullName
    $path = Join-Path $fixtureLogs '2026-07-21-1.log.gz'
    $stream = [IO.File]::Create($path)
    try {
        $gzip = [IO.Compression.GZipStream]::new($stream,[IO.Compression.CompressionMode]::Compress,$true)
        $writer = [IO.StreamWriter]::new($gzip)
        try {
            $account = if ($root -eq $otherBanRoot) { 'OtherAccount' } else { 'FixtureAccount' }
            $writer.WriteLine("[00:43:55] [Render thread/INFO]: Setting user: $account")
            $writer.WriteLine('[00:43:56] [Render thread/INFO]: Connecting to mc.example.org, 25565')
            $writer.WriteLine('[00:43:57] [Render thread/WARN]: Disconnected from server: You are banned from this server.')
            if ($root -eq $primaryBanRoot) {
                $writer.WriteLine('[00:45:57] [Render thread/WARN]: Disconnected from server: You are banned from this server.')
            }
        } finally { $writer.Dispose() }
    } finally { $stream.Dispose() }
    $path
})
$banFixtureRoots = @($copyBanRoot,$otherBanRoot)
$banOutput = Join-Path $workspace 'Copied ban report'
& $scanner -Combined -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $primaryBanRoot -DownloadsDirectory $banOutput | Out-Null
$banReportPath = Get-FixtureReportLog $banOutput
$banLog = Get-Content -Raw -LiteralPath $banReportPath
$banHtml = Get-Content -Raw -LiteralPath ([IO.Path]::ChangeExtension($banReportPath, '.html'))
if ($banLog -notmatch '3 ban messages across 3 logs checked' -or
    -not $banLog.Contains("Source: $($copyPaths[0]):3") -or -not $banLog.Contains("Copy: $($copyPaths[1]):3") -or
    $banLog.Contains("Source: $($copyPaths[1]):3") -or
    [regex]::Matches($banHtml,'<article class="ban-record"').Count -ne 3 -or
    -not $banHtml.Contains('Message and sources (2)') -or
    -not $banHtml.Contains("Copy | $($copyPaths[1]):3") -or
    -not $banHtml.Contains('data-accounts="OtherAccount"')) {
    throw "Ban copies were not merged correctly across roots, or separate account and retry records were lost. $banLog"
}
$banFixtureRoots = $null

'PASS: copied ban logs, interface and bundled dispatch, launcher paths, JAR diagnostics, archive and log reuse, log-only JARs, module labels, bundle limits, current-session evidence, pack reloads, and report comparison'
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
