extends SceneTree
const Bullets=preload("res://scripts/developer/projectile_catalog.gd")
const Rules=preload("res://scripts/core/developer_weapon_rules.gd")
var failures=0
var checks=0
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func _initialize():call_deferred("run")
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 check(Bullets.TYPES.size()==15,"projectile categories include explosive variants")
 check(Bullets.kind({"category":"cannon","id":"180mm"})=="cannon","180 mm uses cannon category")
 check(Bullets.kind({"category":"cannon","id":"Shoulder"})=="shell","shoulder cannon uses explosive shell category")
 var shell=Bullets.payload({"category":"cannon","id":"Shoulder","projectile":{}})
 check(shell.projectile.explodeAtTarget and shell.projectile.noCollision and not shell.projectile.groundTarget,"shoulder shell defaults to cursor detonation without collision")
 var direct=Bullets.payload({"category":"cannon","id":"180mm","projectile":{}})
 check(not direct.projectile.explodeAtTarget and not direct.projectile.noCollision,"180 mm retains direct collision")
 var grenade=Bullets.payload({"category":"grenade","projectile":{"groundTarget":true}})
 check(grenade.projectile.groundTarget and not grenade.projectile.explodeAtTarget,"hand grenade retains separate trajectory")
 var charged="";var missile="";var cannon=""
 for id in ui.session.weapon_templates:
  var w=ui.session.weapon(id)
  # Charged melee also uses chargeSeconds but has no projectile to swap.
  if float(w.get("chargeSeconds",0))>0 and w.has("projectile"):charged=id
  if Bullets.kind(w)=="missile":missile=id
  if Bullets.kind(w)=="cannon":cannon=id
 check(not charged.is_empty() and not missile.is_empty() and not cannon.is_empty(),"existing templates available")
 var before=ui.session.weapon(charged).duplicate(true)
 Bullets.apply(ui.session,charged,ui.session.weapon(missile),true)
 var one=ui.session.weapon(charged);var two=Rules.charged_weapon(one)
 check(one.projectile==before.projectile,"stage two choice leaves stage one projectile intact")
 check(two.bulletKind=="missile" and two.bulletSource==missile,"stage two uses independently selected missile")
 check(two.tuning.speed==ui.session.weapon(missile).tuning.speed,"stage two projectile speed reaches combat payload")
 Bullets.apply(ui.session,charged,ui.session.weapon(cannon),false)
 check(ui.session.weapon(charged).bulletKind=="cannon" and Rules.charged_weapon(ui.session.weapon(charged)).bulletKind=="missile","two different projectiles coexist")
 check(ui.session.weapon(charged).tuning.interval==before.tuning.interval,"projectile choice preserves launcher interval")
 var gallery=load("res://scripts/developer/asset_gallery.gd").new();root.add_child(gallery)
 var picked=[]
 gallery.setup(ui.session,func(path):picked.append(path));gallery.popup_centered(Vector2i(900,650));await process_frame
 check(gallery.items.size()>100 and gallery.tiles.get_child_count()<=30,"gallery populated and paged")
 gallery.category.select(1);gallery.filter_items()
 check(not gallery.filtered.is_empty(),"projectile textures available in gallery")
 var path=gallery.filtered[0];gallery.selected=path;gallery.confirmed.emit()
 check(picked==[path],"gallery returns existing resource path")
 gallery.search.text="__no_such_image__";gallery.filter_items();check(gallery.filtered.is_empty(),"gallery search filters images")
 gallery.queue_free();ui.queue_free();await process_frame
 print("PROJECTILE GALLERY CHECKS ",checks," FAILURES ",failures);quit(failures)
