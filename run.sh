#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='83a657fbfb738cf64786cf55e349ebcb65c019a1'
scanner_sha256='0578f0164047f896ec2991b1cb189cf05504ee18f204814e8f533ef6fdcc27c4'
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
