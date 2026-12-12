#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='2b08f87cfe727306157ea5835ffb39aa36846368'
scanner_sha256='3df115c69ab7684fb85a9410e65f5b18769e8e36d713b7383fa3637595911250'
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
