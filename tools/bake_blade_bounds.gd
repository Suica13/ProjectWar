extends SceneTree
const Resources=preload("res://scripts/core/unit_resources.gd")
func _initialize():call_deferred("run")
func run():
 var inputs:Dictionary={}
 for filename in DirAccess.get_files_at("res://data/units"):
  if not filename.ends_with(".json"):continue
  var unit:Dictionary=Resources.resolve(JSON.parse_string(FileAccess.get_file_as_string("res://data/units/"+filename)))
  for variant in unit.get("variants",[]):
   for layer in variant.unit.get("layers",[])+variant.get("loadout",{}).get("layers",[]):
    if not ("Weapon" in str(layer.get("bone","")) or "Arm" in str(layer.get("bone",""))):continue
    var file:String=variant.unit.get("materials",{}).get("textures",{}).get(layer.get("texture",""),"")
    if file.is_empty() or not ResourceLoader.exists(file):continue
    var frames:=maxi(1,int(layer.get("frames",1)))
    inputs[file+":"+str(frames)]={"file":file,"frames":frames}
 for file in preload("res://scripts/rendering/energy_saber.gd").TWIN_SHEETS:
  inputs[file+":2"]={"file":file,"frames":2}
 # The unassigned dual saber can first enter a kit from the editor.
 var blue:=preload("res://scripts/rendering/energy_saber.gd").BLUE
 inputs[blue+":5"]={"file":blue,"frames":5}
 var result:Dictionary={}
 for input in inputs.values():
  var tex:Texture2D=preload("res://scripts/rendering/energy_saber.gd").source_texture(input.file)
  var image:=tex.get_image()
  if image==null:continue
  if image.is_compressed() and image.decompress()!=OK:continue
  for frame in range(int(input.frames)):
   var spec:=preload("res://scripts/rendering/blade_bounds.gd").scan(image,int(input.frames),frame)
   var entry:Dictionary={}
   if not spec.is_empty():
    entry={"a":[spec.a.x,spec.a.y],"b":[spec.b.x,spec.b.y],"color":[spec.color.r,spec.color.g,spec.color.b,spec.color.a]}
   result[input.file+":"+str(input.frames)+":"+str(frame)]=entry
 DirAccess.make_dir_recursive_absolute("res://data/presentation")
 FileAccess.open("res://data/presentation/blade_bounds.json",FileAccess.WRITE).store_string(JSON.stringify(result,"  ",true))
 print("Baked blade bounds: ",result.size()," texture frames")
 quit()
