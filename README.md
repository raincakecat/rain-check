# Raincake's Checker

One Windows CMD scan checks Minecraft Java account evidence, mods, and related tools. It saves one read-only `Raincake's Checker.log` in Downloads, prints its SHA-256 fingerprint, and selects the report in File Explorer. Repeat runs use numbered filenames.

The checker prints `SHA-256 (report content)` in the console and on the last line of the log. It covers every byte before that final line, including the preceding line ending. The console also prints `SHA-256` for the entire saved file, including the footer. Compare that full-file fingerprint with `certutil -hashfile "C:\path\to\Raincake's Checker.log" SHA256`.

Reports launched through CMD show the pinned scanner commit. Direct script runs show the script's SHA-256. The mods section includes a fingerprint of the catalog, exact hashes, and standalone metadata rules used for that run.

Windows read-only protects the original against ordinary writes. A file owner can remove the read-only attribute or save a separate copy. Capture the console fingerprint during a trusted run to check for later edits. Someone who can replace the log can also replace the hash written inside it.

Paste into Windows Command Prompt:

```cmd
curl -fsSLo "%TEMP%\raincakes-checker.cmd" https://raw.githubusercontent.com/raincakecat/rains-alt-checker/main/run.cmd && call "%TEMP%\raincakes-checker.cmd"
```

Run it once for both sections. Keep Minecraft open if you want the live process checks. The earlier `run-cheats.cmd` link also starts the combined scan.

The CMD launcher checks standard Minecraft Java, Lunar Client, CurseForge, Modrinth, and Prism locations. It also follows configured Minecraft Launcher game directories, Prism's `InstanceDir`, and Modrinth's custom app directory. Both checks share one search of ready fixed and removable drives, up to six at a time. Unreadable folders, junctions and other reparse points, and folders named `Codex` or `Codex-Archive` are skipped during drive discovery. The Drive coverage section lists checked and unchecked drives.

## Minecraft accounts

The checker uses public IGN and UUID lookups to verify current Minecraft registrations. If a local record contains an old IGN and a UUID, it can recover the current IGN via Mojang's public profile API, even if the new name never appears in local logs. Conflicting UUIDs stay unmerged. A failed lookup is shown separately as unverified. Verified launcher profiles with no launch record are labeled as listed profiles.

Evidence gives the timestamp, source file, and line number for each name's latest matching launch, any supporting Modrinth profile or Forge UUID record, and the exact matching name lines. Launches for the same IGN with an identical timestamp are counted once. For `.log.gz` files, line numbers refer to the decompressed log. The scan reads up to the first 2,000 lines of each client log. Modrinth metadata is read without modifying its database, and the checker only queries the path, username, and UUID columns it uses. Forge launch-argument lines are never included in the report. Records carrying offline-style version-3 UUIDs are listed separately and do not verify ownership of a matching online IGN. A log without an identity field cannot establish whether the launcher used offline mode.

To keep a known rename in the report, create `%LOCALAPPDATA%\Raincake's Checker\renames.json` with mappings such as `{ "OldName": "CurrentName" }`. The checker shows the alias when the old name appears in the logs, has no current profile, and the current name is verified in the same report. Existing files in the former tool folders are still used when a corresponding file is absent in the new folder.

To run the downloaded script without online lookups or a decompiler download, use `AccountReport.ps1 -Combined -Offline` in PowerShell. Add `-FullScan` for drive discovery or `-MinecraftDirectory "D:\Games\My Instance"` to check a specific game folder. Account findings reflect the retained local evidence. A launch record cannot establish account ownership or play activity on a particular server.

## Mods and tools

The checker inspects JAR and ZIP files at game-folder roots and under `mods` and `versions`. It reads Fabric, Quilt, Forge, NeoForge, and legacy `mcmod.info` metadata. It lists exact hash matches, mod ID matches, and package or entrypoint indicators separately. It also checks for cataloged Fabric loader IDs in the current client logs. It never runs the files it inspects.

The mod scan follows local junctions and directory symlinks under identified `mods` directories and resolves repeat targets to avoid cycles. Mod-folder details are available with `-ShowCoverageDetails`. Version JARs skip bytecode analysis only when their size and SHA-1 match the corresponding client in [Mojang's version metadata](https://piston-meta.mojang.com/mc/game/version_manifest_v2.json). Hash mismatches are listed for review and unavailable references appear under coverage.

Built-in identifiers come from published project metadata: [Meteor Client](https://github.com/MeteorDevelopment/meteor-client/blob/master/src/main/resources/fabric.mod.json), [Wurst](https://github.com/Wurst-Imperium/Wurst7/blob/master/src/main/resources/fabric.mod.json), [LiquidBounce](https://github.com/CCBlueX/LiquidBounce/blob/main/src/main/resources/fabric.mod.json), [BleachHack](https://github.com/BleachDev/BleachHack/blob/1.19.4/src/main/resources/fabric.mod.json), [ThunderHack Recode](https://github.com/Pan4ur/ThunderHack-Recode/blob/main/src/main/resources/fabric.mod.json), [Lambda](https://github.com/lambda-client/lambda/blob/1.21.11/src/main/resources/fabric.mod.json), and [Ares](https://github.com/AresClient/ares/blob/master/ares-forge/src/main/resources/mcmod.info). Three [Lambda releases](https://github.com/lambda-client/lambda/releases) also have built-in exact hashes from their GitHub release assets.

The catalog also includes [Wurst+3](https://github.com/WurstPlus/wurst-plus-three/blob/main/src/main/resources/mcmod.info), [SalHack](https://github.com/ionar2/SalHack/blob/master/src/main/resources/mcmod.info), [Phobot](https://github.com/3arthqu4ke/phobot/blob/1.20.4/src/fabric/resources/fabric.mod.json), and [FDPClient](https://github.com/SkidderMC/FDPClient/blob/main/src/main/resources/mcmod.info). FDPClient uses an ID rule because its shared package name does not uniquely identify it.

Weapon automation checks cover [SpearCore](https://thetruetrident.com/spearcore.html) and [MaceCore](https://www.curseforge.com/minecraft/mc-mods/macecore-mini). The checker recognizes their mod IDs and packages independently of the JAR filename. It also looks for mace or spear references in classes that combine combat input with slot changes and tick or reach-attribute references. Recognized configuration files appear as separate evidence because they may remain after removal.

To add exact matches, create `%LOCALAPPDATA%\Raincake's Checker\hashes.csv` with columns `Name,SHA256,Kind`. Use a trusted reference SHA-256 and set `Kind` to `Jar` or `Standalone`. Standalone entries enable hash checks of `.exe`, `.dll`, `.msi`, `.jar`, and `.zip` files in Downloads, Desktop, and discovered game folders. Linked items and unreadable or oversized archives can limit inspection. A report with zero matches only describes the catalog and locations checked.

To add checks for renamed Windows executables and DLLs, create `%LOCALAPPDATA%\Raincake's Checker\standalone.csv` with columns `Name,Publisher,Product,Marker`. Use the exact publisher and product values from a trusted reference binary. A valid Authenticode signature with the matching signer and version fields is shown as a publisher and product match. The optional `Marker` is a distinctive ASCII string of 12 to 120 characters. A marker found in the first 8 MiB alongside matching version fields is a review finding. `-StandaloneRules` accepts another path to the CSV.

### Reviewing a mod

The default report gives each suspected file its own block with the full path, reasons, and an explanation of each flag. Last launch seen uses the latest matching mod ID in that instance's retained Fabric or Lunar loader or startup resource listings, including compressed archives. Each entry names its source and indicates whether its date came from the log, archive name, or file date. The separate Latest log field reports whether the instance listed the mod ID in the current latest.log, even if an older archive contains its last confirmed record. A listing does not identify the exact archive when multiple files declare the same ID and does not establish when a mod feature ran. ZIP containers with unusual extensions in mod folders are inspected and reported separately. The report includes loader references and scan limits by default.

Verified Fabric API dependencies are excluded from packet heuristics. The checker can identify pinned builds by SHA-256. For flagged modules with a supported Fabric API ID and version, it fetches the matching public Maven artifact and compares archive contents, including executable manifest attributes, apart from signing metadata. Copying a mod ID or modifying a class does not inherit the exception. An unavailable reference leaves the finding in review.

### Macro evidence

The scan inspects `.ahk`, `.ahk2`, and exported `.lua` scripts in Downloads, Desktop, the Documents AutoHotkey folder, and discovered Minecraft roots, macro folders, and config folders. It reports source line numbers for combinations such as repeated input, keybinds issuing multiple synthetic actions, and Logitech-style event handlers with timing or loops. It also looks for multiple input actions and delays in supported Logitech Gaming Software XML exports placed in those folders. Running automation programs are listed separately as context. These checks describe configured actions and available scripts. Compiled, proprietary, and hardware-stored profiles can be outside the scan's coverage.

### Live process evidence

Keep Minecraft open before starting Raincake's Checker. It checks recognized Java client processes for loaded DLL paths and explicit JVM startup agents. It reports agent paths without arguments or account tokens. It checks on-disk DLL signatures and SHA-256, including for modules in Windows and Java directories. Missing or invalid signatures, unreadable files, baseline mismatches, and exact standalone catalog matches are shown with their full paths. An unsigned DLL is a review finding.

Raincake's Checker reads supported [Java argument files](https://docs.oracle.com/en/java/javase/22/docs/specs/man/java.html#java-command-line-argument-files) referenced by absolute local path. It scans local JARs named by classpath, module-path, launcher JAR, and agent options. It prints relevant file paths and coverage notes. Raw command lines, argument-file contents, agent options, and account tokens stay out of the report. Relative paths and loose class directories have limited coverage. A launcher reference shows configuration evidence and can include libraries the runtime never initializes.

If Sysmon was already active and configured, the checker reads retained module-load, remote-thread, and process-access events tied to that process and its start time. Remote-thread, module-load, and process-access records appear in the report. The checker does not install or change Sysmon settings. A closed game, blocked access, or missing events limits what the scan can observe.

To compare DLL paths and SHA-256 against a trusted clean launch, run `AccountReport.ps1 -Combined -LiveBaseline "C:\path\to\clean-dlls.txt" -RecordLiveBaseline` with one verified clean Minecraft instance open, then run again with the same `-LiveBaseline` value and omit `-RecordLiveBaseline`. Older baselines containing plain paths remain readable. Record a new baseline to compare the bytes at known paths.

### Windows history

The default scan checks the last seven days of available Windows PCA, current-user BAM, and Sysmon history. Relevant entries can show executable activity after the file disappears, or a DLL load after Minecraft closes. Historical DLL loads require retained Sysmon process-start and module-load events with the same process GUID. The report includes exact SHA-256 matches when Sysmon recorded the hash and it appears in the catalog. A path or filename alone is a review lead. Sysmon can also show retained file deletions and creation or overwrite events. The scan labels the last two hours as the test window. Override the defaults with `-HistoryHours` or `-TestWindowMinutes`.

Start Raincake's Checker from a normal Command Prompt. If Windows blocks the BAM registry read, the interactive scan shows a Windows elevation prompt for a small, read-only helper. The helper reads only the original user's BAM key. The rest of the scan continues with the original permissions. Declining the prompt still produces a report, with the BAM status under Windows history. For automated or local scripted runs, use `-NoBamPrompt` to suppress the prompt. If Sysmon's log is missing, the report calls that out separately.

The mods section starts with live module, BAM, Sysmon, and bundled archive coverage. The Coverage section groups repeated warnings and shows counts for skipped archives and verified dependencies. Finding tickets still include full paths, classes, and evidence. Run `AccountReport.ps1 -Combined -ShowCoverageDetails` to include every coverage path, or use `-ShowAllSkippedArchives` for just the full list of skipped bundles.

Missing bundle coverage and unavailable official version references are reported as scan limits. Standalone code patterns such as inventory API calls and packet hooks appear under Generic review signals unless the same file has stronger evidence. Byte-identical generic findings share one evidence block with separate paths and launch records. An exact mod catalog match, specific behavior evidence, or a verified version hash mismatch remains in Findings that need review.

Selected public mod releases that triggered generic flags are verified by exact SHA-256 and file size. `-ShowCoverageDetails` names the matching publisher release. An edited JAR goes through regular inspection, even if its filename and size match. A renamed vanilla JAR can also verify against Mojang using the archive's embedded version ID. These checks establish the file's provenance. Whether a mod or its features are permitted depends on the applicable tier rules.

To include rename records from a file-history export, place a normalized CSV at `%LOCALAPPDATA%\Raincake's Checker\file-history.csv` or pass its path with `-FileHistoryCsv`. Use columns `Timestamp,Action,Path,PreviousPath`. `Timestamp` uses ISO 8601 with a UTC offset or `Z`. `Action` is `Renamed`, `Deleted`, or `Created`. For a rename, `Path` is the destination and `PreviousPath` is the original. These entries are attributed to the supplied export. The checker does not read the raw NTFS journal.

For up to 100 flagged files, the scan lists additional NTFS streams, excluding the normal Windows download marker. It compares streams up to 4 MiB against the hash catalog. An unfamiliar stream is listed for review.

Raincake's Checker looks for Prestige Client and Doomsday filenames in Downloads, Desktop, and discovered game folders. These are review hints. A recognizable filename does not establish the file's contents, and a renamed binary needs a trusted reference hash for exact identification. [Prestige publishership information](https://www.prestigeclient.vip/safety) · [Doomsday project](https://doomsdayclient.com/)

For archives without a catalog match, Raincake's Checker flags recognizable module class names across two or more families: combat, inventory, movement, and rendering. This is static triage. It does not determine what the bytecode does. Chest looting, automated armor/offhand swaps, and dropping unwanted items are useful behaviors to investigate alongside combat automation. Inventory sorting and slot changes alone are insufficient evidence because ordinary inventory mods use them too. [LiquidBounce inventory modules](https://liquidbounce.net/docs/modules/shared-settings/inventory-constraints) · [Inventory++ metadata](https://modrinth.com/mod/inventory)

Raincake's Checker also inspects Java bytecode references in eligible archives independently of filenames, class names, and mod manifests. It reports inventory interaction calls and totem and inventory references within one class. It also looks for a send API in the same class as references to attack, inventory, item-use, block/player-action, or selected-slot packets. It does not flag generic client-side optimization or a generic network call by itself. These references can be unused or unrelated to an active code path. Static scanning cannot establish that a cheat ran, or cover all unsupported or runtime-only behavior.

Packet hook indicators are reported separately from packet calls. The checker looks for class-level combinations of recognized send targets and Mixin cancellation, redirection, or argument modification references. Review the source to establish what the hook actually changes. The checker also opens bundled JAR and ZIP files in memory and reports the outer file, bundled path, and matching class or identifier. It inspects up to two nested levels, 16 bundled archives per outer file, 16 MiB per child, and 64 MiB total declared child data. Skipped archives are recorded in coverage details. Automatic source reconstruction is available for selected classes from outer archives.

Raincake's Checker prioritizes bundled archive paths declared in [Fabric manifests](https://docs.fabricmc.net/develop/loader/fabric-mod-json), including entries with unfamiliar extensions. Missing, unreadable, or skipped declared entries are visible on the parent file's ticket. It flags duplicate class or manifest paths for review and checks up to eight copies of each repeated manifest. If several installed files in the same instance declare a mod ID listed in the latest log, the report shows that count alongside the listing.

Supported Forge discovery lines in the current `latest.log` or `debug.log` can tie a mod ID to an exact scanned archive path. A discovery line shows that the loader identified the archive. A missing absolute path leaves the existing ID-level attribution in place.

The checker records the SHA-256 of flagged archives and verifies it again before copying selected classes for decompilation. A file that changed or could no longer be read keeps its original scan evidence and shows that source review was withheld.

When reconstructed source shows a recognizable condition guarding an action, the file ticket names the class and the relationship. Examples include an offhand or health check guarding an inventory action in a totem-related class, and a packet type check guarding cancellation or a replacement value. These bounded source checks supplement the bytecode indicators. Complex, obfuscated, or distributed behavior can require manual review.

When classes match, the checker uses Java 17 or later and a hash-verified [Vineflower](https://vineflower.org/usage/) release to reconstruct up to 24 selected classes in temporary storage. The default scan deletes that source after inspection and produces one report. Use `-KeepReviewZip` on `AccountReport.ps1 -Combined` to keep the reconstructed source in Downloads, or `-NoDecompile` to skip source reconstruction. The mod is never launched. Skipped bytecode, unavailable Java, and decompiler failures are reported. [CFR](https://github.com/jdc-cfr/jdc-cfr) or [`javap`](https://docs.oracle.com/en/java/javase/21/docs/specs/man/javap.html) can provide a second view for manual review.
