#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='24997fc0c4f85cf3297b6fc2dfe5ed6a69703168'
scanner_sha256='277ee415424138a50183e009cab3a44e97903e40a8aee04b579a242975f489a0'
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
