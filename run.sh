#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='55f855c4ced92ddfd3d4666c8a1d19949bc22f67'
scanner_sha256='42b4873ffbd26d5e13650af27ed0a00c9e4d097a91479ac0419c7ea98f0cb69c'
scratch=$(mktemp -d)
trap 'rm -f -- "$scratch/AccountReport.ps1"; rmdir -- "$scratch"' EXIT
scanner="$scratch/AccountReport.ps1"
curl -fsSL --max-time 30 -o "$scanner" "https://raw.githubusercontent.com/raincakecat/raincakes-checker/$scanner_commit/AccountReport.ps1"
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
