# Requires the current debug build of ProjectWar.dll and imported assets.
[CmdletBinding()]
param([string]$Godot = $env:GODOT_BIN, [string]$Reference)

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
    throw 'Build ProjectWar.csproj before checking AI simulation.'
}
$folder = New-Item -ItemType Directory -Force -Path "$root/Tester/AiSimParity"
$before = $env:APPDATA
$traceBefore = $env:PW_AI_SIM_TRACE
try {
    $env:PW_AI_SIM_TRACE = "$($folder.FullName)/simulation-$PID.bin"
    $runs = @('record','repeat')
    if ($Reference) {
        $env:PW_AI_SIM_TRACE = (Resolve-Path -LiteralPath $Reference).Path
        $runs = @('compare')
    }
    foreach ($run in $runs) {
        $env:APPDATA = (New-Item -ItemType Directory -Force -Path "$folder/$PID-$run").FullName
        $stdout = "$folder/$PID-$run.out"
        $stderr = "$folder/$PID-$run.err"
        $options = '--headless --fixed-fps 60 --quit-after 600 --script res://tests/ai_simulation_revision.gd --'
        if ($run -eq 'record') { $options += ' --record' } else { $options += ' --compare' }
        $proc = Start-Process -FilePath $Godot -WorkingDirectory $root -ArgumentList $options -WindowStyle Hidden -Wait -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $log = @(Get-Content -LiteralPath $stdout,$stderr)
        $line = $log | Where-Object { $_ -like 'AI_SIM_PARITY *' } | Select-Object -Last 1
        if ($proc.ExitCode -ne 0 -or !$line -or ($log -match '^(SCRIPT )?ERROR:')) {
            $log | Select-Object -First 25 | Write-Output
            throw "Failed $run simulation. Inspect $stdout and $stderr"
        }
        $result = $line.Substring('AI_SIM_PARITY '.Length) | ConvertFrom-Json
        if ($result.failed -or $result.actors -ne 100 -or $result.steps -ne 120) { throw "Incomplete $run trace" }
        if ($run -ne 'repeat') { $expected = $result.sha256 }
        if ($result.sha256 -ne $expected) { throw "Invalid $run digest" }
        Write-Output "$run $line"
    }
    Write-Output "PASS AI simulation $expected"
} finally {
    $env:PW_AI_SIM_TRACE = $traceBefore
    $env:APPDATA = $before
}
