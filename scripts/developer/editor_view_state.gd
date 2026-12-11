extends RefCounted
## UI preferences only; unit/weapon drafts are never written here.
static var cache:Dictionary={}
static var loaded=false
static var path="user://developer_view_state.cfg"
static func read(key:String)->Dictionary:
 if not loaded:
  loaded=true
  var config=ConfigFile.new()
  if DisplayServer.get_name()!="headless" and config.load(path)==OK:
   for section in config.get_sections():cache[section]=config.get_value(section,"state",{})
 return cache.get(key,{}).duplicate(true)
static func write(key:String,state:Dictionary):
 read(key);cache[key]=state.duplicate(true)
 if DisplayServer.get_name()=="headless":return
 var config=ConfigFile.new()
 for section in cache:config.set_value(section,"state",cache[section])
 config.save(path)
