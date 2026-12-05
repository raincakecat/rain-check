# Local Account Report

Windows PowerShell tool that saves a timestamped, read-only account report in Downloads and prints its path. Run it on your own Windows profile.

## Run

Paste this into Windows Command Prompt (`cmd.exe`):

```cmd
curl -fsSLo run.cmd https://raw.githubusercontent.com/raincakecat/local-account-report/main/run.cmd && run.cmd
```

Minecraft Java names come from retained launch entries in the default Minecraft log folder, Lunar Client profiles, and standard CurseForge Minecraft instances. For Discord, place existing Discord data-package ZIPs in a folder named `discord-exports` in Downloads or under the directory you run the command from. The report includes only the Discord ID from each supported export. Without an export it reports that Discord history is unavailable.

The script runs locally and sends no report data. Records can be incomplete. The report is not proof of account ownership, and Windows' read-only attribute can be removed by the file owner.
