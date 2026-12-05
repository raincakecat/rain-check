# Rains Alt Checker

Reports Minecraft Java names found in retained startup logs. The report is saved as a read-only log named Rains Alt Checker.log in Downloads. Repeat runs use numbered filenames.

Paste into Windows Command Prompt:

```cmd
curl -fsSLo "%TEMP%\rains-alt-checker.cmd" https://raw.githubusercontent.com/raincakecat/rains-alt-checker/main/run.cmd && call "%TEMP%\rains-alt-checker.cmd"
```

The scan checks the default Minecraft Java log folder, Lunar Client profiles, and standard CurseForge instances. It sends only the discovered names to Minecraft Services to check current registrations. The report lists current names, names with no current profile, and names whose lookup could not be completed. The Evidence section gives one source file and line per name. For .gz files, the line number is in the decompressed log.

For a local-only run, download AccountReport.ps1 from this repository, then run it in PowerShell with `-Offline`. Use `-MinecraftDirectory` to point at a custom game directory. The report reflects retained logs and does not verify who owns an account or when they last played.
