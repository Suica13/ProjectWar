extends RefCounted
# Protocol 5 actor row property layout, shared by simulation and interest routing.
const ACTOR_FIELDS=["heat","overheated","velocity","facing","hp","energy","shield_hp","dp","boost_heat","boost_exhausted","slot","secondary_slot","ammo","cooldown","reload_remaining","reload_slot","respawn_remaining","death_age","exploded","entry_remaining","elevation","submerged","over_water","in_space","boosting","guarding","stun_remaining","burn_remaining","broken_parts","turret_angles","invulnerable","clash","order_target","order_aim","order_zoom","order_scoped","tackle_remaining","tackle_cooldown","tackle_direction","emergency_return_remaining","emergency_return_ready","awaiting_deployment"]
const ARSENAL_FIELDS=["weapon_ready","jobs","lock_targets","reserves","reloads","heats","locked","lock_progress","switch_remaining","charge","charge_slot","secondary_charge","secondary_charge_slot","combo","combo_slot","combo_age","serial","special_stage","counter_stance","channel_remaining"]
const VISUAL_FIELDS=["clock","attack_clip","attack_time","attack_rate","state_clip","dead","moving","boosting","guarding","weapon_slot","shield_visible"]
const ABILITY_FIELDS=["age","remaining","cooldown","charge","charging_id","detonation_remaining","flying","transformed","evasion"]

# Read columns on their owner to avoid dynamically resolving 80+ properties per actor.
static func actor_values(node)->Array:
 return node.snapshot_columns()

static func arsenal_values(node)->Array:
 return node.snapshot_columns()

static func visual_values(node)->Array:
 return node.snapshot_columns()

static func ability_values(node)->Array:
 return node.snapshot_columns()

static func clash_value(value:Dictionary)->Dictionary:
 if value.is_empty():return {}
 var result:=value.duplicate(true)
 result.record.a=value.record.a.actor_id;result.record.b=value.record.b.actor_id
 return result
