#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='dcac4fe82cb8b73518cef50fa386864c358d5777'
scanner_sha256='148f43738bf0e617a65760cd2db83904056092015122fedc26a1e575c33ee8a6'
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
