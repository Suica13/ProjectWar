# Reproduce a fixed sequence twice. Keep renders enabled to exercise throttled poses.
[CmdletBinding()]
param([string]$Godot = $env:GODOT_BIN)
$ErrorActionPreference = 'Stop'
$folders = @()
foreach ($control in $true, $false) {
    $output = & "$PSScriptRoot/benchmark_thousand.ps1" -Godot $Godot -Counts '100,200' -Stages 'motion,fire' -Warm 15 -Frames 85 -Lanes -Trace -Control:$control
    $directory = ($output | Where-Object { $_ -like 'DONE *' } | Select-Object -Last 1)
    if (!$directory) { throw 'Missing benchmark output' }
    $folders += $directory.Substring(5)
}
$columns = 'step','motion','weapons','damage','projectiles','shots','decisions'
foreach ($tag in '0100_motion','0100_fire','0200_motion','0200_fire') {
    $a = Get-Content -LiteralPath "$($folders[0])/$tag.csv"
    $b = Get-Content -LiteralPath "$($folders[1])/$tag.csv"
    if ($a.Count -lt 100 -or $a.Count -ne $b.Count) { throw "Incomplete trace for $tag" }
    for ($i = 0; $i -lt $a.Count; $i++) {
        if ($a[$i] -ceq $b[$i]) { continue }
        $before = $a[$i].Split(',')
        $after = $b[$i].Split(',')
        $changed = for ($j = 0; $j -lt $columns.Count; $j++) {
            if ($before[$j] -cne $after[$j]) { $columns[$j] }
        }
        throw "$tag diverged on tick $($before[0]) in $changed. Inspect $folders"
    }
    Write-Output "PASS $tag $($a.Count) ticks"
}
