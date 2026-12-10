#!/usr/bin/env bash
set -euo pipefail

if ! command -v pwsh >/dev/null 2>&1; then
    printf '%s\n' 'PowerShell 7 is required. Install it from https://learn.microsoft.com/powershell/scripting/install/installing-powershell' >&2
    exit 1
fi

scanner_commit='3c988dd7cfc553e817ac5473707d8df153d5a66b'
scanner_sha256='544c74cb992362d6351294b604b3f94c68a703fa6e715cd9530fbe25cd12192a'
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
