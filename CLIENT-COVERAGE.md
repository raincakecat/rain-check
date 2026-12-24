# Minecraft Java client coverage

The checker shows what it found on the scanned PC. File and class matches establish that the matching bytes were present. A loader record, process record, or a loaded module adds separate evidence of execution. A local scan cannot establish when a particular feature was used, and a clear report only applies to the files and records the scan could inspect.

## Verified releases

| Client | What the checker matches |
| --- | --- |
| [Raven B++](https://github.com/K-ov/Raven/releases) | Release JARs 1.0.0 and 1.0.2 and three compiled classes from each. Both releases use the same Keystrokes mod ID as ordinary HUDs, so that ID alone is ignored. |
| [RavenBS Fabric](https://github.com/ByteFlipper-58/RavenBS-Fabric/releases) | Release JAR SHA-256 and sizes for 1.0.0, 1.0.1, and 1.1.0, plus the existing mod ID and class indicators. |
| [Impact](https://github.com/ImpactDevelopment/ImpactReleases/releases) | Impact 4.9.1 for 1.14.4, 1.15.2, and 1.16.5, including their selected compiled classes. The [Java and Windows 0.9.5 installers](https://github.com/ImpactDevelopment/Installer/releases/tag/0.9.5) have separate hashes and are reported as installers. The Java installer also has a selected class check. |
| [Meteor](https://meteorclient.com/faq/installation), [Wurst](https://www.wurstclient.net/updates/wurst-7-57/), [BleachHack](https://github.com/BleachDev/BleachHack/releases/tag/1.2.6), [ThunderHack Recode](https://github.com/Pan4ur/ThunderHack-Recode/releases) | Whole-file and selected-class checks for Meteor 26.3-46, Wurst 7.57 for 26.3 and 1.21.11, BleachHack 1.2.6 for 1.19.4 and 1.18.2, and ThunderHack 1.7 for 1.21. Whole-file and compiled-class fingerprints also cover BleachHack 1.2.5 for 1.17.1 and 1.18.1 and ThunderHack 1.6 for 1.20.6. The ThunderHack 1.6 release also has a selected-class match. [BleachHack 1.2.5](https://github.com/BleachDev/BleachHack/releases/tag/1.2.5) · [ThunderHack 1.6](https://github.com/Pan4ur/ThunderHack-Recode/releases/tag/1.20.6) |
| [Vector Addon](https://github.com/cally72jhb/vector-addon/releases) | Whole-file and selected-class checks for 0.3.9 and 0.4.0, plus its published mod ID and entrypoint. |
| [Combatant](https://github.com/pivosos2007/combatant-client/releases/tag/0.4.2) and [MeteorBounce](https://github.com/justadudeinbulgaria/MeteorBounce/releases/tag/v0.42.0) | Published hashes for the Combatant 0.4.2 full and Windows builds and MeteorBounce 0.42.0. Both also have code identifiers. MeteorBounce can reuse LiquidBounce's mod ID. |
| [Pure Xray 3 for 26.3](https://www.curseforge.com/minecraft/texture-packs/pure-xray/files/10025165) and [Spectator Xray 1.2.1](https://modrinth.com/resourcepack/spectator-xray/version/uLQMkfCi) | Exact resource-pack hashes. The model check also recognizes Pure Xray's thin terrain geometry after the archive has been repacked. |
| [Flow 1.1](https://github.com/kaxonomy/wonderlandlibrary/tree/229da7fa89ea0823bb069c03951c86fa2f8d24ee/jars/Flow%201.1) | Whole-file SHA-256 and a fingerprint of the Flow entry, KillAura, and AutoClicker classes from the archived build. A name or mod ID alone does not identify this build. |
| [Aristois free v546](https://gitlab.com/Aristois/Installer) | Exact SHA-256 and compiled class fingerprint for the publisher Maven JAR served for Minecraft 1.20.1, 1.21.4, and 1.21.5. The checker includes the EMC library folder. |
| [Inertia 3.1.3](https://openeye.openmods.info/mod/inertia/3.1.3), Konas, and Rise 5.100r1 | File and compiled class fingerprints for [archived builds](https://github.com/kaxonomy/wonderlandlibrary/tree/229da7fa89ea0823bb069c03951c86fa2f8d24ee/jars). The Inertia 1.12.2 file SHA-256 also matches OpenEye. Inertia 1.14.4 and 1.16.5, Konas, and Rise are archive references. Inertia and Konas have additional code or metadata indicators. |
| [Osiris for Minecraft 1.2.5](https://github.com/qe7/Osiris/releases) | Exact SHA-256 and file size for seven qe7 releases, 1.0.0 through 1.0.6. |
| Disguised Clumps sample | Exact SHA-256 and size for the inspected JAR. The embedded class fingerprint can identify the same payload in a repack. The sample contains an outgoing packet hook with conditional cancellation and a loader for embedded Java classes. This entry applies to the inspected sample. [Official Clumps reference](https://modrinth.com/mod/clumps/version/OgBE8Rz4) |
| [Malicious JAR labeled Novoware](https://www.joesandbox.com/analysis/1937598) | Exact SHA-256 from a public sandbox report. The publisher and any relationship to authentic Novoware releases are unverified. |
| Other established references | Dqrkis, Raven XD, TrollHack, CrossSine, Lambda, Aoba, Trouser Streak, Meteor Rejects, Seppuku, selected Trident cores, ClickCrystals, the Doomsday loader, and selected Prestige components have known file hashes in the catalog. Dqrkis, Raven XD, TrollHack, and CrossSine also have a fingerprint based on all compiled classes in those reference builds. See the [README](REFERENCE.md#mods-and-tools) for sources. |

**Rebuilt behavior matches** cover paired methods from Vector Addon 0.4.0 and ThunderHack 1.7. They compare normalized instruction and gameplay-call patterns, and show which methods matched.

A **selected class match** compares three specific class paths and their compiled bytes with a release. The match can survive a changed manifest, additional files, and a different archive name. Changes to the selected classes can break it. The report prints the paths and digest so a reviewer can see exactly which code matched. A **class fingerprint** compares the entire set of compiled classes. An **exact hash** compares every byte of the file. Each check applies to the artifact or code it matched, which can also be present in forks.

## The rest of the submitted list

| Group | Current coverage |
| --- | --- |
| Modern Java and anarchy | Jex, BlackOut, 3arthh4ck, Aoba, [MatHax](https://github.com/VideoGameSmash12/MatHax/blob/master/src/main/resources/fabric.mod.json), [MatHax Legacy](https://github.com/LordDoom-eng/MatHax-Client-Legacy/blob/master/src/main/resources/fabric.mod.json), and the clients in the release table have dedicated rules. [Shoreline 1.20.4](https://github.com/yourfinalmemory/Shoreline-Client/blob/main/src/main/resources/fabric.mod.json) has mod ID, entrypoint, and class indicators. RusherHack and Future Client have filename leads. Mio, Boze, Coffee, Atomic, CatLean, Axion, Cyemer, Orchard, and Abyss have no dedicated verified rule here. |
| Raven B4 | One exact public sample hash from a file labeled RavenB4.jar. Publisher provenance is unverified. Similar filenames are review leads. [Public sample report](https://tools.malwaretips.com/file-scan/5cd2b3dcec209d7377cf45887fba2cd74a2e9e5ee7a59632ce0824918e457d02) |
| Ghost clients and standalone tools | Raven B++, Raven XD, RavenBS Fabric, ClickCrystals, Dqrkis, Doomsday, and Prestige have dedicated checks. Vape V4/Lite, Drip Lite/X, Slinky, and Entropy have filename leads. Whiteout, Echo, Voil, Grim, Darkis as spelled in the list, Koid, Itami, Bape, Phantom, Gumball, Dream, Raven B+/B3, Skilled, Explicit, Lowkey, Sumo, and Juul have no dedicated verified rule here. |
| Minigame and legacy Java | LiquidBounce, FDP, and CrossSine have dedicated rules. Breeze, Myau, Ambient, both NovoLine variants, Exhibition, Astolfo, Augustus, Opal, Tenacity, Moon, Dortware, Flux, Sigma/Jello, Zeroday, Remix, RektSky, Azura, Lime, Vestige, Autumn, Fan, Pandaware, Monolith, Skid, Diabolo, Pulsive, Sight, and Hanabi have no dedicated verified rule here. |
| Forge anarchy | Impact, KAMI Blue, Lambda, SalHack, Phobos, Wurst+2, Wurst+3, GameSense, Ares, Seppuku, ForgeHax, TrollHack, and OyVey have dedicated rules. Original KAMI, the original Wurst+, Pyro, Backdoored, DotGod.cc, Sn0w, Postman, Xulu, Hyperion, Cosmos, Zori, Hephaestus, and NutGod have no dedicated verified rule here. |
| Classic Java | Nodus, Huzuni, Wolfram, Metro, WeepCraft, SkillClient, Resilience, Flare, Pandora, Kinky, Iridium, Kronos, Gemini, Brudin, Cyanit, Serenity, Jigsaw, and Virtue have no dedicated verified rule here. |

A readable Java archive can produce behavior findings for offhand swaps, aim and attack, velocity handling, packet changes, combat input, block placement, inventory actions, and overlays when the code supplies enough evidence. The Java scanner also checks supported client script handlers and resource-pack geometry. A filename lead and an unverified mod ID both need corroboration.

## Reference gaps

[Vape's installation guide](https://docs.vape.gg/intro/install) requires a sign-in. [Slinky](https://slinky.gg/download/) gates its loader download on a license key, and [Drip](https://www.drip.gg/faq) directs buyers to its account panel. The public [RusherHack API docs](https://rusherhack.org/api-javadocs/) identify plugin interfaces, which are insufficient to identify a build of the client. [Boze's public site](https://boze.dev/) describes what the mod does and how to buy it. These sources establish product details without providing trusted reference binaries for the checker.

Drip states that Lite generates distinct builds. An exact hash can identify the bytes of a reference build. Additional builds need their own references or independently verified signer or code indicators. [Drip build notes](https://www.drip.gg/)

The original [Coffee repository](https://github.com/Coffee-Client/Coffee) and the linked [Atomic source](https://wurst.wiki/nocomcrash) did not provide a readable reference build during this audit. The checker can use locally supplied SHA-256 references for these and other builds. See [the catalog CSV format](REFERENCE.md#mods-and-tools).

## Coverage by behavior

| Family | Local evidence Rain Check checks | Remaining limits |
| --- | --- | --- |
| Combat targeting, aim, reach, hitboxes, crystals, anchors, mace and spear | Archive identity, supported Java call patterns, and class-load records for linked archives | Loading an archive leaves individual modules, settings, and match actions unverified. |
| Inventory, placement, and item use | Totem swaps, chest and armor actions, quick transfers, scaffold-style placement and use cooldown changes | Ordinary inventory tools share some APIs. Findings describe the observed calls and conditions. |
| Movement, knockback, and packets | Supported velocity changes, combat movement, rotation and packet changes. NoFall checks cover a ground-flag write and ground-only packet sends. NoSlow checks cover the item-use speed multiplier and sprint restriction. | Other packet formats and slowdown hooks need separate checks. Server records show the movement or packet timing the server observed. |
| Rendering and camera | Entity outlines drawn with depth testing off, HUD outlines based on entity positions or filtered block searches, detached camera behavior, and X-ray pack or shader patterns | Review whether outlines show targets through walls. Cached block scans require a trace through the same collection field. Caches passed through other containers or indirect lookups may be missed. |
| Fishing and world automation | A client tick that reaches a fishing rod check and uses an item when the bobber signals a bite | Other signals, such as splash sounds, need their own checks. Pathfinding bots need separate evidence. |
| Mining speed | FastBreak review for cooldown resets, writes that complete breaking progress, and mining completion packets sent before local progress reaches completion | Other progress adjustments and packet flows split across helpers may be missed. Server-side breaking speed needs separate evidence. |
| Macros and external input | Supported scripts and saved profiles, recorded interpreter starts, native input indicators, and opt-in live observations | Device-only macros may leave no readable profile. A synthetic input record can have an unknown sender or destination. |
| Native clients and code loading | Supported PE indicators, catalog hashes, exact process and DLL records, and selected Sysmon process access and remote-thread records | Unrecorded activity or missing logs leave attribution gaps. A known file hash identifies a particular build. |
| Retained file and execution history | Supported NTFS, Sysmon, Prefetch, BAM, PCA, Amcache and SRUM records when readable | Retention and access limit what survives. File history and execution records have different meanings. |

Coverage varies with the Minecraft version and mod loader. [Wurst feature categories](https://wurst.wiki/categories) · [Rain Check reference](REFERENCE.md)
