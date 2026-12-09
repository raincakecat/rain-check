# Raincake's Checker

Raincake's Checker scans your PC for Minecraft Java accounts, suspicious mods, cheat clients, and injectors.

## How to run it

### Windows

1. Keep Minecraft open if you want the report to check the running game.
2. Paste this into Command Prompt.

```cmd
curl -fsSLo "%TEMP%\raincakes-checker.cmd" https://raw.githubusercontent.com/raincakecat/raincakes-checker/main/run.cmd && call "%TEMP%\raincakes-checker.cmd"
```

3. Explorer selects the report in Downloads when the scan finishes. Windows may ask for permission to read BAM or Prefetch. If you decline, check the report to see which sources it couldn't read.

### Linux or macOS

1. Install PowerShell 7. [Linux](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-linux) · [macOS](https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-macos)
2. Paste the command into Terminal, then look for the report in `~/Downloads`.

```bash
( launcher=$(mktemp) && trap 'rm -f "$launcher"' EXIT && curl -fsSLo "$launcher" https://raw.githubusercontent.com/raincakecat/raincakes-checker/main/run.sh && bash "$launcher" )
```

### Scan options

If you have a copy of the repo, run `.\AccountReport.ps1 -Combined` in PowerShell and append any of these options. You can also append them to the Linux or macOS command above.

| Option | What it does |
| --- | --- |
| `-Offline` | Skip internet lookups and downloaded analyzers. |
| `-MinecraftDirectory "D:\Games\My Instance"` | Check the Minecraft instance at the path you give it. |
| `-InspectJar "D:\Games\Mystery.jar"` | Inspect one JAR and save a diagnostic report. |
| `-FullScan` | Search local drives on Windows. The Windows CMD launcher already uses this option. |

## What it does

The checker saves a read-only `Raincake's Checker.log` and `Raincake's Checker.html` and prints the SHA-256 of both files. Open the HTML in a browser to expand findings and read the paths, reasons, and timestamps. It works offline. In the log, **Ticket excerpt** gives a short list you can paste into a ticket. **Coverage** shows which sources the scanner could read.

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
