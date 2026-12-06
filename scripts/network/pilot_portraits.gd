extends RefCounted
static var textures:Dictionary={}
static func payload()->String:
 var path:String=Session.pilot_avatar
 if path.begins_with("res://assets/pilots/"):return path
 if path=="user://pilot_avatar.jpg" and FileAccess.file_exists(path):
  var image:=Image.load_from_file(path)
  if image!=null and not image.is_empty():
   image.resize(96,96)
   return "jpeg:"+Marshalls.raw_to_base64(image.save_jpg_to_buffer(0.65))
 return ""
static func texture(value:String)->Texture2D:
 if textures.has(value):return textures[value]
 var result:Texture2D=load("res://assets/pilots/Pilot_EFSF_0079_Common_1.png")
 if value.begins_with("res://assets/pilots/") and ResourceLoader.exists(value):result=load(value)
 elif value.begins_with("jpeg:") and value.length()<=24000:
  var image:=Image.new()
  if image.load_jpg_from_buffer(Marshalls.base64_to_raw(value.substr(5)))==OK and image.get_width()<=96 and image.get_height()<=96:result=ImageTexture.create_from_image(image)
 textures[value]=result
 return result
