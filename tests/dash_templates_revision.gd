extends SceneTree

const Sampler = preload("res://scripts/core/pose_sampler.gd")
const CLIPS = {"Saber_Sweep":56,"Hawk_Sweep":78,"Hawk_Spin":90,"Saber_Spin":90,"Thrust":42,"Dash":52}

func local_point(bone: Dictionary, grip: Vector2) -> Vector2:
	return Vector2(bone.get("y",0),bone.get("x",0)-bone.get("height",0)) + grip.rotated(deg_to_rad(bone.dir))

func _initialize() -> void:
	var failures := 0
	for id in CLIPS:
		var name := "Common_Melee_%s_A" % id if id in ["Thrust","Dash"] else "Common_Dash_%s" % id
		var path := "res://data/library/animations/%s.json" % name
		var clip: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var sampler := Sampler.new(clip,CLIPS[id])
		var previous := 0.0
		var worst_error := 0.0
		var min_shield_clearance := INF
		if not is_equal_approx(sampler.duration,CLIPS[id]/60.0): failures += 1
		for frame in range(CLIPS[id]+1):
			var pose: Dictionary = sampler.at_frame(frame)
			for bone in pose.values():
				for value in bone.values():
					if not is_finite(value): failures += 1
			if absf(pose.RightWeapon.dir-previous)>52: failures += 1
			if id.ends_with("_Spin") and frame>30 and absf(pose.RightWeapon.dir-previous)>4: failures += 1
			previous = pose.RightWeapon.dir
			if id.begins_with("Saber_"):
				# RGM-79's shield sits at (-8,6) from the arm pivot, with 10 degrees of toe-out.
				var center := Vector2(0,-9)+local_point(pose.LeftArm,Vector2(6,-8))
				var along := Vector2.from_angle(deg_to_rad(pose.LeftArm.dir+10))*15.5
				var chest := local_point(pose.Body,Vector2.ZERO)
				var nearest := Geometry2D.get_closest_point_to_segment(chest,center-along,center+along)
				min_shield_clearance = minf(min_shield_clearance,chest.distance_to(nearest)-3.5)
			for side in [-1,1]:
				var arm: Dictionary = pose.LeftArm if side<0 else pose.RightArm
				var shoulder: Dictionary = pose.LeftShoulder if side<0 else pose.RightShoulder
				var weapon: Dictionary = pose.LeftWeapon if side<0 else pose.RightWeapon
				if arm != shoulder: failures += 1
				var palm := Vector2(0,9*side)+local_point(arm,Vector2(11.55,side))
				var handle := local_point(weapon,Vector2(11.55,side*10))
				worst_error = maxf(worst_error,palm.distance_to(handle))
			if frame==0 or frame==CLIPS[id]:
				for bone in pose.values():
					if local_point(bone,Vector2.ZERO).length()>0.01 or absf(wrapf(bone.dir,-180,180))>0.01:
						failures += 1
		if worst_error>0.01 or absf(previous-(360 if id.ends_with("_Spin") else 0))>0.01: failures += 1
		if id.begins_with("Saber_"):
			print("Minimum shield clearance from chest center=",min_shield_clearance)
			if min_shield_clearance<8.0: failures += 1
		print(id," frames=",CLIPS[id]+1," grip error=",worst_error)
	print("Dash template failures=",failures)
	quit(1 if failures else 0)
