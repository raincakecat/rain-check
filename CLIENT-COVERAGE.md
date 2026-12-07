# Client coverage

The checker shows what it found on the scanned PC. File and class matches establish that the matching bytes were present. A loader record, process record, or a loaded module adds separate evidence of execution. A local scan cannot establish when a particular feature was used, and a clear report only applies to the files and records the scan could inspect.

## Verified releases

| Client | What the checker matches |
| --- | --- |
| [Raven B++](https://github.com/K-ov/Raven/releases) | Release JARs 1.0.0 and 1.0.2 and three compiled classes from each. Both releases use the same Keystrokes mod ID as ordinary HUDs, so that ID alone is ignored. |
| [Impact](https://github.com/ImpactDevelopment/ImpactReleases/releases) | Impact 4.9.1 for 1.14.4, 1.15.2, and 1.16.5, including their selected compiled classes. The [Java and Windows 0.9.5 installers](https://github.com/ImpactDevelopment/Installer/releases/tag/0.9.5) have separate hashes and are reported as installers. The Java installer also has a selected class check. |
| [Meteor](https://meteorclient.com/faq/installation), [Wurst](https://www.wurstclient.net/updates/wurst-7-57/), [BleachHack](https://github.com/BleachDev/BleachHack/releases/tag/1.2.6), [ThunderHack Recode](https://github.com/Pan4ur/ThunderHack-Recode/releases) | Whole-file and selected-class checks for Meteor 26.3-46, Wurst 7.57 for 26.3 and 1.21.11, BleachHack 1.2.6 for 1.19.4 and 1.18.2, and ThunderHack 1.7 for 1.21. The existing mod ID and code checks also cover related builds where the indicators are present. |
| [Vector Addon](https://github.com/cally72jhb/vector-addon/releases) | Whole-file and selected-class checks for 0.3.9 and 0.4.0, plus its published mod ID and entrypoint. |
| [Combatant](https://github.com/pivosos2007/combatant-client/releases/tag/0.4.2) and [MeteorBounce](https://github.com/justadudeinbulgaria/MeteorBounce/releases/tag/v0.42.0) | Published hashes for the Combatant 0.4.2 full and Windows builds and MeteorBounce 0.42.0. Both also have code identifiers. MeteorBounce can reuse LiquidBounce's mod ID. |
| [Horion](https://github.com/horionclient/Horion-Releases/releases), [Borion](https://github.com/Borion-Updated/Releases/releases), [Prax](https://github.com/Prax-Client/Releases/releases) | Exact Windows DLL hashes for Horion 3.2.4, 3.2.5, and 3.3.0, Borion v26.5X-beta1, v26.1X-beta4, and v26.X-release2, and Prax 1.2.6 and 1.2.7. File checks work whether or not Bedrock is open. A running Windows Bedrock process can also provide loaded DLL paths. A retained Sysmon load can provide a historical timestamp. |
| Other established references | Dqrkis, Raven XD, TrollHack, CrossSine, Lambda, Aoba, Trouser Streak, Meteor Rejects, Seppuku, selected Trident cores, ClickCrystals, the Doomsday loader, and selected Prestige components have known file hashes in the catalog. Dqrkis, Raven XD, TrollHack, and CrossSine also have a fingerprint based on all compiled classes in those reference builds. See the [README](README.md#mods-and-tools) for sources. |

A **selected class match** compares three specific class paths and their compiled bytes with a release. The match can survive a changed manifest, additional files, and a different archive name. Changes to the selected classes can break it. The report prints the paths and digest so a reviewer can see exactly which code matched. A **class fingerprint** compares the entire set of compiled classes. An **exact hash** compares every byte of the file. Each check applies to the artifact or code it matched, which can also be present in forks.

## The rest of the submitted list

| Group | Current coverage |
| --- | --- |
| Modern Java and anarchy | Jex, BlackOut, 3arthh4ck, Aoba, [MatHax](https://github.com/VideoGameSmash12/MatHax/blob/master/src/main/resources/fabric.mod.json), [MatHax Legacy](https://github.com/LordDoom-eng/MatHax-Client-Legacy/blob/master/src/main/resources/fabric.mod.json), and the clients in the release table have dedicated rules. RusherHack, Future Client, and Shoreline have filename leads. Mio, Boze, Aristois, Inertia, Coffee, Atomic, CatLean, Axion, Cyemer, Orchard, Konas, and Abyss have no dedicated verified rule here. |
| Ghost clients and standalone tools | Raven B++, Raven XD, RavenBS Fabric, ClickCrystals, Dqrkis, Doomsday, and Prestige have dedicated checks. Vape V4/Lite, Drip Lite/X, Slinky, and Entropy have filename leads. Whiteout, Echo, Voil, Grim, Darkis as spelled in the list, Koid, Itami, Bape, Phantom, Gumball, Dream, Raven B+/B3, Skilled, Explicit, Lowkey, Sumo, and Juul have no dedicated verified rule here. |
| Minigame and legacy Java | LiquidBounce, FDP, and CrossSine have dedicated rules. Rise, Breeze, Myau, Ambient, both NovoLine variants, Exhibition, Astolfo, Augustus, Opal, Tenacity, Moon, Dortware, Flux, Sigma/Jello, Zeroday, Remix, RektSky, Azura, Lime, Vestige, Autumn, Fan, Pandaware, Monolith, Skid, Diabolo, Pulsive, Sight, and Hanabi have no dedicated verified rule here. |
| Forge anarchy | Impact, KAMI Blue, Lambda, SalHack, Phobos, Wurst+2, Wurst+3, GameSense, Ares, Seppuku, ForgeHax, TrollHack, and OyVey have dedicated rules. Original KAMI, the original Wurst+, Pyro, Backdoored, DotGod.cc, Sn0w, Postman, Xulu, Hyperion, Cosmos, Zori, Hephaestus, and NutGod have no dedicated verified rule here. |
| Classic Java | Nodus, Huzuni, Wolfram, Metro, WeepCraft, SkillClient, Resilience, Flare, Pandora, Kinky, Iridium, Kronos, Gemini, Brudin, Cyanit, Serenity, Jigsaw, and Virtue have no dedicated verified rule here. |
| Bedrock and mobile | Horion, Borion, and Prax have Windows DLL file hashes. Packet Client, Zephyr, Nitr0, Ambien, Strike, Fadeaway, Badman, NG, Vector, Milly, Prysm, Solstice, and mobile Toolbox have no dedicated verified rule here. The Windows Bedrock check uses loaded DLL paths and recorded Windows events. It does not inspect memory or mobile apps. |

A readable Java archive can still produce a behavior finding, such as automated offhand swaps, aim and attack, or packet changes, when the code supplies enough evidence. A filename lead and an unverified mod ID both need corroboration.

## Reference gaps

[Vape's installation guide](https://docs.vape.gg/intro/install) requires a sign-in. [Slinky](https://slinky.gg/download/) gates its loader download on a license key, and [Drip](https://www.drip.gg/faq) directs buyers to its account panel. The public [RusherHack API docs](https://rusherhack.org/api-javadocs/) identify plugin interfaces, which are insufficient to identify a build of the client. [Boze's public site](https://boze.dev/) describes what the mod does and how to buy it. These sources establish product details without providing trusted reference binaries for the checker.

The [Inertia download](https://www.inertiaclient.com/) led to an interactive download page. The original [Coffee repository](https://github.com/Coffee-Client/Coffee) and the linked [Atomic source](https://wurst.wiki/nocomcrash) did not provide a readable reference build during this audit. The checker can use locally supplied SHA-256 references for these and other builds. See [the catalog CSV format](README.md#mods-and-tools).
