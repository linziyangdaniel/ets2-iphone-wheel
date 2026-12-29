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
$endpoint = "https://api.github.com/repos/$Repository/actions/runs/${RunId}?exclude_pull_requests=true"
$link = "https://github.com/$Repository/actions/runs/$RunId"
$headers = @{Accept='application/vnd.github+json'; 'User-Agent'='Wheel-CI-Waiter'; 'Cache-Control'='no-cache'}
$elapsed = [Diagnostics.Stopwatch]::StartNew()
$last = ''
$state = ''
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
function Get-RunBackoff([int]$Attempts) {
    # A transport outage is not a workflow failure. Retry within the caller's
    # overall timeout, capping the delay even during a long outage.
    if ($Attempts -ge 5) { return 120 }
    return 5 * [Math]::Pow(2,$Attempts)
}
function Get-RunDelay([long]$Now, $Remaining, $ResetAt, $RetryAfter, [double]$Baseline) {
    # A public, anonymous API client shares a 60-request hourly budget with its IP.
    # Leave room for other clients and spread requests across the whole reset window.
    $seconds = $Baseline
    if ($null -ne $Remaining -and $ResetAt -gt $Now) {
        $usable = [Math]::Max(1.0, [double]$Remaining - 3.0)
        $seconds = [Math]::Max($seconds, [Math]::Ceiling(($ResetAt-$Now+2)/$usable))
    }
    if ($RetryAfter) { $seconds = [Math]::Max($seconds, [double]$RetryAfter+1) }
    return $seconds
}

Write-Host $link
while ($elapsed.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
    $response = $null
    try {
        $response = Invoke-WebRequest -Uri $endpoint -Headers $headers -TimeoutSec 25 -SkipHttpErrorCheck
    } catch [System.Net.Http.HttpRequestException], [System.IO.IOException], [System.Net.WebException], [System.OperationCanceledException] {
        $retries++
        Write-RunChange 'GitHub connection interrupted. Retrying with backoff.'
    }
    $delay = 75
    if (!$response) {
        $delay = Get-RunBackoff $retries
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
            $etag = @($response.Headers['ETag'])[0]
            if ($etag) { $headers['If-None-Match'] = [string]$etag }
            else { $headers.Remove('If-None-Match') }
            $state = "$($run.name) #$($run.run_number) · $($run.status) $($run.conclusion)".TrimEnd()
            Write-RunChange $state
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
        } elseif ($code -eq 304 -and $state) {
            $retries = 0
            Write-RunChange $state
        } elseif ($code -eq 429 -or ($code -eq 403 -and ($remaining -eq 0 -or $retryAfter))) {
            Write-RunChange 'GitHub asked the client to back off.'
            $delay = 90
        } elseif ($code -ge 500 -or $code -eq 408) {
            $retries++
            Write-RunChange "Temporary GitHub HTTP $code. Retrying."
            $delay = Get-RunBackoff $retries
        } else {
            throw "GitHub HTTP $code. Check that the run exists in the public repository. $link"
        }
        $delay = Get-RunDelay $now $remaining $reset $retryAfter $delay
    }
    $left = 60*$TimeoutMinutes-$elapsed.Elapsed.TotalSeconds
    if ($left -gt 0) { Start-Sleep -Seconds ([Math]::Min([double]$delay,[double]$left)) }
}
Write-Error "Timed out waiting for $link" -ErrorAction Continue
exit 2
