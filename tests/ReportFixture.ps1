# Each scan fixture has its own output directory. Do not pick the newest log:
# zero or multiple reports should fail, and the suffix must match the saved bytes.
function Get-FixtureReportLog([string]$Directory, [string]$ReportName = 'Rain Check') {
    $stemPattern = '^' + [regex]::Escape($ReportName) + ' - [0-9a-fA-F]{5}$'
    $logs = @(Get-ChildItem -LiteralPath $Directory -File -Filter '*.log')
    if ($logs.Count -ne 1 -or $logs[0].BaseName -notmatch $stemPattern) {
        throw "Expected one hash-suffixed '$ReportName' report in '$Directory'; found $($logs.Count) log files."
    }

    $log = $logs[0]
    $hash = (Get-FileHash -LiteralPath $log.FullName -Algorithm SHA256).Hash
    $expectedStem = "$ReportName - $($hash.Substring($hash.Length - 5))"
    if ($log.BaseName -ne $expectedStem) {
        throw "Report '$($log.Name)' does not match its full-file SHA-256 suffix."
    }

    return $log.FullName
}
