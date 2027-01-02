# Run from a Godot .NET checkout with imported assets and ProjectWar.dll built.
[CmdletBinding()]
param(
    [string]$Godot = $env:GODOT_BIN,
    [ValidateSet('Desktop','D3D12','Vulkan','OpenGL','Angle')][string]$Profile = 'Desktop',
    [ValidateSet('ms','tanks')][string]$Roster = 'ms',
    [ValidateRange(0,4000)][int]$Margin = 0,
    [string]$Counts = '100,200,300,500,1000',
    [string]$Stages = 'baked,rig,pose,motion,fire,ai,equal_ai',
    [ValidateRange(1, 600)][int]$Warm = 30,
    [ValidateRange(1, 3600)][int]$Frames = 90,
    [ValidateRange(0, 60)][int]$LiveSeconds = 0,
    [ValidateRange(0, 1000)][int]$FrameCap = 0,
    [switch]$Capture,
    [switch]$Probe,
    [switch]$Sections,
    [switch]$ProfileMotion,
    [switch]$NoBakedBodies,
    [switch]$Trace,
    [switch]$VerifyMotion,
    [switch]$Lanes,
    [switch]$Fronts,
    [switch]$FieldWall,
    [switch]$FullRays,
    [switch]$NoRigBudget,
    [switch]$LocalLeds,
    [switch]$NoUnitBatch,
    [switch]$IndividualDraw,
    [switch]$Control
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (!$Godot) {
    $engine = Get-Command godot -ErrorAction SilentlyContinue
    if ($engine) { $Godot = $engine.Source }
    else {
        $Godot = Join-Path (Split-Path -Qualifier $root) '\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe'
    }
}
$Godot = (Resolve-Path -LiteralPath $Godot).Path
if (!(Test-Path -LiteralPath "$root/.godot/mono/temp/bin/Debug/ProjectWar.dll")) {
    throw 'Open the project in Godot .NET and build ProjectWar.csproj before benchmarking.'
}
if ($Fronts) {
    if (!$PSBoundParameters.ContainsKey('Counts')) { $Counts = if ($Roster -eq 'tanks') { '200' } else { '100' } }
    if (!$PSBoundParameters.ContainsKey('Stages')) { $Stages = 'equal_ai' }
}
$Counts = $Counts -replace '\s',''
$Stages = $Stages -replace '\s',''
foreach ($n in $Counts.Split(',')) {
    if ($Fronts -and [int]$n -gt 200) { throw 'Fronts supports up to 200 units.' }
    if ($n -notmatch '^\d{1,4}$' -or [int]$n -lt 2 -or [int]$n -gt 1000 -or [int]$n % 2) {
        throw "Expected an even unit count between 2 and 1000, got $n"
    }
}
foreach ($key in $Stages.Split(',')) {
    if ($Fronts -and $key -cnotin 'motion','fire','ai','equal_ai') { throw 'Fronts requires motion, fire, ai or equal_ai.' }
    if ($key -cnotin 'baked','rig','pose','motion','fire','ai','equal_ai') { throw "Unknown stage $key" }
}
$mode = if ($LiveSeconds) { 'live' } else { 'fixed' }
$tag = "$(Get-Date -Format 'yyyyMMdd-HHmmss-fff')-$Profile-$mode"
$out = Join-Path $root "Tester/Thousand/$tag"
$oldProfile = $env:APPDATA
$cli = @('--path','.', '--position','-30000,-30000','--windowed','--single-window',
         '--disable-vsync','--max-fps','0','--audio-driver','Dummy')
$driver = @{ D3D12 = 'd3d12'; Vulkan = 'vulkan'; OpenGL = 'opengl3'; Angle = 'opengl3_angle' }[$Profile]
$resolution = if ($Profile -eq 'Angle') { '2400x1080' } else { '1600x900' }
$method = if ($Profile -in 'OpenGL','Angle') { 'gl_compatibility' } else { 'mobile' }
$cli += @('--resolution',$resolution)
# Desktop measures the startup path that players actually use, including driver fallback.
if ($Profile -ne 'Desktop') {
    $cli += @('--rendering-method',$method,'--rendering-driver',$driver)
}
if ($FrameCap -and !$LiveSeconds) { throw 'FrameCap requires LiveSeconds.' }
if (!$LiveSeconds) { $cli += @('--fixed-fps','60') }
$cli += @('--log-file', ('"' + $out + '\engine.log"'), 'res://tests/thousand/arena.tscn',
          '--','--mute-audio',"--roster=$Roster","--margin=$Margin","--counts=$Counts","--stages=$Stages","--warm=$Warm",
          "--frames=$Frames","--seconds=$LiveSeconds","--frame-cap=$FrameCap","--out=res://Tester/Thousand/$tag")
if ($IndividualDraw) { $cli += '--individual-draw' }
if ($NoUnitBatch) { $cli += '--no-unit-batch' }
if ($Capture) { $cli += '--capture' }
if ($NoRigBudget -or $Control) { $cli += '--no-rig-budget' }
if ($LocalLeds -or $Control) { $cli += '--local-leds' }
if ($Probe) { $cli += '--probe' }
if ($Sections) { $cli += '--sections' }
if ($ProfileMotion) { $cli += '--profile-motion' }
if ($NoBakedBodies) { $cli += '--no-baked-bodies' }
if ($Trace) { $cli += '--trace' }
if ($VerifyMotion) { $cli += '--verify-motion' }
if ($Lanes) { $cli += '--lanes' }
if ($Fronts) { $cli += '--fronts' }
if ($FullRays -and !$FieldWall) { throw 'FullRays requires FieldWall.' }
if ($FieldWall) {
    if (!$Fronts) { throw 'FieldWall requires Fronts.' }
    $cli += '--field-wall'
    if ($FullRays) { $cli += '--full-rays' }
}
if ($Control) { $cli += '--classic-poses' }
Write-Output "Output $out"
try {
    $env:APPDATA = (New-Item -ItemType Directory -Path "$out/profile" -Force).FullName
    $child = Start-Process -FilePath $Godot -ArgumentList $cli -WorkingDirectory $root -WindowStyle Hidden -PassThru -RedirectStandardOutput "$out/stdout.log" -RedirectStandardError "$out/stderr.log"
} finally {
    $env:APPDATA = $oldProfile
}
$previous = ''
while (!$child.WaitForExit(3000)) {
    $line = Get-Content -LiteralPath "$out/stdout.log" -Tail 1
    if ($line -and $line -ne $previous) {
        Write-Output $line.Substring(0, [Math]::Min(65,$line.Length))
        $previous = $line
    }
}
$child.WaitForExit()
if ($child.ExitCode -ne 0 -or !(Test-Path -LiteralPath "$out/measurements.json") -or
    (Select-String -Path "$out/stderr.log","$out/engine.log" -Pattern 'SCRIPT ERROR:|^ERROR:')) {
    Get-Content -LiteralPath "$out/stderr.log" -TotalCount 16
    throw "Benchmark failed. Inspect $out"
}
$data = Get-Content -Raw -LiteralPath "$out/measurements.json" | ConvertFrom-Json
if ($Profile -eq 'Desktop') {
    Write-Host "Project default resolved to $($data.renderer)"
} elseif ($data.renderer -ne $driver) {
    throw "Requested $driver but got $($data.renderer). Inspect $out before comparing results."
}
if ($data.max_fps -ne $FrameCap) {
    throw "Expected frame cap $FrameCap but engine reports $($data.max_fps). Inspect $out"
}
if ($data.samples.Count -ne ($Counts.Split(',').Count * $Stages.Split(',').Count) -or
    ($data.samples | Where-Object { !$_.valid -or !$_.managed.weapons -or !$_.managed.motor })) {
    throw "Incomplete samples or inactive C# backend. Inspect $out"
}
$csvOptions = @{}
if ($PSVersionTable.PSVersion.Major -lt 6) { $csvOptions.NoTypeInformation = $true }
$data.samples | Select-Object units,stage,mean_ms,p95_ms,p99_ms,tick_ms,tick_p95_ms,tick_p99_ms,ai_hz,fired,cap_events,
    @{n='renderer';e={$data.renderer}},
    @{n='no_step_active_p95_ms';e={if ($_.frame_phases_ms) {$_.frame_phases_ms[0].active_p95_ms}}},
    @{n='one_step_active_p95_ms';e={if ($_.frame_phases_ms) {$_.frame_phases_ms[1].active_p95_ms}}},
    @{n='catchup_active_p95_ms';e={if ($_.frame_phases_ms) {$_.frame_phases_ms[2].active_p95_ms}}},
    @{n='roster';e={$data.roster}},@{n='zoom';e={$_.zoom}},@{n='frame_cap';e={$data.max_fps}},
    @{n='within_120hz_pct';e={if (!$data.fixed) {100 * ($_.frames - $_.late_120) / $_.frames}}},
    @{n='no_step_ms';e={if ($_.frames_by_steps[0]) {$_.total_ms_by_steps[0] / $_.frames_by_steps[0]}}},
    @{n='one_step_ms';e={if ($_.frames_by_steps[1]) {$_.total_ms_by_steps[1] / $_.frames_by_steps[1]}}},
    @{n='catchup_ms';e={if ($_.frames_by_steps[2]) {$_.total_ms_by_steps[2] / $_.frames_by_steps[2]}}},
    @{n='state_steps';e={$_.simulation_steps.state}},@{n='motor_steps';e={$_.simulation_steps.motor}},@{n='weapon_steps';e={$_.simulation_steps.weapons}},
    @{n='visible';e={$_.after.visible}},@{n='actors_ms';e={$_.per_tick_ms.actors}},
    @{n='projectile_ms';e={$_.per_tick_ms.projectiles}},gpu_ms,draw_calls,
    @{n='batch_rigs';e={$_.batch.rigs}},@{n='batch_parts';e={$_.batch.parts}},@{n='body_draws';e={$_.batch.planes}},
    @{n='batch_leds';e={$_.batch.leds}},@{n='led_draws';e={$_.batch.light_planes}},
    @{n='batch_rounds';e={$_.batch.rounds}},@{n='round_draws';e={$_.batch.round_draws}},
    @{n='visible_trails';e={$_.batch.trails}},@{n='trail_draws';e={$_.batch.trail_draws}},
    @{n='live_fps';e={if (!$data.fixed) {$_.frames_per_second}}},
    @{n='live_ticks_per_second';e={if (!$data.fixed) {$_.ticks_per_second}}} |
    Export-Csv -LiteralPath "$out/summary.csv" -Encoding utf8 @csvOptions
$template = Get-Content -Raw -Encoding utf8 -LiteralPath "$root/tests/thousand/report.html"
$json = (Get-Content -Raw -Encoding utf8 -LiteralPath "$out/measurements.json").Replace('<','\u003c')
if ($Capture) { $json = $json.TrimStart() -replace '^\{','{"folder":".",' }
$template.Replace('id="data">[]</script>', ('id="data">['+$json+']</script>')) |
    Set-Content -LiteralPath "$out/report.html" -Encoding utf8
Write-Output "DONE $out"
