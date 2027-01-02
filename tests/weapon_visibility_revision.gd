extends SceneTree
var checks=0
var failures=0
func check(ok,label):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var store=load("res://scripts/core/authored_catalog.gd")
 var builder=load("res://scripts/core/loadout_builder.gd")
 var visual=load("res://scripts/gm_visual.gd").new()
 var catalog=root.get_node("Catalog")
 for id in ["RGM_79_G_SP","MS_05S","MS_08TX"]:
  var doc=store.resolve(store.read(catalog.index[id].file))
  for v in doc.variants:
   var m=builder.build(v,{})
   if id=="MS_08TX":
    var state={"heldWeapon":"Common_Grenade_A","weaponDisplayIndex":2,"heldAttacking":true}
    check(not m.unit.layers.any(func(l):return "HeatSword" in str(l.name) and visual.layer_visible(l,state)),id+" "+v.id+" grenade does not show sword")
    state={"heldWeapon":"ZN_HeatSword_AF_A","weaponDisplayIndex":1,"heldAttacking":false}
    check(m.unit.layers.any(func(l):return "HeatSword" in str(l.name) and visual.layer_visible(l,state)),id+" sword remains visible when held")
   else:
    for index in m.main_slots+m.secondary_slots:
     var w=m.weapons[int(index)]
     if not "Sniper" in str(w.id):continue
     for attacking in [false,true]:
      var state={"heldWeapon":w.id,"weaponDisplayIndex":int(w.get("displayIndex",0)),"heldAttacking":attacking}
      check(m.unit.layers.any(func(l):return str(w.id) in str(l.name) and visual.layer_visible(l,state)),id+" "+v.id+" sniper visibility "+str(attacking))
 check(FileAccess.file_exists("res://assets/shared/equipment/ZN_380mmBazooka.png"),"380mm texture exists")
 check(not FileAccess.file_exists("res://assets/shared/equipment/ZN_360mmBazooka.png"),"old calibre asset renamed")
 check_sorties(catalog)
 visual.free();print("WEAPON VISIBILITY checks=",checks," failures=",failures);quit(1 if failures else 0)

func check_sorties(catalog):
 var session=root.get_node("Session")
 preload("res://scripts/training/training_session.gd").prepare()
 var world=load("res://scripts/battle_world.gd").new()
 root.add_child(world)
 world.set_physics_process(false)
 world.set_process(false)
 world.ai_enabled=false
 var actor=world.player
 var prototype=catalog.model(session.default_config("YMS_18"))
 var base=catalog.model(session.default_config("MS_18E"))
 for key in ["stats","mobility","defenses","attackBonuses","abilities","combatRole"]:
  check(prototype.unit[key]==base.unit[key],"Kämpfer prototype matches "+key)
 check(prototype.cost==base.cost,"Kämpfer sortie cost")
 check((prototype.main_slots+prototype.secondary_slots).map(func(i):return prototype.weapons[i].id)==["EF_BeamSaber_BF_Yellow_B","ZN_YMS_18_LMG","ZN_360mmBazookaKai_Double","Common_DoubleVulcan_MS"],"prototype keeps its own weapons")
 for kit in ["beam_gun","machine_gun"]:
  equip(actor,session.default_config("RGM_79L",kit))
  var gun="EF_90mmMG" if kit=="machine_gun" else "EF_BOWA_BeamGun"
  check(actor.model.main_slots.size()==2 and actor.weapon_ids[actor.model.main_slots[1]]==gun,"light armor "+kit)
  draw_slot(actor,actor.model.main_slots[1])
  check(actor.visual.sprites[gun].visible and not actor.visual.sprites[gun+"_NotUsing"].visible and actor.visual.sprites.Body_BeamSaberL.visible,"gun and stowed saber "+kit)
  draw_slot(actor,actor.model.main_slots[0])
  check(actor.visual.sprites.EF_BeamSaber_BF.visible and not actor.visual.sprites.Body_BeamSaberL.visible and actor.visual.sprites[gun+"_NotUsing"].visible,"saber and stowed gun "+kit)
 equip(actor,session.default_config("RX_78_2_ACE"))
 var pairs={"EF_RX_78_2_BR":"EF_RX_78_2_BR","EF_HypeBazooka":"EF_HypeBazooka_EF_HypeBazooka","EF_SHM":"EF_SHM_EF_SHM"}
 check(actor.model.unit.name=="高达[全装备]","full equipment display name")
 for slot in actor.model.main_slots:
  draw_slot(actor,slot)
  var current=actor.weapon_ids[slot]
  for key in pairs:
   var layer=pairs[key]
   check(actor.visual.sprites[layer].visible==(key==current) and actor.visual.sprites[layer+"_NotUsing"].visible==(key!=current),current+" draw/stow "+key)
  if current=="EF_SHM":
   var shots=world.projectile_system
   shots.fire(actor,actor.position,Vector2.RIGHT,actor.weapon_data(slot))
   draw_slot(actor,slot)
   check(not shots.tethers.is_empty() and not actor.visual.sprites.EF_SHM_EF_SHM.visible and not actor.visual.sprites.EF_SHM_EF_SHM_NotUsing.visible,"hammer in flight")
   for step in 180: shots.step(1.0/60)
   draw_slot(actor,slot)
   check(shots.tethers.is_empty() and actor.visual.sprites.EF_SHM_EF_SHM.visible,"hammer returned")
 print("Sortie check ",prototype.cost," / HP ",prototype.unit.stats.hp," / ",prototype.unit.abilities.map(func(skill):return skill.id+":"+str(skill.get("level",1))))
 world.queue_free()

func equip(actor,config):
 actor.configure(config)
 actor.set_deployment_pending(false)
 actor.entry_remaining=0
 actor.presentation_active=true
 actor.visible=true

func draw_slot(actor,slot):
 actor.slot=slot
 actor.visual.weapon_slot=slot
 actor.visual.pose_valid=false
 actor.visual.update_pose(0.1)
