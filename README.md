# Rain Check

Rain Check is a free Minecraft Java screenshare (SS) tool by raincakecat. Its scanner source is publicly available in this GitHub repository, and the [official Rain Check site](https://ss.raincakecat.com/) has the launch commands.

Rain Check runs on the player's computer, checks for suspicious mods, known cheat clients, and Minecraft account history, and saves an HTML report and a text log locally. On Windows, it can also check the running game for signs of injection. If Minecraft is closed or live memory cannot be read, the report flags that coverage gap. The [sample report and walkthrough](https://ss.raincakecat.com/sample-report/) show how to read a finding.

## How to run it

### Windows

1. Keep Minecraft open if you want the report to check the running game.
2. Paste this into Command Prompt.

```cmd
curl -fsSLo "%TEMP%\rain-check.cmd" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.cmd && call "%TEMP%\rain-check.cmd"
```

3. Windows can ask once for Administrator access when the scan starts. Choose **Yes** to include protected sources such as BAM and Prefetch. Choose **No** to finish with standard access. Progress stays in the original Command Prompt, and the report lists any sources the scan could not read.
4. When the scan finishes, Explorer selects the report in Downloads.

### Windows live watch

A combined or mods scan on Windows already watches running Minecraft for 25 seconds and observes synthetic input while the Minecraft window has focus. Keep Minecraft open. The watch records mapped DLLs, mods, and memory-map state that is already present. The player is often idle during those seconds, so missing clicks is expected. Paste this into Command Prompt to watch for at least 30 seconds and save a timeline CSV alongside the log and HTML.

```cmd
curl.exe -fsSLo "%TEMP%\rain-check.cmd" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.cmd && call "%TEMP%\rain-check.cmd" live
```

The watch starts with the scan. It picks up Minecraft Java processes that start or restart before native file review. The report lists the time covered and any gaps for each process it found.

### Windows live input watch

Keep Minecraft open and paste this into Command Prompt. The report records counts and times for synthetic input while the Minecraft window has focus. The sender is unverified unless a trace identifies it.

```cmd
curl.exe -fsSLo "%TEMP%\rain-check.cmd" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.cmd && call "%TEMP%\rain-check.cmd" live-input
```

### Linux or macOS

1. Install PowerShell 7. [Linux](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-linux) · [macOS](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-macos)
2. Paste the command into Terminal, then look for the report in `~/Downloads`.

```bash
( launcher=$(mktemp) && trap 'rm -f "$launcher"' EXIT && curl -fsSLo "$launcher" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.sh && bash "$launcher" )
```

### Scan options

If you have a copy of the repo, run `.\RainCheck.ps1` in PowerShell. That starts the full combined scan, including the Windows drive search, live watch, and synthetic-input observation. Append any of these options to change one part of that scan. You can also append them to the Linux or macOS command above.

| Option | What it does |
| --- | --- |
| `-Offline` | Skip internet lookups and downloaded analyzers. Findings that rely on those checks may be missing. |
| `-NoModrinth` | Skip Modrinth release lookups while keeping other online checks enabled. |
| `-NoMegabase` | Skip Megabase lookups while keeping other online checks enabled. |
| `-NoAdminPrompt` | Skip the startup Administrator prompt and scan with the current Windows permissions. |
| `-SrumCsv "D:\Review\srum.csv"` | On Windows, check an existing SRUM export for activity tied to relevant executable paths. The CSV needs `ExeInfo` or `AppId` and `EventTimestamp` or `Timestamp`. |
| `-CurseForgeReferences "D:\Review\curseforge.csv"` | Supply reviewed JAR SHA-256 and CurseForge FileId pairs. Set `RAIN_CHECK_CURSEFORGE_API_KEY` to check those releases and eligible Windows download references. |
| `-MinecraftDirectory "D:\Games\My Instance"` | Check the Minecraft instance at the path you give it. This keeps the scan on that instance. Omit it to search the usual launcher folders and, on Windows, local drives. |
| `-InspectJar "D:\Games\Mystery.jar"` | Inspect one JAR and save a diagnostic report. |
| `-TraceArchive "D:\Games\Mystery.jar"` | With `-Combined` or `-CheatScan`, show whether a file was discovered, inspected, limited, or flagged in the normal scan. |
| `-InspectNativeFile "D:\Games\mystery.dll"` | Inspect one Windows binary for native review strings, even if its extension changed. |
| `-LiveWatchSeconds 30` | Watch running Minecraft on Windows for mapped DLLs, mods, and memory-map state. Combined scans already watch for 25 seconds. Use `-NoLiveWatch` to skip that watch. |
| `-WriteTimelineCsv` | Save a separate CSV of matching events from the test window. |
| `-WriteReportManifest` | Save a separate file with both report hashes. Verify it later with `-VerifyReportManifest <path>`. |
| `-FullScan` | Search local drives on Windows. A normal combined or mods scan already uses this unless you pass `-MinecraftDirectory` for one instance. |

### Recheck one finding

From a local checkout, run this in PowerShell with the original log and finding ID.

```powershell
.\RainCheck.ps1 -RecheckReport "$HOME\Downloads\Rain Check.log" -FindingId F001
```

Add `-RecheckPath "D:\Review\suspect.jar"` to check a file at a different path. Rain Check compares its SHA-256 with the earlier finding when both hashes are available and saves a separate inspection report.

## What it does

Rain Check checks discovered JARs, including unflagged and disabled mods, against Modrinth (SHA-512) and Megabase (SHA-1). It sends file hashes. The **Mods** tab shows green verification text under matching JARs and keeps their findings visible. Expand a mod or open **Other discovered JARs** for the provider results. A match identifies a release or database entry. `-Offline` skips both services.

The Command Prompt shows a RAIN CHECK banner, a progress bar, and a SCAN COMPLETE summary with the saved report paths. The scan saves read-only log and HTML reports and prints the SHA-256 of each. Both filenames end in the last five characters of the log's hash. Open the HTML offline to filter findings and ban messages, inspect the evidence, or copy a ticket excerpt with shortened paths. The overview starts with the scan counts. Each finding row shows the file and suspected type; expand it for the evidence summary, then open **Full finding text** for the complete record. **Minecraft session** shows the runtime evidence Rain Check could link to, or place during, the observed Minecraft process lifetime. The text log also has a **Ticket excerpt** for sharing and a **Coverage** section that lists which sources the scan could read.

## How it works

The launcher looks up the latest commit on GitHub's `main` branch each time you run it. If that lookup fails, it uses a pinned fallback commit and still checks the downloaded scanner hash. It records the commit in the report. A local repo copy of `run.cmd` starts the full scan. Pass `live`, `live-input`, `inspect`, or `offline` to change that one part of the scan. Rain Check reads Minecraft files and saved records, including the Java code inside mod archives, without running the mods. On Windows it can also inspect the running game and read available execution history.

When launch history is sparse, an Administrator scan can use Windows' SRUM energy export in the same run. The report keeps only activity tied to relevant executable paths. An imported SRUM CSV works in offline mode. [Microsoft Powercfg documentation](https://learn.microsoft.com/en-us/windows-hardware/design/device-experiences/powercfg-command-line-options#option_srumutil)

During an online scan, the checker can look up Minecraft names and UUIDs or download reference files and analysis tools. Your files and reports stay on your PC unless you share them.

## What it detects

- Minecraft Java accounts and known renames, plus this user's launcher, alt-manager, log, and live-launch records that still name those accounts. Reports keep the IGN and UUID.
- Known client builds and mods with signs of combat automation or packet changes. The checker can also inspect supported embedded Java code, including classes renamed under a game package, and it reports why the observed calls or imports can be a cheat.
- Supported macros, scripts, and X-ray resource-pack patterns.
- On Windows, available evidence of loaded modules, program launches, and file changes.

A file finding shows what was on disk. A launch finding shows what the record names. To determine whether someone used a feature during a match, you need evidence from the match.

[Client coverage](CLIENT-COVERAGE.md) · [Report details, Windows history, and troubleshooting](REFERENCE.md) · [Verify a report](REFERENCE.md#verify-a-report)
