#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='4c3d8360ce00fb9a4787f08a7e6f1f50033d853d'
scanner_sha256='72520b1160274ce560c57b070b4d77f445835e86bde0713169a59fcfe90d5ec6'
scratch=$(mktemp -d)
trap 'rm -f -- "$scratch/RainCheck.ps1"; rmdir -- "$scratch"' EXIT
scanner="$scratch/RainCheck.ps1"
curl -fsSL --max-time 30 -o "$scanner" "https://raw.githubusercontent.com/raincakecat/rain-check/$scanner_commit/RainCheck.ps1"
if command -v sha256sum >/dev/null 2>&1; then
    digest=$(sha256sum < "$scanner")
else
    digest=$(shasum -a 256 < "$scanner")
fi
if [[ ${digest%% *} != "$scanner_sha256" ]]; then
    printf '%s\n' 'Scanner download failed SHA-256 verification.' >&2
    exit 1
fi
pwsh -NoLogo -NoProfile -File "$scanner" -ScannerCommit "$scanner_commit" -Combined "$@"
