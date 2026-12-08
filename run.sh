#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='700a4328148f5978eae8c3af3e9aedc9067a09c9'
scanner_sha256='464c92b3a2a3c7296bc78fce1678b8281e1c1257b0c22972304bd8c418fadfb0'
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
