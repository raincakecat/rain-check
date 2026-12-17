$ErrorActionPreference = 'Stop'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path (Split-Path $PSScriptRoot -Parent) 'RainCheck.ps1'), [ref]$tokens, [ref]$errors)
if ($errors) { throw ($errors | Out-String) }
$function = $ast.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-ModrinthReleaseEvidence'
}, $true)
. ([scriptblock]::Create($function.Extent.Text))
$temp = New-TemporaryFile
try {
    Set-Content -LiteralPath $temp.FullName -Value 'Modrinth test fixture'
    $hash = (Get-FileHash -LiteralPath $temp.FullName -Algorithm SHA512).Hash.ToLowerInvariant()
    $archives = @(@{ Path = $temp.FullName; Sha256 = (Get-FileHash -LiteralPath $temp.FullName).Hash })
    $script:requests = 0
    $script:mockMode = 'match'
    function Invoke-RestMethod {
        param([switch]$UseBasicParsing, $Method, $TimeoutSec, $MaximumRedirection, $Uri, $UserAgent, $ContentType, $Body)
        $script:requests++
        $payload = $Body | ConvertFrom-Json
        if ($payload.algorithm -ne 'sha512' -or $payload.hashes.Count -ne 1 -or $payload.hashes[0] -cne $hash -or
            $Uri -ne 'https://api.modrinth.com/v2/version_files') { throw 'Unexpected lookup payload' }
        if ($mockMode -eq 'failure') { throw 'Simulated request failure' }
        if ($mockMode -eq 'miss') { return [pscustomobject]@{} }
        $matchedHash = if ($mockMode -eq 'wrong') { '0' * 128 } else { $hash }
        [pscustomobject]@{ $hash = [pscustomobject]@{
            project_id = 'projectId'
            id = 'releaseId'
            version_number = '1.2.3'
            files = @([pscustomobject]@{ hashes = [pscustomobject]@{ sha512 = $matchedHash } })
        } }
    }
    $match = (Get-ModrinthReleaseEvidence $archives)[$temp.FullName]
    if ($match -notmatch '^Exact release match \(1\.2\.3\).*projectId/version/releaseId$') { throw $match }
    $script:mockMode = 'wrong'
    if ((Get-ModrinthReleaseEvidence $archives)[$temp.FullName] -notlike '*unverifiable match*') { throw 'Bad hash accepted' }
    $script:mockMode = 'miss'
    if ((Get-ModrinthReleaseEvidence $archives)[$temp.FullName] -notlike 'No published release*') { throw 'Miss mishandled' }
    $script:mockMode = 'failure'
    if ((Get-ModrinthReleaseEvidence $archives)[$temp.FullName] -notlike 'Lookup unavailable*') { throw 'Failure mishandled' }
    $Offline = $true
    if ((Get-ModrinthReleaseEvidence $archives)[$temp.FullName] -notlike 'Skipped by scan*' -or $requests -ne 4) { throw 'Offline made a request' }
    $Offline = $false
    $NoModrinth = $true
    if ((Get-ModrinthReleaseEvidence $archives)[$temp.FullName] -notlike 'Skipped by scan*' -or $requests -ne 4) { throw 'Opt-out made a request' }
    $NoModrinth = $false
    Add-Content -LiteralPath $temp.FullName 'changed'
    if ((Get-ModrinthReleaseEvidence $archives)[$temp.FullName] -notlike '*no longer matched*' -or $requests -ne 4) {
        throw 'Changed file hash was sent to Modrinth'
    }
    'Modrinth match, miss, bad response, failure, opt-out and changed-file checks passed.'
} finally {
    Remove-Item -LiteralPath $temp.FullName
}
