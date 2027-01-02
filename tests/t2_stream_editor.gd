extends SceneTree

const Rules = preload("res://scripts/core/developer_weapon_rules.gd")
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok, title):
	if not ok:
		failures+=1
		print("FAIL ",title)

func run():
	var ui = load("res://scenes/developer/developer.tscn").instantiate()
	root.add_child(ui)
	while ui.session==null or not ui.session.ready_catalog: await process_frame
	for id in ["EF_RX_78_4_HighMegaLauncher","ZN_MSM_10_HighBeamRifle","ZN_ApsarasIII_MegaBeamCannon"]:
		ui.clear(ui.right)
		ui.render_weapon_detail(id)
		await process_frame
		var fields = {}
		for label in ui.right.find_children("*","Label",true,false):
			if label.get_parent().get_child_count()==2 and label.get_parent().get_child(1) is SpinBox:
				fields[label.text] = label.get_parent().get_child(1)
		check(not fields.has("格斗速度系数"),id+" only offers firing speed")
		var values = {"光束宽度":71,"束头速度 / 秒":1130,"发射预警 / 秒":0.85,"扫射角度 / 秒":17.5,"扫射加速时间 / 秒":0.45,"射击速度系数":1.35}
		for key in values:
			check(fields.has(key),id+" "+key)
			if fields.has(key): fields[key].value = values[key]
		var shot = Rules.charged_weapon(ui.session.weapon(id))
		check(is_equal_approx(shot.get("shootingSpeed",0.0),1.35),id+" charged variant preserves firing speed")
		check(shot.irradiation.width==71 and shot.tuning.speed==1130 and is_equal_approx(shot.irradiation.warningSeconds,0.85) and shot.irradiation.turnRate==17.5 and is_equal_approx(shot.irradiation.turnRampSeconds,0.45),id+" full charge inspector")
		check(ui.session.bullet_changes.is_empty(),id+" no shared projectiles modified")
		ui.session.weapon_changes.clear()
	# Opt in a normal single-barrel gun, edit the preset and opt out again.
	var gun = "EF_BeamSprayGun"
	var original = ui.session.weapon(gun)
	ui.clear(ui.right)
	ui.render_weapon_detail(gun)
	await process_frame
	var emission = ui.right.find_child("BeamEmission",true,false)
	check(emission!=null and emission.selected==0,"template available on beam guns")
	if emission:
		emission.item_selected.emit(1)
		ui.clear(ui.right)
		ui.render_weapon_detail(gun)
		await process_frame
		var edits = {"光束宽度":13,"照射时间 / 秒":0.17,"判定次数":4,"束头速度 / 秒":2100,"发射预警 / 秒":0.21}
		for label in ui.right.find_children("*","Label",true,false):
			if edits.has(label.text) and label.get_parent().get_child(1) is SpinBox:
				label.get_parent().get_child(1).value = edits[label.text]
		var gun_spec = ui.session.weapon(gun)
		var pulse = gun_spec.get("irradiation",{})
		check(pulse.get("short",false) and pulse.width==13 and pulse.ticks==4 and is_equal_approx(pulse.duration,0.17) and is_equal_approx(pulse.warningSeconds,0.21) and gun_spec.tuning.speed==2100,"custom short shot")
		emission = ui.right.find_child("BeamEmission",true,false)
		check(emission!=null and emission.selected==1,"template reflects short mode")
		if emission: emission.item_selected.emit(0)
		var reverted = ui.session.weapon(gun)
		check(not reverted.has("irradiation") and reverted.projectile==original.projectile and reverted.visualFx==original.visualFx,"projectile presentation retained")
		check(ui.session.bullet_changes.is_empty(),"no edits to shared bullet")
	ui.session.weapon_changes.clear()
	var waist = "ZN_MA_08_AA_BeamCannon"
	ui.clear(ui.right)
	ui.render_weapon_detail(waist)
	await process_frame
	for label in ui.right.find_children("*","Label",true,false):
		if label.text=="炮口 14 朝向 / °": label.get_parent().get_child(1).value=-172
	var fan = ui.session.weapon(waist).irradiation.angles
	check(fan.size()==14 and fan[0]==5 and fan[13]==-172,"edit individual turret angle")
	ui.session.weapon_changes.clear()
	var saber_id = "EF_BeamSaber_AF_Charge"
	ui.clear(ui.right)
	ui.render_weapon_detail(saber_id)
	await process_frame
	var edits = {"满蓄力时间 / 秒":1.8,"满蓄伤害 / 未满蓄":2.25,"满蓄突进距离倍率":1.75,"蓄力追加后摇 / 秒":0.35,"满蓄 DP 倍率":2.25,"推进格斗加速 %":85,"格斗速度系数":0.85}
	for label in ui.right.find_children("*","Label",true,false):
		if edits.has(label.text) and label.get_parent().get_child(1) is SpinBox:
			label.get_parent().get_child(1).value = edits[label.text]
	var saber = ui.session.weapon(saber_id)
	check(is_equal_approx(saber.get("meleeSpeed",0.0),0.85) and Rules.validate(saber)=="","independent melee speed")
	check(not Rules.validate({"meleeSpeed":0}).is_empty() and not Rules.validate({"shootingSpeed":5.1}).is_empty(),"reject invalid speeds on save")
	check(saber.has("meleeCharge") and is_equal_approx(saber.chargeSeconds,1.8) and is_equal_approx(saber.meleeCharge.damageMultiplier,2.25) and is_equal_approx(saber.meleeCharge.extraRecovery,0.35),"G3 charge melee inspector")
	check(is_equal_approx(saber.meleeCharge.lungeMultiplier,1.75),"G3 charged lunge inspector")
	check(saber.meleeCharge.fullDpMultiplier==2.25 and saber.boostLungeSpeedPercent==85,"standalone charged boost and DP inspector")
	ui.session.weapon_changes.clear()
	ui.queue_free()
	await process_frame
	print("T2 stream editor failures=",failures)
	quit(int(failures>0))
