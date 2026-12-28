param([switch]$Test)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$cache = New-Item -ItemType Directory -Force -Path .work
$out = New-Item -ItemType Directory -Force -Path artifacts/plugin
$archive = Join-Path $cache.FullName 'scs-sdk.zip'
$sdk = Join-Path $cache.FullName 'scs-sdk'
if (!(Test-Path -LiteralPath $archive)) {
    Invoke-WebRequest 'https://download.eurotrucksimulator2.com/scs_sdk_1_17.zip' -OutFile $archive
}
if ((Get-FileHash $archive -Algorithm SHA256).Hash -ne '9BF8E893B669DDC153FA9CA71AEC465EED2EFCE933DFF4E106ECAC28CE8A35C0') {
    throw 'Unexpected SCS SDK archive. Check the download and pinned version.'
}
if (!(Test-Path "$sdk/include/scssdk.h")) { Expand-Archive $archive $sdk -Force }
$vswhere = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Microsoft Visual Studio/Installer/vswhere.exe'
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) {throw 'Install Visual Studio Build Tools with Desktop development with C++.'}
$tools = Get-ChildItem "$vs/VC/Tools/MSVC" -Directory | Sort-Object {[version]$_.Name} -Descending | Select-Object -First 1
$kits = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Windows Kits/10'
$version = (Get-ChildItem "$kits/Lib" -Directory -Filter '10.*' | Sort-Object {[version]$_.Name} -Descending | Select-Object -First 1).Name
$env:INCLUDE = "$tools/include;$kits/Include/$version/ucrt;$kits/Include/$version/shared;$kits/Include/$version/um;$sdk/include"
$env:LIB = "$tools/lib/x64;$kits/Lib/$version/ucrt/x64;$kits/Lib/$version/um/x64"
$cl = Join-Path $tools.FullName 'bin/Hostx64/x64/cl.exe'
& $cl /nologo /std:c++17 /W4 /O2 /MT /EHsc /LD native/Telemetry.cpp /Fo.work/Telemetry.obj /link /DEF:native/Telemetry.def /OUT:artifacts/plugin/WheelTelemetry.dll /IMPLIB:.work/Telemetry.lib
if ($LASTEXITCODE) {throw 'Telemetry build failed'}
Copy-Item -LiteralPath "$sdk/sdk_license.txt" -Destination "$out/SCS-SDK-LICENSE.txt" -Force
if ($Test) {
    & $cl /nologo /std:c++17 /W4 /MT /EHsc native/Test.cpp /Fo.work/Test.obj /Fe.work/PluginTest.exe
    if ($LASTEXITCODE) {throw 'Test compilation failed'}
    & ./.work/PluginTest.exe
    if ($LASTEXITCODE) {throw 'Plugin tests failed'}
}
