extends RefCounted
## A draft owns its templates. Imported PNGs are immutable and shared by content.
const DIRECTORY := "user://map_editor/buildings"
const PREFIX := "_editor_buildings/"
const SLOTS := {"day":"白天 · 完好","night":"夜间 · 完好","ruin":"白天 · 损毁","night_ruin":"夜间 · 损毁"}
const BUILTINS := {
	"office_pair":"办公楼","apartments":"公寓","glass_tower":"玻璃大楼","telecom":"通讯大楼",
	"warehouse":"仓库","hangar":"机库","works":"厂房","foundry":"铸造厂","substation":"变电站",
	"tower":"高层住宅","bunker":"掩体","plaza":"广场","radar":"雷达站","station":"车站",
	"storage":"储罐","commerce":"商业楼","arena":"体育场","courts":"球场","clinic":"医院"
}

static func base(key:String) -> Dictionary:
	var f:="maps/PVP_NY_1/"+key
	return {"title":BUILTINS[key],"w":128,"h":128,"hp":20000,"shadow":48,"hit":[4,4,120,120],
		"day":f+".png","ruin":f+"-ruin.png","night":"","night_ruin":""}

static func resolve(t:Dictionary,night:bool,dead:bool) -> String:
	var key:="ruin" if dead else "day"
	var variant:="night_ruin" if dead else "night"
	return t[variant] if night and not t[variant].is_empty() else t[key]

static func local_path(ref:String) -> String:
	return DIRECTORY.path_join(ref.get_file())

static func imported(ref:String) -> bool:
	return ref.begins_with(PREFIX)

static func allowed(ref:String) -> bool:
	if imported(ref):
		var digest:=ref.get_file().get_basename()
		return digest.length()==64 and digest.is_valid_hex_number(false) and ref==PREFIX+digest+".png"
	if ref.begins_with("maps/NEWCITY_01/House_HK_"):
		for i in range(1,8):
			var root:="maps/NEWCITY_01/House_HK_"+str(i)
			if ref==root+".png" or ref==root+"-ruin.png":return true
		return false
	if not ref.begins_with("maps/PVP_NY_1/"):return false
	var name:=ref.get_file().get_basename()
	return name.trim_suffix("-ruin") in BUILTINS and ref=="maps/PVP_NY_1/"+name+".png"

static func read_png(path:String) -> Image:
	var file:=FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()<33 or file.get_length()>24*1024*1024:return null
	file.big_endian=true
	if file.get_32()!=0x89504e47 or file.get_32()!=0x0d0a1a0a:return null
	file.seek(16)
	for i in 2:
		var n:=file.get_32()
		if n<1 or n>2048:return null
	file.seek(0)
	var image:=Image.new()
	if image.load_png_from_buffer(file.get_buffer(file.get_length()))!=OK:return null
	if image.get_used_rect().has_area():return image
	return null

static func import_png(path:String) -> String:
	var image:=read_png(path)
	if not image:return ""
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIRECTORY))!=OK:return ""
	var digest:=FileAccess.get_sha256(path)
	if digest.length()!=64:return ""
	var ref:=PREFIX+digest+".png"
	var target:=local_path(ref)
	if FileAccess.file_exists(target) and FileAccess.get_sha256(target)==digest:return ref
	var temp:=target+"."+str(Time.get_ticks_usec())+".tmp"
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(temp))!=OK:return ""
	if FileAccess.get_sha256(temp)!=digest or DirAccess.rename_absolute(temp,target)!=OK:
		DirAccess.remove_absolute(temp)
		return ""
	return ref

static func texture(ref:String) -> Texture2D:
	if not imported(ref):return load("res://assets/"+ref)
	if not allowed(ref):return null
	var img:=read_png(local_path(ref))
	return ImageTexture.create_from_image(img) if img else null

static func valid(t) -> bool:
	if not t is Dictionary or not t.get("title") is String or t.title.strip_edges().is_empty() or t.title.length()>24:return false
	if not preload("res://scripts/maps/street_props.gd").supported(t) or not t.get("windows",false) is bool:return false
	for key in SLOTS:
		if not t.get(key) is String:return false
		if key.begins_with("night") and t[key]=="":continue
		if not allowed(t[key]):return false
	if not t.get("hit") is Array or t.hit.size()!=4:return false
	for n in [t.get("w"),t.get("h"),t.get("hp"),t.get("shadow")]+t.hit:
		if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(n) or int(n)!=n:return false
	if t.w<32 or t.w>512 or t.h<32 or t.h>512 or t.hp<1 or t.hp>200000 or t.shadow<0 or t.shadow>320:return false
	return t.hit[0]>=0 and t.hit[1]>=0 and t.hit[2]>=8 and t.hit[3]>=8 and t.hit[0]+t.hit[2]<=t.w and t.hit[1]+t.hit[3]<=t.h

static func available(t:Dictionary,checked:Dictionary) -> bool:
	for key in SLOTS:
		var ref:String=t[key]
		if not imported(ref) or checked.has(ref):continue
		if not allowed(ref) or not read_png(local_path(ref)):return false
		checked[ref]=true
	return true

