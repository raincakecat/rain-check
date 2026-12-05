# Local Account Report

Windows PowerShell tool that saves a timestamped, read-only account report in Downloads and prints its path. Run it on your own Windows profile.

## Run

Download `AccountReport.ps1` from this repository and run it from PowerShell:

```powershell
Unblock-File -LiteralPath .\AccountReport.ps1
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\AccountReport.ps1
```

Minecraft Java names come from retained launch entries in the default Minecraft log folder. For Discord, place existing Discord data-package ZIPs in a folder named `discord-exports` beside the script. The report includes only the Discord ID and username from each supported export. Without an export it reports that Discord history is unavailable.

The script runs locally and sends no report data. Records can be incomplete. The report is not proof of account ownership, and Windows' read-only attribute can be removed by the file owner.
