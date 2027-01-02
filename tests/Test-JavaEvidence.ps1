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
    'net/minecraft/entity/Entity.java' = 'package net.minecraft.entity; public class Entity { public double fallDistance; public boolean isInFluidType() { return false; } public void addVelocity(double x, double y, double z) {} }'
    'net/minecraft/util/hit/EntityHitResult.java' = 'package net.minecraft.util.hit; public class EntityHitResult { public net.minecraft.entity.Entity getEntity() { return null; } }'
    'net/minecraft/client/network/ClientPlayerInteractionManager.java' = 'package net.minecraft.client.network; public class ClientPlayerInteractionManager {public int blockBreakingCooldown; public boolean breakingBlock; public float currentBreakingProgress; public void attackEntity(net.minecraft.entity.Entity player, net.minecraft.entity.Entity target) {} public void interactBlock(Object target) {} public void interactItem(Object player, Object hand) {} public void clickSlot(int slot) {} public void clickSlot(int sync, int slot, int button, net.minecraft.screen.slot.SlotActionType action, net.minecraft.entity.player.PlayerEntity player) {} }'
    'net/minecraft/entity/decoration/EndCrystalEntity.java' = 'package net.minecraft.entity.decoration; public class EndCrystalEntity extends net.minecraft.entity.Entity {}'
    'net/minecraft/entity/EquipmentSlot.java' = 'package net.minecraft.entity; public enum EquipmentSlot { CHEST }'
    'net/minecraft/entity/player/PlayerEntity.java' = 'package net.minecraft.entity.player; public class PlayerEntity extends net.minecraft.entity.Entity { public net.minecraft.item.ItemStack getOffHandStack() { return null; } public boolean isBlocking() { return false; } }'
    'net/minecraft/screen/slot/SlotActionType.java' = 'package net.minecraft.screen.slot; public enum SlotActionType { SWAP }'
    'net/minecraft/item/Items.java' = 'package net.minecraft.item; public class Items { public static final Object END_CRYSTAL = new Object(), ELYTRA = new Object(), TOTEM_OF_UNDYING = new Object(), FISHING_ROD = new Object(), MACE = new Object(), SHIELD = new Object(); }'
    'net/minecraft/item/ItemStack.java' = 'package net.minecraft.item; public class ItemStack { public boolean isOf(Object item) { return false; } }'
    'net/minecraft/client/MinecraftClient.java' = 'package net.minecraft.client; public class MinecraftClient { public Object crosshairTarget; public void setCameraEntity(net.minecraft.entity.Entity entity) {} public boolean doAttack() { return false; } }'
    'net/minecraft/client/Camera.java' = 'package net.minecraft.client; public class Camera { public void createProjectionMatrixForCulling(float tickDelta) {} public void setCameraEntity(net.minecraft.entity.Entity entity) {} }'
    'net/minecraft/entity/projectile/FishingBobberEntity.java' = 'package net.minecraft.entity.projectile; public class FishingBobberEntity { public boolean caughtFish; }'
    'net/minecraft/client/network/OtherClientPlayerEntity.java' = 'package net.minecraft.client.network; public class OtherClientPlayerEntity extends net.minecraft.entity.Entity {}'
    'net/minecraft/class_1297.java' = 'package net.minecraft; public class class_1297 { public float field_6017; public class_243 method_30950(float tick) { return null; } public float method_17681() { return 0; } public float method_17682() { return 0; } }'
    'net/minecraft/class_746.java' = 'package net.minecraft; public class class_746 {}'
    'net/minecraft/class_2828.java' = 'package net.minecraft; public class class_2828 { public boolean field_29179; }'
    'net/minecraft/class_638.java' = 'package net.minecraft; public class class_638 { public java.lang.Iterable<class_1297> method_18112() { return java.util.Collections.emptyList(); } public class_2680 method_8320(int x) { return null; } }'
    'net/minecraft/class_2248.java' = 'package net.minecraft; public class class_2248 {}'
    'net/minecraft/class_2680.java' = 'package net.minecraft; public class class_2680 { public boolean method_27852(class_2248 block) { return false; } public boolean method_53257(class_6880 entry) { return false; } }'
    'net/minecraft/class_6880.java' = 'package net.minecraft; public interface class_6880 {}'
    'net/minecraft/class_243.java' = 'package net.minecraft; public class class_243 {}'
    'net/minecraft/class_332.java' = 'package net.minecraft; public class class_332 { public void method_25294(int x, int y, int width, int height, int color) {} }'
    'net/minecraft/class_9779.java' = 'package net.minecraft; public interface class_9779 {}'
    'net/minecraft/class_745.java' = 'package net.minecraft; public class class_745 extends class_1297 {}'
    'net/minecraft/class_310.java' = 'package net.minecraft; public class class_310 { public void method_1504(class_1297 entity) {} }'
    'net/minecraft/class_1536.java' = 'package net.minecraft; public class class_1536 { public boolean field_23232; }'
    'net/minecraft/class_1802.java' = 'package net.minecraft; public class class_1802 { public static Object field_8378; }'
    'net/minecraft/class_1799.java' = 'package net.minecraft; public class class_1799 { public boolean method_31574(Object item) { return false; } }'
    'net/minecraft/class_636.java' = 'package net.minecraft; public class class_636 { public void method_2919(Object player, Object hand) {} public void method_2918(class_1297 player, class_1297 target) {} }'
    'net/minecraft/class_3966.java' = 'package net.minecraft; public class class_3966 { public class_1297 method_17782() { return null; } }'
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
    'net/minecraft/network/ClientConnection.java' = 'package net.minecraft.network; public class ClientConnection {public void send(Object packet) {} public void handleCustomPayload(Object packet) {} }'
    'org/spongepowered/asm/mixin/Mixin.java' = 'package org.spongepowered.asm.mixin; import java.lang.annotation.*; @Retention(RetentionPolicy.CLASS) public @interface Mixin { Class<?>[] value(); }'
    'org/spongepowered/asm/mixin/injection/At.java' = 'package org.spongepowered.asm.mixin.injection; public @interface At { String value(); String target() default ""; }'
    'org/spongepowered/asm/mixin/injection/Inject.java' = 'package org.spongepowered.asm.mixin.injection; import java.lang.annotation.*; @Retention(RetentionPolicy.RUNTIME) public @interface Inject { String[] method(); At at(); boolean cancellable() default false; }'
    'org/spongepowered/asm/mixin/injection/callback/CallbackInfo.java' = 'package org.spongepowered.asm.mixin.injection.callback; public class CallbackInfo { public void cancel() {} }'
    'org/spongepowered/asm/mixin/injection/callback/CallbackInfoReturnable.java' = 'package org.spongepowered.asm.mixin.injection.callback; public class CallbackInfoReturnable<T> extends CallbackInfo { public void setReturnValue(T value) {} }'
    'com/llamalad7/mixinextras/injector/ModifyReturnValue.java' = 'package com.llamalad7.mixinextras.injector; import java.lang.annotation.*; import org.spongepowered.asm.mixin.injection.At; @Retention(RetentionPolicy.CLASS) public @interface ModifyReturnValue { String[] method(); At at(); }'
    'net/minecraft/network/packet/c2s/play/PlayerMoveC2SPacket.java' = 'package net.minecraft.network.packet.c2s.play; public class PlayerMoveC2SPacket { public boolean onGround; public static class LookAndOnGround extends PlayerMoveC2SPacket {} public static class OnGroundOnly extends PlayerMoveC2SPacket { public OnGroundOnly(boolean ground, boolean collision) {} } }'
    'net/minecraft/network/packet/c2s/play/PlayerActionC2SPacket.java' = 'package net.minecraft.network.packet.c2s.play; public class PlayerActionC2SPacket { public enum Action { START_DESTROY_BLOCK, STOP_DESTROY_BLOCK } public PlayerActionC2SPacket(Action action, Object pos, Object direction) {} }'
    'MiningStateFixture.java' = @'
import net.minecraft.class_636;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraft.network.ClientConnection;
import net.minecraft.network.packet.c2s.play.PlayerActionC2SPacket;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
@Mixin(class_636.class)
public class MiningStateFixture {
    ClientPlayerInteractionManager manager;
    ClientConnection connection;
    int field_3716;
    void update(ClientTickEvent event) {
        if (manager.breakingBlock) manager.blockBreakingCooldown = 0;
    }
    @Inject(method="method_2902", at=@At("HEAD"))
    void mapped() { field_3716 = 0; }
    void progress(ClientTickEvent event) {
        if (manager.breakingBlock) manager.currentBreakingProgress = 1.0f;
    }
    void completion(ClientTickEvent event) {
        if (manager.currentBreakingProgress < 1.0f)
            connection.send(new PlayerActionC2SPacket(PlayerActionC2SPacket.Action.STOP_DESTROY_BLOCK, null, null));
    }
    void normalCompletion(ClientTickEvent event) {
        if (manager.currentBreakingProgress >= 1.0f)
            connection.send(new PlayerActionC2SPacket(PlayerActionC2SPacket.Action.STOP_DESTROY_BLOCK, null, null));
    }
    void progressDisplay(ClientTickEvent event) {
        if (manager.breakingBlock) System.out.println(manager.currentBreakingProgress);
    }
    void show(ClientTickEvent event) {
        if (manager.breakingBlock) System.out.println(manager.blockBreakingCooldown);
    }
    @Inject(method="unrelatedTick", at=@At("HEAD"))
    void reset() { field_3716 = 0; }
}
'@
    'BlockGeometryFixture.java' = @'
import net.minecraft.*;
public class BlockGeometryFixture {
    class_638 world;
    class_2248 selected;
    class_6880 entry;
    void render(class_332 canvas, class_9779 tick) {
        for (int x = 0; x < 5; x++) {
            if (world.method_8320(x).method_27852(selected)) boxes(canvas, x);
        }
    }
    void crosshair(class_332 canvas, class_9779 tick) {
        if (world.method_8320(0).method_27852(selected)) boxes(canvas, 0);
    }
    void registry(class_332 canvas, class_9779 tick) {
        for (int x = 0; x < 5; x++) {
            if (world.method_8320(x).method_53257(entry)) boxes(canvas, x);
        }
    }
    void count(class_332 canvas, class_9779 tick) {
        for (int x = 0; x < 5; x++) {
            if (world.method_8320(x).method_27852(selected)) System.out.println(x);
        }
    }
    void boxes(class_332 canvas, int x) {
        canvas.method_25294(x, 0, x + 1, 1, 0);
        canvas.method_25294(x, 1, x + 1, 2, 0);
        canvas.method_25294(x, 2, x + 1, 3, 0);
    }
}
'@
    'CachedGeometryFixture.java' = @'
import java.util.*;
import net.minecraft.*;
public class CachedGeometryFixture {
    static class BlockRecord {
        final int x, y;
        BlockRecord(int x, int y) { this.x = x; this.y = y; }
    }
    class_638 world;
    class_2248 selected;
    static List<BlockRecord> recorded, unrelated;
    void collect() {
        List<BlockRecord> results = new ArrayList<>();
        for (int x = 0; x < 5; x++) {
            if (world.method_8320(x).method_27852(selected)) results.add(new BlockRecord(x, x));
        }
        recorded = results;
    }
    void cachedView(class_332 canvas, class_9779 tick) {
        for (BlockRecord record : recorded) boxes(canvas, record.x, record.y);
    }
    void differentCache(class_332 canvas, class_9779 tick) {
        for (BlockRecord record : unrelated) boxes(canvas, record.x, record.y);
    }
    void readOnlyCache(class_332 canvas, class_9779 tick) {
        for (BlockRecord record : recorded) System.out.println(record.x + record.y);
        boxes(canvas, 0, 0);
    }
    void boxes(class_332 canvas, int x, int y) {
        canvas.method_25294(x, y, x + 1, y + 1, 0);
        canvas.method_25294(x, y, x + 1, y + 1, 0);
        canvas.method_25294(x, y, x + 1, y + 1, 0);
    }
}
'@
    'HudGeometryFixture.java' = @'
import net.minecraft.*;
public class HudGeometryFixture {
    class_638 world;
    void render(class_332 canvas, class_9779 tick) {
        for (class_1297 entity : world.method_18112()) {
            if (entity.method_30950(0.0f) != null) boxes(canvas, (int)entity.method_17681(), (int)entity.method_17682());
        }
    }
    void boxes(class_332 canvas, int w, int h) {
        canvas.method_25294(0, 0, w, 1, 0);
        canvas.method_25294(0, 0, 1, h, 0);
        canvas.method_25294(0, h, w, h + 1, 0);
    }
    void minimap(class_332 canvas, class_9779 tick) {
        for (class_1297 entity : world.method_18112()) {
            if (entity.method_30950(0.0f) != null) boxes(canvas, 1, 1);
        }
    }
    void readOnly(class_332 canvas, class_9779 tick) {
        for (class_1297 entity : world.method_18112()) {
            if (entity.method_30950(0.0f) != null) System.out.println(entity.method_17681() + entity.method_17682());
        }
    }
}
'@
    'MovementStateFixture.java' = @'
import net.minecraft.class_1297;
import net.minecraft.class_2828;
import net.minecraft.entity.Entity;
import net.minecraft.network.ClientConnection;
import net.minecraft.network.packet.c2s.play.PlayerMoveC2SPacket;
public class MovementStateFixture {
    void groundPacket(Entity player, ClientConnection connection) {
        if (player.fallDistance > 2.0) connection.send(new PlayerMoveC2SPacket.OnGroundOnly(true, false));
    }
    void falseGround(Entity player, ClientConnection connection) {
        if (player.fallDistance > 2.0) connection.send(new PlayerMoveC2SPacket.OnGroundOnly(false, true));
    }
    Object unsent(Entity player) {
        if (player.fallDistance > 2.0) return new PlayerMoveC2SPacket.OnGroundOnly(true, false);
        return null;
    }
    void compare(Entity player, PlayerMoveC2SPacket packet) {
        if (player.fallDistance > 2.0) packet.onGround = true;
    }
    void mapped(class_1297 player, class_2828 packet) {
        if (player.field_6017 > 2.0f) packet.field_29179 = true;
    }
    void readOnly(Entity player, PlayerMoveC2SPacket packet) {
        if (player.fallDistance > 2.0) System.out.println(packet.onGround);
    }
    void unrelated(Entity player, PlayerMoveC2SPacket packet) {
        if (player.fallDistance > 2.0) System.out.println("sample");
        packet.onGround = true;
    }
    void resting(Entity player, PlayerMoveC2SPacket packet) {
        if (player.fallDistance < 1.0) packet.onGround = true;
    }
}
'@
    'ItemSpeedFixture.java' = @'
import net.minecraft.class_746;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;
import com.llamalad7.mixinextras.injector.ModifyReturnValue;
@Mixin(class_746.class)
public class ItemSpeedFixture {
    @ModifyReturnValue(method="method_75410()F", at=@At("RETURN"))
    float replacement(float prior) { return 1.0f; }
    @Inject(method="getActiveItemSpeedMultiplier()F", at=@At("HEAD"), cancellable=true)
    void callback(CallbackInfoReturnable<Float> result) { result.setReturnValue(1.0f); }
    @ModifyReturnValue(method="getActiveItemSpeedMultiplier()F", at=@At("RETURN"))
    float passthrough(float prior) { return prior; }
    @ModifyReturnValue(method="unrelatedViewSpeed()F", at=@At("RETURN"))
    float camera(float prior) { return 1.0f; }
    @ModifyReturnValue(method="method_75409()Z", at=@At("RETURN"))
    boolean sprint(boolean prior) { return false; }
    @Inject(method="isBlockedFromSprinting()Z", at=@At("HEAD"), cancellable=true)
    void sprintCallback(CallbackInfoReturnable<Boolean> result) { result.setReturnValue(Boolean.FALSE); }
    @ModifyReturnValue(method="method_75409()Z", at=@At("RETURN"))
    boolean unchangedSprint(boolean prior) { return prior; }
}
'@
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
    'CustomClientFixture.java' = @'
public class CustomClientFixture {
    public void tick() {
        String combat = "KillAura";
        String inventory = "AutoTotem";
        String movement = "Scaffold";
    }
}
'@
    'CustomClientEntry.java' = @'
public class CustomClientEntry {
    public void onInitializeClient() {}
}
'@
    'KillAura.java' = 'public class KillAura {}'
    'AutoTotem.java' = 'public class AutoTotem {}'
    'Scaffold.java' = 'public class Scaffold {}'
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
    'net/minecraft/client/RenamedCombatFixture.java' = @'
package net.minecraft.client;
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class RenamedCombatFixture {
    Entity player;
    EntityHitResult hit;
    ClientPlayerInteractionManager controller;
    void tick(ClientTickEvent event) {
        Entity clicked = hit.getEntity();
        controller.attackEntity(player, clicked);
    }
}
'@
    'net/minecraft/world/entity/Entity.java' = 'package net.minecraft.world.entity; public class Entity {}'
    'net/minecraft/world/phys/EntityHitResult.java' = 'package net.minecraft.world.phys; public class EntityHitResult { public net.minecraft.world.entity.Entity getEntity() { return null; } }'
    'net/minecraft/client/multiplayer/MultiPlayerGameMode.java' = 'package net.minecraft.client.multiplayer; public class MultiPlayerGameMode { public void attack(net.minecraft.world.entity.Entity player, net.minecraft.world.entity.Entity target) {} }'
    'OfficialAttack.java' = @'
import net.minecraft.world.entity.Entity;
import net.minecraft.world.phys.EntityHitResult;
import net.minecraft.client.multiplayer.MultiPlayerGameMode;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class OfficialAttack {
    Entity player;
    EntityHitResult hit;
    MultiPlayerGameMode controller;
    void tick(ClientTickEvent event) {
        Entity clicked = hit.getEntity();
        controller.attack(player, clicked);
    }
}
'@
    'MappedAttack.java' = @'
import net.minecraft.class_1297;
import net.minecraft.class_3966;
import net.minecraft.class_636;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class MappedAttack {
    class_1297 player;
    class_3966 hit;
    class_636 controller;
    void tick(ClientTickEvent event) {
        class_1297 clicked = hit.method_17782();
        controller.method_2918(player, clicked);
    }
}
'@
    'OfficialHud.java' = @'
import net.minecraft.world.entity.Entity;
import net.minecraft.world.phys.EntityHitResult;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class OfficialHud {
    EntityHitResult hit;
    void tick(ClientTickEvent event) {
        Entity clicked = hit.getEntity();
        if (clicked != null) System.out.println("target");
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
    'net/minecraft/client/gui/hud/InGameHud.java' = 'package net.minecraft.client.gui.hud; public class InGameHud { public void renderCrosshair() {} }'
    'HudCancelFixture.java' = @'
import net.minecraft.client.gui.hud.InGameHud;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(InGameHud.class)
public class HudCancelFixture {
    @Inject(method="renderCrosshair", at=@At("HEAD"), cancellable=true)
    void hide(CallbackInfo callback) { callback.cancel(); }
}
'@
    'net/minecraft/entity/LivingEntity.java' = 'package net.minecraft.entity; public class LivingEntity { public void takeKnockback(double strength, double x, double z) {} public void render() {} public boolean isAutoSpinAttack() { return false; } }'
    'net/minecraft/client/Mouse.java' = 'package net.minecraft.client; public class Mouse { public void onMouseButton(long window, int button, int action, int mods) {} public void turnPlayer() {} }'
    'RenderCancelFixture.java' = @'
import net.minecraft.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(LivingEntity.class)
public class RenderCancelFixture {
    @Inject(method="render", at=@At("HEAD"), cancellable=true)
    void hide(CallbackInfo callback) { callback.cancel(); }
}
'@
    'VelocityCancelFixture.java' = @'
import net.minecraft.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(LivingEntity.class)
public class VelocityCancelFixture {
    @Inject(method="takeKnockback", at=@At("HEAD"), cancellable=true)
    void noKnockback(double strength, double x, double z, CallbackInfo callback) { callback.cancel(); }
}
'@
    'net/minecraft/client/Keyboard.java' = 'package net.minecraft.client; public class Keyboard { public void onKey(long window, int key, int scancode, int action, int modifiers) {} }'
    'KeyboardCancelFixture.java' = @'
import net.minecraft.client.Keyboard;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(Keyboard.class)
public class KeyboardCancelFixture {
    @Inject(method="onKey", at=@At("HEAD"), cancellable=true)
    void keys(long window, int key, int scancode, int action, int modifiers, CallbackInfo callback) { callback.cancel(); }
}
'@
    'FluidMixinFixture.java' = @'
import net.minecraft.entity.Entity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;
@Mixin(Entity.class)
public class FluidMixinFixture {
    @Inject(method="isInFluidType", at=@At("HEAD"), cancellable=true)
    void fluid(CallbackInfoReturnable<Boolean> callback) { callback.setReturnValue(false); }
}
'@
    'CameraProjectionFixture.java' = @'
import net.minecraft.client.Camera;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(Camera.class)
public class CameraProjectionFixture {
    @Inject(method="createProjectionMatrixForCulling", at=@At("RETURN"), cancellable=true)
    void editMatrix(float tickDelta, CallbackInfo callback) {}
}
'@
    'AttackCancelFixture.java' = @'
import net.minecraft.client.MinecraftClient;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;
@Mixin(MinecraftClient.class)
public class AttackCancelFixture {
    @Inject(method="doAttack", at=@At("HEAD"), cancellable=true)
    void attack(CallbackInfoReturnable<Boolean> callback) { callback.cancel(); }
}
'@
    'ClickCancelFixture.java' = @'
import net.minecraft.client.Mouse;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(Mouse.class)
public class ClickCancelFixture {
    @Inject(method="onMouseButton", at=@At("HEAD"), cancellable=true)
    void click(long window, int button, int action, int mods, CallbackInfo callback) { callback.cancel(); }
}
'@
    'MouseLookFixture.java' = @'
import net.minecraft.client.Mouse;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(Mouse.class)
public class MouseLookFixture {
    @Inject(method="turnPlayer", at=@At("HEAD"), cancellable=true)
    void look(CallbackInfo callback) { callback.cancel(); }
}
'@
    'AutoSpinAttackFixture.java' = @'
import net.minecraft.entity.LivingEntity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfoReturnable;
@Mixin(LivingEntity.class)
public class AutoSpinAttackFixture {
    @Inject(method="isAutoSpinAttack", at=@At("HEAD"), cancellable=true)
    void spin(CallbackInfoReturnable<Boolean> callback) { callback.setReturnValue(false); }
}
'@
    'PacketReceiveFixture.java' = @'
import net.minecraft.network.ClientConnection;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(ClientConnection.class)
public class PacketReceiveFixture {
    @Inject(method="handleCustomPayload", at=@At("HEAD"), cancellable=true)
    void receive(Object packet, CallbackInfo callback) { callback.cancel(); }
}
'@
    'AddVelocityFixture.java' = @'
import net.minecraft.entity.Entity;
import org.spongepowered.asm.mixin.Mixin;
import org.spongepowered.asm.mixin.injection.At;
import org.spongepowered.asm.mixin.injection.Inject;
import org.spongepowered.asm.mixin.injection.callback.CallbackInfo;
@Mixin(Entity.class)
public class AddVelocityFixture {
    @Inject(method="addVelocity", at=@At("HEAD"), cancellable=true)
    void push(double x, double y, double z, CallbackInfo callback) { callback.cancel(); }
}
'@
    'net/minecraft/entity/player/PlayerInventory.java' = 'package net.minecraft.entity.player; public class PlayerInventory { public void setSelectedSlot(int slot) {} }'
    'net/minecraft/client/option/KeyBinding.java' = 'package net.minecraft.client.option; public class KeyBinding { public static void onKeyPressed(Object key) {} }'
    'MaceSwapFixture.java' = @'
import net.minecraft.item.Items;
import net.minecraft.entity.player.PlayerInventory;
import net.minecraft.client.option.KeyBinding;
public class MaceSwapFixture {
    PlayerInventory inventory;
    void swap() {
        Object item = Items.MACE;
        inventory.setSelectedSlot(1);
        KeyBinding.onKeyPressed(null);
    }
}
'@
    'net/minecraft/enchantment/Enchantments.java' = 'package net.minecraft.enchantment; public class Enchantments { public static final Object BREACH = new Object(), DENSITY = new Object(); }'
    'net/minecraft/item/AxeItem.java' = 'package net.minecraft.item; public class AxeItem {}'
    'StunSlamFixture.java' = @'
import net.minecraft.item.Items;
import net.minecraft.item.AxeItem;
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.entity.player.PlayerInventory;
import net.minecraft.client.option.KeyBinding;
import net.minecraft.enchantment.Enchantments;
public class StunSlamFixture {
    PlayerInventory inventory;
    void swap(PlayerEntity target) {
        Object mace = Items.MACE;
        Object shield = Items.SHIELD;
        Object axe = AxeItem.class;
        Object breach = Enchantments.BREACH;
        if (target.isBlocking()) inventory.setSelectedSlot(1);
        KeyBinding.onKeyPressed(null);
    }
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
    'XorLoaderFixture.java' = @'
public class XorLoaderFixture extends ClassLoader {
    static final byte[] KEY = new byte[] { 90, 60, 17 };
    public void onInitializeClient() throws Exception {
        byte[] data = getClass().getResourceAsStream("/payload.bin").readAllBytes();
        for (int i = 0; i < data.length; i++) data[i] ^= KEY[i % KEY.length];
        defineClass("TracedAttack", data, 0, data.length);
    }
}
'@
    'AesLoaderFixture.java' = @'
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;
public class AesLoaderFixture extends ClassLoader {
    static final byte[] KEY = new byte[] { 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16 };
    static final byte[] IV = new byte[] { 16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1 };
    public void onInitializeClient() throws Exception {
        Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(KEY, "AES"), new IvParameterSpec(IV));
        byte[] data = cipher.doFinal(getClass().getResourceAsStream("/payload.bin").readAllBytes());
        defineClass("TracedAttack", data, 0, data.length);
    }
}
'@
    'RuntimeKeyLoaderFixture.java' = @'
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;
public class RuntimeKeyLoaderFixture extends ClassLoader {
    static final byte[] IV = new byte[] { 16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1 };
    public void onInitializeClient() throws Exception {
        inspect(System.getenv("RAIN_CHECK_FIXTURE_KEY").getBytes("UTF-8"));
    }
    private Class<?> inspect(byte[] key) throws Exception {
        Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key, "AES"), new IvParameterSpec(IV));
        byte[] data = cipher.doFinal(getClass().getResourceAsStream("/payload.bin").readAllBytes());
        return defineClass("TracedAttack", data, 0, data.length);
    }
}
'@
    'AesLabelFixture.java' = @'
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;
public class AesLabelFixture {
    static final byte[] KEY = new byte[] { 1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16 };
    static final byte[] IV = new byte[] { 16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1 };
    public void onInitializeClient() throws Exception {
        register(decode("/killaura.bin"));
        register(decode("/autocrystal.bin"));
    }
    static String decode(String resource) throws Exception {
        Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(KEY, "AES"), new IvParameterSpec(IV));
        return new String(cipher.doFinal(AesLabelFixture.class.getResourceAsStream(resource).readAllBytes()), "UTF-8");
    }
    static void register(String label) {}
}
'@
    'ImageFixture.java' = @'
public class ImageFixture {
    public void onInitializeClient() throws Exception {
        getClass().getResourceAsStream("/icon.png").readAllBytes();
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
$official = New-FixtureArchive 'official-attack.jar' 'OfficialAttack' ''
$mapped = New-FixtureArchive 'mapped-attack.jar' 'MappedAttack' ''
$officialHud = New-FixtureArchive 'official-hud.jar' 'OfficialHud' ''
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
[void](New-FixtureArchive 'zz-custom-client.jar' 'CustomClientFixture' '')
$customEntryArchive = [IO.Compression.ZipFile]::Open((Join-Path $mods 'zz-custom-entrypoint-client.jar'),'Create')
try {
    foreach ($className in 'CustomClientEntry','CustomClientFixture') {
        $entry = $customEntryArchive.CreateEntry("$className.class")
        $source = [IO.File]::OpenRead((Join-Path $classes "$className.class"))
        $target = $entry.Open()
        try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
    }
    $metadata = [IO.StreamWriter]::new($customEntryArchive.CreateEntry('fabric.mod.json').Open())
    try { $metadata.Write('{"id":"custom-entry-client","entrypoints":{"client":["CustomClientEntry"]}}') } finally { $metadata.Dispose() }
} finally { $customEntryArchive.Dispose() }
$unknownModules = [IO.Compression.ZipFile]::Open((Join-Path $mods 'zz-unknown-modules.jar'),'Create')
try {
    foreach ($className in 'KillAura','AutoTotem','Scaffold') {
        $entry = $unknownModules.CreateEntry("$className.class")
        $source = [IO.File]::OpenRead((Join-Path $classes "$className.class"))
        $target = $entry.Open()
        try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
    }
} finally { $unknownModules.Dispose() }

$jvmOnly = New-FixtureArchive 'jvm-only.jar' 'RelatedFixture' 'custom-label-test' -DeclareEntry
$cameraFixture = New-FixtureArchive 'neutral-view-tools.jar' 'CameraControlFixture' 'view-tools' -DeclareEntry
$miningFixture = New-FixtureArchive 'neutral-block-tools.jar' 'MiningStateFixture' 'block-tools' -DeclareEntry
[void](New-FixtureArchive 'neutral-motion-tools.jar' 'MovementStateFixture' 'motion-tools' -DeclareEntry)
[void](New-FixtureArchive 'neutral-item-tools.jar' 'ItemSpeedFixture' 'item-tools' -DeclareEntry)
[void](New-FixtureArchive 'neutral-hud-geometry.jar' 'HudGeometryFixture' 'hud-geometry' -DeclareEntry)
[void](New-FixtureArchive 'neutral-block-geometry.jar' 'BlockGeometryFixture' 'block-geometry' -DeclareEntry)
[void](New-FixtureArchive 'neutral-cached-geometry.jar' 'CachedGeometryFixture' 'cache-geometry' -DeclareEntry)
[void](New-FixtureArchive 'neutral-world-tools.jar' 'WorldAutomationFixture' 'world-tools' -DeclareEntry)
[void](New-FixtureArchive 'replay-viewer-control.jar' 'ReplayViewFixture' 'replay-control')
[void](New-FixtureArchive 'fishing-hud-control.jar' 'FishingHudFixture' 'fishing-control')
$loaderOnly = New-FixtureArchive 'loader-only.jar' 'CipherFixture' 'loader-path-test' -DeclareEntry
$outside = Join-Path $workspace 'External Archives'
[void][IO.Directory]::CreateDirectory($outside)
$looseClasspath = Join-Path $workspace 'Loose Classes'
[void][IO.Directory]::CreateDirectory($looseClasspath)
Copy-Item -LiteralPath (Join-Path $classes 'TracedAttack.class') -Destination (Join-Path $looseClasspath 'TracedAttack.class')
$ordinaryClass = Get-Item -LiteralPath (Join-Path $classes 'ImageFixture.class') -ErrorAction SilentlyContinue
if (-not $ordinaryClass) { throw 'The Java fixtures did not compile an ordinary class for the loose-class cap check.' }
foreach ($index in 1..300) {
    Copy-Item -LiteralPath $ordinaryClass.FullName -Destination (Join-Path $looseClasspath ('aaa-filler-{0:d3}.class' -f $index))
}
$relativeClasspath = Join-Path $game 'relclasses'
[void][IO.Directory]::CreateDirectory($relativeClasspath)
Copy-Item -LiteralPath (Join-Path $classes 'CameraControlFixture.class') -Destination (Join-Path $relativeClasspath 'CameraControlFixture.class')
$moduleClasspath = Join-Path $game 'module-classes'
[void][IO.Directory]::CreateDirectory($moduleClasspath)
Copy-Item -LiteralPath (Join-Path $classes 'MiningStateFixture.class') -Destination (Join-Path $moduleClasspath 'MiningStateFixture.class')
$historyClasspath = Join-Path $game 'history-classes'
[void][IO.Directory]::CreateDirectory($historyClasspath)
Copy-Item -LiteralPath (Join-Path $classes 'WorldAutomationFixture.class') -Destination (Join-Path $historyClasspath 'WorldAutomationFixture.class')
$diskOnlyClasspath = Join-Path $workspace 'Disk Only Classes'
[void][IO.Directory]::CreateDirectory($diskOnlyClasspath)
Copy-Item -LiteralPath (Join-Path $classes 'WorldAutomationFixture.class') -Destination (Join-Path $diskOnlyClasspath 'WorldAutomationFixture.class')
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
    "[$($when.ToString('o'))][info][class,load] MiningStateFixture source: $(([uri]$miningFixture).AbsoluteUri)"
    "[$($when.ToString('o'))][$($fixturePid+5)][info][class,load] UnrelatedProcess source: $jvmOnlyUri"
    "[$($when.ToString('o'))][info][class,load] UnknownFixture source: $missingUri"
    "[$($when.ToString('o'))][info][class,load] CameraControlFixture source: $(([uri](Join-Path $relativeClasspath 'CameraControlFixture.class')).AbsoluteUri)"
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
            CommandLine=('"C:\Java\bin\javaw.exe" "-Xlog:class+load:file={0}:time,tags" -cp "{2};{3};relclasses" -p "{4}" net.minecraft.client.main.Main --gameDir "{1}" --version 1.21.11' -f
                (Join-Path $logs 'class-%p.log'), $game, $actual, $looseClasspath, $moduleClasspath)
        }
    }
}
function Get-Process {
    [CmdletBinding()]param($Id,$Name)
    if ($Id -eq $fixturePid) { throw 'Fixture does not open a real process.' }
}

& $scanner -Combined -NoLiveWatch -TraceArchive $jvmOnly -MinecraftDirectory $game -DownloadsDirectory $downloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 4 -TestWindowMinutes 1 | Out-Null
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
$looseClass = Join-Path $looseClasspath 'TracedAttack.class'
$relativeClass = Join-Path $relativeClasspath 'CameraControlFixture.class'
$moduleClass = Join-Path $moduleClasspath 'MiningStateFixture.class'
$historyClass = Join-Path $historyClasspath 'WorldAutomationFixture.class'
$diskOnlyClass = Join-Path $diskOnlyClasspath 'WorldAutomationFixture.class'
$looseFinding = [regex]::Match($report,'(?ms)^F\d+ \| TracedAttack\.class\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
$relativeFinding = [regex]::Match($report,'(?ms)^F\d+ \| CameraControlFixture\.class\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
$moduleFinding = [regex]::Match($report,'(?ms)^F\d+ \| MiningStateFixture\.class\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
$historyFinding = [regex]::Match($report,'(?ms)^F\d+ \| WorldAutomationFixture\.class\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
if (-not $report.Contains("Path: $looseClass") -or
    $looseFinding -notmatch 'JVM argument references this classpath directory' -or
    $looseFinding -notmatch 'Startup reference; class load unverified' -or
    $looseFinding -match 'JVM loaded class TracedAttack from this archive' -or
    -not $report.Contains("Path: $relativeClass") -or
    $relativeFinding -notmatch 'JVM loaded class CameraControlFixture from this archive' -or
    -not $report.Contains("Path: $moduleClass") -or
    $moduleFinding -notmatch 'JVM argument references this classpath directory|Startup reference; class load unverified' -or
    -not $report.Contains("Path: $historyClass") -or
    $historyFinding -match 'JVM loaded class WorldAutomationFixture from this archive' -or
    $report.Contains("Path: $diskOnlyClass") -or
    $report -match 'Loose classes were not inspected') {
    throw "Loose classpath inspection missed a flagged class, treated a startup reference as a class load, or scanned an unreferenced disk-only class. $looseFinding | $relativeFinding | $moduleFinding | $historyFinding"
}
$diskOnlyJar = [regex]::Match($report,'(?ms)^F\d+ \| neutral-world-tools\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
if ($diskOnlyJar -notmatch 'Found on disk|No load or execution evidence was linked in this scan' -or
    $diskOnlyJar -match 'Loaded in Minecraft|JVM loaded class WorldAutomationFixture') {
    throw "A disk-only finding was promoted to launch proof. $diskOnlyJar"
}
foreach ($pattern in 'clears the block-breaking cooldown.*MiningStateFixture\.update',
    'clears the block-breaking cooldown.*MiningStateFixture\.mapped',
    'sets the movement packet ground flag.*MovementStateFixture\.compare',
    'sets the movement packet ground flag.*MovementStateFixture\.mapped',
    'replaces the item-use speed multiplier.*ItemSpeedFixture\.replacement',
    'replaces the item-use speed multiplier.*ItemSpeedFixture\.callback',
    'HUD code reads world entity positions.*HudGeometryFixture\.render via HudGeometryFixture\.boxes',
    'render code scans and filters world blocks.*BlockGeometryFixture\.render via BlockGeometryFixture\.boxes',
    'render code scans and filters world blocks.*BlockGeometryFixture\.registry via BlockGeometryFixture\.boxes',
    'HUD draws outlines from a cache.*CachedGeometryFixture\.cachedView.*CachedGeometryFixture\.recorded.*CachedGeometryFixture\.collect',
    'sets block-breaking progress to complete.*MiningStateFixture\.progress',
    'sends a completion packet.*MiningStateFixture\.completion',
    'sends a ground-only movement packet.*MovementStateFixture\.groundPacket',
    'overrides the item-use sprint restriction.*ItemSpeedFixture\.sprint',
    'overrides the item-use sprint restriction.*ItemSpeedFixture\.sprintCallback') {
    if ($report -notmatch $pattern) { throw "Missing mining or movement evidence: $pattern" }
}
if ($report -match 'scans and filters world blocks.*BlockGeometryFixture\.(?:crosshair|count)|sends a completion packet.*MiningStateFixture\.normalCompletion|sets block-breaking progress to complete.*MiningStateFixture\.progressDisplay|sends a ground-only movement packet.*MovementStateFixture\.(?:falseGround|unsent)|overrides the item-use sprint restriction.*ItemSpeedFixture\.unchangedSprint') {
    throw 'A negative control matched a variant rule.'
}
if ($report -match 'HUD draws outlines from a cache.*CachedGeometryFixture\.(?:differentCache|readOnlyCache)') {
    throw 'A different collection or a draw outside the cached results loop received a block ESP finding.'
}
if ($report -match 'clears the block-breaking cooldown.*MiningStateFixture\.(?:show|reset)|sets the movement packet ground flag.*MovementStateFixture\.(?:readOnly|unrelated|resting)|replaces the item-use speed multiplier.*ItemSpeedFixture\.(?:passthrough|camera)|HUD code reads world entity positions.*HudGeometryFixture\.(?:minimap|readOnly)') {
    throw 'A mining or movement control received a behavior finding.'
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
if ($flagsHtml -notmatch 'AutoFish' -or $flagsHtml -notmatch 'Freecam' -or
    $sessionHtml -notmatch 'Class CameraControlFixture .*neutral-view-tools\.jar' -or
    $sessionHtml -match 'neutral-world-tools\.jar|Freecam' -or
    $report -notmatch 'Suspected cheat: AutoFish' -or $report -notmatch 'Suspected cheat: Freecam') {
    throw 'The HTML and log must label both review findings and keep feature flags separate from JVM load evidence.'
}
foreach ($label in 'FastBreak','NoFall','NoSlow','PlayerESP (HUD)','BlockESP',
    'FastBreak (progress)','PacketMine','NoFall (ground-only packet)','NoSlow (sprint restriction)',
    'BlockESP (cached)') {
    if (-not $flagsHtml.Contains($label) -or -not $report.Contains("Why (${label}):") -or $sessionHtml.Contains($label)) {
        throw "Expected only file review evidence for the capability $label."
    }
}
if ($matchLoads -notmatch 'Class MiningStateFixture .*neutral-block-tools\.jar' -or
    $sessionHtml -match 'neutral-(?:(?:motion|item)-tools|(?:hud|block|cached)-geometry)\.jar') {
    throw 'The session must show the loaded mining archive and leave the other two archives as file flags.'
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
    -not $html.Contains('<h3>Cheat evidence</h3>') -or
    -not $html.Contains('<h3>Launch and execution</h3>') -or
    -not $html.Contains('<h3>Evidence summary</h3>') -or
    -not $html.Contains('Match use: Unverified by this file finding.') -or
    -not $html.Contains('Copy finding') -or
    -not $html.Contains('Content-Security-Policy')) { throw 'HTML report lost evidence, integrity information, or read-only permissions.' }
foreach ($expected in @(
    'Archive trace', 'Result: Listed in Findings.',
    'entity from a hit result flows into an attack', 'Packet send cancel',
    'target access before an attack in a method reachable from a client tick | LegacyAttack.class',
    "JVM loaded class TracedAttack from this archive | PID $fixturePid",
    "Java session | PID $fixturePid | Vanilla-style entrypoint | game 1.21.11",
    'Read 10 lines across 2 logs and linked 7 flagged archives',
    'Archives referenced by logs: 3 added to inspection | 1 unavailable',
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
if ($report -match 'hidden-config-fixture|JVM loaded class (?:DifferentEntity|CipherFixture)|ordinary-loader\.jar|unreachable-loader\.jar|ordinary-label-demo\.jar|ordinary-observer\.jar|entity from a hit result flows into an attack[^\r\n]*DifferentEntity') {
    throw "False attribution or ordinary hook promoted to a finding. Report: $reportPath"
}
if ($report -notmatch 'zz-custom-client\.jar' -or $report -notmatch 'Related module labels \| KillAura \[CustomClientFixture') {
    throw "A custom client without an entrypoint was missed. Report: $reportPath"
}
if ($report -notmatch 'zz-custom-entrypoint-client\.jar' -or $report -notmatch 'Related module labels \| KillAura \[CustomClientFixture') {
    throw "A custom client whose entrypoint never reaches its module labels was missed. Report: $reportPath"
}
if ($report -notmatch 'zz-unknown-modules\.jar' -or $report -notmatch 'Unknown client module classes \| combat, inventory, movement') {
    throw "An unknown client identified only by module class names was missed. Report: $reportPath"
}

$currentSection = [regex]::Match($report,'(?ms)^Suspicious mods in current instance\r?\n.*?(?=^Ticket excerpt|^Launch evidence|^Live process evidence|^Minecraft session evidence|^Native file review)').Value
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
if ($currentSection -notmatch '(?m)^  Suspected cheat: TriggerBot\r?$' -or
    $triggerFinding -notmatch '(?m)^  Why \(TriggerBot\): An entity extracted from a hit result is passed to the attack call on a client tick\.' -or
    $triggerFinding -notmatch '(?m)^    Code: TracedAttack\.class' -or
    $triggerFinding -notmatch '(?m)^  Result: Loaded in Minecraft' -or
    $triggerFinding -notmatch '(?m)^  Evidence basis: Static code supports the flagged behavior\.' -or
    $triggerFinding -notmatch '(?m)^  Runtime context: Current Minecraft load recorded by JVM class-load log\.' -or
    $triggerFinding -notmatch '(?m)^  Match use: Unverified by this file finding\.') {
    throw "Triggerbot evidence was not explained in the summary and detail. Report: $reportPath"
}
$sharedFinding = [regex]::Match($report,'(?ms)^F\d+ \| duplicate-id\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($sharedFinding -notmatch '(?m)^  Suspected cheat: Type undetermined\r?$' -or $sharedFinding -match 'TriggerBot') {
    throw "A catalog ID or unrelated entity reference was presented as triggerbot behavior. Report: $reportPath"
}
$officialFinding = [regex]::Match($report,'(?ms)^F\d+ \| official-attack\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($officialFinding -notmatch '(?m)^  Suspected cheat: TriggerBot\r?$' -or
    $officialFinding -notmatch 'OfficialAttack\.class') {
    throw "Official 26.1 attack names were not detected. $officialFinding"
}
$mappedFinding = [regex]::Match($report,'(?ms)^F\d+ \| mapped-attack\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($mappedFinding -notmatch '(?m)^  Suspected cheat: TriggerBot\r?$' -or
    $mappedFinding -notmatch 'MappedAttack\.class') {
    throw "Intermediary 1.21.11 attack names were not detected. $mappedFinding"
}
if ($report -match '(?ms)^F\d+ \| official-hud\.jar\r?\n.*?TriggerBot') {
    throw "An official-name HUD fixture was treated as triggerbot. $report"
}
if ($triggerFinding -notmatch '(?m)^  Session sequence:\r?$' -or
    $triggerFinding -notmatch 'Remaining uncertainty: feature use stays unverified') {
    throw "The finding did not include a session sequence. $triggerFinding"
}
if ($report -notmatch '(?m)^  Location: ') {
    throw "The ticket excerpt did not include a finding location. Report: $reportPath"
}
if ($html -match 'Session evidence unavailable') {
    throw 'The HTML session column still used the unavailable label.'
}
$loaderFinding = [regex]::Match($report,'(?ms)^F\d+ \| (?:loader-listed\.jar|disabled-mod\.jar\.disabled)\r?\n.*?(?=^F\d+ \| |^Generic review signals)').Value
if ($loaderFinding -notmatch '(?m)^  Runtime context: The current log lists a mod ID\. The exact archive load remains unverified\.' -or
    $loaderFinding -match '(?m)^  Result: Loaded in Minecraft') {
    throw "Incorrect evidence summary for the mod ID listing.`n$loaderFinding"
}
$archiveSection = [regex]::Match($report,'(?ms)^Archives with unexpected extensions\r?\n.*?(?=^Windows history|^Process overlap)').Value
if ($archiveSection -notmatch 'unusual-mod\.tmp' -or $archiveSection -match '\.disabled' -or
    $html -notmatch '<details data-filter-row data-category="(?:flagged|unflagged) disabled"><summary>disabled-mod\.jar\.disabled') {
    throw "Disabled archive was mislabeled. Report: $reportPath"
}

$expandedDownloads = Join-Path $workspace 'Expanded Downloads'
& $scanner -Combined -NoLiveWatch -TraceArchive $jvmOnly -MinecraftDirectory $game -DownloadsDirectory $expandedDownloads -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 -ShowGenericReviewDetails -ReferencePack $referencePack | Out-Null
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
$hudCancel = New-FixtureArchive 'hud-cancel.jar' 'HudCancelFixture' ''
$hudDownloads = Join-Path $workspace 'Hud Downloads'
[void][IO.Directory]::CreateDirectory($hudDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $hudCancel -DownloadsDirectory $hudDownloads -NoDecompile | Out-Null
$hudReport = Get-Content -LiteralPath (Get-FixtureReportLog $hudDownloads 'Rain Check - JAR inspection') -Raw
if ($hudReport -match 'Keyboard input cancel|Attack cancel hook|Use cancel hook|Click cancel hook|Packet send cancel|Reach mixin hook|Movement mixin hook|Velocity mixin hook|Hitbox mixin hook|NoFall mixin hook|Freecam mixin hook|Flight mixin hook|Speed mixin hook|Combat or movement mixin cancel') {
    throw "A HUD render cancel was treated as a gameplay Mixin hook. Report: $hudReport"
}
$renderCancel = New-FixtureArchive 'render-cancel.jar' 'RenderCancelFixture' ''
$renderDownloads = Join-Path $workspace 'Render Downloads'
[void][IO.Directory]::CreateDirectory($renderDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $renderCancel -DownloadsDirectory $renderDownloads -NoDecompile | Out-Null
$renderReport = Get-Content -LiteralPath (Get-FixtureReportLog $renderDownloads 'Rain Check - JAR inspection') -Raw
if ($renderReport -match 'Keyboard input cancel|Attack cancel hook|Use cancel hook|Click cancel hook|Packet send cancel|Reach mixin hook|Movement mixin hook|Velocity mixin hook|Hitbox mixin hook|NoFall mixin hook|Freecam mixin hook|Flight mixin hook|Speed mixin hook|Combat or movement mixin cancel') {
    throw "An entity render cancel was treated as a gameplay Mixin hook. Report: $renderReport"
}
$velocityCancel = New-FixtureArchive 'velocity-cancel.jar' 'VelocityCancelFixture' ''
$velocityDownloads = Join-Path $workspace 'Velocity Downloads'
[void][IO.Directory]::CreateDirectory($velocityDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $velocityCancel -DownloadsDirectory $velocityDownloads -NoDecompile | Out-Null
$velocityReport = Get-Content -LiteralPath (Get-FixtureReportLog $velocityDownloads 'Rain Check - JAR inspection') -Raw
if ($velocityReport -notmatch 'Velocity mixin hook \| VelocityCancelFixture' -or $velocityReport -notmatch 'Suspected cheat: Velocity') {
    throw "A knockback Mixin cancel was not named Velocity. Report: $velocityReport"
}
$keyboardCancel = New-FixtureArchive 'keyboard-cancel.jar' 'KeyboardCancelFixture' ''
$keyboardDownloads = Join-Path $workspace 'Keyboard Downloads'
[void][IO.Directory]::CreateDirectory($keyboardDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $keyboardCancel -DownloadsDirectory $keyboardDownloads -NoDecompile | Out-Null
$keyboardReport = Get-Content -LiteralPath (Get-FixtureReportLog $keyboardDownloads 'Rain Check - JAR inspection') -Raw
if ($keyboardReport -notmatch 'Keyboard input cancel \| KeyboardCancelFixture') {
    throw "A keyboard Mixin cancel was missed. Report: $keyboardReport"
}
$fluidMixin = New-FixtureArchive 'fluid-mixin.jar' 'FluidMixinFixture' ''
$fluidDownloads = Join-Path $workspace 'Fluid Downloads'
[void][IO.Directory]::CreateDirectory($fluidDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $fluidMixin -DownloadsDirectory $fluidDownloads -NoDecompile | Out-Null
$fluidReport = Get-Content -LiteralPath (Get-FixtureReportLog $fluidDownloads 'Rain Check - JAR inspection') -Raw
if ($fluidReport -match 'Keyboard input cancel|Attack cancel hook|Use cancel hook|Click cancel hook|Packet send cancel|Reach mixin hook|Movement mixin hook|Velocity mixin hook|Hitbox mixin hook|NoFall mixin hook|Freecam mixin hook|Flight mixin hook|Speed mixin hook|Combat or movement mixin cancel') {
    throw "An ordinary fluid Mixin was treated as a gameplay combat hook. Report: $fluidReport"
}
$cameraProjection = New-FixtureArchive 'camera-projection.jar' 'CameraProjectionFixture' ''
$cameraDownloads = Join-Path $workspace 'Camera Downloads'
[void][IO.Directory]::CreateDirectory($cameraDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $cameraProjection -DownloadsDirectory $cameraDownloads -NoDecompile | Out-Null
$cameraReport = Get-Content -LiteralPath (Get-FixtureReportLog $cameraDownloads 'Rain Check - JAR inspection') -Raw
if ($cameraReport -match 'Freecam mixin hook|Combat or movement mixin cancel') {
    throw "A camera projection Mixin was treated as freecam. Report: $cameraReport"
}
$renamedCombat = Join-Path $mods 'ordinary-looking.jar'
$renamedArchive = [IO.Compression.ZipFile]::Open($renamedCombat,'Create')
try {
    $entry = $renamedArchive.CreateEntry('net/minecraft/client/RenamedCombatFixture.class')
    $source = [IO.File]::OpenRead((Join-Path $classes 'net\minecraft\client\RenamedCombatFixture.class'))
    $target = $entry.Open()
    try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
} finally { $renamedArchive.Dispose() }
$renamedDownloads = Join-Path $workspace 'Renamed Combat Downloads'
[void][IO.Directory]::CreateDirectory($renamedDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $renamedCombat -DownloadsDirectory $renamedDownloads -NoDecompile | Out-Null
$renamedReport = Get-Content -LiteralPath (Get-FixtureReportLog $renamedDownloads 'Rain Check - JAR inspection') -Raw
if ($renamedReport -notmatch 'entity from a hit result flows into an attack from a client tick \| net/minecraft/client/RenamedCombatFixture') {
    throw "A renamed combat class under a game package was missed. Report: $renamedReport"
}
$attackCancel = New-FixtureArchive 'attack-cancel.jar' 'AttackCancelFixture' ''
$attackDownloads = Join-Path $workspace 'Attack Downloads'
[void][IO.Directory]::CreateDirectory($attackDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $attackCancel -DownloadsDirectory $attackDownloads -NoDecompile | Out-Null
$attackReport = Get-Content -LiteralPath (Get-FixtureReportLog $attackDownloads 'Rain Check - JAR inspection') -Raw
if ($attackReport -notmatch 'Attack cancel hook \| AttackCancelFixture') {
    throw "An attack Mixin cancel was missed. Report: $attackReport"
}
$fabricAttack = Join-Path $mods 'fabric-events-interaction.jar'
$fabricArchive = [IO.Compression.ZipFile]::Open($fabricAttack,'Create')
try {
    $entry = $fabricArchive.CreateEntry('net/fabricmc/fabric/mixin/event/interaction/client/AttackCancelFixture.class')
    $source = [IO.File]::OpenRead((Join-Path $classes 'AttackCancelFixture.class'))
    $target = $entry.Open()
    try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
    $metadata = [IO.StreamWriter]::new($fabricArchive.CreateEntry('fabric.mod.json').Open())
    try { $metadata.Write('{"id":"fabric-events-interaction-v0","version":"0.7.0"}') } finally { $metadata.Dispose() }
} finally { $fabricArchive.Dispose() }
$fabricDownloads = Join-Path $workspace 'Fabric Downloads'
[void][IO.Directory]::CreateDirectory($fabricDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $fabricAttack -DownloadsDirectory $fabricDownloads -NoDecompile | Out-Null
$fabricReport = Get-Content -LiteralPath (Get-FixtureReportLog $fabricDownloads 'Rain Check - JAR inspection') -Raw
if ($fabricReport -match 'Attack cancel hook|Combat or movement mixin cancel|Reach mixin hook|Use cancel hook') {
    throw "A Fabric API event Mixin was treated as a cheat hook. Report: $fabricReport"
}
$clickCancel = New-FixtureArchive 'click-cancel.jar' 'ClickCancelFixture' ''
$clickDownloads = Join-Path $workspace 'Click Downloads'
[void][IO.Directory]::CreateDirectory($clickDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $clickCancel -DownloadsDirectory $clickDownloads -NoDecompile | Out-Null
$clickReport = Get-Content -LiteralPath (Get-FixtureReportLog $clickDownloads 'Rain Check - JAR inspection') -Raw
if ($clickReport -notmatch 'Click cancel hook \| ClickCancelFixture') {
    throw "A mouse click Mixin cancel was missed. Report: $clickReport"
}
foreach ($ordinary in @(
    @{ Jar = 'mouse-look.jar'; Class = 'MouseLookFixture'; Folder = 'Mouse Look Downloads'; Why = 'A mouse look Mixin was treated as a click cancel.' },
    @{ Jar = 'auto-spin.jar'; Class = 'AutoSpinAttackFixture'; Folder = 'Auto Spin Downloads'; Why = 'An isAutoSpinAttack Mixin was treated as a combat hook.' },
    @{ Jar = 'packet-receive.jar'; Class = 'PacketReceiveFixture'; Folder = 'Packet Receive Downloads'; Why = 'A packet receive Mixin was treated as a packet send cancel.' },
    @{ Jar = 'add-velocity.jar'; Class = 'AddVelocityFixture'; Folder = 'Add Velocity Downloads'; Why = 'An addVelocity Mixin was treated as a velocity hook.' }
)) {
    $archive = New-FixtureArchive $ordinary.Jar $ordinary.Class ''
    $folder = Join-Path $workspace $ordinary.Folder
    [void][IO.Directory]::CreateDirectory($folder)
    & $scanner -Combined -NoLiveWatch -Offline -InspectJar $archive -DownloadsDirectory $folder -NoDecompile | Out-Null
    $ordinaryReport = Get-Content -LiteralPath (Get-FixtureReportLog $folder 'Rain Check - JAR inspection') -Raw
    if ($ordinaryReport -match 'Keyboard input cancel|Attack cancel hook|Use cancel hook|Click cancel hook|Packet send cancel|Reach mixin hook|Movement mixin hook|Velocity mixin hook|Hitbox mixin hook|NoFall mixin hook|Freecam mixin hook|Flight mixin hook|Speed mixin hook|Combat or movement mixin cancel') {
        throw "$($ordinary.Why) Report: $ordinaryReport"
    }
}
$libraryAttack = Join-Path $mods 'puzzleslib-events.jar'
$libraryArchive = [IO.Compression.ZipFile]::Open($libraryAttack,'Create')
try {
    $entry = $libraryArchive.CreateEntry('fuzs/puzzleslib/fabric/mixin/AttackCancelFixture.class')
    $source = [IO.File]::OpenRead((Join-Path $classes 'AttackCancelFixture.class'))
    $target = $entry.Open()
    try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
} finally { $libraryArchive.Dispose() }
$libraryDownloads = Join-Path $workspace 'Library Downloads'
[void][IO.Directory]::CreateDirectory($libraryDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $libraryAttack -DownloadsDirectory $libraryDownloads -NoDecompile | Out-Null
$libraryReport = Get-Content -LiteralPath (Get-FixtureReportLog $libraryDownloads 'Rain Check - JAR inspection') -Raw
if ($libraryReport -match 'Attack cancel hook|Combat or movement mixin cancel|Reach mixin hook|Use cancel hook') {
    throw "A PuzzlesLib event Mixin was treated as a cheat hook. Report: $libraryReport"
}
$maceSwap = New-FixtureArchive 'mace-swap.jar' 'MaceSwapFixture' ''
$maceDownloads = Join-Path $workspace 'Mace Downloads'
[void][IO.Directory]::CreateDirectory($maceDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $maceSwap -DownloadsDirectory $maceDownloads -NoDecompile | Out-Null
$maceReport = Get-Content -LiteralPath (Get-FixtureReportLog $maceDownloads 'Rain Check - JAR inspection') -Raw
if ($maceReport -notmatch 'AutoMace combat automation') {
    throw "A mace swap with a forced key press was missed. Report: $maceReport"
}
$stunSlam = New-FixtureArchive 'stun-slam.jar' 'StunSlamFixture' ''
$stunDownloads = Join-Path $workspace 'Stun Downloads'
[void][IO.Directory]::CreateDirectory($stunDownloads)
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $stunSlam -DownloadsDirectory $stunDownloads -NoDecompile | Out-Null
$stunReport = Get-Content -LiteralPath (Get-FixtureReportLog $stunDownloads 'Rain Check - JAR inspection') -Raw
if ($stunReport -notmatch 'StunSlam combat automation' -or $stunReport -notmatch 'BreachSwap combat automation') {
    throw "A shield, axe, and Breach mace swap was not named StunSlam and BreachSwap. Report: $stunReport"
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
foreach ($name in 'Format-SuspectedCheat','Get-TotemFindingType','Get-FindingHeadline','Get-FlagExplanation','Get-TicketModuleLabelEvidence','Test-ReportHeading','Get-ReportSectionEnd','Get-ReportSection','New-HtmlScanReport','Format-InputTrace','Get-CheckerConfigPath','Get-RecycleFindingMetadata','Get-PostLaunchFileChange') {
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
foreach ($name in 'Get-InstanceGameLogDirectories','Get-AdditionalLauncherLogs') {
    $launcherFunction = $scannerAst.Find({ param($node)
        $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    },$true)
    . ([scriptblock]::Create($launcherFunction.Extent.Text))
}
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
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $loader -DownloadsDirectory $diagnostic | Out-Null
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
& $scanner -Combined -NoLiveWatch -Offline -InspectJar $itemFixture -DownloadsDirectory $itemReport | Out-Null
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
    & $scanner -Combined -NoLiveWatch -Offline -InspectJar $path -DownloadsDirectory $output | Out-Null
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
    & $scanner -Combined -NoLiveWatch -Offline -InspectJar $variant -DownloadsDirectory $output | Out-Null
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
    & $scanner -Combined -NoLiveWatch -Offline -InspectJar $jar -DownloadsDirectory $out | Out-Null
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
& $scanner -Combined -NoLiveWatch -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $dispatchGame -DownloadsDirectory $dispatchReports | Out-Null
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
& $scanner -Combined -NoLiveWatch -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $primaryBanRoot -DownloadsDirectory $banOutput | Out-Null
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

$discoveryGame = Join-Path $workspace 'Discovery instance'
$discoveryMods = Join-Path $discoveryGame 'mods'
$discoveryDownloads = Join-Path $workspace 'Discovery downloads'
foreach ($directory in @((Join-Path $discoveryGame 'logs'), $discoveryMods, $discoveryDownloads)) {
    [void][IO.Directory]::CreateDirectory($directory)
}
$disabledSource = New-FixtureArchive 'discovery-source.jar' 'TracedAttack' 'discovery-fixture'
$disabledPath = Join-Path $discoveryMods 'notes.jar.disabled'
Move-Item -LiteralPath $disabledSource -Destination $disabledPath
$loosePath = Join-Path $discoveryDownloads 'quarterly-notes.jar'
Copy-Item -LiteralPath $disabledPath -Destination $loosePath
$identityJar = Join-Path $discoveryMods 'identity-notes.jar'
$identityArchive = [IO.Compression.ZipFile]::Open($identityJar, 'Create')
try {
    foreach ($entryName in 'net/ccbluex/liquidbounce/FDPClient.class','org/kamiblue/client/KamiMod.class') {
        $entry = $identityArchive.CreateEntry($entryName)
        $bytes = [Text.Encoding]::ASCII.GetBytes('fixture')
        $stream = $entry.Open()
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    }
} finally { $identityArchive.Dispose() }
& $scanner -Combined -NoLiveWatch -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $discoveryGame -DownloadsDirectory $discoveryDownloads | Out-Null
$discoveryReport = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $discoveryDownloads)
if (-not $discoveryReport.Contains($disabledPath) -or
    -not $discoveryReport.Contains($loosePath) -or
    -not $discoveryReport.Contains($identityJar) -or
    $discoveryReport -notmatch 'entity from a hit result flows into an attack' -or
    $discoveryReport -notmatch 'FDPClient' -or
    $discoveryReport -notmatch 'KAMI Blue') {
    throw "Renamed, disabled, or class-identified archives were missed. $discoveryReport"
}

$renamedDownloads = Join-Path $workspace 'Renamed downloads'
[void][IO.Directory]::CreateDirectory($renamedDownloads)
$renamedClientJar = Join-Path $renamedDownloads 'quarterly-archive.jar'
$renamedClientArchive = [IO.Compression.ZipFile]::Open($renamedClientJar, 'Create')
try {
    foreach ($entryName in @(
        'net/futureclient/client/Future.class',
        'myau/Myau.class',
        'dev/dov/hack/echo/client/EchoClient.class',
        'ru/avdeeeeeva/Client.class',
        'dev/purxiy/mixin/Example.class',
        'net/anubis/client/AnubisClientMod.class',
        'dev/ferroe/FerroeClient.class',
        'com/corz/client/CorzClient.class',
        'dev/zprestige/prestige/client/Prestige.class',
        'assets/augustus/pictures/cpremium-icon-128.png'
    )) {
        $entry = $renamedClientArchive.CreateEntry($entryName)
        $bytes = [Text.Encoding]::ASCII.GetBytes('renamed-client-fixture')
        $stream = $entry.Open()
        try { $stream.Write($bytes, 0, $bytes.Length) } finally { $stream.Dispose() }
    }
} finally { $renamedClientArchive.Dispose() }
& $scanner -Combined -NoLiveWatch -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $discoveryGame -DownloadsDirectory $renamedDownloads | Out-Null
$renamedReport = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $renamedDownloads)
foreach ($clientName in 'Future Client','Myau','Echo Client','Gooba Client','Purxiy Client','Anubis Client','Ferroe Client','C Client','Prestige','CPremium Client') {
    if ($renamedReport -notmatch [regex]::Escape($clientName)) {
        throw "A renamed archive lost the hash-independent $clientName rule. $renamedReport"
    }
}
if ($renamedReport -match 'SHA-256 15a72d8c5236ad68cf82246e5ecc98f8df302a33e758be1b3086a7aaafc77a5c') {
    throw 'The renamed fixture was treated as the original C Client download hash.'
}

$packedDownloads = Join-Path $workspace 'Packed downloads'
[void][IO.Directory]::CreateDirectory($packedDownloads)
$innerPacked = Join-Path $workspace 'packed-inner.jar'
Copy-Item -LiteralPath (Join-Path $mods 'renamed-first.jar') -Destination $innerPacked
$sevenZip = @(
    (Join-Path ${env:ProgramFiles} '7-Zip\7z.exe'),
    (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
$packedArchive = Join-Path $packedDownloads 'quarterly-pack.7z'
if ($sevenZip) {
    & $sevenZip a -y $packedArchive $innerPacked | Out-Null
    if ($LASTEXITCODE) { throw 'Could not create the 7z fixture.' }
} else {
    [IO.File]::WriteAllBytes($packedArchive, [byte[]](0x37,0x7A,0xBC,0xAF,0x27,0x1C,0,0))
}
& $scanner -Combined -NoLiveWatch -Offline -NoDecompile -NoBamPrompt -NoPrefetchPrompt -MinecraftDirectory $discoveryGame -DownloadsDirectory $packedDownloads | Out-Null
$packedReport = Get-Content -Raw -LiteralPath (Get-FixtureReportLog $packedDownloads)
if ($sevenZip) {
    if ($packedReport -notmatch 'packed-inner\.jar' -or $packedReport -notmatch 'entity from a hit result flows into an attack') {
        throw "A 7z archive hid the inner triggerbot JAR. $packedReport"
    }
} elseif ($packedReport -notmatch 'RAR or 7z inspection needs 7-Zip') {
    throw "A 7z archive without 7-Zip was treated as fully inspected. $packedReport"
}

function Add-ArchiveBytes($Archive, [string]$Name, [byte[]]$Bytes) {
    $entry = $Archive.CreateEntry($Name)
    $stream = $entry.Open()
    try { $stream.Write($Bytes, 0, $Bytes.Length) } finally { $stream.Dispose() }
}
function Protect-Xor([byte[]]$Bytes, [byte[]]$Key) {
    $copy = [byte[]]$Bytes.Clone()
    for ($i = 0; $i -lt $copy.Length; $i++) { $copy[$i] = $copy[$i] -bxor $Key[$i % $Key.Length] }
    $copy
}
function Protect-Aes([byte[]]$Bytes, [byte[]]$Key, [byte[]]$IV) {
    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.Key = $Key
        $aes.IV = $IV
        $aes.Mode = [Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $encryptor = $aes.CreateEncryptor()
        try { $encryptor.TransformFinalBlock($Bytes, 0, $Bytes.Length) } finally { $encryptor.Dispose() }
    } finally { $aes.Dispose() }
}
function New-RecoveryArchive([string]$Name, [string]$Class, [hashtable]$Resources) {
    $path = Join-Path $workspace $Name
    $archive = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $classes "$Class.class"), "$Class.class")
        $metadata = [IO.StreamWriter]::new($archive.CreateEntry('fabric.mod.json').Open())
        try { $metadata.Write((@{ id = ($Class.ToLowerInvariant()); entrypoints = @{ client = @($Class) } } | ConvertTo-Json -Depth 4 -Compress)) }
        finally { $metadata.Dispose() }
        foreach ($resource in $Resources.GetEnumerator()) { Add-ArchiveBytes $archive $resource.Key $resource.Value }
    } finally { $archive.Dispose() }
    $path
}
function Get-RecoveryReport([string]$Jar) {
    $output = Join-Path $workspace ([IO.Path]::GetFileNameWithoutExtension($Jar) + '-recovery')
    & $scanner -Combined -NoLiveWatch -Offline -InspectJar $Jar -DownloadsDirectory $output | Out-Null
    Get-Content -LiteralPath (Get-FixtureReportLog $output 'Rain Check - JAR inspection') -Raw
}

$plainClass = [IO.File]::ReadAllBytes((Join-Path $classes 'TracedAttack.class'))
$xorKey = [byte[]](90, 60, 17)
$aesKey = [byte[]](1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16)
$aesIv = [byte[]](16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1)
$unreadJar = Join-Path $workspace 'unread-class.jar'
$unreadArchive = [IO.Compression.ZipFile]::Open($unreadJar, 'Create')
try { Add-ArchiveBytes $unreadArchive 'Hidden.class' (Protect-Xor $plainClass $xorKey) }
finally { $unreadArchive.Dispose() }
$unreadReport = Get-RecoveryReport $unreadJar
if ($unreadReport -notmatch 'Class file is not readable Java bytecode \| Hidden\.class') {
    throw "An unreadable class entry was skipped. $unreadReport"
}
$singleXorJar = Join-Path $workspace 'single-xor-class.jar'
$singleXorArchive = [IO.Compression.ZipFile]::Open($singleXorJar, 'Create')
try { Add-ArchiveBytes $singleXorArchive 'Hidden.class' (Protect-Xor $plainClass ([byte[]](90))) }
finally { $singleXorArchive.Dispose() }
$singleXorReport = Get-RecoveryReport $singleXorJar
if ($singleXorReport -notmatch 'recovered encrypted classes \| Hidden\.class' -or
    $singleXorReport -notmatch 'entity from a hit result flows into an attack.*Recovered Hidden\.class > Hidden\.class') {
    throw "Single-byte XOR recovery missed an unreadable class entry. $singleXorReport"
}
$unreadGame = Join-Path $workspace 'Unread Instance'
$unreadMods = Join-Path $unreadGame 'mods'
$unreadDownloads = Join-Path $workspace 'Unread Downloads'
foreach ($directory in @($unreadMods,$unreadDownloads,(Join-Path $unreadGame 'logs'))) {
    [void][IO.Directory]::CreateDirectory($directory)
}
Copy-Item -LiteralPath $unreadJar -Destination (Join-Path $unreadMods 'unread-class.jar')
& $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $unreadGame -DownloadsDirectory $unreadDownloads -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 | Out-Null
$unreadFindingReport = Get-Content -LiteralPath (Get-FixtureReportLog $unreadDownloads) -Raw
if ($unreadFindingReport -notmatch 'A \.class entry does not start with a Java class header' -or
    $unreadFindingReport -match 'Class file is not readable Java bytecode \(code indicator\)' -or
    $unreadFindingReport -match 'A class path, package, or entrypoint matches a catalog rule') {
    throw "An unreadable class used the catalog explanation. $unreadFindingReport"
}

$xorJar = New-RecoveryArchive 'xor-loader.jar' 'XorLoaderFixture' @{ 'payload.bin' = (Protect-Xor $plainClass $xorKey) }
$xorReport = Get-RecoveryReport $xorJar
if ($xorReport -notmatch 'recovered encrypted classes \| payload\.bin' -or
    $xorReport -notmatch 'entity from a hit result flows into an attack.*Recovered payload\.bin > TracedAttack\.class') {
    throw "XOR class recovery missed the embedded combat class. $xorReport"
}

$aesJar = New-RecoveryArchive 'aes-loader.jar' 'AesLoaderFixture' @{ 'payload.bin' = (Protect-Aes $plainClass $aesKey $aesIv) }
$aesReport = Get-RecoveryReport $aesJar
if ($aesReport -notmatch 'recovered encrypted classes \| payload\.bin \[.*AES' -or
    $aesReport -notmatch 'entity from a hit result flows into an attack.*Recovered payload\.bin > TracedAttack\.class') {
    throw "AES class recovery missed the embedded combat class. $aesReport"
}
$xorGame = Join-Path $workspace 'Xor Instance'
$xorMods = Join-Path $xorGame 'mods'
$xorDownloads = Join-Path $workspace 'Xor Downloads'
foreach ($directory in @($xorMods,$xorDownloads,(Join-Path $xorGame 'logs'))) {
    [void][IO.Directory]::CreateDirectory($directory)
}
Copy-Item -LiteralPath $xorJar -Destination (Join-Path $xorMods 'xor-loader.jar')
& $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $xorGame -DownloadsDirectory $xorDownloads -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 | Out-Null
$xorFindingReport = Get-Content -LiteralPath (Get-FixtureReportLog $xorDownloads) -Raw
$xorFinding = [regex]::Match($xorFindingReport,'(?ms)^F\d+ \| xor-loader\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
if ($xorFinding -notmatch '(?m)^  Suspected cheat: TriggerBot\r?$' -or
    $xorFinding -match '(?m)^  Suspected cheat:.*Recovered encrypted classes' -or
    $xorFinding -notmatch 'TracedAttack\.class') {
    throw "Recovered XOR classes were labeled as the cheat type or lost the class name. $xorFinding"
}

$runtimeJar = New-RecoveryArchive 'runtime-loader.jar' 'RuntimeKeyLoaderFixture' @{ 'payload.bin' = (Protect-Aes $plainClass $aesKey $aesIv) }
$runtimeReport = Get-RecoveryReport $runtimeJar
if ($runtimeReport -notmatch 'encrypted class loader' -or
    $runtimeReport -notmatch 'Encrypted class recovery incomplete' -or
    $runtimeReport -match 'entity from a hit result flows into an attack') {
    throw "A runtime-key loader was treated as recovered or left unreported. $runtimeReport"
}

$labelJar = New-RecoveryArchive 'aes-labels.jar' 'AesLabelFixture' @{
    'killaura.bin' = (Protect-Aes ([Text.Encoding]::UTF8.GetBytes('KillAura')) $aesKey $aesIv)
    'autocrystal.bin' = (Protect-Aes ([Text.Encoding]::UTF8.GetBytes('AutoCrystal')) $aesKey $aesIv)
}
$labelReport = Get-RecoveryReport $labelJar
if ($labelReport -notmatch 'Related module labels \| KillAura \[' -or
    $labelReport -notmatch 'Related module labels \| AutoCrystal \[') {
    throw "AES module labels were not recovered. $labelReport"
}

$imageJar = New-RecoveryArchive 'image-only.jar' 'ImageFixture' @{
    'icon.png' = [byte[]](137,80,78,71,13,10,26,10,0,0,0,13,73,72,68,82)
}
$imageReport = Get-RecoveryReport $imageJar
if ($imageReport -match 'recovered encrypted classes|encrypted class loader|Class file is not readable Java bytecode|Related module labels') {
    throw "An ordinary image resource was treated as an encrypted payload. $imageReport"
}

$catalogGame = Join-Path $workspace 'Catalog Instance'
$catalogMods = Join-Path $catalogGame 'mods'
$catalogDownloads = Join-Path $workspace 'Catalog Downloads'
foreach ($directory in @($catalogMods,$catalogDownloads,(Join-Path $catalogGame 'logs'))) {
    [void][IO.Directory]::CreateDirectory($directory)
}
$catalogJar = Join-Path $catalogMods 'catalog-hash.jar'
Copy-Item -LiteralPath $actual -Destination $catalogJar
$catalogHash = (Get-FileHash -LiteralPath $catalogJar -Algorithm SHA256).Hash.ToLowerInvariant()
$catalogCsv = Join-Path $workspace 'fixture-hashes.csv'
"Name,SHA256,Kind,Bytes,Source`nFixture Catalog Client,$catalogHash,Jar,$((Get-Item -LiteralPath $catalogJar).Length),Local fixture" |
    Set-Content -LiteralPath $catalogCsv -Encoding ASCII
& $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $catalogGame -DownloadsDirectory $catalogDownloads -NoDecompile -NoBamPrompt -NoPrefetchPrompt -ArchiveWorkers 1 -CheatCatalog $catalogCsv | Out-Null
$catalogReport = Get-Content -LiteralPath (Get-FixtureReportLog $catalogDownloads) -Raw
$catalogFinding = [regex]::Match($catalogReport,'(?ms)^F\d+ \| catalog-hash\.jar\r?\n.*?(?=^F\d+ \| |^Generic review signals|^Suspicious mods in current instance)').Value
if ($catalogFinding -notmatch '(?m)^  Suspected cheat: Fixture Catalog Client' -or
    $catalogFinding -match '(?m)^  Suspected cheat: Type undetermined\r?$') {
    throw "A catalog hash match did not use the client name. $catalogFinding"
}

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
