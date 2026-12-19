# Build only the Godot game assembly. The .NET editor ships its own matching
# Godot packages, so local iteration doesn't require a separate NuGet feed.
param(
    [string]$Godot = 'F:\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe',
    [string]$ProjectRoot = (Split-Path -Parent $PSScriptRoot)
)
$ErrorActionPreference = 'Stop'
$editor = (Resolve-Path -LiteralPath $Godot).Path
$feed = Join-Path (Split-Path -Parent $editor) 'GodotSharp\Tools\nupkgs'
if (-not (Test-Path -LiteralPath $feed -PathType Container)) {
    throw "Expected the Godot .NET editor with packages in $feed"
}
Push-Location -LiteralPath $ProjectRoot
try {
    $project = (Resolve-Path -LiteralPath 'ProjectWar.csproj').Path
    $config = Join-Path (Split-Path -Parent $project) '.godot\mono\ProjectWar.local.config'
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $config) | Out-Null
    $source = [System.Security.SecurityElement]::Escape($feed)
    $xml = '<configuration><packageSources><clear/><add key="Godot local" value="' + $source + '"/></packageSources></configuration>'
    [System.IO.File]::WriteAllText($config, $xml)
    & dotnet restore $project --configfile $config -p:NuGetAudit=false --verbosity quiet
    if ($LASTEXITCODE -ne 0) { throw 'ProjectWar .NET restore failed' }
    & dotnet build $project --configuration Debug --no-restore --verbosity minimal
    if ($LASTEXITCODE -ne 0) { throw 'ProjectWar .NET build failed' }
} finally {
    Pop-Location
}
