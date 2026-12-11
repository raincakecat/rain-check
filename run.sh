#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='e3f4d3f78ba048a08e348e9d8dc38c65062ee2fa'
scanner_sha256='03e54097c9835f13d1acd3b8d463472f2e765b1f9e0d71607bec95a56ac29ea5'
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
