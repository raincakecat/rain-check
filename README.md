# Raincake's Checker

Scans a Windows PC for local Minecraft Java account records, mods, and related tools. Paste this into Command Prompt to run both checks:

```cmd
curl -fsSLo "%TEMP%\raincakes-checker.cmd" https://raw.githubusercontent.com/raincakecat/raincakes-checker/main/run.cmd && call "%TEMP%\raincakes-checker.cmd"
```

`run.cmd` is the launcher for the combined accounts and mods scan. It uses the Windows PowerShell included with Windows. The scan saves a read-only `Raincake's Checker.log` in Downloads, prints its SHA-256, and selects the file in Explorer. Later runs get numbered filenames. Keep Minecraft open for live process checks.

The CMD launcher verifies the downloaded scanner against the published SHA-256 before it runs. The report lists drive read failures by drive. The report hash lets you compare the bytes of a shared copy with the original output. A report generated on a player's PC still depends on the files, processes, and Windows records visible there.

Both checks share one drive search. The scanner looks in the usual Minecraft Java, Lunar Client, CurseForge, Modrinth, and Prism locations. It also checks custom game directories in Minecraft Launcher, Prism's `InstanceDir`, and Modrinth's custom app directory. It searches ready fixed and removable drives, up to six at a time, and skips unreadable folders, reparse points such as junctions, and folders named `Codex` or `Codex-Archive` during discovery. Drive coverage lists which drives it checked.

## Minecraft accounts

Public IGN and UUID lookups check current Minecraft registrations. If a local record has an old IGN and a UUID, Mojang's profile API can recover the current name even if it has never appeared in the logs. The report keeps conflicting UUIDs separate, marks failed lookups as unverified, and labels verified profiles with no launch evidence as listed profiles.

Each account entry shows its latest matching launch, the log path and line number, and the exact name line. It includes supporting Modrinth profile and Forge UUID records when available. Repeated timestamps count once per IGN. The scanner reads the first 2,000 lines of each client log. For `.log.gz` files, line numbers refer to the decompressed log.

The Modrinth database opens read-only. The scanner reads the path, username, and UUID columns and omits Forge launch arguments from the report. Offline-style version-3 UUIDs appear separately. Those records cannot establish ownership of an online IGN, and a launch log needs an identity field to tell you whether it was an offline launch.

To record a known rename, create `%LOCALAPPDATA%\Raincake's Checker\renames.json` with entries such as `{ "OldName": "CurrentName" }`. The alias appears if the old name is in the logs and has no current profile, and the same scan verifies the current name. Config files from the old tool folders still work if you haven't placed a copy in the new folder.

For a local run without online lookups or a decompiler download, use `AccountReport.ps1 -Combined -Offline` in PowerShell. Add `-FullScan` to search drives or `-MinecraftDirectory "D:\Games\My Instance"` to check one game folder. A local launch record shows that name on the PC. Account ownership and activity on a particular server need separate evidence.

## Mods and tools

The scanner opens JAR and ZIP archives in game folders and their `mods` and `versions` directories without running them. For readable, unverified archives, it decodes JVM instructions even if the JAR has a made-up name or no mod metadata. It follows up to three direct calls between methods. For a single mod and its loader-declared Fabric, Quilt, or Forge/NeoForge bundles, it also reports cross-archive paths from a client tick to targeting and combat actions or totem inventory actions. If duplicate classes prevent linking a call, the report records the ambiguity. Other rules cover slot changes, aim, movement, reach, and gameplay packets. These are static code signals. Reflection and calls outside the inspected archives can require other evidence. [Fabric metadata](https://docs.fabricmc.net/develop/loader/fabric-mod-json) · [Quilt metadata](https://github.com/QuiltMC/rfcs/blob/main/specification/0002-quilt.mod.json.md) · [NeoForge Jar-in-Jar](https://docs.neoforged.net/toolchain/docs/dependencies/jarinjar/)

The bytecode scanner recognizes selected legacy MCP/SRG symbols and modern Yarn, intermediary, and Mojang symbols. When the archive declares its build version or mapping namespace, the report shows that metadata. For the supported hit-result path, it can trace the same entity through a local variable into the final attack argument. It resets that trace at control-flow boundaries. The scanner also reads Mixin annotations and can show the declared target class, method selector, injection type, and injection point beside the handler evidence. These checks do not resolve every alias, Mixin refmap, or runtime code transformation. [Fabric mappings](https://wiki.fabricmc.net/tutorial%3Amappings) · [Mixin injection types](https://github.com/SpongePowered/Mixin/blob/master/src/main/java/org/spongepowered/asm/mixin/injection/struct/InjectionInfo.java)

The report separates general packet references from method-level evidence of cancellation, callback return changes, and field writes. A possible replay finding links a method that cancels a gameplay packet and adds to a queue with a second method that drains the same queue field and calls a send API. A stronger totem finding needs an offhand and item check in the method that calls the inventory action. Totem references and inventory calls in separate methods stay in generic review. These are static signals with class and method evidence. They cannot establish which path ran or which item moved. [LiquidBounce packet buffering](https://liquidbounce.net/docs/modules/player/blink) · [Wurst AutoTotem source](https://github.com/Wurst-Imperium/Wurst7/blob/master/src/main/java/net/wurstclient/hacks/AutoTotemHack.java)

Additional Java bytecode checks look for target reads and rotation packet sends near combat or placement, changes to velocity updates, and combat key releases followed by direct game actions. The report also recognizes below-position and block-state checks paired with placement, rapid container transfers, armor logic, item-use cooldown resets, hitbox changes, and entity outlines drawn while depth testing is disabled. The listed class and method show where to review each result. Runtime conditions and whether the feature was enabled need separate evidence. [Minecraft packet mappings](https://maven.fabricmc.net/docs/yarn-1.21.11%2Bbuild.1/net/minecraft/network/packet/c2s/play/PlayerMoveC2SPacket.html) · [Fabric events](https://docs.fabricmc.net/develop/events/)

See [Client coverage](CLIENT-COVERAGE.md) for the current catalog, evidence for each type of match, and gaps in the submitted cheat-client list.

The checker also reads Fabric, Quilt, Forge, NeoForge, and legacy `mcmod.info` metadata. Reports distinguish a matching file hash from a matching mod ID, package, or entrypoint. Current client logs can show cataloged Fabric mod IDs.

The mod scan follows local junctions and directory symlinks under `mods` and visits each target once. Use `-ShowCoverageDetails` for the full list of folders. For a version JAR, the size and SHA-1 must match [Mojang's version metadata](https://piston-meta.mojang.com/mc/game/version_manifest_v2.json) to skip bytecode analysis. A mismatch goes to review. An unavailable reference goes under coverage.

The catalog uses published metadata from [Meteor Client](https://github.com/MeteorDevelopment/meteor-client/blob/master/src/main/resources/fabric.mod.json), [Wurst](https://github.com/Wurst-Imperium/Wurst7/blob/master/src/main/resources/fabric.mod.json), [LiquidBounce](https://github.com/CCBlueX/LiquidBounce/blob/main/src/main/resources/fabric.mod.json), [BleachHack](https://github.com/BleachDev/BleachHack/blob/1.19.4/src/main/resources/fabric.mod.json), [ThunderHack Recode](https://github.com/Pan4ur/ThunderHack-Recode/blob/main/src/main/resources/fabric.mod.json), [Lambda](https://github.com/lambda-client/lambda/blob/1.21.11/src/main/resources/fabric.mod.json), and [Ares](https://github.com/AresClient/ares/blob/master/ares-forge/src/main/resources/mcmod.info). It includes exact file hashes for three [Lambda releases](https://github.com/lambda-client/lambda/releases).

The catalog also includes [Wurst+3](https://github.com/WurstPlus/wurst-plus-three/blob/main/src/main/resources/mcmod.info), [SalHack](https://github.com/ionar2/SalHack/blob/master/src/main/resources/mcmod.info), [Phobot](https://github.com/3arthqu4ke/phobot/blob/1.20.4/src/fabric/resources/fabric.mod.json), and [FDPClient](https://github.com/SkidderMC/FDPClient/blob/main/src/main/resources/mcmod.info). FDPClient uses an ID rule because its shared package name does not uniquely identify it.

The catalog checks MaceCore, SpearCore, CartCore, BridgeCore, Trident TotemCore, CrystalCore, ClickCrystals, and RavenBS Fabric by their loader metadata or classes. Selected public builds of the Trident cores and ClickCrystals also have exact SHA-256 references. The scanner looks for mace and spear behavior independently of the catalog. Config files have separate entries because they can stay on disk after a mod is removed. [MaceCore](https://www.curseforge.com/minecraft/mc-mods/macecore-mini) · [Trident core releases](https://thetruetrident.com/macecore) · [ClickCrystals manifest](https://github.com/clickcrystals-development/ClickCrystals/blob/main/src/main/resources/fabric.mod.json) · [ClickCrystals releases](https://github.com/clickcrystals-development/ClickCrystals/releases) · [RavenBS Fabric manifest](https://github.com/ByteFlipper-58/RavenBS-Fabric/blob/HEAD/src/main/resources/fabric.mod.json)

Dqrkis has an exact archive hash and a separate fingerprint for the compiled classes in the December 6, 2026 publisher download. The class fingerprint still matches if someone renames the JAR, changes its manifest, or repackages the same class files. The checker compares these fingerprints in inspected archives and in loose JARs under Downloads and Desktop. New or changed code can still trigger bytecode findings for crystal targeting with automated use and attack, or anchor and glowstone interactions with a slot change. Those signals describe behavior found in code. [Dqrkis](https://dqrkis.net/) · [Minecraft item mappings](https://maven.fabricmc.net/docs/yarn-1.21.11%2Bbuild.3/net/minecraft/item/Items.html)

The Java catalog also covers Aoba, Jex, Trouser Streak, Meteor Rejects, the BlackOut Meteor add-on, 3arthh4ck, ForgeHax, KAMI Blue, GameSense, and Seppuku by published metadata or classes. Selected Aoba, Trouser Streak, Meteor Rejects, and Seppuku builds also have publisher release hashes. [Aoba](https://github.com/Cocolots/Aoba-Client) · [Trouser Streak](https://github.com/etianl/Trouser-Streak) · [Meteor Rejects](https://github.com/AntiCope/meteor-rejects) · [Seppuku](https://github.com/SeppukuDevelopment/Seppuku)

Raven XD 3.1 and 3.2, TrollHack 1.3.1, and CrossSine B47 have whole-file hashes and separate fingerprints for their compiled classes. This lets the scanner recognize these builds after a filename or manifest change. Wurst+2, OyVey, and Phobos also have source-based code indicators. The CrossSine class check keeps its shared LiquidBounce package from being reported as a second client. [Raven XD](https://github.com/Open-Raven/RavenXD/releases) · [TrollHack](https://github.com/Luna5ama/TrollHack/releases) · [CrossSine](https://github.com/shxp3/CrossSine/releases) · [Wurst+2](https://github.com/TrvsF/wurstplus-two) · [OyVey](https://github.com/mioclient/oyvey-ported) · [Phobos source archive](https://github.com/Minecraft-Client-Archive/CLEAN_Phobos_BUILDABLE-SRC)

Add trusted SHA-256 references to `%LOCALAPPDATA%\Raincake's Checker\hashes.csv`. The required columns are `Name,SHA256,Kind`. Set `Kind` to `Jar` or `Standalone`. Optional `Bytes` gives the release's exact byte size for candidate selection during the full drive walk. Optional `Source` records where the reference came from. Older CSVs still work. A zero-match report applies to the catalog and files the scanner could read.

For renamed Windows executables and DLLs, create `%LOCALAPPDATA%\Raincake's Checker\standalone.csv` with columns `Name,Publisher,Product,Marker`. Copy the publisher and product values from a trusted reference file. The checker reports a match when the Authenticode signature is valid and its signer and version fields match. An optional `Marker` is an ASCII string of 12 to 120 characters. If the checker finds it in the first 8 MiB and the version fields match, the file goes to review. Use `-StandaloneRules` to read the CSV from another path.

### Reviewing a mod

File entries show the full path, what triggered the flag, and why it matters. Last launch seen comes from the latest matching mod ID in that instance's Fabric or Lunar loader or startup resource listings, including compressed logs. The entry says whether the date came from the log, archive name, or file date. Latest log checks the current `latest.log`, even when an archived log holds the last match. If several files share one ID, the listing alone leaves the archive ambiguous. It also leaves feature use unverified. ZIP archives with unusual extensions have their own entries. The default report includes loader references and coverage limits.

Verified Fabric API dependencies skip the packet heuristics. Pinned builds use SHA-256. For a flagged module with a supported Fabric API ID and version, the checker compares it with the public Maven artifact. It compares executable manifest attributes and ignores signing metadata. A copied mod ID, a changed class, or a missing reference leaves the finding in review.

### Java scripts and resource packs

The scan reads JavaScript in the supported LiquidBounce script folders. It lists recognized gameplay calls in inline event handlers with a file and line number. A timestamped line naming the script in the instance's latest log appears separately when available. Imported and dynamically generated actions can require manual review. Scripts are inspected as text. [LiquidBounce script installation](https://liquidbounce.net/docs/script-api/installation) · [LiquidBounce events](https://liquidbounce.net/docs/script-api/creating-modules/overview)

Resource packs are checked in discovered instances, including ZIPs and unpacked folders. The scanner compares known release hashes and examines block models for empty geometry or thin frames that affect several terrain blocks while leaving sampled ore geometry visible. It shows the source models, the selection in `options.txt`, and the latest matching resource reload when present. The selection is a saved preference. A reload line applies to that log entry. Texture-only and shader-only packs can require more analysis. [Java resource pack layout](https://minecraft.wiki/w/Resource_packs) · [Pure Xray reference](https://www.curseforge.com/minecraft/texture-packs/pure-xray/files/10025165)

### Macro evidence

For each reported AutoHotkey script, **Last run seen** shows the newest matching process start from a running AutoHotkey process, Sysmon, or Windows Security event 4688. The process command line must identify the actual script path. Windows Security command-line auditing must already be enabled for that source to identify a script. BAM can give the interpreter's last activity time. That timestamp applies to the executable. Logitech exports and scripts without a matching launch record show **Unknown**. A launch time does not establish that a hotkey fired.

The CMD full scan finds `.ahk` and `.ahk2` scripts on the same drive walk it uses to find game installs. It can pick up scripts outside Downloads, Desktop, and Minecraft folders. Drive exclusions apply, and the walk takes up to 4,096 AutoHotkey paths. The scanner also looks for these scripts, exported `.lua`, and supported Logitech Gaming Software XML in Downloads, Desktop, the AutoHotkey folder in Documents, and discovered Minecraft roots, macro folders, and config folders. It gives line numbers for repeated input, keybinds that send several inputs, and Logitech-style handlers with timing or loops. Running automation programs appear separately. Compiled, proprietary, and hardware-stored profiles can be outside coverage.

### Live process evidence

With Minecraft open, the checker recognizes Java clients from the entry point, client arguments, or game window. It uses Lunar's profile paths when the game directory and profile directory differ. When a wrapper such as Prism leaves the instance directory out of the launch arguments, the checker can match a discovered `latest.log` that Windows reports as held open by that process. If it can't verify the directory, it reports the process without assigning it an instance's mod list.

The checker reads loaded DLL paths and startup agent paths from identified Java clients. It checks the DLLs on disk by signature and SHA-256, including DLLs in Windows and Java folders. The report gives full paths for missing or invalid signatures, unreadable files, baseline mismatches, and exact standalone catalog matches. Unsigned DLLs go to review.

The checker reads supported [Java argument files](https://docs.oracle.com/en/java/javase/22/docs/specs/man/java.html#java-command-line-argument-files) named by absolute local paths. It scans local JARs named in classpath, module path, launcher, and agent options. The report shows relevant paths and coverage and omits raw command lines, argument-file contents, agent options, and account tokens. Relative paths and loose class directories have limited coverage. A launcher reference can include a library that Java never initializes.

When Sysmon was already configured and running, the scan lists retained module loads, remote threads, and process access for that process and start time. It reads existing records without changing Sysmon. A closed game, blocked access, or missing events limits the evidence available.

Where Sysmon captured process access or a remote thread, the report ties it to an identified Minecraft Java process by its GUID and labels the source as a recorded hash match or a filename lead. Windows history lists separately when these sources are unavailable. [Sysmon events](https://learn.microsoft.com/en-us/windows/security/operating-system-security/sysmon/sysmon-events)

The **Live process recheck** records whether the same Minecraft PID and process start time were still visible when the scan finished. If the process exited, its PID was reused, or the lookup failed, the report marks that check incomplete. Live findings apply to their recorded observation times. The report relies on information available on the scanned PC.

Each finding shows the file's creation and modification times. **Current instance** gives the Minecraft PID and time for a loaded DLL, a JVM argument referencing the file, or a mod ID listed in `latest.log` during that process's lifetime. Mod ID entries require the live game directory to match. If multiple archives declare the same ID, the report gives the count. Running standalone executables are labeled by exact path and show their PID, start time, and observation time.

When the identified JVM already declares an absolute file destination for class-load logging, the checker reads that log automatically. An exact archive path and a timestamp in the live session can establish a load when the destination belongs to one identified JVM or its recorded PID matches. A matching installed mod ID is weaker evidence. PowerShell callers can also supply an existing log with `-JvmClassLog`. The scan reads existing logs and leaves JVM options unchanged. [JVM unified logging](https://docs.oracle.com/en/java/javase/22/docs/specs/man/java.html#enable-logging-with-the-jvm-unified-logging-framework)

With one verified clean Minecraft instance open, run `AccountReport.ps1 -Combined -LiveBaseline "C:\path\to\clean-dlls.txt" -RecordLiveBaseline` to save DLL paths and SHA-256 hashes. For the comparison run, use the same `-LiveBaseline` and omit `-RecordLiveBaseline`. Older baselines still compare paths. Record a new one to compare bytes.

### Windows history

**Windows service history** shows the current startup type and state for Windows Event Log, SysMain, Program Compatibility Assistant, and the standard Sysmon service names. Retained System event 7040 records show when a startup type changed, including changes back from disabled. The report also shows recorded clears of the System, Sysmon, and Security logs and identifies unavailable sources. These read-only checks describe how much Windows history is available. [Service startup changes](https://research.splunk.com/sources/91738e9e-d112-41c9-b91b-e5868d8993d9/) · [System log clear events](https://dfirhub.com/eventlogs/system/104) · [Security audit log clear events](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/auditing/event-1102)

**Disabled service review** gives the last recorded disable time, whether the service is still disabled, and which kinds of records may be affected. It highlights disables inside the configured test window and shows **Unknown** when the available history cannot date the current change.

The default scan looks back seven days in Windows PCA, current-user BAM, Sysmon, and retained Recycle Bin metadata. The report shows times with the local UTC offset. BAM gives the last retained activity time per matching executable path. A historical DLL load needs a Sysmon process-start event and a module-load event with the same process GUID. A recorded SHA-256 can match the catalog. A path or filename on its own is a lead to review. The report treats the last two hours as the test window. Change these defaults with `-HistoryHours` or `-TestWindowMinutes`.

**Windows Prefetch** adds retained executable launch times for matching files. The checker downloads and verifies the pinned PECmd release when it finds candidates and downloads are enabled. It uses temporary copies and reports access or parsing limits. If a record only gives an executable name, the report labels it a filename lead. [PECmd](https://github.com/EricZimmerman/PECmd)

If Windows blocks Prefetch access, the checker can prompt for permission to run a small read-only helper. That helper returns only matching Prefetch files to the scanner. The parser and the rest of the scan run in the original session. Use `-NoPrefetchPrompt` to skip this prompt in scripts. Running the checker from an administrator Command Prompt also allows direct reads where Windows permits them.

**Test-window timeline** lists up to 60 recent Minecraft and Windows evidence entries along with their sources. It keeps separate records that corroborate one another and lists a total when more entries match the window.

Start in a normal Command Prompt. If Windows blocks BAM access, the prompt elevates a helper that reads the original user's BAM key. The main scan keeps its original permissions. If you decline, the report still opens and lists the BAM status under Windows history. Use `-NoBamPrompt` to skip the prompt in scripts. The report marks a missing Sysmon log separately.

**Deleted files and Recycle Bin** lists matching paths and timestamps from retained [Sysmon deletion events](https://learn.microsoft.com/en-us/windows/security/operating-system-security/sysmon/sysmon-events), imported history, and [Recycle Bin `$I` metadata](https://github.com/danielmarschall/recyclebinunit/blob/master/FORMAT.md). The checker also shows the current user's bin state by drive and timestamps for any retained Sysmon events that removed bin entries. A complete emptying may leave no readable history. The bin folder's modification time alone only shows directory activity.

The standard report preserves paths and evidence for findings that need review. Routine signals such as a declared Mixin hook are summarized by count, with a short list of filename leads. To print the full per-file routine review, run `AccountReport.ps1 -Combined -FullScan -ShowGenericReviewDetails` in PowerShell. `-ShowCoverageDetails` also shows routine valid modules and raw process-access and module-load context when those records are available.

Coverage shows the state of the live module, BAM, Sysmon, and bundled archive checks. It groups repeated warnings and counts skipped archives and verified dependencies. File findings keep their paths, classes, and evidence. Run `AccountReport.ps1 -Combined -ShowCoverageDetails` for all coverage paths or use `-ShowAllSkippedArchives` for the list of skipped bundles.

Missing bundles and unavailable official version references go under scan limits. Generic review signals include inventory API calls and packet hooks on their own. Copies with identical bytes share one evidence block and keep separate paths and launches. Exact catalog matches, specific behavior evidence, and verified version hash mismatches go under Findings that need review.

For selected public mod releases, both SHA-256 and file size must match to skip generic flags. `-ShowCoverageDetails` names the matching release. An edited JAR goes through regular inspection even when the name and size still match. A renamed vanilla JAR can match Mojang's reference through its embedded version ID. A match identifies the release. Check your tier rules for which mods and features are allowed.

For file history, save a CSV to `%LOCALAPPDATA%\Raincake's Checker\file-history.csv` or pass it with `-FileHistoryCsv`. Use columns `Timestamp,Action,Path,PreviousPath`. Write the timestamp in ISO 8601 with a UTC offset or `Z`. Use `Renamed`, `Deleted`, or `Created` for `Action`. For a rename, put the destination in `Path` and the original in `PreviousPath`. The checker uses the supplied CSV for rename history.

For up to 100 flagged files, the scan lists additional NTFS streams, excluding the normal Windows download marker. It compares streams up to 4 MiB against the hash catalog. An unfamiliar stream is listed for review.

The full drive walk collects files matching known release sizes, distinctive client archive names, or recognizable Vape, Prestige, and Doomsday filenames. File size selects candidates for hashing. Bundled SHA-256 references cover the published Prestige launcher, injector, and loader and the Doomsday loader obtained from its publisher on December 6, 2026. The checker also verifies the published signing certificate on matching Prestige executable names. Vape and unidentified Doomsday versions can appear as filename leads. [Prestige fingerprints](https://www.prestigeclient.vip/safety) · [Vape documentation](https://docs.vape.gg/intro/what-is-vape) · [Doomsday project](https://doomsdayclient.com/)

Distinctive names for Slinky, Drip Lite, Drip X, Entropy launchers, and archives such as RusherHack or Future Client can appear under review. The filename gives reviewers a lead while stronger evidence requires a trusted fingerprint or code match. [Slinky](https://slinky.gg/) · [Drip](https://www.drip.gg/) · [Entropy](https://entropy.club/) · [RusherHack](https://rusherhack.net/) · [Future Client](https://www.futureclient.net/)

For archives without a catalog match, the scan flags recognizable class names in at least two categories among combat, inventory, movement, and rendering. Class names tell you where to look. Review chest looting, automated armor or offhand swaps, and automatic item dropping alongside combat automation. Ordinary inventory mods also sort items and change slots, so those calls alone are weak evidence. [LiquidBounce inventory modules](https://liquidbounce.net/docs/modules/shared-settings/inventory-constraints) · [Inventory++ metadata](https://modrinth.com/mod/inventory)

Bytecode checks also work when filenames, class names, or mod manifests change. They look for inventory calls, classes that reference both totems and inventory actions, and classes with a send API alongside a packet for attacks, inventory, item use, block or player actions, or slot selection. The rules require more than generic optimization or a network call. A reference can be unused. Static results cannot establish that a cheat ran, and some runtime-only or unsupported behavior is outside the scan.

Packet hook checks look for a recognized send target alongside Mixin cancellation, redirection, or argument modification in the same class. The report lists hooks separately from packet calls. Review the source to see what a hook changes.

The scanner opens bundled JARs and ZIPs in memory and reports the outer path, bundled path, and matching class or ID. It checks up to two nested levels and 16 bundles per outer file, with a limit of 16 MiB per bundle and 64 MiB of declared data in total. Coverage details list skips. The checker can reconstruct source for selected classes in outer archives.

Bundles declared in [Fabric manifests](https://docs.fabricmc.net/develop/loader/fabric-mod-json) get checked first, even with unusual extensions. The parent file's ticket shows declared bundles the scanner missed, couldn't read, or skipped. Duplicate class and manifest paths go to review. The scanner checks up to eight copies of each repeated manifest. If several files in an instance declare a mod ID from the latest log, the listing shows how many.

Supported Forge discovery lines in `latest.log` or `debug.log` can show which archive the loader identified for a mod ID. The report can match the exact archive when that line includes its absolute path. Otherwise, the listing stays at the ID level.

The checker records the SHA-256 of flagged archives and checks it again before copying classes to decompile. If the file changed or became unreadable, the report keeps the original findings and withholds source review.

If reconstructed source shows a condition guarding an action, the ticket names the class and describes the condition. It can show an offhand or health check before an inventory action in a totem-related class, or a packet type check before cancellation or replacement. Complex code, obfuscation, or behavior split across classes may need manual review.

Source review uses Java 17 or later and a hash-verified [Vineflower](https://vineflower.org/usage/) release to reconstruct up to 24 selected classes in temporary storage without running the mod. The default scan deletes that source after inspection. Use `-KeepReviewZip` on `AccountReport.ps1 -Combined` to save it in Downloads, or `-NoDecompile` to skip this step. The report lists skipped bytecode, missing Java, and decompiler failures. [CFR](https://github.com/jdc-cfr/jdc-cfr) or [`javap`](https://docs.oracle.com/en/java/javase/21/docs/specs/man/javap.html) can give you a second view.

## Verify a report

The console and the footer print `SHA-256 (report content)`, which covers every byte before the final line, including the preceding line ending. The console also prints a full-file `SHA-256` that includes the footer. Compare that hash with `certutil -hashfile "C:\path\to\Raincake's Checker.log" SHA256`.

Capture the console hash during a trusted run if you need to check for edits later. Read-only prevents ordinary writes. A file owner can remove that attribute or save a separate copy. Someone who can replace the log can replace its embedded hash too.

Reports from CMD show the pinned scanner commit. Direct script runs show the script's SHA-256. The mods section includes a hash of the detection catalog, reference hashes, and standalone metadata rules used in the scan.



## Regression checks

Run `.\tests\Test-JavaEvidence.ps1` from Windows PowerShell or PowerShell 7 with JDK 17 or later available. The test uses harmless classes and a simulated Minecraft process. It checks old and current symbols, a tracked attack argument, an ordinary logging hook, Mixin targets, duplicate mod IDs, and rejection of a class-load entry from before the current session.
