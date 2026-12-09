# Raincake's Checker

A local scanner to detect Minecraft Java Edition accounts, suspicious mods, in addition to cheat clients and injectables.

## Run on Windows

Paste this into Windows Command Prompt. Keep Minecraft open if you want the report to check the running game.

```cmd
curl -fsSLo "%TEMP%\raincakes-checker.cmd" https://raw.githubusercontent.com/raincakecat/raincakes-checker/main/run.cmd && call "%TEMP%\raincakes-checker.cmd"
```

### What this does

The command downloads `run.cmd` from this repository and runs it. The launcher downloads the scanner at a specific Git commit, checks its SHA-256, and starts it with Windows PowerShell. You can read both files before running the command. [CMD launcher](run.cmd) · [Scanner source at the pinned commit](https://github.com/raincakecat/raincakes-checker/blob/700a4328148f5978eae8c3af3e9aedc9067a09c9/AccountReport.ps1)

- **What it reads.** It searches connected local drives for Minecraft Java installs and related tools, including AutoHotkey scripts. It reads launcher profiles, game logs, and mod files. If Minecraft is open, it checks the running game. It also checks available Windows launch and file history, including BAM, Prefetch, and Recycle Bin records. It may ask for administrator permission to read BAM or Prefetch. You can decline and the report will show what was unavailable.
- **What goes online.** The checker sends Minecraft usernames or UUIDs to Minecraft's public profile services to verify them. It can download reference files and tools for reading Java classes or Prefetch records. The report and scanned files stay on your PC unless you share them.
- **What you get.** Explorer selects the read-only `Raincake's Checker.log` in Downloads when the scan finishes. The report lists Minecraft accounts, plus cheat and macro findings with paths and timestamps where available. Later scans get numbered filenames, and the console prints the report's SHA-256. A finding can show a file was present or loaded. Proving it was used during a match takes separate evidence.

[Read the report](#read-the-report) · [Client coverage](CLIENT-COVERAGE.md) · [Windows history](#windows-history) · [Verify a report](#verify-a-report)

### Scan options

`run.cmd` checks the downloaded scanner's SHA-256 before launching it with the Windows PowerShell included with Windows. From PowerShell, use `AccountReport.ps1 -Combined -Offline` to skip online lookups and the decompiler download. Add `-FullScan` to search drives or `-MinecraftDirectory "D:\Games\My Instance"` to check one game folder. Use `-InspectJar "D:\Games\Mystery.jar"` with the PowerShell script to save a separate report for one JAR. The diagnostic prints its SHA-256, matches, and read limits. Use `-ArchiveWorkers 1` for serial JAR inspection or set a worker count up to four. The default uses the number of logical processors.

Accounts and mods share one drive search. The checker looks in the usual Minecraft Java, Lunar Client, CurseForge, Modrinth, and Prism locations. It also checks custom directories in the Minecraft Launcher, Prism's `InstanceDir`, and Modrinth's app settings. It searches ready fixed and removable drives, up to six at a time. Discovery skips unreadable folders, reparse points such as junctions, and folders named `Codex` or `Codex-Archive`. The report lists checked drives and drive read failures. Discovery also checks common standalone MultiMC paths and known Feather, Badlion, and Lunar log locations. For a custom location outside discovery, specify `-MinecraftDirectory`.

## Run on Linux or macOS

Install PowerShell 7, then paste this into Terminal. [Linux installation](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-linux) · [macOS installation](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-macos)

```bash
( launcher=$(mktemp) && trap 'rm -f "$launcher"' EXIT && curl -fsSLo "$launcher" https://raw.githubusercontent.com/raincakecat/raincakes-checker/main/run.sh && bash "$launcher" )
```

The checker saves a read-only report in `~/Downloads`. It reads Minecraft account profiles, retained launch logs, mod archives, scripts, and resource packs. It checks the usual Minecraft Launcher, Lunar, CurseForge, Modrinth, and Prism locations, including known Flatpak paths. For a custom instance, append `-MinecraftDirectory "/path/to/instance"` to the Bash command. Append `-Offline` to skip online checks.

Whole-drive discovery, live process inspection, and Windows history are available on Windows. Linux and macOS scan discovered Minecraft installations or the directory you supply. [Shell launcher](run.sh)

## Read the report

**Suspicious mods in current instance** lists flagged archives tied to a running game by its loader or JVM records. If a mod ID has one enabled archive and disabled copies, the report shows the enabled archive as the only enabled match on disk. When multiple enabled archives share the ID, the section shows one **Mod ID seen | File unresolved** line for that session. Files ending in `.disabled` can still have disk findings and are marked disabled. Use **Ticket excerpt** for the shareable summary or **Findings that need review** for full paths and supporting records. The excerpt uses basenames, evidence labels, and the strongest reason each file was flagged. Identical file copies share a finding ID and keep separate launch and load records. Each entry gives the path, timestamps, and evidence behind the flag. Exact file matches, specific behavior in code, and verified version hash mismatches appear here. A file match shows what was on disk. A loader or process record can show a launch or load. Whether someone used a feature during a match needs separate evidence.

**Generic review signals** counts routine patterns such as Mixin hooks and gives a short list of filename leads. Run `AccountReport.ps1 -Combined -FullScan -ShowGenericReviewDetails` in PowerShell for per-file details. In the expanded view, byte-identical copies share one evidence block and keep their own paths and launch records.

**Coverage** shows what the scan could read. It summarizes live module, BAM, Sysmon, and bundle checks, plus skipped archives, unavailable official version references, and verified dependencies. Use `AccountReport.ps1 -Combined -ShowCoverageDetails` for paths, verified releases, and routine live module and process-event details. Use `-ShowAllSkippedArchives` for the skipped bundle list.

## Minecraft accounts

The checker looks up current public IGNs and UUIDs. Mojang's profile API can use a UUID from a local record to find the account's current name, even if the new name is absent from the logs. Failed lookups are marked unverified. Conflicting UUIDs stay separate. Verified current and former names share a UUID entry. A log that records both the UUID and the name ranks above a name-only launch. A verified launcher profile with no launch record is listed as a profile.

For each account, the report gives the latest matching launch, the log path and line number, and the original name line. It includes Modrinth profile and Forge UUID records when available. Launch timestamps count once per IGN. The scan reads the first 2,000 lines of each client log. Line numbers for `.log.gz` files refer to the decompressed log.

The checker opens the Modrinth database read-only and reads the path, username, and UUID columns. It omits Forge launch arguments from the report and lists offline-style version-3 UUIDs separately. A local launch records a name on the PC. An identity field is needed to distinguish an offline launch, and ownership of an online account or activity on a particular server needs separate evidence.

To record a known rename, put an entry such as `{ "OldName": "CurrentName" }` in `%LOCALAPPDATA%\Raincake's Checker\renames.json`. The alias appears when the old name is in the logs and has no current profile, and the scan verifies the current name. The checker can still read configuration from the old tool folders when there is no copy in the new one.

## Mods and tools

The checker opens JAR and ZIP archives in game folders and their `mods` and `versions` directories without running them. It reads Fabric, Quilt, Forge, NeoForge, and legacy `mcmod.info` metadata. The report labels file hashes, mod IDs, packages, and entrypoints separately. A readable JAR can still be checked when its name, class names, or manifest change. [Fabric metadata](https://docs.fabricmc.net/develop/loader/fabric-mod-json) · [Quilt metadata](https://github.com/QuiltMC/rfcs/blob/main/specification/0002-quilt.mod.json.md) · [NeoForge Jar-in-Jar](https://docs.neoforged.net/toolchain/docs/dependencies/jarinjar/)

### Bytecode and bundles

The scanner follows up to three direct calls. It looks for combat and inventory behavior across loader-declared Fabric, Quilt, and Forge/NeoForge bundles in the same mod. For supported hit-result code, it can follow an entity through a local variable into the attack argument. That trace stops at control-flow boundaries. The scanner recognizes selected MCP/SRG, Yarn, intermediary, and Mojang symbols and reports any declared build version or mapping namespace. Mixin evidence can include the target class, selector, injection type, and injection point. Limited alias and refmap coverage, runtime transformations, reflection, and calls outside the inspected archives can leave the behavior unresolved. [Fabric mappings](https://wiki.fabricmc.net/tutorial%3Amappings) · [Mixin injection types](https://github.com/SpongePowered/Mixin/blob/master/src/main/java/org/spongepowered/asm/mixin/injection/struct/InjectionInfo.java)

Packet findings show cancellation, redirection, changed arguments or callback returns, and direct field writes. A possible replay finding connects a method that cancels and queues a gameplay packet with another method that drains the same queue and calls a send API. The scanner distinguishes these hooks from references to packet calls for attacks, inventory, item use, block or player actions, and slot selection. A stronger totem finding requires offhand and item checks in the method that calls the inventory action. Separate totem and inventory references go under generic review. [LiquidBounce packet buffering](https://liquidbounce.net/docs/modules/player/blink) · [Wurst AutoTotem source](https://github.com/Wurst-Imperium/Wurst7/blob/master/src/main/java/net/wurstclient/hacks/AutoTotemHack.java)

Other checks cover rotation packets near attacks or placement, changes to velocity updates, combat key releases followed by direct actions, reach, hitboxes, and movement. For placement and inventory, the scanner looks for below-position and block-state checks, rapid transfers, armor logic, and item-use cooldown resets. It also checks for entity outlines drawn with depth testing disabled. Findings give the class and method. Whether the code ran or a feature was enabled needs runtime evidence. The rebuilt-client check requires two method fingerprints from one reference build and gives both method names. It compares the instruction shape, branch directions, and recognized gameplay calls without using the class name or raw constant-pool indices. [Minecraft packet mappings](https://maven.fabricmc.net/docs/yarn-1.21.11%2Bbuild.1/net/minecraft/network/packet/c2s/play/PlayerMoveC2SPacket.html) · [Fabric events](https://docs.fabricmc.net/develop/events/)

An archive with no catalog match can also go to review when its class names span at least two of combat, inventory, movement, and rendering. Chest looting, armor or offhand swaps, and item dropping deserve a closer look alongside combat evidence. Sorting and slot changes occur in ordinary inventory mods too. [LiquidBounce inventory modules](https://liquidbounce.net/docs/modules/shared-settings/inventory-constraints) · [Inventory++ metadata](https://modrinth.com/mod/inventory)

The checker opens bundles in memory and records the parent archive, bundle path, and matching class or ID. It checks up to two nested levels and 16 bundles per parent, with a limit of 16 MiB per bundle and 64 MiB of declared data in total. Bundles named in [Fabric manifests](https://docs.fabricmc.net/develop/loader/fabric-mod-json) go first, even with unusual extensions. The parent's finding and coverage list unreadable or skipped bundles. Duplicate class paths can make a call ambiguous. Duplicate manifest paths go to review and the checker reads up to eight copies of each manifest.

### Reviewing a mod

**Last launch seen** comes from the latest matching mod ID in a Fabric or Lunar loader or resource startup listing, including compressed logs. The report says where the date came from. **Latest log** checks `latest.log` even if the last match was in an archive. If several local JARs claim an ID, the report gives the count. Supported Forge discovery lines in `latest.log` or `debug.log` can identify the exact JAR when the line includes its absolute path. ZIPs with unusual extensions get their own entries.

The mod scan follows local junctions and directory symlinks under `mods` and visits each target once. `-ShowCoverageDetails` lists the folders. An official version JAR can skip bytecode analysis when its size and SHA-1 match [Mojang's version metadata](https://piston-meta.mojang.com/mc/game/version_manifest_v2.json), including when a renamed JAR provides the original version ID. Mismatches go to review and missing references go under coverage.

Verified Fabric API dependencies skip packet heuristics. The checker uses SHA-256 for pinned builds. When a flagged module has a supported Fabric API ID and version, it compares the file with the public Maven artifact, including executable manifest attributes and excluding signing metadata. Copied IDs, changed classes, and missing references stay in review. Selected public mod releases need a matching SHA-256 and size to skip generic flags. `-ShowCoverageDetails` names the release. An edited JAR goes through normal inspection even if its name and size match. Use your tier rules to decide which releases and features are allowed.

### Catalog and custom rules

See [Client coverage](CLIENT-COVERAGE.md) for catalog matches, filename leads, and gaps.

<details>
<summary>Catalog sources and release notes</summary>

Published metadata covers [Meteor Client](https://github.com/MeteorDevelopment/meteor-client/blob/master/src/main/resources/fabric.mod.json), [Wurst](https://github.com/Wurst-Imperium/Wurst7/blob/master/src/main/resources/fabric.mod.json), [LiquidBounce](https://github.com/CCBlueX/LiquidBounce/blob/main/src/main/resources/fabric.mod.json), [BleachHack](https://github.com/BleachDev/BleachHack/blob/1.19.4/src/main/resources/fabric.mod.json), [ThunderHack Recode](https://github.com/Pan4ur/ThunderHack-Recode/blob/main/src/main/resources/fabric.mod.json), [Lambda](https://github.com/lambda-client/lambda/blob/1.21.11/src/main/resources/fabric.mod.json), and [Ares](https://github.com/AresClient/ares/blob/master/ares-forge/src/main/resources/mcmod.info). Three [Lambda releases](https://github.com/lambda-client/lambda/releases) also have exact file hashes.

Other entries include [Wurst+3](https://github.com/WurstPlus/wurst-plus-three/blob/main/src/main/resources/mcmod.info), [SalHack](https://github.com/ionar2/SalHack/blob/master/src/main/resources/mcmod.info), [Phobot](https://github.com/3arthqu4ke/phobot/blob/1.20.4/src/fabric/resources/fabric.mod.json), and [FDPClient](https://github.com/SkidderMC/FDPClient/blob/main/src/main/resources/mcmod.info). FDPClient uses a mod ID rule because its package name is shared.

The catalog uses loader metadata or classes for MaceCore, SpearCore, CartCore, BridgeCore, Trident TotemCore, CrystalCore, ClickCrystals, and RavenBS Fabric. Selected Trident and ClickCrystals releases also have SHA-256 references. Mace and spear bytecode rules work independently of the catalog. Config files get separate entries because they can outlast the mod. For cataloged client IDs, the checker also looks for recognizable saved feature settings in common JSON config locations. Saved settings leave current use unverified. [MaceCore](https://www.curseforge.com/minecraft/mc-mods/macecore-mini) · [Trident core releases](https://thetruetrident.com/macecore) · [ClickCrystals manifest](https://github.com/clickcrystals-development/ClickCrystals/blob/main/src/main/resources/fabric.mod.json) · [ClickCrystals releases](https://github.com/clickcrystals-development/ClickCrystals/releases) · [RavenBS Fabric manifest](https://github.com/ByteFlipper-58/RavenBS-Fabric/blob/HEAD/src/main/resources/fabric.mod.json)

The December 6, 2026 Dqrkis publisher build has an exact archive hash and a compiled-class fingerprint. The class check works on a renamed or repackaged JAR as long as the classes match, including loose JARs in Downloads and Desktop. A changed build can still trigger the crystal attack or anchor and glowstone behavior rules. [Dqrkis](https://dqrkis.net/) · [Minecraft item mappings](https://maven.fabricmc.net/docs/yarn-1.21.11%2Bbuild.3/net/minecraft/item/Items.html)

The mod catalog also covers Aoba, Jex, Trouser Streak, Meteor Rejects, BlackOut for Meteor, 3arthh4ck, ForgeHax, KAMI Blue, GameSense, and Seppuku. Some Aoba, Trouser Streak, Meteor Rejects, and Seppuku releases have exact hashes. [Aoba](https://github.com/Cocolots/Aoba-Client) · [Trouser Streak](https://github.com/etianl/Trouser-Streak) · [Meteor Rejects](https://github.com/AntiCope/meteor-rejects) · [Seppuku](https://github.com/SeppukuDevelopment/Seppuku)

Raven XD 3.1 and 3.2, TrollHack 1.3.1, and CrossSine B47 have separate file and class fingerprints. Wurst+2, OyVey, and Phobos have source-based indicators. The CrossSine class rule prevents its shared LiquidBounce package from adding a second client finding. [Raven XD](https://github.com/Open-Raven/RavenXD/releases) · [TrollHack](https://github.com/Luna5ama/TrollHack/releases) · [CrossSine](https://github.com/shxp3/CrossSine/releases) · [Wurst+2](https://github.com/TrvsF/wurstplus-two) · [OyVey](https://github.com/mioclient/oyvey-ported) · [Phobos source archive](https://github.com/Minecraft-Client-Archive/CLEAN_Phobos_BUILDABLE-SRC)

The full drive walk uses known release sizes to pick files to hash. It also checks distinctive archive names and filenames for Vape, Prestige, and Doomsday. Bundled SHA-256 references cover the published Prestige launcher, injector, and loader, plus the Doomsday loader obtained from its publisher on December 6, 2026. An on-disk EXE or DLL must pass a Windows PE header check to appear as a filename lead. Matching Prestige executable names also get a signing certificate check. Vape and unidentified Doomsday builds can appear as filename leads. [Prestige fingerprints](https://www.prestigeclient.vip/safety) · [Vape documentation](https://docs.vape.gg/intro/what-is-vape) · [Doomsday project](https://doomsdayclient.com/)

Slinky, Drip Lite, Drip X, Entropy launchers, RusherHack, and Future Client can appear as filename leads. Identifying a specific build needs a trusted fingerprint or code match. [Slinky](https://slinky.gg/) · [Drip](https://www.drip.gg/) · [Entropy](https://entropy.club/) · [RusherHack](https://rusherhack.net/) · [Future Client](https://www.futureclient.net/)

</details>

Add trusted hashes to `%LOCALAPPDATA%\Raincake's Checker\hashes.csv`. Use `Name,SHA256,Kind` and set `Kind` to `Jar` or `Standalone`. Optional `Bytes` gives the exact size for first-pass selection. Optional `Source` records where the reference came from. Older CSVs still work. A zero-match report applies to the configured catalog and readable files.

To check renamed Windows EXEs or DLLs, use `%LOCALAPPDATA%\Raincake's Checker\standalone.csv` with `Name,Publisher,Product,Marker`. Copy the publisher and product from a trusted file. A valid Authenticode signature must match the signer and version fields for a signature match. An optional `Marker` is an ASCII string of 12 to 120 characters. A marker in the first 8 MiB with matching version fields goes to review. Use `-StandaloneRules` to supply another file.

### Java scripts and resource packs

For supported LiquidBounce JavaScript folders, the checker lists recognized gameplay calls in inline handlers with the source file and line number. A timestamped line naming the script in the instance's latest log appears separately. Imported or generated actions may need manual review. [LiquidBounce script installation](https://liquidbounce.net/docs/script-api/installation) · [LiquidBounce events](https://liquidbounce.net/docs/script-api/creating-modules/overview)

The scanner checks zipped and unpacked resource packs in discovered instances. It compares known release hashes and looks for empty or thin terrain models that leave sampled ores visible. The report shows the model paths, the saved pack selection in `options.txt`, and the latest matching resource reload when available. A reload applies to that log entry. The checker also looks for fully transparent PNG overrides on several solid terrain blocks with sampled ores still visible or left at the default. Partial transparency and legacy texture layouts have limited coverage. The shader check can flag a terrain fragment shader that explicitly discards an ID mapped to several solid blocks while leaving sampled ores outside that group. It checks the paired terrain shaders and their block map. [Iris block mapping](https://shaders.properties/current/reference/miscellaneous/block_properties/) [Java resource pack layout](https://minecraft.wiki/w/Resource_packs) · [Pure Xray reference](https://www.curseforge.com/minecraft/texture-packs/pure-xray/files/10025165)

### Macro evidence

The full drive scan collects up to 4,096 `.ahk` and `.ahk2` paths, subject to drive exclusions. It also checks Downloads, Desktop, Documents' AutoHotkey folder, and discovered Minecraft roots, macro folders, and config folders for scripts, exported `.lua` files, and supported Logitech Gaming Software and Razer Synapse XML exports. The report gives line numbers for repeated input, multi-input keybinds, and Logitech-style handlers that use timing or loops. It lists running automation tools separately. G HUB checks the local settings database for assigned or unassigned timed sequences with at least two presses. The report gives counts and saved assignment status. Compiled tools and macros stored only on a device remain outside these checks. [G HUB settings location](https://support.logi.com/hc/en-gb/articles/1500005396981-How-can-I-make-sure-my-G-HUB-Settings-are-saved)

**Last run seen** uses the newest matching AutoHotkey process start from live processes, Sysmon, or Windows Security event 4688. The command line must name the script. Windows Security requires existing command-line auditing. BAM timestamps apply to the interpreter executable. Logitech exports and scripts without matching launch records show **Unknown**. An exported macro has no recorded launch time. A script launch leaves individual hotkey presses unverified.

### Live process evidence

The checker identifies running Java clients from their entrypoint, launch arguments, or game window. It uses Lunar's profile paths when they differ from the game directory. If a wrapper such as Prism omits the instance directory, the checker can use a discovered `latest.log` that Windows reports the process has open. If it can't verify the directory, it reports the process without assigning it a mod list.

The scan checks loaded DLL paths, including DLLs in Windows and Java folders, against signatures and SHA-256. Exact catalog matches, baseline mismatches, and missing, invalid, or unavailable signatures get full paths. Unsigned DLLs go to review. The checker also reads startup agent paths and [Java argument files](https://docs.oracle.com/en/java/javase/22/docs/specs/man/java.html#java-command-line-argument-files) provided by absolute local path. It scans JARs named in classpath, module path, launcher, and agent options. The report omits raw command lines, argument-file contents, agent options, and account tokens. Relative paths and loose class directories have limited coverage. A startup reference alone leaves class initialization unverified.

**Current instance** gives the PID and time for a loaded DLL, JVM reference, or mod ID seen in `latest.log` during the process's lifetime. A mod ID needs the same game directory, and shared IDs remain ambiguous unless the loader or JVM names the archive. The summary also lists flagged files in the running instance's mods folder when their load is unverified. Standalone paths show the PID, start time, and observation time when the executable is running. At the end, the checker rechecks the Minecraft PID and start time. A process exit, reused PID, or failed lookup leaves that recheck incomplete.

When a scanned game log retains a JVM dynamic-agent warning, the report records its path and line as review evidence. A warning can come from legitimate diagnostic tools and may be absent. [OpenJDK dynamic agent warnings](https://openjdk.org/jeps/451)

The checker also reads existing Flight Recorder files declared in Minecraft launch arguments or supplied with `-JfrRecording <path>`. A verified installed JDK is required. The report gives agent initialization time and binds it to a live Minecraft session only when the recording PID and JVM start time match. It omits agent options and command lines. [Flight Recorder command](https://docs.oracle.com/en/java/javase/21/docs/specs/man/jfr.html)

When the JVM declares an absolute class-load log destination, the checker reads it automatically. An exact archive path and a timestamp during the session can establish a load if one identified JVM owns the log or its recorded PID matches. You can also read an existing log with `-JvmClassLog`. The checker also reads retained Java 8 class-load records from recognized launcher logs or a supplied log. An untimestamped record can name the archive without tying it to the current process. The checker leaves JVM options as they were. [JVM unified logging](https://docs.oracle.com/en/java/javase/22/docs/specs/man/java.html#enable-logging-with-the-jvm-unified-logging-framework)

For a DLL baseline, open one verified clean game and run `AccountReport.ps1 -Combined -LiveBaseline "C:\path\to\clean-dlls.txt" -RecordLiveBaseline`. Compare against it with the same `-LiveBaseline` and omit `-RecordLiveBaseline`. Older baselines compare paths. Record a new one to compare file hashes.

### Windows history

The history lookback is seven days for PCA, current-user BAM, Sysmon, and retained Recycle Bin records. The last two hours are the default test window. Change them with `-HistoryHours` or `-TestWindowMinutes`. The timeline shows up to 60 entries with sources and local UTC offsets, keeps corroborating records, and gives a total when more match. **Process overlap** pairs recorded Sysmon starts and exits by process GUID, or uses a verified live process observation. It reports only the shared time supported by both records. A missing endpoint leaves overlap unknown.

- BAM shows the last retained activity time for each matching executable path. If access is blocked, the checker can elevate a helper for the original user's BAM key. The main scan keeps its permissions. You can decline and read the status in the report, or skip the prompt with `-NoBamPrompt`.
- Prefetch can supply retained launch times. When downloads are enabled and there are candidates, the checker downloads and verifies the pinned parser and scans temporary copies. It can ask to elevate a read-only helper for matching files. The parser runs in the original session. `-NoPrefetchPrompt` skips the prompt. Administrator CMD can read files directly where Windows permits it. Executable names without a path appear as filename leads. The checker also looks for Doomsday archive names referenced by retained `java.exe` and `javaw.exe` Prefetch records. A path is a review lead, and the retained Java run time does not date the file reference. [PECmd](https://github.com/EricZimmerman/PECmd)
- If Sysmon had already recorded the events, the checker can report module loads, remote threads, and process access. A historical DLL load needs process-start and module-load events with the same process GUID. A recorded SHA-256 can match the catalog. Process access can identify a source by its recorded hash or yield a filename lead. Event 25 adds a review entry when the recorded process image change matches a Minecraft process start by GUID. Event 2 records creation timestamp changes for tracked files. A missing Sysmon event channel leaves historical Sysmon checks unavailable. The checker still uses the other sources it can read. [Sysmon events](https://learn.microsoft.com/en-us/windows/security/operating-system-security/sysmon/sysmon-events)
- Service history shows startup type and state for Event Log, SysMain, PCA, and standard Sysmon services. It lists retained startup changes from System event 7040 and clears of the System, Sysmon, and Security logs. **Disabled service review** shows the last recorded disable, whether it is still disabled, and which evidence may be affected. If the history has no date for the change, the report says **Unknown**. [Service startup changes](https://research.splunk.com/sources/91738e9e-d112-41c9-b91b-e5868d8993d9/) · [System log clear events](https://dfirhub.com/eventlogs/system/104) · [Security audit log clear events](https://learn.microsoft.com/previous-versions/windows/it-pro/windows-10/security/threat-protection/auditing/event-1102)
- The Recycle Bin check shows per-drive state for the current user and matching deletion or removal timestamps from retained events, imported history, and metadata. An empty bin can leave incomplete history. The folder's modified time only records directory activity. [Sysmon deletion events](https://learn.microsoft.com/en-us/windows/security/operating-system-security/sysmon/sysmon-events) · [Recycle Bin `$I` metadata](https://github.com/danielmarschall/recyclebinunit/blob/master/FORMAT.md)

The full scan samples retained NTFS change journal records when Windows permits volume access. It reports matching rename and deletion records by filename and volume. When a parent file reference matches a currently inspected mod directory, the report includes the corresponding path. Retained rename records can be paired by file ID when they fall close together. The parent path is resolved at scan time. The sample is bounded to the last 32 MiB of each journal, 64 read batches, and 100 matches per drive. Access denied means an administrator run may be needed. These records describe file changes. [Microsoft USN journal reference](https://learn.microsoft.com/en-us/windows/win32/api/winioctl/ni-winioctl-fsctl_read_usn_journal)

For imported file history, save `%LOCALAPPDATA%\Raincake's Checker\file-history.csv` or pass it with `-FileHistoryCsv`. Use `Timestamp,Action,Path,PreviousPath` and format the time as ISO 8601 with a UTC offset or `Z`. Use `Renamed`, `Deleted`, or `Created` for `Action`. For a rename, put the destination in `Path` and the original in `PreviousPath`.

The checker lists extra NTFS streams for up to 100 flagged files and skips the normal Windows download marker. It checks streams up to 4 MiB against the hash catalog and marks unfamiliar streams for review.

A mod entrypoint that reaches a method feeding decrypted bytes into Java class definition appears as a loader behavior finding. The report includes the class and call chain for review. A class-loader API reference on its own does not trigger this check.

### Source review

With Java 17 or later, the checker uses a hash-verified [Vineflower](https://vineflower.org/usage/) release to reconstruct up to 24 selected classes in outer archives without running the mod. The scanner checks the JAR's SHA-256 again before copying classes to temporary storage. If the archive changed or became unreadable, it keeps the findings and skips source review.

If the source shows a condition guarding an action, the finding names the class and describes the condition. Examples include an offhand or health check before an inventory action, or a packet type check before cancellation or replacement. Obfuscation and actions split across classes can require manual review. The report also lists skipped bytecode, missing Java, and decompiler failures.

The scan deletes the reconstructed source by default. Add `-KeepReviewZip` to `AccountReport.ps1 -Combined` to save it in Downloads or use `-NoDecompile` to skip this step. [CFR](https://github.com/jdc-cfr/jdc-cfr) and [`javap`](https://docs.oracle.com/en/java/javase/21/docs/specs/man/javap.html) can give a second view.

## Verify a report

The console prints the full-file `SHA-256`, including the footer. Compare it with `certutil -hashfile "C:\path\to\Raincake's Checker.log" SHA256`. Keep the console hash from a trusted run if you need to check the shared log later. The read-only attribute prevents ordinary writes, and the file owner can remove it or save another copy.

The console and footer also print `SHA-256 (report content)`. It covers every byte before the last line, including the preceding line ending. Anyone who can replace the report can replace its embedded hash. A CMD run shows the pinned scanner commit, and a direct PowerShell run shows the script's SHA-256. The mods section records a hash of the catalog, reference hashes, and standalone metadata rules. The end of the report shows how long each scan phase took and how many archive analyses and log reads were reused within the run.

## Regression checks

Run `.\tests\Test-SessionEvidence.ps1` for session bounds, PID reuse, report grouping, and account attribution. Run `.\tests\Test-JavaEvidence.ps1` in Windows PowerShell or PowerShell 7 with JDK 17 or later. The fixtures use harmless classes and a simulated Minecraft process. They cover old and current symbols, an attack argument trace, an ordinary logging hook, Mixin targets, duplicate mod IDs, and rejection of class-load records from before the current session.
