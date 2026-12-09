# Raincake’s Checker backlog

The checker runs from one command and writes a local report. These items are candidates for passive checks built into the scanner. Findings should name the source, what it recorded, and the time when the source supports one. Windows-only evidence should have a clear coverage status.

## First implementation

Common launcher path discovery, compact scan coverage counts, single-JAR diagnostics, selected saved JSON settings, and NTFS journal path leads based on currently inspected parent directories are implemented. More launcher fixtures, verified per-client config schemas, and reconstruction for historical parents remain follow-ups.

## Highest priority

1. **Test discovery across launchers.** Add fixtures for Feather, Badlion, standalone MultiMC, and Lunar’s alternate log locations. Include moved installations, old logs and archives, and linked or unreadable folders. Show which instance was discovered, whether its mod folder was inspected, and which evidence connects a finding to a launch. Keep the default report compact. [Cross-platform screensharing guide](https://github.com/Lafferrr/ScreensharingGuide)
2. **Resolve mod file history to paths.** Extend the existing NTFS journal sample to join rename pairs and reconstruct paths where the file and parent records support it. Correlate changes with the verified instance and launch window. Preserve filename-only leads when the path is unresolved. Include retained Recycle Bin metadata and report journal coverage limits. [SSTool’s artifact catalog](https://github.com/p1aegg/SSTool#tools--scripts) · [Microsoft journal retention](https://learn.microsoft.com/en-us/windows/win32/fileio/creating-modifying-and-deleting-a-change-journal)
3. **Inspect suspicious JARs consistently.** Add an optional single-JAR diagnostic that reports the hash, checks run, and skip reasons through the same engine as the automatic scan. Attribute nested evidence to the outer JAR, inner archive, and class. Surface skipped archives and changed-since-launch files with the appropriate uncertainty. [Meow Mod Analyzer](https://github.com/MeowTonynoh/MeowModAnalyzer) · [AR findings](https://github.com/p1aegg/AR)
4. **Extend custom-mod detection.** Normalize fullwidth forms in feature labels for matching while preserving the original evidence. Recognize tightly scoped constant XOR expressions and use recovered labels only when linked to a registry, entrypoint, or resolved game API. Trace same-category modules and bytecode through local helpers and declared bundles. Validate thin wrappers and class loaders against ordinary Forge and Fabric fixtures. Keep the shipped Raven B4 public hash, Java 8 class-load reader, and decrypted-class rule as baseline coverage. [Meow Mod Analyzer](https://github.com/MeowTonynoh/MeowModAnalyzer)
5. **Read mod-created configs.** Expand beyond the existing MaceCore and SpearCore checks. Use verified mod IDs and known schemas to find settings, assigned macros, and saved module states. Output only matching settings and paths. A retained config can outlast its JAR, and a saved state leaves runtime use unverified.

## Implemented scan follow-ups

- Supported loader and JVM logs can add exact local paths to the current scan. Unavailable archives keep their source line and timestamp when available. Exact path records take priority over mod-ID-only records for a running session.
- A file modification after a recorded load or pack reload appears next to the load evidence. Saved pack selection and a reload tied to a current process have separate labels.
- Distinct feature labels from one group can appear as a review finding when reachable from an entrypoint. The scanner supports fullwidth labels and one bounded constant XOR decoder shape.
- Coverage lists a compact sample of files with incomplete archive inspection. Path-specific notes appear in detailed findings. The scanner gives loader-declared bundles a higher entry limit within the existing depth and byte limits.
- Archive identity checks are shared by SHA-256 during one scan. Bytecode fingerprints are generated only for methods that meet the existing action requirements.
- Pass two combined logs to `-CompareReports` to compare finding paths, hashes, scan versions, and coverage.
- The disguised Clumps sample has separate full-file and embedded-class fingerprints. The archive scanner decodes a supported embedded class resource as data and records packet behavior separately from its identity.
- Java behavior rules distinguish possible crystal placement, crystal breaking, elytra or chest armor changes, and an explicit offhand swap combined with a totem item check.

## Regression coverage

| Fixture | Expected evidence |
| --- | --- |
| JAR outside the game folder | A supported log supplies its exact path and adds it to the scan. |
| Unavailable historical JAR | The report gives the source and time without a disk finding. |
| Disabled copy, shared mod ID, and stale load | Disk status, unresolved ID listings, and valid session evidence stay distinct. |
| Custom module labels | A reachable fullwidth label and recovered XOR label form a review finding. The same code without an entrypoint does not. |
| Declared bundle | A later declared JAR is inspected, and a missing declaration is reported against the outer JAR. |
| Modified resource pack | The report gives saved selection, a timestamped live reload, and the later modification. |
| Two saved reports | A changed path can be linked to the earlier finding by SHA-256. |

## December 8, 2026 benchmark

Two scoped offline runs of each version on the Lunar profile took about 19–20 seconds apiece. The finding paths and hashes matched. Bundled archive coverage increased from 299 inspected to 355.

In one six-drive offline comparison with source reconstruction disabled, the baseline took 276 seconds and the updated scanner took 127 seconds. The baseline ran first, so Windows filesystem caching may account for some of the difference. The 14 finding groups kept the same paths and hashes. The updated run inspected 907 bundled archives, up from 763.

## Windows history follow-ups

- PCA launch records can appear in the ticket excerpt with the path-only qualification. Matching Amcache inventory records and PCA launches retain separate timestamps and sources.
- The Amcache reader uses a bounded private hive snapshot or a file-inventory CSV. Matching requires a trusted catalog SHA-1 and size, with a 31 MiB file-size ceiling.
- A removable-volume match needs a volume serial, a unique mounted volume, and a relative path that already has a finding. The report preserves the historical path and identifies the source.
- The Windows history section also reports current-user UserAssist shell activity for tracked paths and explicit Prefetch policy when present.
- RavenBS Fabric 1.0.0, 1.0.1, and 1.1.0 now have publisher release SHA-256 and size entries.

## Additional candidates

- **Combat and movement evidence.** Extend argument tracing to identify the item and source slot for automatic swaps. Distinguish confirmed item transfers from a nearby inventory check. Use separate fixtures for manual crystal actions, a full place-and-break sequence, legitimate inventory helpers, camera adjustments, and outgoing rotation changes. Retain server-side movement, reach, and timing checks as a separate project that needs match telemetry.
- **Noncombat automation and visuals.** Add behavior fixtures for fishing, inventory refills, and tool switching before making report labels for those actions. Compare freecam and entity overlays with replay, spectator, and accessibility controls. Report the observed behavior so reviewers can apply the tournament rules.
- **Additional inventory formats.** Use AmcacheParser exports for database-backed Amcache on builds that store inventory separately. Direct database reads and ShimCache inventory correlation remain candidates. [AmcacheParser](https://github.com/EricZimmerman/AmcacheParser) · [Microsoft forensic guide](https://cdn-dynmedia-1.microsoft.com/is/content/microsoftcorp/microsoft/final/en-us/microsoft-brand/documents/IR-Guidebook-Final.pdf)
- **Read-only collection context.** Show relevant Prefetch policy and service state alongside actual retained records and read failures. A registry key’s last-write time applies to the key. Short USN retention and Recycle Bin folder activity need independent corroboration before making a tampering finding. Use removable-device history only when a concrete path or artifact can be tied to it. [Tonynoh PowerShell tools](https://github.com/MeowTonynoh/Tonynoh-PS1) · [Meow Resolver](https://github.com/MeowTonynoh/MeowResolver) · [Service inspection source](https://github.com/Lafferrr/SSTools/blob/main/LilysServices.ps1)
- **Legacy Java startup paths.** Review paths supplied by supported bootstrap classpath flags and link them to the JVM and instance where possible. The existing agent, classpath, and class-load checks are the baseline. A startup reference gives file context. [Meow Mod Analyzer](https://github.com/MeowTonynoh/MeowModAnalyzer) · [JVM Inspector](https://github.com/MeowTonynoh/Tonynoh-PS1/blob/main/JVM-Inspector.ps1)
- **Download and publisher provenance.** Expose a recognized download provider when the JAR already has a finding and its Windows zone metadata contains usable provenance. Omit full download URLs and treat absent metadata as unknown. Keep any registry or publisher match tied to the relevant file bytes. A hosting service alone carries no cheat verdict. [Meow Mod Analyzer](https://github.com/MeowTonynoh/MeowModAnalyzer)
- **Selected standalone-file inspection.** Consider bounded PE import and .NET metadata checks on a file already selected by the scanner. Pair signals with known fingerprints or another independent source. Imports also appear in routine applications. [Meow Imports Checker](https://github.com/MeowTonynoh/MeowImportsChecker)
- **More macro formats.** Prioritize fixtures for AutoIt, Corsair profiles, and structured Lua or vendor macro exports. Identify repeat input, saved timing, assignment state, and retained launches separately. Use parsed actions and independent evidence to rank findings. [MacroScanner](https://github.com/Lafferrr/MacroScanner) · [LaffersAHKScanner](https://github.com/Lafferrr/LaffersAHKScanner)
- **Report layout.** Lead with active-instance evidence, then exact matches and review leads. Hide empty groups and include a compact coverage section. Keep the console launcher and local text report as the default. [AR](https://github.com/p1aegg/AR) · [MacroScanner](https://github.com/Lafferrr/MacroScanner)

## Client research leads

- **Novoware.** Meow describes client-specific detection and journal correlation. A public sandbox report provides an exact fingerprint for a malicious JAR submitted under the Novoware name. The catalog identifies that sample by its bytes. Authentic builds remain a research lead. [Meow Novoware research](https://github.com/MeowTonynoh/MeowNovowareFucker) · [Public sample report](https://www.joesandbox.com/analysis/1937598)
- **Argon, 198Macros, and crystal clients.** The Meow client list names Argon, 198Macros, Delta, Elysian, Onyx, Lumina, and Momentum. These are candidates for targeted research. Product name mentions carry no catalog verdict. [Meow client list](https://github.com/MeowTonynoh/MeowClientFucker)
- **Krypton name collision.** Keep the legitimate Fabric networking mod as a negative control. Other files using that name need build-specific evidence. [p1ae ModAnalyzer](https://github.com/p1aegg/powershell/blob/main/ModAnalyzer.ps1) · [Krypton optimization mod](https://modrinth.com/project/krypton)
- **Osiris.** The catalog includes exact hashes for seven official releases from qe7’s Minecraft 1.2.5 project. Other projects using the name need separate evidence. [Osiris releases](https://github.com/qe7/Osiris/releases)

## Review notes

- SSTool is useful as a map of artifact parsers and tools. Several projects describe memory or DNS checks, and some advertised MacroScanner sections are marked planned. Current scope is passive inspection of game files, saved logs, and targeted local records. Broad memory or DNS collection, browser and Discord history, registry repair, and remote authentication are outside this backlog.
- Public descriptions and source excerpts were reviewed. Third-party tools and cheat samples were never run for this review. The small README-only analyzer repositories supplied too little implementation detail to use as references.
- Before shipping, test positive cases and ordinary controls, including forged metadata, repacked JARs, shared mod IDs, stock event libraries, partial journal retention, disabled mods, and missing or stale logs. Compare findings and timings on the same Lunar profile.
