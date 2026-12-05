# Rains Alt Checker

Reports Minecraft Java names found in retained startup logs. The report is saved as a read-only log named Rains Alt Checker.log in Downloads. Repeat runs use numbered filenames.

Paste into Windows Command Prompt:

```cmd
curl -fsSLo "%TEMP%\rains-alt-checker.cmd" https://raw.githubusercontent.com/raincakecat/rains-alt-checker/main/run.cmd && call "%TEMP%\rains-alt-checker.cmd"
```

The CMD launcher checks standard Minecraft Java, Lunar Client, CurseForge, Modrinth, and Prism locations. It also searches ready fixed drives for `logs` folders in `.minecraft` or in game directories with `options.txt`, `saves`, or `resourcepacks`. This can pick up moved or portable instances on another drive. Unreadable folders and junctions or other reparse points are skipped. The Folders checked section lists the drives searched and the game log folders inspected.

The checker sends only discovered names to Minecraft Services to check current registrations. Evidence gives one source file and line number per name, followed by the exact matching log lines. For `.log.gz` files, line numbers refer to the decompressed log. The scan reads up to the first 2,000 lines of each client log.

For a local-only run, download `AccountReport.ps1` from this repository and run it in PowerShell with `-Offline`. Use `-FullScan` to search fixed drives, or `-MinecraftDirectory "D:\Games\My Instance"` to check a specific game folder. The report reflects retained logs and does not verify who owns an account or when they last played.
