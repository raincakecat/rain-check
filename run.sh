#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='832bde38b664d3cc795dfd0c6721093ff836ba07'
scanner_sha256='e26baa28ed7f14f7ced6b257c266592e3ab9a9a555ab95b21a3c0caeb9a7c8c7'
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
