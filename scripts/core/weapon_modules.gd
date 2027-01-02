extends RefCounted

# Delivery changes where a round originates. A warhead only runs on impact.
const LAUNCHERS := ["bits","pod","mine","ammo_pack","chain","scan","sonar","flash"]
const NUCLEAR := ["EF_RX_78GP02A_Bombing_Nuke","ZN_MS_06C_Bombing_Nuke"]
const DEFAULTS := {
	"bits":{"count":2,"shots":8,"interval":0.13,"travel":0.8,"radius":220},
	"pod":{"count":2,"shots":8,"interval":0.13,"travel":0.8,"radius":220},
	"mine":{"count":4,"spacing":90,"arming":1,"radius":150,"duration":20,"damage":3500,"proximity":70,"interval":0.12},
	"ammo_pack":{"radius":48,"duration":60,"interval":0.1},
	"chain":{"count":4,"spacing":90,"arming":1,"radius":150,"duration":3,"damage":3500},
	"flash":{"radius":150,"stunSeconds":2},
	"scan":{"radius":900,"duration":6},"sonar":{"radius":900,"duration":6},
	"fire":{"radius":150,"duration":3,"interval":0.5,"burnSeconds":3},
	"electric":{"radius":150,"duration":3,"interval":0.5,"damage":350,"stunSeconds":0.55},
	"barrage":{"radius":150,"duration":3,"interval":0.5,"damage":350},
	"diffusion":{"radius":450,"duration":15,"multiplier":0.5}
}

static func blocked(w: Dictionary, actor = null) -> bool:
	var id: String = w.get("id","")
	if w.get("disabled",false) or id in NUCLEAR: return true
	if id == "EF_GP_03D_MSL_ASP":
		return actor != null and actor.config.get("unit","") != "RX_78GP03D"
	return w.get("category","") == "nuke"

static func kind(w: Dictionary) -> String:
	return w.delivery.get("kind","") if w.has("delivery") else ""

static func configure(w: Dictionary) -> void:
	for key in ["delivery","warhead"]:
		if not w.has(key): continue
		var name: String = w[key].get("kind","")
		if name=="": w.erase(key)
		elif DEFAULTS.has(name): w[key].merge(DEFAULTS[name])
	var mode := kind(w)
	if blocked(w): w.disabled = true
	if mode in LAUNCHERS:
		for key in ["volley","burst","simultaneousMounts","mortar","airBomb","flame","irradiation","turretTiming","chargeSeconds"]:
			w.erase(key)
		w.pellets = 1
		if mode == "bits": w.lockSeconds = maxf(0.1,float(w.get("lockSeconds",1.0)))
		elif mode != "pod": w.lockSeconds = 0.0
	if mode == "wire" and w.has("projectile"):
		if not w.projectile.has("trackingSeconds"): w.projectile.trackingSeconds = 1.0
		w.projectile.homingTurnRate = maxf(0.1,float(w.delivery.get("turnRate",w.projectile.get("homingTurnRate",2.8))))

static func valid_lock(actor, target, w: Dictionary) -> bool:
	if not is_instance_valid(target) or not (target is Node2D and "awaiting_deployment" in target): return false
	if target.hp <= 0 or target.team == actor.team or target.awaiting_deployment: return false
	var world = actor.get_parent()
	if world.strategic != null and (world.strategic.jammed(actor.position) or world.strategic.jammed(target.position)): return false
	return actor.position.distance_to(target.position) <= float(w.tuning.get("range",1500)) and actor.UnitEnvironment.can_shoot(actor,target) and world.line_clear(actor.position,target.position)
