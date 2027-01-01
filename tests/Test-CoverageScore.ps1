# Scored coverage suite for Rain Check local evidence categories.
# A category passes at 85% or higher. Ordinary controls must stay clean.
$ErrorActionPreference = 'Stop'
$scanner = Join-Path (Split-Path -Parent $PSScriptRoot) 'RainCheck.ps1'
. (Join-Path $PSScriptRoot 'ReportFixture.ps1')
$javac = (Get-Command javac.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$workspace = Join-Path ([IO.Path]::GetTempPath()) ('Rain Check Coverage Score ' + [guid]::NewGuid().ToString('N'))
$classes = Join-Path $workspace 'classes'
$jars = Join-Path $workspace 'jars'
$natives = Join-Path $workspace 'natives'
$macros = Join-Path $workspace 'macros'
$downloads = Join-Path $workspace 'Downloads'
$baselinePath = Join-Path $PSScriptRoot 'coverage-baseline.json'
$requirePass = $args -contains '-RequirePass'
try {
foreach ($directory in @($classes, $jars, $natives, $macros, $downloads)) {
    [void][IO.Directory]::CreateDirectory($directory)
}

$java = [ordered]@{
    'net/minecraft/entity/Entity.java' = 'package net.minecraft.entity; public class Entity {}'
    'net/minecraft/util/hit/EntityHitResult.java' = 'package net.minecraft.util.hit; public class EntityHitResult { public net.minecraft.entity.Entity getEntity() { return null; } }'
    'net/minecraft/client/network/ClientPlayerInteractionManager.java' = 'package net.minecraft.client.network; public class ClientPlayerInteractionManager { public void attackEntity(net.minecraft.entity.Entity player, net.minecraft.entity.Entity target) {} public void interactItem(Object player, Object hand) {} public void interactBlock(Object target) {} }'
    'net/minecraft/client/MinecraftClient.java' = 'package net.minecraft.client; public class MinecraftClient { public Object crosshairTarget; public void setCameraEntity(net.minecraft.entity.Entity entity) {} public net.minecraft.entity.player.PlayerEntity player; }'
    'net/minecraft/entity/player/PlayerEntity.java' = 'package net.minecraft.entity.player; public class PlayerEntity extends net.minecraft.entity.Entity { public float getHealth() { return 20; } public int getHunger() { return 20; } public boolean isUsingItem() { return false; } public void setSprinting(boolean value) {} }'
    'net/minecraft/item/Items.java' = 'package net.minecraft.item; public class Items { public static final Object BOW = new Object(), GOLDEN_APPLE = new Object(), COOKED_BEEF = new Object(), TOTEM_OF_UNDYING = new Object(), OBSIDIAN = new Object(); }'
    'net/minecraft/item/ItemStack.java' = 'package net.minecraft.item; public class ItemStack { public boolean isOf(Object item) { return false; } }'
    'net/minecraft/client/network/OtherClientPlayerEntity.java' = 'package net.minecraft.client.network; public class OtherClientPlayerEntity extends net.minecraft.entity.Entity {}'
    'net/minecraftforge/event/TickEvent.java' = 'package net.minecraftforge.event; public class TickEvent { public static class ClientTickEvent {} }'
    'meteordevelopment/meteorclient/MeteorClient.java' = 'package meteordevelopment.meteorclient; public class MeteorClient {}'
    'net/wurstclient/WurstInitializer.java' = 'package net.wurstclient; public class WurstInitializer {}'
    'org/bleachhack/BleachHack.java' = 'package org.bleachhack; public class BleachHack {}'
    'thunder/hack/ThunderHack.java' = 'package thunder.hack; public class ThunderHack {}'
    'com/lambda/Lambda.java' = 'package com.lambda; public class Lambda {}'
    'net/aoba/Aoba.java' = 'package net.aoba; public class Aoba {}'
    'me/dustin/jex/load/JexLoad.java' = 'package me.dustin.jex.load; public class JexLoad {}'
    'org/kamiblue/client/KamiMod.java' = 'package org.kamiblue.client; public class KamiMod {}'
    'TracedAttack.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class TracedAttack {
    Entity player; EntityHitResult hit; ClientPlayerInteractionManager controller;
    void tick(ClientTickEvent event) { Entity clicked = hit.getEntity(); controller.attackEntity(player, clicked); }
}
'@
    'HelperHop1.java' = 'public class HelperHop1 { HelperHop2 next = new HelperHop2(); void tick(net.minecraftforge.event.TickEvent.ClientTickEvent event) { next.step(); } }'
    'HelperHop2.java' = 'public class HelperHop2 { HelperHop3 next = new HelperHop3(); void step() { next.step(); } }'
    'HelperHop3.java' = 'public class HelperHop3 { HelperHop4 next = new HelperHop4(); void step() { next.step(); } }'
    'HelperHop4.java' = 'public class HelperHop4 { HelperHop5 next = new HelperHop5(); void step() { next.attack(); } }'
    'HelperHop5.java' = 'public class HelperHop5 { HelperHop6 next = new HelperHop6(); void attack() { next.attack(); } }'
    'HelperHop6.java' = 'public class HelperHop6 { HelperHop7 next = new HelperHop7(); void attack() { next.attack(); } }'
    'HelperHop7.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
public class HelperHop7 {
    Entity player; EntityHitResult hit; ClientPlayerInteractionManager controller;
    void attack() { Entity clicked = hit.getEntity(); controller.attackEntity(player, clicked); }
}
'@
    'a/b/c/d.java' = @'
package a.b.c;
import net.minecraft.entity.Entity;
import net.minecraft.util.hit.EntityHitResult;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class d {
    Entity e; EntityHitResult f; ClientPlayerInteractionManager g;
    void a(ClientTickEvent event) { Entity h = f.getEntity(); g.attackEntity(e, h); }
}
'@
    'AutoEatFixture.java' = @'
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.item.*;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class AutoEatFixture {
    PlayerEntity player; ItemStack stack; ClientPlayerInteractionManager manager;
    void tick(ClientTickEvent event) {
        if (player.getHunger() < 16 && stack.isOf(Items.COOKED_BEEF)) manager.interactItem(player, null);
    }
}
'@
    'AutoBowFixture.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.item.*;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class AutoBowFixture {
    ItemStack stack; Entity target; ClientPlayerInteractionManager manager;
    void tick(ClientTickEvent event) {
        if (stack.isOf(Items.BOW) && target != null) manager.interactItem(null, null);
    }
}
'@
    'WTapFixture.java' = @'
import net.minecraft.entity.Entity;
import net.minecraft.entity.player.PlayerEntity;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class WTapFixture {
    PlayerEntity player; Entity target; ClientPlayerInteractionManager manager;
    void tick(ClientTickEvent event) {
        player.setSprinting(false);
        manager.attackEntity(player, target);
        player.setSprinting(true);
    }
}
'@
    'SurroundFixture.java' = @'
import net.minecraft.item.*;
import net.minecraft.client.network.ClientPlayerInteractionManager;
import net.minecraftforge.event.TickEvent.ClientTickEvent;
public class SurroundFixture {
    ItemStack stack; ClientPlayerInteractionManager manager;
    void tick(ClientTickEvent event) {
        if (stack.isOf(Items.OBSIDIAN)) manager.interactBlock(null);
    }
}
'@
    'OrdinaryHud.java' = 'public class OrdinaryHud { void render() {} }'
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
    public void onInitializeClient() throws Exception {
        byte[] key = System.getProperty("payload.key").getBytes("UTF-8");
        Cipher cipher = Cipher.getInstance("AES/CBC/PKCS5Padding");
        cipher.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key, "AES"), new IvParameterSpec(new byte[16]));
        byte[] data = cipher.doFinal(getClass().getResourceAsStream("/payload.bin").readAllBytes());
        defineClass("TracedAttack", data, 0, data.length);
    }
}
'@
}

$sources = foreach ($entry in $java.GetEnumerator()) {
    $path = Join-Path $classes $entry.Key
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $path))
    [IO.File]::WriteAllText($path, $entry.Value)
    $path
}
& $javac --release 17 -d $classes @sources
if ($LASTEXITCODE) { throw 'Could not compile coverage fixtures.' }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Add-ZipClass($Archive, [string]$ClassPath) {
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($Archive, (Join-Path $classes (($ClassPath -replace '/', '\') + '.class')), ($ClassPath + '.class'))
}
function New-Jar([string]$Name, [string[]]$ClassPaths, [string]$Id, [string]$Entry) {
    $path = Join-Path $jars $Name
    $archive = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
        foreach ($classPath in $ClassPaths) { Add-ZipClass $archive $classPath }
        if ($Id) {
            $metadata = [IO.StreamWriter]::new($archive.CreateEntry('fabric.mod.json').Open())
            try {
                $mod = @{ id = $Id }
                if ($Entry) { $mod.entrypoints = @{ client = @($Entry) } }
                $metadata.Write(($mod | ConvertTo-Json -Depth 4 -Compress))
            } finally { $metadata.Dispose() }
        }
    } finally { $archive.Dispose() }
    $path
}
function Protect-Xor([byte[]]$Bytes, [byte[]]$Key) {
    $copy = [byte[]]$Bytes.Clone()
    for ($i = 0; $i -lt $copy.Length; $i++) { $copy[$i] = $copy[$i] -bxor $Key[$i % $Key.Length] }
    $copy
}
function Protect-Aes([byte[]]$Bytes, [byte[]]$Key, [byte[]]$IV) {
    $aes = [Security.Cryptography.Aes]::Create()
    try {
        $aes.Key = $Key; $aes.IV = $IV
        $aes.Mode = [Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
        $encryptor = $aes.CreateEncryptor()
        try { $encryptor.TransformFinalBlock($Bytes, 0, $Bytes.Length) } finally { $encryptor.Dispose() }
    } finally { $aes.Dispose() }
}
function New-RecoveryJar([string]$Name, [string]$Class, [byte[]]$Payload) {
    $path = Join-Path $jars $Name
    $archive = [IO.Compression.ZipFile]::Open($path, 'Create')
    try {
        Add-ZipClass $archive $Class
        $metadata = [IO.StreamWriter]::new($archive.CreateEntry('fabric.mod.json').Open())
        try { $metadata.Write((@{ id = $Class.ToLowerInvariant(); entrypoints = @{ client = @($Class) } } | ConvertTo-Json -Depth 4 -Compress)) }
        finally { $metadata.Dispose() }
        $entry = $archive.CreateEntry('payload.bin')
        $stream = $entry.Open()
        try { $stream.Write($Payload, 0, $Payload.Length) } finally { $stream.Dispose() }
    } finally { $archive.Dispose() }
    $path
}
function New-MinimalPe([string]$Name, [string]$Marker) {
    $path = Join-Path $natives $Name
    $bytes = New-Object byte[] 1024
    $bytes[0] = 0x4D; $bytes[1] = 0x5A
    [BitConverter]::GetBytes([int]0x80).CopyTo($bytes, 0x3C)
    $bytes[0x80] = 0x50; $bytes[0x81] = 0x45
    [BitConverter]::GetBytes([uint16]0x8664).CopyTo($bytes, 0x84)
    [BitConverter]::GetBytes([uint16]1).CopyTo($bytes, 0x86)
    [BitConverter]::GetBytes([uint16]0xF0).CopyTo($bytes, 0x94)
    [BitConverter]::GetBytes([uint16]0x22).CopyTo($bytes, 0x96)
    [BitConverter]::GetBytes([uint16]0x20B).CopyTo($bytes, 0x98)
    [BitConverter]::GetBytes([uint32]0x1000).CopyTo($bytes, 0x98 + 16)
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($bytes, 0x98 + 20)
    [BitConverter]::GetBytes([uint32]0x2000).CopyTo($bytes, 0x98 + 56)
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($bytes, 0x98 + 60)
    [BitConverter]::GetBytes([uint16]6).CopyTo($bytes, 0x98 + 68)
    $section = 0x188
    [Text.Encoding]::ASCII.GetBytes('.rdata').CopyTo($bytes, $section)
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($bytes, $section + 8)
    [BitConverter]::GetBytes([uint32]0x1000).CopyTo($bytes, $section + 12)
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($bytes, $section + 16)
    [BitConverter]::GetBytes([uint32]0x200).CopyTo($bytes, $section + 20)
    [BitConverter]::GetBytes([uint32]0x40000040).CopyTo($bytes, $section + 36)
    $markerBytes = [Text.Encoding]::ASCII.GetBytes($Marker + [char]0)
    $markerBytes.CopyTo($bytes, 0x220)
    [IO.File]::WriteAllBytes($path, $bytes)
    $path
}
function Get-InspectReport([string]$Jar) {
    $output = Join-Path $downloads ([IO.Path]::GetFileNameWithoutExtension($Jar) + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    [void][IO.Directory]::CreateDirectory($output)
    & $scanner -Combined -NoLiveWatch -Offline -InspectJar $Jar -DownloadsDirectory $output -NoDecompile | Out-Null
    Get-Content -LiteralPath (Get-FixtureReportLog $output 'Rain Check - JAR inspection') -Raw
}
function Get-NativeReport([string]$File) {
    $output = Join-Path $downloads ([IO.Path]::GetFileNameWithoutExtension($File) + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    [void][IO.Directory]::CreateDirectory($output)
    & $scanner -Combined -NoLiveWatch -Offline -InspectNativeFile $File -DownloadsDirectory $output -NoDecompile | Out-Null
    Get-Content -LiteralPath (Get-FixtureReportLog $output 'Rain Check - Native file inspection') -Raw
}
function Test-Caught([string]$Report, [string]$Pattern) {
    return [bool]($Report -match $Pattern)
}

$plainClass = [IO.File]::ReadAllBytes((Join-Path $classes 'TracedAttack.class'))
$xorKey = [byte[]](90, 60, 17)
$aesKey = [byte[]](1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16)
$aesIv = [byte[]](16,15,14,13,12,11,10,9,8,7,6,5,4,3,2,1)

$cases = [Collections.Generic.List[object]]::new()
function Add-Case([string]$Category, [string]$Name, [bool]$Positive, [scriptblock]$Check) {
    $cases.Add([pscustomobject]@{ Category = $Category; Name = $Name; Positive = $Positive; Check = $Check })
}

$known = @(
    @{ Jar = (New-Jar 'meteor-like.jar' @('meteordevelopment/meteorclient/MeteorClient') 'meteor-client' 'meteordevelopment.meteorclient.MeteorClient'); Name = 'Meteor' }
    @{ Jar = (New-Jar 'wurst-like.jar' @('net/wurstclient/WurstInitializer') 'wurst' 'net.wurstclient.WurstInitializer'); Name = 'Wurst' }
    @{ Jar = (New-Jar 'bleach-like.jar' @('org/bleachhack/BleachHack') 'bleachhack' 'org.bleachhack.BleachHack'); Name = 'BleachHack' }
    @{ Jar = (New-Jar 'thunder-like.jar' @('thunder/hack/ThunderHack') 'thunderhack' 'thunder.hack.ThunderHack'); Name = 'ThunderHack' }
    @{ Jar = (New-Jar 'lambda-like.jar' @('com/lambda/Lambda') 'lambda' 'com.lambda.Lambda'); Name = 'Lambda' }
    @{ Jar = (New-Jar 'aoba-like.jar' @('net/aoba/Aoba') 'aoba' 'net.aoba.Aoba'); Name = 'Aoba' }
    @{ Jar = (New-Jar 'jex-like.jar' @('me/dustin/jex/load/JexLoad') 'jex' 'me.dustin.jex.load.JexLoad'); Name = 'Jex' }
    @{ Jar = (New-Jar 'kami-like.jar' @('org/kamiblue/client/KamiMod') 'kamiblue' 'org.kamiblue.client.KamiMod'); Name = 'KAMI' }
)
foreach ($item in $known) {
    $jar = $item.Jar; $label = $item.Name
    Add-Case 'known-client' $label $true { Test-Caught (Get-InspectReport $jar) $label }.GetNewClosure()
}

$renamed = New-Jar 'notes.jar' @('TracedAttack') '' ''
Add-Case 'renamed-readable' 'renamed-triggerbot' $true { Test-Caught (Get-InspectReport $renamed) 'TriggerBot|entity from a hit result' }
$repack = New-Jar 'assets-pack.jar' @('TracedAttack') 'ordinary-pack' ''
Add-Case 'renamed-readable' 'repacked-triggerbot' $true { Test-Caught (Get-InspectReport $repack) 'TriggerBot|entity from a hit result' }
$disabledName = New-Jar 'photo.jar' @('TracedAttack') '' ''
Add-Case 'renamed-readable' 'innocent-name' $true { Test-Caught (Get-InspectReport $disabledName) 'TriggerBot|entity from a hit result' }

$obf = New-Jar 'update.jar' @('a/b/c/d') '' ''
Add-Case 'obfuscated' 'short-names' $true { Test-Caught (Get-InspectReport $obf) 'TriggerBot|entity from a hit result' }
$helpers = New-Jar 'helper-chain.jar' @('HelperHop1','HelperHop2','HelperHop3','HelperHop4','HelperHop5','HelperHop6','HelperHop7') '' ''
Add-Case 'obfuscated' 'seven-hop-helpers' $true { Test-Caught (Get-InspectReport $helpers) 'TriggerBot|entity from a hit result|KillAura' }
$eat = New-Jar 'eat.jar' @('AutoEatFixture') '' ''
Add-Case 'obfuscated' 'auto-eat' $true { Test-Caught (Get-InspectReport $eat) 'Suspected cheat:.*AutoEat|Bytecode behavior:.*hunger|AutoEat combat|AutoEat automation' }
$bow = New-Jar 'bow.jar' @('AutoBowFixture') '' ''
Add-Case 'obfuscated' 'auto-bow' $true { Test-Caught (Get-InspectReport $bow) 'Suspected cheat:.*AutoBow|Bytecode behavior:.*bow|AutoBow automation' }
$wtap = New-Jar 'wtap.jar' @('WTapFixture') '' ''
Add-Case 'obfuscated' 'w-tap' $true { Test-Caught (Get-InspectReport $wtap) 'Suspected cheat:.*WTap|Bytecode behavior:.*sprint.*attack|WTap automation' }
$surround = New-Jar 'surround.jar' @('SurroundFixture') '' ''
Add-Case 'obfuscated' 'surround' $true { Test-Caught (Get-InspectReport $surround) 'Suspected cheat:.*Surround|Bytecode behavior:.*obsidian|Surround automation' }

$xorJar = New-RecoveryJar 'xor-loader.jar' 'XorLoaderFixture' (Protect-Xor $plainClass $xorKey)
Add-Case 'encrypted-key' 'xor-payload' $true { Test-Caught (Get-InspectReport $xorJar) 'recovered encrypted classes|TriggerBot' }
$aesJar = New-RecoveryJar 'aes-loader.jar' 'AesLoaderFixture' (Protect-Aes $plainClass $aesKey $aesIv)
Add-Case 'encrypted-key' 'aes-payload' $true { Test-Caught (Get-InspectReport $aesJar) 'recovered encrypted classes|TriggerBot' }
$b64Payload = [Text.Encoding]::ASCII.GetBytes([Convert]::ToBase64String($plainClass))
# Base64 of class bytes is not itself a class; recovery looks for class magic after decode.
$b64Jar = New-RecoveryJar 'b64-loader.jar' 'XorLoaderFixture' $b64Payload
Add-Case 'encrypted-key' 'base64-or-xor-loader' $true { Test-Caught (Get-InspectReport $b64Jar) 'recovered encrypted classes|encrypted class loader|TriggerBot' }

$runtimeJar = New-RecoveryJar 'runtime-loader.jar' 'RuntimeKeyLoaderFixture' (Protect-Aes $plainClass $aesKey $aesIv)
Add-Case 'runtime-key' 'runtime-aes' $true {
    $report = Get-InspectReport $runtimeJar
    (Test-Caught $report 'encrypted class loader|inspection incomplete|Recovery needs a runtime key') -and
        $report -notmatch 'No matching indicators in the checks that completed'
}
$unread = Join-Path $jars 'unread.jar'
$unreadArchive = [IO.Compression.ZipFile]::Open($unread, 'Create')
try {
    $entry = $unreadArchive.CreateEntry('Hidden.class')
    $stream = $entry.Open()
    try { $stream.Write([byte[]](1,2,3,4,5,6,7,8), 0, 8) } finally { $stream.Dispose() }
} finally { $unreadArchive.Dispose() }
Add-Case 'runtime-key' 'unreadable-class' $true { Test-Caught (Get-InspectReport $unread) 'not readable Java bytecode|inspection incomplete' }

$nativeKill = New-MinimalPe 'helper.dll' 'KillAura'
Add-Case 'native' 'killaura-dll' $true { Test-Caught (Get-NativeReport $nativeKill) 'KillAura|Combat automation' }
$nativeAim = New-MinimalPe 'overlay.exe' 'AimAssist'
Add-Case 'native' 'aimassist-exe' $true { Test-Caught (Get-NativeReport $nativeAim) 'AimAssist|Aim assist' }
$nativeVape = New-MinimalPe 'runtime.bin' 'AutoClicker'
Add-Case 'native' 'renamed-pe' $true { Test-Caught (Get-NativeReport $nativeVape) 'AutoClicker|Automatic clicking' }

$ahk = Join-Path $macros 'click.ahk'
Set-Content -LiteralPath $ahk -Value "Loop {`r`nClick`r`nSleep 50`r`n}" -Encoding ASCII
$py = Join-Path $macros 'click.py'
Set-Content -LiteralPath $py -Value "import pyautogui, time`r`nwhile True:`r`n    pyautogui.click()`r`n    time.sleep(0.05)" -Encoding ASCII
$ps1 = Join-Path $macros 'click.ps1'
Set-Content -LiteralPath $ps1 -Value "while (`$true) { [Windows.Forms.SendKeys]::SendWait(' '); Start-Sleep -Milliseconds 40 }" -Encoding ASCII
Add-Case 'macros' 'ahk-clicker' $true {
    $game = Join-Path $workspace 'Macro Instance'
    $modDir = Join-Path $game 'mods'
    [void][IO.Directory]::CreateDirectory($modDir)
    Copy-Item -LiteralPath $ahk -Destination (Join-Path $game 'click.ahk')
    $out = Join-Path $downloads 'macro-ahk'
    [void][IO.Directory]::CreateDirectory($out)
    & $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $game -DownloadsDirectory $out -NoDecompile -NoBamPrompt -NoPrefetchPrompt | Out-Null
    Test-Caught (Get-Content -LiteralPath (Get-FixtureReportLog $out) -Raw) 'click\.ahk|Timed click|AutoHotkey|macro'
}
Add-Case 'macros' 'python-clicker' $true {
    $game = Join-Path $workspace 'Python Macro Instance'
    [void][IO.Directory]::CreateDirectory((Join-Path $game 'mods'))
    Copy-Item -LiteralPath $py -Destination (Join-Path $game 'click.py')
    $out = Join-Path $downloads 'macro-py'
    [void][IO.Directory]::CreateDirectory($out)
    & $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $game -DownloadsDirectory $out -NoDecompile -NoBamPrompt -NoPrefetchPrompt | Out-Null
    Test-Caught (Get-Content -LiteralPath (Get-FixtureReportLog $out) -Raw) 'click\.py|Timed click script'
}
Add-Case 'macros' 'powershell-clicker' $true {
    $game = Join-Path $workspace 'PowerShell Macro Instance'
    [void][IO.Directory]::CreateDirectory((Join-Path $game 'mods'))
    Copy-Item -LiteralPath $ps1 -Destination (Join-Path $game 'click.ps1')
    $out = Join-Path $downloads 'macro-ps1'
    [void][IO.Directory]::CreateDirectory($out)
    & $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $game -DownloadsDirectory $out -NoDecompile -NoBamPrompt -NoPrefetchPrompt | Out-Null
    Test-Caught (Get-Content -LiteralPath (Get-FixtureReportLog $out) -Raw) 'click\.ps1|Timed click|macro'
}
Add-Case 'macros' 'saved-synapse-profile' $true {
    $game = Join-Path $workspace 'Synapse Macro Instance'
    [void][IO.Directory]::CreateDirectory((Join-Path $game 'mods'))
    @'
<Macro>
  <Name>click-profile</Name>
  <MacroEvents>
    <MacroEvent><KeyEvent><Makecode>30</Makecode><State>0</State></KeyEvent></MacroEvent>
    <MacroEvent><Delay>40</Delay></MacroEvent>
    <MacroEvent><KeyEvent><Makecode>30</Makecode><State>1</State></KeyEvent></MacroEvent>
    <MacroEvent><MouseEvent><MouseButton>1</MouseButton></MouseEvent></MacroEvent>
    <MacroEvent><Delay>40</Delay></MacroEvent>
    <MacroEvent><MouseEvent><MouseButton>1</MouseButton></MouseEvent></MacroEvent>
  </MacroEvents>
</Macro>
'@ | Set-Content -LiteralPath (Join-Path $game 'click-profile.xml') -Encoding UTF8
    $out = Join-Path $downloads 'macro-synapse'
    [void][IO.Directory]::CreateDirectory($out)
    & $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $game -DownloadsDirectory $out -NoDecompile -NoBamPrompt -NoPrefetchPrompt | Out-Null
    Test-Caught (Get-Content -LiteralPath (Get-FixtureReportLog $out) -Raw) 'click-profile\.xml|Razer Synapse saved sequence'
}
Add-Case 'macros' 'deleted-macro-leftover' $true {
    $game = Join-Path $workspace 'Deleted Macro Instance'
    [void][IO.Directory]::CreateDirectory((Join-Path $game 'mods'))
    $missing = Join-Path $game 'click.ahk'
    $csv = Join-Path $workspace 'macro-history.csv'
    $created = [datetimeoffset]::UtcNow.AddHours(-2).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $deleted = [datetimeoffset]::UtcNow.AddHours(-1).ToString('yyyy-MM-ddTHH:mm:ssZ')
    @(
        'Action,Timestamp,Path,PreviousPath,VolumeSerial'
        "Created,$created,$missing,,"
        "Deleted,$deleted,$missing,,"
    ) | Set-Content -LiteralPath $csv -Encoding ASCII
    $out = Join-Path $downloads 'macro-deleted'
    [void][IO.Directory]::CreateDirectory($out)
    & $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $game -DownloadsDirectory $out -NoDecompile -NoBamPrompt -NoPrefetchPrompt -FileHistoryCsv $csv | Out-Null
    Test-Caught (Get-Content -LiteralPath (Get-FixtureReportLog $out) -Raw) 'Deleted or missing macro leftover|Deleted run evidence|click\.ahk'
}

Add-Case 'deleted-runner' 'joined-history' $true {
    $game = Join-Path $workspace 'Deleted Runner Instance'
    [void][IO.Directory]::CreateDirectory((Join-Path $game 'mods'))
    $missing = Join-Path $game 'mods\augustus.jar'
    $csv = Join-Path $workspace 'file-history.csv'
    $created = [datetimeoffset]::UtcNow.AddHours(-2).ToString('yyyy-MM-ddTHH:mm:ssZ')
    $deleted = [datetimeoffset]::UtcNow.AddHours(-1).ToString('yyyy-MM-ddTHH:mm:ssZ')
    @(
        'Action,Timestamp,Path,PreviousPath,VolumeSerial'
        "Created,$created,$missing,,"
        "Deleted,$deleted,$missing,,"
    ) | Set-Content -LiteralPath $csv -Encoding ASCII
    $out = Join-Path $downloads 'deleted-runner'
    [void][IO.Directory]::CreateDirectory($out)
    & $scanner -Combined -NoLiveWatch -Offline -MinecraftDirectory $game -DownloadsDirectory $out -NoDecompile -NoBamPrompt -NoPrefetchPrompt -FileHistoryCsv $csv | Out-Null
    Test-Caught (Get-Content -LiteralPath (Get-FixtureReportLog $out) -Raw) 'Deleted run evidence|augustus\.jar|Deleted known client name'
}
Add-Case 'client-name' 'behavior-name' $true { Test-Caught (Get-InspectReport $renamed) 'Suspected cheat: TriggerBot' }
Add-Case 'client-name' 'catalog-name' $true { Test-Caught (Get-InspectReport $known[0].Jar) 'Meteor' }
Add-Case 'run-proof' 'proof-strength' $true {
    $report = Get-InspectReport $renamed
    $report -match 'Proof:' -or $report -match 'Found on disk'
}

$hud = New-Jar 'hud.jar' @('OrdinaryHud') 'sodium' ''
Add-Case 'controls' 'ordinary-hud' $false { -not (Test-Caught (Get-InspectReport $hud) 'TriggerBot|KillAura|Gameplay mixin|Combat mixin|Combat or movement mixin cancel') }
Add-Case 'controls' 'performance-id' $false { -not (Test-Caught (Get-InspectReport $hud) 'Performance mod ID with combat automation evidence') }
$replay = New-Jar 'replay-viewer.jar' @('ReplayViewFixture') 'replaymod' ''
Add-Case 'controls' 'replay-camera' $false { -not (Test-Caught (Get-InspectReport $replay) 'TriggerBot|KillAura|Freecam|Combat mixin|Combat or movement mixin cancel') }

$results = foreach ($case in $cases) {
    $passed = $false
    $errorText = $null
    try { $passed = [bool](& $case.Check) } catch { $errorText = $_.Exception.Message }
    [pscustomobject]@{
        Category = $case.Category
        Name = $case.Name
        Positive = $case.Positive
        Passed = $passed
        Error = $errorText
    }
}

$categories = @($results | Group-Object Category | ForEach-Object {
    $positives = @($_.Group | Where-Object Positive)
    $controls = @($_.Group | Where-Object { -not $_.Positive })
    $hit = @($positives | Where-Object Passed).Count
    $clean = @($controls | Where-Object Passed).Count
    $score = if ($positives.Count) { [Math]::Round(100.0 * $hit / $positives.Count, 1) } else { 100 }
    [pscustomobject]@{
        Category = $_.Name
        Positives = $positives.Count
        Caught = $hit
        Score = $score
        Controls = $controls.Count
        ControlsClean = $clean
        Pass = ($score -ge 85 -and $clean -eq $controls.Count)
    }
})

$summary = [pscustomobject]@{
    Recorded = [DateTime]::UtcNow.ToString('o')
    RequirePass = [bool]$requirePass
    Categories = $categories
    Cases = $results
}
$summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $workspace 'coverage-score.json') -Encoding UTF8
if (-not (Test-Path -LiteralPath $baselinePath)) {
    $summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $baselinePath -Encoding UTF8
}

$categories | Format-Table Category, Positives, Caught, Score, ControlsClean, Pass -AutoSize | Out-String | Write-Output
Write-Output "Score file: $(Join-Path $workspace 'coverage-score.json')"
$failed = @($categories | Where-Object { -not $_.Pass })
if ($requirePass -and $failed.Count) {
    throw ("Coverage below 85% or dirty controls: " + (($failed | ForEach-Object { "$($_.Category)=$($_.Score)" }) -join ', '))
}
if ($failed.Count) {
    Write-Output ("Baseline recorded. Categories below 85% or dirty controls: " + (($failed | ForEach-Object { "$($_.Category)=$($_.Score)" }) -join ', '))
} else {
    Write-Output 'All scored categories are at least 85% with clean controls.'
}
} finally {
    if (Test-Path -LiteralPath $workspace) { Remove-Item -LiteralPath $workspace -Recurse -Force -ErrorAction SilentlyContinue }
}
