extends SceneTree

const Rig = preload("res://scripts/core/unit_rig.gd")
const Sampler = preload("res://scripts/core/pose_sampler.gd")
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS " if ok else "FAIL ",label)
	if not ok: failures += 1

func read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/library/" + path + ".json"))

func center(bone: Dictionary) -> Vector2:
	return Vector2(bone.y,bone.x)

func blade(root: Dictionary, side: float) -> Vector2:
	return center(root) + Vector2(10.45,5*side).rotated(deg_to_rad(Rig.angle(root)))

func exercise(suffix: String, skeleton: Dictionary):
	var weapon := read("weapons/EF_BeamDagger_Double_" + suffix + "/weapon")
	var id := "Common_Melee_Double_DaggerSpin"
	var clip := read("animations/" + id)
	var sampler := Sampler.new(clip,1)
	var controller = load("res://scripts/components/weapon_controller.gd")
	var stage: Dictionary = controller.timed_melee_weapon(weapon,{id:clip}).combos.back()
	check(stage.clip == id and clip.space == "local", suffix+" uses both arms in the final stage")
	check(stage.hitStart == 0.25 and stage.hitEnd == 0.61 and stage.playbackRate == 1 and stage.sourceWindup == 0.25, suffix+" active window samples at real time")
	var final: float = stage.sourceWindup + (stage.hitEnd-stage.hitStart+(stage.animationDuration-stage.hitEnd)*stage.returnRate)*stage.playbackRate
	check(is_equal_approx(final,clip.duration), suffix+" recovery finishes exactly at clip end")
	var worst_angle := 0.0
	var worst_symmetry := 0.0
	var worst_shoulder := 0.0
	var largest_step := 0.0
	var previous := 0.0
	for tick in 98:
		var t := tick / 100.0
		var pose := Rig.worlds(skeleton,sampler.sample(t))
		var yaw := Rig.angle(pose.Body)
		largest_step = maxf(largest_step,absf(yaw-previous))
		previous = yaw
		for side in ["Left","Right"]:
			worst_shoulder = maxf(worst_shoulder,center(pose[side+"Arm"]).distance_to(center(pose[side+"Shoulder"])))
		if tick < 25 or tick > 61: continue
		var right := blade(pose.ArmR_WeaponRoot,1)
		var left := blade(pose.ArmL_WeaponRoot,-1)
		var expected := Vector2.from_angle(deg_to_rad(145-10*(tick-25)))
		worst_angle = maxf(worst_angle,absf(right.angle_to(expected)))
		worst_symmetry = maxf(worst_symmetry,(left+right).length())
	check(worst_angle < 0.001 and worst_symmetry < 0.001, suffix+" opposing blades rotate a full turn at 1000 degrees/s")
	check(worst_shoulder < 0.001 and largest_step < 11 and is_equal_approx(previous,-360.0),suffix+" shoulders remain attached, no rewind during recovery")

func _initialize():
	call_deferred("run")

func run():
	var skeleton := read("skeletons/ProjectDuel_Humanoid")
	for suffix in ["DG","AALDE"]: exercise(suffix,skeleton)
	if checks != 10: failures += 1
	print("DAGGER SPIN failures=",failures)
	quit(failures)
