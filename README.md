# Rains Alt Checker

Reports Minecraft Java names found in retained startup logs. The report is saved as a read-only log named Rains Alt Checker.log in Downloads. Repeat runs use numbered filenames. When the CMD launcher finishes, it opens Downloads in File Explorer and selects the new report.

Paste into Windows Command Prompt:

```cmd
curl -fsSLo "%TEMP%\rains-alt-checker.cmd" https://raw.githubusercontent.com/raincakecat/rains-alt-checker/main/run.cmd && call "%TEMP%\rains-alt-checker.cmd"
```

The CMD launcher checks standard Minecraft Java, Lunar Client, CurseForge, Modrinth, and Prism locations. It searches up to four ready fixed drives in parallel for `logs` folders in `.minecraft` or in game directories with `options.txt`, `saves`, or `resourcepacks`. This can pick up moved or portable instances on another drive. Unreadable folders, junctions and other reparse points, and folders named `Codex` or `Codex-Archive` are skipped during drive discovery. The progress display shows the current stage and the folder count during drive discovery. The Drive coverage section lists checked and unchecked drives. Evidence retains the source path for each reported name.

The checker sends only discovered names to Minecraft Services to check current registrations. Verified names have a Minecraft UUID and last launch seen. The date source is shown beside the launch time. An old name can be grouped under a verified current name when a supported Forge startup record ties the old name to the same UUID, or when a local rename mapping confirms it. Other names without a current profile are excluded. A failed lookup is shown separately as unverified.

Evidence gives the source file and line number for each name's latest matching launch, followed by the exact name lines. For `.log.gz` files, line numbers refer to the decompressed log. The scan reads up to the first 2,000 lines of each client log. Forge launch-argument lines are never included in the report.

To keep a known rename in the report, create `%LOCALAPPDATA%\Rains Alt Checker\renames.json` with mappings such as `{ "OldName": "CurrentName" }`. The checker shows the alias only when the old name appears in the logs, has no current profile, and the current name is verified in the same report. The rename file stays on the PC.

For a local-only run, download `AccountReport.ps1` from this repository and run it in PowerShell with `-Offline`. Use `-FullScan` to search fixed drives, or `-MinecraftDirectory "D:\Games\My Instance"` to check a specific game folder. The report reflects retained local launch records. A launch record does not establish account ownership or play activity on a particular server.
