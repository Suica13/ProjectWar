param(
 [string]$Godot = 'F:\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe',
 [int]$Port = 13450,
 [string]$Bind = '127.0.0.1',
 [string]$ServerName = 'ProjectWar Lobby'
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
& $Godot --headless --path $projectRoot --script res://server/main.gd -- "--port=$Port" "--bind=$Bind" "--name=$ServerName" --mute-audio
exit $LASTEXITCODE
