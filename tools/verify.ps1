param(
    [string]$Godot = 'F:\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe',
    [switch]$Stress,
    [switch]$BattleOnly
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
Push-Location $projectRoot
try {
    New-Item -ItemType Directory -Force Tester/verification | Out-Null
    & "$projectRoot/tools/build_managed.ps1" -Godot $Godot
    if ($BattleOnly) {
        $cases = @(
            'managed_battle_revision', 'native_motor_parity', 'baked_motion_parity',
            'battle_batches_revision', 'unit_presentation_revision', 'weapon_state_revision',
            'weapon_heat_revision', 'beam_charge_revision', 'artillery_smoke', 'weapon_smoke',
            'ai_loadout_revision', 'ai_boost_charge_revision', 'special_combat', 'evasion_supply_revision',
            'grenade_fuse_revision', 'cannon_heading_revision', 'client_hit_authority_revision',
            'owner_replication_revision', 'snapshot_worker_revision', 'network_battle_state'
        )
    } else {
        node tools/verify-assets.mjs
        if ($LASTEXITCODE -ne 0) { throw 'Asset validation failed' }
        $cases = @('udp_transport_revision', 'rtc_transport_revision', 'online_parity_revision', 'client_melee_authority_revision', 'client_hit_authority_revision', 'owner_replication_revision', 'room_ping_revision', 'boost_facing_revision', 'mobile_ignition_revision', 'release_017', 'editor_layout_revision', 'ai_boost_charge_revision', 'ai_loadout_revision', 'beam_charge_revision', 'idle_evasion_revision', 'boost_acceleration_revision', 'grenade_fuse_revision', 'scope_spectator_revision', 'weapon_heat_revision', 'space_input_revision', 'strafe_shoot_revision', 'evasion_supply_revision', 'cannon_heading_revision', 'native_motor_parity', 'baked_motion_parity', 'battle_batches_revision', 'combat_sound_bank_revision', 'blade_cache_revision', 'battle_controls_revision', 'ui_resolution', 'gamepad_revision', 'release_015', 'release_014', 'release_013', 'supply_hud_revision', 'server_console', 'network_authority_rules', 'network_battle_state', 'lobby_revision', 'menu_smoke', 'menu_revision', 'room_revision', 'combat_revision', 'battle_feedback_revision', 'cannon_ai_fx_revision', 'unit_presentation_revision', 'death_flow_revision', 'environment_revision', 'system_revision', 'combat_smoke', 'port_flow', 'special_combat', 'artillery_smoke', 'integration_contracts', 'abilities_smoke', 'catalog_smoke', 'weapon_smoke')
        $cases += 'managed_battle_revision', 'weapon_state_revision'
    }
    $cases += 'managed_crowd_revision', 'managed_threats_revision', 'managed_visibility_revision',
              'managed_volley_revision', 'managed_exhaust_revision',
              'managed_unit_state_revision', 'managed_weapons_revision'
    if ($Stress) { $cases += 'stress_100' }
    foreach ($case in $cases) {
        $log = "Tester/verification/$case.log"
        $timingArgs = if ($case -in @('lobby_revision','rtc_transport_revision')) { @() } else { @('--fixed-fps', '60') }
        & $Godot --headless --path . --script "tests/$case.gd" @timingArgs --quit-after 10000 --log-file $log -- --mute-audio
        if ($LASTEXITCODE -ne 0) { throw "Failed: $case" }
        if (Select-String -Path $log -Pattern 'SCRIPT ERROR:|ERROR:|FAIL:|STRESS FAIL|COST MISMATCH' -Quiet) { throw "Runtime errors: $case" }
    }
    Write-Output "PASS: all requested verification cases"
} finally { Pop-Location }