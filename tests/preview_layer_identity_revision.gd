extends SceneTree
func _initialize():call_deferred("run")
func snap(v):
 var result={}
 for key in v.sprites:
  var s=v.sprites[key]
  if not s.visible:continue
  result[key]=[s.visible,s.transform,s.z_index,s.hframes,s.vframes,s.frame,s.texture.resource_path if s.texture else ""]
 return result
func run():
 var catalog=root.get_node("Catalog")
 var script=load("res://scripts/ui/unit_preview.gd")
 var reused=SubViewportContainer.new();reused.set_script(script);root.add_child(reused)
 var count=0;var failures=0
 for entry in catalog.entries:
  for kit in entry.kits:
   var config={"unit":entry.id,"kit":kit.id}
   reused.configure(config)
   var fresh=SubViewportContainer.new();fresh.set_script(script);fresh.config=config;root.add_child(fresh)
   if snap(reused.visual)!=snap(fresh.visual):
    failures+=1;print("MISMATCH ",entry.id," ",kit.id)
    var a=snap(reused.visual);var b=snap(fresh.visual)
    for key in a:
     if a[key]!=b.get(key):print("DIFF ",key," ",a[key]," vs ",b.get(key))
   var tracked=reused.visual.sprites.values()
   for sprite in reused.visual.sprite_pool:
    if sprite.visible and not sprite in tracked:
     failures+=1;print("ORPHAN ",entry.id," ",kit.id," ",sprite.name," ",sprite.position)
   count+=1;fresh.free()
 # An explicit duplicate with a distinct transform must replace the original,
 # never allocate an untracked sprite. Rebuild repeatedly to exercise pooling.
 var v=reused.visual
 var duplicate=v.render_layers[0].duplicate(true)
 duplicate.offset={"x":17,"y":23}
 v.model.unit.layers.append(duplicate)
 for attempt in range(3):
  v.build_model()
  reused.apply_preview_pose()
  if v.layer_specs[duplicate.name].offset!=duplicate.offset:
   failures+=1;print("Duplicate override lost")
  if v.render_layers.size()!=v.sprites.size():
   failures+=1;print("Duplicate render submission")
  for sprite in v.sprite_pool:
   if sprite.visible and not sprite in v.sprites.values():
    failures+=1;print("Untracked pooled sprite")
 print("Preview reuse: ",count," configurations, failures: ",failures)
 reused.free()
 quit(0 if failures==0 else 1)
