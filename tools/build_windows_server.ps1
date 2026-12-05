param([string]$Godot='F:\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe', [switch]$TestBuild)
$ErrorActionPreference='Stop'
$repo=Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory -Force "$repo/Tester" | Out-Null
New-Item -ItemType File -Force "$repo/Tester/.gdignore" | Out-Null
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$stage=Join-Path $repo "Tester/server-stage-$stamp"
$outputRoot = if ($TestBuild) { "Tester" } else { "build" }
$out=Join-Path $repo "$outputRoot/ProjectWarServer-Windows-x64-$stamp"
New-Item -ItemType Directory -Force $stage,$out,"$stage/server","$stage/scripts/network","$stage/data/maps" | Out-Null
Copy-Item "$repo/server/windows/project.godot","$repo/server/windows/export_presets.cfg" $stage
Copy-Item "$repo/server/*.gd","$repo/server/*.tscn" "$stage/server"
foreach ($folder in @('scripts','resources','data','assets','shaders','scenes')) {
 Copy-Item "$repo/$folder" $stage -Recurse -Force
}
# The client native motor is optional; the worker uses the same GDScript fallback.
$ErrorActionPreference='Continue'
& $Godot --headless --path $stage --editor --import
$ErrorActionPreference='Stop'
if ($LASTEXITCODE -ne 0) { throw 'Server import failed' }
$ErrorActionPreference='Continue'
& $Godot --headless --path $stage --export-release 'Windows Server' "$out/ProjectWarServer.exe"
$ErrorActionPreference='Stop'
if ($LASTEXITCODE -ne 0) { throw 'Server export failed' }
if (-not (Test-Path "$out/ProjectWarServer.console.exe")) { throw "Missing console launcher" }
Copy-Item "$repo/server/windows/server.cfg","$repo/server/windows/StartServer.cmd","$repo/server/windows/README.txt" $out
Get-ChildItem $out -File | Get-FileHash -Algorithm SHA256 | ForEach-Object { "$($_.Hash)  $([IO.Path]::GetFileName($_.Path))" } | Set-Content "$out/SHA256SUMS.txt" -Encoding ascii
Compress-Archive -Path $out -DestinationPath "$out.zip"
Write-Output "SERVER_PACKAGE=$out.zip"
