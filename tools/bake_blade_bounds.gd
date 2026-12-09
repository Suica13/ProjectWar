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
 var result:Dictionary={}
 for input in inputs.values():
  var tex:Texture2D=load(input.file)
  var image:=tex.get_image()
  if image==null:continue
  if image.is_compressed() and image.decompress()!=OK:continue
  var width:=image.get_width()/int(input.frames);var height:=image.get_height()
  for frame in range(int(input.frames)):
   var first:=Vector2(width,height);var last:=Vector2(-1,-1);var tint:=Color(0,0,0,0);var count:=0
   for y in range(height):
    for x in range(width):
     var pixel:=image.get_pixel(x+frame*width,y)
     if pixel.a<0.4 or maxf(pixel.r,maxf(pixel.g,pixel.b))<0.57 or maxf(pixel.r,maxf(pixel.g,pixel.b))-minf(pixel.r,minf(pixel.g,pixel.b))<0.137:continue
     first=first.min(Vector2(x,y));last=last.max(Vector2(x,y));tint+=pixel;count+=1
   var entry:Dictionary={}
   if count>=3:
    var middle:Vector2=(first+last)/2;var offset:=Vector2(width,height)/2
    var a:=Vector2(middle.x,first.y)-offset;var b:=Vector2(middle.x,last.y)-offset
    if last.x-first.x>last.y-first.y:a=Vector2(first.x,middle.y)-offset;b=Vector2(last.x,middle.y)-offset
    tint/=count;entry={"a":[a.x,a.y],"b":[b.x,b.y],"color":[tint.r,tint.g,tint.b,tint.a]}
   result[input.file+":"+str(input.frames)+":"+str(frame)]=entry
 DirAccess.make_dir_recursive_absolute("res://data/presentation")
 FileAccess.open("res://data/presentation/blade_bounds.json",FileAccess.WRITE).store_string(JSON.stringify(result,"  ",true))
 print("Baked blade bounds: ",result.size()," texture frames")
 quit()
