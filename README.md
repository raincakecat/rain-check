# Rain Check

Rain Check scans your PC for Minecraft Java accounts, suspicious mods, cheat clients, and injections.

## How to run it

### Windows

1. Keep Minecraft open if you want the report to check the running game.
2. Paste this into Command Prompt.

```cmd
curl -fsSLo "%TEMP%\rain-check.cmd" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.cmd && call "%TEMP%\rain-check.cmd"
```

3. Explorer selects the report in Downloads when the scan finishes. Windows may ask for permission to read BAM or Prefetch. If you decline, check the report to see which sources it couldn't read.

### Windows live watch

Keep Minecraft open and paste this into Command Prompt to watch for at least 30 seconds and save a timeline CSV alongside the log and HTML.

```cmd
curl.exe -fsSLo "%TEMP%\rain-check.cmd" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.cmd && call "%TEMP%\rain-check.cmd" live
```

The watch starts alongside the scan and picks up Minecraft Java processes that start or restart before native file review. The report shows the sampled window and any coverage gaps for each observed JVM.

### Linux or macOS

1. Install PowerShell 7. [Linux](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-linux) · [macOS](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-macos)
2. Paste the command into Terminal, then look for the report in `~/Downloads`.

```bash
( launcher=$(mktemp) && trap 'rm -f "$launcher"' EXIT && curl -fsSLo "$launcher" https://raw.githubusercontent.com/raincakecat/rain-check/main/run.sh && bash "$launcher" )
```

### Scan options

If you have a copy of the repo, run `.\RainCheck.ps1 -Combined` in PowerShell and append any of these options. You can also append them to the Linux or macOS command above.

| Option | What it does |
| --- | --- |
| `-Offline` | Skip internet lookups and downloaded analyzers. | (This lowers the detection ability greatly)
| `-MinecraftDirectory "D:\Games\My Instance"` | Check the Minecraft instance at the path you give it. |
| `-InspectJar "D:\Games\Mystery.jar"` | Inspect one JAR and save a diagnostic report. |
| `-TraceArchive "D:\Games\Mystery.jar"` | With `-Combined` or `-CheatScan`, show whether a file was discovered, inspected, limited, or flagged in the normal scan. |
| `-InspectNativeFile "D:\Games\mystery.dll"` | Inspect one Windows binary for native review strings, even if its extension changed. |
| `-LiveWatchSeconds 30` | Watch running Minecraft on Windows for DLL, mod-folder, and memory-map changes before saving the report. |
| `-WriteTimelineCsv` | Save a separate CSV of matching events from the test window. |
| `-WriteReportManifest` | Save a separate file with both report hashes. Verify it later with `-VerifyReportManifest <path>`. |
| `-FullScan` | Search local drives on Windows. The Windows CMD launcher already uses this option. |

### Recheck one finding

From a local checkout, run this in PowerShell with the original log and finding ID.

```powershell
.\RainCheck.ps1 -RecheckReport "$HOME\Downloads\Rain Check.log" -FindingId F001
```

Add `-RecheckPath "D:\Review\suspect.jar"` to check a file at a different path. Rain Check compares its SHA-256 with the earlier finding when both hashes are available and saves a separate inspection report.

## What it does

The checker saves a read-only `Rain Check.log` and `Rain Check.html` and prints the SHA-256 of both files. Open the HTML to filter findings and ban messages, see the evidence behind each result, or copy a ticket excerpt with shortened paths. The **Match window** tab marks timeline records between the UTC start and end you enter. The report works offline. In the log, **Ticket excerpt** gives a short list you can paste into a ticket. **Coverage** shows which sources the scanner could read.

## How it works

The launcher downloads the scanner from a specific commit and checks its SHA-256. The scanner reads Minecraft files and saved records. It opens mod archives to inspect the Java code without running it. On Windows it can also inspect the running game process and read available execution history.

During an online scan, the checker can look up Minecraft names and UUIDs or download reference files and analysis tools. Your files and reports stay on your PC unless you share them.

## What it detects

- Minecraft Java accounts and known renames, plus launches that still appear in local records.
- Known client builds and mods with signs of combat automation or packet changes. The checker can also inspect supported embedded Java code.
- Supported macros, scripts, and X-ray resource-pack patterns.
- On Windows, available evidence of loaded modules, program launches, and file changes.

A file finding shows what was on disk. A launch finding shows what the record names. To determine whether someone used a feature during a match, you need evidence from the match.

[Client coverage](CLIENT-COVERAGE.md) · [Report details, Windows history, and troubleshooting](REFERENCE.md) · [Verify a report](REFERENCE.md#verify-a-report)
