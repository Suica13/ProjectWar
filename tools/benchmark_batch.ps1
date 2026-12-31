# Standalone Windows benchmark. No changes to the normal ProjectWar csproj or export presets.
[CmdletBinding()]
param(
    [string]$Godot = $env:GODOT_BIN,
    [string]$Counts = '100,200,300,500,1000',
    [ValidateRange(1,16)][int]$Workers = 4,
    [ValidateRange(0,1000)][int]$Rigs = 32,
    [ValidateRange(1,12)][int]$Stride = 2,
    [ValidateRange(0,360)][int]$Cap = 0,
    [ValidateRange(1,3600)][int]$Warm = 30,
    [ValidateRange(1,36000)][int]$Frames = 90,
    [ValidateRange(0,3600)][int]$Seconds = 3,
    [ValidateSet('Desktop','Angle')][string]$Profile = 'Desktop',
    [switch]$Capture,
    [switch]$Cover,
    [switch]$Play,
    [switch]$Reuse
)
$ErrorActionPreference='Stop'
$root = Split-Path -Parent $PSScriptRoot
$Counts = $Counts -replace '\s',''
foreach($item in $Counts.Split(',')){
    if ($item -notmatch '^\d{1,4}$' -or [int]$item -lt 2 -or [int]$item -gt 1000 -or [int]$item % 2) {
        throw "Expected an even population 2..1000. Got $item"
    }
}
if ($Play -and $Counts.Contains(',')) { throw 'Interactive mode needs a single value, e.g. -Counts 1000.' }
if ($Play -and !$Seconds) { throw 'Interactive mode requires a real-time clock.' }
$base = (New-Item -ItemType Directory -Force -Path "$root/Tester/Thousand").FullName
$bin = "$base/batch_bin"
$exe = "$bin/ProjectWar.exe"
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$dir = (New-Item -ItemType Directory -Path "$base/batch-$Profile-$stamp").FullName
$oldAppData = $env:APPDATA
$oldAudit = $env:NuGetAudit
try {
    if (!$Reuse) {
        if (!$Godot) {
            $found = Get-Command godot -ErrorAction SilentlyContinue
            if ($found) { $Godot=$found.Source }
            else { $Godot = Join-Path (Split-Path -Qualifier $root) '\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe' }
        }
        $engine = (Resolve-Path -LiteralPath $Godot).Path
        New-Item -ItemType Directory -Force $bin | Out-Null
        python -B "$root/tests/thousand/batch/stage.py"
        if ($LASTEXITCODE) { throw 'Failed to stage temporary project.' }
        $env:NuGetAudit='false'
        & $engine --headless --path "$base/batch_work" --export-release 'Windows Desktop' "$exe" --log-file "$dir/export.log" *> "$dir/export-console.log"
        if ($LASTEXITCODE -or (Select-String 'error CS|SCRIPT ERROR:|ERROR: ' "$dir/export-console.log" -Quiet)) {
            throw "Export failed, see $dir/export-console.log"
        }
    }
    if (!(Test-Path -LiteralPath $exe)) { throw "First run without -Reuse to build the benchmark." }
    $env:APPDATA = (New-Item -ItemType Directory "$dir/profile").FullName
    $argsList = @('--windowed','--single-window','--audio-driver','Dummy','--disable-vsync','--max-fps','0')
    if ($Profile -eq 'Angle') {
        $argsList += @('--resolution','2400x1080','--rendering-method','gl_compatibility','--rendering-driver','opengl3_angle')
    } else {
        $argsList += @('--resolution','1600x900','--rendering-method','mobile','--rendering-driver','d3d12')
    }
    if (!$Seconds) { $argsList += @('--fixed-fps','60') }
    if (!$Play) { $argsList += @('--position','-30000,-30000') }
    $argsList += @('--log-file',"`"$dir/test.log`"",'--','--mute-audio',"`"--out=$dir`"","--counts=$Counts","--workers=$Workers","--warm=$Warm","--frames=$Frames","--seconds=$Seconds","--rigs=$Rigs","--stride=$Stride","--cap=$Cap")
    if ($Capture) { $argsList += '--capture' }
    if ($Cover) { $argsList += '--cover' }
    $style = 'Hidden'
    if ($Play) { $style='Normal'; $argsList += '--play' }
    $job = Start-Process -WindowStyle $style -FilePath $exe -WorkingDirectory $bin -PassThru -ArgumentList $argsList -RedirectStandardOutput "$dir/stdout.log" -RedirectStandardError "$dir/stderr.log"
    if ($Play) { $job.WaitForExit() }
    elseif (!$job.WaitForExit(1000*(180+$Counts.Split(',').Length*($Seconds+120)))) {
        $job.Kill()
        throw "Benchmark exceeded deadline, see $dir"
    }
    if ($job.ExitCode -or (Select-String 'ERROR:|Exception' "$dir/test.log","$dir/stderr.log","$dir/stdout.log" -Quiet)) {
        throw "Benchmark failed. See $dir"
    }
    if (!$Play) {
        $report = Get-Content "$dir/batch.json" -Raw | ConvertFrom-Json
        if ($report.rows.Count -ne $Counts.Split(',').Length -or @($report.rows|Where-Object {!$_.valid}).Length) {
            throw "Missing or invalid benchmark sample. See $dir"
        }
        $reportArgs = @('-B',"$root/tests/thousand/batch/report.py",$dir,'-o',"$dir/report.html")
        if ($Capture) { $reportArgs += '--capture' }
        & python @reportArgs
        if ($LASTEXITCODE) { throw "Invalid batch report. See $dir" }
        $report.rows | Format-Table units,frames,ticks,fps,ticks_s,mean_ms,p95_ms,sim_ms,presentation_ms
    }
    Write-Output $dir
} finally {
    $env:APPDATA=$oldAppData
    $env:NuGetAudit=$oldAudit
}
