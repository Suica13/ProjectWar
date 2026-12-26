extends RefCounted
## Fixed installations have their own ballistic profiles, independent of unit loadouts.
const SHOTS := {
	"MG":{"category":"machine_gun","art":"MG_1","scale":0.5,"offset":-7.5,"spread":3.0,
		"sound":"MachineGun_2","volume":0.3,"flash":"MG_Fire_1","hit":"MG_Hit_1"},
	"CN":{"category":"cannon","art":"Cannon_1","scale":0.9,"offset":-5.0,"spread":0.5,
		"sound":"Bazooka_1","volume":0.4,"flash":"BZ_Fire_1","hit":"Explosion_Hit_1_S"},
	"MS":{"category":"missile","art":"Missile_3","scale":0.35,"offset":-5.0,"spread":6.0,
		"sound":"Missile_1","volume":0.15,"flash":"BZ_Fire_1_S","hit":"Explosion_Hit_1_XS"},
	"BM":{"category":"beam_gun","art":"Beam_1","scale":1.0,"offset":-7.5,"spread":2.5,
		"sound":"BeamGun_1","volume":0.6,"flash":"Beam_Fire_1_Pink","hit":"Beam_Hit_1_S_Pink"},
	"AA":{"category":"interceptor","art":"MG_1","scale":0.25,"offset":0.0,"spread":0.0,
		"sound":"MachineGun_2","volume":0.3,"flash":"MG_Fire_1_S","hit":"MG_Hit_1_S"}
}

static func make(family:String,damage:int,dp:int,interval:float,distance:float,speed:float) -> Dictionary:
	var spec:Dictionary = SHOTS[family]
	var beam := family=="BM"
	var components := {"beam":damage} if beam else {"shell":damage}
	var native := {"DpDamage":dp}
	native["BeamDamage" if beam else "ShellDamage"] = damage
	var projectile := {"texture":"res://assets/projectiles/%s.png"%spec.art,"scale":spec.scale,
		"forwardOffset":spec.offset,"spreadAngle":spec.spread,"spreadDegrees":spec.spread}
	if family=="MS":
		projectile.homingTurnRate = deg_to_rad(125)
		projectile.trackingSeconds = 1.5
	var w := {"id":"Tower_"+family,"category":spec.category,"type":"beam" if beam else "shell",
		"tuning":{"interval":interval,"range":distance,"speed":speed,"lifetime":distance/speed},
		"damage":damage,"damagePerShot":damage,"damageComponents":components,"nativePayload":native,
		"damageProfile":{"direct":{"components":components,"dp":dp}},"projectile":projectile,
		"muzzleEffects":[spec.flash],"hitEffect":spec.hit,
		"sound":{"file":"res://assets/sounds/%s.ogg"%spec.sound,"volume":spec.volume}}
	if family in ["CN","MS"]:
		w.explosionRadius = 130.0 if family=="CN" else 91.0
		w.explosionInnerRadius = w.explosionRadius*0.5
		w.explosionDamage = damage
		w.explosionDp = dp
		w.explosionDamageComponents = components
		w.damageProfile.area = w.damageProfile.direct
	return w
