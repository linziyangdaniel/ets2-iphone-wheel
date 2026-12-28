param([switch]$NoRestore, [switch]$Zip)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
if (!(Test-Path -LiteralPath artifacts/plugin/WheelTelemetry.dll)) {
    throw 'Build the telemetry plugin with ./scripts/plugin.ps1 -Test first.'
}
$opts = @()
if ($NoRestore) { $opts += '--no-restore' }
dotnet publish windows/Relay -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true -p:DebugType=None -o artifacts/receiver @opts
if ($LASTEXITCODE) {throw 'Receiver build failed'}
$binary=(Resolve-Path 'artifacts/receiver/WheelRelay.exe').Path
$work=New-Item -ItemType Directory -Force -Path .work
$proc=Start-Process -FilePath $binary -ArgumentList '--check' -WindowStyle Hidden -WorkingDirectory $work.FullName -PassThru
if (!$proc.WaitForExit(45000)) {throw 'Receiver self-test timed out'}
if ($proc.ExitCode -ne 0) {throw (Get-Content .work/Wheel-check.txt -Raw)}
if ((Get-Content .work/Wheel-check.txt -First 1) -ne 'UI OK') {throw 'UI failed to render'}
Write-Output 'PASS packaged WPF startup and offline rendering'
Copy-Item -LiteralPath docs/Windows.md -Destination artifacts/Windows.md -Force
$notices=New-Item -ItemType Directory -Force -Path artifacts/licenses
Copy-Item -LiteralPath docs/QRCoder-LICENSE.txt -Destination $notices -Force
$assets=Get-Content -Raw windows/Relay/obj/project.assets.json | ConvertFrom-Json -AsHashtable
function Copy-RuntimeNotice([string]$PackageName,[string]$Name,[string]$Dest) {
    $dep=$assets.project.frameworks.Values.downloadDependencies | Where-Object { $_.name -eq $PackageName } | Select-Object -First 1
    if (!$dep) { throw "Missing runtime pack $PackageName" }
    $version=$dep.version.TrimStart('[').Split(',')[0]
    foreach ($folder in $assets.packageFolders.Keys) {
        $file=Join-Path $folder "$($PackageName.ToLowerInvariant())/$version/$Name"
        if (Test-Path -LiteralPath $file) {
            Copy-Item -LiteralPath $file -Destination (Join-Path $notices.FullName $Dest) -Force
            return
        }
    }
    throw "Missing runtime notice $Name for $PackageName"
}
Copy-RuntimeNotice 'Microsoft.NETCore.App.Runtime.win-x64' 'LICENSE.TXT' 'Dotnet-LICENSE.txt'
Copy-RuntimeNotice 'Microsoft.NETCore.App.Runtime.win-x64' 'THIRD-PARTY-NOTICES.TXT' 'Dotnet-THIRD-PARTY-NOTICES.txt'
Copy-RuntimeNotice 'Microsoft.WindowsDesktop.App.Runtime.win-x64' 'LICENSE' 'Desktop-LICENSE.txt'
$package=@('artifacts/receiver','artifacts/plugin','artifacts/licenses','artifacts/Windows.md')
$hashes=Get-FileHash -Algorithm SHA256 -LiteralPath $binary,'artifacts/plugin/WheelTelemetry.dll'
$hashes | ForEach-Object { "$($_.Hash)  $(($_.Path -split '[\\/]artifacts[\\/]')[-1].Replace('\','/'))" } | Set-Content -Path artifacts/SHA256SUMS.txt -Encoding ascii
if ($Zip) {
    $package+='artifacts/SHA256SUMS.txt'
    Compress-Archive -LiteralPath $package -DestinationPath artifacts/Wheel-Windows-x64.zip -Force
}
