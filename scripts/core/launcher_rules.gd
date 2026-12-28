extends RefCounted
# Throws, indirect fire and free-fall bombs resolve their own landing point.
static func independent_landing(w:Dictionary)->bool:
 return w.has("mortar") or w.has("airBomb") or w.get("category")=="grenade" or w.get("parameters",{}).get("kind")=="grenade"

const GUIDED_LOCK_SCALE := 1.25
const GUIDED_AIM_RADIUS := 110.0 * GUIDED_LOCK_SCALE
const DEFAULT_TRACKING_SECONDS := 1.5

# A projectile can coast after guidance expires. Keep authored lifetimes in
# base seconds so sharing or re-saving a bullet cannot compound this bonus.
static func lifetime_scale(w:Dictionary)->float:
 return 1.25 if w.get("category")=="missile" or str(w.get("template","")).begins_with("missile_") else 1.0

static func flight_lifetime(w:Dictionary)->float:
 var tuning:Dictionary=w.get("tuning",{})
 var seconds:=float(tuning.get("lifetime",float(tuning.get("range",1500))/maxf(1,float(tuning.get("speed",1000)))))
 if not w.get("explicitLifetime",false) and not w.get("charged",false):
  if not w.get("projectile",{}).has("tether") and w.get("id")!="ZN_MS_09_ChestBeam":seconds*=1.25
  if w.get("category")=="cannon":seconds*=1.25
 return seconds*lifetime_scale(w)

const DEFAULT_MORTAR_MIN := 1000.0
const MORTAR_SPEED_SCALE := 0.75

static func mortar_duration(spec:Dictionary, fallback:float = 1.0)->float:
 return maxf(0.1, float(spec.get("delay", fallback))) / MORTAR_SPEED_SCALE

static func mortar_min(spec:Dictionary)->float:
 return maxf(0.0, float(spec.get("minRange", DEFAULT_MORTAR_MIN)))

static func mortar_in_range(spec:Dictionary, distance:float)->bool:
 return distance + 0.001 >= mortar_min(spec) and distance <= float(spec.range) + 0.001

static func ground_only(w:Dictionary)->bool:
 return w.has("mortar") or (not w.has("airBomb") and (w.get("category")=="grenade" or w.get("parameters",{}).get("kind")=="grenade"))

static func kind(w:Dictionary)->String:
 if w.has("weaponClass"):return str(w.weaponClass)
 if w.has("mortar"):return "mortar"
 if w.get("category","")=="sniper" or str(w.get("template","")).begins_with("sniper_"):return "sniper"
 if float(w.get("lockSeconds",0))>0:return "guided"
 return "normal"
static func mode(w:Dictionary)->String:
 if float(w.get("chargeSeconds",0))>0:return "charge"
 if not w.get("fireModeConfigured",false) and w.get("parameters",{}).get("kind","")=="head_vulcan":return "salvo"
 if w.has("fireMode"):return str(w.fireMode)
 return "burst" if w.has("burst") or w.has("volley") else "auto"
static func repeats(w:Dictionary,secondary:bool=false)->bool:
 if mode(w) in ["salvo","semi","charge"]:return false
 if secondary and not w.has("fireMode"):return w.has("burst")
 return mode(w) in ["auto","burst"]
# A saved profile only describes emission. Keep the weapon's own cost, damage,
# charge and projectile, so returning to projectile mode loses no authored data.
const SHORT_DEFAULTS := {"short":true,"width":9.0,"duration":0.20,"ticks":3,"warningSeconds":0.36,"turnRate":0.0,"angles":[]}
static func short_profile(w:Dictionary)->Dictionary:
 var spec:Dictionary=SHORT_DEFAULTS.merged(w.get("shortBeam",{}),true)
 spec.short=true
 spec.ticks=clampi(int(spec.ticks),1,24)
 spec.duration=clampf(float(spec.duration),0.05,2.0)
 spec.width=clampf(float(spec.width),1.0,128.0)
 spec.warningSeconds=clampf(float(spec.warningSeconds),0.0,5.0)
 spec.turnRate=maxf(0.0,float(spec.turnRate))
 var mounts:Array=w.get("muzzle",{}).get("mounts",[])
 var angles:Array=spec.angles
 if angles.size()!=mounts.size() or mounts.size()<2:spec.angles=[]
 else:spec.turnRate=0.0 # Rigid barrel arrays never converge on the cursor.
 return spec

static func normalize(source:Dictionary)->Dictionary:
 var wrist:bool=source.get("symmetricWrist",source.get("parameters",{}).get("kind")=="paired_wrist")
 # Early guided launchers specify acquisition and steering but omit the
 # tracking window. Preserve explicit values (including zero) and module rules.
 var p = source.get("projectile")
 var missing_tracking:bool = (p is Dictionary and not p.has("trackingSeconds")
  and float(p.get("homingTurnRate",0))>0 and float(source.get("lockSeconds",0))>0
  and kind(source)=="guided" and not source.has("delivery"))
 if not missing_tracking and not wrist and not source.has("weaponClass") and not source.has("fireMode") and not source.has("shortBeam") and not source.has("delivery") and not source.has("warhead"):return source
 var w=source.duplicate(true)
 if missing_tracking: w.projectile.trackingSeconds = DEFAULT_TRACKING_SECONDS
 if w.has("shortBeam"):
  if w.shortBeam.get("enabled",true) and w.get("type")=="beam" and kind(w) in ["normal","sniper"]:
   w.irradiation=short_profile(w)
  elif w.get("irradiation",{}).get("short",false):
   w.erase("irradiation")
 if wrist:
  w.symmetricWrist=true
  w.anyParts=["leftArm","rightArm"]
  w.requiredParts=w.get("requiredParts",[]).filter(func(part):return part not in ["leftArm","rightArm"])
 if w.has("weaponClass"):
  var category=kind(w)
  if category!="mortar":w.erase("mortar");w.locksActions=false
  else:
   var defaults={"range":1800.0,"minRange":DEFAULT_MORTAR_MIN,"radius":225.0,"delay":1.0,"channel":3.0,"count":3,"interval":0.3}
   defaults.merge(w.get("mortar",{}),true);w.mortar=defaults
   if not w.has("locksActions"):w.locksActions=true
  if category=="sniper":w.category="sniper"
  elif w.get("category","")=="sniper":w.category="other"
  if category!="sniper" and str(w.get("template","")).begins_with("sniper_"):w.template=""
  if category!="guided":w.lockSeconds=0.0
 if w.get("fireModeConfigured",false):
  if w.fireMode!="charge":w.chargeSeconds=0.0
  if w.fireMode in ["semi","auto"]:
   w.erase("burst");w.erase("volley")
 preload("res://scripts/core/weapon_modules.gd").configure(w)
 return w
