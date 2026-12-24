extends RefCounted
# Protocol 5 actor row property layout, shared by simulation and interest routing.
const ACTOR_FIELDS=["heat","overheated","velocity","facing","hp","energy","shield_hp","dp","boost_heat","boost_exhausted","slot","secondary_slot","ammo","cooldown","reload_remaining","reload_slot","respawn_remaining","death_age","exploded","entry_remaining","elevation","submerged","over_water","in_space","boosting","guarding","stun_remaining","burn_remaining","broken_parts","turret_angles","invulnerable","clash","order_target","order_aim","order_zoom","order_scoped","tackle_remaining","tackle_cooldown","tackle_direction","emergency_return_remaining","emergency_return_ready","awaiting_deployment"]
const ARSENAL_FIELDS=["weapon_ready","jobs","lock_targets","reserves","reloads","heats","locked","lock_progress","switch_remaining","charge","charge_slot","secondary_charge","secondary_charge_slot","combo","combo_slot","combo_age","serial","special_stage","counter_stance","channel_remaining"]
const VISUAL_FIELDS=["clock","attack_clip","attack_time","attack_rate","state_clip","dead","moving","boosting","guarding","weapon_slot","shield_visible"]
const ABILITY_FIELDS=["age","remaining","cooldown","charge","charging_id","detonation_remaining","flying","transformed","evasion"]

# Explicit columns avoid reflective lookups and recursive copies on every scalar.
static func actor_values(node)->Array:
 return [node.heat,
  node.overheated,
  node.velocity,
  node.facing,
  node.hp,
  node.energy,
  node.shield_hp,
  node.dp,
  node.boost_heat,
  node.boost_exhausted,
  node.slot,
  node.secondary_slot,
  node.ammo.duplicate(),
  node.cooldown,
  node.reload_remaining,
  node.reload_slot,
  node.respawn_remaining,
  node.death_age,
  node.exploded,
  node.entry_remaining,
  node.elevation,
  node.submerged,
  node.over_water,
  node.in_space,
  node.boosting,
  node.guarding,
  node.stun_remaining,
  node.burn_remaining,
  node.broken_parts.duplicate(),
  node.turret_angles.duplicate(),
  node.invulnerable,
  clash_value(node.clash),
  node.order_target,
  node.order_aim,
  node.order_zoom,
  node.order_scoped,
  node.tackle_remaining,
  node.tackle_cooldown,
  node.tackle_direction,
  node.emergency_return_remaining,
  node.emergency_return_ready,
  node.awaiting_deployment]

# Explicit columns avoid reflective lookups and recursive copies on every scalar.
static func arsenal_values(node)->Array:
 var jobs:=[]
 const EMPTY:={}
 for job in node.jobs:
  jobs.append({"payload":{"locksActions":job.get("payload",EMPTY).get("locksActions",false)}})
 # One direct pass avoids a callable per weapon per soldier. Do not retain
 # references to live targets in the snapshot sent to worker threads.
 var locks:Array=node.lock_targets.duplicate()
 for i in locks.size():
  var target=locks[i]
  locks[i]=target.actor_id if target!=null and is_instance_valid(target) else -1
 return [node.weapon_ready.duplicate(),
  jobs,
  locks,
  node.reserves.duplicate(),
  node.reloads.duplicate(),
  node.heats.duplicate(),
  node.locked.duplicate(),
  node.lock_progress.duplicate(),
  node.switch_remaining,
  node.charge,
  node.charge_slot,
  node.secondary_charge,
  node.secondary_charge_slot,
  node.combo,
  node.combo_slot,
  node.combo_age,
  node.serial,
  preload("res://scripts/network/battle_codec.gd").clean(node.special_stage),
  node.counter_stance,
  node.channel_remaining]

# Explicit columns avoid reflective lookups and recursive copies on every scalar.
static func visual_values(node)->Array:
 return [node.clock,
  node.attack_clip,
  node.attack_time,
  node.attack_rate,
  node.state_clip,
  node.dead,
  node.moving,
  node.boosting,
  node.guarding,
  node.weapon_slot,
  node.shield_visible]

# Explicit columns avoid reflective lookups and recursive copies on every scalar.
static func ability_values(node)->Array:
 return [node.age,
  node.remaining,
  node.cooldown,
  node.charge,
  node.charging_id,
  node.detonation_remaining,
  node.flying,
  node.transformed,
  node.evasion]

static func clash_value(value:Dictionary)->Dictionary:
 if value.is_empty():return {}
 var result:=value.duplicate(true)
 result.record.a=value.record.a.actor_id;result.record.b=value.record.b.actor_id
 return result
