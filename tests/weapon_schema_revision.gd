extends SceneTree
const Resources=preload("res://scripts/core/unit_resources.gd")
const Distance=preload("res://scripts/core/weapon_distances.gd")
var failures:=0
func _initialize():call_deferred("run")
func check(ok,title):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 var path="res://data/library/weapons/ZN_270mmBazooka/weapon.json"
 var w=Resources.resolve({"$resource":path})
 check(w.parameters=={"kind":"bazooka"},"bazooka omits unrelated charge, shotgun, heat and mortar settings")
 check(is_equal_approx(Distance.outer(w),155) and is_equal_approx(Distance.inner(w),155),"bazooka uses world-space blast radii")
 check(not w.nativePayload.has("ProjectileBlastRange") and not w.nativePayload.has("ProjectileExplosionRange"),"no inverse-converted native radius copies")
 check(w.muzzle.point.x==1 and w.muzzle.point.y==-27,"270mm launcher uses the visible barrel")
 var rotated=w.duplicate(true)
 rotated.muzzle.point.x=cos(PI/2)
 Resources.clean_weapon(rotated)
 check(rotated.muzzle.point.x==0,"90-degree rotation residue becomes zero")
 check(is_equal_approx(Distance.outer({"nativePayload":{"ProjectileExplosionRange":10,"ProjectileBlastRange":20}}),52),"legacy radius conversion occurs once")
 var packed=Resources.pack({"weapons":[w]})
 check(packed.weapons[0]["$resource"]==path,"saving reuses weapon package")
 check(Resources.resolve(packed).weapons[0]==w,"clean schema roundtrip")
 var spec=Resources.resolve({"$resource":"res://data/library/weapons/ZN_270mmBazooka/visuals/ZN_270mmBazooka.json"})
 check(spec.layer.texture=="ZN_270mmBazooka.png" and FileAccess.file_exists(spec.texturePath),"held model and texture remain linked beside weapon")
 print("WEAPON SCHEMA failures=",failures);quit(failures)
