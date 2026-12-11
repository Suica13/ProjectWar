extends SceneTree
func _initialize():call_deferred("run")
func run():
 var W=load("res://scripts/ui/menu_widgets.gd")
 assert(W.weapon_ammo_text({"type":"shell","ammoCapacity":30})=="弹匣30/150")
 assert(W.weapon_ammo_text({"type":"beam","heat":{"perShot":30},"reserveAmmo":30})=="过热率30%  弹药30")
 assert(W.weapon_ammo_text({"type":"beam","charged":true,"heat":{"perShot":30,"fullCharge":90},"reserveAmmo":30})=="过热率30%/90%  弹药30")
 assert(W.weapon_ammo_text({"type":"beam","charged":true,"template":"beam_rifle_charge","parameters":{"heat":25,"heat2":80}})=="过热率25%/80%  弹药25")
 assert(W.weapon_ammo_text({"type":"melee"})=="")
 print("WEAPON AMMO CARD: 5 checks passed")
 quit()
