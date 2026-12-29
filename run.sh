#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

fallback_commit='8997e88e4c57515af15dc4fe5971b93edf231e11'
if scanner_commit=$(curl -fsSL --max-time 30 -H 'Accept: application/vnd.github.sha' -H 'Cache-Control: no-cache' \
    'https://api.github.com/repos/raincakecat/rain-check/commits/main') &&
    [[ $scanner_commit =~ ^[0-9a-f]{40}$ ]]; then
    :
else
    scanner_commit=$fallback_commit
    printf '%s\n' "GitHub commit lookup failed. Using pinned commit $fallback_commit." >&2
fi
scratch=$(mktemp -d)
trap 'rm -f -- "$scratch/RainCheck.ps1"; rmdir -- "$scratch"' EXIT
scanner="$scratch/RainCheck.ps1"
curl -fsSL --max-time 30 -o "$scanner" "https://raw.githubusercontent.com/raincakecat/rain-check/$scanner_commit/RainCheck.ps1"
if command -v sha256sum >/dev/null 2>&1; then
    digest=$(sha256sum < "$scanner")
else
    digest=$(shasum -a 256 < "$scanner")
fi
pwsh -NoLogo -NoProfile -File "$scanner" -ScannerCommit "$scanner_commit" -ExpectedScannerSha256 "${digest%% *}" -Combined "$@"
