#requires -Version 7.0
<#
.SYNOPSIS
Wait for one public GitHub Actions run. No background task or account setup.
.EXAMPLE
pwsh -NoProfile -File ./tools/Wait-GitHubRun.ps1 -RunId 52303384761
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory,Position=0)]
    [ValidateRange(1,[long]::MaxValue)]
    [long] $RunId,
    [ValidatePattern('^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$')]
    [string] $Repository = 'linziyangdaniel/ets2-iphone-wheel',
    [ValidateRange(1,1440)]
    [int] $TimeoutMinutes = 180
)

$ErrorActionPreference = 'Stop'
$endpoint = "https://api.github.com/repos/$Repository/actions/runs/$RunId"
$link = "https://github.com/$Repository/actions/runs/$RunId"
$headers = @{Accept='application/vnd.github+json'; 'User-Agent'='Wheel-CI-Waiter'; 'Cache-Control'='no-cache'}
$elapsed = [Diagnostics.Stopwatch]::StartNew()
$last = ''
$retries = 0
function Get-HeaderSeconds($Response, [string] $Key) {
    $value = @($Response.Headers[$Key])[0]
    if ($value -match '^\d+$') { return [long]$value }
    return $null
}
function Write-RunChange([string] $Text) {
    if ($Text -ne $script:last) {
        Write-Host "[$(Get-Date -Format 'HH:mm:ss')] $Text"
        $script:last = $Text
    }
}

Write-Host $link
while ($elapsed.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
    $response = $null
    try {
        $response = Invoke-WebRequest -Uri $endpoint -Headers $headers -TimeoutSec 25 -SkipHttpErrorCheck
    } catch {
        if (++$retries -ge 6) { throw }
        Write-RunChange 'GitHub connection interrupted. Retrying with backoff.'
    }
    $delay = 65
    if (!$response) {
        $delay = [Math]::Min(120,5*[Math]::Pow(2,$retries))
    } else {
        $code = [int]$response.StatusCode
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $remaining = Get-HeaderSeconds $response 'X-RateLimit-Remaining'
        $reset = Get-HeaderSeconds $response 'X-RateLimit-Reset'
        $retryAfter = Get-HeaderSeconds $response 'Retry-After'
        if ($code -eq 200) {
            $run = $response.Content | ConvertFrom-Json
            if ($run.id -ne $RunId -or !$run.status) { throw "Unexpected response for $link" }
            $retries = 0
            Write-RunChange "$($run.name) #$($run.run_number) · $($run.status) $($run.conclusion)"
            if ($run.status -eq 'completed') {
                [pscustomobject]@{
                    repository = $Repository
                    run_id = $RunId
                    commit = $run.head_sha
                    conclusion = $run.conclusion
                    url = $link
                    elapsed_seconds = [int]$elapsed.Elapsed.TotalSeconds
                } | ConvertTo-Json -Compress
                if ($run.conclusion -eq 'success') { exit 0 }
                exit 1
            }
            if ($run.status -eq 'in_progress') { $delay = 25 }
        } elseif ($code -eq 429 -or ($code -eq 403 -and ($remaining -eq 0 -or $retryAfter))) {
            Write-RunChange 'GitHub asked the client to back off.'
            $delay = 90
        } elseif ($code -ge 500 -or $code -eq 408) {
            if (++$retries -ge 6) { throw "GitHub HTTP $code for $link" }
            Write-RunChange "Temporary GitHub HTTP $code. Retrying."
            $delay = [Math]::Min(120,5*[Math]::Pow(2,$retries))
        } else {
            throw "GitHub HTTP $code. Check that the run exists in the public repository. $link"
        }
        if ($remaining -eq 0 -and $reset -gt $now) {
            $delay = [Math]::Max([long]$delay, $reset-$now+2)
        } elseif ($null -ne $remaining -and $remaining -lt 12 -and $remaining -gt 0 -and $reset -gt $now) {
            $delay = [Math]::Max([double]$delay, [Math]::Ceiling(($reset-$now)/$remaining))
        }
        if ($retryAfter) { $delay = [Math]::Max([long]$delay, $retryAfter+1) }
    }
    $left = 60*$TimeoutMinutes-$elapsed.Elapsed.TotalSeconds
    if ($left -gt 0) { Start-Sleep -Seconds ([Math]::Min([double]$delay,[double]$left)) }
}
Write-Error "Timed out waiting for $link" -ErrorAction Continue
exit 2
